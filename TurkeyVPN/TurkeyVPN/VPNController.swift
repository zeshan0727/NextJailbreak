import Foundation
import NetworkExtension

struct OwnServerConfig: Codable, Equatable {
    var name: String = "My Turkey server"
    var server: String = ""
    var username: String = ""

    var isComplete: Bool {
        !server.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Drives the built-in iOS IPsec (IKEv1 XAuth, "Cisco IPsec") client through
/// NEVPNManager. Needs the Personal VPN entitlement and nothing else: no
/// packet-tunnel extension.
final class VPNController: ObservableObject {
    @Published private(set) var status: NEVPNStatus = .invalid
    @Published private(set) var isInstalled = false
    @Published private(set) var config: OwnServerConfig
    @Published private(set) var connectedSince: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var isBusy = false

    private let manager = NEVPNManager.shared()
    private var statusObserver: NSObjectProtocol?
    private static let configKey = "ownServerConfig.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.configKey),
           let saved = try? JSONDecoder().decode(OwnServerConfig.self, from: data) {
            config = saved
        } else {
            config = OwnServerConfig()
        }

        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshStatus()
        }
        reload()
    }

    deinit {
        if let statusObserver {
            NotificationCenter.default.removeObserver(statusObserver)
        }
    }

    // MARK: - Derived state

    var hasPassword: Bool { Keychain.exists(account: Keychain.passwordAccount) }
    var hasSharedSecret: Bool { Keychain.exists(account: Keychain.sharedSecretAccount) }
    var canConnect: Bool { isInstalled && config.isComplete }

    var isActive: Bool {
        switch status {
        case .connected, .connecting, .reasserting: return true
        default: return false
        }
    }

    var statusText: String {
        switch status {
        case .invalid: return isInstalled ? "Not ready" : "Not set up"
        case .disconnected: return "Disconnected"
        case .connecting: return "Connecting…"
        case .connected: return "Connected to Turkey"
        case .reasserting: return "Reconnecting…"
        case .disconnecting: return "Disconnecting…"
        @unknown default: return "Unknown"
        }
    }

    // MARK: - Actions

    func reload() {
        manager.loadFromPreferences { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    self.report("Couldn't read VPN settings: \(self.describe(error))")
                    return
                }
                self.isInstalled = self.manager.protocolConfiguration is NEVPNProtocolIPSec
                self.refreshStatus()
            }
        }
    }

    /// Saves the server details and installs (or updates) the iOS VPN profile.
    /// Leave password or sharedSecret empty to keep the saved value.
    func save(_ newConfig: OwnServerConfig, password: String, sharedSecret: String, completion: @escaping (Bool) -> Void) {
        var cleaned = newConfig
        cleaned.name = cleaned.name.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.server = cleaned.server.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.username = cleaned.username.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.name.isEmpty { cleaned.name = "My Turkey server" }

        guard cleaned.isComplete else {
            report("Enter the server address and username.")
            completion(false)
            return
        }

        if !password.isEmpty { Keychain.set(password, account: Keychain.passwordAccount) }
        if !sharedSecret.isEmpty { Keychain.set(sharedSecret, account: Keychain.sharedSecretAccount) }

        guard let passwordRef = Keychain.persistentReference(account: Keychain.passwordAccount),
              let secretRef = Keychain.persistentReference(account: Keychain.sharedSecretAccount) else {
            report("Enter the VPN password and the IPsec PSK.")
            completion(false)
            return
        }

        config = cleaned
        if let data = try? JSONEncoder().encode(cleaned) {
            UserDefaults.standard.set(data, forKey: Self.configKey)
        }

        isBusy = true
        manager.loadFromPreferences { [weak self] loadError in
            guard let self else { return }
            if let loadError {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.report("Couldn't read VPN settings: \(self.describe(loadError))")
                    completion(false)
                }
                return
            }

            let ipsec = NEVPNProtocolIPSec()
            ipsec.serverAddress = cleaned.server
            ipsec.username = cleaned.username
            ipsec.passwordReference = passwordRef
            ipsec.authenticationMethod = .sharedSecret
            ipsec.sharedSecretReference = secretRef
            ipsec.useExtendedAuthentication = true
            ipsec.disconnectOnSleep = false

            self.manager.protocolConfiguration = ipsec
            self.manager.localizedDescription = "Turkey VPN – \(cleaned.name)"
            self.manager.isEnabled = true
            self.manager.isOnDemandEnabled = false

            self.manager.saveToPreferences { saveError in
                if let saveError {
                    DispatchQueue.main.async {
                        self.isBusy = false
                        self.report("Couldn't install the VPN profile: \(self.describe(saveError))")
                        completion(false)
                    }
                    return
                }
                // iOS needs a reload after saving before the connection can start.
                self.manager.loadFromPreferences { _ in
                    DispatchQueue.main.async {
                        self.isBusy = false
                        self.isInstalled = true
                        self.lastError = nil
                        self.refreshStatus()
                        AppLog.shared.add("Saved VPN profile for \(cleaned.server) as \(cleaned.username)")
                        completion(true)
                    }
                }
            }
        }
    }

    func toggle() {
        if isActive {
            disconnect()
        } else {
            connect()
        }
    }

    func connect() {
        guard canConnect else {
            report("Set up your Turkey server first.")
            return
        }
        lastError = nil
        manager.loadFromPreferences { [weak self] error in
            guard let self else { return }
            if let error {
                DispatchQueue.main.async { self.report("Couldn't read VPN settings: \(self.describe(error))") }
                return
            }
            if self.manager.isEnabled {
                self.startTunnel()
                return
            }
            // Another VPN app was enabled more recently; make this one active again.
            self.manager.isEnabled = true
            self.manager.saveToPreferences { saveError in
                if let saveError {
                    DispatchQueue.main.async { self.report("Couldn't enable the VPN profile: \(self.describe(saveError))") }
                    return
                }
                self.manager.loadFromPreferences { _ in self.startTunnel() }
            }
        }
    }

    func disconnect() {
        manager.connection.stopVPNTunnel()
        AppLog.shared.add("Disconnect requested")
    }

    func removeProfile(completion: @escaping () -> Void) {
        manager.loadFromPreferences { [weak self] _ in
            guard let self else { return }
            self.manager.removeFromPreferences { error in
                DispatchQueue.main.async {
                    if let error {
                        self.report("Couldn't remove the VPN profile: \(self.describe(error))")
                    } else {
                        Keychain.delete(account: Keychain.passwordAccount)
                        Keychain.delete(account: Keychain.sharedSecretAccount)
                        UserDefaults.standard.removeObject(forKey: Self.configKey)
                        self.config = OwnServerConfig()
                        self.isInstalled = false
                        AppLog.shared.add("Removed VPN profile and saved credentials")
                    }
                    self.refreshStatus()
                    completion()
                }
            }
        }
    }

    // MARK: - Helpers

    private func startTunnel() {
        do {
            try manager.connection.startVPNTunnel()
            AppLog.shared.add("Connecting to \(config.server)…")
        } catch {
            DispatchQueue.main.async { self.report("Couldn't start the VPN: \(self.describe(error))") }
        }
    }

    private func refreshStatus() {
        let newStatus = manager.connection.status
        if newStatus != status {
            AppLog.shared.add("VPN status: \(label(for: newStatus))")
        }
        status = newStatus
        connectedSince = newStatus == .connected ? manager.connection.connectedDate : nil
    }

    private func report(_ message: String) {
        lastError = message
        AppLog.shared.add(message)
    }

    private func describe(_ error: Error) -> String {
        let nsError = error as NSError
        let text = "\(nsError.localizedDescription) [\(nsError.domain) \(nsError.code)]"
        let lower = nsError.localizedDescription.lowercased()
        if lower.contains("permission") || lower.contains("entitlement") {
            return text + " — this build is missing the Personal VPN entitlement. Rebuild with a profile that includes Personal VPN."
        }
        return text
    }

    private func label(for status: NEVPNStatus) -> String {
        switch status {
        case .invalid: return "invalid"
        case .disconnected: return "disconnected"
        case .connecting: return "connecting"
        case .connected: return "connected"
        case .reasserting: return "reasserting"
        case .disconnecting: return "disconnecting"
        @unknown default: return "unknown"
        }
    }
}
