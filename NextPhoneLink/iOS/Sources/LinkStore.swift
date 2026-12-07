import Foundation
import SwiftUI
import CryptoKit
import Security
import UIKit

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
    @Published var mode = "Auto" { didSet { defaults.set(mode,forKey:"transport"); if mode != "USB" && mode != "Auto" {usb?.stop();usb=nil}; if mode != "Bluetooth" && mode != "Auto" {bluetooth?.stop();bluetooth=nil}; requestSync() } }
    @Published private(set) var diagnostic = ""
    @Published private(set) var fileRows:[TransferRow] = []
    @Published var fileMessage = ""
    @Published private(set) var syncFolderName = ""
    private var nextFolderScan=Date.distantPast
    private var transfers:FileTransfers?
    private var renameOffset:Int64=0
    private var nextRenameCheck=Date.distantPast
    private var nextDeletionCheck=Date.distantPast
    private var bluetooth: BluetoothLink?
    private var usb:UsbLink?
    private var session: URLSession?
    private var generation = UUID()
    private var inFlight = false
    private var syncAgain = false
    private var active = false
    private var foreground=false
    private var backgroundTask:UIBackgroundTaskIdentifier = .invalid
    private var backgroundDeadline:Task<Void,Never>?
    private var poll: Task<Void, Never>?
    private let account = "uk.zeshanbarvi.nextphonelink.pairing"
    private var pairingQuery: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account, kSecAttrService as String: "NextPhoneLink.pairing.v2", kSecAttrAccessGroup as String: MirrorSession.group] }
    private var legacyPairingQuery: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account] }

    init() {
        let stored = defaults.string(forKey:"transport") ?? "Auto"
        if !defaults.bool(forKey:"npl.usbFirstMigration.v1") {
            mode = stored == "USB" ? "Auto" : stored
            defaults.set(mode,forKey:"transport")
            defaults.set(true,forKey:"npl.usbFirstMigration.v1")
        } else {mode = ["Auto","USB","Bluetooth","Wi-Fi"].contains(stored) ? stored : "Auto"}
        device = defaults.string(forKey: "device") ?? UUID().uuidString.lowercased()
        defaults.set(device, forKey: "device")
        if FileManager.default.fileExists(atPath: file.path) {
            do { items = try JSONDecoder().decode(Envelope.self, from: Data(contentsOf: file)).items }
            catch { storageError = "Local data could not be read. Changes are disabled to protect it." }
        }
        restorePairing()
    }
    private func readPairing(_ key: [String: Any]) -> (OSStatus, String?) {
        var query = key
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let result = SecItemCopyMatching(query as CFDictionary, &value)
        let text = (value as? Data).flatMap { String(data: $0, encoding: .utf8) }
        return (result, text)
    }
    private func savePairing(_ code: String) -> OSStatus {
        let key = pairingQuery
        let data = Data(code.utf8)
        let update = SecItemUpdate(key as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecItemNotFound {
            var add = key
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(add as CFDictionary, nil)
        }
        return update
    }
    private func restorePairing() {
        guard pairing == nil else { return }
        let primary = readPairing(pairingQuery)
        if let code = primary.1, let pair = Pairing(code: code) { install(pair); return }
        // Keep the legacy credential until the migration is confirmed.
        let legacy = readPairing(legacyPairingQuery)
        if let code = legacy.1, let pair = Pairing(code: code) {
            let result = savePairing(code)
            install(pair)
            if result != errSecSuccess { diagnostic = "Saved legacy pairing restored; Keychain migration OSStatus \(result)." }
            return
        }
        if primary.0 != errSecItemNotFound || legacy.0 != errSecItemNotFound {
            status = "Saved pairing unavailable · retrying"
            diagnostic = "Keychain read: \(primary.0), \(legacy.0). Unlock the iPhone and reopen the app."
        }
    }
    private func install(_ pair: Pairing) {
        MirrorSession.revoke()
        bluetooth?.stop(); bluetooth = nil; usb?.stop();usb=nil
        session?.invalidateAndCancel(); generation = UUID(); inFlight = false; syncAgain = false; lastSync = nil
        pairing = pair
        renameOffset=0;nextRenameCheck = .distantPast;nextDeletionCheck = .distantPast
        do { transfers = try FileTransfers(token:pair.token); fileRows = transfers?.rows ?? []; syncFolderName=transfers?.syncFolder.lastPathComponent ?? "";nextFolderScan = .distantPast;fileMessage = "" } catch { transfers = nil; fileRows = []; fileMessage = error.localizedDescription }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8; config.timeoutIntervalForResource = 20
        config.allowsCellularAccess = false; config.urlCache = nil
        session = URLSession(configuration: config, delegate: PinDelegate(pin: pair.pin), delegateQueue: nil)
        status = "Connecting…"
    }
    func connect(_ code: String) -> Bool {
        guard let pair = Pairing(code: code) else { return false }
        let saved = savePairing(code.trimmingCharacters(in: .whitespacesAndNewlines))
        guard saved == errSecSuccess else { diagnostic = "Could not persist pairing (OSStatus \(saved))."; return false }
        guard let stored = readPairing(pairingQuery).1, Pairing(code: stored) != nil else { diagnostic = "Pairing storage verification failed."; return false }
        install(pair); requestSync(); return true
    }
    func disconnect() {
        MirrorSession.revoke()
        endBackgroundWindow()
        SecItemDelete(pairingQuery as CFDictionary); SecItemDelete(legacyPairingQuery as CFDictionary); usb?.stop();usb=nil; bluetooth?.stop(); bluetooth = nil; session?.invalidateAndCancel(); session = nil; generation = UUID(); inFlight = false; syncAgain = false
        pairing = nil; transfers = nil; syncFolderName="";fileRows = []; lastSync = nil; status = "Not paired"
    }
    private func endBackgroundWindow(){
        backgroundDeadline?.cancel();backgroundDeadline=nil
        if backgroundTask != .invalid {UIApplication.shared.endBackgroundTask(backgroundTask);backgroundTask = .invalid}
        if !foreground {active=false;syncAgain=false;if pairing != nil {status = "Paired · sync paused"}}
    }
    private func beginBackgroundWindow(){
        guard !foreground,pairing != nil,backgroundTask == .invalid else{return}
        backgroundTask=UIApplication.shared.beginBackgroundTask(withName:"Finish Next Phone Link transfer"){[weak self] in
            Task{@MainActor in self?.endBackgroundWindow()}
        }
        guard backgroundTask != .invalid else{active=false;return}
        active=true
        backgroundDeadline=Task{[weak self] in
            try? await Task.sleep(nanoseconds:18_000_000_000)
            if !Task.isCancelled{self?.endBackgroundWindow()}
        }
    }
    private func usbChanged(){
        guard pairing != nil,mode=="USB"||mode=="Auto" else{return}
        if usb?.isConnected==true {
            bluetooth?.yieldDiscoveryForUSB()
            if active{syncAgain=true;requestSync()}
        }
    }
    private func cable(for pairing:Pairing)->UsbLink {
        if let usb{return usb}
        let link=UsbLink(token:pairing.token,onChange:{[weak self] in self?.usbChanged()})
        usb=link
        return link
    }
    private func bluetoothChanged(){
        guard pairing != nil,mode=="Bluetooth" || mode=="Auto" else{return}
        if !foreground {beginBackgroundWindow()}
        requestSync()
    }
    func setActive(_ value: Bool) {
        foreground=value;poll?.cancel();poll=nil
        if !value {
            // Do not tear down an established BLE or cable session when switching apps.
            if pairing != nil{beginBackgroundWindow();if transfers?.hasPending==true{requestSync()}}
            else{active=false}
            return
        }
        if pairing == nil { restorePairing() }
        endBackgroundWindow();active=true;nextFolderScan = .distantPast;ReceiveNotifications.shared.prepare()
        if let pair=pairing,mode=="USB"||mode=="Auto" {try? cable(for:pair).start()}
        requestSync()
        poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds:1_000_000_000)
                if !Task.isCancelled{if self?.pairing == nil { self?.restorePairing() };self?.requestSync()}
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
    func queueFile(_ url:URL) async {
        guard let transfers else{fileMessage="Pair Windows first";return}
        do {fileMessage="Preparing file…";try await transfers.add(url);guard self.transfers === transfers else{return};fileRows=transfers.rows;fileMessage="Queued for Windows";requestSync()}
        catch{fileMessage=error.localizedDescription}
    }
    func renameLocalFile(_ id:String,to name:String) {
        guard let transfers else{return}
        do {try transfers.renameLocal(id,to:name);fileRows=transfers.rows;fileMessage="Local file renamed"}
        catch{fileMessage=error.localizedDescription}
    }
    func removeLocalFile(_ id:String) {
        guard let transfers else{return}
        do {try transfers.removeLocal(id);fileRows=transfers.rows;fileMessage="Local exported copy removed"}
        catch{fileMessage=error.localizedDescription}
    }
    private func exchange(_ payload:Data,pairing:Pairing,session:URLSession,run:UUID,preferred:String?=nil) async throws -> (Data,String) {
        guard active,generation==run else{throw CancellationError()}
        // Choose once per cycle. Never replay an ambiguous failed request on another transport.
        let chosen: String
        if let preferred {chosen = preferred}
        else if mode == "Auto" {
            let cable = cable(for:pairing)
            do {
                do {try cable.start()} catch {diagnostic = error.localizedDescription}
                for _ in 0..<12 {
                    if cable.isConnected {break}
                    try await Task.sleep(nanoseconds:100_000_000)
                    guard active,generation==run,mode=="Auto" else{throw CancellationError()}
                }
                chosen = cable.isConnected ? "USB" : "Bluetooth"
            }
        } else {chosen = mode}
        guard (mode=="Auto" ? (chosen=="USB" || chosen=="Bluetooth") : chosen==mode) else{throw CancellationError()}
        guard active,generation==run else{throw CancellationError()}
        if chosen=="USB" {
            return (try await cable(for:pairing).exchange(payload),"USB")
        }
        if chosen=="Wi-Fi" {return (try await wifiExchange(payload,pairing:pairing,session:session),"Wi-Fi")}
        if bluetooth==nil{bluetooth=BluetoothLink(token:pairing.token,onChange:{[weak self] in self?.bluetoothChanged()})}
        return (try await bluetooth!.exchange(payload),"Bluetooth")
    }
    func requestSync() {
        guard active, let pairing, let session, storageError == nil else { return }
        guard !inFlight else { syncAgain = true; return }
        inFlight = true; let run = generation
        Task {
            defer {
                if generation == run { inFlight = false; if syncAgain { syncAgain = false; requestSync() } else if !foreground && transfers?.hasPending != true {endBackgroundWindow()} }
            }
            do {
                if mode=="Auto"||mode=="USB" {try? cable(for:pairing).start()}
                let payload = try JSONEncoder().encode(Envelope(items: items))
                let (data,transport) = try await exchange(payload,pairing:pairing,session:session,run:run)
                guard generation == run else { return }
                let remote = try JSONDecoder().decode(Envelope.self, from: data)
                let next = LinkItem.merge(items, remote.items)
                if next != items && !persist(next) { status = "Storage error"; return }
                lastSync = Date(); status = "Connected · \(transport)"; diagnostic = ""
                if let transfers,active,generation==run {
                    if Date()>=nextFolderScan {
                        nextFolderScan=Date().addingTimeInterval(3)
                        do{try await transfers.scanFolder()}catch{fileMessage="Folder sync: "+error.localizedDescription}
                        guard active,generation==run else{return}
                        fileRows=transfers.rows
                    }
                    do {
                        if Date() >= nextDeletionCheck {
                            nextDeletionCheck=Date().addingTimeInterval(3)
                            do {
                                let (bytes,_)=try await exchange(JSONEncoder().encode(FileRequest(op:"deletions")),pairing:pairing,session:session,run:run,preferred:transport)
                                guard generation==run else{return}
                                let deletions=try JSONDecoder().decode(FileReply.self,from:bytes)
                                if deletions.error==nil {
                                    for offer in deletions.files ?? [] {
                                        guard generation==run,active else{return}
                                        do {
                                            try transfers.applyDeletion(offer)
                                            fileRows=transfers.rows
                                            let (ack,_)=try await exchange(JSONEncoder().encode(FileRequest(op:"deleteAck",id:offer.id,offer:offer)),pairing:pairing,session:session,run:run,preferred:transport)
                                            guard generation==run else{return}
                                            let result=try JSONDecoder().decode(FileReply.self,from:ack)
                                            if let error=result.error {fileMessage=error}
                                        } catch {fileMessage="Deletion sync: "+error.localizedDescription}
                                    }
                                }
                            }catch{if generation==run{fileMessage="Deletion sync: "+error.localizedDescription}}
                        }
                        if Date() >= nextRenameCheck {
                            do {
                                let (renameData,_)=try await exchange(JSONEncoder().encode(FileRequest(op:"renames",offset:renameOffset)),pairing:pairing,session:session,run:run,preferred:transport)
                                guard generation==run else{return}
                                let names=try JSONDecoder().decode(FileReply.self,from:renameData)
                                if names.error==nil {
                                    try transfers.applyRenames(names.files ?? [])
                                    renameOffset=max(0,names.offset);fileRows=transfers.rows
                                }
                            }catch{if generation==run{fileMessage="Rename sync: "+error.localizedDescription}}
                            nextRenameCheck=Date().addingTimeInterval(renameOffset==0 ? 8 : 1)
                        }
                        let batchStarted=Date()
                        for _ in 0..<48 {
                        guard active,generation==run else{return}
                        if mode=="Auto" && transport=="Bluetooth" && usb?.isConnected==true {syncAgain=true;break}
                        let request=try transfers.nextRequest(fast:transport != "Bluetooth")
                        let (reply,_)=try await exchange(JSONEncoder().encode(request),pairing:pairing,session:session,run:run,preferred:transport)
                        guard generation==run else{return}
                        try await transfers.apply(JSONDecoder().decode(FileReply.self,from:reply),to:request)
                        fileRows=transfers.rows
                        if request.op != "list" {fileMessage=""}
                        if !transfers.hasPending || Date().timeIntervalSince(batchStarted)>8 {break}
                        }
                        if transfers.hasPending && active {syncAgain=true}
                    } catch {if generation==run {fileMessage=error.localizedDescription;fileRows=transfers.rows;status="Paired · reconnecting";diagnostic=error.localizedDescription}}
                }
            } catch {
                if generation == run { status = "Paired · reconnecting"; diagnostic = error.localizedDescription }
            }
        }
    }
}
