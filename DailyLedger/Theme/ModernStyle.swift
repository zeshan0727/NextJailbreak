import SwiftUI
import UIKit

/// Build 115 look: a coloured sky, glass controls and large rounded numbers.
/// Glass is a tint, not a live blur, so it costs nothing while scrolling.
enum NLStyle {
    static let ink = dynamic(light: 0xF4F5FB, dark: 0x07080C)
    static let glass = dynamic(light: 0xFFFFFF, dark: 0xFFFFFF, lightAlpha: 0.78, darkAlpha: 0.10)
    static let glassEdge = dynamic(light: 0x0B0F2A, dark: 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.18)
    static let pill = dynamic(light: 0x14172B, dark: 0xFFFFFF)
    static let onPill = dynamic(light: 0xFFFFFF, dark: 0x12131F)
    static let soft = Color.primary.opacity(0.78)
    /// Buttons and links. The brand purple is too dark on black.
    static let tint = dynamic(light: 0x5A3BEA, dark: 0xB3A6FF)
    static let moneyIn = dynamic(light: 0x0B7A55, dark: 0x6FEBC0)
    static let moneyOut = dynamic(light: 0xB8392A, dark: 0xFFA28F)

    static let segments: [Color] = [
        hex(0xFF8E78), hex(0x4FD9A4), hex(0x74B4FF), hex(0xF5BB4E),
        hex(0xB896FF), hex(0xF58CC6), hex(0x4FCFDC), hex(0xA9B0C6)
    ]

    private static let cards: [(UInt32, UInt32)] = [
        (0x4A2FD6, 0x7B4BFF), (0x0B4F9E, 0x0C7A94), (0x07573F, 0x0C7F56),
        (0x7A3E0E, 0xA35A0C), (0x8C1F49, 0xBE3350), (0x2F3A8F, 0x4767C9)
    ]

    static func hex(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    static func dynamic(
        light: UInt32,
        dark: UInt32,
        lightAlpha: CGFloat = 1,
        darkAlpha: CGFloat = 1
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let value = isDark ? dark : light
            return UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: isDark ? darkAlpha : lightAlpha
            )
        })
    }

    static func font(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Bright, repeatable colour for a category on dark glass.
    static func categoryTint(_ category: String) -> Color {
        switch category.lowercased() {
        case "grocery", "groceries", "salary": return segments[1]
        case "fuel": return segments[3]
        case "food", "restaurant": return segments[0]
        case "bills": return segments[2]
        case "shopping": return segments[4]
        default: return segments[AppTheme.stableIndex(category.lowercased(), count: segments.count - 1)]
        }
    }

    static func cardIndex(for id: UUID) -> Int {
        AppTheme.stableIndex(id.uuidString, count: cards.count)
    }

    static func cardGradient(_ index: Int) -> LinearGradient {
        let pair = cards[index % cards.count]
        return LinearGradient(colors: [hex(pair.0), hex(pair.1)], startPoint: .leading, endPoint: .trailing)
    }
}

enum NLFormat {
    private static let money: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.minusSign = "−"
        return formatter
    }()

    private static let whole: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    static func plain(_ value: Decimal) -> String {
        money.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
    }

    /// Shows an amount while it is typed, or the result of a calculation.
    static func typed(_ text: String) -> String {
        if AmountExpression.hasOperator(text) {
            return AmountExpression.evaluate(AmountExpression.completed(text)).map(plain) ?? "0"
        }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard let first = parts.first, let integer = Decimal(string: first.isEmpty ? "0" : first) else { return "0" }
        let grouped = whole.string(from: NSDecimalNumber(decimal: integer)) ?? first
        return parts.count > 1 ? grouped + "." + parts[1] : grouped
    }
}

enum NLHaptics {
    private static var light: UIImpactFeedbackGenerator?

    /// One prepared generator, so quick typing on the keypad has no delay.
    static func tap() {
        let generator = light ?? UIImpactFeedbackGenerator(style: .light)
        light = generator
        generator.impactOccurred()
        generator.prepare()
    }

    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func failure() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

enum NLMood {
    case expense, income, transfer, reports, home, budget, ledger, settings

    var top: Color {
        switch self {
        case .expense: return NLStyle.dynamic(light: 0xFFCFC7, dark: 0x8A2F3C)
        case .income: return NLStyle.dynamic(light: 0xBFF0DC, dark: 0x0E7A5C)
        case .transfer: return NLStyle.dynamic(light: 0xD5CCFF, dark: 0x3B2A9C)
        case .reports: return NLStyle.dynamic(light: 0xC6DBFF, dark: 0x174A8C)
        case .home: return NLStyle.dynamic(light: 0xD5CCFF, dark: 0x3B2A9C)
        case .budget: return NLStyle.dynamic(light: 0xBFF0DF, dark: 0x0E6B5C)
        case .ledger: return NLStyle.dynamic(light: 0xBFE9F2, dark: 0x0F5C6E)
        case .settings: return NLStyle.dynamic(light: 0xE6CFFA, dark: 0x5A2C7A)
        }
    }

    var middle: Color {
        switch self {
        case .expense: return NLStyle.dynamic(light: 0xF7DDEB, dark: 0x43182F)
        case .income: return NLStyle.dynamic(light: 0xD6EEF2, dark: 0x0B3B45)
        case .transfer: return NLStyle.dynamic(light: 0xDCE4FB, dark: 0x16265C)
        case .reports, .home: return NLStyle.dynamic(light: 0xDEDFFA, dark: 0x1B2560)
        case .budget: return NLStyle.dynamic(light: 0xD8EAF6, dark: 0x123A5C)
        case .ledger: return NLStyle.dynamic(light: 0xDAE4FA, dark: 0x17305C)
        case .settings: return NLStyle.dynamic(light: 0xE1DDF9, dark: 0x2A2360)
        }
    }

    var accent: Color {
        switch self {
        case .expense: return NLStyle.hex(0xFF8E78)
        case .income: return NLStyle.hex(0x5EE6B0)
        default: return NLStyle.hex(0xB9A6FF)
        }
    }
}

struct NLSky: View {
    let mood: NLMood

    var body: some View {
        ZStack(alignment: .top) {
            NLStyle.ink
            RadialGradient(
                gradient: Gradient(stops: [
                    .init(color: mood.top, location: 0),
                    .init(color: mood.middle, location: 0.46),
                    .init(color: mood.middle.opacity(0), location: 1)
                ]),
                center: .top,
                startRadius: 0,
                endRadius: 500
            )
            .frame(height: 510)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension View {
    func nlGlass<S: InsettableShape>(_ shape: S) -> some View {
        background(NLStyle.glass, in: shape)
            .overlay(shape.strokeBorder(NLStyle.glassEdge, lineWidth: 0.8).allowsHitTesting(false))
    }
}

struct NLPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Filled capsule for the main action. Replaces the system bordered-prominent look.
struct NLPillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(NLStyle.font(15))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(NLStyle.onPill)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(NLStyle.pill, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

/// Glass capsule for secondary actions. Replaces the system bordered look.
struct NLSoftButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(NLStyle.font(13))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(configuration.role == .destructive ? NLStyle.moneyOut : Color.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(NLStyle.glass, in: Capsule())
            .overlay(Capsule().stroke(NLStyle.glassEdge, lineWidth: 1))
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
    }
}

struct NLCircleIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color.primary)
            .frame(width: 44, height: 44)
            .nlGlass(Circle())
            .contentShape(Circle())
    }
}

// MARK: - Whole-app pages

/// Each tab has its own colour, and every page opened from it keeps that colour.
private struct NLMoodKey: EnvironmentKey {
    static let defaultValue = NLMood.home
}

extension EnvironmentValues {
    var nlMood: NLMood {
        get { self[NLMoodKey.self] }
        set { self[NLMoodKey.self] = newValue }
    }
}

struct NLPageBackground: View {
    @Environment(\.nlMood) private var mood
    var body: some View { NLSky(mood: mood) }
}

extension View {
    func nlPage() -> some View {
        scrollContentBackground(.hidden).background(NLPageBackground())
    }

    func nlCard(_ radius: CGFloat = 26) -> some View {
        nlGlass(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// A List with the coloured sky behind it and glass rows.
struct NLList<Content: View>: View {
    private let showsSky: Bool
    private let content: Content

    /// Pass false when the page around the list already draws the sky.
    init(showsSky: Bool = true, @ViewBuilder content: () -> Content) {
        self.showsSky = showsSky
        self.content = content()
    }

    var body: some View {
        List { Group { content }.listRowBackground(NLStyle.glass) }
            .textCase(nil)
            .scrollContentBackground(.hidden)
            .background { if showsSky { NLPageBackground() } }
            .transactionActionHost()
    }
}

/// A Form with the coloured sky behind it and glass rows.
struct NLForm<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        Form { Group { content }.listRowBackground(NLStyle.glass) }
            .textCase(nil)
            .nlPage()
    }
}

struct NLSegmented<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    var height: CGFloat = 40

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let isSelected = option.value == selection
                Button {
                    NLHaptics.tap()
                    selection = option.value
                } label: {
                    Text(option.title)
                        .font(NLStyle.font(15))
                        .foregroundStyle(isSelected ? NLStyle.onPill : Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity)
                        .frame(height: height)
                        .background { if isSelected { Capsule().fill(NLStyle.pill) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .nlGlass(Capsule())
    }
}

/// A dark symbol on a bright disc.
struct NLDisc: View {
    let systemName: String
    let color: Color
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.43, weight: .semibold))
            .foregroundStyle(NLStyle.hex(0x0B0D12))
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .accessibilityHidden(true)
    }
}

enum NLAppearance {
    /// Titles and segmented controls that SwiftUI does not let views style.
    static func apply() {
        func rounded(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
            let base = UIFont.systemFont(ofSize: size, weight: weight)
            return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
        }
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: rounded(32, .bold)]
        bar.titleTextAttributes = [.font: rounded(17, .semibold)]

        let segments = UISegmentedControl.appearance()
        segments.selectedSegmentTintColor = UIColor(NLStyle.pill)
        segments.backgroundColor = UIColor(NLStyle.glass)
        segments.setTitleTextAttributes(
            [.foregroundColor: UIColor(NLStyle.onPill), .font: rounded(14, .semibold)], for: .selected)
        segments.setTitleTextAttributes(
            [.foregroundColor: UIColor.label, .font: rounded(14, .semibold)], for: .normal)
    }
}
