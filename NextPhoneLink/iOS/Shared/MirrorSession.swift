import Foundation
import CryptoKit
import Security

struct MirrorSession: Codable {
    let secret: Data
    let expires: Date
    static let group = "group.uk.zeshanbarvi.nextphonelink.mirror"
    private static let service = "uk.zeshanbarvi.nextphonelink.mirror.session.v2"
    private static let account = "pending-broadcast"
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: account,
         kSecAttrAccessGroup as String: group,
         kSecAttrSynchronizable as String: false]
    }
    private static func error(_ text: String, _ code: OSStatus = -1) -> NSError {
        NSError(domain: "NextPhoneLink.Mirror", code: Int(code), userInfo: [NSLocalizedDescriptionKey: text])
    }
    static func location() throws -> URL {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw error("Shared broadcast container unavailable.")
        }
        return url.appendingPathComponent("mirror-session.json")
    }
    private static func read() throws -> MirrorSession {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            if status == errSecItemNotFound { throw error("No prepared USB session. Open Next Phone Link and tap Prepare broadcast again.", status) }
            throw error("Shared broadcast Keychain cannot be read (OSStatus \(status)). Check TrollStore installation.", status)
        }
        return try JSONDecoder().decode(MirrorSession.self, from: data)
    }
    static func prepare(token: String) throws {
        let secret = Data(SHA256.hash(data: Data(("NPL-MIRROR-1:" + token).utf8)))
        let value = MirrorSession(secret: secret, expires: Date().addingTimeInterval(120))
        let data = try JSONEncoder().encode(value)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let added = SecItemAdd(add as CFDictionary, nil)
            guard added == errSecSuccess else { throw error("Shared broadcast Keychain write failed (OSStatus \(added)).", added) }
        } else if status != errSecSuccess {
            throw error("Shared broadcast Keychain update failed (OSStatus \(status)).", status)
        }
        let checked = try read()
        guard checked.secret == secret, checked.expires > Date() else { throw error("Broadcast session verification failed.") }
        if let old = try? location() { try? FileManager.default.removeItem(at: old) }
    }
    static func consume() throws -> SymmetricKey {
        let value = try read()
        guard value.expires > Date(), value.secret.count == 32 else {
            revoke()
            throw error("Preparation expired. Tap Prepare broadcast again.")
        }
        // Consume only when the paired Windows endpoint has authenticated.
        return SymmetricKey(data: value.secret)
    }
    static func revoke() {
        SecItemDelete(query as CFDictionary)
        if let old = try? location() { try? FileManager.default.removeItem(at: old) }
    }
    static var diagnostic: String {
        do {
            let value = try read()
            return value.expires > Date() ? "Prepared · verified" : "Expired"
        } catch { return error.localizedDescription }
    }
}
