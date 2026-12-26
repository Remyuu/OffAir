import Foundation

/// What a service can do.
public enum AIFeature: String, Sendable {
    case text
    /// Takes pictures as input.
    case vision
    /// Hands over the answer piece by piece while it is written.
    case streaming
}

/// Whether a service can be used right now.
public enum ProviderStatus: Sendable, Equatable {
    case ready
    /// A key has to be entered first.
    case missingKey
    /// The program the service runs through is not installed.
    case notInstalled
    /// The program is installed and nobody is signed in to it.
    case notSignedIn
    case unavailable(String)
}

/// One way to reach a model: a service's API, or a program on this Mac.
///
/// Tools do not talk to a provider. They go through `ToolContext.ai`, and the user chooses the provider in the settings.
public protocol AIProvider: Sendable {
    /// Never shown to the user: `"anthropic-api"`, `"openai-api"`.
    var id: String { get }
    /// What the settings call it: `"Claude API"`.
    var name: String { get }
    var supports: Set<AIFeature> { get }
    /// The model this provider asks, as the user set it or by default.
    var model: String { get }

    /// Answers without going to the network: is everything there that a request needs?
    func status() async -> ProviderStatus

    /// Asks the service whether it accepts the key, with a request that costs nothing. Throws an `AIError` when it does not.
    func verify() async throws

    /// Sends a request. The answer arrives as events, ending with `.finished`, or the stream throws an `AIError`.
    /// Dropping the stream cancels the request.
    func respond(_ request: AIRequest) -> AsyncThrowingStream<AIEvent, Error>
}

/// Which service the tools talk to and which model each service uses. Kept in the app's defaults.
///
/// Nothing secret is stored here. Keys go into a `SecretStore`.
public final class AISettings: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The identifier of the chosen provider, or `nil` when the user has not chosen.
    public var providerID: String? {
        get { defaults.string(forKey: "ai.provider") }
        set { store(newValue, "ai.provider") }
    }

    /// The model the user set for a provider, or `nil` for the provider's default.
    public func model(for providerID: String) -> String? {
        defaults.string(forKey: "ai.model." + providerID)
    }

    public func setModel(_ model: String?, for providerID: String) {
        let trimmed = model?.trimmingCharacters(in: .whitespacesAndNewlines)
        store(trimmed?.isEmpty == false ? trimmed : nil, "ai.model." + providerID)
    }

    private func store(_ value: String?, _ key: String) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
