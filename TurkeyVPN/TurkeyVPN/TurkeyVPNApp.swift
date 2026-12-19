import SwiftUI
import UIKit

@main
struct TurkeyVPNApp: App {
    @StateObject private var vpn = VPNController()
    @StateObject private var gate = VPNGateStore()
    @StateObject private var ipLookup = IPLookup()
    @StateObject private var log = AppLog.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(vpn)
                .environmentObject(gate)
                .environmentObject(ipLookup)
                .environmentObject(log)
                .preferredColorScheme(.dark)
                .tint(Theme.red)
        }
    }
}

enum Theme {
    static let red = Color(red: 0.89, green: 0.04, blue: 0.09)
    static let green = Color(red: 0.20, green: 0.84, blue: 0.47)
    static let amber = Color(red: 1.00, green: 0.72, blue: 0.20)
    static let card = Color.white.opacity(0.06)
    static let stroke = Color.white.opacity(0.08)

    static var background: some View {
        LinearGradient(
            colors: [Color(red: 0.05, green: 0.06, blue: 0.10), Color(red: 0.10, green: 0.03, blue: 0.05)],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

enum Haptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}
