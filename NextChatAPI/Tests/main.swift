import Foundation
func expectFailure(_ body:() throws -> Void) {
    do {try body();fatalError("Expected failure")}catch{}
}
let scope=try GitScope(repo:"owner/repo",branch:"agent/test",token:"test")
let valid=try scope.cleanPath("Sources/App.swift");assert(valid=="Sources/App.swift")
let root=try scope.cleanPath("",allowRoot:true);assert(root=="")
for p in ["../token","a//b","/file","a/%2e%2e","a?query","a\\b",".git/config",".env","private.key","a/.env.production"] {expectFailure{_ = try scope.cleanPath(p)}}
expectFailure{_ = try GitScope(repo:"owner/../repo",branch:"main",token:"test")}
expectFailure{_ = try GitScope(repo:"owner/repo",branch:"bad branch",token:"test")}
let url=try HTTP.url(host:"api.github.com",path:"/repos/owner/repo/contents/Foo Bar.swift",queries:[URLQueryItem(name:"ref",value:"agent/test")])
assert(url.host=="api.github.com" && url.absoluteString.contains("Foo%20Bar.swift"))
for tool in Tools.github {
    assert(tool["type"] as? String=="function")
    let p=tool["parameters"] as! [String:Any]
    assert(p["additionalProperties"] as? Bool == false)
    assert(Set((p["properties"] as! [String:Any]).keys)==Set(p["required"] as! [String]))
}
print("GitHub path and tool schema checks passed")

assert(GitScope.validStorageHost("example.blob.core.windows.net"))
assert(GitScope.validStorageHost("results-receiver.actions.githubusercontent.com"))
assert(!GitScope.validStorageHost("githubusercontent.com.evil.example"))
assert(!GitScope.validStorageHost("blob.core.windows.net.evil.example"))
assert(ArtifactZip.crc32(Data("123456789".utf8))==0xcbf43926)

let temp=FileManager.default.temporaryDirectory.appendingPathComponent("migration-"+UUID().uuidString,isDirectory:true)
try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
defer {try? FileManager.default.removeItem(at:temp)}
let export=temp.appendingPathComponent("conversations.json")
let sample:[String:Any]=["id":"old-chat","title":"Old project","project_name":"Tweak development","create_time":1700000000,"update_time":1700000400,"current_node":"active","mapping":[
    "root":["parent":NSNull(),"message":["author":["role":"system"],"content":["parts":["not imported"]]]],
    "user":["parent":"root","message":["author":["role":"user"],"create_time":1700000010,"content":["parts":["test { braces } \"quoted\""]]]],
    "inactive":["parent":"user","message":["author":["role":"assistant"],"create_time":1700000020,"content":["parts":["alternate"]]]],
    "active":["parent":"user","message":["author":["role":"assistant"],"create_time":1700000030,"content":["parts":["current",["asset_pointer":"opaque"]]]]]
]]
try JSONSerialization.data(withJSONObject:[sample,sample]).write(to:export)
var parsed:[ImportedConversation]=[]
try HistoryImporter.read(export){if let p=HistoryImporter.convert($0){parsed.append(p)}}
assert(parsed.count==2 && parsed[0].sourceID==parsed[1].sourceID)
assert(parsed[0].messages.count==2 && parsed[0].messages[1].text.contains("current") && !parsed[0].messages[1].text.contains("alternate"))
assert(parsed[0].project=="Tweak development")
assert(parsed[0].date.timeIntervalSince1970==1700000400)
let malformed=temp.appendingPathComponent("bad.json")
try Data("[{\"id\":\"x\"},".utf8).write(to:malformed)
expectFailure {try HistoryImporter.read(malformed){_ in}}
if CommandLine.arguments.count>1 {
    let zip=URL(fileURLWithPath:CommandLine.arguments[1])
    let files=try ArtifactZip.extract(zip,into:temp,prefix:"test")
    assert(files.count==2)
    assert(files.contains{$0.lastPathComponent=="test-Example.deb"})
    assert(files.contains{$0.lastPathComponent=="test-Release.ipa"})
    let pkg=try Data(contentsOf:temp.appendingPathComponent("test-Example.deb"))
    assert(pkg==Data("test package".utf8))
    assert(!FileManager.default.fileExists(atPath:temp.appendingPathComponent("bad.deb").path))
}
print("History migration, storage host, and ZIP checks passed")

if CommandLine.arguments.count>2 {
    let zip=URL(fileURLWithPath:CommandLine.arguments[2])
    let inputs=try HistoryArchive.inputs(zip,staging:temp.appendingPathComponent("history"))
    assert(inputs.count==2)
    var count=0
    for u in inputs {try HistoryImporter.read(u){record in if HistoryImporter.convert(record) != nil {count+=1}}}
    assert(count==2)
    let direct=try HistoryArchive.inputs(export,staging:temp.appendingPathComponent("unused"))
    assert(direct==[export])
    print("Direct ZIP history import checks passed")
}
