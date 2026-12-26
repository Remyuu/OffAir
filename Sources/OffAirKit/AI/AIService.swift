import Foundation

/// The services the app can ask, and the one the user chose.
///
/// A host sets this up once, at start. Tools do not use it directly: they go through `ToolContext.ai`.
@MainActor
public final class AIService {
    /// The one the app uses.
    public static let shared = AIService()

    public let settings: AISettings
    public private(set) var providers: [AIProvider] = []
    /// Where the keys of the API providers are kept. Set by `addAPIProviders(secrets:transport:)`.
    public private(set) var secrets: SecretStore?
    /// Opens the place where keys are entered and a service is chosen. The host sets this.
    public var showSettings: (() -> Void)?

    public init(settings: AISettings = AISettings()) {
        self.settings = settings
    }

    /// Adds a provider. One with the same identifier is replaced, and keeps its place.
    public func add(_ provider: AIProvider) {
        if let index = providers.firstIndex(where: { $0.id == provider.id }) {
            providers[index] = provider
        } else {
            providers.append(provider)
        }
    }

    /// Adds the two services that are reached with a key of the user's own: the Claude API and the OpenAI API.
    public func addAPIProviders(secrets: SecretStore, transport: HTTPTransport = URLSessionTransport()) {
        self.secrets = secrets
        add(AnthropicProvider(secrets: secrets, settings: settings, transport: transport))
        add(OpenAIProvider(secrets: secrets, settings: settings, transport: transport))
    }

    public func provider(id: String) -> AIProvider? { providers.first { $0.id == id } }

    /// The provider requests go to: the one the user chose, or the first.
    public var current: AIProvider? {
        if let chosen = settings.providerID, let provider = provider(id: chosen) { return provider }
        return providers.first
    }

    public func select(_ id: String) {
        guard provider(id: id) != nil else { return }
        settings.providerID = id
    }

    /// Sends a request to the current provider.
    public func respond(_ request: AIRequest) -> AsyncThrowingStream<AIEvent, Error> {
        guard let provider = current else {
            return AsyncThrowingStream { $0.finish(throwing: AIError.noProvider) }
        }
        return provider.respond(request)
    }
}
