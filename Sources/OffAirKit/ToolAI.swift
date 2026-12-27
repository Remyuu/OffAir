import Foundation

/// A tool's way to the models the user has set up.
///
/// A tool describes what it wants in an `AIRequest` and gets the answer piece by piece. It does not know which
/// service answers, and it never sees a key. Only a tool whose manifest declares `.aiAnswer` or `.aiTranslate`
/// gets an answer: for any other tool every request fails with `AIError.notDeclared`.
public struct ToolAI: Sendable {
    private let service: AIService?
    private let toolID: String
    /// Whether the tool's manifest declares that it uses a model.
    public let isDeclared: Bool

    /// - Parameters:
    ///   - service: The services of the host. `nil` when the host has none.
    ///   - manifest: The manifest of the tool this is handed to.
    public init(service: AIService?, manifest: ToolManifest) {
        self.service = service
        toolID = manifest.id
        isDeclared = manifest.needs.contains(.aiAnswer) || manifest.needs.contains(.aiTranslate)
    }

    private init() {
        service = nil
        toolID = ""
        isDeclared = false
    }

    /// What a tool gets from a host without models.
    public static let none = ToolAI()

    /// The service and the model that requests go to right now, by the names the settings show. `nil` when there is none.
    @MainActor
    public var destination: (service: String, model: String)? {
        guard isDeclared, let provider = service?.current else { return nil }
        return (provider.name, provider.model)
    }

    /// Whether a request could be sent right now. Does not go to the network.
    @MainActor
    public func status() async -> ProviderStatus {
        guard isDeclared, let provider = service?.current else { return .unavailable("") }
        return await provider.status()
    }

    /// Sends a request to the service the user chose. The answer arrives as events, ending with `.finished`,
    /// or the stream throws an `AIError`. Dropping the stream cancels the request.
    @MainActor
    public func respond(_ request: AIRequest) -> AsyncThrowingStream<AIEvent, Error> {
        respond(request, openAIModel: nil)
    }

    @MainActor
    package var supportsModelSelection: Bool { isDeclared && service?.current is OpenAIProvider }

    /// The bundled workbench can submit a user-selected GPT without changing shared settings.
    @MainActor
    package func respond(_ request: AIRequest, openAIModel: String?) -> AsyncThrowingStream<AIEvent, Error> {
        guard isDeclared else {
            let tool = toolID
            return AsyncThrowingStream { $0.finish(throwing: AIError.notDeclared(tool: tool)) }
        }
        guard let service else {
            return AsyncThrowingStream { $0.finish(throwing: AIError.noProvider) }
        }
        return service.respond(request, openAIModel: openAIModel)
    }

    /// Opens the place where the user enters keys and chooses a service.
    @MainActor
    public func showSettings() {
        service?.showSettings?()
    }
}
