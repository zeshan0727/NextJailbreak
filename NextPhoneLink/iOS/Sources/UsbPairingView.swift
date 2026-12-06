import SwiftUI
import Network
import CryptoKit

// Foreground, user-initiated pairing only. The comparison code authenticates
// the ephemeral ECDH exchange; credentials never travel as plain text.
@MainActor final class UsbPairingSession: ObservableObject {
    @Published private(set) var status = "Connect the trusted cable, then choose Pair via USB on Windows."
    @Published private(set) var comparison: String?
    private var listener: NWListener?
    private var peer: NWConnection?
    private var key: SymmetricKey?
    private var timer: Task<Void, Never>?
    private var run = UUID()
    private var committing = false

    func start() {
        stop()
        let id = run
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 47835)
            let l = try NWListener(using: params)
            listener = l
            l.stateUpdateHandler = { [weak self] state in
                if case .failed(let e) = state { Task { @MainActor in if self?.run == id { self?.fail(e.localizedDescription) } } }
            }
            l.newConnectionHandler = { [weak self] c in
                Task { @MainActor in
                    guard let self, self.run == id, self.peer == nil else { c.cancel(); return }
                    self.peer = c
                    c.start(queue: .main)
                    self.listener?.cancel(); self.listener = nil
                    do {
                        let client = try await self.read(65, c)
                        guard self.run == id else { return }
                        let remote = try P256.KeyAgreement.PublicKey(x963Representation: client)
                        let privateKey = P256.KeyAgreement.PrivateKey()
                        let publicKey = privateKey.publicKey.x963Representation
                        let shared = try privateKey.sharedSecretFromKeyAgreement(with: remote)
                        let digest = shared.withUnsafeBytes { Data(SHA256.hash(data: Data($0))) }
                        let transcript = client + publicKey
                        let secret = SymmetricKey(data: digest)
                        let sas = Data(HMAC<SHA256>.authenticationCode(for: Data("NPL-pair-compare-v1".utf8) + transcript, using: secret))
                        let number = sas.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) } % 100_000_000
                        self.key = SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: Data("NPL-pair-key-v1".utf8) + transcript, using: secret)))
                        try await self.write(publicKey, c)
                        guard self.run == id else { return }
                        self.comparison = String(format: "%08u", number)
                        self.status = "Confirm that the code matches Windows. Approve only your own PC."
                    } catch { if self.run == id { self.fail(error.localizedDescription) } }
                }
            }
            l.start(queue: .main)
            timer = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 90_000_000_000)
                if !Task.isCancelled, self?.run == id { self?.fail("Pairing expired. Try again.") }
            }
        } catch { fail(error.localizedDescription) }
    }

    func approve(store: LinkStore, onSuccess: @escaping () -> Void) {
        guard !committing, let c = peer, let key, comparison != nil else { return }
        committing = true
        let id = run
        status = "Waiting for Windows confirmation…"
        Task {
            do {
                let head = try await read(4, c)
                let size = head.reduce(0) { ($0 << 8) | Int($1) }
                guard (29...4096).contains(size) else { throw problem("Invalid pairing packet.") }
                let encrypted = try await read(size, c)
                let clear = try AES.GCM.open(AES.GCM.SealedBox(combined: encrypted), using: key, authenticating: Data("NPL-pair-credential-v1".utf8))
                guard run == id, let code = String(data: clear, encoding: .utf8), Pairing(code: code) != nil else { throw problem("Invalid pairing credentials.") }
                guard store.connect(code) else { throw problem("Could not save pairing: " + store.diagnostic) }
                store.mode = "Auto"
                let ack = try AES.GCM.seal(Data("OK".utf8), using: key, authenticating: Data("NPL-pair-ack-v1".utf8))
                guard let data = ack.combined else { throw problem("Unable to acknowledge pairing.") }
                try await write(data, c)
                stop()
                onSuccess()
            } catch { if run == id { fail(error.localizedDescription) } }
        }
    }
    private func problem(_ message: String) -> NSError {
        NSError(domain: "NextPhoneLink.USBPair", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
    private func fail(_ message: String) { stop(); status = message }
    func stop() {
        run = UUID(); timer?.cancel(); timer = nil
        listener?.cancel(); listener = nil; peer?.cancel(); peer = nil
        key = nil; comparison = nil; committing = false
    }
    private func read(_ count: Int, _ c: NWConnection) async throws -> Data {
        var result = Data()
        while result.count < count {
            let remaining = count - result.count
            let piece: Data = try await withCheckedThrowingContinuation { cont in
                c.receive(minimumIncompleteLength: 1, maximumLength: remaining) { data, _, _, error in
                    if let error { cont.resume(throwing: error) }
                    else if let data, !data.isEmpty { cont.resume(returning: data) }
                    else { cont.resume(throwing: NSError(domain: "USB disconnected", code: 1)) }
                }
            }
            result.append(piece)
        }
        return result
    }
    private func write(_ data: Data, _ c: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            c.send(content: data, completion: .contentProcessed { error in
                if let error { cont.resume(throwing: error) } else { cont.resume() }
            })
        }
    }
}
struct UsbPairingView: View {
    @ObservedObject var store: LinkStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var session = UsbPairingSession()
    var body: some View {
        NavigationStack {
            Form {
                Section("Trusted USB cable") {
                    Text(session.status)
                    if let code = session.comparison {
                        Text(code).font(.system(size: 32, weight: .semibold, design: .monospaced))
                        Button("Codes match · Approve PC") { session.approve(store: store) { dismiss() } }
                        Button("Reject", role: .destructive) { session.stop(); dismiss() }
                    } else {
                        Button("Start / retry cable pairing") { session.start() }
                    }
                }
                Section {
                    Text("No QR scan or manual code entry. Compare the displayed number once. The pairing is saved securely and reused on subsequent connections.")
                }
            }.navigationTitle("Pair via USB")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { session.stop(); dismiss() } } }
        }
        .onAppear { session.start() }
        .onDisappear { session.stop() }
        .onChange(of: phase) { if $0 == .background { session.stop(); dismiss() } }
    }
}
