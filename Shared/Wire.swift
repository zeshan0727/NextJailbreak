// NextWatch Link wire format. Compiled into both the iPhone daemon and the watch app.
import CryptoKit
import Foundation

enum Wire {
    static let version = "0.1.0"
    static let service = "7C1D0001-5A4E-4C4B-9E57-4E574C494E4B"
    static let events = "7C1D0002-5A4E-4C4B-9E57-4E574C494E4B"     // iPhone -> watch
    static let commands = "7C1D0003-5A4E-4C4B-9E57-4E574C494E4B"   // watch -> iPhone

    // First byte of every frame.
    static let plain: UInt8 = 1      // linking only
    static let sealed: UInt8 = 2     // everything else
    static let overhead = 1 + 8 + 16 // tag byte, counter, GCM tag

    enum Step: UInt8 { case commit = 1, phoneKey = 2, reveal = 3, declined = 5, busy = 6, locked = 7, relink = 8 }
    enum Kind: UInt8 {
        case paired = 0x10, alert = 0x11, status = 0x12, rang = 0x13
        case hello = 0x20, ring = 0x21, test = 0x22, unlink = 0x23
    }
}

/// Encrypts one direction and opens the other. Counters are based on the clock and only ever go up,
/// so a recorded frame can't be replayed and no nonce is used twice.
struct Channel {
    enum Side { case phone, watch }
    private let sendKey: SymmetricKey
    private let openKey: SymmetricKey
    private(set) var lastSent: UInt64
    private(set) var lastOpened: UInt64

    init(secret: Data, side: Side, lastSent: UInt64 = 0, lastOpened: UInt64 = 0) {
        let root = SymmetricKey(data: secret)
        func key(_ info: String) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(inputKeyMaterial: root, info: Data(info.utf8), outputByteCount: 32)
        }
        let toWatch = key("NWL1 phone to watch"), toPhone = key("NWL1 watch to phone")
        sendKey = side == .phone ? toWatch : toPhone
        openKey = side == .phone ? toPhone : toWatch
        self.lastSent = lastSent
        self.lastOpened = lastOpened
    }

    private static func nonce(_ counter: Data) -> AES.GCM.Nonce {
        try! AES.GCM.Nonce(data: Data(count: 4) + counter)
    }

    mutating func seal(_ body: Data, now: Date = Date()) -> Data {
        lastSent = max(UInt64(max(0, now.timeIntervalSince1970) * 1000), lastSent + 1)
        let counter = lastSent.bytes
        let box = try! AES.GCM.seal(body, using: sendKey, nonce: Self.nonce(counter),
                                    authenticating: Data([Wire.sealed]) + counter)
        return Data([Wire.sealed]) + counter + box.ciphertext + box.tag
    }

    mutating func open(_ raw: Data) -> Data? {
        let frame = Data(raw)
        guard frame.count > Wire.overhead, frame[0] == Wire.sealed else { return nil }
        let counter = Data(frame[1..<9])
        let value = UInt64(bigEndianBytes: counter)
        guard value > lastOpened,
              let box = try? AES.GCM.SealedBox(nonce: Self.nonce(counter),
                                               ciphertext: frame[9..<(frame.count - 16)],
                                               tag: frame[(frame.count - 16)...]),
              let body = try? AES.GCM.open(box, using: openKey,
                                           authenticating: Data([Wire.sealed]) + counter)
        else { return nil }
        lastOpened = value
        return body
    }
}

/// Linking: the watch commits to its key before it sees the iPhone's, then both show the same 6 digits.
/// Someone in between would have to match a code they can't predict.
enum Linking {
    static func commitment(watchKey: Data, salt: Data) -> Data {
        Data(SHA256.hash(data: watchKey + salt))
    }

    static func finish(mine: Curve25519.KeyAgreement.PrivateKey, theirs: Data,
                       phoneKey: Data, watchKey: Data, salt: Data) -> (secret: Data, code: String)? {
        guard let peer = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: theirs),
              let shared = try? mine.sharedSecretFromKeyAgreement(with: peer) else { return nil }
        let transcript = Data(SHA256.hash(data: Data("NWL1".utf8) + phoneKey + watchKey + salt))
        let key = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: transcript,
                                                 sharedInfo: Data("NWL1 link".utf8), outputByteCount: 32)
        let mac = Data(HMAC<SHA256>.authenticationCode(for: Data("NWL1 code".utf8), using: key))
        let number = UInt32(bigEndianBytes: mac.prefix(4)) % 1_000_000
        let digits = String(format: "%06u", number)
        return (key.withUnsafeBytes { Data($0) }, digits.prefix(3) + " " + digits.suffix(3))
    }
}

struct Alert: Equatable {
    var id: UInt32
    var date: Date
    var app: String
    var title: String
    var body: String

    /// Packs into at most `limit` bytes by shortening the text, never cutting a character in half.
    func packed(limit: Int) -> Data {
        var out = Data([Wire.Kind.alert.rawValue]) + id.bytes + UInt32(max(0, date.timeIntervalSince1970)).bytes
        let room = max(0, limit - out.count - 2)
        let appData = app.clipped(min(40, room / 4))
        let titleData = title.clipped(min(120, (room - appData.count) / 2))
        out.append(UInt8(appData.count)); out += appData
        out.append(UInt8(titleData.count)); out += titleData
        out += body.clipped(max(0, limit - out.count))
        return out
    }

    init(id: UInt32, date: Date, app: String, title: String, body: String) {
        self.id = id; self.date = date; self.app = app; self.title = title; self.body = body
    }

    init?(_ raw: Data) {
        let d = Data(raw)
        guard d.count >= 11, d[0] == Wire.Kind.alert.rawValue else { return nil }
        id = UInt32(bigEndianBytes: d[1..<5])
        date = Date(timeIntervalSince1970: TimeInterval(UInt32(bigEndianBytes: d[5..<9])))
        var at = 9
        func text() -> String? {
            guard at < d.count else { return nil }
            let end = at + 1 + Int(d[at])
            guard end <= d.count else { return nil }
            defer { at = end }
            return String(decoding: d[(at + 1)..<end], as: UTF8.self)
        }
        guard let a = text(), let t = text() else { return nil }
        app = a; title = t
        body = String(decoding: d[at...], as: UTF8.self)
    }
}

struct LinkStatus: Codable, Equatable {
    var v = Wire.version   // daemon version
    var sb = false         // SpringBoard part has reported in
    var cap = 0            // notifications captured
    var sent = 0           // sent to the watch
    var held = 0           // waiting for the app to open
    var bg = 0             // background alerts used since the app was last opened
}

extension String {
    func clipped(_ limit: Int) -> Data {
        if utf8.count <= limit { return Data(utf8) }
        guard limit > 3 else { return Data() }
        var out = Data()
        for ch in self {
            let bytes = Data(String(ch).utf8)
            if out.count + bytes.count > limit - 3 { break }
            out += bytes
        }
        return out + Data("…".utf8)
    }
}

extension FixedWidthInteger {
    var bytes: Data { withUnsafeBytes(of: bigEndian) { Data($0) } }
    init(bigEndianBytes data: Data) { self = data.reduce(0) { ($0 << 8) | Self($1) } }
}
