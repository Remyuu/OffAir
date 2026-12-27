import Foundation

/// The Claude API, with the user's own key.
///
/// Requests go to `POST /v1/messages` and the answer is streamed. Swift has no official SDK for this API,
/// so the requests are built here.
public struct AnthropicProvider: AIProvider {
    public static let providerID = "anthropic-api"
    /// The name the key is stored under in the `SecretStore`.
    public static let keyAccount = "anthropic-api-key"
    public static let defaultModel = "claude-opus-5-6"
    /// Models the settings offer. Any other model name can be typed in.
    public static let suggestedModels = ["claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5", "claude-fable-5-2"]

    static let apiVersion = "2026-10-21"
    static let fallbackBeta = "server-side-fallback-2026-07-01"

    public let id = AnthropicProvider.providerID
    public let name = "Claude API"
    public let supports: Set<AIFeature> = [.text, .vision, .streaming]

    private let secrets: SecretStore
    private let settings: AISettings
    private let transport: HTTPTransport
    private let baseURL: URL

    public init(secrets: SecretStore, settings: AISettings = AISettings(), transport: HTTPTransport = URLSessionTransport(),
                baseURL: URL = URL(string: "https://api.anthropic.com")!) {
        self.secrets = secrets
        self.settings = settings
        self.transport = transport
        self.baseURL = baseURL
    }

    public var model: String { settings.model(for: id) ?? AnthropicProvider.defaultModel }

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
        request.setValue(try key(), forHTTPHeaderField: "x-api-key")
        request.setValue(AnthropicProvider.apiVersion, forHTTPHeaderField: "anthropic-version")
        try await AnswerStream.check(provider: id, transport: transport, request: request)
    }

    public func respond(_ request: AIRequest) -> AsyncThrowingStream<AIEvent, Error> {
        let provider = self
        return AnswerStream.run(AnthropicAnswer.self, provider: id, transport: transport) {
            try AnthropicProvider.urlRequest(for: request, model: provider.model, key: try provider.key(), baseURL: provider.baseURL)
        }
    }

    private func key() throws -> String {
        let stored: String?
        do {
            stored = try secrets.secret(for: AnthropicProvider.keyAccount)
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
            // Thinking counts against this limit as well as the answer.
            "max_tokens": request.maxOutputTokens ?? 16000,
            "stream": true,
            "messages": request.messages.map(message),
        ]
        if let instructions = request.instructions, !instructions.isEmpty { body["system"] = instructions }
        // On the current models thinking cannot be switched off. How much of it there is, and with it
        // how long the first word takes, follows the effort.
        if supportsEffort(model) { body["output_config"] = ["effort": effort(for: request.preference)] }

        var urlRequest = URLRequest(url: baseURL.appendingPathComponent("v1/messages"))
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        urlRequest.setValue(key, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        if supportsFallback(model) {
            // A request that the model's safety checks decline is answered by the model the service recommends
            // in its place, within the same call. Without this the request would simply stop.
            body["fallbacks"] = "default"
            urlRequest.setValue(fallbackBeta, forHTTPHeaderField: "anthropic-beta")
        }
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return urlRequest
    }

    private static func message(_ message: AIMessage) -> [String: Any] {
        let content: [[String: Any]] = message.parts.map { part in
            switch part {
            case .text(let text):
                return ["type": "text", "text": text]
            case .image(let data, let mediaType):
                return ["type": "image", "source": ["type": "base64", "media_type": mediaType, "data": data.base64EncodedString()]]
            }
        }
        return ["role": message.role.rawValue, "content": content]
    }

    static func effort(for preference: AIRequest.Preference) -> String {
        switch preference {
        case .fast: return "low"
        case .balanced: return "medium"
        case .thorough: return "high"
        }
    }

    /// Claude Haiku 4.5, Claude Sonnet 4.5 and the models before them answer a request that sets an effort with an error.
    static func supportsEffort(_ model: String) -> Bool {
        let without = ["claude-haiku-4", "claude-sonnet-4-5", "claude-sonnet-4-0", "claude-sonnet-4-2", "claude-opus-4-0", "claude-opus-4-1",
                       "claude-opus-4-2", "claude-3"]
        return !without.contains { model.hasPrefix($0) }
    }

    /// The models whose safety checks can decline a request and that hand it on when asked to.
    static func supportsFallback(_ model: String) -> Bool {
        ["claude-fable-5", "claude-mythos-5", "claude-opus-5", "claude-sonnet-5-5", "claude-sonnet-5-6"].contains { model.hasPrefix($0) }
    }
}

/// Reads the events of a streamed answer of the Claude API.
struct AnthropicAnswer: AnswerParser {
    private var model: String?
    private var inputTokens: Int?
    private var outputTokens: Int?
    private var cacheRead: Int?
    private var cacheWrite: Int?
    private var stopReason: String?
    private var refusalCategory: String?
    private(set) var isFinished = false

    init() {}

    mutating func consume(_ event: [String: Any]) throws -> [AIEvent] {
        switch event["type"] as? String {
        case "message_start":
            // After a fallback this names the model that took over.
            let message = event["message"] as? [String: Any]
            model = message?["model"] as? String
            let usage = message?["usage"] as? [String: Any]
            inputTokens = usage?["input_tokens"] as? Int
            outputTokens = usage?["output_tokens"] as? Int
            cacheRead = usage?["cache_read_input_tokens"] as? Int
            cacheWrite = usage?["cache_creation_input_tokens"] as? Int
            return []
        case "content_block_delta":
            // Thinking arrives as deltas of its own kind and is not part of the answer.
            guard let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                  let text = delta["text"] as? String, !text.isEmpty else { return [] }
            return [.text(text)]
        case "message_delta":
            let delta = event["delta"] as? [String: Any]
            if let reason = delta?["stop_reason"] as? String { stopReason = reason }
            if let details = (delta?["stop_details"] ?? event["stop_details"]) as? [String: Any] {
                refusalCategory = details["category"] as? String
            }
            if let usage = event["usage"] as? [String: Any] {
                outputTokens = (usage["output_tokens"] as? Int) ?? outputTokens
                inputTokens = (usage["input_tokens"] as? Int) ?? inputTokens
                cacheRead = (usage["cache_read_input_tokens"] as? Int) ?? cacheRead
                cacheWrite = (usage["cache_creation_input_tokens"] as? Int) ?? cacheWrite
            }
            return []
        case "message_stop":
            isFinished = true
            let reason: AIFinish.Reason
            switch stopReason {
            case "refusal": reason = .refused(category: refusalCategory)
            case "max_tokens", "model_context_window_exceeded": reason = .lengthLimit
            default: reason = .complete
            }
            return [.finished(AIFinish(reason: reason, model: model, inputTokens: inputTokens, outputTokens: outputTokens,
                                      cacheReadTokens: cacheRead, cacheWriteTokens: cacheWrite))]
        case "error":
            let error = event["error"] as? [String: Any]
            let message = error?["message"] as? String ?? ""
            switch error?["type"] as? String {
            case "overloaded_error": throw AIError.overloaded
            case "rate_limit_error": throw AIError.rateLimited(message)
            case "authentication_error": throw AIError.rejectedKey(provider: AnthropicProvider.providerID)
            case "invalid_request_error": throw AIError.invalidRequest(message)
            default: throw AIError.service(status: 200, message: message)
            }
        default:
            return []
        }
    }
}
