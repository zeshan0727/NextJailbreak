import Foundation

enum AmountExpression {
    static func evaluate(_ text: String) -> Decimal? {
        let cleaned = text.replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty else { return nil }
        var numbers: [Decimal] = []
        var operators: [Character] = []
        var token = ""
        for character in cleaned {
            if "+-*/".contains(character), !token.isEmpty {
                guard let value = number(token) else { return nil }
                numbers.append(value)
                operators.append(character)
                token = ""
            } else {
                token.append(character)
            }
        }
        guard let last = number(token) else { return nil }
        numbers.append(last)
        guard numbers.count == operators.count + 1 else { return nil }

        var collapsed = [numbers[0]]
        var additions: [Character] = []
        for index in operators.indices {
            let next = numbers[index + 1]
            switch operators[index] {
            case "*": collapsed[collapsed.count - 1] *= next
            case "/":
                guard next != 0 else { return nil }
                collapsed[collapsed.count - 1] /= next
            default:
                additions.append(operators[index])
                collapsed.append(next)
            }
        }
        var result = collapsed[0]
        for index in additions.indices {
            result = additions[index] == "+" ? result + collapsed[index + 1] : result - collapsed[index + 1]
        }
        return result
    }

    /// Reads one typed number. "1,000" is a thousand and "12,50" is twelve and a
    /// half; a single comma follows the device's own decimal separator.
    static func number(
        _ text: String,
        decimalSeparator: String = Locale.current.decimalSeparator ?? "."
    ) -> Decimal? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{066B}", with: ".")
            .replacingOccurrences(of: "\u{066C}", with: "")
        if let comma = value.lastIndex(of: ",") {
            if let point = value.lastIndex(of: ".") {
                value = comma > point
                    ? value.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
                    : value.replacingOccurrences(of: ",", with: "")
            } else {
                let groups = value.split(separator: ",", omittingEmptySubsequences: false)
                let isGrouped = (1...3).contains(groups[0].count) && groups[0] != "0" &&
                    groups.dropFirst().allSatisfy { $0.count == 3 } &&
                    !(decimalSeparator == "," && groups.count == 2)
                value = value.replacingOccurrences(of: ",", with: isGrouped ? "" : ".")
            }
        }
        return Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static let operators: Set<Character> = ["+", "−", "×", "÷"]

    static func hasOperator(_ text: String) -> Bool { text.contains(where: operators.contains) }

    /// The expression without an operator still waiting for its second number.
    static func completed(_ text: String) -> String {
        guard let last = text.last, operators.contains(last) else { return text }
        return String(text.dropLast())
    }

    /// Applies one key of the in-app keypad.
    static func pressing(_ key: String, in text: String) -> String {
        if key == "⌫" { return String(text.dropLast()) }
        guard let character = key.first else { return text }
        if operators.contains(character) {
            return text.isEmpty ? text : completed(text) + key
        }
        guard text.count < 24 else { return text }
        let token = text.split(omittingEmptySubsequences: false, whereSeparator: operators.contains)
            .last.map(String.init) ?? ""
        if key == "." {
            return token.contains(".") ? text : text + (token.isEmpty ? "0." : ".")
        }
        if token == "0" { return String(text.dropLast()) + key }
        if let point = token.firstIndex(of: "."),
           token.distance(from: point, to: token.endIndex) > 3 { return text }
        return text + key
    }

    static func appending(_ symbol: String, to text: String) -> String {
        guard !text.isEmpty, let last = text.last, !" +−-×*/÷".contains(last) else { return text }
        return text + symbol
    }
}
