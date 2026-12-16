import SwiftUI
import Network
import Combine
import UIKit
import os

/// Local, authenticated bridge. No LAN listener, no credentials or media data
/// leave the app. SpringBoard reads the per-launch endpoint from our container.
@MainActor
final class FloatingRemoteBridge: ObservableObject {
    static let enabledKey = "nextcast.floating.enabled"
    static let keepAliveKey = "nextcast.floating.keepAlive"
    private weak var cast: CastController?
    private weak var remote: RemoteControlModel?
    private var listener: NWListener?
    private var observers = Set<AnyCancellable>()
    private var token = UUID().uuidString + UUID().uuidString
    private var session = UUID().uuidString
    private var previousConnected = false
    private var previousEnabled = false
    private let log = Logger(subsystem: "uk.zeshanbarvi.nextcast", category: "FloatingRemote")
    private var lastStatusSignature = ""
    private var retryScheduled = false
    static let healthName = "uk.zeshanbarvi.nexafloatingremote.health.v2"
    static let refreshName = "uk.zeshanbarvi.nexafloatingremote.refresh.v2"
    private func diagnostic(_ value: String) {
        if defaults.string(forKey: "nextcast.floating.bridgeHealth") != value {
            defaults.set(value, forKey: "nextcast.floating.bridgeHealth")
            log.info("Bridge: \(value, privacy: .public)")
        }
    }
    private func signalTweak() { _ = notify_post(Self.refreshName) }
    private func describe(_ error: Error) -> String {
        if let network = error as? NWError {
            switch network {
            case .posix(let code): return "POSIX \(code.rawValue) (\(code))"
            case .dns(let code): return "DNS \(code)"
            case .tls(let code): return "TLS \(code)"
            @unknown default: return String(reflecting: network)
            }
        }
        return String(reflecting: error)
    }
    private func retry() {
        guard enabled, !retryScheduled else { return }
        retryScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            self.retryScheduled = false
            if self.enabled { self.startIfNeeded() }
        }
    }
    private var connections: [UUID: NWConnection] = [:]
    private let defaults = UserDefaults.standard
    private var endpoint: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NexaFloatingRemote", isDirectory: true)
            .appendingPathComponent("endpoint.json")
    }

    func attach(cast: CastController, remote: RemoteControlModel) {
        self.cast = cast
        self.remote = remote
        observers.removeAll()
        cast.$isConnected.combineLatest(remote.$connected, remote.$brand)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &observers)
        refresh()
    }

    private var tvConnected: Bool {
        remote?.connected == true && remote?.brand != .cast
    }
    private var castConnected: Bool { cast?.floatingRemoteConnected == true }
    private var enabled: Bool { defaults.bool(forKey: Self.enabledKey) }

    func refresh() {
        let connected = enabled && (tvConnected || castConnected)
        let changed = connected != previousConnected || enabled != previousEnabled
        if connected && !previousConnected { session = UUID().uuidString }
        previousConnected = connected
        previousEnabled = enabled
        let keep = defaults.object(forKey: Self.keepAliveKey) as? Bool ?? true
        cast?.setFloatingRemoteActive(connected && keep)
        if enabled { startIfNeeded() }
        else { stop(); diagnostic("Disabled") }
        if changed { signalTweak() }
    }

    private func startIfNeeded() {
        guard listener == nil else { return }
        do {
            diagnostic("Starting local bridge…")
            // The explicit 'on:' port and requiredLocalEndpoint must not
            // both specify a nonzero port. Restore the working 1.5.22 bind.
            let service = try FloatingRemoteLoopback.makeListener()
            listener = service
            token = UUID().uuidString + UUID().uuidString
            service.stateUpdateHandler = { [weak self, weak service] state in
                Task { @MainActor in
                    guard let self, let service, self.listener === service else { return }
                    switch state {
                    case .ready:
                        guard let port = service.port?.rawValue, port > 0 else {
                            self.stop(); self.diagnostic("No local port assigned"); self.retry(); return
                        }
                        do {
                            try FileManager.default.createDirectory(at: self.endpoint.deletingLastPathComponent(),
                                                                    withIntermediateDirectories: true)
                            let data = try JSONSerialization.data(withJSONObject: ["port": Int(port), "token": self.token])
                            try data.write(to: self.endpoint, options: .atomic)
                            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: self.endpoint.path)
                            self.diagnostic("Listening · port \(port)")
                            self.signalTweak()
                        } catch {
                            self.stop(); self.diagnostic("Endpoint write failed: \(error.localizedDescription)"); self.retry()
                        }
                    case .failed(let error):
                        self.stop(); self.diagnostic("Listener failed: \(self.describe(error))"); self.retry()
                    case .waiting(let error):
                        self.diagnostic("Listener waiting: \(self.describe(error))")
                    case .cancelled:
                        self.stop(); self.diagnostic("Listener cancelled"); self.retry()
                    default: break
                    }
                }
            }
            service.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in
                    guard let self, self.enabled, self.connections.count < 12 else { connection.cancel(); return }
                    let id = UUID()
                    self.connections[id] = connection
                    connection.start(queue: .main)
                    self.receive(connection, id: id, data: Data())
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                        self?.finish(id)
                    }
                }
            }
            service.start(queue: .main)
            // Recover if Network.framework remains in waiting/setup instead
            // of publishing a usable endpoint.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self, weak service] in
                guard let self, let service, self.listener === service else { return }
                if case .ready = service.state { return }
                self.stop()
                self.diagnostic("Local listener startup timed out")
                self.retry()
            }
        } catch { stop(); diagnostic("Bridge start failed: \(describe(error))"); retry() }
    }

    private func stop() {
        listener?.cancel()
        listener = nil
        connections.values.forEach { $0.cancel() }
        connections.removeAll()
        try? FileManager.default.removeItem(at: endpoint)
    }

    private func finish(_ id: UUID) {
        connections.removeValue(forKey: id)?.cancel()
    }

    private func receive(_ connection: NWConnection, id: UUID, data: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] chunk, _, complete, error in
            Task { @MainActor in
                guard let self, self.connections[id] != nil else { return }
                var buffer = data
                if let chunk { buffer.append(chunk) }
                guard error == nil, buffer.count <= 8192 else { self.finish(id); return }
                if buffer.range(of: Data("\r\n\r\n".utf8)) != nil {
                    self.respond(connection, id: id, data: buffer)
                } else if complete { self.finish(id) }
                else { self.receive(connection, id: id, data: buffer) }
            }
        }
    }

    private func respond(_ connection: NWConnection, id: UUID, data: Data) {
        guard let header = String(data: data, encoding: .utf8) else { finish(id); return }
        let lines = header.components(separatedBy: "\r\n")
        let authorization = lines.first { $0.lowercased().hasPrefix("authorization:") }?
            .dropFirst("authorization:".count).trimmingCharacters(in: .whitespaces)
        let request = (lines.first ?? "").split(separator: " ")
        guard enabled, authorization == "Bearer " + token, request.count == 3 else {
            log.error("Floating remote request rejected")
            reply(connection, id: id, code: 403, object: ["ok": false]); return
        }
        if request[0] == "GET", request[1] == "/status" {
            refresh()
            let signature = "enabled=\(enabled) tvConnected=\(tvConnected) castConnected=\(castConnected)"
            if signature != lastStatusSignature {
                lastStatusSignature = signature
                log.info("Authenticated status request: \(signature, privacy: .public)")
            }
            let prefs: [String: Any] = [
                "buttonStyle": defaults.string(forKey: "nextcast.floating.buttonStyle") ?? "glow",
                "size": defaults.object(forKey: "nextcast.floating.size") as? Double ?? 56,
                "remoteStyle": defaults.string(forKey: "nextcast.floating.remoteStyle") ?? "modernDark",
                "haptics": defaults.object(forKey: "nextcast.floating.haptics") as? Bool ?? true,
                "reset": defaults.integer(forKey: "nextcast.floating.reset"),
                "autoHide": defaults.integer(forKey: "nextcast.floating.autoHide")
            ]
            reply(connection, id: id, code: 200, object: [
                "connected": castConnected || tvConnected, "castConnected": castConnected,
                "tvConnected": tvConnected, "castName": cast?.tvName ?? "Chromecast",
                "tvName": remote?.deviceName ?? "TV Remote", "tvBrand": remote?.brand.rawValue ?? "",
                "playing": cast?.isPlaying ?? false, "session": session, "prefs": prefs
            ])
            return
        }
        if request[0] == "POST", request[1] == "/reconnect" {
            let started = remote?.reconnectSavedTVForFloatingRemote() ?? false
            reply(connection, id: id, code: 200, object: ["ok": true, "started": started,
                  "connected": tvConnected || castConnected])
            return
        }
        let parts = request[1].split(separator: "/")
        if request[0] == "POST", parts.count == 3, parts[0] == "command",
           let command = RemoteCommand(rawValue: String(parts[2])),
           let cast {
            let target = String(parts[1])
            if target == "tv", tvConnected, let remote {
                remote.press(command, cast: cast)
                reply(connection, id: id, code: 200, object: ["ok": true]); return
            }
            if target == "cast", castConnected {
                switch command {
                case .playPause: cast.togglePlay()
                case .rewind: cast.skip(-10)
                case .forward: cast.skip(10)
                case .volumeUp: cast.changeVolume(min(1, cast.remoteVolume + 0.08))
                case .volumeDown: cast.changeVolume(max(0, cast.remoteVolume - 0.08))
                case .mute: cast.toggleRemoteMute()
                default: reply(connection, id: id, code: 400, object: ["ok": false]); return
                }
                reply(connection, id: id, code: 200, object: ["ok": true]); return
            }
        }
        reply(connection, id: id, code: 409, object: ["ok": false])
    }

    private func reply(_ connection: NWConnection, id: UUID, code: Int, object: [String: Any]) {
        guard let body = try? JSONSerialization.data(withJSONObject: object) else { finish(id); return }
        let reason = code == 200 ? "OK" : "Error"
        var data = Data("HTTP/1.1 \(code) \(reason)\r\nContent-Type: application/json\r\nCache-Control: no-store\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        data.append(body)
        connection.send(content: data, completion: .contentProcessed { [weak self] _ in
            Task { @MainActor in self?.finish(id) }
        })
    }
}

struct FloatingRemoteSettings: View {
    @AppStorage(FloatingRemoteBridge.enabledKey) private var enabled = false
    @AppStorage(FloatingRemoteBridge.keepAliveKey) private var keepAlive = true
    @AppStorage("nextcast.floating.buttonStyle") private var buttonStyle = "glow"
    @AppStorage("nextcast.floating.size") private var size = 56.0
    @AppStorage("nextcast.floating.remoteStyle") private var remoteStyle = "modernDark"
    @AppStorage("nextcast.floating.haptics") private var haptics = true
    @AppStorage("nextcast.floating.autoHide") private var autoHide = 0
    @AppStorage("nextcast.floating.reset") private var reset = 0
    @AppStorage("nextcast.floating.bridgeHealth") private var bridgeHealth = "Not started"
    @State private var tweakHealth = "Checking…"
    private let healthTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private func readHealth() {
        var token: Int32 = 0
        guard notify_register_check(FloatingRemoteBridge.healthName, &token) == 0 else {
            tweakHealth = "Health channel unavailable"; return
        }
        defer { _ = notify_cancel(token) }
        var state: UInt64 = 0
        guard notify_get_state(token, &state) == 0, state > 0 else {
            tweakHealth = "No response — install tweak 1.0.1 and respring"; return
        }
        let age = Date().timeIntervalSince1970 - Double(state >> 8)
        guard age >= -2, age < 8 else {
            tweakHealth = "No recent response — check SpringBoard injection"; return
        }
        switch state & 255 {
        case 1: tweakHealth = "Injected · starting"
        case 2: tweakHealth = "Hidden · device locked"
        case 3: tweakHealth = "Injected · app endpoint not found"
        case 4: tweakHealth = "Injected · local connection failed"
        case 5: tweakHealth = "Connected to app · waiting for TV"
        case 6: tweakHealth = "Overlay initialized · TV connected"
        case 7: tweakHealth = "Hidden by long press"
        case 8: tweakHealth = "Overlay window not attached"
        case 9: tweakHealth = "Bridge rejected request / invalid response"
        default: tweakHealth = "Unknown status"
        }
    }

    var body: some View {
        Toggle("Enable Floating Remote", isOn: $enabled)
        Text("Requires the NexaPlay Floating Remote jailbreak tweak. The button appears only while a TV or Chromecast is connected.")
            .font(.caption).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 6) {
            Text("Connection diagnostics").font(.subheadline.weight(.semibold))
            Text("App: \(bridgeHealth)").font(.caption)
            Text("Tweak: \(tweakHealth)").font(.caption)
            Button("Refresh diagnostic status") {
                _ = notify_post(FloatingRemoteBridge.refreshName)
                readHealth()
            }.font(.caption.weight(.semibold))
        }
        .foregroundStyle(.secondary)
        .onAppear { readHealth() }
        .onReceive(healthTimer) { _ in readHealth() }
        Divider()
        Toggle("Keep connection in background", isOn: $keepAlive)
        Text("Uses the existing experimental background audio session while connected. May increase battery use; iOS can still suspend the app. Reopen NexaPlay after enabling.")
            .font(.caption2).foregroundStyle(.secondary)
        Picker("Button style", selection: $buttonStyle) {
            Text("Orange Glow").tag("glow")
            Text("Glass").tag("glass")
            Text("Solid").tag("solid")
            Text("Minimal").tag("minimal")
            Text("Dot").tag("dot")
        }
        HStack {
            Text("Button size")
            Spacer()
            Text("\(Int(size)) pt").monospacedDigit().foregroundStyle(.secondary)
        }
        Slider(value: $size, in: 44...76, step: 2)
        Picker("Remote style", selection: $remoteStyle) {
            ForEach(NexaRemoteStyle.allCases) { style in Text(style.title).tag(style.rawValue) }
        }
        Toggle("Haptic feedback", isOn: $haptics)
        Picker("Dim after inactivity", selection: $autoHide) {
            Text("Never").tag(0)
            Text("5 seconds").tag(5)
            Text("10 seconds").tag(10)
            Text("30 seconds").tag(30)
            Text("60 seconds").tag(60)
        }
        Button("Reset position / show button again") {
            reset += 1
            _ = notify_post(FloatingRemoteBridge.refreshName)
        }
        Text("Drag anywhere. Tap to open. Swipe down on the remote handle to minimize. Hold the floating button to close until the next connection.")
            .font(.caption).foregroundStyle(.secondary)
    }
}
