import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit

@main struct NextPhoneLinkApp: App {
    @StateObject private var store = LinkStore()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            LinkHome(store: store)
                .onAppear { store.setActive(phase == .active) }
                .onChange(of: phase) { phase in
                    if phase == .active {store.setActive(true)}
                    else if phase == .background {store.setActive(false)}
                }
        }
    }
}
struct LinkHome: View {
    @ObservedObject var store: LinkStore
    @State private var code = ""
    @State private var draft = ""
    @State private var editing: String?
    @State private var showPair = false
    @State private var showPairScanner = false
    @State private var invalid = false
    @State private var importing = false
    @State private var scanning = false
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "desktopcomputer.and.arrow.down").font(.title2).foregroundStyle(Color.indigo)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(store.status).font(.headline)
                            Text(store.pairing?.host ?? "Connect your Windows PC").font(.subheadline).foregroundStyle(.secondary)
                            if let last = store.lastSync { Text("Last sync \(last.formatted(date: .omitted, time: .standard))").font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Circle().fill(store.status.hasPrefix("Connected") ? Color.green : Color.orange).frame(width: 10, height: 10)
                    }
                    Picker("Connection", selection: $store.mode) { Text("Bluetooth").tag("Bluetooth"); Text("Wi-Fi").tag("Wi-Fi"); Text("USB").tag("USB"); Text("Auto").tag("Auto") }
                    if store.mode == "USB" {Text("Connect a trusted data cable. Enable USB in Windows. Transfers resume automatically when reopened.").font(.caption).foregroundStyle(.secondary)}
                    if !store.diagnostic.isEmpty { Text(store.diagnostic).font(.caption).foregroundStyle(.secondary) }
                    Button {showPairScanner=true} label:{Label(store.pairing == nil ? "Scan Windows pairing QR" : "Scan new pairing QR",systemImage:"qrcode.viewfinder")}
                    Button("Manual pairing code") {showPair=true}
                    Text("For Windows notification mirroring, pair in Bluetooth settings and allow Share System Notifications. USB file transfers can remain active.").font(.caption2).foregroundStyle(.secondary)
                    if store.pairing != nil { Button("Disconnect", role: .destructive) { store.disconnect() } }
                } header: { Text("Device link") }
                Section {
                    if !store.syncFolderName.isEmpty {Label("Files → On My iPhone → Next Phone Link → \(store.syncFolderName)",systemImage:"folder.badge.plus").font(.caption).foregroundStyle(.secondary)
                        Text("Files dropped directly in Next Phone Link are also imported. Reopen the app to sync.").font(.caption2).foregroundStyle(.secondary)}
                    Button {importing=true} label:{Label("Send files",systemImage:"paperclip")}
                        .disabled(store.pairing==nil)
                    Button {scanning=true} label:{Label("Scan document to Windows",systemImage:"doc.viewfinder")}
                        .disabled(store.pairing==nil || !VNDocumentCameraViewController.isSupported)
                    if !store.fileMessage.isEmpty {Text(store.fileMessage).font(.caption).foregroundStyle(.secondary)}
                    ForEach(store.fileRows) { row in
                        VStack(alignment:.leading,spacing:5){
                            Text(row.name).font(.subheadline.weight(.semibold))
                            Text("\(row.direction) · \(row.status) · \(ByteCountFormatter.string(fromByteCount:row.size,countStyle:.file))").font(.caption).foregroundStyle(.secondary)
                            if row.progress < row.size {ProgressView(value:Double(row.progress),total:Double(row.size))}
                            if let url=row.url {ShareLink(item:url){Label("Open / Share",systemImage:"square.and.arrow.up").font(.caption)}}
                        }
                    }
                } header:{Text("File transfers")}
                if let error = store.storageError { Section { Text(error).foregroundStyle(.red) } }
                Section {
                    TextEditor(text: $draft).frame(minHeight: 85).accessibilityLabel("Shared item")
                    HStack {
                        Button(editing == nil ? "Add item" : "Save changes") {
                            if store.save(text: draft, id: editing) { draft = ""; editing = nil }
                        }.buttonStyle(.borderedProminent)
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.utf8.count > 4096 || store.storageError != nil)
                        if editing != nil { Button("Cancel") { draft = ""; editing = nil } }
                        Spacer(); Text("\(draft.utf8.count)/4096").font(.caption).foregroundStyle(.secondary)
                    }
                } header: { Text(editing == nil ? "New shared item" : "Edit shared item") }
                Section {
                    if store.visible.isEmpty { Text("Add a note on either device to begin.").foregroundStyle(.secondary) }
                    ForEach(store.visible) { item in
                        Button { editing = item.id; draft = item.text } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.text).foregroundStyle(.primary)
                                Text("Tap to edit · revision \(item.revision)").font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, 5)
                        }.swipeActions { Button(role: .destructive) { store.save(text: "", id: item.id, deleted: true); if editing == item.id { editing = nil; draft = "" } } label: { Label("Delete", systemImage: "trash") } }
                    }
                } header: { Text("Shared items · \(store.visible.count)") }
            }
            .sheet(isPresented:$importing){
                NativeFilePicker(onPick:{urls in
                    for url in urls{store.queueFile(url)}
                    importing=false
                },onCancel:{importing=false})
            }
            .fullScreenCover(isPresented:$scanning){
                DocumentScanner{result in
                    scanning=false
                    switch result {case .success(let url)?:store.queueFile(url);try? FileManager.default.removeItem(at:url)
                    case .failure(let error)?:store.fileMessage=error.localizedDescription
                    case nil:break}
                }.ignoresSafeArea()
            }
            .navigationTitle("Next Phone Link")
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button { store.requestSync() } label: { Image(systemName: "arrow.triangle.2.circlepath") }.accessibilityLabel("Sync now") } }
            .sheet(isPresented:$showPairScanner){PairingScanner(onCode:{store.connect($0)})}
            .sheet(isPresented: $showPair) {
                NavigationStack {
                    Form {
                        Section("Pairing code") {
                            Text("On Windows, select Copy pairing code. Transfer it privately and paste it here. For Bluetooth, enable Bluetooth on both devices. Wi-Fi is optional and requires an authorized local network.")
                            TextEditor(text: $code).frame(minHeight: 120).autocorrectionDisabled().textInputAutocapitalization(.never)
                            Button("Paste from clipboard") { code = UIPasteboard.general.string ?? "" }
                            Button("Connect") { if store.connect(code) { code = ""; showPair = false } else { invalid = true } }.buttonStyle(.borderedProminent)
                        }
                    }.navigationTitle("Pair PC").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { code = ""; showPair = false } } }
                    .alert("Invalid pairing or storage error", isPresented: $invalid) { Button("OK", role: .cancel) {} }
                }
            }
        }.tint(.indigo)
    }
}
