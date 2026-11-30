import Foundation

struct LinkItem: Codable, Identifiable, Equatable {
    var id: String
    var text: String
    var revision: Int64
    var author: String
    var deleted: Bool
    func wins(over old: LinkItem) -> Bool {
        if revision != old.revision { return revision > old.revision }
        return author > old.author
    }
    static func merge(_ local: [LinkItem], _ remote: [LinkItem]) -> [LinkItem] {
        var map = [String: LinkItem]()
        for item in local + remote {
            if let old = map[item.id], !item.wins(over: old) { continue }
            map[item.id] = item
        }
        return map.values.sorted { $0.id < $1.id }
    }
}
struct Envelope: Codable { var items: [LinkItem] }
struct Pairing: Codable, Equatable {
    var host: String
    var token: String
    var pin: String
    init?(code: String) {
        let parts = code.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4, parts[0] == "NPL1", parts[2].count == 64, parts[3].count == 64,
              [parts[2],parts[3]].allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }) else { return nil }
        let octets = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4, octets.allSatisfy({ part in !part.isEmpty && part.utf8.allSatisfy { (48...57).contains($0) } && UInt8(part).map { String($0) == part } == true }) else { return nil }
        host = parts[1]; token = parts[2]; pin = parts[3]
    }
    var url: URL { URL(string: "https://\(host):47832/sync")! }
}
