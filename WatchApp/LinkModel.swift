import CoreBluetooth
import CryptoKit
import Foundation
import Security
import UserNotifications
import WatchKit

/// The watch end of the link: finds the iPhone, links once, then turns each alert into a watch notification.
final class LinkModel: NSObject, ObservableObject {
    static let shared = LinkModel()

    enum Phase: Equatable { case bluetoothOff, noPermission, notLinked, searching, connecting, connected }
    @Published private(set) var phase = Phase.searching
    @Published private(set) var code: String?
    @Published private(set) var note: String?
    @Published private(set) var alerts: [Alert] = []
    @Published private(set) var status: LinkStatus?
    @Published private(set) var log: [String] = []
    @Published private(set) var linked = false

    private let service = CBUUID(string: Wire.service)
    private var central: CBCentralManager!
    private var phone: CBPeripheral?
    private var events: CBCharacteristic?
    private var commands: CBCharacteristic?
    private var channel: Channel?
    private var active = false
    private var linking = false
    private var key: Curve25519.KeyAgreement.PrivateKey?
    private var salt = Data()
    private var pendingSecret: Data?

    private override init() {
        super.init()
        if let secret = Vault.load() {
            let d = UserDefaults.standard
            channel = Channel(secret: secret, side: .watch,
                              lastSent: UInt64(d.string(forKey: "sent") ?? "") ?? 0,
                              lastOpened: UInt64(d.string(forKey: "opened") ?? "") ?? 0)
        }
        linked = channel != nil
        say("app \(Wire.version) started, linked: \(linked)")
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: From the screen

    func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        say(on ? "app open" : "app in the background")
        if on, phone == nil { search() }
        sendHello()
    }

    func startLinking() {
        note = nil; code = nil; linking = true
        say("link requested")
        if phone?.state == .connected, events?.isNotifying == true { sendCommitment() } else { search() }
    }

    func cancelLinking() { linking = false; code = nil; key = nil; pendingSecret = nil; refreshPhase() }

    func ring() { say("ring sent"); send(.ring) }
    func test() { note = "Lower your wrist. The alert comes in 10 seconds."; send(.test) }

    func unlink() {
        send(.unlink)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self.forget(); self.note = nil }
    }

    private func forget() {
        Vault.delete()
        channel = nil; linked = false; status = nil; alerts.removeAll()
        refreshPhase()
    }

    // MARK: Finding the iPhone

    private func search() {
        guard central.state == .poweredOn, linked || linking else { return refreshPhase() }
        if let phone, phone.state != .disconnected { return }
        if let id = UserDefaults.standard.string(forKey: "phone").flatMap(UUID.init(uuidString:)),
           let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            phone = known
            known.delegate = self
            central.connect(known)
        }
        // Also scan: an iPhone changes its Bluetooth address, so the saved one may never answer.
        central.scanForPeripherals(withServices: [service])
        refreshPhase()
    }

    private func refreshPhase() {
        switch central.state {
        case .poweredOn:
            if !linked && !linking { phase = .notLinked }
            else if commands != nil, phone?.state == .connected { phase = .connected }
            else if phone?.state == .connected { phase = .connecting }
            else { phase = .searching }
        case .unauthorized: phase = .noPermission
        default: phase = .bluetoothOff
        }
    }

    private func dropPhone() { events = nil; commands = nil; refreshPhase() }

    // MARK: Sending

    private func send(_ kind: Wire.Kind, _ extra: Data = Data()) {
        guard var c = channel else { return }
        let frame = c.seal(Data([kind.rawValue]) + extra)
        channel = c
        saveCounters()
        write(frame)
    }

    private func sendHello() { if linked, commands != nil { send(.hello, Data([active ? 1 : 0])) } }

    private func write(_ frame: Data) {
        guard let phone, let commands, phone.state == .connected else {
            note = "Not connected to the iPhone."
            return
        }
        phone.writeValue(frame, for: commands, type: .withResponse)
    }

    private func saveCounters() {
        guard let channel else { return }
        UserDefaults.standard.set(String(channel.lastSent), forKey: "sent")
        UserDefaults.standard.set(String(channel.lastOpened), forKey: "opened")
    }

    // MARK: Linking

    private func sendCommitment() {
        let k = Curve25519.KeyAgreement.PrivateKey()
        key = k
        salt = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        write(Data([Wire.plain, Wire.Step.commit.rawValue]) + Linking.commitment(watchKey: k.publicKey.rawRepresentation, salt: salt))
    }

    private func handleStep(_ frame: Data) {
        guard frame.count >= 2, let step = Wire.Step(rawValue: frame[1]) else { return }
        switch step {
        case .phoneKey where frame.count == 34 && linking:
            guard let key else { return }
            let mine = key.publicKey.rawRepresentation, theirs = Data(frame[2...])
            self.key = nil
            guard let done = Linking.finish(mine: key, theirs: theirs, phoneKey: theirs, watchKey: mine, salt: salt) else { return stopLinking("That didn't work. Try again.") }
            pendingSecret = done.secret
            code = done.code
            write(Data([Wire.plain, Wire.Step.reveal.rawValue]) + mine + salt)
        case .declined: stopLinking("Not allowed on the iPhone.")
        case .busy: stopLinking("Wait half a minute, then try again.")
        case .locked: stopLinking("Unlock the iPhone first, then try again.")
        case .relink:
            say("the iPhone no longer knows this watch")
            if !linking { forget(); note = "The iPhone was unlinked. Link it again." }
        default: break
        }
    }

    private func stopLinking(_ message: String) { say(message); cancelLinking(); note = message }

    // MARK: Receiving

    private func receive(_ raw: Data) {
        let frame = Data(raw)
        if frame.first == Wire.plain { return handleStep(frame) }
        if let secret = pendingSecret {
            var fresh = Channel(secret: secret, side: .watch)
            if fresh.open(frame)?.first == Wire.Kind.paired.rawValue {
                Vault.save(secret)
                channel = fresh
                saveCounters()
                linked = true
                if let phone { UserDefaults.standard.set(phone.identifier.uuidString, forKey: "phone") }
                WKInterfaceDevice.current().play(.success)
                say("linked")
                cancelLinking()
                sendHello()
                return
            }
        }
        guard var c = channel, let body = c.open(frame), let kind = body.first.flatMap(Wire.Kind.init) else { return say("a message didn't decrypt") }
        channel = c
        saveCounters()
        switch kind {
        case .alert:
            guard let alert = Alert(body) else { return }
            say("alert \(alert.id), \(active ? "app open" : "in the background")")
            alerts.insert(alert, at: 0)
            if alerts.count > 20 { alerts.removeLast() }
            show(alert)
        case .status: status = try? JSONDecoder().decode(LinkStatus.self, from: body.dropFirst())
        case .rang: note = "Ringing your iPhone."
        default: break
        }
    }

    private func show(_ alert: Alert) {
        let content = UNMutableNotificationContent()
        content.title = alert.title.isEmpty ? alert.app : alert.title
        if !alert.title.isEmpty { content.subtitle = alert.app }
        content.body = alert.body
        content.sound = .default
        content.threadIdentifier = alert.app
        content.categoryIdentifier = "alert"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "nwl-\(alert.id)", content: content, trigger: nil)) { error in
            if let error { DispatchQueue.main.async { self.say("notification failed: \(error.localizedDescription)") } }
        }
    }

    func say(_ text: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        log.append(f.string(from: Date()) + " " + text)
        if log.count > 80 { log.removeFirst(log.count - 80) }
    }
}

extension LinkModel: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        say("Bluetooth state \(c.state.rawValue) (5 is on)")
        if c.state != .poweredOn { phone = nil; dropPhone() }
        search()
    }

    func centralManager(_ c: CBCentralManager, didDiscover found: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        if let phone, phone.state == .connected { return c.stopScan() }
        if let phone, phone.identifier != found.identifier { c.cancelPeripheralConnection(phone) }
        say("found the iPhone, signal \(rssi)")
        c.stopScan()
        phone = found
        found.delegate = self
        c.connect(found)
        refreshPhase()
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        guard p.identifier == phone?.identifier else { return c.cancelPeripheralConnection(p) }
        say("connected")
        c.stopScan()
        p.discoverServices([service])
        refreshPhase()
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard p.identifier == phone?.identifier else { return }
        say("connection failed: \(error?.localizedDescription ?? "unknown")")
        phone = nil; dropPhone(); search()
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p.identifier == phone?.identifier else { return }
        say("disconnected: \(error?.localizedDescription ?? "closed")")
        phone = nil; dropPhone()
        if code != nil || pendingSecret != nil { stopLinking("The connection dropped. Try again.") }
        search()
    }
}

extension LinkModel: CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == service }) else {
            say("the iPhone's service is missing")
            return central.cancelPeripheralConnection(p)
        }
        p.discoverCharacteristics(nil, for: s)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        events = s.characteristics?.first { $0.uuid == CBUUID(string: Wire.events) }
        commands = s.characteristics?.first { $0.uuid == CBUUID(string: Wire.commands) }
        guard let events, commands != nil else { return say("the iPhone's service is incomplete") }
        p.setNotifyValue(true, for: events)
        refreshPhase()
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if let error { return say("couldn't subscribe: \(error.localizedDescription)") }
        guard c.isNotifying else { return }
        say("listening")
        if linked { UserDefaults.standard.set(p.identifier.uuidString, forKey: "phone") }
        if linking { sendCommitment() } else { sendHello() }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        if let error = error as? CBError {
            switch error.code {
            case .leGattNearBackgroundNotificationLimit: say("one background alert left")
            case .leGattExceededBackgroundNotificationLimit: say("background alerts used up"); note = "Background alerts were used up."
            default: say("receive error: \(error.localizedDescription)")
            }
        } else if let error { say("receive error: \(error.localizedDescription)") }
        // A value can arrive together with a limit warning. An old one is refused by its counter.
        if let value = c.value, !value.isEmpty { receive(value) }
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        if let error { say("send failed: \(error.localizedDescription)"); note = "The iPhone didn't get that." }
    }

    func peripheral(_ p: CBPeripheral, didModifyServices gone: [CBService]) {
        say("the iPhone's helper restarted")
        dropPhone()
        p.discoverServices([service])
    }
}

/// The link key, readable after the first unlock so background alerts can be opened.
enum Vault {
    private static let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                              kSecAttrService as String: "nextwatchlink", kSecAttrAccount as String: "key"]
    static func load() -> Data? {
        var out: CFTypeRef?
        let query = base.merging([kSecReturnData as String: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return (out as? Data).flatMap { $0.count == 32 ? $0 : nil }
    }
    static func save(_ data: Data) {
        delete()
        let item = base.merging([kSecValueData as String: data,
                                 kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        let result = SecItemAdd(item as CFDictionary, nil)
        if result != errSecSuccess { LinkModel.shared.say("couldn't save the key: \(result)") }
    }
    static func delete() { SecItemDelete(base as CFDictionary) }
}
