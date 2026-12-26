import Foundation
import Security

/// Keeps secrets in the user's login keychain, as generic passwords of one service.
///
/// macOS ties an entry to the program that wrote it. A build that is signed ad hoc, as `scripts/make-app.sh` signs,
/// is a new program to the keychain after every rebuild, and the system then asks the user whether it may read the entry.
public struct KeychainStore: SecretStore {
    /// What the entries are filed under: the app's bundle identifier.
    public let service: String

    public init(service: String) {
        self.service = service
    }

    public func secret(for account: String) throws -> String? {
        var query = entry(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = found as? Data else { throw KeychainError(status: status) }
        return String(data: data, encoding: .utf8)
    }

    public func setSecret(_ secret: String?, for account: String) throws {
        guard let secret, !secret.isEmpty else {
            let status = SecItemDelete(entry(account) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
            return
        }
        let data = Data(secret.utf8)
        var status = SecItemUpdate(entry(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = entry(account)
            item[kSecValueData as String] = data
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    private func entry(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
}

/// The keychain refused. The status is the system's, and so is the wording.
public struct KeychainError: Error, Equatable, CustomStringConvertible {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }

    public var description: String {
        SecCopyErrorMessageString(status, nil).map { $0 as String } ?? "keychain error \(status)"
    }
}
