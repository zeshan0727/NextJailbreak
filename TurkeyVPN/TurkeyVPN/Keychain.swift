import Foundation
import Security

/// Stores the VPN password and IPsec pre-shared key. NEVPNManager needs
/// persistent keychain references to these items, never the plain values.
enum Keychain {
    static let service = "com.nextsolution.turkeyvpn.ownserver"
    static let passwordAccount = "password"
    static let sharedSecretAccount = "sharedSecret"

    @discardableResult
    static func set(_ value: String, account: String) -> Bool {
        let base = baseQuery(account: account)
        SecItemDelete(base as CFDictionary)

        var item = base
        item[kSecValueData as String] = Data(value.utf8)
        // Lets iOS reconnect the VPN while the phone is locked.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(item as CFDictionary, nil)
        if status != errSecSuccess {
            AppLog.shared.add("Keychain: couldn't save \(account) (OSStatus \(status))")
        }
        return status == errSecSuccess
    }

    static func persistentReference(account: String) -> Data? {
        var query = baseQuery(account: account)
        query[kSecReturnPersistentRef as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    static func exists(account: String) -> Bool {
        persistentReference(account: account) != nil
    }

    static func delete(account: String) {
        SecItemDelete(baseQuery(account: account) as CFDictionary)
    }

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }
}
