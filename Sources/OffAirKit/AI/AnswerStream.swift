import Foundation

/// Cuts bytes, as they arrive, into lines.
struct LineSplitter {
    private var pending = Data()

    /// Takes the next bytes and returns the lines they complete, without their line endings.
    mutating func append(_ data: Data) -> [String] {
        pending.append(data)
        var lines: [String] = []
        var start = pending.startIndex
        while let newline = pending[start...].firstIndex(of: 0x0A) {
            var end = newline
            if end > start, pending[end - 1] == 0x0D { end -= 1 }
            lines.append(String(decoding: pending[start..<end], as: UTF8.self))
            start = newline + 1
        }
        pending = Data(pending[start...])
        return lines
    }

    /// What is left after the last line ending.
    mutating func finish() -> String? {
        defer { pending = Data() }
        return pending.isEmpty ? nil : String(decoding: pending, as: UTF8.self)
    }
}

/// Reads the events of one service's answer. Each service has its own.
protocol AnswerParser {
    init()
    /// Takes the next event, as the JSON object it arrived as, and says what it means for the answer.
    mutating func consume(_ event: [String: Any]) throws -> [AIEvent]
    /// Whether the event that ends an answer has been seen.
    var isFinished: Bool { get }
}

enum AnswerStream {
    /// The JSON object in a line of a server-sent event stream, when the line carries one.
    ///
    /// Both services put one whole JSON object on one `data:` line, so a line is an event.
    static func decode(_ line: String) -> [String: Any]? {
        guard line.hasPrefix("data:") else { return nil }
        var payload = line.dropFirst(5)
        if payload.first == " " { payload = payload.dropFirst() }
        guard let object = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) else { return nil }
        return object as? [String: Any]
    }

    /// Sends a request and turns the answer into events.
    /// - Parameter request: Builds the request. Called once, when the stream starts, so that a missing key fails the stream.
    static func run<Parser: AnswerParser>(_ parser: Parser.Type, provider: String, transport: HTTPTransport,
                                          request: @escaping @Sendable () throws -> URLRequest) -> AsyncThrowingStream<AIEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let reply = try await transport.send(try request())
                    guard reply.status == 200 else {
                        let body = (try? await reply.collect(limit: 64 * 1024)) ?? Data()
                        throw AnswerStream.failure(status: reply.status, body: body, provider: provider)
                    }
                    var parser = Parser()
                    var splitter = LineSplitter()
                    for try await piece in reply.body {
                        for line in splitter.append(piece) {
                            guard let event = AnswerStream.decode(line) else { continue }
                            for output in try parser.consume(event) { continuation.yield(output) }
                        }
                    }
                    if let line = splitter.finish(), let event = AnswerStream.decode(line) {
                        for output in try parser.consume(event) { continuation.yield(output) }
                    }
                    guard parser.isFinished else { throw AIError.interrupted }
                    continuation.finish()
                } catch let error as AIError {
                    continuation.finish(throwing: error)
                } catch {
                    if Task.isCancelled || error is CancellationError {
                        continuation.finish(throwing: CancellationError())
                    } else {
                        continuation.finish(throwing: AIError.network(error.localizedDescription))
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Sends a request that is answered in one piece and checks that the service accepted it.
    @discardableResult
    static func check(provider: String, transport: HTTPTransport, request: URLRequest) async throws -> HTTPReply {
        let reply: HTTPReply
        do {
            reply = try await transport.send(request)
        } catch {
            throw AIError.network(error.localizedDescription)
        }
        guard reply.status == 200 else {
            let body = (try? await reply.collect(limit: 64 * 1024)) ?? Data()
            throw failure(status: reply.status, body: body, provider: provider)
        }
        return reply
    }

    /// What a status other than 200 means. Both services answer with `{"error": {"message": …}}`.
    static func failure(status: Int, body: Data, provider: String) -> AIError {
        var message = ""
        if let object = try? JSONSerialization.jsonObject(with: body), let top = object as? [String: Any],
           let error = top["error"] as? [String: Any], let text = error["message"] as? String {
            message = text
        }
        switch status {
        case 401: return .rejectedKey(provider: provider)
        case 429: return .rateLimited(message)
        case 503, 529: return .overloaded
        case 400, 404, 413, 422: return .invalidRequest(message)
        default: return .service(status: status, message: message)
        }
    }
}
