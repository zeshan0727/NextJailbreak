import Foundation
import UIKit

/// Small in-app log that can be copied from the Logs tab.
final class AppLog: ObservableObject {
    static let shared = AppLog()

    @Published private(set) var lines: [String] = []

    private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private init() {}

    func add(_ message: String) {
        if Thread.isMainThread {
            append(message)
        } else {
            DispatchQueue.main.async { self.append(message) }
        }
    }

    func clear() {
        lines.removeAll()
    }

    var diagnosticsText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let header = [
            "Turkey VPN \(version) (\(build))",
            "Bundle: \(Bundle.main.bundleIdentifier ?? "?")",
            "Device: \(UIDevice.current.model), iOS \(UIDevice.current.systemVersion)",
            "----"
        ]
        return (header + lines).joined(separator: "\n")
    }

    private func append(_ message: String) {
        lines.append("[\(formatter.string(from: Date()))] \(message)")
        if lines.count > 400 {
            lines.removeFirst(lines.count - 400)
        }
    }
}
