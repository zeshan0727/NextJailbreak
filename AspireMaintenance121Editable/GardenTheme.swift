import SwiftUI
import UIKit

// MARK: - Which design the app is showing

/// Garden Modern is the seventh design and changes the whole app.
/// Original keeps the six dashboard styles and five colour themes exactly as they were.
enum AspireDesign: String, CaseIterable, Identifiable {
    case gardenModern
    case original

    static let key = "aspire.design.app"
    var id: String { rawValue }

    static var selected: AspireDesign {
        AspireDesign(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .gardenModern
    }
    static var isModern: Bool { selected == .gardenModern }

    static func select(_ design: AspireDesign) {
        G.applyChrome(modern: design == .gardenModern)
        withAnimation(G.calm ? nil : .easeInOut(duration: 0.28)) {
            UserDefaults.standard.set(design.rawValue, forKey: key)
        }
    }

    static var titleMode: NavigationBarItem.TitleDisplayMode { isModern ? .large : .inline }
}

enum GardenAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    static let key = "aspire.garden.appearance"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "Automatic"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum GardenKeys {
    static let motion = "aspire.garden.motion"
    static let showToday = "aspire.garden.show.today"
    static let showMoney = "aspire.garden.show.money"
    static let showNeeds = "aspire.garden.show.needs"
    static let showPipeline = "aspire.garden.show.pipeline"
}

// MARK: - Colour, type and movement

enum G {
    private static func rgb(_ v: UInt32) -> UIColor {
        UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    private static func dyn(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) }
    }

    static let uBG = dyn(0xEDF2EA, 0x0B1510)
    static let uSurf = dyn(0xFFFFFF, 0x16241C)
    static let uInk = dyn(0x10231A, 0xEDF5EC)
    static let uPine = dyn(0x10291C, 0x143022)

    static let bg = Color(uiColor: uBG)
    static let surf = Color(uiColor: uSurf)
    static let ink = Color(uiColor: uInk)
    static let pine = Color(uiColor: uPine)
    // Fixed copies for the Home bar, which iOS always draws as if it were dark.
    static let pineLight = Color(uiColor: rgb(0x10291C))
    static let pineDark = Color(uiColor: rgb(0x143022))
    static let mut = Color(uiColor: dyn(0x53665A, 0xA3B7A9))
    static let line = Color(uiColor: dyn(0xD5DFD1, 0x283A2F))
    static let leaf = Color(uiColor: dyn(0x2B7430, 0x8FD14F))
    static let onLeaf = Color(uiColor: dyn(0xFFFFFF, 0x0B1F12))
    static let leafT = Color(uiColor: dyn(0x256A2B, 0x8FD14F))
    static let soft = Color(uiColor: dyn(0xDDE8D8, 0x1C2E24))
    static let bar = Color(uiColor: dyn(0xFFFFFF, 0x1B2C22))
    /// The chosen item in the tab bar and in segments. Lighter in dark mode so it stands out.
    static let barPick = Color(uiColor: dyn(0xDDE8D8, 0x33503F))
    static let segPick = Color(uiColor: dyn(0xFFFFFF, 0x33503F))
    static let uLeafT = dyn(0x256A2B, 0x8FD14F)
    static let late = Color(uiColor: dyn(0xB3195E, 0xFF7DB0))
    static let onLate = Color(uiColor: dyn(0xFFFFFF, 0x2A0817))
    static let lateT = Color(uiColor: dyn(0xAB1558, 0xFF8FBB))
    static let b2 = Color(uiColor: dyn(0x74B63F, 0x4D9A68))
    static let b3 = Color(uiColor: dyn(0x0F4A33, 0xC7DFA8))
    static let b4 = Color(uiColor: dyn(0xA7C4A0, 0x6F8A7A))
    static let l1 = Color(uiColor: dyn(0xE58BB3, 0xFFB3D0))
    static let l2 = Color(uiColor: dyn(0xC93C7D, 0xFF7DB0))
    static let l3 = Color(uiColor: dyn(0x8A0F46, 0xE0357F))
    static let l4 = Color(uiColor: dyn(0x56062A, 0xB01A5E))
    static let accent2 = Color(uiColor: dyn(0x5E9A2C, 0x8FD14F))

    // On the dark green areas, the same in light and dark mode.
    static let blade = Color(uiColor: rgb(0x8FD14F))
    static let bladePlan = Color(uiColor: rgb(0x86AB8C))
    static let ground = Color(uiColor: rgb(0x5D8265))
    static let pineText = Color(uiColor: rgb(0xC4DCC7))
    static let onBlade = Color(uiColor: rgb(0x0B1F12))
    static let paperInk = Color(uiColor: rgb(0x10231A))
    static let paperMut = Color(uiColor: rgb(0x55685C))
    static let paperLine = Color(uiColor: rgb(0xD9E2D5))

    enum Weight { case regular, medium, semibold, bold }

    static func text(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .regular: name = "AspireSans-Regular"
        case .medium: name = "AspireSans-Medium"
        case .semibold: name = "AspireSans-SemiBold"
        case .bold: name = "AspireSans-Bold"
        }
        return .custom(name, size: size, relativeTo: size >= 20 ? .title3 : (size >= 15 ? .body : .footnote))
    }

    static func display(_ size: CGFloat) -> Font {
        .custom("AspireDisplay-SemiBold", size: size, relativeTo: .title)
    }

    /// True when the person has asked iOS, or this app, for less movement.
    static var calm: Bool {
        UIAccessibility.isReduceMotionEnabled || (UserDefaults.standard.object(forKey: GardenKeys.motion) as? Bool) == false
    }
    static func spring(_ response: Double = 0.36, _ damping: Double = 0.8) -> Animation? {
        calm ? nil : .spring(response: response, dampingFraction: damping)
    }

    static func tick() { UISelectionFeedbackGenerator().selectionChanged() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }

    // MARK: System bars

    static func applyChrome(modern: Bool) {
        let bar = UINavigationBar.appearance()
        guard modern else {
            let standard = UINavigationBarAppearance()
            standard.configureWithDefaultBackground()
            bar.standardAppearance = standard
            bar.compactAppearance = nil
            bar.scrollEdgeAppearance = nil
            bar.tintColor = nil
            return
        }
        func make(_ solid: Bool) -> UINavigationBarAppearance {
            let a = UINavigationBarAppearance()
            if solid {
                a.configureWithOpaqueBackground()
                a.backgroundColor = uBG
            } else {
                a.configureWithTransparentBackground()
            }
            a.shadowColor = .clear
            a.titleTextAttributes = [
                .font: UIFont(name: "AspireDisplay-SemiBold", size: 17) ?? .systemFont(ofSize: 17, weight: .semibold),
                .foregroundColor: uInk
            ]
            a.largeTitleTextAttributes = [
                .font: UIFont(name: "AspireDisplay-SemiBold", size: 30) ?? .systemFont(ofSize: 30, weight: .bold),
                .foregroundColor: uInk,
                .kern: -0.4
            ]
            return a
        }
        bar.standardAppearance = make(true)
        bar.compactAppearance = make(true)
        bar.scrollEdgeAppearance = make(false)
        bar.tintColor = uLeafT
    }
}

// MARK: - Shared styling that follows the chosen design

extension Font {
    /// The system text style in Original, and the matching Aspire font in Garden Modern.
    static func aspire(_ style: Font.TextStyle, _ weight: Font.Weight? = nil) -> Font {
        guard AspireDesign.isModern else {
            let base = Font.system(style)
            if let weight { return base.weight(weight) }
            return base
        }
        let size: CGFloat
        switch style {
        case .largeTitle: size = 32
        case .title: size = 27
        case .title2: size = 22
        case .title3: size = 19
        case .headline: size = 16.5
        case .body: size = 16
        case .callout: size = 15.5
        case .subheadline: size = 15
        case .footnote: size = 13.5
        case .caption: size = 13
        case .caption2: size = 12
        default: size = 16
        }
        let heavy = weight ?? (style == .headline ? .semibold : .regular)
        if size >= 19, heavy != .regular { return G.display(size) }
        let name: String
        switch heavy {
        case .heavy, .black, .bold: name = "AspireSans-Bold"
        case .semibold: name = "AspireSans-SemiBold"
        case .medium: name = "AspireSans-Medium"
        default: name = "AspireSans-Regular"
        }
        return .custom(name, size: size, relativeTo: style)
    }
}

extension Color {
    static var aspireBackground: Color { AspireDesign.isModern ? G.bg : Color(.systemGroupedBackground) }
    static var aspireSurface: Color { AspireDesign.isModern ? G.surf : Color(.secondarySystemGroupedBackground) }
}

private struct AspireListStyle: ViewModifier {
    func body(content: Content) -> some View {
        if AspireDesign.isModern {
            content
                .scrollContentBackground(.hidden)
                .background(G.bg.ignoresSafeArea())
                .font(.aspire(.body))
                .tint(G.leafT)
                .listItemTint(G.leafT)
        } else {
            content
        }
    }
}

private struct AspireSave: ViewModifier {
    let title: String
    let modernTitle: String
    let disabled: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if AspireDesign.isModern {
            content.safeAreaInset(edge: .bottom) {
                GardenPrimaryButton(title: modernTitle, action: action)
                    .disabled(disabled)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background { G.bg.ignoresSafeArea(edges: .bottom) }
            }
        } else {
            content.toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(title, action: action).disabled(disabled) }
            }
        }
    }
}

/// A small label above a field once it holds something, so filled forms stay readable.
struct AspireLabeled<Content: View>: View {
    private let label: String
    private let shown: Bool
    private let content: Content

    init(_ label: String, shown: Bool, @ViewBuilder content: () -> Content) {
        self.label = label
        self.shown = shown
        self.content = content()
    }

    var body: some View {
        if AspireDesign.isModern {
            VStack(alignment: .leading, spacing: 1) {
                if shown { Text(label).font(G.text(13)).foregroundStyle(G.mut) }
                content
            }
            .padding(.vertical, shown ? 1 : 5)
        } else {
            content
        }
    }
}

/// "Add" at the top right: a plus in Original, a green capsule in Garden Modern.
struct AspireAddLabel: View {
    var title = "Add"
    var body: some View {
        if AspireDesign.isModern { GardenCapsuleLabel(title: title) } else { Image(systemName: "plus") }
    }
}

extension View {
    /// Row colour and sentence-case headers for Garden Modern; nothing changes in Original.
    @ViewBuilder func aspireRows() -> some View {
        if AspireDesign.isModern {
            self.listRowBackground(G.surf).listRowSeparatorTint(G.line).textCase(nil)
        } else {
            self
        }
    }

    /// Gives a Form or List the current design's background, font and tint.
    func aspireListStyle() -> some View { modifier(AspireListStyle()) }

    /// A full-width save button in Garden Modern only, for pages that already have their own in Original.
    @ViewBuilder func aspireModernSave(_ title: String, action: @escaping () -> Void) -> some View {
        if AspireDesign.isModern { self.modifier(AspireSave(title: title, modernTitle: title, disabled: false, action: action)) } else { self }
    }

    /// The save action: a toolbar button in Original, a full-width button in Garden Modern.
    func aspireSave(_ title: String, modern: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        modifier(AspireSave(title: title, modernTitle: modern, disabled: disabled, action: action))
    }
}

// MARK: - Buttons and small parts

struct GardenPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !G.calm ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct GardenPrimaryButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(G.text(17, .bold)).foregroundStyle(isEnabled ? G.onLeaf : G.mut)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(isEnabled ? G.leaf : G.soft, in: Capsule())
        }
        .buttonStyle(GardenPress())
    }
}

/// The small rounded action at the top right of a screen.
struct GardenCapsuleLabel: View {
    let title: String
    var filled = true
    var body: some View {
        Text(title).font(G.text(14.5, .bold))
            .foregroundStyle(filled ? G.onLeaf : G.ink)
            .padding(.horizontal, 16).frame(minHeight: 38)
            .background(filled ? G.leaf : G.surf, in: Capsule())
    }
}

struct GardenTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(G.display(20)).foregroundStyle(G.ink).accessibilityAddTraits(.isHeader)
    }
}

struct GardenLine: View {
    var body: some View { Rectangle().fill(G.line).frame(height: 1) }
}

struct GardenCard<Content: View>: View {
    var lazy = false
    @ViewBuilder var content: () -> Content
    var body: some View {
        Group {
            if lazy { LazyVStack(spacing: 0, content: content) } else { VStack(spacing: 0, content: content) }
        }
        .padding(.horizontal, 16).padding(.vertical, 2)
        .background(G.surf, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct GardenRow: View {
    enum Tone { case plain, good, late }
    let title: String
    var detail: String = ""
    var value: String = ""
    var note: String = ""
    var tone: Tone = .plain
    var first = false

    private var noteColor: Color {
        switch tone {
        case .plain: return G.mut
        case .good: return G.leafT
        case .late: return G.lateT
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !first { GardenLine() }
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(G.text(16, .semibold)).foregroundStyle(G.ink).lineLimit(2)
                    if !detail.isEmpty { Text(detail).font(G.text(13.5)).foregroundStyle(G.mut).lineLimit(2) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 2) {
                    if !value.isEmpty { Text(value).font(G.text(16, .semibold)).monospacedDigit().foregroundStyle(G.ink) }
                    if !note.isEmpty { Text(note).font(G.text(13.5, .semibold)).foregroundStyle(noteColor) }
                }
                .multilineTextAlignment(.trailing)
                .layoutPriority(1)
            }
            .padding(.vertical, 11)
            .frame(minHeight: 65)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct GardenSegments<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { option in
                let on = option.0 == selection
                Button {
                    G.tick()
                    withAnimation(G.spring(0.28, 0.86)) { selection = option.0 }
                } label: {
                    Text(option.1).font(G.text(14, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(on ? G.ink : G.mut)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background { if on { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(G.segPick) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(G.soft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct GardenMonthSwitch: View {
    @Binding var month: Date
    var body: some View {
        HStack {
            step(-1, "chevron.left", "Previous month")
            Spacer()
            Text(DateFormatter.monthAndYear.string(from: month)).font(G.text(16.5, .semibold)).foregroundStyle(G.ink)
            Spacer()
            step(1, "chevron.right", "Next month")
        }
    }
    private func step(_ by: Int, _ icon: String, _ label: String) -> some View {
        Button {
            G.tick()
            month = Calendar.current.addingMonths(by, to: month)
        } label: {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(G.ink)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(GardenPress())
        .accessibilityLabel(label)
    }
}

struct GardenSegment: Identifiable {
    let label: String
    let amount: Double
    let color: Color
    var id: String { label }
}

struct GardenStackedBar: View {
    let segments: [GardenSegment]
    var height: CGFloat = 16
    var body: some View {
        GeometryReader { geo in
            let shown = segments.filter { $0.amount > 0 }
            let total = max(shown.reduce(0) { $0 + $1.amount }, 0.01)
            let room = max(0, geo.size.width - CGFloat(max(0, shown.count - 1)) * 3)
            HStack(spacing: 3) {
                ForEach(shown) { s in
                    RoundedRectangle(cornerRadius: 5, style: .continuous).fill(s.color)
                        .frame(width: max(4, room * CGFloat(s.amount / total)))
                }
                if shown.isEmpty { RoundedRectangle(cornerRadius: 5, style: .continuous).fill(G.soft) }
            }
            .frame(width: geo.size.width, alignment: .leading)
            .clipped()
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct GardenEmpty: View {
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 12) {
            SproutShape(part: .seed).stroke(G.mut, lineWidth: 2).frame(width: 56, height: 72)
            Text(title).font(G.display(20)).foregroundStyle(G.ink)
            Text(message).font(G.text(15)).foregroundStyle(G.mut).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24).padding(.vertical, 44)
    }
}

extension AspireStore {
    /// Money for headings and lists: no ".00" when the amount is whole.
    func money(_ amount: Double) -> String {
        CurrencyFormatter.string(amount, code: company.currencyCode, trimsWhole: true)
    }
}

// MARK: - Drawn pieces

/// A sprout for a finished visit, a seed for one still to do. Drawn in a 70 by 92 box.
struct SproutShape: Shape {
    enum Part { case leaves, stem, seed }
    let part: Part
    func path(in rect: CGRect) -> Path {
        let k = min(rect.width / 70, rect.height / 92)
        let ox = rect.midX - 35 * k, oy = rect.maxY - 92 * k
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * k, y: oy + y * k) }
        var path = Path()
        switch part {
        case .stem:
            path.move(to: p(35, 84))
            path.addCurve(to: p(35, 38), control1: p(34, 66), control2: p(36, 52))
        case .leaves:
            path.move(to: p(35, 52))
            path.addCurve(to: p(9, 22), control1: p(16, 52), control2: p(10, 38))
            path.addCurve(to: p(35, 52), control1: p(26, 23), control2: p(35, 34))
            path.closeSubpath()
            path.move(to: p(35, 40))
            path.addCurve(to: p(60, 9), control1: p(35, 22), control2: p(44, 12))
            path.addCurve(to: p(35, 40), control1: p(61, 26), control2: p(52, 39))
            path.closeSubpath()
        case .seed:
            path.addEllipse(in: CGRect(origin: p(28, 66), size: CGSize(width: 14 * k, height: 18 * k)))
        }
        return path
    }
}

/// One small sprout or seed for every planned visit in the month.
struct SproutRow: View {
    let done: Int
    let total: Int
    private var step: CGFloat { total <= 4 ? 22.5 : min(22.5, 112 / CGFloat(max(1, total))) }
    var body: some View {
        Canvas { ctx, size in
            var ground = Path()
            ground.move(to: CGPoint(x: 0, y: 26)); ground.addLine(to: CGPoint(x: size.width, y: 26))
            ctx.stroke(ground, with: .color(G.line), lineWidth: 1.5)
            let k = min(1, step / 20)
            for i in 0..<max(0, total) {
                let x = step / 2 + CGFloat(i) * step
                if i < done {
                    var stem = Path()
                    stem.move(to: CGPoint(x: x, y: 26)); stem.addLine(to: CGPoint(x: x, y: 12))
                    ctx.stroke(stem, with: .color(G.leafT), lineWidth: 2)
                    var leaf = Path()
                    leaf.move(to: CGPoint(x: x, y: 17))
                    leaf.addCurve(to: CGPoint(x: x - 9 * k, y: 6), control1: CGPoint(x: x - 7 * k, y: 17), control2: CGPoint(x: x - 9 * k, y: 11))
                    leaf.addCurve(to: CGPoint(x: x, y: 17), control1: CGPoint(x: x - 3 * k, y: 7), control2: CGPoint(x: x, y: 11))
                    leaf.move(to: CGPoint(x: x, y: 13))
                    leaf.addCurve(to: CGPoint(x: x + 9 * k, y: 2), control1: CGPoint(x: x, y: 6), control2: CGPoint(x: x + 3 * k, y: 3))
                    leaf.addCurve(to: CGPoint(x: x, y: 13), control1: CGPoint(x: x + 9 * k, y: 8), control2: CGPoint(x: x + 6 * k, y: 13))
                    ctx.fill(leaf, with: .color(G.leafT))
                } else {
                    ctx.stroke(Path(ellipseIn: CGRect(x: x - 3, y: 18, width: 6, height: 7)), with: .color(G.mut), lineWidth: 1.5)
                }
            }
        }
        .frame(width: max(22, step * CGFloat(max(1, total))), height: 30)
        .accessibilityLabel("\(done) of \(total) visits done")
    }
}

/// How many visits fall on one day of the month.
struct GardenDay: Hashable {
    var done = 0
    var dated = 0
    var undated = 0
    var total: Int { done + dated + undated }
}

/// Grass made of the month's visits: one blade is one visit.
struct BladeShape: Shape {
    enum Kind { case done, dated, undated }
    let days: [GardenDay]
    let kind: Kind

    private static func leans(_ n: Int) -> [CGFloat] {
        switch n {
        case ...1: return [1]
        case 2: return [-4, 4]
        case 3: return [-6, 5, 0]
        default: return (0..<n).map { -7 + 14 * CGFloat($0) / CGFloat(n - 1) }
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard !days.isEmpty else { return path }
        let w = rect.width / CGFloat(days.count), ground = rect.maxY, tall = rect.height / 96
        for (i, day) in days.enumerated() {
            let x = rect.minX + w * CGFloat(i) + w / 2
            if day.total == 0 {
                if kind == .done {
                    path.move(to: CGPoint(x: x - 1, y: ground))
                    path.addLine(to: CGPoint(x: x, y: ground - 6))
                    path.addLine(to: CGPoint(x: x + 1, y: ground))
                    path.closeSubpath()
                }
                continue
            }
            let n = min(day.total, 6), leans = Self.leans(n)
            for j in 0..<n {
                let mine: Kind = j < day.done ? .done : (j < day.done + day.dated ? .dated : .undated)
                guard mine == kind else { continue }
                let lean = leans[j] + CGFloat((i * 7 + j * 3) % 3 - 1)
                let height = (42 + CGFloat((i * 37 + j * 19) % 24) + (abs(lean) < 2 ? 14 : 0)) * tall
                path.move(to: CGPoint(x: x - 1.8, y: ground))
                path.addQuadCurve(to: CGPoint(x: x + lean, y: ground - height), control: CGPoint(x: x - 1.4 + lean * 0.2, y: ground - height * 0.55))
                path.addQuadCurve(to: CGPoint(x: x + 1.8, y: ground), control: CGPoint(x: x + 1.8 + lean * 0.3, y: ground - height * 0.5))
                path.closeSubpath()
            }
        }
        return path
    }
}

struct GardenBlades: View {
    let days: [GardenDay]
    var body: some View {
        ZStack {
            BladeShape(days: days, kind: .undated).stroke(G.bladePlan.opacity(0.5), lineWidth: 0.9)
            BladeShape(days: days, kind: .dated).stroke(G.bladePlan, lineWidth: 1.2)
            BladeShape(days: days, kind: .done).fill(G.blade)
        }
    }
}

// MARK: - Going back

/// The round back button. Swiping from the left edge works too.
struct GardenBackButton: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Button { dismiss() } label: {
            Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold)).foregroundStyle(G.ink)
                .frame(width: 38, height: 38).background(G.surf, in: Circle())
        }
        .buttonStyle(GardenPress())
        .accessibilityLabel("Back")
    }
}

/// iOS turns the edge swipe off when a screen draws its own back button. This keeps it on.
extension UINavigationController: UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}
