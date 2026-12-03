import SwiftUI
import UIKit
import ReplayKit

struct MirrorBroadcastView: View {
    @ObservedObject var store: LinkStore
    @State private var expires: Date?
    @State private var message = ""
    @State private var allProviders = false
    private var broadcastBundle: Bundle? {
        guard let url = Bundle.main.builtInPlugInsURL?.appendingPathComponent("NextPhoneBroadcast.appex") else { return nil }
        return Bundle(url: url)
    }

    var body: some View {
        Form {
            Section("USB screen broadcast · Experimental") {
                Text("Connect the trusted USB cable. Open iPhone mirror → Live USB on Windows, then prepare and start broadcasting here.")
                Button("Prepare broadcast") {
                    guard let pair = store.pairing else { message = "Pair your Windows PC first."; return }
                    do {
                        try MirrorSession.prepare(token: pair.token)
                        expires = Date().addingTimeInterval(120)
                        message = "Secure session saved and verified. Use the round recording button or Control Centre."
                    } catch { expires = nil; message = error.localizedDescription }
                }.disabled(store.pairing == nil || broadcastBundle == nil)
                if let expiry = expires {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let remaining = max(0, Int(ceil(expiry.timeIntervalSince(context.date))))
                        VStack(alignment: .leading, spacing: 10) {
                            Text(remaining > 0 ? "Start within \(remaining) seconds" : "Preparation expired. Prepare again.")
                                .font(.caption).foregroundStyle(.secondary)
                            HStack(spacing: 12) {
                                BroadcastPicker(preferred: allProviders ? nil : broadcastBundle?.bundleIdentifier)
                                    .id(allProviders)
                                    .frame(width: 56, height: 56)
                                    .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                                    .accessibilityLabel("Open iOS system broadcast picker")
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Start system broadcast").font(.headline)
                                    Text("Tap the round recording icon on the left.").font(.caption).foregroundStyle(.secondary)
                                }
                            }.disabled(remaining == 0)
                            Toggle("Show all broadcast providers", isOn: $allProviders)
                                .font(.subheadline).disabled(remaining == 0)
                        }
                    }
                }
                if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
                if expires != nil {
                    Button("Cancel preparation", role: .cancel) { MirrorSession.revoke(); expires = nil; message = "" }
                }
            }
            Section("Control Centre fallback") {
                Text("If the recording icon is missing or does not respond, open Control Centre, touch and hold Screen Recording, choose Next Phone Link USB, and tap Start Broadcast. Keep the microphone off.")
                Text("If Next Phone Link USB is missing from that list, refresh app registrations in TrollStore if the option is available, then reopen this app. Do not uninstall the app just to refresh registration.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Diagnostics") {
                LabeledContent("Embedded extension", value: broadcastBundle == nil ? "Missing" : "Present")
                Text(broadcastBundle?.bundleIdentifier ?? "No broadcast extension found in app bundle.")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                LabeledContent("Shared container", value: (try? MirrorSession.location()) == nil ? "Unavailable" : "Available")
                Text("Session: " + MirrorSession.diagnostic).font(.footnote).foregroundStyle(.secondary)
                Text("Presence in the app bundle does not prove registration by iOS. If Control Centre does not list the extension, use the original Screenshot mode. Live USB targets up to 60 FPS with adaptive 480–900 pixel short-edge resolution. The achieved FPS depends on the device and PC. No audio is sent.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("Live USB mirror").navigationBarTitleDisplayMode(.inline)
    }
}
private struct BroadcastPicker: UIViewRepresentable {
    let preferred: String?
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        // ReplayKit creates its internal button during initialization.
        // Supply a nonzero frame instead of relying on SwiftUI to resize it later.
        let view = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
        view.preferredExtension = preferred
        view.showsMicrophoneButton = false
        view.tintColor = .systemBlue
        view.isUserInteractionEnabled = true
        view.setNeedsLayout()
        return view
    }
    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = preferred
        uiView.tintColor = .systemBlue
    }
}
