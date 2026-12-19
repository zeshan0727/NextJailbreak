import SwiftUI
import UIKit

enum AppTab: Hashable {
    case connect, gate, logs
}

struct RootView: View {
    @State private var tab: AppTab = .connect

    var body: some View {
        TabView(selection: $tab) {
            ConnectView(selectedTab: $tab)
                .tabItem { Label("Connect", systemImage: "power.circle.fill") }
                .tag(AppTab.connect)

            VPNGateView()
                .tabItem { Label("VPN Gate", systemImage: "globe.europe.africa.fill") }
                .tag(AppTab.gate)

            LogsView()
                .tabItem { Label("Logs", systemImage: "doc.text.magnifyingglass") }
                .tag(AppTab.logs)
        }
    }
}

/// Rounded translucent card used across the app.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Theme.stroke, lineWidth: 1)
        )
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}
