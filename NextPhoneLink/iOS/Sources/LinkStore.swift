import Foundation
import SwiftUI
import CryptoKit
import Security

final class PinDelegate: NSObject, URLSessionDelegate {
    let pin: String
    init(pin: String) { self.pin = pin }
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let cert = SecTrustGetCertificateAtIndex(trust, 0) else {
            completionHandler(.cancelAuthenticationChallenge, nil); return
        }
        let digest = SHA256.hash(data: SecCertificateCopyData(cert) as Data).map { String(format: "%02x", $0) }.joined()
        guard digest == pin else { completionHandler(.cancelAuthenticationChallenge, nil); return }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

@MainActor final class LinkStore: ObservableObject {
    @Published private(set) var items: [LinkItem] = []
    @Published private(set) var pairing: Pairing?
    @Published private(set) var status = "Not paired"
    @Published private(set) var lastSync: Date?
    @Published private(set) var storageError: String?
    private let defaults = UserDefaults.standard
    private let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("items.json")
    private var device = ""
    @Published var mode = "Bluetooth" { didSet { defaults.set(mode,forKey:"transport"); requestSync() } }
    @Published private(set) var diagnostic = ""
    private var bluetooth: BluetoothLink?
    private var session: URLSession?
    private var generation = UUID()
    private var inFlight = false
    private var syncAgain = false
    private var active = false
    private var poll: Task<Void, Never>?
    private let account = "uk.zeshanbarvi.nextphonelink.pairing"

    init() {
        mode = defaults.string(forKey:"transport") ?? "Bluetooth"
        device = defaults.string(forKey: "device") ?? UUID().uuidString.lowercased()
        defaults.set(device, forKey: "device")
        if FileManager.default.fileExists(atPath: file.path) {
            do { items = try JSONDecoder().decode(Envelope.self, from: Data(contentsOf: file)).items }
            catch { storageError = "Local data could not be read. Changes are disabled to protect it." }
        }
        var result: CFTypeRef?
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account, kSecReturnData as String: true]
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
           let code = String(data: data, encoding: .utf8), let pair = Pairing(code: code) { install(pair) }
    }
    private func install(_ pair: Pairing) {
        bluetooth?.stop(); bluetooth = nil
        session?.invalidateAndCancel(); generation = UUID(); inFlight = false; syncAgain = false; lastSync = nil
        pairing = pair
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4; config.timeoutIntervalForResource = 7
        config.allowsCellularAccess = false; config.urlCache = nil
        session = URLSession(configuration: config, delegate: PinDelegate(pin: pair.pin), delegateQueue: nil)
        status = "Connecting…"
    }
    func connect(_ code: String) -> Bool {
        guard let pair = Pairing(code: code) else { return false }
        let key: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account]
        let data = Data(code.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        let update = SecItemUpdate(key as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecItemNotFound {
            var add = key; add[kSecValueData as String] = data; add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { status = "Could not save pairing"; return false }
        } else if update != errSecSuccess { status = "Could not save pairing"; return false }
        install(pair); requestSync(); return true
    }
    func disconnect() {
        let key: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account]
        SecItemDelete(key as CFDictionary); bluetooth?.stop(); bluetooth = nil; session?.invalidateAndCancel(); session = nil; generation = UUID(); inFlight = false; syncAgain = false
        pairing = nil; lastSync = nil; status = "Not paired"
    }
    func setActive(_ value: Bool) {
        active = value; poll?.cancel(); poll = nil
        guard value else { bluetooth?.stop(); bluetooth = nil; return }
        poll = Task { [weak self] in
            while !Task.isCancelled {
                self?.requestSync()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }
    var visible: [LinkItem] { items.filter { !$0.deleted }.sorted { $0.revision == $1.revision ? $0.id < $1.id : $0.revision > $1.revision } }
    private func persist(_ next: [LinkItem]) -> Bool {
        guard storageError == nil else { return false }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Envelope(items: next)).write(to: file, options: .atomic)
            items = next; return true
        } catch { storageError = "Could not save local data: \(error.localizedDescription)"; return false }
    }
    @discardableResult func save(text: String, id: String? = nil, deleted: Bool = false) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard deleted || (!trimmed.isEmpty && trimmed.utf8.count <= 4096) else { return false }
        guard items.count < 1000 || id != nil else { status = "Item limit reached"; return false }
        let revision = (items.map(\.revision).max() ?? 0) + 1
        let change = LinkItem(id: id ?? UUID().uuidString.lowercased(), text: deleted ? "" : trimmed, revision: revision, author: device, deleted: deleted)
        if persist(LinkItem.merge(items, [change])) { requestSync(); return true }
        return false
    }
    private func wifiExchange(_ payload:Data,pairing:Pairing,session:URLSession) async throws -> Data {
        var request = URLRequest(url:pairing.url)
        request.httpMethod = "POST";request.setValue("Bearer \(pairing.token)",forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type");request.httpBody = payload
        let (data,response) = try await session.data(for:request)
        guard let http = response as? HTTPURLResponse,http.statusCode == 200 else { throw BluetoothLink.Failure(message:"Wi-Fi sync rejected; check pairing") }
        return data
    }
    func requestSync() {
        guard active, let pairing, let session, storageError == nil else { return }
        guard !inFlight else { syncAgain = true; return }
        inFlight = true; let run = generation
        Task {
            defer {
                if generation == run { inFlight = false; if syncAgain { syncAgain = false; requestSync() } }
            }
            do {
                let payload = try JSONEncoder().encode(Envelope(items: items))
                let data: Data
                let transport: String
                if mode == "Wi-Fi" || mode == "Auto" {
                    do {
                        data = try await wifiExchange(payload, pairing: pairing, session: session)
                        transport = "Wi-Fi"
                    } catch {
                        guard mode == "Auto", generation == run else { throw error }
                        diagnostic = "Wi-Fi: \(error.localizedDescription)"
                        if bluetooth == nil { bluetooth = BluetoothLink(token:pairing.token) }
                        data = try await bluetooth!.exchange(payload)
                        transport = "Bluetooth"
                    }
                } else {
                    if bluetooth == nil { bluetooth = BluetoothLink(token:pairing.token) }
                    status = "Connecting · Bluetooth"
                    data = try await bluetooth!.exchange(payload)
                    transport = "Bluetooth"
                }
                guard generation == run else { return }
                let remote = try JSONDecoder().decode(Envelope.self, from: data)
                let next = LinkItem.merge(items, remote.items)
                if next != items && !persist(next) { status = "Storage error"; return }
                lastSync = Date(); status = "Connected · \(transport)"; diagnostic = ""
            } catch {
                if generation == run { status = "Offline · retrying"; diagnostic = error.localizedDescription }
            }
        }
    }
}
