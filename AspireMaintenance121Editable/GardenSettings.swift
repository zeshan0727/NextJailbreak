import SwiftUI

struct GardenSettingsView: View {
    @EnvironmentObject private var store: AspireStore
    @AppStorage(VisitReminderKeys.todayOn) private var todayReminder = true
    @AppStorage(VisitReminderKeys.tomorrowOn) private var tomorrowReminder = true

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 16) {
                    StoredLogoView(data: store.appLogoData).frame(width: 104, height: 76)
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.company.tradingName).font(G.text(17.5, .bold)).foregroundStyle(G.ink)
                        Text(store.company.fullName).font(G.text(13.5)).foregroundStyle(G.mut).fixedSize(horizontal: false, vertical: true)
                    }
                }
                group("Company") {
                    row("Company information", "building.2", .company, first: true)
                    row("Bank accounts", "building.columns", .bank, value: store.bankAccounts.isEmpty ? "" : "\(store.bankAccounts.count)")
                    row("Employees", "person.2", .employees, value: store.activeEmployees.isEmpty ? "" : "\(store.activeEmployees.count)")
                }
                group("Invoices and printing") {
                    row("Invoice settings", "doc.text", .invoiceSettings, value: store.company.currencyCode, first: true)
                    row("Print center", "printer", .print)
                }
                group("Visits") {
                    row("Visit reminders", "bell", .reminders, value: todayReminder || tomorrowReminder ? "On" : "Off", first: true)
                }
                group("Look") {
                    row("Theme and appearance", "drop", .look, first: true)
                    row("Home screen", "square.grid.2x2", .homeScreen)
                }
                group("Data") {
                    row("Email, alerts and backup", "envelope", .email, value: store.automaticCloudBackupEnabled ? "Backup on" : "Backup off", first: true)
                }
                Text("Aspire Maintenance \(version)").font(G.text(13.5)).foregroundStyle(G.mut)
            }
            .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 12)
        }
        .gardenRootPage()
        .navigationTitle("Settings")
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: @escaping () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(G.text(15, .bold)).foregroundStyle(G.mut).accessibilityAddTraits(.isHeader)
            GardenCard(content: content)
        }
    }

    private func row(_ title: String, _ icon: String, _ route: GardenRoute, value: String = "", first: Bool = false) -> some View {
        NavigationLink(value: route) {
            VStack(spacing: 0) {
                if !first { GardenLine() }
                HStack(spacing: 14) {
                    Image(systemName: icon).font(.system(size: 18, weight: .regular)).foregroundStyle(G.leafT).frame(width: 26)
                    Text(title).font(G.text(16.5, .medium)).foregroundStyle(G.ink).lineLimit(1).minimumScaleFactor(0.85)
                    Spacer()
                    Text(value).font(G.text(14.5)).foregroundStyle(G.mut)
                }
                .frame(minHeight: 57)
            }
        }
        .buttonStyle(GardenPress())
    }
}

// MARK: - New design or Original

struct GardenLookView: View {
    @AppStorage(GardenAppearance.key) private var appearance = GardenAppearance.system.rawValue
    @AppStorage(GardenKeys.motion) private var motion = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Change the whole app, or go back any time.").font(G.text(15)).foregroundStyle(G.mut)
                HStack(alignment: .top, spacing: 12) {
                    option("Garden Modern", "New, in use", selected: true) { GardenModernThumb() } action: {}
                    option("Original", "Tap to go back", selected: false) { OriginalThumb() } action: { AspireDesign.select(.original) }
                }
                .padding(.top, 18)
                Text("Original keeps your 6 dashboard styles and 5 colour themes as they are now. Your customers, invoices and visits stay the same in both.")
                    .font(G.text(14.5)).foregroundStyle(G.mut).padding(.top, 14)

                GardenTitle("Appearance").padding(.top, 28).padding(.bottom, 10)
                GardenSegments(options: GardenAppearance.allCases.map { ($0.rawValue, $0.title) }, selection: $appearance)

                GardenTitle("Movement").padding(.top, 28).padding(.bottom, 10)
                GardenCard {
                    Toggle("Smooth animations", isOn: $motion).font(G.text(16.5)).foregroundStyle(G.ink)
                        .tint(G.leaf).frame(minHeight: 57)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .gardenPage("Theme")
    }

    private func option<Thumb: View>(_ title: String, _ note: String, selected: Bool, @ViewBuilder thumb: () -> Thumb, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                thumb().frame(height: 196).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(title).font(G.text(16.5, .bold)).foregroundStyle(G.ink).padding(.top, 12).padding(.horizontal, 4)
                Text(note).font(G.text(13.5, selected ? .semibold : .regular)).foregroundStyle(selected ? G.leafT : G.mut)
                    .padding(.horizontal, 4).padding(.top, 1).padding(.bottom, 4)
            }
            .padding(10)
            .background(G.surf, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay { if selected { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(G.leafT, lineWidth: 3) } }
        }
        .buttonStyle(GardenPress())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct GardenModernThumb: View {
    private static let days: [GardenDay] = (0..<16).map { i in GardenDay(done: i < 12 ? [2, 1, 2, 3][i % 4] : 0, dated: i < 12 ? 0 : 2) }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(.white).frame(width: 74, height: 9)
                ZStack(alignment: .bottom) {
                    GardenBlades(days: Self.days)
                    Rectangle().fill(G.ground).frame(height: 1.5)
                }
            }
            .padding(12)
            .frame(height: 104)
            .background(G.pine, in: UnevenBottom(radius: 14))
            Capsule().fill(G.mut.opacity(0.4)).frame(height: 7).padding(.horizontal, 10).padding(.top, 13)
            Capsule().fill(G.mut.opacity(0.25)).frame(height: 7).padding(.leading, 10).padding(.trailing, 36).padding(.top, 9)
            Capsule().fill(G.surf).frame(height: 20).padding(.horizontal, 10).padding(.top, 18)
            Spacer(minLength: 0)
        }
        .background(G.bg)
        .accessibilityHidden(true)
    }
}

struct OriginalThumb: View {
    private var tile: some View { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white) }
    var body: some View {
        VStack(spacing: 7) {
            tile.frame(height: 38)
            HStack(spacing: 6) { tile; tile }.frame(height: 44)
            HStack(spacing: 6) { tile; tile }.frame(height: 44)
            tile.frame(height: 20)
            Spacer(minLength: 0)
        }
        .padding(11)
        .background(Color(red: 0.949, green: 0.949, blue: 0.969))
        .accessibilityHidden(true)
    }
}

// MARK: - Home screen choices

struct GardenHomeSettingsView: View {
    @AppStorage(DashboardPreferenceKeys.style) private var styleRaw = AspireDashboardStyle.hybrid.rawValue
    @AppStorage(GardenKeys.showToday) private var showToday = true
    @AppStorage(GardenKeys.showMoney) private var showMoney = true
    @AppStorage(GardenKeys.showNeeds) private var showNeeds = true
    @AppStorage(GardenKeys.showPipeline) private var showPipeline = true
    @State private var choosing: AspireDashboardStyle?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                GardenTitle("Show on Home").padding(.top, 10).padding(.bottom, 10)
                GardenCard {
                    toggle("Today", $showToday, first: true)
                    toggle("Money this month", $showMoney)
                    toggle("Needs you", $showNeeds)
                    toggle("Quote to paid", $showPipeline)
                }
                GardenTitle("Style").padding(.top, 28).padding(.bottom, 10)
                GardenCard {
                    GardenRow(title: "Garden Modern", detail: "Style 7, for the whole app", note: "In use", tone: .good, first: true)
                    ForEach(AspireDashboardStyle.allCases) { style in
                        Button { choosing = style } label: { GardenRow(title: style.title, detail: style.subtitle) }
                            .buttonStyle(GardenPress())
                    }
                }
                Text("Choosing one of the first 6 styles takes the whole app back to the original design.")
                    .font(G.text(14.5)).foregroundStyle(G.mut).padding(.top, 12)
            }
            .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 40)
        }
        .gardenPage("Home screen")
        .confirmationDialog("Go back to the original design?", isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } }), titleVisibility: .visible) {
            Button("Use \(choosing?.title ?? "it")") {
                if let choosing { styleRaw = choosing.rawValue }
                choosing = nil
                AspireDesign.select(.original)
            }
        } message: { Text("You can return to Garden Modern in Settings, Theme & Appearance.") }
    }

    private func toggle(_ title: String, _ value: Binding<Bool>, first: Bool = false) -> some View {
        VStack(spacing: 0) {
            if !first { GardenLine() }
            Toggle(title, isOn: value).font(G.text(16.5)).foregroundStyle(G.ink).tint(G.leaf).frame(minHeight: 57)
        }
    }
}
