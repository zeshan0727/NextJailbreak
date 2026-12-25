import Foundation

/// Reads and writes the same "2026-12-25T20:03:25Z" dates as the .iso8601
/// strategy. The ledger holds thousands, and ISO8601DateFormatter took most of
/// the time needed to open, save and back it up.
enum LedgerCoding {
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { source in
            let container = try source.singleValueContainer()
            let text = try container.decode(String.self)
            if let value = LedgerCoding.date(from: text) { return value }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Expected date string to be ISO8601-formatted."
            )
        }
        return decoder
    }

    static func makeEncoder(formatting: JSONEncoder.OutputFormatting = []) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = formatting
        encoder.dateEncodingStrategy = .custom { date, target in
            var container = target.singleValueContainer()
            try container.encode(LedgerCoding.string(from: date))
        }
        return encoder
    }

    static func date(from text: String) -> Date? {
        let bytes = Array(text.utf8)
        // Exactly yyyy-MM-ddTHH:mm:ssZ; anything else takes the slow, tolerant path.
        guard bytes.count == 20, bytes[4] == 45, bytes[7] == 45, bytes[10] == 84,
              bytes[13] == 58, bytes[16] == 58, bytes[19] == 90,
              let year = number(bytes, 0, 4), let month = number(bytes, 5, 2),
              let day = number(bytes, 8, 2), let hour = number(bytes, 11, 2),
              let minute = number(bytes, 14, 2), let second = number(bytes, 17, 2),
              year >= 1600, (1...12).contains(month), (1...28).contains(day) || day <= 31 && day > 0,
              hour < 24, minute < 60, second < 60 else {
            return fallback.date(from: text)
        }
        let clock = hour * 3600 + minute * 60 + second
        let days = daysSince1970(year: year, month: month, day: day)
        // Dates such as 31 February must behave as they did before.
        let check = civil(days)
        guard check.month == month, check.day == day else { return fallback.date(from: text) }
        return Date(timeIntervalSince1970: TimeInterval(days * 86_400 + clock))
    }

    static func string(from date: Date) -> String {
        let interval = date.timeIntervalSince1970.rounded(.down)
        guard interval.isFinite, interval > -11_000_000_000, interval < 250_000_000_000 else {
            return fallback.string(from: date)
        }
        let seconds = Int(interval)
        var days = seconds / 86_400
        var clock = seconds % 86_400
        if clock < 0 {
            clock += 86_400
            days -= 1
        }
        let parts = civil(days)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(20)
        func append(_ value: Int, _ width: Int) {
            var divisor = width == 4 ? 1000 : 10
            var rest = value
            for _ in 0..<width {
                bytes.append(UInt8(48 + rest / divisor))
                rest %= divisor
                divisor = max(1, divisor / 10)
            }
        }
        append(parts.year, 4); bytes.append(45)
        append(parts.month, 2); bytes.append(45)
        append(parts.day, 2); bytes.append(84)
        append(clock / 3600, 2); bytes.append(58)
        append(clock / 60 % 60, 2); bytes.append(58)
        append(clock % 60, 2); bytes.append(90)
        return String(decoding: bytes, as: UTF8.self)
    }

    private static let fallback: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = .withInternetDateTime
        return formatter
    }()

    private static func number(_ bytes: [UInt8], _ start: Int, _ count: Int) -> Int? {
        var value = 0
        for index in start..<(start + count) {
            let digit = Int(bytes[index]) - 48
            guard digit >= 0, digit <= 9 else { return nil }
            value = value * 10 + digit
        }
        return value
    }

    // Gregorian calendar arithmetic, counting years from March.
    private static func daysSince1970(year: Int, month: Int, day: Int) -> Int {
        let shifted = month <= 2 ? year - 1 : year
        let era = shifted / 400
        let yearOfEra = shifted - era * 400
        let monthFromMarch = month > 2 ? month - 3 : month + 9
        let dayOfYear = (153 * monthFromMarch + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    private static func civil(_ days: Int) -> (year: Int, month: Int, day: Int) {
        let shifted = days + 719_468
        let era = shifted / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthFromMarch = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * monthFromMarch + 2) / 5 + 1
        let month = monthFromMarch < 10 ? monthFromMarch + 3 : monthFromMarch - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }
}
