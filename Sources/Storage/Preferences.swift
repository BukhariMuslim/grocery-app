import Foundation
import Security

/// Small preferences, behind one type so keys aren't string literals across the app.
// @unchecked: the only stored value is UserDefaults, which Apple documents as thread-safe but doesn't mark Sendable.
public struct Preferences: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [Key.prefersSubstitutions: true])
    }

    public var hasSeenOnboarding: Bool {
        get { defaults.bool(forKey: Key.hasSeenOnboarding) }
        nonmutating set { defaults.set(newValue, forKey: Key.hasSeenOnboarding) }
    }

    public var prefersSubstitutions: Bool {
        get { defaults.bool(forKey: Key.prefersSubstitutions) }
        nonmutating set { defaults.set(newValue, forKey: Key.prefersSubstitutions) }
    }

    public var deliveryPostcode: String? {
        get { defaults.string(forKey: Key.deliveryPostcode) }
        nonmutating set { defaults.set(newValue, forKey: Key.deliveryPostcode) }
    }

    private enum Key {
        static let hasSeenOnboarding = "hasSeenOnboarding"
        static let prefersSubstitutions = "prefersSubstitutions"
        static let deliveryPostcode = "deliveryPostcode"
    }
}

public enum KeychainError: Error, Equatable {
    case unexpectedStatus(OSStatus)
}

/// The auth token, in the Keychain: never in UserDefaults or a file.
public struct KeychainTokenStore: Sendable {
    public let service: String

    public init(service: String = "com.example.grocery.auth") {
        self.service = service
    }

    public func save(_ token: String, account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
    }

    public func token(account: String) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError.unexpectedStatus(status) }
        return String(decoding: data, as: UTF8.self)
    }

    public func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
