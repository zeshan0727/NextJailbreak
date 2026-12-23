import CryptoKit
import Foundation

var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "ok   " : "FAIL ", name); if !ok { failures += 1 } }

// Linking gives both sides the same secret and code.
let w = Curve25519.KeyAgreement.PrivateKey(), p = Curve25519.KeyAgreement.PrivateKey()
let salt = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
let wk = w.publicKey.rawRepresentation, pk = p.publicKey.rawRepresentation
let a = Linking.finish(mine: w, theirs: pk, phoneKey: pk, watchKey: wk, salt: salt)!
let b = Linking.finish(mine: p, theirs: wk, phoneKey: pk, watchKey: wk, salt: salt)!
check(a.secret == b.secret && a.code == b.code && a.code.count == 7, "same secret and code")
let m = Curve25519.KeyAgreement.PrivateKey(), mk = m.publicKey.rawRepresentation
let evil = Linking.finish(mine: m, theirs: wk, phoneKey: mk, watchKey: wk, salt: salt)!
check(evil.secret != a.secret, "someone in between gets another secret")

// Sealing.
var phone = Channel(secret: a.secret, side: .phone), watch = Channel(secret: a.secret, side: .watch)
let f1 = phone.seal(Data("hello".utf8)), f2 = phone.seal(Data("again".utf8))
check(f1.count == 5 + Wire.overhead, "frame overhead")
check(watch.open(f1) == Data("hello".utf8), "opens")
check(watch.open(f1) == nil, "a replay is refused")
var bent = f2; bent[12] ^= 1
check(watch.open(bent) == nil, "a changed frame is refused")
check(watch.open(f2) == Data("again".utf8), "a good frame still opens after a bad one")
check(phone.open(f2) == nil, "a frame can't be reflected")
let old = phone.lastSent
_ = phone.seal(Data([1]), now: Date(timeIntervalSince1970: 1000))
check(phone.lastSent == old + 1, "counter goes up when the clock goes back")
var stranger = Channel(secret: evil.secret, side: .watch)
check(stranger.open(phone.seal(Data([1]))) == nil, "another key can't open")

// Alerts, including Arabic, Urdu and emoji, at small and large packet sizes.
let samples = [Alert(id: 7, date: Date(timeIntervalSince1970: 1_798_000_000), app: "WhatsApp", title: "Khuram", body: "See you at 5"),
               Alert(id: 8, date: Date(timeIntervalSince1970: 1_798_000_001), app: "الرسائل", title: "بنك قطر الوطني", body: String(repeating: "تم خصم مبلغ 👨‍👩‍👧 ", count: 60)),
               Alert(id: 9, date: Date(timeIntervalSince1970: 1_798_000_002), app: "", title: "", body: "")]
for s in samples {
    for limit in [20 - 0, 100, 157, 487] {
        let d = s.packed(limit: limit)
        let back = Alert(d)
        check(d.count <= max(limit, 11) && back?.id == s.id && back?.date == s.date
              && !(back!.body + back!.title + back!.app).contains("\u{FFFD}"), "alert \(s.id) in \(limit) bytes (\(d.count))")
    }
}
check(Alert(samples[0].packed(limit: 157)) == samples[0], "a short alert survives whole")
for n in 0..<40 { _ = Alert(Data([0x11] + (0..<n).map { _ in UInt8.random(in: 0...255) })) }
check(true, "random alert bytes don't crash")
let st = try! JSONEncoder().encode(LinkStatus(sb: true, cap: 9999, sent: 9999, held: 10, bg: 5))
check(st.count + 1 + Wire.overhead <= 182, "status fits one packet (\(st.count))")
exit(failures == 0 ? 0 : 1)
