import Foundation

/// The services the app can ask, and the one the user chose.
///
/// A host sets this up once, at start. Tools do not use it directly: they go through `ToolContext.ai`.
@MainActor
public final class AIService {
    /// The one the app uses.
    public static let shared = AIService()

    public let settings: AISettings
    /// Optional local metering. Disabled for library hosts until they supply a ledger.
    public var usage: UsageLedger?
    public private(set) var providers: [AIProvider] = []
    /// Where the keys of the API providers are kept. Set by `addAPIProviders(secrets:transport:)`.
    public private(set) var secrets: SecretStore?
    /// Opens the host's key and model settings.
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

    /// The app currently offers only OpenAI. Other hosts can still register their own adapters with add(_:).
    public func addAPIProviders(secrets: SecretStore, transport: HTTPTransport = URLSessionTransport()) {
        self.secrets = secrets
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
        respond(request, openAIModel: nil)
    }

    func respond(_ request: AIRequest, openAIModel: String?) -> AsyncThrowingStream<AIEvent, Error> {
        guard let provider = current else {
            return AsyncThrowingStream { $0.finish(throwing: AIError.noProvider) }
        }
        let stream: AsyncThrowingStream<AIEvent, Error>
        if let openAIModel {
            guard let openAI = provider as? OpenAIProvider, OpenAIProvider.suggestedModels.contains(openAIModel) else {
                return AsyncThrowingStream { $0.finish(throwing: AIError.invalidRequest("Unsupported GPT model.")) }
            }
            stream = openAI.respond(request, model: openAIModel)
        } else {
            stream = provider.respond(request)
        }
        guard let usage else { return stream }
        let start = Date(), requested = openAIModel ?? provider.model
        return AsyncThrowingStream { continuation in
            let worker = Task { @MainActor in
                var reported = false
                defer {
                    if !reported { usage.record(provider: provider.id, model: requested, at: start, finish: nil) }
                }
                do {
                    for try await event in stream {
                        if case .finished(let finish) = event, !reported {
                            usage.record(provider: provider.id, model: requested, at: start, finish: finish)
                            reported = true
                        }
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in worker.cancel() }
        }
    }
}
