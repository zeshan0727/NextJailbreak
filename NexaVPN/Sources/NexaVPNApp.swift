import SwiftUI
import NetworkExtension
import Security

enum VPNError: LocalizedError {
    case missingCredentials, keychain(OSStatus)
    var errorDescription: String? {
        switch self {
        case .missingCredentials: return "Create a free Turkish VPN account and enter its credentials."
        case .keychain(let status): return "Keychain error: \(status)"
        }
    }
}

enum PasswordStore {
    static func query(_ host: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "NexaVPN",
         kSecAttrAccount as String: host]
    }
    static func save(_ password: String, host: String) throws -> Data {
        let q = query(host)
        let data = Data(password.utf8)
        let status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = q
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw VPNError.keychain(added) }
        } else if status != errSecSuccess { throw VPNError.keychain(status) }
        var ref = q
        ref[kSecReturnPersistentRef as String] = true
        var result: CFTypeRef?
        let copied = SecItemCopyMatching(ref as CFDictionary, &result)
        guard copied == errSecSuccess, let value = result as? Data else { throw VPNError.keychain(copied) }
        return value
    }
    static func read(_ host: String) -> String {
        var q = query(host)
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

struct GeoIP: Decodable { let ip: String; let country: String }

@MainActor final class VPNModel: ObservableObject {
    private let manager = NEVPNManager.shared()
    @Published var status: NEVPNStatus = .invalid
    @Published var host = "tr6.vpnjantit.com"
    @Published var username = ""
    @Published var password = ""
    @Published var reconnect = false
    @Published var busy = false
    @Published var message = ""
    @Published var ip = "—"
    @Published var country = "—"
    @Published var verified = false
    @Published var started: Date?
    private var verification: Task<Void, Never>?
    private var observer: NSObjectProtocol?
    init() {
        loadCredentials()
        reconnect = UserDefaults.standard.bool(forKey: "reconnect")
        observer = NotificationCenter.default.addObserver(forName: .NEVPNStatusDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshStatus() }
        }
    }
    var active: Bool { [.connected, .connecting, .reasserting, .disconnecting].contains(status) }
    var label: String {
        switch status {
        case .connected: return verified ? "Turkey connected" : "Connected · verifying IP"
        case .connecting: return "Connecting"
        case .reasserting: return "Reconnecting"
        case .disconnecting: return "Disconnecting"
        default: return "Disconnected"
        }
    }
    func loadCredentials() {
        username = UserDefaults.standard.string(forKey: "user." + host) ?? ""
        password = PasswordStore.read(host)
    }
    func prepare() async {
        do { try await manager.loadFromPreferences()
            if let saved = manager.protocolConfiguration?.serverAddress,
               ["tr5.vpnjantit.com", "tr6.vpnjantit.com"].contains(saved) {
                host = saved
                loadCredentials()
            }
            refreshStatus()
        } catch { message = error.localizedDescription }
    }
    func refreshStatus() {
        let previous = status
        status = manager.connection.status
        if status == .connected {
            started = manager.connection.connectedDate
            if previous != .connected { verification?.cancel(); verification = Task { await verify() } }
        } else {
            verification?.cancel()
            verified = false; ip = "—"; country = "—"; started = nil
        }
    }
    func toggle() async {
        guard !busy else { return }
        busy = true; message = ""
        defer { busy = false }
        do {
            try await manager.loadFromPreferences()
            refreshStatus()
            if active {
                manager.isOnDemandEnabled = false
                try await manager.saveToPreferences()
                try await manager.loadFromPreferences()
                manager.connection.stopVPNTunnel()
                return
            }
            guard !username.isEmpty, !password.isEmpty else { throw VPNError.missingCredentials }
            let proto = NEVPNProtocolIKEv2()
            proto.serverAddress = host
            proto.remoteIdentifier = "vpnjantit"
            proto.authenticationMethod = .none
            proto.useExtendedAuthentication = true
            proto.username = username
            proto.passwordReference = try PasswordStore.save(password, host: host)
            proto.disconnectOnSleep = false
            proto.deadPeerDetectionRate = .medium
            proto.includeAllNetworks = true
            manager.protocolConfiguration = proto
            manager.localizedDescription = "NexaVPN Turkey"
            manager.isEnabled = true
            manager.onDemandRules = [NEOnDemandRuleConnect()]
            manager.isOnDemandEnabled = reconnect
            UserDefaults.standard.set(username, forKey: "user." + host)
            UserDefaults.standard.set(reconnect, forKey: "reconnect")
            try await manager.saveToPreferences()
            try await manager.loadFromPreferences()
            try manager.connection.startVPNTunnel()
            refreshStatus()
        } catch { message = error.localizedDescription }
    }
    func verify() async {
        guard status == .connected else { return }
        do {
            var req = URLRequest(url: URL(string: "https://ipinfo.io/json")!)
            req.timeoutInterval = 12
            let (data, response) = try await URLSession.shared.data(for: req)
            guard !Task.isCancelled, status == .connected else { return }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let geo = try JSONDecoder().decode(GeoIP.self, from: data)
            ip = geo.ip; country = geo.country
            verified = geo.country.uppercased() == "TR"
            if !verified {
                message = "Exit IP is not Turkish. Disconnecting."
                await toggle()
                message = "Exit IP was not Turkish. Connection stopped."
            }
        } catch {
            if !Task.isCancelled { message = "IP verification unavailable. Tap Verify IP to retry." }
        }
    }
}

@main struct NexaVPNApp: App {
    var body: some Scene { WindowGroup { HomeView() } }
}

struct HomeView: View {
    @StateObject private var vpn = VPNModel()
    @State private var settings = false
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Text("🇹🇷").font(.system(size: 68))
                    Text("Türkiye").font(.largeTitle.bold())
                    Text(vpn.host).font(.footnote.monospaced()).foregroundStyle(.secondary)
                    Button { Task { await vpn.toggle() } } label: {
                        ZStack {
                            Circle().strokeBorder(Color.red.opacity(0.16), lineWidth: 2).frame(width: 180, height: 180)
                            Circle().fill(vpn.verified ? Color.green : Color.red).frame(width: 144, height: 144)
                                .shadow(color: .red.opacity(0.25), radius: 20)
                            if vpn.busy { ProgressView().tint(.white).scaleEffect(1.5) }
                            else { Image(systemName: "power").font(.system(size: 49, weight: .medium)).foregroundStyle(.white) }
                        }
                    }.disabled(vpn.busy || vpn.status == .disconnecting).accessibilityLabel(vpn.active ? "Disconnect" : "Connect")
                    Text(vpn.label).font(.title3.bold())
                    Text(vpn.active ? "Tap to disconnect" : "Tap to connect").foregroundStyle(.secondary)
                    HStack {
                        metric("Public IP", vpn.ip)
                        Spacer()
                        metric("Exit country", vpn.country)
                    }.padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
                    if let started = vpn.started {
                        HStack { Text("Session"); Spacer(); Text(started, style: .timer).monospacedDigit() }.padding()
                    }
                    if vpn.status == .connected { Button("Verify IP") { Task { await vpn.verify() } } }
                    if !vpn.message.isEmpty { Text(vpn.message).font(.footnote).foregroundStyle(.orange) }
                    if vpn.username.isEmpty { Button("Set up free account") { settings = true }.buttonStyle(.borderedProminent).tint(.red) }
                    Label("Public VPN · no paid subscription", systemImage: "shield.lefthalf.filled").font(.footnote).foregroundStyle(.secondary)
                }.padding(24)
            }
            .navigationTitle("NexaVPN")
            .toolbar { Button { settings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings") }
            .sheet(isPresented: $settings) {
                NavigationStack {
                    Form {
                        Section("Turkish server") {
                            Picker("Server", selection: $vpn.host) {
                                Text("Turkey 6 · Sultanahmet").tag("tr6.vpnjantit.com")
                                Text("Turkey 5").tag("tr5.vpnjantit.com")
                            }.onChange(of: vpn.host) { _ in vpn.loadCredentials() }
                            Link("Create free 7-day account", destination: URL(string: "https://www.vpnjantit.com/free-ikev2-turkey")!)
                            TextField("Provider username", text: $vpn.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                            SecureField("VPN password", text: $vpn.password)
                            Toggle("Auto reconnect", isOn: $vpn.reconnect)
                        }.disabled(vpn.active)
                        Section("Setup & privacy") {
                            Text("Use the exact username returned by the provider. If required, install its CA certificate through iOS Settings only after checking its authenticity. Public VPN operators can observe traffic; avoid banking and sensitive data.")
                            Text("IP verification contacts ipinfo.io after connecting. No connection analytics are stored by NexaVPN.")
                            Text("Account expires after seven days. Renew with the provider, then update credentials here.")
                        }
                    }.navigationTitle("Settings").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { settings = false } } }
                }
            }
        }
        .task { await vpn.prepare() }
        .onChange(of: scenePhase) { phase in if phase == .active { vpn.refreshStatus() } }
    }
    private func metric(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.monospaced()).bold()
        }
    }
}
