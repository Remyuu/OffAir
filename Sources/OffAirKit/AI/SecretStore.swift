import Foundation

/// Where keys for services are kept. The app uses the keychain, tests use memory.
public protocol SecretStore: Sendable {
    /// The secret stored under a name, or `nil` when there is none.
    func secret(for account: String) throws -> String?
    /// Stores a secret. `nil` or an empty string removes it.
    func setSecret(_ secret: String?, for account: String) throws
}

/// Keeps secrets in memory, until the process ends.
public final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private var secrets: [String: String]
    private let lock = NSLock()

    public init(_ secrets: [String: String] = [:]) {
        self.secrets = secrets
    }

    public func secret(for account: String) throws -> String? {
        lock.withLock { secrets[account] }
    }

    public func setSecret(_ secret: String?, for account: String) throws {
        lock.withLock { secrets[account] = secret?.isEmpty == false ? secret : nil }
    }
}
