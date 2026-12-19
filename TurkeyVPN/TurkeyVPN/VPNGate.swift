import Foundation

/// One relay from the VPN Gate public list (vpngate.net, run by volunteers
/// for the University of Tsukuba research project).
struct VPNGateServer: Identifiable, Hashable {
    let id: String
    let hostName: String
    let ip: String
    let score: Int
    let ping: Int
    let speedBps: Int
    let countryLong: String
    let countryShort: String
    let sessions: Int
    let uptimeMs: Int64
    let ovpnBase64: String

    var speedText: String {
        String(format: "%.1f Mbps", Double(speedBps) / 1_000_000)
    }

    var pingText: String {
        ping > 0 ? "\(ping) ms" : "–"
    }

    var uptimeText: String {
        let hours = uptimeMs / 3_600_000
        if hours >= 48 { return "\(hours / 24) days" }
        if hours >= 1 { return "\(hours) h" }
        return "\(max(uptimeMs / 60_000, 0)) min"
    }

    var ovpnConfig: String? {
        guard let data = Data(base64Encoded: ovpnBase64, options: .ignoreUnknownCharacters) else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    /// "TCP 443" or "UDP 1194", read from the OpenVPN config.
    var transportText: String {
        guard let config = ovpnConfig else { return "OpenVPN" }
        var proto = ""
        var port = ""
        for rawLine in config.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") || line.hasPrefix(";") { continue }
            let parts = line.split(separator: " ").map(String.init)
            if parts.first == "proto", parts.count > 1 { proto = parts[1].uppercased() }
            if parts.first == "remote", parts.count > 2 { port = parts[2] }
        }
        let text = [proto, port].filter { !$0.isEmpty }.joined(separator: " ")
        return text.isEmpty ? "OpenVPN" : text
    }

    /// Writes the .ovpn file to a temporary folder so it can be shared to OpenVPN Connect.
    func writeConfigFile() throws -> URL {
        guard let config = ovpnConfig else {
            throw NSError(domain: "TurkeyVPN", code: 1, userInfo: [NSLocalizedDescriptionKey: "This server's OpenVPN config couldn't be read."])
        }
        let safeHost = hostName.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "", options: .regularExpression)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("VPNGate-\(countryShort)-\(safeHost.isEmpty ? "server" : safeHost).ovpn")
        try config.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

enum VPNGateParser {
    /// Parses the CSV served at /api/iphone/:
    /// HostName,IP,Score,Ping,Speed,CountryLong,CountryShort,NumVpnSessions,Uptime,TotalUsers,TotalTraffic,LogType,Operator,Message,OpenVPN_ConfigData_Base64
    static func parse(_ text: String) -> [VPNGateServer] {
        var servers: [VPNGateServer] = []
        var seen = Set<String>()
        text.enumerateLines { rawLine, _ in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("*"), !line.hasPrefix("#") else { return }
            let columns = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard columns.count >= 15 else { return }
            // The config is always the last column; "Message" can contain commas.
            let base64 = columns[columns.count - 1]
            guard !base64.isEmpty else { return }
            let id = "\(columns[0])-\(columns[1])"
            guard !seen.contains(id) else { return }
            seen.insert(id)
            servers.append(VPNGateServer(
                id: id,
                hostName: columns[0],
                ip: columns[1],
                score: Int(columns[2]) ?? 0,
                ping: Int(columns[3]) ?? 0,
                speedBps: Int(columns[4]) ?? 0,
                countryLong: columns[5],
                countryShort: columns[6].uppercased(),
                sessions: Int(columns[7]) ?? 0,
                uptimeMs: Int64(columns[8]) ?? 0,
                ovpnBase64: base64
            ))
        }
        return servers
    }
}

final class VPNGateStore: ObservableObject {
    static let countryCode = "TR"

    @Published private(set) var servers: [VPNGateServer] = []
    @Published private(set) var totalServers = 0
    @Published private(set) var isLoading = false
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var errorMessage: String?

    private let endpoints = [
        "https://www.vpngate.net/api/iphone/",
        "http://www.vpngate.net/api/iphone/"
    ]
    private var waiting: [() -> Void] = []

    func refresh(completion: (() -> Void)? = nil) {
        if let completion { waiting.append(completion) }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        AppLog.shared.add("VPN Gate: downloading the public server list…")
        fetch(endpointIndex: 0, lastError: nil)
    }

    func refreshAsync() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async {
                self.refresh { continuation.resume() }
            }
        }
    }

    private func fetch(endpointIndex: Int, lastError: String?) {
        guard endpointIndex < endpoints.count, let url = URL(string: endpoints[endpointIndex]) else {
            DispatchQueue.main.async {
                self.finish(error: lastError ?? "Couldn't reach vpngate.net.")
            }
            return
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("TurkeyVPN/1.0 (iOS)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let data, code == 200 {
                let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
                let all = VPNGateParser.parse(text)
                if !all.isEmpty {
                    DispatchQueue.main.async { self.apply(all) }
                    return
                }
            }
            let reason = error?.localizedDescription ?? (code == 200 ? "empty list" : "HTTP \(code)")
            AppLog.shared.add("VPN Gate: \(url.absoluteString) failed (\(reason))")
            self.fetch(endpointIndex: endpointIndex + 1, lastError: reason)
        }.resume()
    }

    private func apply(_ all: [VPNGateServer]) {
        servers = all
            .filter { $0.countryShort == Self.countryCode }
            .sorted { $0.score > $1.score }
        totalServers = all.count
        lastUpdated = Date()
        AppLog.shared.add("VPN Gate: \(all.count) servers online, \(servers.count) in Turkey")
        finish(error: nil)
    }

    private func finish(error: String?) {
        isLoading = false
        if let error {
            errorMessage = error
            AppLog.shared.add("VPN Gate: \(error)")
        }
        let callbacks = waiting
        waiting.removeAll()
        callbacks.forEach { $0() }
    }
}
