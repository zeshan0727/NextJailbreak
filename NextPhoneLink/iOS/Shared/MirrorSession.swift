import Foundation
import CryptoKit

struct MirrorSession: Codable {
    let secret: Data
    let expires: Date
    static let group = "group.uk.zeshanbarvi.nextphonelink.mirror"
    static func location() throws -> URL {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw NSError(domain: "NextPhoneLink.Mirror", code: 1, userInfo: [NSLocalizedDescriptionKey: "Shared broadcast container is unavailable. Use screenshot mode."])
        }
        return url.appendingPathComponent("mirror-session.json")
    }
    static func prepare(token: String) throws {
        let secret = Data(SHA256.hash(data: Data(("NPL-MIRROR-1:" + token).utf8)))
        let value = MirrorSession(secret: secret, expires: Date().addingTimeInterval(120))
        try JSONEncoder().encode(value).write(to: location(), options: [.atomic, .completeFileProtection])
    }
    static func consume() throws -> SymmetricKey {
        let path = try location()
        let data = try Data(contentsOf: path)
        try FileManager.default.removeItem(at: path)
        let value = try JSONDecoder().decode(MirrorSession.self, from: data)
        guard value.expires > Date(), value.secret.count == 32 else {
            throw NSError(domain: "NextPhoneLink.Mirror", code: 2, userInfo: [NSLocalizedDescriptionKey: "Prepare USB broadcast in Next Phone Link first."])
        }
        return SymmetricKey(data: value.secret)
    }
    static func revoke() { if let url = try? location() { try? FileManager.default.removeItem(at: url) } }
}
