import SwiftUI
import UIKit

// MARK: - Look

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Every color has a light and a dark value and follows the current appearance.
enum Theme {
    private static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { traits in traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }

    static let bg = color(0xF2F4F8, 0x0C0E12)
    static let card = color(0xFFFFFF, 0x171A21)
    static let line = color(0xDFE4EC, 0x1E222B)
    static let edge = color(0xD5DBE5, 0x20252F)
    static let text = color(0x12151C, 0xF3F5F9)
    static let secondary = color(0x5A6373, 0xA0A8B8)
    static let accent = color(0x3B5BDB, 0x8FA8FF)
    static let onAccent = color(0xFFFFFF, 0x0C0E12)
    static let accentText = color(0x3451C7, 0xA9BBFF)
    static let accentFill = color(0xE6EBFC, 0x1C2338)
    static let paid = color(0x0B7A53, 0x6FE3B4)
    static let own = color(0x3F4756, 0xC3CAD7)
    static let notice = color(0xFFEFCF, 0x2A2216)
    static let noticeTitle = color(0x5E3B00, 0xFFD08F)
    static let noticeText = color(0x73531A, 0xD8BE95)
    static let noticeButton = color(0xFFBE55, 0xFFC06A)
    static let onNotice = color(0x1B1305, 0x1B1305)
    static let danger = color(0xB4252F, 0xFF9A9A)
    static let dangerFill = color(0xFCE8E9, 0x2B1A1D)
    static let chart = color(0xC3CBD8, 0x3A4254)
    static let bar = color(0xFFFFFF, 0x20252F)
    static let barSelected = color(0xE4E9F3, 0x343B49)
    static let barText = color(0x5A6373, 0xB4BBC9)
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    @MainActor
    func apply() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}

@MainActor
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func select() { UISelectionFeedbackGenerator().selectionChanged() }
    static func result(_ success: Bool) { UINotificationFeedbackGenerator().notificationOccurred(success ? .success : .error) }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

struct TweakIcon: View {
    let productID: String
    let size: CGFloat
    var active = true

    var body: some View {
        Group {
            if let image = UIImage(named: "tweak-\(productID)") {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "puzzlepiece.extension.fill")
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.24)
                    .foregroundStyle(Theme.accentText)
                    .frame(width: size, height: size)
                    .background(Theme.accentFill)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
        .grayscale(active ? 0 : 1)
        .opacity(active ? 1 : 0.2)
    }
}

struct SmallButton: View {
    let title: String
    let text: Color
    let fill: Color
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(text)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .fixedSize(horizontal: true, vertical: false)
    }
}

struct SegmentBar<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.0) { option in
                let selected = option.0 == selection
                Button {
                    Haptics.select()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = option.0 }
                } label: {
                    Text(option.1)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selected ? Theme.text : Theme.barText)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(selected ? Theme.barSelected : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.bar, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.edge, lineWidth: 1))
    }
}

struct ScreenTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 32, weight: .bold))
            .foregroundStyle(Theme.text)
            .accessibilityAddTraits(.isHeader)
    }
}

struct ErrorCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if !model.devicesError.isEmpty {
            Text(model.devicesError)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.danger)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Theme.dangerFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

extension View {
    func cardBackground(_ radius: CGFloat = 20) -> some View {
        background(Theme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    func screenBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.bg.ignoresSafeArea())
    }
}

// MARK: - Text helpers

func money(_ value: Double) -> String { String(format: "$%.2f", value) }

/// An iPhone that already owns one tweak pays half for every other one, rounded half up to the cent.
func halfPrice(_ price: String) -> String {
    guard let value = Double(price.replacingOccurrences(of: "$", with: "")) else { return price }
    let cents = Int((value * 100).rounded())
    return money(Double((cents + 1) / 2) / 100)
}

/// "NJ-51FB-••••-••••-••••-••••-7C37" -> "NJ-51FB…7C37"
func shortDeviceID(_ key: String) -> String {
    let parts = key.split(separator: "-").map(String.init)
    guard parts.count >= 4, let last = parts.last else { return key.capitalized }
    return "\(parts[0])-\(parts[1])\u{2026}\(last)"
}

private func formatted(_ date: Date, _ format: String) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = format
    return formatter.string(from: date)
}

func activityTime(_ date: Date) -> String {
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return "Today " + formatted(date, "HH:mm") }
    if calendar.isDateInYesterday(date) { return "Yesterday " + formatted(date, "HH:mm") }
    if let days = calendar.dateComponents([.day], from: date, to: Date()).day, days < 6 { return formatted(date, "EEE HH:mm") }
    return formatted(date, "d MMM")
}

func licenseDay(_ value: String?) -> String? {
    guard let value, let date = ISO8601DateFormatter().date(from: value) else { return nil }
    return formatted(date, "d MMM")
}

/// "iPhone13,2" -> "iPhone 12". Unknown identifiers are shown as they are.
func deviceDisplayName(_ identifier: String) -> String {
    let names: [String: String] = [
        "iPhone8,1": "iPhone 6s", "iPhone8,2": "iPhone 6s Plus", "iPhone8,4": "iPhone SE",
        "iPhone9,1": "iPhone 7", "iPhone9,3": "iPhone 7", "iPhone9,2": "iPhone 7 Plus", "iPhone9,4": "iPhone 7 Plus",
        "iPhone10,1": "iPhone 8", "iPhone10,4": "iPhone 8", "iPhone10,2": "iPhone 8 Plus", "iPhone10,5": "iPhone 8 Plus",
        "iPhone10,3": "iPhone X", "iPhone10,6": "iPhone X", "iPhone11,2": "iPhone XS",
        "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max", "iPhone11,8": "iPhone XR",
        "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE 2",
        "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,6": "iPhone SE 3", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e"
    ]
    return names[identifier] ?? identifier
}

// MARK: - What the screens show

/// One iPhone with every tweak it has.
struct CustomerDevice: Identifiable {
    let id: String
    let items: [ActiveDeviceItem]

    var latest: String { items.compactMap(\.activatedAt).max() ?? "" }
    var first: String? { items.compactMap(\.activatedAt).min() }
    var owned: Set<String> { Set(items.map(\.productID)) }
}

struct ActivityItem: Identifiable {
    enum Kind {
        case paid(Double, Int)
        case byYou
        case test
        case revoked
    }

    let id: String
    let productID: String
    let product: String
    let deviceKey: String
    let date: Date
    let kind: Kind
}

struct CustomerRoute: Hashable { let key: String }
struct ActivityRoute: Hashable { }

func isTestKey(_ key: String) -> Bool { key.hasPrefix("NJ-7E57") }

extension AppModel {
    var validPayments: [PaymentEntry] { paymentLog.filter { $0.refunded != true } }
    var pendingRequests: [LicenseRequest] { requests.filter { $0.state == .pending } }

    /// Every iPhone with a license, newest activation first.
    var allDevices: [CustomerDevice] {
        Dictionary(grouping: activeDevices, by: \.deviceKey)
            .map { entry in
                CustomerDevice(id: entry.key, items: entry.value.sorted { ($0.activatedAt ?? "", $1.product) > ($1.activatedAt ?? "", $0.product) })
            }
            .sorted { ($0.latest, $1.id) > ($1.latest, $0.id) }
    }

    var customers: [CustomerDevice] { allDevices.filter { !myDeviceKeys.contains($0.id) && !isTestKey($0.id) } }
    var testDevices: [CustomerDevice] { allDevices.filter { isTestKey($0.id) && !myDeviceKeys.contains($0.id) } }
    var myDevices: [CustomerDevice] { allDevices.filter { myDeviceKeys.contains($0.id) } }

    func payments(product: String, key: String) -> [PaymentEntry] {
        validPayments.filter { $0.productID == product && $0.deviceKey == key }
    }

    func paidTotal(_ key: String) -> Double {
        validPayments.filter { $0.deviceKey == key }.reduce(0) { $0 + $1.amount }
    }

    func title(_ key: String) -> String {
        if let name = customerNames[key] { return name }
        return myDeviceKeys.contains(key) ? "My iPhone" : shortDeviceID(key)
    }

    /// Model and iOS from the license, the payment or the request, whichever has them.
    func deviceDetails(_ key: String) -> String? {
        let items = activeDevices.filter { $0.deviceKey == key }
        let paid = paymentLog.filter { $0.deviceKey == key }
        let asked = requests.filter { GitHubLicenseAPI.maskedDevice($0.deviceID) == key }
        let models = items.compactMap(\.deviceModel) + paid.compactMap(\.model) + asked.compactMap(\.deviceModel)
        let systems = items.compactMap(\.iosVersion) + paid.compactMap(\.ios) + asked.compactMap(\.iosVersion)
        let parts = [models.first { !$0.isEmpty }.map(deviceDisplayName), systems.first { !$0.isEmpty }.map { "iOS \($0)" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} ")
    }

    func fullDeviceID(_ key: String) -> String? {
        knownDevices.first { GitHubLicenseAPI.maskedDevice($0.deviceID) == key }?.deviceID
    }

    func licenseNote(_ item: ActiveDeviceItem) -> String {
        let paid = payments(product: item.productID, key: item.deviceKey).first
        let how: String
        if let paid { how = "Paid \(money(paid.amount))" } else { how = isTestKey(item.deviceKey) ? "Test" : "Activated by you" }
        return [licenseDay(item.activatedAt), how].compactMap { $0 }.joined(separator: " \u{00B7} ")
    }

    var activity: [ActivityItem] {
        var items: [ActivityItem] = []
        for (key, entries) in Dictionary(grouping: validPayments, by: { "\($0.productID)|\($0.deviceKey)" }) {
            guard let last = entries.max(by: { $0.at < $1.at }) else { continue }
            items.append(ActivityItem(id: "paid|\(key)", productID: last.productID, product: last.product, deviceKey: last.deviceKey,
                                      date: last.at, kind: .paid(last.amount, entries.count)))
        }
        let parser = ISO8601DateFormatter()
        for item in activeDevices where !isMyDevice(item) && payments(product: item.productID, key: item.deviceKey).isEmpty {
            guard let date = item.activatedAt.flatMap({ parser.date(from: $0) }) else { continue }
            items.append(ActivityItem(id: "license|\(item.id)", productID: item.productID, product: item.product, deviceKey: item.deviceKey,
                                      date: date, kind: isTestKey(item.deviceKey) ? .test : .byYou))
        }
        for request in requests where request.state == .revoked && request.isTest != true {
            let product = ProductConfig.resolve(name: request.product, packageID: request.packageID)
            items.append(ActivityItem(id: "revoked|\(request.id)", productID: product.id, product: request.product,
                                      deviceKey: GitHubLicenseAPI.maskedDevice(request.deviceID), date: request.receivedAt, kind: .revoked))
        }
        return items.sorted { $0.date > $1.date }
    }

    func revokeRequest(for item: ActiveDeviceItem) -> RevokeRequest {
        let detail = [title(item.deviceKey), deviceDetails(item.deviceKey)].compactMap { $0 }.joined(separator: " \u{00B7} ")
        return RevokeRequest(
            title: "Revoke \(item.product)?",
            detail: detail,
            warning: "\(item.product) turns off on this iPhone at its next license check. To undo it, you'd have to activate this Device ID again.",
            action: { await self.revokeActiveDevice(item) }
        )
    }

    func revokeTestsRequest() -> RevokeRequest {
        RevokeRequest(
            title: "Revoke all test devices?",
            detail: "Every NJ-7E57 test Device ID, in every tweak",
            warning: "Test licenses are removed from all license lists. Real customer licenses are not touched.",
            action: { await self.cleanUpTestDevices() }
        )
    }
}

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("NSAdminAppearance") private var appearance = Appearance.system.rawValue
    @State private var keyboardUp = false

    init() { UINavigationBar.appearance().tintColor = UIColor(Theme.accentText) }

    private func page<Content: View>(_ tab: AppTab, _ content: Content) -> some View {
        let shown = model.selectedTab == tab
        return content
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            page(.requests, HomeView())
            page(.devices, CustomersView())
            page(.settings, SettingsView())
            if !keyboardUp { BottomBar() }
        }
        .background(Theme.bg.ignoresSafeArea())
        .tint(Theme.accentText)
        .fullScreenCover(isPresented: $model.showActivate) {
            ActivateView().tint(Theme.accentText)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
        .onChange(of: appearance) { value in Appearance(rawValue: value)?.apply() }
        .task {
            Appearance(rawValue: appearance)?.apply()
            // Asking once puts NS Admin in Settings → Notifications, which NS Admin Helper needs.
            _ = await AdminAlerts.requestPermission()
            await model.refreshAlertStatus()
            await model.syncEverything()
        }
    }
}

struct BottomBar: View {
    @EnvironmentObject var model: AppModel
    @Namespace private var space

    private func tab(_ value: AppTab, _ title: String, _ symbol: String) -> some View {
        let selected = model.selectedTab == value
        return Button {
            Haptics.select()
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { model.selectedTab = value }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).frame(height: 22)
                Text(title).font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(selected ? Theme.text : Theme.barText)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background {
                if selected {
                    Capsule().fill(Theme.barSelected).matchedGeometryEffect(id: "tab", in: space)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                tab(.requests, "Home", "house.fill")
                tab(.devices, "Customers", "person.2.fill")
                tab(.settings, "Settings", "slider.horizontal.3")
            }
            .padding(5)
            .background(Theme.bar, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.edge, lineWidth: 1))

            Button {
                Haptics.tap()
                model.openActivation()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 64, height: 64)
                    .background(Theme.accent, in: Circle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Activate a license")
        }
        .padding(.horizontal, 20)
        .padding(.top, 36)
        .padding(.bottom, 6)
        .background(alignment: .bottom) {
            LinearGradient(colors: [Theme.bg.opacity(0), Theme.bg], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Home

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var revokeRequest: RevokeRequest?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HomeHeader()
                    ErrorCard()
                    HomeMoney()
                    HomeCounts()
                    ForEach(model.pendingRequests) { request in PendingCard(request: request) }
                    testNotice
                    recent
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 120)
            }
            .refreshable { await model.syncEverything() }
            .screenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: CustomerRoute.self) { route in CustomerView(key: route.key) }
            .navigationDestination(for: ActivityRoute.self) { _ in ActivityView() }
        }
        .sheet(item: $revokeRequest) { request in RevokeConfirmSheet(request: request) }
    }

    @ViewBuilder
    private var testNotice: some View {
        let items = model.testDevices.flatMap(\.items)
        if let first = items.first {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(items.count == 1 ? "1 test license is still active" : "\(items.count) test licenses are still active")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.noticeTitle)
                    Text([items.count == 1 ? first.product : "In \(Set(items.map(\.productID)).count) tweaks", licenseDay(first.activatedAt).map { "since \($0)" }]
                        .compactMap { $0 }.joined(separator: ", "))
                        .font(.footnote)
                        .foregroundStyle(Theme.noticeText)
                }
                Spacer(minLength: 0)
                SmallButton(title: "Clean up", text: Theme.onNotice, fill: Theme.noticeButton) { revokeRequest = model.revokeTestsRequest() }
            }
            .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 10))
            .background(Theme.notice, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    @ViewBuilder
    private var recent: some View {
        let items = model.activity
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Activity").font(.title3.bold()).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Spacer()
                if items.count > 6 {
                    NavigationLink(value: ActivityRoute()) {
                        Text("See all").font(.subheadline.weight(.medium)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    }
                }
            }
            .frame(minHeight: 44)
            if items.isEmpty {
                Text(model.isChecking ? "Checking payments and licenses\u{2026}" : "New payments and activations appear here.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
            ForEach(items.prefix(6)) { item in ActivityRow(item: item) }
        }
    }
}

struct HomeHeader: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack {
            Text("NS Admin").font(.headline).foregroundStyle(Theme.text)
            Spacer()
            if model.isChecking {
                ProgressView().controlSize(.small)
                Text("Checking").font(.footnote).foregroundStyle(Theme.secondary)
            } else if let checked = model.lastChecked {
                Circle().fill(model.devicesError.isEmpty ? Theme.paid : Theme.danger).frame(width: 7, height: 7)
                Text("Checked \(checked.formatted(date: .omitted, time: .shortened))").font(.footnote).foregroundStyle(Theme.secondary)
            }
        }
        .frame(minHeight: 28)
    }
}

struct HomeMoney: View {
    @EnvironmentObject var model: AppModel

    private struct Day: Identifiable {
        let id: Int
        let date: Date
        let total: Double
    }

    private var days: [Day] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let totals = Dictionary(grouping: model.validPayments, by: { calendar.startOfDay(for: $0.at) })
        return (0..<9).compactMap { index in
            guard let date = calendar.date(byAdding: .day, value: index - 8, to: today) else { return nil }
            return Day(id: index, date: date, total: (totals[date] ?? []).reduce(0) { $0 + $1.amount })
        }
    }

    private var caption: String {
        let payments = model.validPayments
        guard let first = payments.map(\.at).min() else { return "No payments yet" }
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM"
        return "\(payments.count) payment\(payments.count == 1 ? "" : "s") since \(formatter.string(from: first))"
    }

    var body: some View {
        let days = self.days
        let top = max(days.map(\.total).max() ?? 0, 0.01)
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(money(model.validPayments.reduce(0) { $0 + $1.amount }))
                    .font(.system(size: 46, weight: .bold).monospacedDigit())
                    .tracking(-1.5)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Theme.text)
                Text(caption).font(.subheadline).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(days) { day in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(day.id == 8 ? Theme.accent : Theme.chart)
                            .frame(width: 12, height: max(3, 60 * day.total / top))
                    }
                }
                .frame(height: 60, alignment: .bottom)
                HStack {
                    Text(days.first.map { "\(Calendar.current.component(.day, from: $0.date))" } ?? "").foregroundStyle(Theme.secondary)
                    Spacer()
                    Text(days.last.map { "\(Calendar.current.component(.day, from: $0.date))" } ?? "").foregroundStyle(Theme.accentText)
                }
                .font(.system(size: 11, weight: .medium))
            }
            .frame(width: 148)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Payments of the last 9 days, today \(money(days.last?.total ?? 0))")
        }
    }
}

struct HomeCounts: View {
    @EnvironmentObject var model: AppModel

    private func tile(_ value: Int, _ label: String, _ color: Color = Theme.text) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(value)").font(.system(size: 22, weight: .bold)).foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .cardBackground(16)
    }

    private func openCustomers() {
        Haptics.select()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { model.selectedTab = .devices }
    }

    var body: some View {
        let customers = model.customers
        let waiting = model.pendingRequests.count
        HStack(spacing: 8) {
            Button(action: openCustomers) { tile(customers.count, customers.count == 1 ? "customer" : "customers") }
            Button(action: openCustomers) { tile(customers.reduce(0) { $0 + $1.items.count }, "licenses") }
            tile(waiting, "waiting", waiting == 0 ? Theme.paid : Theme.noticeTitle)
        }
        .buttonStyle(PressStyle())
    }
}

struct PendingCard: View {
    @EnvironmentObject var model: AppModel
    let request: LicenseRequest

    var body: some View {
        let product = ProductConfig.resolve(name: request.product, packageID: request.packageID)
        let key = GitHubLicenseAPI.maskedDevice(request.deviceID)
        HStack(spacing: 12) {
            TweakIcon(productID: product.id, size: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(request.product) is waiting").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.noticeTitle)
                Text([model.title(key), request.note].compactMap { $0 }.joined(separator: " \u{00B7} "))
                    .font(.footnote)
                    .foregroundStyle(Theme.noticeText)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            SmallButton(title: "Review", text: Theme.onNotice, fill: Theme.noticeButton) { model.prefill(request) }
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 10))
        .background(Theme.notice, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contextMenu {
            Button { UIPasteboard.general.string = request.deviceID } label: { Label("Copy ID", systemImage: "doc.on.doc") }
            Button(role: .destructive) { model.delete(request) } label: { Label("Remove Request", systemImage: "trash") }
        }
    }
}

struct ActivityRow: View {
    @EnvironmentObject var model: AppModel
    let item: ActivityItem

    private var value: (String, Color) {
        switch item.kind {
        case .paid(let amount, let count): return (count > 1 ? "\(money(amount)) \u{00D7} \(count)" : money(amount), Theme.paid)
        case .byYou: return ("By you", Theme.own)
        case .test: return ("Test", Theme.noticeTitle)
        case .revoked: return ("Revoked", Theme.danger)
        }
    }

    private var who: String {
        [model.title(item.deviceKey), model.deviceDetails(item.deviceKey)?.components(separatedBy: " \u{00B7} ").first]
            .compactMap { $0 }.joined(separator: " \u{00B7} ")
    }

    var body: some View {
        let value = self.value
        NavigationLink(value: CustomerRoute(key: item.deviceKey)) {
            HStack(spacing: 12) {
                TweakIcon(productID: item.productID, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.product).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    Text(who).font(.footnote).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(value.0).font(.subheadline.weight(.semibold)).foregroundStyle(value.1)
                    Text(activityTime(item.date)).font(.footnote).foregroundStyle(Theme.secondary)
                }
                .fixedSize()
            }
            .padding(.vertical, 9)
            .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

struct ActivityView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(model.activity) { item in ActivityRow(item: item) }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 120)
        }
        .screenBackground()
        .navigationTitle("Activity")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Customers

struct CustomersView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("NSAdminCustomersByTweak") private var byTweak = false
    @State private var search = ""
    @State private var revokeRequest: RevokeRequest?

    private func matches(_ device: CustomerDevice) -> Bool {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return true }
        let words = [model.title(device.id), device.id, model.fullDeviceID(device.id) ?? "", model.deviceDetails(device.id) ?? ""] + device.items.map(\.product)
        return words.contains { $0.lowercased().contains(text) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ScreenTitle(title: "Customers")
                    SegmentBar(options: [(false, "By customer"), (true, "By tweak")], selection: $byTweak)
                    searchField
                    ErrorCard()
                    if byTweak { tweakCards } else { customerCards }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 120)
            }
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await model.syncEverything() }
            .screenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: CustomerRoute.self) { route in CustomerView(key: route.key) }
        }
        .sheet(item: $revokeRequest) { request in RevokeConfirmSheet(request: request) }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary)
            TextField("Name, device ID or model", text: $search)
                .autocorrectionDisabled()
                .foregroundStyle(Theme.text)
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary) }
                    .accessibilityLabel("Clear search")
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .cardBackground(14)
    }

    @ViewBuilder
    private func group(_ title: String, _ devices: [CustomerDevice]) -> some View {
        if !devices.isEmpty {
            Text(title).font(.headline).foregroundStyle(Theme.text).padding(.top, 8).accessibilityAddTraits(.isHeader)
            ForEach(devices) { device in CustomerCard(device: device) }
        }
    }

    @ViewBuilder
    private var customerCards: some View {
        let customers = model.customers.filter(matches)
        if customers.isEmpty {
            Text(emptyText).font(.subheadline).foregroundStyle(Theme.secondary).padding(.vertical, 12)
        }
        ForEach(customers) { device in CustomerCard(device: device) }
        group("My iPhone", model.myDevices.filter(matches))
        group("Test devices", model.testDevices.filter(matches))
    }

    private var emptyText: String {
        if model.isChecking || model.isRefreshingDevices { return "Loading licenses\u{2026}" }
        return search.isEmpty ? "Customers appear here after their first activation." : "No customer matches \u{201C}\(search)\u{201D}."
    }

    @ViewBuilder
    private var tweakCards: some View {
        let devices = (model.customers + model.testDevices).filter(matches)
        ForEach(ProductConfig.all.sorted { $0.name < $1.name }) { product in
            let items = devices.flatMap(\.items).filter { $0.productID == product.id }
            if !items.isEmpty || search.isEmpty {
                TweakCard(product: product, items: items) { item in revokeRequest = model.revokeRequest(for: item) }
            }
        }
    }
}

struct CustomerCard: View {
    @EnvironmentObject var model: AppModel
    let device: CustomerDevice

    private var subtitle: String {
        let details = model.deviceDetails(device.id) ?? "Model not recorded"
        return model.customerNames[device.id] == nil ? details : "\(shortDeviceID(device.id)) \u{00B7} \(details)"
    }

    var body: some View {
        let total = model.paidTotal(device.id)
        let owned = device.owned
        NavigationLink(value: CustomerRoute(key: device.id)) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.title(device.id)).font(.headline).foregroundStyle(Theme.text).lineLimit(1)
                        Text(subtitle).font(.footnote).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if !model.myDeviceKeys.contains(device.id) {
                        Text(isTestKey(device.id) ? "Test" : (total > 0 ? money(total) : "By you"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(total > 0 ? Theme.paid : Theme.own)
                            .fixedSize()
                    }
                }
                HStack(spacing: 0) {
                    ForEach(ProductConfig.all) { product in
                        TweakIcon(productID: product.id, size: 32, active: owned.contains(product.id))
                        if product.id != ProductConfig.all.last?.id { Spacer(minLength: 4) }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Has " + device.items.map(\.product).joined(separator: ", "))
            }
            .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
            .cardBackground()
        }
        .buttonStyle(PressStyle())
    }
}

struct TweakCard: View {
    @EnvironmentObject var model: AppModel
    let product: ProductConfig
    let items: [ActiveDeviceItem]
    let onRevoke: (ActiveDeviceItem) -> Void
    @State private var open = true

    var body: some View {
        VStack(spacing: 0) {
            Button {
                Haptics.select()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { open.toggle() }
            } label: {
                HStack(spacing: 12) {
                    TweakIcon(productID: product.id, size: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(product.name).font(.headline).foregroundStyle(Theme.text)
                        Text(product.price).font(.footnote).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Text("\(items.count)").font(.headline).foregroundStyle(items.isEmpty ? Theme.secondary : Theme.paid)
                    if !items.isEmpty {
                        Image(systemName: "chevron.right")
                            .font(.footnote.bold())
                            .foregroundStyle(Theme.secondary)
                            .rotationEffect(.degrees(open ? 90 : 0))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(items.isEmpty)
            if open {
                ForEach(items) { item in
                    HStack(spacing: 10) {
                        NavigationLink(value: CustomerRoute(key: item.deviceKey)) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(model.title(item.deviceKey)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                                Text(model.licenseNote(item)).font(.footnote).foregroundStyle(Theme.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        SmallButton(title: "Revoke", text: Theme.danger, fill: Theme.dangerFill) { onRevoke(item) }
                            .disabled(model.isWorking)
                    }
                    .padding(.top, 10)
                    .overlay(alignment: .top) { Theme.line.frame(height: 1).padding(.top, 4) }
                }
                .padding(.top, 6)
            }
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
        .cardBackground()
    }
}

// MARK: - One customer

struct CustomerView: View {
    @EnvironmentObject var model: AppModel
    let key: String
    @State private var revokeRequest: RevokeRequest?
    @State private var naming = false
    @State private var nameDraft = ""
    @State private var copied = false

    private var device: CustomerDevice { model.allDevices.first { $0.id == key } ?? CustomerDevice(id: key, items: []) }
    private var isMine: Bool { model.myDeviceKeys.contains(key) }

    private var subtitle: String {
        let since = licenseDay(device.first).map { "since \($0)" }
        return [model.deviceDetails(key) ?? "Model not recorded", since].compactMap { $0 }.joined(separator: " \u{00B7} ")
    }

    var body: some View {
        let device = self.device
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    ScreenTitle(title: model.title(key)).lineLimit(2)
                    Text(subtitle).font(.subheadline).foregroundStyle(Theme.secondary)
                }
                idPlate
                ErrorCard()
                doublePayments
                if !device.items.isEmpty { active(device) }
                if !isTestKey(key) { inactive(device.owned) }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 120)
        }
        .refreshable { await model.syncEverything() }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { editName() } label: { Label(model.customerNames[key] == nil ? "Add Name" : "Edit Name", systemImage: "pencil") }
                    Button { copyID() } label: { Label("Copy ID", systemImage: "doc.on.doc") }
                    Button { withAnimation { model.setMyDevice(key, !isMine) } } label: {
                        Label(isMine ? "Move to Customers" : "This Is My iPhone", systemImage: isMine ? "person.2" : "iphone")
                    }
                } label: {
                    Text(model.customerNames[key] == nil ? "Add name" : "Edit")
                } primaryAction: {
                    editName()
                }
            }
        }
        .alert("Customer Name", isPresented: $naming) {
            TextField("Name", text: $nameDraft)
            Button("Save") { model.setCustomerName(key, nameDraft) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Saved only on this iPhone. Leave it empty to remove the name.")
        }
        .sheet(item: $revokeRequest) { request in RevokeConfirmSheet(request: request) }
    }

    private func editName() {
        nameDraft = model.customerNames[key] ?? ""
        naming = true
    }

    private func copyID() {
        UIPasteboard.general.string = model.fullDeviceID(key) ?? key
        Haptics.result(true)
        withAnimation { copied = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation { copied = false }
        }
    }

    private var idPlate: some View {
        Button(action: copyID) {
            HStack(spacing: 10) {
                Text(key)
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                Text(copied ? "Copied" : "Copy").font(.subheadline.weight(.semibold)).foregroundStyle(copied ? Theme.paid : Theme.accentText)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .cardBackground(16)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(model.fullDeviceID(key) == nil ? "Copy masked device ID" : "Copy full device ID")
    }

    @ViewBuilder
    private var doublePayments: some View {
        ForEach(ProductConfig.all) { product in
            let paid = model.payments(product: product.id, key: key)
            let doubleKey = "\(product.id)|\(key)"
            if paid.count > 1 && !model.settledDoubles.contains(doubleKey) {
                HStack(spacing: 10) {
                    Text("Paid \(paid.count == 2 ? "twice" : "\(paid.count) times") for \(product.name), \(money(paid.dropFirst().reduce(0) { $0 + $1.amount })) extra")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.noticeTitle)
                    Spacer(minLength: 0)
                    SmallButton(title: "Settled", text: Theme.onNotice, fill: Theme.noticeButton) { withAnimation { model.settleDouble(doubleKey) } }
                }
                .padding(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 8))
                .background(Theme.notice, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private func row<Trailing: View>(_ productID: String, _ name: String, _ note: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            TweakIcon(productID: productID, size: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text(note).font(.footnote).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 6)
            trailing()
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }

    private func active(_ device: CustomerDevice) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Active, \(device.items.count) of \(ProductConfig.all.count)").font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            ForEach(device.items) { item in
                row(item.productID, item.product, model.licenseNote(item)) {
                    SmallButton(title: "Revoke", text: Theme.danger, fill: Theme.dangerFill) { revokeRequest = model.revokeRequest(for: item) }
                        .disabled(model.isWorking)
                }
            }
        }
    }

    private func priceNote(_ product: ProductConfig, _ owned: Set<String>) -> String {
        if isMine { return "Free for you" }
        return owned.isEmpty ? product.price : "\(halfPrice(product.price)) for this customer"
    }

    @ViewBuilder
    private func inactive(_ owned: Set<String>) -> some View {
        let products = ProductConfig.all.filter { !owned.contains($0.id) }
        if !products.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Not active").font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 6)
                    if products.count > 1 {
                        SmallButton(title: "Activate all \(products.count)", text: Theme.onAccent, fill: Theme.accent) {
                            model.openActivation(deviceID: model.fullDeviceID(key) ?? "", products: products)
                        }
                    }
                }
                ForEach(products) { product in
                    row(product.id, product.name, priceNote(product, owned)) {
                        SmallButton(title: "Activate", text: Theme.accentText, fill: Theme.accentFill) {
                            model.openActivation(deviceID: model.fullDeviceID(key) ?? "", product: product)
                        }
                    }
                }
                if model.fullDeviceID(key) == nil {
                    Text(isMine
                         ? "NS Admin has not seen your full Device ID yet. Copy it in Settings \u{2192} any of your paid tweaks, then tap Paste on the next page."
                         : "Activating needs the customer's full Device ID, which this iPhone has not seen yet.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .padding(.top, 8)
                }
            }
        }
    }
}

// MARK: - Activate

struct ActivateView: View {
    @EnvironmentObject var model: AppModel
    @FocusState private var typing: Bool

    private var isValid: Bool { GitHubLicenseAPI.validDevice(model.normalizeDevice(model.deviceID)) }

    private var chosenCount: Int {
        let owned = model.ownedProducts(model.deviceID)
        return model.activationChoices.filter { model.chosenProducts.contains($0.id) && !owned.contains($0.id) }.count
    }

    var body: some View {
        let owned = model.ownedProducts(model.deviceID)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    ScreenTitle(title: "Activate")
                    Spacer()
                    Button { model.showActivate = false } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Theme.text)
                            .frame(width: 44, height: 44)
                            .background(Theme.card, in: Circle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("Close")
                }
                deviceCard(owned)
                Text("Tweaks").font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(model.activationChoices) { product in tile(product, owned) }
                }
                TextField("PayPal reference (optional)", text: $model.paymentReference)
                    .autocorrectionDisabled()
                    .focused($typing)
                    .font(.subheadline)
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 50)
                    .cardBackground(16)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .bottom) { actions }
        .screenBackground()
    }

    private func deviceCard(_ owned: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Device ID").font(.footnote).foregroundStyle(Theme.secondary)
                Spacer()
                Button {
                    model.pasteDevice()
                    Haptics.result(!model.deviceID.isEmpty && model.operationStatus.isEmpty)
                } label: {
                    Text("Paste").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minWidth: 44, minHeight: 36, alignment: .trailing)
                }
            }
            TextField("NJ-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX", text: $model.deviceID)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.text)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($typing)
            if isValid {
                Label(recognized(owned), systemImage: "checkmark")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.paid)
            } else {
                Text(model.deviceID.isEmpty ? "Paste the ID or the request link the customer sent." : "This ID is not complete yet.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 16, bottom: 14, trailing: 16))
        .cardBackground()
    }

    private func recognized(_ owned: Set<String>) -> String {
        let key = GitHubLicenseAPI.maskedDevice(model.normalizeDevice(model.deviceID))
        let who = model.customerNames[key] ?? (owned.isEmpty ? "New customer" : shortDeviceID(key))
        let has = owned.isEmpty ? "owns no tweak yet" : "owns \(owned.count) tweak\(owned.count == 1 ? "" : "s")"
        return [who, model.deviceDetails(key)?.components(separatedBy: " \u{00B7} ").first, has].compactMap { $0 }.joined(separator: " \u{00B7} ")
    }

    private func tile(_ product: ProductConfig, _ owned: Set<String>) -> some View {
        let active = owned.contains(product.id)
        let chosen = !active && model.chosenProducts.contains(product.id)
        return Button {
            Haptics.select()
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                if model.chosenProducts.contains(product.id) { model.chosenProducts.remove(product.id) } else { model.chosenProducts.insert(product.id) }
            }
        } label: {
            VStack(spacing: 6) {
                TweakIcon(productID: product.id, size: 42)
                Text(product.name.replacingOccurrences(of: " Folders", with: ""))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(active ? "Active" : (owned.isEmpty ? product.price : halfPrice(product.price)))
                    .font(.caption)
                    .foregroundStyle(active ? Theme.paid : Theme.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 104)
            .background(chosen ? Theme.accentFill : Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.accent, lineWidth: chosen ? 2 : 0))
        }
        .buttonStyle(PressStyle())
        .disabled(active || model.isWorking)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var actions: some View {
        let count = chosenCount
        let ready = isValid && count > 0 && !model.isWorking
        return VStack(spacing: 6) {
            if !model.operationStatus.isEmpty {
                Text(model.operationStatus)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(model.operationIsSuccess ? Theme.paid : (model.isWorking ? Theme.secondary : Theme.danger))
                    .padding(.bottom, 4)
            }
            Button {
                typing = false
                Task {
                    await model.activateChosen()
                    Haptics.result(model.operationIsSuccess)
                }
            } label: {
                HStack(spacing: 10) {
                    if model.isWorking { ProgressView().tint(Theme.onAccent) }
                    Text(count == 0 ? "Choose a tweak" : "Activate \(count) tweak\(count == 1 ? "" : "s")").font(.headline.bold())
                }
                .foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 58)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .opacity(ready || model.isWorking ? 1 : 0.45)
            }
            .buttonStyle(PressStyle())
            .disabled(!ready)
            Button {
                typing = false
                Task { await model.checkActivation() }
            } label: {
                Text("Check what is active").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accentText).frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(!isValid || model.isWorking)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .background(Theme.bg.ignoresSafeArea())
    }
}

// MARK: - Revoke

/// Every revoke in NS Admin goes through this: the action runs only after "confirm" is typed.
struct RevokeRequest: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    let warning: String
    let action: () async -> Void
}

struct RevokeConfirmSheet: View {
    let request: RevokeRequest
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""

    private var confirmed: Bool {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "confirm"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(request.title).font(.title2.bold()).foregroundStyle(Theme.text)
                    Text(request.detail).font(.subheadline).foregroundStyle(Theme.secondary)
                }
                Text(request.warning)
                    .font(.subheadline)
                    .foregroundStyle(Theme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Theme.dangerFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    Text("Type confirm to revoke").font(.footnote).foregroundStyle(Theme.secondary)
                    TextField("confirm", text: $typed)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 50)
                        .cardBackground(16)
                }
                Button {
                    let action = request.action
                    Haptics.result(true)
                    dismiss()
                    Task { await action() }
                } label: {
                    Text("Revoke")
                        .font(.headline.bold())
                        .foregroundStyle(confirmed ? Theme.bg : Theme.secondary)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(confirmed ? Theme.danger : Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(PressStyle())
                .disabled(!confirmed)
                Button { dismiss() } label: {
                    Text("Cancel").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accentText).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(20)
            .padding(.top, 12)
        }
        .screenBackground()
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Settings

enum SettingsRoute: Hashable { case github, paypal, alerts }

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("NSAdminAppearance") private var appearance = Appearance.system.rawValue
    @AppStorage("NSAdminTestProduct") private var testProductID = ProductConfig.moduleGlass.id
    @State private var revokeRequest: RevokeRequest?
    @State private var githubSaved = false
    @State private var paypalSaved = false

    private var testProduct: ProductConfig { ProductConfig.automatic.first { $0.id == testProductID } ?? .moduleGlass }

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenTitle(title: "Settings")
                    group("Appearance") {
                        SegmentBar(options: Appearance.allCases.map { ($0.rawValue, $0.title) }, selection: $appearance)
                    }
                    group("Connections") {
                        VStack(spacing: 0) {
                            link(.github, "GitHub token", githubSaved ? "Saved" : "Missing", githubSaved)
                            divider
                            link(.paypal, "PayPal", paypalSaved ? "Saved" : "Not set", paypalSaved)
                            divider
                            link(.alerts, "Notifications", model.alertStatus.hasPrefix("Allowed") ? "Allowed" : "Off", model.alertStatus.hasPrefix("Allowed"))
                        }
                        .padding(.horizontal, 16)
                        .cardBackground()
                    }
                    group("Test purchase, no money") { tests }
                    group("App") {
                        VStack(spacing: 0) {
                            Button { Task { await model.syncEverything() } } label: {
                                line("Sync now", model.isChecking ? "Checking\u{2026}" : (model.lastChecked?.formatted(date: .omitted, time: .shortened) ?? ""), Theme.secondary)
                            }
                            .buttonStyle(.plain)
                            divider
                            Link(destination: URL(string: "https://github.com/zeshan0727/NextJailbreak/actions/workflows/license-paypal-sync.yml")!) {
                                line("Activation log", "GitHub", Theme.accentText)
                            }
                            divider
                            line("Version", version, Theme.secondary)
                        }
                        .padding(.horizontal, 16)
                        .cardBackground()
                    }
                    Text("Full Device IDs, names and payments stay on this iPhone. The public license lists hold only activation codes and masked IDs.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 120)
            }
            .screenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .github: GitHubSettings()
                case .paypal: PayPalSettings()
                case .alerts: AlertSettings()
                }
            }
            .onAppear(perform: refreshSaved)
        }
        .sheet(item: $revokeRequest) { request in RevokeConfirmSheet(request: request) }
    }

    private func refreshSaved() {
        githubSaved = !LicenseTokenStore.load().isEmpty
        let paypal = PayPalCredentialStore.load()
        paypalSaved = !paypal.clientID.isEmpty && !paypal.clientSecret.isEmpty
    }

    private var divider: some View { Theme.line.frame(height: 1) }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondary).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func line(_ title: String, _ value: String, _ color: Color, chevron: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.body).foregroundStyle(Theme.text)
            Spacer()
            Text(value).font(.subheadline.weight(.medium)).foregroundStyle(color)
            if chevron { Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.secondary) }
        }
        .frame(minHeight: 50)
        .contentShape(Rectangle())
    }

    private func link(_ route: SettingsRoute, _ title: String, _ value: String, _ good: Bool) -> some View {
        NavigationLink(value: route) { line(title, value, good ? Theme.paid : Theme.danger, chevron: true) }.buttonStyle(.plain)
    }

    private var tests: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Menu {
                    Picker("Tweak", selection: $testProductID) {
                        ForEach(ProductConfig.automatic) { product in Text(product.name).tag(product.id) }
                    }
                } label: {
                    HStack(spacing: 12) {
                        TweakIcon(productID: testProduct.id, size: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(testProduct.name).font(.body).foregroundStyle(Theme.text)
                            Text("Tap to choose another").font(.footnote).foregroundStyle(Theme.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                SmallButton(title: "Send", text: Theme.onAccent, fill: Theme.accent) { Task { await model.sendTestPurchase(product: testProduct) } }
            }
            .frame(minHeight: 64)
            divider
            Button { revokeRequest = model.revokeTestsRequest() } label: {
                Text("Revoke all test devices").font(.body).foregroundStyle(Theme.danger).frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            }
            if !model.automationStatus.isEmpty {
                divider
                Text(model.automationStatus).font(.footnote).foregroundStyle(Theme.secondary).padding(.vertical, 12)
            }
        }
        .padding(.horizontal, 16)
        .cardBackground()
    }
}

private struct SettingsForm<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        Form { content }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 90) }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

struct GitHubSettings: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        SettingsForm(title: "GitHub") {
            Section {
                Group {
                    SecureField("Fine-grained GitHub token", text: $model.tokenDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Save Token") { model.saveToken() }
                    Button("Test Connection") { Task { await model.testConnection() } }.disabled(model.isWorking)
                    Button("Remove Token", role: .destructive) { model.clearToken() }
                }
                .listRowBackground(Theme.card)
            } footer: {
                Text("Use a token limited to zeshan0727/NextJailbreak with Repository contents: Read and write.")
            }
            if !model.settingsStatus.isEmpty {
                Section("Status") {
                    Text(model.settingsStatus).listRowBackground(Theme.card)
                    LabeledContent("Stored in", value: LicenseTokenStore.storageBackend()).listRowBackground(Theme.card)
                }
            }
        }
    }
}

struct PayPalSettings: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        SettingsForm(title: "PayPal") {
            Section {
                Group {
                    TextField("Live Client ID", text: $model.paypalClientIDDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Live Client Secret", text: $model.paypalClientSecretDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Save") { model.savePayPalCredentials() }
                    Button("Check NextLock Payments Now") { Task { await model.syncPayPalRequests() } }.disabled(model.isSyncingRequests)
                    Button("Remove", role: .destructive) { model.clearPayPalCredentials() }
                }
                .listRowBackground(Theme.card)
            } footer: {
                Text("Optional. Paid licenses already activate by themselves through GitHub. This only looks up NextLock payments of the last 30 days, and PayPal can take about three hours to list a new one.")
            }
            if !model.paypalSyncStatus.isEmpty {
                Section("Status") { Text(model.paypalSyncStatus).listRowBackground(Theme.card) }
            }
        }
    }
}

struct AlertSettings: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        SettingsForm(title: "Notifications") {
            Section {
                Group {
                    LabeledContent("Status", value: model.alertStatus.isEmpty ? "Checking\u{2026}" : model.alertStatus)
                    Button("Allow Notifications") { Task { await model.allowAlerts() } }
                    Button("Send Test Notification") { Task { await model.sendLocalAlertTest() } }
                }
                .listRowBackground(Theme.card)
            } footer: {
                Text("New purchases reach this iPhone through NS Admin Helper, even when NS Admin is closed.")
            }
        }
    }
}
