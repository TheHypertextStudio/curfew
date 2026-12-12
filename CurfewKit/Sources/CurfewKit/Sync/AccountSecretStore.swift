import Foundation
import LocalAuthentication
import Security

public protocol AccountSecretStoring: AnyObject {
    func data(for account: String) throws -> Data?
    func save(_ data: Data, for account: String) throws
    func delete(_ account: String) throws
}

public enum AccountEncryptionError: Error, Equatable {
    case invalidKeyMaterial
    case keychain(OSStatus)
    case authenticationFailed
}

public nonisolated enum BackgroundKeychainQuery {
    public static func identity(service: String, account: String) -> [CFString: Any] {
        let context = LAContext()
        context.interactionNotAllowed = true
        return [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecUseDataProtectionKeychain: true,
            kSecUseAuthenticationContext: context
        ]
    }

    public static func read(service: String, account: String) -> [CFString: Any] {
        var query = identity(service: service, account: account)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        return query
    }
}

public final nonisolated class KeychainAccountSecretStore: AccountSecretStoring {
    private let service: String

    public init(service: String = CurfewServiceEndpoints.current.keychainService) {
        self.service = service
    }

    public func data(for account: String) throws -> Data? {
        let query = Self.backgroundReadQuery(service: service, account: account)
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = result as? Data else {
            throw AccountEncryptionError.keychain(status)
        }
        return data
    }

    public static func backgroundReadQuery(service: String, account: String) -> [CFString: Any] {
        BackgroundKeychainQuery.read(service: service, account: account)
    }

    /// Removes every account-scoped Curfew credential for one app flavor.
    /// The service is flavor-specific, so uninstalling a development build
    /// cannot erase a production installation's enrollment.
    public static func deleteAll(
        service: String = CurfewServiceEndpoints.current
            .keychainService
    ) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecUseDataProtectionKeychain: true
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AccountEncryptionError.keychain(status)
        }
    }

    public func save(_ data: Data, for account: String) throws {
        let identity = BackgroundKeychainQuery.identity(service: service, account: account)
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecAttrSynchronizable: false
        ]
        let update = SecItemUpdate(identity as CFDictionary, attributes as CFDictionary)
        if update == errSecItemNotFound {
            var insertion = identity
            attributes.forEach { insertion[$0.key] = $0.value }
            let status = SecItemAdd(insertion as CFDictionary, nil)
            guard status == errSecSuccess else { throw AccountEncryptionError.keychain(status) }
        } else if update != errSecSuccess {
            throw AccountEncryptionError.keychain(update)
        }
    }

    public func delete(_ account: String) throws {
        let query = BackgroundKeychainQuery.identity(service: service, account: account)
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AccountEncryptionError.keychain(status)
        }
    }
}
