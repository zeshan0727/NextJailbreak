import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct SettingsNotice: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

private enum ImportSource {
    case files
    case googleDrive
}

struct SettingsView: View {
    @EnvironmentObject private var store: LedgerStore
    let onAdd: (TransactionType) -> Void
    @StateObject private var backupSync = BackupSyncService.shared
    @StateObject private var deviceSync = DeviceSyncService.shared
    @AppStorage(DeviceSyncService.enabledKey) private var deviceSyncEnabled = false
    @AppStorage("DailyLedgerICloudSync") private var iCloudSyncEnabled = false
    @State private var selectedCurrency = "QAR"
    @State private var exportingBackup = false
    @State private var showingImporter = false
    @State private var stagedImportResult: Result<Data, Error>?
    @State private var showingNativeBackupPicker = false
    @State private var backupExportURL: URL?
    @State private var pendingImportData: Data?
    @State private var importPreview = ""
    @State private var showingImportConfirmation = false
    @State private var importSource = ImportSource.files
    @State private var exportingGoogleDrive = false
    @State private var notice: SettingsNotice?
    @State private var deepSeekAPIKey = ""
    @State private var deepSeekConnected = DeepSeekService.shared.hasAPIKey
    @State private var testingDeepSeek = false
    @State private var openAIAPIKey = ""
    @State private var openAIConnected = OpenAIService.shared.hasAPIKey
    @State private var testingOpenAI = false
    @State private var openAISaveStatus = ""
    @AppStorage("OpenAIModel") private var openAIModel = "gpt-4.1-nano"
    @AppStorage("DeepSeekModel") private var deepSeekModel = "deepseek-v4-flash"
    @AppStorage("DailyLedgerAppearance") private var appearance = AppAppearance.system.rawValue
    @State private var showingSMSStatus = true
    @AppStorage("AccountingPeriodLockEnabled") private var accountingPeriodLockEnabled = false
    @AppStorage("AccountingPeriodLockThroughTimestamp") private var accountingPeriodLockThroughTimestamp = 0.0

    private let currencies = ["QAR", "USD", "GBP", "EUR", "AED", "SAR", "PKR", "INR"]

    var body: some View {
        backupPickerPresentation
    }

    // Keep the large legacy Settings layout type-checkable by composing its
    // Files pickers separately from the original NavigationStack expression.
    private var backupPickerPresentation: some View {
        settingsNavigation
            .sheet(isPresented: $showingNativeBackupPicker) {
                if let sourceURL = backupExportURL {
                    LedgerBackupExportPicker(fileURL: sourceURL) { result in
                        showingNativeBackupPicker = false
                        backupExportURL = nil
                        showExportResult(result, format: "JSON backup")
                    }
                }
            }

    }

    private var settingsNavigation: some View {
        NavigationStack {
            NLList {
                Section("General") {
                    NavigationLink {
                        SettingsSectionPage(title: "Display") {
                        Picker("Reporting Currency", selection: $selectedCurrency) {
                            ForEach(currencies, id: \.self) { code in
                                Text(currencyLabel(code)).tag(code)
                            }
                        }
                        Picker("Appearance", selection: $appearance) {
                            ForEach(AppAppearance.allCases) { option in
                                Text(option.rawValue).tag(option.rawValue)
                            }
                        }
                        NavigationLink {
                            TabOrderSettingsView()
                        } label: {
                            SettingsRow(
                                title: "Rearrange Tabs",
                                subtitle: "",
                                icon: "arrow.up.arrow.down",
                                color: AppTheme.blue
                            )
                        }
                        }
                    } label: {
                        SettingsHomeLinkLabel(title: "Display", subtitle: "Currency, appearance and tab order", icon: "paintpalette.fill", tint: NLStyle.segments[4])
                    }
                
                    NavigationLink {
                        SettingsSectionPage(title: "Accounting Period") {
                        LabeledContent("Period Start", value: "1st of every month")
                        LabeledContent("Period Close", value: "Last day of month")
                        Divider()
                        Toggle("Enable Period Lock", isOn: accountingPeriodLockBinding)
                        if accountingPeriodLockEnabled {
                            DatePicker(
                                "Lock Through Date",
                                selection: accountingPeriodLockDateBinding,
                                displayedComponents: .date
                            )
                            Label(
                                "Transactions on or before this date are protected",
                                systemImage: "lock.fill"
                            )
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(.secondary)
                        }
                        }
                    } label: {
                        SettingsHomeLinkLabel(title: "Accounting Period", subtitle: "Calendar month and period lock", icon: "calendar.badge.clock", tint: NLStyle.segments[2])
                    }
                
                }
                Section("Data") {
                    NavigationLink {
                        SettingsGroupedDetailPage(title: "Backup & Sync") {
                            Section {
                                Toggle(isOn: $iCloudSyncEnabled) {
                                    Label("iCloud Drive Sync", systemImage: "icloud.fill")
                                }
                                .tint(NLStyle.tint)

                                Button {
                                    store.syncBackupNow()
                                    backupSync.refreshCloudDiagnostics()
                                } label: {
                                    Label("Back Up to iCloud Now", systemImage: "icloud.and.arrow.up.fill")
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }

                                Button {
                                    backupSync.refreshCloudDiagnostics()
                                } label: {
                                    Label("Check iCloud Connection", systemImage: "checkmark.shield")
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                            } header: {
                                Label("iCloud Backup", systemImage: "icloud")
                            } footer: {
                                Text("Keep iCloud Drive Sync enabled for automatic backups. Remote upload may take time to finish.")
                            }
                            .listRowSeparator(.visible)

                            Section {
                                LabeledContent("Last Device Backup") {
                                    Text(backupSync.lastBackupDate?.formatted(date: .abbreviated, time: .shortened) ?? "Never")
                                        .foregroundStyle(.secondary)
                                }
                                LabeledContent("Last iCloud File Write") {
                                    Text(backupSync.lastCloudBackupDate?.formatted(date: .abbreviated, time: .shortened) ?? "Never")
                                        .foregroundStyle(.secondary)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Backup Status")
                                        .font(.system(.subheadline, design: .rounded).weight(.medium))
                                    Text(backupSync.status)
                                        .font(.system(.caption, design: .rounded))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("iCloud Diagnostics")
                                        .font(.system(.subheadline, design: .rounded).weight(.medium))
                                    Text(backupSync.cloudDiagnostic)
                                        .font(.system(.caption, design: .rounded))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            } header: {
                                Label("Backup Activity", systemImage: "clock.arrow.circlepath")
                            }
                            .listRowSeparator(.visible)

                            Section {
                                Toggle(isOn: $deviceSyncEnabled) {
                                    Label("Sync Across Devices", systemImage: "iphone")
                                }
                                .tint(NLStyle.tint)
                                .onChange(of: deviceSyncEnabled) { enabled in
                                    deviceSync.setEnabled(enabled, store: store)
                                }

                                Button {
                                    deviceSync.syncNow()
                                } label: {
                                    Label("Sync With Other Devices Now", systemImage: "arrow.triangle.2.circlepath")
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .disabled(!deviceSyncEnabled)

                                LabeledContent("Other Devices") {
                                    Text("\(deviceSync.remoteDeviceCount)")
                                        .foregroundStyle(.secondary)
                                }

                                LabeledContent("Last Cloud Check") {
                                    Text(deviceSync.lastSuccessfulPull?.formatted(
                                        date: .abbreviated, time: .shortened) ?? "Not yet confirmed")
                                        .foregroundStyle(.secondary)
                                }

                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Device Sync Status")
                                        .font(.system(.subheadline, design: .rounded).weight(.medium))
                                    Text(deviceSync.status)
                                        .font(.system(.caption, design: .rounded))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            } header: {
                                Label("Device-to-Device Sync", systemImage: "arrow.left.arrow.right")
                            } footer: {
                                Text("Enable on both devices using the same Apple ID and iCloud Drive. New transactions and accounts merge by ID automatically when Next Ledger is opened, updated, or Sync Now is tapped. An initial fresh device also receives settings and budgets. Conflicting edits are reported, never overwritten; deletes and subsequent settings edits are not yet synchronized. Keep iCloud Backup enabled as your recovery copy.")
                            }
                            .listRowSeparator(.visible)

                            Section {
                                Button {
                                    prepareBackupForFiles()
                                } label: {
                                    Label("Export JSON to Files / Google Drive", systemImage: "square.and.arrow.up")
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }

                                LedgerRestoreImportControl(
                                    title: "Import JSON Backup",
                                    symbol: "doc.text.magnifyingglass"
                                )

                                Button {
                                    store.restoreLatestICloudBackup()
                                } label: {
                                    Label("Restore Latest Automatic iCloud Backup",
                                          systemImage: "icloud.and.arrow.down.fill")
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                            } header: {
                                Label("Export & Restore", systemImage: "externaldrive")
                            } footer: {
                                Text("Each action has its own row. JSON selection only previews the backup; merging requires a separate confirmation. For the local fallback, copy a JSON file to On My iPhone → Next Ledger → Imports.")
                            }
                            .listRowSeparator(.visible)
                        }
                    } label: {
                        SettingsHomeLinkLabel(title: "Backup & Sync", subtitle: "iCloud and Google Drive", icon: "icloud.fill", tint: NLStyle.segments[1])
                    }
                
                    NavigationLink {
                        SettingsSectionPage(title: "Planning & Categorization") {
                        Button {
                            let summary = store.automaticallyCategorizeTransactions()
                            notice = SettingsNotice(
                                title: "Categorization Complete",
                                message: "Categorized \(summary.categorizedCount) transactions. \(summary.reviewCount) still need your review."
                            )
                        } label: {
                            SettingsRow(
                                title: "Auto-Categorize Transactions",
                                subtitle: "",
                                icon: "wand.and.stars.inverse",
                                color: AppTheme.orange
                            )
                        }
                        .disabled(store.uncategorizedTransactions.isEmpty)

                        NavigationLink {
                            NLLazyPage { UncategorizedReviewView() }
                        } label: {
                            SettingsRow(
                                title: "Review Uncategorized",
                                subtitle: "",
                                icon: "checklist",
                                color: AppTheme.blue
                            )
                        }
                        .disabled(store.uncategorizedTransactions.isEmpty)
                        }
                    } label: {
                        SettingsHomeLinkLabel(title: "Planning & Categorization", subtitle: "Auto-categorize and review transactions", icon: "target", tint: NLStyle.segments[3])
                    }
                
                    NavigationLink {
                        NLLazyPage { VendorRulesView() }
                    } label: {
                        SettingsHomeLinkLabel(title: "Vendor Rules", subtitle: "Merchant categorization rules", icon: "tag.fill", tint: NLStyle.segments[0])
                    }
                
                }
                Section("Automation") {
                    NavigationLink {
                        NLLazyPage { SMSImportConsoleView() }
                    } label: {
                        SettingsHomeLinkLabel(title: "Automatic Bank SMS", subtitle: "Scheduled SMS import and review", icon: "message.badge.filled.fill", tint: NLStyle.segments[3])
                    }
                
                    NavigationLink {
                        SettingsSectionPage(title: "Shortcuts") {
                        Button { onAdd(.expense) } label: {
                            SettingsRow(
                                title: "Add Expense",
                                subtitle: "",
                                icon: "minus.circle.fill",
                                color: AppTheme.red
                            )
                        }
                        Button { onAdd(.income) } label: {
                            SettingsRow(
                                title: "Add Income",
                                subtitle: "",
                                icon: "plus.circle.fill",
                                color: AppTheme.green
                            )
                        }
                        Link(destination: URL(string: "shortcuts://")!) {
                            SettingsRow(
                                title: "Open Shortcuts App",
                                subtitle: "",
                                icon: "square.stack.3d.up.fill",
                                color: NLStyle.tint
                            )
                        }
                        }
                    } label: {
                        SettingsHomeLinkLabel(title: "Shortcuts", subtitle: "Quick expense and income actions", icon: "wand.and.stars", tint: NLStyle.segments[2])
                    }
                
                    NavigationLink {
                        NLLazyPage { ModernAISettingsView() }
                    } label: {
                        SettingsHomeLinkLabel(title: "AI", subtitle: "API keys, models and AI access", icon: "brain.head.profile", tint: NLStyle.segments[4])
                    }
                
                }
                Section("About") {
                    NavigationLink {
                        SettingsSectionPage(title: "About") {
                        LabeledContent("Version", value: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.3.84") + " (Build " + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "93") + ")")
                        LabeledContent("Author", value: "Next Solution – Zeeshan Barvi")
                        }
                    } label: {
                        SettingsHomeLinkLabel(title: "About", subtitle: "Version and developer information", icon: "info.circle.fill", tint: NLStyle.segments[7])
                    }
                
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
            .onAppear {
                backupSync.refreshCloudDiagnostics()
                selectedCurrency = store.currencyCode
                openAIConnected = OpenAIService.shared.hasAPIKey
                if openAIConnected && openAISaveStatus.isEmpty {
                    openAISaveStatus = "Connected · SMS AI automatically uses this saved OpenAI key."
                }
            }
            .onChange(of: selectedCurrency) { store.updateCurrency($0) }
            .alert(item: $notice) { notice in
                Alert(
                    title: Text(notice.title),
                    message: Text(notice.message),
                    dismissButton: .default(Text("OK"))
                )
            }
        }
    }

    private var backupDocument: BackupDocument {
        BackupDocument(data: ImportExportCodec.backupData(
            transactions: store.transactions,
            accounts: store.accounts,
            settings: store.settings,
            fixedBudget: store.fixedBudget
        ))
    }

    private var accountingPeriodLockBinding: Binding<Bool> {
        Binding(
            get: { accountingPeriodLockEnabled },
            set: { enabled in
                accountingPeriodLockEnabled = enabled
                if enabled && accountingPeriodLockThroughTimestamp <= 0 {
                    accountingPeriodLockThroughTimestamp = Calendar.current
                        .startOfDay(for: Date())
                        .timeIntervalSince1970
                }
            }
        )
    }

    private var accountingPeriodLockDateBinding: Binding<Date> {
        Binding(
            get: {
                guard accountingPeriodLockThroughTimestamp > 0 else {
                    return Calendar.current.startOfDay(for: Date())
                }
                return Date(timeIntervalSince1970: accountingPeriodLockThroughTimestamp)
            },
            set: { date in
                accountingPeriodLockThroughTimestamp = Calendar.current
                    .startOfDay(for: date)
                    .timeIntervalSince1970
            }
        )
    }

    private func currencyLabel(_ code: String) -> String {
        let names: [String: String] = [
            "QAR": "Qatari Riyal", "USD": "US Dollar", "GBP": "British Pound",
            "EUR": "Euro", "AED": "UAE Dirham", "SAR": "Saudi Riyal",
            "PKR": "Pakistani Rupee", "INR": "Indian Rupee"
        ]
        return "\(code) – \(names[code] ?? code)"
    }

    private func modelLabel(_ model: String) -> String {
        switch model {
        case "gpt-5-nano": return "GPT-5 Nano · Lowest-cost GPT-5"
        case "gpt-5-mini": return "GPT-5 Mini · Balanced"
        case "gpt-5.6-sol": return "GPT-5.6 Sol · Frontier"
        default: return model
        }
    }

    private func saveDeepSeekKey() {
        do {
            try DeepSeekService.shared.saveAPIKey(deepSeekAPIKey)
            deepSeekAPIKey = ""
            deepSeekConnected = true
            notice = SettingsNotice(title: "DeepSeek Connected", message: "The API key was saved securely in this iPhone's Keychain.")
        } catch {
            notice = SettingsNotice(title: "Connection Failed", message: error.localizedDescription)
        }
    }

    private func testDeepSeekConnection() {
        testingDeepSeek = true
        Task {
            do {
                _ = try await DeepSeekService.shared.request(
                    messages: [DeepSeekMessage(role: "user", content: "Reply with exactly: Connected")],
                    model: deepSeekModel,
                    maxTokens: 20
                )
                await MainActor.run {
                    testingDeepSeek = false
                    notice = SettingsNotice(title: "Connection Successful", message: "Next Ledger can reach DeepSeek.")
                }
            } catch {
                await MainActor.run {
                    testingDeepSeek = false
                    notice = SettingsNotice(title: "Connection Failed", message: error.localizedDescription)
                }
            }
        }
    }

    private func saveOpenAIKey() {
        let value = openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            openAIConnected = OpenAIService.shared.hasAPIKey
            openAISaveStatus = "Enter or paste an OpenAI API key first."
            return
        }

        do {
            try OpenAIService.shared.saveAPIKey(value)
            let verified = OpenAIService.shared.loadAPIKey() == value && OpenAIService.shared.hasAPIKey
            openAIConnected = verified
            if verified {
                openAIAPIKey = ""
                openAISaveStatus = "Saved & Connected · SMS AI will use this OpenAI key automatically."
                notice = SettingsNotice(
                    title: "OpenAI Connected",
                    message: "The API key was saved and verified. Automatic SMS database AI recovery is now linked to this same OpenAI connection."
                )
                Task {
                    await SMSOpenAIAutoRecoveryCoordinator.shared.processPending()
                }
            } else {
                openAISaveStatus = "Save failed verification."
                notice = SettingsNotice(title: "Save Failed", message: "Next Ledger could not read the OpenAI key back after saving.")
            }
        } catch {
            openAIConnected = OpenAIService.shared.hasAPIKey
            openAISaveStatus = "Save failed: \(error.localizedDescription)"
            notice = SettingsNotice(title: "Connection Failed", message: error.localizedDescription)
        }
    }

    private func testOpenAIConnection() {
        testingOpenAI = true
        Task {
            do {
                _ = try await OpenAIService.shared.request(
                    messages: [OpenAIMessage(role: "user", content: "Reply with exactly: Connected")],
                    model: openAIModel, maxTokens: 20
                )
                await MainActor.run {
                    testingOpenAI = false
                    notice = SettingsNotice(title: "Connection Successful", message: "Next Ledger can reach OpenAI.")
                }
            } catch {
                await MainActor.run {
                    testingOpenAI = false
                    notice = SettingsNotice(title: "Connection Failed", message: error.localizedDescription)
                }
            }
        }
    }

    private func prepareBackupForFiles() {
        do {
            let verified = try LedgerDiskStore.shared.verifiedBackupData()
            let base = FileManager.default.temporaryDirectory
                .appendingPathComponent("NextLedger-Verified-Export", isDirectory: true)
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            let timestamp = ISO8601DateFormatter().string(from: Date())
                .replacingOccurrences(of: ":", with: "-")
            let url = base.appendingPathComponent("NextLedger-Backup-\(timestamp).json")
            try verified.data.write(to: url, options: .atomic)
            // Verify the exact file sent to Files/Drive, never an empty in-memory snapshot.
            _ = try ImportExportCodec.decode(data: Data(contentsOf: url))
            backupExportURL = url
            showingNativeBackupPicker = true
        } catch {
            notice = SettingsNotice(title: "Backup Not Exported",
                message: "The original ledger JSON could not be verified. Existing backups remain untouched. \(error.localizedDescription)")
        }
    }

    private func previewImportData(_ result: Result<Data, Error>, source: ImportSource) {
        do {
            let data = try result.get()
            let payload = try ImportExportCodec.decode(data: data)
            guard !payload.accounts.isEmpty || !payload.transactions.isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }
            pendingImportData = data
            importPreview = "This file contains \(payload.transactions.count) transactions and \(payload.accounts.count) accounts. Verified records will be merged by ID, not replace the existing ledger. A full backup may also update settings. Continue?"
            showingImportConfirmation = true
        } catch {
            notice = SettingsNotice(title: "Backup File Not Accepted",
                message: "Select a valid Next Ledger .json backup (or supported CSV) from Files, iCloud Drive, or Google Drive. \(error.localizedDescription)")
        }
    }

    private func importVerifiedData(_ data: Data, source: ImportSource) {
        do {
            let summary = try store.importData(data)
            notice = SettingsNotice(title: "Import Complete",
                message: "Added \(summary.transactionCount) transactions and \(summary.accountCount) accounts. Existing matching IDs were not duplicated.")
        } catch {
            notice = SettingsNotice(title: "Backup Import Failed",
                message: error.localizedDescription)
        }
    }

    private func showExportResult(_ result: Result<URL, Error>, format: String) {
        switch result {
        case .success:
            notice = SettingsNotice(title: "Export Complete", message: "Your \(format) is ready.")
        case .failure(let error):
            notice = SettingsNotice(title: "Export Failed", message: error.localizedDescription)
        }
    }

    private func importFile(_ result: Result<URL, Error>, source: ImportSource) {
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let data = try coordinatedData(from: url)
            let summary = try store.importData(data)
            let transactionText = summary.transactionCount == 1
                ? "1 transaction"
                : "\(summary.transactionCount) transactions"
            let accountText = summary.accountCount == 1
                ? "1 account"
                : "\(summary.accountCount) accounts"
            notice = SettingsNotice(
                title: source == .googleDrive ? "Restore Complete" : "Import Complete",
                message: "Added \(transactionText) and \(accountText)."
            )
        } catch {
            notice = SettingsNotice(
                title: source == .googleDrive ? "Restore Failed" : "Import Failed",
                message: error.localizedDescription
            )
        }
    }

    private func coordinatedData(from url: URL) throws -> Data {
        var coordinatorError: NSError?
        var readResult: Result<Data, Error>?
        NSFileCoordinator().coordinate(
            readingItemAt: url,
            options: [],
            error: &coordinatorError
        ) { coordinatedURL in
            readResult = Result {
                try Data(contentsOf: coordinatedURL, options: .mappedIfSafe)
            }
        }
        if let coordinatorError { throw coordinatorError }
        guard let readResult else {
            throw CocoaError(.fileReadUnknown)
        }
        return try readResult.get()
    }
}

/// A top-level grouped List: every action is an independent cell, not
/// a nested VStack inside a single merged list row.
private struct SettingsGroupedDetailPage<Content: View>: View {
    let title: String
    private let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        NLList {
            content
        }
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 50)
        .tint(NLStyle.tint)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SettingsSectionPage<Content: View>: View {
    let title: String
    private let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        NLList {
            Section {
                content
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct OpenAIAPIKeyEntryView: View {
    @Binding var apiKey: String
    let connected: Bool

    @State private var reveal = false
    @State private var pasteStatus = ""
    @State private var focusRequest = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            UIKitAPIKeyTextField(
                text: $apiKey,
                placeholder: connected ? "Enter replacement API key" : "OpenAI API key",
                isSecure: !reveal,
                focusRequest: focusRequest
            )
            .frame(height: 44)

            HStack(spacing: 10) {
                Button {
                    if let value = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !value.isEmpty {
                        apiKey = value
                        pasteStatus = "API key pasted. Tap Save OpenAI API Key below."
                        focusRequest += 1
                    } else {
                        pasteStatus = "Clipboard is empty. Copy your OpenAI API key first."
                    }
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(NLSoftButtonStyle())

                Button {
                    focusRequest += 1
                } label: {
                    Label("Tap to Edit", systemImage: "keyboard")
                }
                .buttonStyle(NLSoftButtonStyle())

                Button {
                    reveal.toggle()
                    focusRequest += 1
                } label: {
                    Label(reveal ? "Hide" : "Show", systemImage: reveal ? "eye.slash" : "eye")
                }
                .buttonStyle(NLSoftButtonStyle())

                if !apiKey.isEmpty {
                    Button(role: .destructive) {
                        apiKey = ""
                        pasteStatus = ""
                        focusRequest += 1
                    } label: {
                        Image(systemName: "xmark.circle")
                    }
                    .buttonStyle(NLSoftButtonStyle())
                }
            }
            .font(.system(.caption, design: .rounded))

            Text(pasteStatus.isEmpty
                 ? (connected
                    ? "OpenAI key saved. Tap the field to replace it, or use Paste."
                    : "Tap directly inside the field for the keyboard, or use Paste from clipboard.")
                 : pasteStatus)
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }
}

private struct UIKitAPIKeyTextField: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let isSecure: Bool
    let focusRequest: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField(frame: .zero)
        field.borderStyle = .roundedRect
        field.placeholder = placeholder
        field.isSecureTextEntry = isSecure
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.keyboardType = .asciiCapable
        field.textContentType = .password
        field.clearButtonMode = .whileEditing
        field.returnKeyType = .done
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        if field.text != text { field.text = text }
        field.placeholder = placeholder
        if field.isSecureTextEntry != isSecure {
            let wasFirstResponder = field.isFirstResponder
            field.isSecureTextEntry = isSecure
            if wasFirstResponder {
                field.becomeFirstResponder()
            }
        }
        if context.coordinator.lastFocusRequest != focusRequest {
            context.coordinator.lastFocusRequest = focusRequest
            DispatchQueue.main.async {
                field.becomeFirstResponder()
            }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        @Binding var text: String
        var lastFocusRequest = 0

        init(text: Binding<String>) {
            _text = text
        }

        @objc func changed(_ sender: UITextField) {
            text = sender.text ?? ""
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            textField.resignFirstResponder()
            return true
        }
    }
}

private struct ImportDocumentPicker: UIViewControllerRepresentable {
    let completion: (Result<URL, Error>) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(completion: completion)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.json, .commaSeparatedText, .plainText, .data, .item],
            asCopy: true
        )
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(
        _ uiViewController: UIDocumentPickerViewController,
        context: Context
    ) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completion: (Result<URL, Error>) -> Void

        init(completion: @escaping (Result<URL, Error>) -> Void) {
            self.completion = completion
        }

        func documentPicker(
            _ controller: UIDocumentPickerViewController,
            didPickDocumentsAt urls: [URL]
        ) {
            guard let url = urls.first else {
                completion(.failure(CocoaError(.fileReadNoSuchFile)))
                return
            }
            completion(.success(url))
        }
    }
}

private struct SettingsRow: View {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(spacing: 13) {
            NLDisc(systemName: icon, color: color, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.body, design: .rounded).weight(.medium))
                    .foregroundStyle(.primary)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
    }
}


private struct SettingsHomeLinkLabel: View {
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color

    var body: some View {
        HStack(spacing: 13) {
            NLDisc(systemName: icon, color: tint, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(NLStyle.font(16)).foregroundStyle(Color.primary)
                Text(subtitle).font(NLStyle.font(13, .medium)).foregroundStyle(NLStyle.soft).lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }
}


private struct ModernAISettingsView: View {
    @State private var deepSeekAPIKey = ""
    @State private var deepSeekConnected = DeepSeekService.shared.hasAPIKey
    @State private var testingDeepSeek = false
    @State private var deepSeekStatus = ""

    @State private var openAIAPIKey = ""
    @State private var openAIConnected = OpenAIService.shared.hasAPIKey
    @State private var testingOpenAI = false
    @State private var openAIStatus = ""

    @AppStorage("OpenAIModel") private var openAIModel = "gpt-4.1-nano"
    @AppStorage("DeepSeekModel") private var deepSeekModel = "deepseek-v4-flash"
    @State private var notice: SettingsNotice?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                heroCard
                openAICard
                deepSeekCard
                privacyCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .nlPage()
        .navigationTitle("AI")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            openAIConnected = OpenAIService.shared.hasAPIKey
            deepSeekConnected = DeepSeekService.shared.hasAPIKey
            if openAIConnected && openAIStatus.isEmpty { openAIStatus = "Ready for OpenAI Chat and SMS AI Helper" }
            if deepSeekConnected && deepSeekStatus.isEmpty { deepSeekStatus = "Ready for DeepSeek insights" }
        }
        .alert(item: $notice) { item in
            Alert(
                title: Text(item.title),
                message: Text(item.message),
                dismissButton: .default(Text("OK"))
            )
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .fill(.white.opacity(0.18))
                        .frame(width: 58, height: 58)
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Next Ledger AI")
                        .font(.system(.title2, design: .rounded).bold())
                        .foregroundStyle(.white)
                    Text("Connections, models and privacy in one place")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(.white.opacity(0.82))
                }
                Spacer()
            }

            HStack(spacing: 8) {
                AIStatusPill(title: "OpenAI", connected: openAIConnected)
                AIStatusPill(title: "DeepSeek", connected: deepSeekConnected)
            }
        }
        .padding(18)
        .background(
            LinearGradient(
                colors: [AppTheme.Solid.purple, AppTheme.Solid.blue],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .shadow(color: NLStyle.tint.opacity(0.16), radius: 16, y: 8)
    }

    private var openAICard: some View {
        VStack(alignment: .leading, spacing: 14) {
            providerHeader(
                title: "OpenAI",
                subtitle: "Chat + SMS AI Helper",
                icon: "sparkles",
                connected: openAIConnected,
                tint: AppTheme.green
            )

            OpenAIAPIKeyEntryView(apiKey: $openAIAPIKey, connected: openAIConnected)

            VStack(alignment: .leading, spacing: 7) {
                Text("Text Model")
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("OpenAI Text Model", selection: $openAIModel) {
                    ForEach(OpenAIService.selectableModels, id: \.self) { model in
                        Text(model).tag(model)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(NLStyle.glass, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(spacing: 9) {
                Button {
                    saveOpenAIKey()
                } label: {
                    Label("Save", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(NLPillButtonStyle())
                .disabled(openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    testOpenAIConnection()
                } label: {
                    if testingOpenAI {
                        ProgressView()
                    } else {
                        Label("Test", systemImage: "network")
                    }
                }
                .buttonStyle(NLSoftButtonStyle())
                .disabled(!openAIConnected || testingOpenAI)

                if openAIConnected {
                    Button(role: .destructive) {
                        OpenAIService.shared.deleteAPIKey()
                        openAIAPIKey = ""
                        openAIConnected = false
                        openAIStatus = "Disconnected"
                    } label: {
                        Image(systemName: "power")
                    }
                    .buttonStyle(NLSoftButtonStyle())
                }
            }

            if !openAIStatus.isEmpty {
                Label(openAIStatus, systemImage: openAIConnected ? "checkmark.circle.fill" : "info.circle")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(openAIConnected ? AppTheme.green : .secondary)
            }
        }
        .padding(16)
        .background(NLStyle.glass, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.primary.opacity(0.055), lineWidth: 1)
        }
    }

    private var deepSeekCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            providerHeader(
                title: "DeepSeek",
                subtitle: "Insights + recommendations",
                icon: "waveform.path.ecg.rectangle",
                connected: deepSeekConnected,
                tint: NLStyle.tint
            )

            SecureField(
                deepSeekConnected ? "Enter replacement DeepSeek key" : "DeepSeek API key",
                text: $deepSeekAPIKey
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 12)
            .frame(height: 46)
            .background(NLStyle.glass, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 7) {
                Text("Model")
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("DeepSeek Model", selection: $deepSeekModel) {
                    Text("V4 Flash · Faster").tag("deepseek-v4-flash")
                    Text("V4 Pro · Deeper").tag("deepseek-v4-pro")
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(NLStyle.glass, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(spacing: 9) {
                Button {
                    saveDeepSeekKey()
                } label: {
                    Label("Save", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(NLPillButtonStyle())
                .disabled(deepSeekAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    testDeepSeekConnection()
                } label: {
                    if testingDeepSeek {
                        ProgressView()
                    } else {
                        Label("Test", systemImage: "network")
                    }
                }
                .buttonStyle(NLSoftButtonStyle())
                .disabled(!deepSeekConnected || testingDeepSeek)

                if deepSeekConnected {
                    Button(role: .destructive) {
                        DeepSeekService.shared.deleteAPIKey()
                        deepSeekAPIKey = ""
                        deepSeekConnected = false
                        deepSeekStatus = "Disconnected"
                    } label: {
                        Image(systemName: "power")
                    }
                    .buttonStyle(NLSoftButtonStyle())
                }
            }

            if !deepSeekStatus.isEmpty {
                Label(deepSeekStatus, systemImage: deepSeekConnected ? "checkmark.circle.fill" : "info.circle")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(deepSeekConnected ? AppTheme.green : .secondary)
            }
        }
        .padding(16)
        .background(NLStyle.glass, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.primary.opacity(0.055), lineWidth: 1)
        }
    }

    private var privacyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.blue)
                    .frame(width: 38, height: 38)
                    .background(AppTheme.blue.opacity(0.22), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI Privacy")
                        .font(.system(.headline, design: .rounded))
                    Text("You stay in control of what is sent")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            AIInfoRow(icon: "iphone", text: "Local Ledger Search stays on this iPhone.")
            AIInfoRow(icon: "message.fill", text: "SMS AI Helper starts with only the latest 10 review messages for AI analysis.")
            AIInfoRow(icon: "hand.tap.fill", text: "More SMS data requires Load 10 More inside the SMS review screen.")
        }
        .padding(16)
        .background(NLStyle.glass, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder
    private func providerHeader(
        title: String,
        subtitle: String,
        icon: String,
        connected: Bool,
        tint: Color
    ) -> some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(tint.opacity(0.22), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.headline, design: .rounded))
                Text(subtitle)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            AIStatusPill(title: connected ? "Connected" : "Offline", connected: connected)
        }
    }

    private func saveOpenAIKey() {
        let value = openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        do {
            try OpenAIService.shared.saveAPIKey(value)
            openAIConnected = OpenAIService.shared.hasAPIKey
            if openAIConnected {
                openAIAPIKey = ""
                openAIStatus = "Saved securely · SMS AI Helper uses this same connection"
                notice = SettingsNotice(title: "OpenAI Connected", message: "The OpenAI key was saved securely and is ready for Chat and SMS AI Helper.")
                Task { await SMSOpenAIAutoRecoveryCoordinator.shared.processPending() }
            } else {
                openAIStatus = "Save verification failed"
            }
        } catch {
            openAIConnected = OpenAIService.shared.hasAPIKey
            openAIStatus = "Save failed"
            notice = SettingsNotice(title: "OpenAI Error", message: error.localizedDescription)
        }
    }

    private func testOpenAIConnection() {
        testingOpenAI = true
        Task {
            do {
                _ = try await OpenAIService.shared.request(
                    messages: [OpenAIMessage(role: "user", content: "Reply with exactly: Connected")],
                    model: openAIModel,
                    maxTokens: 20
                )
                await MainActor.run {
                    testingOpenAI = false
                    openAIConnected = true
                    openAIStatus = "Connection test passed"
                }
            } catch {
                await MainActor.run {
                    testingOpenAI = false
                    openAIStatus = "Connection test failed"
                    notice = SettingsNotice(title: "OpenAI Test Failed", message: error.localizedDescription)
                }
            }
        }
    }

    private func saveDeepSeekKey() {
        let value = deepSeekAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        do {
            try DeepSeekService.shared.saveAPIKey(value)
            deepSeekConnected = true
            deepSeekAPIKey = ""
            deepSeekStatus = "Saved securely"
            notice = SettingsNotice(title: "DeepSeek Connected", message: "The DeepSeek key was saved securely and is ready for insights.")
        } catch {
            deepSeekConnected = DeepSeekService.shared.hasAPIKey
            deepSeekStatus = "Save failed"
            notice = SettingsNotice(title: "DeepSeek Error", message: error.localizedDescription)
        }
    }

    private func testDeepSeekConnection() {
        testingDeepSeek = true
        Task {
            do {
                _ = try await DeepSeekService.shared.request(
                    messages: [DeepSeekMessage(role: "user", content: "Reply with exactly: Connected")],
                    model: deepSeekModel,
                    maxTokens: 20
                )
                await MainActor.run {
                    testingDeepSeek = false
                    deepSeekConnected = true
                    deepSeekStatus = "Connection test passed"
                }
            } catch {
                await MainActor.run {
                    testingDeepSeek = false
                    deepSeekStatus = "Connection test failed"
                    notice = SettingsNotice(title: "DeepSeek Test Failed", message: error.localizedDescription)
                }
            }
        }
    }
}

private struct AIStatusPill: View {
    let title: String
    let connected: Bool

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(connected ? AppTheme.green : Color.secondary.opacity(0.7))
                .frame(width: 7, height: 7)
            Text(title)
                .font(.system(.caption2, design: .rounded).weight(.semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(NLStyle.glass, in: Capsule())
    }
}

private struct AIInfoRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(.caption, design: .rounded).weight(.semibold))
                .foregroundStyle(NLStyle.tint)
                .frame(width: 20)
            Text(text)
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }
}
