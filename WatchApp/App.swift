import SwiftUI
import UserNotifications
import WatchKit

@main
struct NextWatchLinkApp: App {
    @WKApplicationDelegateAdaptor(Delegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup { NavigationStack { HomeView() }.environmentObject(LinkModel.shared) }
            .onChange(of: scenePhase) { phase in LinkModel.shared.setActive(phase == .active) }
    }
}

final class Delegate: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let ring = UNNotificationAction(identifier: "ring", title: "Ring iPhone", options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: "alert", actions: [ring], intentIdentifiers: [])])
        _ = LinkModel.shared
        center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            if !ok { DispatchQueue.main.async { LinkModel.shared.say("notifications are not allowed") } }
        }
    }

    func handle(_ tasks: Set<WKRefreshBackgroundTask>) {
        for task in tasks {
            if task is WKBluetoothAlertRefreshBackgroundTask {
                LinkModel.shared.say("woken by Bluetooth")
                // Leaves time to reconnect if needed and to post the notification.
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { task.setTaskCompletedWithSnapshot(false) }
            } else if let snapshot = task as? WKSnapshotRefreshBackgroundTask {
                snapshot.setTaskCompleted(restoredDefaultState: true, estimatedSnapshotExpiration: .distantFuture, userInfo: nil)
            } else {
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        guard response.actionIdentifier == "ring" else { return done() }
        DispatchQueue.main.async {
            LinkModel.shared.ring()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { done() }
        }
    }
}

struct HomeView: View {
    @EnvironmentObject private var link: LinkModel
    @State private var askUnlink = false

    private var state: (text: String, color: Color) {
        switch link.phase {
        case .connected: return ("Connected", .green)
        case .connecting: return ("Connecting", .yellow)
        case .searching: return ("Looking for iPhone", .yellow)
        case .notLinked: return ("Not linked", .secondary)
        case .bluetoothOff: return ("Bluetooth is off", .red)
        case .noPermission: return ("Allow Bluetooth in Settings", .red)
        }
    }

    var body: some View {
        List {
            Label { Text(state.text).font(.headline) } icon: { Circle().fill(state.color).frame(width: 10, height: 10) }
                .listRowBackground(Color.clear)
            if let code = link.code {
                VStack(alignment: .leading, spacing: 4) {
                    Text(code).font(.system(.title, design: .rounded).monospacedDigit().bold())
                    Text("If your iPhone shows this code, tap Allow there.").font(.footnote).foregroundStyle(.secondary)
                }
                Button("Cancel", role: .cancel) { link.cancelLinking() }
            } else if !link.linked {
                Button { link.startLinking() } label: { Label("Link iPhone", systemImage: "iphone.radiowaves.left.and.right") }
                    .disabled(link.phase == .bluetoothOff || link.phase == .noPermission)
            }
            if let note = link.note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            if link.linked {
                Button { link.ring() } label: { Label("Ring iPhone", systemImage: "bell.and.waves.left.and.right") }.disabled(link.phase != .connected)
                Button { link.test() } label: { Label("Test alert in 10 s", systemImage: "timer") }.disabled(link.phase != .connected)
                Section("Alerts") {
                    if link.alerts.isEmpty { Text("None yet").foregroundStyle(.secondary) }
                    ForEach(link.alerts, id: \.id) { a in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack { Text(a.app).lineLimit(1); Spacer(); Text(a.date, style: .time) }.font(.caption2).foregroundStyle(.secondary)
                            if !a.title.isEmpty { Text(a.title).font(.headline).lineLimit(1) }
                            if !a.body.isEmpty { Text(a.body).font(.footnote).lineLimit(4) }
                        }
                    }
                }
            }
            Section {
                NavigationLink("Details") { DetailView() }
                if link.linked { Button("Unlink", role: .destructive) { askUnlink = true } }
            }
        }
        .navigationTitle("Link")
        .confirmationDialog("Unlink this iPhone?", isPresented: $askUnlink) {
            Button("Unlink", role: .destructive) { link.unlink() }
        }
    }
}

struct DetailView: View {
    @EnvironmentObject private var link: LinkModel

    var body: some View {
        List {
            if let s = link.status {
                row("SpringBoard", s.sb ? "Loaded" : "Not loaded")
                row("Captured", "\(s.cap)")
                row("Sent", "\(s.sent)")
                row("iPhone version", s.v)
            }
            Section("Log") {
                ForEach(Array(link.log.enumerated().reversed()), id: \.offset) { Text($0.element).font(.system(size: 11, design: .monospaced)) }
            }
        }
        .navigationTitle("Details")
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack { Text(name); Spacer(); Text(value).foregroundStyle(.secondary) }.font(.footnote)
    }
}
