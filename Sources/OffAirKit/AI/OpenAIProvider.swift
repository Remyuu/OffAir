import Foundation

/// The OpenAI API, with the user's own key.
///
/// Requests go to the Responses API, `POST /v1/responses`, and the answer is streamed.
public struct OpenAIProvider: AIProvider {
    public static let providerID = "openai-api"
    /// The name the key is stored under in the `SecretStore`.
    public static let keyAccount = "openai-api-key"
    public static let defaultModel = "gpt-6.3-astra"
    /// Models the settings offer. Any other model name can be typed in.
    public static let suggestedModels = ["gpt-6.3-astra"]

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

    public var model: String { settings.model(for: id) ?? OpenAIProvider.defaultModel }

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
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/models"))
        request.setValue("Bearer " + (try key()), forHTTPHeaderField: "authorization")
        try await AnswerStream.check(provider: id, transport: transport, request: request)
    }

    public func respond(_ request: AIRequest) -> AsyncThrowingStream<AIEvent, Error> {
        let provider = self
        return AnswerStream.run(OpenAIAnswer.self, provider: id, transport: transport) {
            try OpenAIProvider.urlRequest(for: request, model: provider.model, key: try provider.key(), baseURL: provider.baseURL)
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
        return AIFinish(reason: reason, model: response?["model"] as? String,
                        inputTokens: usage?["input_tokens"] as? Int, outputTokens: usage?["output_tokens"] as? Int)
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
