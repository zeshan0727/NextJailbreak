// nwlinkd: the iPhone end of NextWatch Link.
// Runs outside SpringBoard so a Bluetooth problem can never cause a respring or safe mode.
import CoreBluetooth
import CryptoKit
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
signal(SIGPIPE, SIG_IGN)
umask(0o077)

// MARK: Files

/// The jailbreak root, taken from where this program is installed (<root>/usr/local/libexec/nwlinkd).
let root: String = {
    var size: UInt32 = 0
    _NSGetExecutablePath(nil, &size)
    var buffer = [CChar](repeating: 0, count: Int(size) + 1)
    guard _NSGetExecutablePath(&buffer, &size) == 0 else { return "" }
    let path = URL(fileURLWithPath: String(cString: buffer)).resolvingSymlinksInPath().path
    guard let cut = path.range(of: "/usr/local/libexec/", options: .backwards) else { return "" }
    return String(path[..<cut.lowerBound])
}()
let home = root + "/var/mobile/Library/NWLink" // short, because socket paths have a length limit
let logFile = home + "/link.log"

func log(_ text: String) {
    struct Clock { static let format: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MM-dd HH:mm:ss.SSS"; return f
    }() }
    let line = Clock.format.string(from: Date()) + "  " + text + "\n"
    if let size = (try? FileManager.default.attributesOfItem(atPath: logFile))?[.size] as? Int, size > 200_000 {
        try? FileManager.default.removeItem(atPath: logFile + ".old")
        try? FileManager.default.moveItem(atPath: logFile, toPath: logFile + ".old")
    }
    let fd = open(logFile, O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { return }
    _ = line.withCString { write(fd, $0, strlen($0)) }
    close(fd)
}

struct Saved: Codable {
    var secret: Data
    var lastSent: UInt64
    var lastOpened: UInt64
    static let path = home + "/link.json"
    static func load() -> Saved? {
        (try? Data(contentsOf: URL(fileURLWithPath: path))).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
    }
    func store() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        do { try data.write(to: URL(fileURLWithPath: Self.path), options: .atomic); chmod(Self.path, 0o600) }
        catch { log("could not save the link: \(error.localizedDescription)") }
    }
}

// MARK: Asking on the iPhone

func iPhoneIsLocked() -> Bool {
    var token: Int32 = 0, state: UInt64 = 0
    guard notify_register_check("com.apple.springboard.lockstate", &token) == 0 else { return true }
    defer { notify_cancel(token) }
    guard notify_get_state(token, &state) == 0 else { return true }
    return state != 0
}

enum Prompt {
    typealias Create = @convention(c) (UnsafeRawPointer?, Double, UInt, UnsafeMutablePointer<Int32>, UnsafeRawPointer) -> UnsafeMutableRawPointer?
    typealias Receive = @convention(c) (UnsafeMutableRawPointer, Double, UnsafeMutablePointer<UInt>) -> Int32

    static func ask(title: String, message: String, done: @escaping (Bool) -> Void) {
        let any = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let c = dlsym(any, "CFUserNotificationCreate"), let r = dlsym(any, "CFUserNotificationReceiveResponse") else {
            log("no way to show a prompt"); return done(false)
        }
        let create = unsafeBitCast(c, to: Create.self), receive = unsafeBitCast(r, to: Receive.self)
        let fields: NSDictionary = ["AlertHeader": title, "AlertMessage": message,
                                    "DefaultButtonTitle": "Don't Allow", "AlternateButtonTitle": "Allow",
                                    "SBUserNotificationDismissOnLock": true]
        DispatchQueue.global().async {
            var error: Int32 = 0, response: UInt = 0
            let note = withExtendedLifetime(fields) {
                create(nil, 60, 0, &error, UnsafeRawPointer(Unmanaged.passUnretained(fields).toOpaque()))
            }
            guard let note else { log("prompt failed, error \(error)"); return DispatchQueue.main.async { done(false) } }
            let result = receive(note, 60, &response)
            Unmanaged<AnyObject>.fromOpaque(note).release()
            // 0 = Don't Allow, 1 = Allow, 3 = timed out or dismissed
            DispatchQueue.main.async { done(result == 0 && response & 3 == 1) }
        }
    }
}

// MARK: Bluetooth

final class Link: NSObject, CBPeripheralManagerDelegate {
    private var manager: CBPeripheralManager!
    private let events = CBMutableCharacteristic(type: CBUUID(string: Wire.events), properties: [.indicate], value: nil, permissions: [])
    private let commands = CBMutableCharacteristic(type: CBUUID(string: Wire.commands), properties: [.write], value: nil, permissions: [.writeable])

    private var channel: Channel?
    private var watch: CBCentral?          // subscribed
    private var trusted = false            // proved it holds the key since subscribing
    private var foreground = false
    private var queue: [Data] = []
    private var held: [Alert] = []
    private var lastBackground = Date.distantPast
    private var status = LinkStatus()

    // Linking in progress
    private struct Attempt { let central: UUID; let commitment: Data; let key: Curve25519.KeyAgreement.PrivateKey; let started: Date }
    private var attempt: Attempt?
    private var prompting = false
    private var quietUntil = Date.distantPast

    override init() {
        super.init()
        if let s = Saved.load(), s.secret.count == 32 {
            channel = Channel(secret: s.secret, side: .phone, lastSent: s.lastSent, lastOpened: s.lastOpened)
            secret = s.secret
        }
        log("nwlinkd \(Wire.version) started, linked: \(channel != nil), permission: \(CBManager.authorization.rawValue)")
        manager = CBPeripheralManager(delegate: self, queue: .main, options: [CBPeripheralManagerOptionShowPowerAlertKey: false])
    }

    private var secret = Data()
    private func save() {
        guard let channel else { return }
        Saved(secret: secret, lastSent: channel.lastSent, lastOpened: channel.lastOpened).store()
    }

    // MARK: Alerts in

    func springBoardIsUp() { status.sb = true; log("SpringBoard part loaded"); sendStatus() }

    func deliver(_ alert: Alert, captured: Bool) {
        if captured { status.cap += 1 }
        guard channel != nil else { return }
        guard watch != nil, trusted else { return hold(alert) }
        if !foreground {
            // watchOS wakes the app five times, then stops until it is opened. Keep the rest for then,
            // and leave a gap so one busy chat doesn't use them all.
            guard status.bg < 5, Date().timeIntervalSince(lastBackground) >= 20 else { return hold(alert) }
            status.bg += 1
            lastBackground = Date()
        }
        send(alert)
    }

    private func hold(_ alert: Alert) {
        held.append(alert)
        if held.count > 10 { held.removeFirst() }
        status.held = held.count
    }

    private func send(_ alert: Alert) {
        let room = (watch?.maximumUpdateValueLength ?? 20) - Wire.overhead
        guard room > 24 else { return log("packet too small: \(room)") }
        status.sent += 1
        log("alert \(alert.id) to the watch, \(foreground ? "app open" : "background \(status.bg) of 5")")
        sendSealed(alert.packed(limit: min(room, 480)))
    }

    private func sendStatus() {
        guard watch != nil, trusted, foreground else { return }
        status.held = held.count
        if let json = try? JSONEncoder().encode(status) { sendSealed(Data([Wire.Kind.status.rawValue]) + json) }
    }

    // MARK: Sending

    private func sendSealed(_ body: Data) {
        guard var c = channel else { return }
        let frame = c.seal(body)
        channel = c
        save()
        push(frame)
    }

    private func sendStep(_ step: Wire.Step, _ body: Data = Data()) { push(Data([Wire.plain, step.rawValue]) + body) }

    private func push(_ frame: Data) { queue.append(frame); pump() }

    private func pump() {
        guard let watch else { queue.removeAll(); return }
        while let next = queue.first {
            guard manager.updateValue(next, for: events, onSubscribedCentrals: [watch]) else { return }
            queue.removeFirst()
        }
    }

    // MARK: Commands from the watch

    private func handle(_ frame: Data, from central: CBCentral) {
        guard let first = frame.first else { return }
        if first == Wire.plain { return link(frame, from: central) }
        guard var c = channel else { return sendStep(.relink) }
        guard let body = c.open(frame), let kind = body.first.flatMap(Wire.Kind.init) else {
            log("refused a command that didn't decrypt")
            return
        }
        channel = c
        save()
        if watch?.identifier != central.identifier {
            // It holds the key, so it is the watch, back under a new Bluetooth address.
            guard events.subscribedCentrals?.contains(where: { $0.identifier == central.identifier }) == true else { return }
            watch = central; queue.removeAll()
        }
        trusted = true
        switch kind {
        case .hello:
            foreground = body.count > 1 && body[1] == 1
            log("watch app is \(foreground ? "open" : "in the background"), packet \(central.maximumUpdateValueLength)")
            if foreground {
                status.bg = 0
                let waiting = held
                held.removeAll()
                waiting.forEach(send)
                sendStatus()
            }
        case .ring:
            log("ring requested by the watch")
            notify_post("com.nextsolution.nextwatchlink.ring")
            sendSealed(Data([Wire.Kind.rang.rawValue]))
        case .test:
            log("test alert in 10 seconds")
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
                self?.deliver(Alert(id: .random(in: 1...UInt32.max), date: Date(), app: "NextWatch Link", title: "Test alert",
                                    body: "Sent by your iPhone at \(time)."), captured: false)
            }
        case .unlink:
            log("unlinked by the watch")
            forget()
        default: break
        }
    }

    func forget() {
        channel = nil; secret = Data(); trusted = false; held.removeAll(); attempt = nil
        try? FileManager.default.removeItem(atPath: Saved.path)
    }

    // MARK: Linking

    private func link(_ frame: Data, from central: CBCentral) {
        guard frame.count >= 2, let step = Wire.Step(rawValue: frame[1]), watch?.identifier == central.identifier else { return }
        let body = Data(frame.dropFirst(2))
        switch step {
        case .commit where body.count == 32:
            guard !prompting, Date() > quietUntil else { return sendStep(.busy) }
            guard !iPhoneIsLocked() else { return sendStep(.locked) }
            let key = Curve25519.KeyAgreement.PrivateKey()
            attempt = Attempt(central: central.identifier, commitment: body, key: key, started: Date())
            sendStep(.phoneKey, key.publicKey.rawRepresentation)
        case .reveal where body.count == 48:
            guard let a = attempt, a.central == central.identifier, !prompting, Date().timeIntervalSince(a.started) < 30 else { return }
            attempt = nil
            let watchKey = Data(body.prefix(32)), salt = Data(body.suffix(16))
            guard Linking.commitment(watchKey: watchKey, salt: salt) == a.commitment,
                  let done = Linking.finish(mine: a.key, theirs: watchKey, phoneKey: a.key.publicKey.rawRepresentation, watchKey: watchKey, salt: salt)
            else { log("link attempt didn't check out"); return sendStep(.declined) }
            prompting = true
            log("asking to link a watch")
            let replacing = channel != nil ? " This replaces the watch linked now." : ""
            Prompt.ask(title: "Link Apple Watch?", message: "Allow only if your watch shows\n\(done.code)\n\nIt will receive this iPhone's notifications.\(replacing)") { [weak self] yes in
                guard let self else { return }
                self.prompting = false
                self.quietUntil = Date().addingTimeInterval(yes ? 5 : 30)
                guard self.watch?.identifier == central.identifier else { return log("the watch left before linking finished") }
                guard yes, !iPhoneIsLocked() else { log("linking declined"); return self.sendStep(.declined) }
                self.secret = done.secret
                self.channel = Channel(secret: done.secret, side: .phone)
                self.held.removeAll()
                self.status.bg = 0
                log("linked")
                self.sendSealed(Data([Wire.Kind.paired.rawValue]))
            }
        default: break
        }
    }

    // MARK: CBPeripheralManagerDelegate

    func peripheralManagerDidUpdateState(_ p: CBPeripheralManager) {
        log("Bluetooth state \(p.state.rawValue) (5 is on), permission \(CBManager.authorization.rawValue)")
        watch = nil; trusted = false; foreground = false; queue.removeAll()
        guard p.state == .poweredOn else { return }
        p.removeAllServices()
        let service = CBMutableService(type: CBUUID(string: Wire.service), primary: true)
        service.characteristics = [events, commands]
        p.add(service)
    }

    func peripheralManager(_ p: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error { return log("service not added: \(error.localizedDescription)") }
        p.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [service.uuid]])
    }

    func peripheralManagerDidStartAdvertising(_ p: CBPeripheralManager, error: Error?) {
        log(error.map { "advertising failed: \($0.localizedDescription)" } ?? "advertising")
    }

    func peripheralManager(_ p: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        // A linked watch that is still connected keeps its place; anything else in range can't push it out.
        if let watch, watch.identifier != central.identifier, trusted { return log("a second device subscribed and was ignored") }
        log("a watch connected, packet \(central.maximumUpdateValueLength)")
        watch = central; trusted = false; foreground = false; queue.removeAll()
        p.setDesiredConnectionLatency(.low, for: central)
    }

    func peripheralManager(_ p: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        guard watch?.identifier == central.identifier else { return }
        log("the watch disconnected")
        watch = nil; trusted = false; foreground = false; queue.removeAll()
        if !p.isAdvertising { p.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: Wire.service)]]) }
    }

    func peripheralManagerIsReady(toUpdateSubscribers p: CBPeripheralManager) { pump() }

    func peripheralManager(_ p: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        guard let first = requests.first else { return }
        var frame = Data()
        for r in requests {
            guard r.characteristic.uuid == commands.uuid, r.offset == frame.count, let v = r.value, frame.count + v.count <= 512 else {
                return p.respond(to: first, withResult: .invalidOffset)
            }
            frame += v
        }
        p.respond(to: first, withResult: .success)
        handle(frame, from: first.central)
    }
}

// MARK: SpringBoard side

/// SpringBoard connects, writes one JSON object and closes.
final class Inbox {
    private var source: DispatchSourceRead?
    private let work = DispatchQueue(label: "nwlink.inbox")
    static let path = home + "/s"

    init(_ onMessage: @escaping ([String: Any]) -> Void) {
        unlink(Self.path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let limit = MemoryLayout.size(ofValue: address.sun_path)
        guard fd >= 0, Self.path.utf8.count < limit else { log("socket path too long: \(Self.path.utf8.count)"); return }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Self.path.utf8) }
        let ok = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0, listen(fd, 16) == 0 else { log("socket failed, errno \(errno)"); return }
        chmod(Self.path, 0o600)
        let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: work)
        s.setEventHandler {
            let peer = accept(fd, nil, nil)
            guard peer >= 0 else { return }
            defer { close(peer) }
            var wait = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(peer, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
            var data = Data(), chunk = [UInt8](repeating: 0, count: 4096)
            while data.count < 65_536 {
                let n = read(peer, &chunk, chunk.count)
                if n <= 0 { break }
                data += chunk[0..<n]
            }
            if let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                DispatchQueue.main.async { onMessage(message) }
            }
        }
        s.resume()
        source = s
    }
}

guard !root.isEmpty else { print("nwlinkd: can't find its own folder"); exit(1) }
try? FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
let bluetooth = Link()
var nextID = UInt32.random(in: 1...0x7fff_ffff)
let inbox = Inbox { m in
    switch m["type"] as? String {
    case "hello": bluetooth.springBoardIsUp()
    case "alert":
        nextID &+= 1
        bluetooth.deliver(Alert(id: nextID, date: Date(timeIntervalSince1970: m["time"] as? Double ?? Date().timeIntervalSince1970),
                           app: m["app"] as? String ?? "", title: m["title"] as? String ?? "", body: m["body"] as? String ?? ""), captured: true)
    default: break
    }
}
var forgetToken: Int32 = 0
notify_register_dispatch("com.nextsolution.nextwatchlink.forget", &forgetToken, .main) { _ in
    log("unlinked from Settings")
    bluetooth.forget()
}
dispatchMain()
