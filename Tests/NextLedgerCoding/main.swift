import Foundation

let formatter = ISO8601DateFormatter()
var generator = SystemRandomNumberGenerator()
for index in 0..<40_000 {
    // 1900 to 2100, half of them with fractions of a second.
    let whole = Int.random(in: -2_208_988_800...4_102_444_800, using: &generator)
    let date = Date(timeIntervalSince1970: Double(whole) + (index % 2 == 0 ? 0 : Double.random(in: 0.001...0.999)))
    let expected = formatter.string(from: date)
    let actual = LedgerCoding.string(from: date)
    guard expected == actual else { print("FAILED write \(expected) \(actual)"); exit(1) }
    guard LedgerCoding.date(from: expected) == formatter.date(from: expected) else { print("FAILED read \(expected)"); exit(1) }
}
for text in ["2026-02-31T10:00:00Z", "2026-12-25T20:03:25+03:00", "2026-12-25", "", "2024-02-29T23:59:59Z", "2023-02-29T00:00:00Z"] {
    guard LedgerCoding.date(from: text) == formatter.date(from: text) else { print("FAILED \(text)"); exit(1) }
}
struct Sample: Codable, Equatable { var date: Date }
let sample = Sample(date: Date(timeIntervalSince1970: 1_798_229_005))
let old = JSONEncoder(); old.dateEncodingStrategy = .iso8601
guard try! LedgerCoding.makeEncoder().encode(sample) == old.encode(sample),
      try! LedgerCoding.makeDecoder().decode(Sample.self, from: old.encode(sample)) == sample else { print("FAILED JSON"); exit(1) }
print("Build 115 date coding tests passed")
