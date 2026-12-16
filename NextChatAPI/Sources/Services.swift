import Foundation
import Security

enum Vault {
    private static let service = "com.nextsolution.chatapi.keys"
    static func read(_ name: String) -> String {
        let q: [String: Any] = [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:service, kSecAttrAccount as String:name, kSecReturnData as String:true, kSecMatchLimit as String:kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return "" }
        return String(data:data,encoding:.utf8) ?? ""
    }
    @discardableResult static func save(_ value:String, name:String) -> Bool {
        let q: [String:Any] = [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:service,kSecAttrAccount as String:name]
        if value.isEmpty { let s = SecItemDelete(q as CFDictionary); return s == errSecSuccess || s == errSecItemNotFound }
        let attrs:[String:Any] = [kSecValueData as String:Data(value.utf8),kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let existing = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if existing == errSecSuccess { return true }
        guard existing == errSecItemNotFound else { return false }
        return SecItemAdd(q.merging(attrs){_,new in new} as CFDictionary,nil) == errSecSuccess
    }
}
struct ServiceFailure: LocalizedError {
    let message:String
    var errorDescription:String? { message }
}
/// Reject all redirects; never send credentials to another host.
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
enum HTTP {
    static let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue:nil)
    static func call(_ url:URL, token:String, method:String = "GET", body:[String:Any]? = nil, github:Bool = false) async throws -> (Data,Int) {
        guard url.scheme == "https", url.host == (github ? "api.github.com" : "api.openai.com"), !token.isEmpty else { throw ServiceFailure(message:"Configure the required API key in Settings.") }
        var request=URLRequest(url:url, timeoutInterval:120)
        request.httpMethod=method
        request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization")
        if github {
            request.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
            request.setValue("2022-11-28",forHTTPHeaderField:"X-GitHub-Api-Version")
        }
        if let body=body { request.httpBody=try JSONSerialization.data(withJSONObject:body); request.setValue("application/json",forHTTPHeaderField:"Content-Type") }
        let (data,response)=try await session.data(for:request)
        guard let status=(response as? HTTPURLResponse)?.statusCode else { throw ServiceFailure(message:"Invalid service response.") }
        guard data.count <= 10_000_000 else { throw ServiceFailure(message:"Response exceeds this test build's size limit.") }
        guard (200..<300).contains(status) else {
            // Only expose service status, never raw credentials, URLs, request headers or API body.
            let reason: String
            switch status {
            case 401: reason="Authentication failed. Check the saved key."
            case 403: reason="Access denied. Check account permissions or repository token scopes."
            case 404: reason="Resource or model not found."
            case 409,422: reason="Request conflicts with the current resource or is invalid."
            case 429: reason="API rate or credit limit reached."
            case 300..<400: reason="Redirect declined for security."
            default: reason="Service request failed."
            }
            throw ServiceFailure(message:"HTTP \(status): \(reason)")
        }
        return (data,status)
    }
    static func json(_ data:Data) throws -> [String:Any] {
        guard let object=try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw ServiceFailure(message:"Unexpected response format.") }
        return object
    }
    static func url(host:String, path:String, queries:[URLQueryItem]=[]) throws -> URL {
        var c=URLComponents(); c.scheme="https"; c.host=host; c.path=path; if !queries.isEmpty { c.queryItems=queries }
        guard let url=c.url else { throw ServiceFailure(message:"Invalid request path.") }
        return url
    }
}
struct GitScope {
    let repo:String
    let branch:String
    let token:String
    init(repo:String, branch:String, token:String) throws {
        let p=repo.split(separator:"/",omittingEmptySubsequences:false)
        let safe=CharacterSet(charactersIn:"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        guard p.count==2, p.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.unicodeScalars.allSatisfy(safe.contains) }),
              !branch.isEmpty, branch.count<=200, !branch.hasPrefix("-"), !branch.contains(".."), !branch.contains("@{"), !branch.contains("\\"), !branch.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.union(.controlCharacters).contains($0) }), !token.isEmpty else {
            throw ServiceFailure(message:"Set a valid repository (owner/name), branch and GitHub token.")
        }
        self.repo=repo; self.branch=branch; self.token=token
    }
    func cleanPath(_ s:String, allowRoot:Bool=false) throws -> String {
        if s.isEmpty && allowRoot { return "" }
        let parts=s.split(separator:"/",omittingEmptySubsequences:false)
        guard s.count<=500, !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\\") && !$0.contains("?") && !$0.contains("#") && !$0.contains("%") && !$0.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) }) else { throw ServiceFailure(message:"Invalid repository path.") }
        for part in parts {
            let n=part.lowercased()
            if n==".git" || n==".env" || (n.hasPrefix(".env.") && n != ".env.example" && n != ".env.sample") || ["pem","p12","pfx","key","mobileprovision"].contains(n.split(separator:".").last.map(String.init) ?? "") {
                throw ServiceFailure(message:"A potentially sensitive credentials path is blocked.")
            }
        }
        return s
    }
    func get(_ suffix:String, queries:[URLQueryItem]=[]) async throws -> Data {
        let url=try HTTP.url(host:"api.github.com",path:"/repos/\(repo)"+suffix,queries:queries)
        return try await HTTP.call(url,token:token,github:true).0
    }
    func ref(_ value:String) throws -> String {
        if value.isEmpty {return branch}
        return try GitScope(repo:repo,branch:value,token:token).branch
    }
    func contents(_ path:String, root:Bool=false, at:String="") async throws -> Data {
        let p=try cleanPath(path,allowRoot:root)
        return try await get(p.isEmpty ? "/contents" : "/contents/"+p,queries:[URLQueryItem(name:"ref",value:try ref(at))])
    }
    func compact(_ object:Any) throws -> String {
        let data=try JSONSerialization.data(withJSONObject:object,options:[.sortedKeys])
        guard data.count<=100_000 else { throw ServiceFailure(message:"Tool output too large; request a smaller file or directory.") }
        return String(decoding:data,as:UTF8.self)
    }
    func list(_ path:String,at:String="") async throws -> String {
        guard let items=try JSONSerialization.jsonObject(with:try await contents(path,root:true,at:at)) as? [[String:Any]] else { throw ServiceFailure(message:"This path is not a directory.") }
        return try compact(items.prefix(100).map { ["path":$0["path"] ?? "", "type":$0["type"] ?? "", "size":$0["size"] ?? 0] })
    }
    func file(_ path:String,at:String="") async throws -> String {
        let object=try HTTP.json(try await contents(path,at:at))
        guard object["type"] as? String=="file", let raw=object["content"] as? String, let d=Data(base64Encoded:raw,options:.ignoreUnknownCharacters), d.count<=80_000, let text=String(data:d,encoding:.utf8) else { throw ServiceFailure(message:"Select a UTF-8 repository file up to 80 KB.") }
        return try compact(["path":path,"ref":try ref(at),"sha":object["sha"] ?? "", "content":text])
    }
    func branches(_ query:String) async throws -> String {
        var names:[String]=[]
        for page in 1...3 {
            let data=try await get("/branches",queries:[URLQueryItem(name:"per_page",value:"100"),URLQueryItem(name:"page",value:String(page))])
            let records=try JSONSerialization.jsonObject(with:data) as? [[String:Any]] ?? []
            names+=records.compactMap{$0["name"] as? String}.filter{query.isEmpty || $0.localizedCaseInsensitiveContains(query)}
            if records.count<100 || names.count>=100 {break}
        }
        return try compact(["branches":Array(names.prefix(100)),"note":"Scanned up to 300 branches. Filter by project name."])
    }
    func safeRun(_ r:[String:Any])->[String:Any] {
        ["id":r["id"] ?? 0,"name":r["name"] ?? "","title":r["display_title"] ?? "","branch":r["head_branch"] ?? "","status":r["status"] ?? "","conclusion":r["conclusion"] ?? NSNull(),"created":r["created_at"] ?? "","url":r["html_url"] ?? "","sha":r["head_sha"] ?? ""]
    }
    func runs(query:String="",inBranch:String="") async throws -> String {
        let words=query.lowercased().split(whereSeparator:{$0.isWhitespace}).map(String.init)
        var matches:[[String:Any]]=[]
        for page in 1...(words.isEmpty ? 1:4) {
            var params=[URLQueryItem(name:"per_page",value:"100"),URLQueryItem(name:"page",value:String(page))]
            if !inBranch.isEmpty {params.append(URLQueryItem(name:"branch",value:try ref(inBranch)))}
            let r=try HTTP.json(try await get("/actions/runs",queries:params))["workflow_runs"] as? [[String:Any]] ?? []
            for item in r {
                let hay=[item["name"],item["display_title"],item["head_branch"],(item["head_commit"] as? [String:Any])?["message"]].compactMap{$0 as? String}.joined(separator:" ").lowercased()
                if words.allSatisfy({hay.contains($0)}){matches.append(safeRun(item))}
            }
            if r.count<100 || matches.count>=25 {break}
        }
        return try compact(["runs":Array(matches.prefix(40)),"scope":inBranch.isEmpty ? "all repository branches":inBranch,"note":"Recent workflow search (up to 400 runs when filtered). Use exact run ID for older builds."])
    }
    func number(_ id:String)throws->String{
        guard !id.isEmpty,id.count<=20,id.allSatisfy({$0.isASCII && $0.isNumber}) else{throw ServiceFailure(message:"Invalid GitHub numeric ID.")}
        return id
    }
    func run(_ id:String) async throws -> [String:Any] {
        try HTTP.json(try await get("/actions/runs/"+number(id)))
    }
    func artifactItems(_ id:String) async throws -> [ArtifactOffer] {
        let rid=try number(id)
        // Read the run in this repository, across any branch. Never accept a repository supplied by the model.
        _=try await run(rid)
        let list=try HTTP.json(try await get("/actions/runs/"+rid+"/artifacts",queries:[URLQueryItem(name:"per_page",value:"100")]))["artifacts"] as? [[String:Any]] ?? []
        return list.compactMap{a in
            guard let identifier=a["id"] as? NSNumber,let name=a["name"] as? String,let size=a["size_in_bytes"] as? NSNumber, a["expired"] as? Bool==false else{return nil}
            return ArtifactOffer(id:identifier.stringValue,repo:repo,runID:rid,name:name,bytes:size.int64Value)
        }
    }
    func artifacts(_ id:String) async throws -> String {
        let r=try await run(id)
        let items=try await artifactItems(id)
        return try compact(["run":safeRun(r),"artifacts":items.map{["name":$0.name,"id":$0.id,"size":$0.bytes,"url":$0.url]}])
    }
    func fetchArtifact(_ requested:ArtifactOffer) async throws -> URL {
        guard requested.repo==repo,let a=try await artifactItems(requested.runID).first(where:{$0.id==requested.id}) else {throw ServiceFailure(message:"Artifact expired or no longer available in this repository.")}
        guard a.bytes>0,a.bytes<=500*1024*1024 else{throw ServiceFailure(message:"Archive exceeds this build's 500 MB safety limit.")}
        let api=try HTTP.url(host:"api.github.com",path:"/repos/\(repo)/actions/artifacts/"+number(a.id)+"/zip")
        var first=URLRequest(url:api,timeoutInterval:60)
        first.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        first.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
        first.setValue("2022-11-28",forHTTPHeaderField:"X-GitHub-Api-Version")
        let (_,response)=try await HTTP.session.data(for:first)
        guard let http=response as? HTTPURLResponse,[302,303,307].contains(http.statusCode),let raw=http.value(forHTTPHeaderField:"Location"),let url=URL(string:raw), url.scheme=="https",url.user==nil,url.password==nil,
              let host=url.host?.lowercased(), Self.validStorageHost(host) else{throw ServiceFailure(message:"GitHub did not return a supported secure artifact download URL.")}
        // The second request is intentionally unauthenticated; its signed URL
        // grants download access. No GitHub token crosses the API host boundary.
        let (tmp,second)=try await HTTP.session.download(for:URLRequest(url:url,timeoutInterval:180))
        guard (second as? HTTPURLResponse)?.statusCode==200 else{throw ServiceFailure(message:"Artifact download failed. Request a new download.")}
        let n=(try tmp.resourceValues(forKeys:[.fileSizeKey])).fileSize ?? 0
        guard n>0,n<=500*1024*1024 else{throw ServiceFailure(message:"Downloaded archive did not meet size limits.")}
        let handle=try FileHandle(forReadingFrom:tmp);defer{try? handle.close()}
        let magic=try handle.read(upToCount:4)
        guard magic==Data([0x50,0x4b,0x03,0x04]) || magic==Data([0x50,0x4b,0x05,0x06]) else{throw ServiceFailure(message:"Downloaded response is not a ZIP archive.")}
        let folder=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("Downloads",isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let dest=folder.appendingPathComponent(a.id+"-"+ArtifactZip.safeName(a.name)+".zip")
        if FileManager.default.fileExists(atPath:dest.path){return dest}
        try FileManager.default.moveItem(at:tmp,to:dest)
        return dest
    }
    static func validStorageHost(_ host:String)->Bool {
        host=="github.com" || host.hasSuffix(".githubusercontent.com") || host.hasSuffix(".blob.core.windows.net") || host.hasSuffix(".amazonaws.com")
    }
    func apply(_ p:Proposal) async throws -> String {
        guard p.repo==repo, p.branch==branch else { throw ServiceFailure(message:"Repository or branch changed. Generate a fresh proposal.") }
        if p.kind == .file {
            let path=try cleanPath(p.path)
            // Never directly mutate the primary release branch from this test build.
            guard branch != "main", branch != "master" else { throw ServiceFailure(message:"Use a dedicated development branch, not main or master.") }
            guard p.content.utf8.count<=80_000 else { throw ServiceFailure(message:"File exceeds 80 KB limit.") }
            let url=try HTTP.url(host:"api.github.com",path:"/repos/\(repo)/contents/"+path)
            var body:[String:Any]=["message":p.message,"branch":branch,"content":Data(p.content.utf8).base64EncodedString()]
            if !p.sha.isEmpty { body["sha"]=p.sha }
            let response=try HTTP.json(try await HTTP.call(url,token:token,method:"PUT",body:body,github:true).0)
            let commit=(response["commit"] as? [String:Any])?["sha"] as? String ?? "unknown"
            return "GitHub confirmed commit \(commit). Check workflow runs for build status."
        }
        let path=try cleanPath(p.path)
        guard !path.contains("/"), path.hasSuffix(".yml") || path.hasSuffix(".yaml"), branch != "main", branch != "master" else { throw ServiceFailure(message:"Select a workflow filename and a development branch.") }
        let url=try HTTP.url(host:"api.github.com",path:"/repos/\(repo)/actions/workflows/"+path+"/dispatches")
        let (_,status)=try await HTTP.call(url,token:token,method:"POST",body:["ref":branch],github:true)
        return "Workflow dispatch accepted (HTTP \(status)). Build completion is not yet verified."
    }
}
struct ArtifactOffer:Equatable,Identifiable {
    let id:String
    let repo:String
    let runID:String
    let name:String
    let bytes:Int64
    var url:String {"https://github.com/"+repo+"/actions/runs/"+runID+"/artifacts/"+id}
}
struct Proposal: Codable, Identifiable, Equatable {
    enum Kind:String,Codable { case file, workflow }
    var id=UUID(); let kind:Kind; let repo:String; let branch:String; let path:String; let sha:String; let content:String; let message:String
}
enum Tools {
    static func function(_ name:String,_ description:String,_ fields:[(String,String)]) -> [String:Any] {
        ["type":"function","name":name,"description":description,"strict":true,"parameters":["type":"object","properties":Dictionary(uniqueKeysWithValues:fields.map{($0.0,["type":"string","description":$0.1])}),"required":fields.map{$0.0},"additionalProperties":false]]
    }
    static let github:[[String:Any]] = [
        function("github_list_branches","Find branches across configured repository.",[("query","Case-insensitive branch name filter or empty")]),
        function("github_list_files","List directory at any branch of configured repo.",[("path","Directory path; empty for root"),("branch","Branch name, empty uses selected development branch")]),
        function("github_read_file","Read existing UTF-8 file and current SHA at requested repo branch.",[("path","File path"),("branch","Branch name, empty uses selected development branch")]),
        function("github_list_runs","Search recent workflows and commit titles across all branches by default.",[("query","Keywords or empty for newest"),("branch","Optional branch filter; empty searches ALL branches")]),
        function("github_artifacts","Get status and list downloadable build artifacts for exact run ID on ANY branch of configured repo; automatically presents native download choices.",[("run_id","Run ID as decimal text")]),
        function("github_propose_file","Prepare a complete file change for user review. Does not write until approved. Read current SHA first; empty SHA only for new files.",[("path","Exact file path"),("sha","Current blob SHA, or empty for new file"),("content","Entire proposed UTF-8 file"),("message","Commit message")]),
        function("github_propose_workflow","Prepare dispatch of an existing workflow for user review. No dispatch yet.",[("workflow","Workflow filename, such as build.yml")])
    ]
}
