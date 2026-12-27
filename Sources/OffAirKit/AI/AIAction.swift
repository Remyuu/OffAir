import Foundation

/// A reusable, stateless model task. Any tool can send this request through its own context.ai.
/// The host still owns provider selection, authorization, and presentation of the result.
public struct AIAction: Sendable {
    public let id: String
    public let name: [String: String]
    public let instructions: String
    public let prompt: String
    public let preference: AIRequest.Preference

    public init(id: String, name: [String: String], instructions: String, prompt: String,
                preference: AIRequest.Preference = .balanced) {
        self.id = id
        self.name = name
        self.instructions = instructions
        self.prompt = prompt
        self.preference = preference
    }

    public var localizedName: String { ToolManifest.localized(name) ?? id }

    /// Each invocation is independent. A sequence of images can describe a single task.
    public func request(text: String = "", images: [AIMessage.Part] = [], note: String = "") -> AIRequest {
        var body = prompt
        if !note.isEmpty { body += "\n" + note }
        if !text.isEmpty { body += "\n\n" + text }
        let message = AIMessage(role: .user, parts: images + [.text(body)])
        return AIRequest(instructions: instructions, messages: [message], preference: preference)
    }
}
