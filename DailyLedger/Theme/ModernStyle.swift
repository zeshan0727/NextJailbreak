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
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func failure() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

enum NLMood {
    case expense, income, transfer, reports

    var top: Color {
        switch self {
        case .expense: return NLStyle.dynamic(light: 0xFFCFC7, dark: 0x8A2F3C)
        case .income: return NLStyle.dynamic(light: 0xBFF0DC, dark: 0x0E7A5C)
        case .transfer: return NLStyle.dynamic(light: 0xD5CCFF, dark: 0x3B2A9C)
        case .reports: return NLStyle.dynamic(light: 0xC6DBFF, dark: 0x174A8C)
        }
    }

    var middle: Color {
        switch self {
        case .expense: return NLStyle.dynamic(light: 0xF7DDEB, dark: 0x43182F)
        case .income: return NLStyle.dynamic(light: 0xD6EEF2, dark: 0x0B3B45)
        case .transfer: return NLStyle.dynamic(light: 0xDCE4FB, dark: 0x16265C)
        case .reports: return NLStyle.dynamic(light: 0xDEDFFA, dark: 0x1B2560)
        }
    }

    var accent: Color {
        switch self {
        case .expense: return NLStyle.hex(0xFF8E78)
        case .income: return NLStyle.hex(0x5EE6B0)
        case .transfer, .reports: return NLStyle.hex(0xB9A6FF)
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
