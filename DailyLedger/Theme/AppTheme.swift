import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system = "System Default"
    case light = "Light"
    case dark = "Black"

    var id: String { rawValue }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum AppTheme {
    // Brighter in dark mode: the original shades disappeared on the dark sky.
    static let purple = NLStyle.dynamic(light: 0x6340ED, dark: 0xB3A6FF)
    static let blue = NLStyle.dynamic(light: 0x297AF5, dark: 0x74B4FF)
    static let teal = NLStyle.dynamic(light: 0x0F9F90, dark: 0x4FCFDC)
    static let green = NLStyle.dynamic(light: 0x128A55, dark: 0x5FE3B0)
    static let orange = NLStyle.dynamic(light: 0xE5701A, dark: 0xFFB066)
    static let red = NLStyle.dynamic(light: 0xD93A48, dark: 0xFF8A7A)

    /// Same shades in both modes, for places with white text or icons on top.
    enum Solid {
        static let purple = NLStyle.hex(0x6340ED)
        static let blue = NLStyle.hex(0x297AF5)
        static let green = NLStyle.hex(0x128A55)
        static let orange = NLStyle.hex(0xE5701A)
        static let red = NLStyle.hex(0xD93A48)
    }

    static let balanceGradient = LinearGradient(
        colors: [Solid.purple, Solid.blue],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static func categoryColor(_ category: String) -> Color {
        let colors = [purple, blue, teal, green, orange, red, .pink, .indigo]
        return colors[stableIndex(category.lowercased(), count: colors.count)]
    }

    /// Swift's hashValue changes on every launch, which reshuffled the colours.
    static func stableIndex(_ text: String, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let hash = text.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        return Int(hash % UInt64(count))
    }

    static func categoryIcon(_ category: String) -> String {
        switch category.lowercased() {
        case "restaurant": return "fork.knife"
        case "grocery": return "basket.fill"
        case "food": return "fork.knife"
        case "shopping": return "bag.fill"
        case "transport": return "car.fill"
        case "bills": return "doc.text.fill"
        case "fuel": return "fuelpump.fill"
        case "health": return "cross.case.fill"
        case "home": return "house.fill"
        case "family": return "person.2.fill"
        case "entertainment": return "gamecontroller.fill"
        case "salary": return "banknote.fill"
        case "business": return "briefcase.fill"
        case "refund": return "arrow.uturn.backward.circle.fill"
        case "gift": return "gift.fill"
        case "investment": return "chart.line.uptrend.xyaxis"
        default: return keywordIcon(category.lowercased())
        }
    }

    private static let iconKeywords: [(words: [String], icon: String)] = [
        (["restaurant", "cafe", "coffee", "dining", "food"], "fork.knife"),
        (["grocer", "baqala", "market", "vegetable"], "basket.fill"),
        (["fuel", "petrol"], "fuelpump.fill"),
        (["taxi", "uber", "transport", "karwa", "parking", "vehicle"], "car.fill"),
        (["travel", "flight", "ticket", "hotel"], "airplane"),
        (["school", "education", "tuition", "course"], "graduationcap.fill"),
        (["pharmacy", "medic", "hospital", "clinic", "health", "doctor"], "cross.case.fill"),
        (["rent", "house", "home", "furniture"], "house.fill"),
        (["internet", "wifi", "telecom"], "wifi"),
        (["mobile", "phone", "gadget", "electronic"], "iphone"),
        (["electric", "water", "utilit"], "bolt.fill"),
        (["subscription", "installment"], "repeat"),
        (["cloth", "shop", "fashion"], "bag.fill"),
        (["loan", "bank", "fee", "charge", "credit"], "building.columns.fill"),
        (["kid", "baby", "family", "child"], "person.2.fill"),
        (["salon", "barber", "hair", "beauty"], "scissors"),
        (["gym", "sport", "fitness"], "figure.walk"),
        (["gift", "charity", "donation", "zakat"], "gift.fill"),
        (["repair", "maintenance", "service"], "wrench.and.screwdriver.fill"),
        (["transfer"], "arrow.left.arrow.right")
    ]

    private static func keywordIcon(_ category: String) -> String {
        iconKeywords.first { entry in entry.words.contains { category.contains($0) } }?.icon ?? "square.grid.2x2.fill"
    }
}

enum DisplayFormat {
    private static let currencyFormatters = NSCache<NSString, NumberFormatter>()

    /// Creating a NumberFormatter is slow, and every row shows several amounts.
    static func currency(_ amount: Decimal, code: String) -> String {
        let key = "\(Locale.current.identifier)|\(code)" as NSString
        let formatter: NumberFormatter
        if let cached = currencyFormatters.object(forKey: key) {
            formatter = cached
        } else {
            formatter = NumberFormatter()
            formatter.numberStyle = .currency
            formatter.currencyCode = code
            formatter.maximumFractionDigits = 2
            formatter.minimumFractionDigits = 2
            currencyFormatters.setObject(formatter, forKey: key)
        }
        return formatter.string(from: NSDecimalNumber(decimal: amount))
            ?? "\(code) \(NSDecimalNumber(decimal: amount).stringValue)"
    }

    static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        return formatter
    }()

    static let monthYear: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter
    }()

    static let year: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy"
        return formatter
    }()
}
