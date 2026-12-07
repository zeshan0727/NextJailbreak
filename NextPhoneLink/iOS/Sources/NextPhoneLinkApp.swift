import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit
import PhotosUI
import QuickLook
import ImageIO
import CoreTransferable

@main struct NextPhoneLinkApp: App {
    @StateObject private var store = LinkStore()
    @Environment(\.scenePhase) private var phase
    @AppStorage("npl.appearance") private var appearance = "System"
    var body: some Scene {
        WindowGroup {
            LinkHome(store: store)
                .preferredColorScheme(appearance == "Light" ? .light : appearance == "Dark" ? .dark : nil)
                .onAppear { store.setActive(phase == .active) }
                .onChange(of: phase) { value in
                    if value == .active { store.setActive(true) }
                    else if value == .background { store.setActive(false) }
                }
        }
    }
}

private let linkBlue = Color(red: 0.255, green: 0.412, blue: 0.863)
private let linkNavy = Color(red: 0.09, green: 0.17, blue: 0.31)
private struct LinkCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(scheme == .dark ? Color(uiColor: .secondarySystemGroupedBackground) : .white,
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
private struct LinkBadge: View {
    let title: String
    let color: Color
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).font(.caption.weight(.semibold))
        }.foregroundStyle(color)
    }
}
private enum LinkModal: Identifiable {
    case files, scan, qr, pair, usbPair, preview(FileChoice)
    var id: String {
        switch self {
        case .files: return "files"
        case .scan: return "scan"
        case .qr: return "qr"
        case .pair: return "pair"
        case .usbPair: return "usbPair"
        case .preview(let item): return "preview-" + item.id
        }
    }
}
private enum LinkTab: Hashable { case home, files, settings }
private enum FileFilter: String, CaseIterable { case all = "All", received = "Received", sent = "Sent" }
private struct FileChoice: Identifiable {
    let id: String
    let name: String
    let url: URL
}
struct LinkHome: View {
    @ObservedObject var store: LinkStore
    @Environment(\.colorScheme) private var scheme
    @AppStorage("npl.appearance") private var appearance = "System"
    @State private var tab: LinkTab = .home
    @State private var code = ""
    @State private var modal: LinkModal?
    @State private var showPhotos = false
    @State private var invalid = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var photoBusy = false
    @State private var filter: FileFilter = .all
    @State private var search = ""
    @State private var showDisconnect = false
    @State private var removeFile: FileChoice?
    @State private var renameFile: FileChoice?
    @State private var renameText = ""
    private var connected: Bool { store.status.hasPrefix("Connected") }
    private var background: Color { scheme == .dark ? Color(uiColor: .systemGroupedBackground) : Color(red: 0.969, green: 0.969, blue: 0.961) }
    private var filtered: [TransferRow] {
        store.fileRows.filter { row in
            (filter == .all || (filter == .received && row.direction == "From Windows") || (filter == .sent && row.direction == "To Windows")) &&
            (search.isEmpty || row.name.localizedCaseInsensitiveContains(search))
        }
    }
    private var pending: [TransferRow] { store.fileRows.filter { $0.status == "Receiving" || $0.status == "Queued / sending" } }
    private var tabs: some View {
        TabView(selection: $tab) {
            NavigationStack { home }.tabItem { Label("Home", systemImage: "house.fill") }.tag(LinkTab.home)
            NavigationStack { files }.tabItem { Label("Files", systemImage: "folder.fill") }.tag(LinkTab.files)
            NavigationStack { settings }.tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag(LinkTab.settings)
        }
        .tint(linkBlue)
    }
    private var filePresentation: some View {
        AnyView(tabs)
        .sheet(item: $modal) { item in
            switch item {
            case .files:
                NativeFilePicker(onPick: { urls in
                    modal = nil
                    Task {for url in urls {await store.queueFile(url)}}
                }, onCancel: { modal = nil })
            case .scan:
                DocumentScanner { result in
                    modal = nil
                    switch result {
                    case .success(let url)?: Task {await store.queueFile(url);try? FileManager.default.removeItem(at:url)}
                    case .failure(let error)?: store.fileMessage = error.localizedDescription
                    case nil: break
                    }
                }.ignoresSafeArea()
            case .qr:
                PairingScanner(onCode: { code in
                    let ok = store.connect(code)
                    if ok { modal = nil }
                    return ok
                })
            case .pair:
                manualPair
            case .usbPair:
                UsbPairingView(store: store)
            case .preview(let file):
                NavigationStack {
                    VStack(spacing: 12) {
                        if QLPreviewController.canPreview(file.url as NSURL) {
                            LinkFilePreview(url: file.url)
                        } else {
                            Spacer()
                            Image(systemName: "doc.fill").font(.system(size: 48)).foregroundStyle(linkBlue)
                            Text(file.name).font(.headline).multilineTextAlignment(.center)
                            Text("No built-in preview for this file type.").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                        }
                        ShareLink(item: file.url) { Label("Share file", systemImage: "square.and.arrow.up") }
                            .buttonStyle(.borderedProminent).padding(.bottom, 12)
                    }.navigationTitle(file.name).navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { modal = nil } } }
                }
            }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photos, maxSelectionCount: 10, matching: .any(of:[.images,.videos]), preferredItemEncoding: .current)
    }
    private var disconnectConfirmation: some View {
        AnyView(filePresentation)
        .alert("Disconnect this PC?", isPresented: $showDisconnect) {
            Button("Disconnect", role: .destructive) { store.disconnect() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your local documents remain on this iPhone. You can pair again using USB or QR.") }
    }
    private var renameConfirmation: some View {
        AnyView(disconnectConfirmation)
        .alert("Rename local file", isPresented: Binding(get: { renameFile != nil }, set: { if !$0 { renameFile = nil } })) {
            TextField("File name", text: $renameText).autocorrectionDisabled()
            Button("Save") { if let item = renameFile { store.renameLocalFile(item.id, to: renameText) }; renameFile = nil }
            Button("Cancel", role: .cancel) { renameFile = nil }
        } message: { Text("This changes the iPhone copy only. A subsequent Windows rename may replace it.") }
    }
    private var deleteConfirmation: some View {
        AnyView(renameConfirmation)
        .alert("Delete local copy?", isPresented: Binding(get: { removeFile != nil }, set: { if !$0 { removeFile = nil } })) {
            Button("Delete", role: .destructive) { if let item = removeFile { store.removeLocalFile(item.id) }; removeFile = nil }
            Button("Cancel", role: .cancel) { removeFile = nil }
        } message: { Text("The Windows copy will not be deleted.") }
    }
    var body: some View {
        AnyView(deleteConfirmation)
        .onChange(of: photos) { items in
            guard !items.isEmpty else { return }
            photos = []
            photoBusy = true
            Task { await importPhotos(items); photoBusy = false }
        }
    }
    private func page<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18, content: content)
                .frame(maxWidth: 620).padding(.horizontal, 18).padding(.vertical, 12)
                .frame(maxWidth: .infinity)
        }.background(background).scrollDismissesKeyboard(.interactively)
    }
    private var home: some View {
        page {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("NEXT PHONE LINK").font(.caption.weight(.semibold)).tracking(1.8).foregroundStyle(.secondary)
                    Text("Your devices").font(.largeTitle.bold())
                }
                Spacer()
                Button { modal = .qr } label: {
                    Image(systemName: "qrcode.viewfinder").font(.system(size: 20, weight: .medium))
                        .frame(width: 44, height: 44).background(linkBlue.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
                }.accessibilityLabel("Scan Windows pairing QR")
            }
            connectionCard
            Text("Quick actions").font(.headline)
            HStack(alignment: .top, spacing: 12) {
                Button { modal = .files } label: { quickTile("Send files", detail: "Documents & media", icon: "arrow.up.doc", color: linkBlue) }
                    .buttonStyle(.plain).disabled(store.pairing == nil)
                Button { showPhotos = true } label: {
                    quickTile("Photos / videos", detail: photoBusy ? "Importing…" : "Photo library", icon: "photo.on.rectangle", color: .teal)
                }.buttonStyle(.plain).disabled(store.pairing == nil || photoBusy)
            }
            HStack(spacing: 12) {
                Button { modal = .scan } label: { quickTile("Scan document", detail: "Create a PDF", icon: "doc.viewfinder", color: .orange) }
                    .buttonStyle(.plain).disabled(store.pairing == nil || !VNDocumentCameraViewController.isSupported)
                NavigationLink { SharedNotes(store: store) } label: { quickTile("Shared notes", detail: "Text between devices", icon: "note.text", color: .purple) }.buttonStyle(.plain)
            }
            HStack {
                Text("Recent activity").font(.headline)
                Spacer()
                Button("See all") { tab = .files }.font(.subheadline.weight(.medium))
            }
            LinkCard {
                if store.fileRows.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Label("No transfers yet", systemImage: "tray").font(.subheadline.weight(.medium))
                        Text("Send a file to or from your Windows PC.").font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 5)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(store.fileRows.prefix(3))) { row in
                            fileRow(row, compact: true)
                            if row.id != store.fileRows.prefix(3).last?.id { Divider().padding(.leading, 48) }
                        }
                    }
                }
            }
            feedback
        }.navigationBarHidden(true)
    }
    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                LinkBadge(title: connected ? "Connected" : store.pairing == nil ? "Not paired" : "Reconnecting", color: connected ? Color(red: 0.55, green: 0.94, blue: 0.74) : .orange)
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(.white.opacity(0.11), in: Capsule())
                Spacer()
                Button { store.requestSync() } label: { Image(systemName: "arrow.triangle.2.circlepath").font(.body.weight(.semibold)) }
                    .accessibilityLabel("Sync now").disabled(store.pairing == nil)
            }
            HStack(spacing: 14) {
                Image(systemName: "desktopcomputer").font(.system(size: 38, weight: .light)).foregroundStyle(Color(red: 0.70, green: 0.79, blue: 0.98))
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.pairing == nil ? "Connect Windows" : "My Windows PC").font(.title3.bold())
                    Text(store.pairing == nil ? "Pair using USB or QR" : store.status).font(.subheadline).foregroundStyle(.white.opacity(0.72))
                    if let host = store.pairing?.host { Text(host).font(.caption).foregroundStyle(.white.opacity(0.60)) }
                }
                Spacer(minLength: 0)
            }
            Rectangle().fill(.white.opacity(0.18)).frame(height: 1)
            HStack(spacing: 15) {
                Label("File sync", systemImage: connected ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(connected ? Color(red: 0.55, green: 0.94, blue: 0.74) : .white.opacity(0.65))
                Spacer()
                Label("Notifications · Bluetooth", systemImage: "bell")
                    .foregroundStyle(.white.opacity(0.82))
            }.font(.caption.weight(.medium))
            if store.pairing == nil {
                Button { modal = (store.mode == "USB" || store.mode == "Auto") ? .usbPair : .qr } label: {
                    Label((store.mode == "USB" || store.mode == "Auto") ? "Pair via USB" : "Pair Windows PC", systemImage: (store.mode == "USB" || store.mode == "Auto") ? "cable.connector" : "qrcode.viewfinder").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).tint(linkBlue)
            }
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .background(linkNavy, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
    }
    private func quickTile(_ title: String, detail: String, icon: String, color: Color) -> some View {
        LinkCard {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium))
                    .foregroundStyle(color).frame(width: 39, height: 39)
                    .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private var files: some View {
        page {
            LinkBadge(title: connected ? "PC connected" : store.status, color: connected ? .green : .orange)
            HStack {
                Text("Files").font(.largeTitle.bold())
                Spacer()
                Menu {
                    Button { modal = .files } label: { Label("Send files", systemImage: "doc") }
                    PhotosPicker(selection: $photos, maxSelectionCount: 10, matching: .any(of:[.images,.videos]), preferredItemEncoding: .current) { Label("Send photos / videos", systemImage: "photo.on.rectangle") }
                    Button { modal = .scan } label: { Label("Scan document", systemImage: "doc.viewfinder") }.disabled(!VNDocumentCameraViewController.isSupported)
                } label: {
                    Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(linkBlue, in: Circle())
                }.disabled(store.pairing == nil || photoBusy).accessibilityLabel("Add files")
            }
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search files", text: $search).autocorrectionDisabled()
                if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) } }
            }.padding(11).background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
            Picker("File filter", selection: $filter) {
                ForEach(FileFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            if let row = pending.first {
                VStack(alignment: .leading, spacing: 8) {
                    Text("TRANSFERRING" + (pending.count > 1 ? " · \(pending.count) queued" : "")).font(.caption2.weight(.bold)).tracking(0.7).foregroundStyle(linkBlue)
                    HStack {
                        Text(row.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Spacer()
                        Text("\(Int(fraction(row) * 100))%").font(.caption.weight(.semibold)).monospacedDigit()
                    }
                    ProgressView(value: fraction(row)).tint(linkBlue)
                    Text("\(bytes(row.progress)) of \(bytes(row.size)) · \(row.status)").font(.caption2).foregroundStyle(.secondary)
                }.padding(14).background(linkBlue.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
            }
            HStack {
                Text("FILES · \(filtered.count)").font(.caption.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                Spacer()
                Button { store.requestSync() } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("Refresh files")
            }
            LinkCard {
                if filtered.isEmpty {
                    VStack(spacing: 9) {
                        Image(systemName: "folder").font(.title2).foregroundStyle(.secondary)
                        Text(search.isEmpty ? "No files" : "No matching files").font(.subheadline.weight(.medium))
                        Text(search.isEmpty ? "Files sent or received appear here." : "Try another search.").font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).padding(.vertical, 25)
                } else {
                    VStack(spacing: 0) {
                        ForEach(filtered) { row in
                            fileRow(row, compact: false)
                            if row.id != filtered.last?.id { Divider().padding(.leading, 48) }
                        }
                    }
                }
            }
            if !store.syncFolderName.isEmpty {
                Label("Live folder sync while active", systemImage: "folder.badge.gearshape")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Text("Files → On My iPhone → Next Phone Link → \(store.syncFolderName)").font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
            }
            feedback
        }.navigationBarHidden(true)
    }
    private func fraction(_ row: TransferRow) -> Double { row.size > 0 ? max(0, min(1, Double(row.progress) / Double(row.size))) : 0 }
    private func bytes(_ size: Int64) -> String { ByteCountFormatter.string(fromByteCount: size, countStyle: .file) }
    private func fileRow(_ row: TransferRow, compact: Bool) -> some View {
        let ext = (row.name as NSString).pathExtension.lowercased()
        let color: Color = ext == "pdf" ? .red : ["xlsx","xls","csv"].contains(ext) ? .green : ["zip","rar"].contains(ext) ? .orange : linkBlue
        let done = row.status == "Delivered" || row.status == "Received"
        return HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.12)).frame(width: 39, height: 39)
                Text(ext.isEmpty ? "FILE" : String(ext.prefix(4)).uppercased()).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(row.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text("\(bytes(row.size)) · \(done ? (row.direction == "To Windows" ? "Sent" : "Received") : row.status)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if !done { ProgressView(value: fraction(row)).tint(linkBlue) }
            }
            Spacer(minLength: 4)
            if let url = row.url {
                let item = FileChoice(id: row.id, name: row.name, url: url)
                if compact {
                    Button { modal = .preview(item) } label: { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                        .accessibilityLabel("Open \(row.name)")
                } else {
                    Menu {
                        Button { modal = .preview(item) } label: { Label("Open", systemImage: "doc") }
                        ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                        if done {
                            Button { renameText = row.name; renameFile = item } label: { Label("Rename local copy", systemImage: "pencil") }
                            Button(role: .destructive) { removeFile = item } label: { Label("Delete local copy", systemImage: "trash") }
                        }
                    } label: {
                        Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(.secondary).frame(width: 32, height: 36)
                    }.accessibilityLabel("Actions for \(row.name)")
                }
            }
        }.padding(.vertical, 10)
    }
    private var settings: some View {
        page {
            Text("Settings").font(.largeTitle.bold())
            LinkCard {
                HStack(spacing: 12) {
                    Image(systemName: "desktopcomputer").font(.title3).foregroundStyle(.white).frame(width: 44, height: 44)
                        .background(linkNavy, in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(store.pairing == nil ? "No paired PC" : "My Windows PC").font(.subheadline.weight(.semibold))
                        LinkBadge(title: store.pairing == nil ? "Not paired" : connected ? "Connected" : "Paired device", color: connected ? .green : .secondary)
                    }
                    Spacer()
                    Button { modal = .qr } label: { Image(systemName: "qrcode.viewfinder").font(.title3) }.accessibilityLabel("Pair a PC")
                }
            }
            sectionTitle("CONNECTION")
            LinkCard {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("File connection", selection: $store.mode) {
                        ForEach(["Auto","USB","Bluetooth","Wi-Fi"], id: \.self) { Text($0 == "Auto" ? "Automatic · USB then Bluetooth" : $0).tag($0) }
                    }.pickerStyle(.menu)
                    Divider()
                    connectionLine("USB", icon: "cable.connector", detail: store.status == "Connected · USB" ? "Connected" : "Data cable", live: store.status == "Connected · USB")
                    Divider()
                    connectionLine("Wi-Fi", icon: "wifi", detail: store.status == "Connected · Wi-Fi" ? "Connected" : "Local network", live: store.status == "Connected · Wi-Fi")
                    Divider()
                    connectionLine("Bluetooth", icon: "bolt.horizontal.circle", detail: store.status == "Connected · Bluetooth" ? "File link active" : (store.mode == "Auto" ? "Automatic fallback" : "Available"), live: store.status == "Connected · Bluetooth")
                }
            }
            sectionTitle("SYNC & NOTIFICATIONS")
            LinkCard {
                VStack(alignment: .leading, spacing: 14) {
                    NavigationLink { MirrorBroadcastView(store: store) } label: { Label("Live USB mirror", systemImage: "rectangle.inset.filled.and.person.filled") }
                    Divider()
                    NavigationLink { notificationHelp } label: {
                        HStack {
                            Label("Notification forwarding", systemImage: "bell.badge").foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }.font(.subheadline)
                    }
                    Divider()
                    connectionLine("Auto-save files", icon: "tray.and.arrow.down", detail: store.pairing == nil ? "Pair first" : "Enabled", live: store.pairing != nil)
                    Divider()
                    connectionLine("Live folder sync", icon: "folder.badge.gearshape", detail: store.pairing == nil ? "Pair first" : "While active", live: store.pairing != nil)
                    if let last = store.lastSync { Text("Last sync \(last.formatted(date: .omitted, time: .standard))").font(.caption).foregroundStyle(.secondary) }
                }
            }
            sectionTitle("APPEARANCE")
            LinkCard {
                Picker("Appearance", selection: $appearance) {
                    ForEach(["System","Light","Dark"], id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented)
            }
            sectionTitle("DEVICE & STORAGE")
            LinkCard {
                VStack(alignment: .leading, spacing: 14) {
                    Button { modal = .usbPair } label: { Label("Pair via USB", systemImage: "cable.connector") }
                    Button { modal = .qr } label: { Label("Scan pairing QR", systemImage: "qrcode.viewfinder") }
                    Divider()
                    Button { modal = .pair } label: { Label("Manual pairing", systemImage: "keyboard") }
                    Divider()
                    NavigationLink { SharedNotes(store: store) } label: { Label("Shared notes", systemImage: "note.text") }
                    Divider()
                    Button { tab = .files } label: { Label("Storage & transfer history", systemImage: "externaldrive") }
                    if store.pairing != nil {
                        Divider()
                        Button(role: .destructive) { showDisconnect = true } label: { Label("Disconnect PC", systemImage: "link.badge.plus") }
                    }
                }.font(.subheadline)
            }
            feedback
            Text("Next Phone Link · \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.6.0")").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }.navigationBarHidden(true)
    }
    private func sectionTitle(_ name: String) -> some View {
        Text(name).font(.caption2.weight(.semibold)).tracking(1).foregroundStyle(.secondary)
    }
    private func connectionLine(_ title: String, icon: String, detail: String, live: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).foregroundStyle(live ? .green : linkBlue).frame(width: 24)
            Text(title).font(.subheadline)
            Spacer()
            Text(detail).font(.caption).foregroundStyle(live ? .green : .secondary)
        }
    }
    private var notificationHelp: some View {
        List {
            Section("Windows notifications") {
                Text("Pair this iPhone with the PC in Bluetooth settings. In the iPhone’s Bluetooth device details, enable Share System Notifications if available.")
                Text("Open Notifications in Next Phone Link on Windows and select this iPhone. USB file transfer can remain connected at the same time.")
            }
            Section("Connection status") {
                Text("Windows reports the actual Bluetooth notification connection. This iOS app cannot read other apps’ notifications or verify the Windows ANCS subscription.")
            }
            Section("Received files") {
                Button { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) } label: { Label("Open app settings", systemImage: "gearshape") }
                Text("Allow this app’s notifications to receive alerts for incoming files.")
            }
        }.navigationTitle("Notifications").navigationBarTitleDisplayMode(.inline)
    }
    @ViewBuilder private var feedback: some View {
        if let error = store.storageError { Text(error).font(.caption).foregroundStyle(.red) }
        if !store.fileMessage.isEmpty { Text(store.fileMessage).font(.caption).foregroundStyle(.secondary) }
        if !store.diagnostic.isEmpty { Text(store.diagnostic).font(.caption).foregroundStyle(.secondary) }
    }
    private var manualPair: some View {
        NavigationStack {
            Form {
                Section("Pairing code") {
                    Text("Copy the pairing code from Windows and transfer it privately.")
                    TextEditor(text: $code).frame(minHeight: 120).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Paste from clipboard") { code = UIPasteboard.general.string ?? "" }
                    Button("Connect") { if store.connect(code) { code = ""; modal = nil } else { invalid = true } }.buttonStyle(.borderedProminent)
                }
            }.navigationTitle("Pair PC").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { code = ""; modal = nil } } }
                .alert("Invalid pairing or storage error", isPresented: $invalid) { Button("OK", role: .cancel) {} }
        }
    }
    @MainActor private func importPhotos(_ items: [PhotosPickerItem]) async {
        var errors:[String]=[]
        for item in items {
            do {
                guard let media=try await item.loadTransferable(type:LibraryMedia.self) else{
                    errors.append("A photo or video was unavailable.");continue
                }
                defer{try? FileManager.default.removeItem(at:media.url.deletingLastPathComponent())}
                await store.queueFile(media.url)
                if store.fileMessage != "Queued for Windows"{errors.append(store.fileMessage)}
            }catch{errors.append(error.localizedDescription)}
        }
        if !errors.isEmpty{store.fileMessage=errors.joined(separator:" ")}
    }
}

// The Photos provider owns its temporary URL. Copy it before returning from
// the import closure, with no Data(contentsOf:) or image/video transcoding.
private struct LibraryMedia: Transferable {
    let url:URL
    static var transferRepresentation:some TransferRepresentation {
        FileRepresentation(importedContentType:.movie){received in
            try copy(received.file,kind:"Video",fallback:"mov")
        }
        FileRepresentation(importedContentType:.image){received in
            try copy(received.file,kind:"Photo",fallback:"jpg")
        }
    }
    private static func copy(_ source:URL,kind:String,fallback:String)throws->LibraryMedia {
        let fm=FileManager.default
        let directory=fm.temporaryDirectory.appendingPathComponent("NPLMedia-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        do{
            let actualType=try? source.resourceValues(forKeys:[.contentTypeKey]).contentType
            var ext=source.pathExtension
            if ext.isEmpty,kind=="Photo",let image=CGImageSourceCreateWithURL(source as CFURL,nil),let type=CGImageSourceGetType(image){
                ext=UTType(type as String)?.preferredFilenameExtension ?? ""
            }
            if ext.isEmpty{ext=actualType?.preferredFilenameExtension ?? fallback}
            let name=kind+"-"+String(UUID().uuidString.prefix(12))+"."+ext
            let url=directory.appendingPathComponent(String(name))
            try fm.copyItem(at:source,to:url)
            return LibraryMedia(url:url)
        }catch{try? fm.removeItem(at:directory);throw error}
    }
}

private struct LinkFilePreview: UIViewControllerRepresentable {
    let url: URL
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}
}

private struct SharedNotes: View {
    @ObservedObject var store: LinkStore
    @State private var draft = ""
    @State private var editing: String?
    var body: some View {
        List {
            Section(editing == nil ? "New shared item" : "Edit shared item") {
                TextEditor(text: $draft).frame(minHeight: 100).accessibilityLabel("Shared item")
                HStack {
                    Button(editing == nil ? "Add item" : "Save changes") {
                        if store.save(text: draft, id: editing) { draft = ""; editing = nil }
                    }.buttonStyle(.borderedProminent)
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.utf8.count > 4096 || store.storageError != nil)
                    if editing != nil { Button("Cancel") { draft = ""; editing = nil } }
                    Spacer()
                    Text("\(draft.utf8.count)/4096").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Shared items · \(store.visible.count)") {
                if store.visible.isEmpty { Text("Add a note on either device to begin.").foregroundStyle(.secondary) }
                ForEach(store.visible) { item in
                    Button { editing = item.id; draft = item.text } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.text).foregroundStyle(.primary)
                            Text("Tap to edit · revision \(item.revision)").font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 5)
                    }.swipeActions {
                        Button(role: .destructive) { store.save(text: "", id: item.id, deleted: true); if editing == item.id { editing = nil; draft = "" } } label: { Label("Delete", systemImage: "trash") }
                    }
                }
            }
        }.navigationTitle("Shared notes").navigationBarTitleDisplayMode(.inline)
    }
}
