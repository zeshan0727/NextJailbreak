import Foundation
let a = "00000000-0000-0000-0000-000000000001"
let b = "00000000-0000-0000-0000-000000000002"
let id = "10000000-0000-0000-0000-000000000001"
let other = "10000000-0000-0000-0000-000000000002"
let first = LinkItem(id: id, text: "iPhone", revision: 1, author: a, deleted: false)
let rival = LinkItem(id: id, text: "Windows", revision: 1, author: b, deleted: false)
let new = LinkItem(id: other, text: "Offline", revision: 2, author: a, deleted: false)
let tomb = LinkItem(id: id, text: "", revision: 3, author: a, deleted: true)
assert(LinkItem.merge([first], [rival]) == [rival])
assert(LinkItem.merge([rival], [first]) == [rival])
assert(LinkItem.merge([first], [new]).count == 2)
assert(LinkItem.merge([tomb], [first]) == [tomb])
assert(LinkItem.merge([first], [first]) == [first])
let encoded = try JSONEncoder().encode(Envelope(items: [first, tomb]))
let decoded = try JSONDecoder().decode(Envelope.self, from: encoded)
assert(decoded.items == [first,tomb])
let secret = String(repeating: "a", count: 64)
assert(Pairing(code: "NPL1|192.168.1.2|\(secret)|\(secret)")?.url.absoluteString == "https://192.168.1.2:47832/sync")
assert(Pairing(code: "NPL1|999.1.1.1|\(secret)|\(secret)") == nil)
assert(Pairing(code: "NPL1|192.168.1.2|short|\(secret)") == nil)
print("9 Swift model assertions passed")

let f = FileOffer(id:id,name:"scan.pdf",size:3,hash:String(repeating:"a",count:64))
assert(f.valid)
var bad = f; bad.name = "../scan.pdf"; assert(!bad.valid)
let request = FileRequest(op:"put",id:f.id,offer:f,offset:0,data:Data([1,2,3]))
let wire = try JSONEncoder().encode(request)
let decodedFile = try JSONDecoder().decode(FileRequest.self,from:wire)
assert(decodedFile.data == Data([1,2,3]) && decodedFile.offer == f)
print("3 file protocol assertions passed")

var huge = f; huge.size = 5 * 1024 * 1024 * 1024; assert(huge.valid)
let hugeWire = try JSONEncoder().encode(FileRequest(op:"get",id:huge.id,offset:4 * 1024 * 1024 * 1024,limit:1024*1024))
let hugeDecoded = try JSONDecoder().decode(FileRequest.self,from:hugeWire)
assert(hugeDecoded.offset == 4 * 1024 * 1024 * 1024)
print("64-bit large file metadata assertions passed")
