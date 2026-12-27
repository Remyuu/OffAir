import Foundation

/// What a tool asks a model: instructions, the conversation so far, and how to weigh speed against care.
///
/// A request names no model and no service. The user chooses those in the settings.
public struct AIRequest: Sendable {
    /// How to weigh speed against care. A service translates this into its own settings.
    public enum Preference: String, Sendable {
        /// Answer as soon as possible: captions, short translations.
        case fast
        case balanced
        /// Take the time the question needs.
        case thorough
    }

    /// What the model is told about its task, apart from the conversation.
    public var instructions: String?
    /// The conversation, oldest first. The last message is the one to answer.
    public var messages: [AIMessage]
    /// The longest answer to accept, in tokens. `nil` leaves it to the service's adapter.
    public var maxOutputTokens: Int?
    public var preference: Preference

    public init(instructions: String? = nil, messages: [AIMessage], maxOutputTokens: Int? = nil, preference: Preference = .balanced) {
        self.instructions = instructions
        self.messages = messages
        self.maxOutputTokens = maxOutputTokens
        self.preference = preference
    }

    /// A request with one question.
    public init(instructions: String? = nil, prompt: String, maxOutputTokens: Int? = nil, preference: Preference = .balanced) {
        self.init(instructions: instructions, messages: [.user(prompt)], maxOutputTokens: maxOutputTokens, preference: preference)
    }
}

/// One turn of a conversation.
public struct AIMessage: Sendable, Equatable {
    public enum Role: String, Sendable {
        case user
        case assistant
    }

    public enum Part: Sendable, Equatable {
        case text(String)
        /// A picture, as the bytes of a PNG, JPEG, GIF or WebP file, with its media type: `"image/png"`.
        case image(Data, mediaType: String)
    }

    public var role: Role
    public var parts: [Part]

    public init(role: Role, parts: [Part]) {
        self.role = role
        self.parts = parts
    }

    public static func user(_ text: String) -> AIMessage { AIMessage(role: .user, parts: [.text(text)]) }
    public static func assistant(_ text: String) -> AIMessage { AIMessage(role: .assistant, parts: [.text(text)]) }

    /// The text of the message, without its pictures.
    public var text: String {
        parts.compactMap { part -> String? in
            if case .text(let text) = part { return text }
            return nil
        }.joined()
    }
}

/// What comes back while a model answers.
public enum AIEvent: Sendable, Equatable {
    /// The next piece of the answer.
    case text(String)
    /// The answer is over. Always the last event of an answer that did not fail.
    case finished(AIFinish)
}

/// How an answer ended.
public struct AIFinish: Sendable, Equatable {
    public enum Reason: Sendable, Equatable {
        /// The model said what it had to say.
        case complete
        /// The answer was cut off at the length limit.
        case lengthLimit
        /// The service declined to answer. Text that arrived before this is not an answer and is to be thrown away.
        /// `category` is the service's own word for why, when it gives one.
        case refused(category: String?)
    }

    public var reason: Reason
    /// The model that answered. A service may hand a request to another model than the one asked for.
    public var model: String?
    public var inputTokens: Int?
    public var outputTokens: Int?
    public var cacheReadTokens: Int?
    public var cacheWriteTokens: Int?

    public init(reason: Reason, model: String? = nil, inputTokens: Int? = nil, outputTokens: Int? = nil,
                cacheReadTokens: Int? = nil, cacheWriteTokens: Int? = nil) {
        self.reason = reason
        self.model = model
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
    }
}

/// Why a request failed. No case carries anything of the request or of the key.
public enum AIError: Error, Equatable, Sendable, CustomStringConvertible {
    /// The tool did not declare in its manifest that it uses a model.
    case notDeclared(tool: String)
    /// No service is set up.
    case noProvider
    /// The service has no key yet.
    case missingKey(provider: String)
    /// A key is stored, and reading it failed: the keychain is locked, or the user did not allow it.
    case unreadableKey(provider: String)
    /// The service did not accept the key.
    case rejectedKey(provider: String)
    /// Too many requests, or the account's limit is reached.
    case rateLimited(String)
    /// The service is too busy right now.
    case overloaded
    /// The service did not accept the request. The message is the service's.
    case invalidRequest(String)
    /// The service failed. The message is the service's.
    case service(status: Int, message: String)
    /// The connection failed or was lost.
    case network(String)
    /// The answer stopped before it was over.
    case interrupted

    public var description: String {
        switch self {
        case .notDeclared(let tool): return "the tool \"\(tool)\" has not declared that it uses a model"
        case .noProvider: return "no model service is set up"
        case .missingKey(let provider): return "no key is stored for \(provider)"
        case .unreadableKey(let provider): return "the key for \(provider) could not be read"
        case .rejectedKey(let provider): return "\(provider) did not accept the key"
        case .rateLimited(let message): return message.isEmpty ? "too many requests" : message
        case .overloaded: return "the service is busy"
        case .invalidRequest(let message): return message
        case .service(let status, let message): return message.isEmpty ? "the service answered with status \(status)" : message
        case .network(let message): return message
        case .interrupted: return "the answer stopped before it was over"
        }
    }
}
