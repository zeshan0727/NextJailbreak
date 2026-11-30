import Foundation
struct FileOffer: Codable, Equatable, Identifiable {
    var id: String; var name: String; var size: Int64; var hash: String
    var valid: Bool {
        UUID(uuidString:id)?.uuidString.lowercased() == id && size > 0 && size <= 25*1024*1024 &&
        !name.isEmpty && name.utf16.count <= 180 && name != "." && name != ".." &&
        !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || "<>:\"/\\|?*".unicodeScalars.contains($0) }) &&
        hash.count == 64 && hash.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
struct FileRequest: Codable {
    var op: String; var id: String? = nil; var offer: FileOffer? = nil; var offset: Int64 = 0; var data: Data? = nil; var limit: Int = 4096
}
struct FileReply: Codable { var error: String?; var offset: Int64; var files: [FileOffer]?; var data: Data? }
