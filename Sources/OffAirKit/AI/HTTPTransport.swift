import Foundation

/// The answer to an HTTP request: the status at once, the body as it arrives.
public struct HTTPReply: Sendable {
    public var status: Int
    public var body: AsyncThrowingStream<Data, Error>

    public init(status: Int, body: AsyncThrowingStream<Data, Error>) {
        self.status = status
        self.body = body
    }

    /// A reply whose body is there already.
    public init(status: Int, body: Data) {
        self.init(status: status, body: AsyncThrowingStream { continuation in
            continuation.yield(body)
            continuation.finish()
        })
    }

    /// Reads the body to its end, or to `limit` bytes.
    public func collect(limit: Int = 1 << 20) async throws -> Data {
        var data = Data()
        for try await piece in body {
            data.append(piece)
            if data.count >= limit { break }
        }
        return data.count > limit ? data.prefix(limit) : data
    }
}

/// How requests leave the Mac. The app uses `URLSessionTransport`; tests put something in its place that answers from memory.
public protocol HTTPTransport: Sendable {
    /// Sends a request and returns once the status is known. The body follows through `HTTPReply.body`.
    /// Dropping the body cancels the request.
    func send(_ request: URLRequest) async throws -> HTTPReply
}

/// Sends requests with `URLSession`, without cookies, without a cache, and without following redirects:
/// a key in a header goes to the host it was meant for and nowhere else.
public final class URLSessionTransport: HTTPTransport {
    /// How long the connection may stay silent. A model that thinks before it answers can be quiet for a while.
    private let silence: TimeInterval

    public init(allowedSilence: TimeInterval = 300) {
        silence = allowedSilence
    }

    public func send(_ request: URLRequest) async throws -> HTTPReply {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = silence
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        let delegate = StreamDelegate()
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.wait(continuation)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }
}

/// Turns the callbacks of one data task into an `HTTPReply`.
private final class StreamDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var head: CheckedContinuation<HTTPReply, Error>?
    private var body: AsyncThrowingStream<Data, Error>.Continuation?

    func wait(_ continuation: CheckedContinuation<HTTPReply, Error>) {
        lock.withLock { head = continuation }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let (stream, continuation) = AsyncThrowingStream<Data, Error>.makeStream()
        // Whoever reads the body stopped reading: the request has no purpose any more.
        continuation.onTermination = { _ in dataTask.cancel() }
        let waiting = lock.withLock { () -> CheckedContinuation<HTTPReply, Error>? in
            body = continuation
            defer { head = nil }
            return head
        }
        waiting?.resume(returning: HTTPReply(status: status, body: stream))
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.withLock { body }?.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        // Not followed. The redirect itself becomes the answer, and its status says that the request failed.
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (waiting, continuation) = lock.withLock { () -> (CheckedContinuation<HTTPReply, Error>?, AsyncThrowingStream<Data, Error>.Continuation?) in
            defer {
                head = nil
                body = nil
            }
            return (head, body)
        }
        waiting?.resume(throwing: error ?? URLError(.badServerResponse))
        if let error {
            continuation?.finish(throwing: error)
        } else {
            continuation?.finish()
        }
        session.finishTasksAndInvalidate()
    }
}
