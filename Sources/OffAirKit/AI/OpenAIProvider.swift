import Foundation

/// The OpenAI API, with the user's own key.
///
/// Requests go to the Responses API, `POST /v1/responses`, and the answer is streamed.
public struct OpenAIProvider: AIProvider {
    public static let providerID = "openai-api"
    /// The name the key is stored under in the `SecretStore`.
    public static let keyAccount = "openai-api-key"
    public static let defaultModel = "gpt-6.3-astra"
    /// All tools share one choice. Each model accepts images, streams text over Responses
    /// and supports low reasoning effort for quick answers and translation.
    public static let modelGroups = [
        [defaultModel, "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna"],
        ["gpt-6.2-astra", "gpt-6.1-sol", "gpt-6-astra", "gpt-6-sol"],
        ["gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna", "gpt-5.5", "gpt-5.4", "gpt-5.4-mini", "gpt-5.2"],
    ]
    public static let suggestedModels = modelGroups.flatMap { $0 }

    public let id = OpenAIProvider.providerID
    public let name = "OpenAI API"
    public let supports: Set<AIFeature> = [.text, .vision, .streaming]

    private let secrets: SecretStore
    private let settings: AISettings
    private let transport: HTTPTransport
    private let baseURL: URL

    public init(secrets: SecretStore, settings: AISettings = AISettings(), transport: HTTPTransport = URLSessionTransport(),
                baseURL: URL = URL(string: "https://api.openai.com")!) {
        self.secrets = secrets
        self.settings = settings
        self.transport = transport
        self.baseURL = baseURL
    }

    public var model: String {
        // Older settings accepted arbitrary text. Never forward that text as a model ID.
        guard let saved = settings.model(for: id), Self.suggestedModels.contains(saved) else { return Self.defaultModel }
        return saved
    }

    public func status() async -> ProviderStatus {
        do {
            _ = try key()
            return .ready
        } catch AIError.missingKey {
            return .missingKey
        } catch {
            return .unavailable("\(error)")
        }
    }

    public func verify() async throws {
        _ = try await availableModels()
    }

    /// The explicit key check doubles as a check of the account's model list.
    /// Ignore unrelated endpoints, snapshots and unknown models, preserving the menu order.
    public func availableModels() async throws -> [String] {
        struct Page: Decodable {
            struct Model: Decodable { let id: String }
            let data: [Model]
            let hasMore: Bool?
            let lastId: String?
        }
        let endpoint = baseURL.appendingPathComponent("v1/models")
        let authorization = "Bearer " + (try key())
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        var url = endpoint
        var cursors = Set<String>()
        var listed = Set<String>()
        while true {
            try Task.checkCancellation()
            var request = URLRequest(url: url)
            request.setValue(authorization, forHTTPHeaderField: "authorization")
            let reply = try await AnswerStream.check(provider: id, transport: transport, request: request)
            guard let bytes = try? await reply.collect(limit: 4 << 20),
                  let page = try? decoder.decode(Page.self, from: bytes) else { throw AIError.interrupted }
            listed.formUnion(page.data.map(\.id))
            guard page.hasMore == true else { break }
            guard let cursor = page.lastId, !cursor.isEmpty, cursors.insert(cursor).inserted else { throw AIError.interrupted }
            url = endpoint.appending(queryItems: [URLQueryItem(name: "after", value: cursor)])
        }
        return Self.suggestedModels.filter(listed.contains)
    }

    public func respond(_ request: AIRequest) -> AsyncThrowingStream<AIEvent, Error> {
        // Freeze the choice at submission, before the stream starts on its own task.
        respond(request, model: model)
    }

    func respond(_ request: AIRequest, model selected: String) -> AsyncThrowingStream<AIEvent, Error> {
        return AnswerStream.run(OpenAIAnswer.self, provider: id, transport: transport) {
            try Self.urlRequest(for: request, model: selected, key: try key(), baseURL: baseURL)
        }
    }

    private func key() throws -> String {
        let stored: String?
        do {
            stored = try secrets.secret(for: OpenAIProvider.keyAccount)
        } catch {
            throw AIError.unreadableKey(provider: id)
        }
        guard let stored, !stored.isEmpty else { throw AIError.missingKey(provider: id) }
        return stored
    }

    // MARK: The request

    static func urlRequest(for request: AIRequest, model: String, key: String, baseURL: URL) throws -> URLRequest {
        guard suggestedModels.contains(model) else { throw AIError.invalidRequest("Unsupported GPT model.") }
        var body: [String: Any] = [
            "model": model,
            "stream": true,
            // The service does not keep the conversation. Every request carries what it needs.
            "store": false,
            "input": request.messages.map(message),
        ]
        if let instructions = request.instructions, !instructions.isEmpty { body["instructions"] = instructions }
        if let limit = request.maxOutputTokens { body["max_output_tokens"] = limit }
        // Otherwise the model's own default stands.
        if request.preference == .fast { body["reasoning"] = ["effort": "low"] }

        var urlRequest = URLRequest(url: baseURL.appendingPathComponent("v1/responses"))
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        urlRequest.setValue("Bearer " + key, forHTTPHeaderField: "authorization")
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return urlRequest
    }

    private static func message(_ message: AIMessage) -> [String: Any] {
        // A message of text alone goes as a string, which the API takes from either side of the conversation.
        let pictures = message.parts.contains { part in
            if case .image = part { return true }
            return false
        }
        guard pictures else { return ["role": message.role.rawValue, "content": message.text] }
        let content: [[String: Any]] = message.parts.map { part in
            switch part {
            case .text(let text):
                return ["type": "input_text", "text": text]
            case .image(let data, let mediaType):
                return ["type": "input_image", "image_url": "data:\(mediaType);base64,\(data.base64EncodedString())"]
            }
        }
        return ["role": message.role.rawValue, "content": content]
    }
}

/// Reads the events of a streamed answer of the Responses API.
struct OpenAIAnswer: AnswerParser {
    private var refused = false
    private(set) var isFinished = false

    init() {}

    mutating func consume(_ event: [String: Any]) throws -> [AIEvent] {
        switch event["type"] as? String {
        case "response.output_text.delta":
            guard let text = event["delta"] as? String, !text.isEmpty else { return [] }
            return [.text(text)]
        case "response.refusal.delta", "response.refusal.done":
            // The words of a refusal are not an answer. That it was one is said at the end.
            refused = true
            return []
        case "response.completed":
            isFinished = true
            return [.finished(finish(refused ? .refused(category: nil) : .complete, event))]
        case "response.incomplete":
            isFinished = true
            let response = event["response"] as? [String: Any]
            let why = (response?["incomplete_details"] as? [String: Any])?["reason"] as? String
            return [.finished(finish(why == "content_filter" ? .refused(category: why) : .lengthLimit, event))]
        case "response.failed":
            let error = (event["response"] as? [String: Any])?["error"] as? [String: Any]
            throw failure(code: error?["code"] as? String, message: error?["message"] as? String ?? "")
        case "error":
            throw failure(code: event["code"] as? String, message: event["message"] as? String ?? "")
        default:
            return []
        }
    }

    private func finish(_ reason: AIFinish.Reason, _ event: [String: Any]) -> AIFinish {
        let response = event["response"] as? [String: Any]
        let usage = response?["usage"] as? [String: Any]
        let details = usage?["input_tokens_details"] as? [String: Any]
        return AIFinish(reason: reason, model: response?["model"] as? String,
                        inputTokens: usage?["input_tokens"] as? Int, outputTokens: usage?["output_tokens"] as? Int,
                        cacheReadTokens: details?["cached_tokens"] as? Int, cacheWriteTokens: details?["cache_write_tokens"] as? Int)
    }

    private func failure(code: String?, message: String) -> AIError {
        switch code {
        case "rate_limit_exceeded", "insufficient_quota": return .rateLimited(message)
        case "invalid_api_key": return .rejectedKey(provider: OpenAIProvider.providerID)
        case "server_is_overloaded": return .overloaded
        default: return .service(status: 200, message: message)
        }
    }
}
