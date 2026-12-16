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
