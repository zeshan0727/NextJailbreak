import SwiftUI
import ReplayKit

struct MirrorBroadcastView: View {
    @ObservedObject var store: LinkStore
    @State private var ready = false
    @State private var message = ""
    var body: some View {
        Form {
            Section("USB screen broadcast · Experimental") {
                Text("Open the iPhone mirror on Windows and choose Live USB. Connect your trusted USB cable. No additional PC driver is installed.")
                Text("Screen frames are encrypted and sent only to your paired PC over the local USB tunnel. No audio is captured. Start and stop the broadcast using the iOS system controls.")
                Button("Prepare broadcast") {
                    guard let pair = store.pairing else { message = "Pair your Windows PC first."; return }
                    do {
                        try MirrorSession.prepare(token: pair.token)
                        ready = true
                        message = "Tap the broadcast button within two minutes, then choose Start Broadcast."
                    } catch { ready = false; message = error.localizedDescription }
                }.disabled(store.pairing == nil)
                if ready {
                    HStack {
                        Text("Start system broadcast")
                        Spacer()
                        BroadcastPicker().frame(width: 54, height: 54)
                    }
                }
                if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
                Button("Cancel preparation", role: .cancel) { MirrorSession.revoke(); ready = false; message = "" }
            }
            Section("Compatibility") {
                Text("Requires the embedded ReplayKit extension to register correctly in TrollStore. If the broadcast is unavailable or the connection fails, use the original Screenshot mode on Windows. Live frames are reduced to 900 pixels on the shorter edge; use Screenshot mode for exact native-resolution captures.")
            }
        }.navigationTitle("Live USB mirror").navigationBarTitleDisplayMode(.inline)
    }
}
private struct BroadcastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let view = RPSystemBroadcastPickerView(frame: .zero)
        view.preferredExtension = "uk.zeshanbarvi.nextphonelink.broadcast"
        view.showsMicrophoneButton = false
        return view
    }
    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
