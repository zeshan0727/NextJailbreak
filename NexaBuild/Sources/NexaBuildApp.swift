import SwiftUI
import UIKit
import UserNotifications
import Security
import ZIPFoundation

struct Repo: Codable, Identifiable {
    let id: Int64
    let name, full_name: String
    let html_url: URL
}
struct Run: Codable, Identifiable {
    let id: Int64
    let name, status: String
    let conclusion, head_branch: String?
    let display_title: String?
    let run_number: Int
    let run_attempt: Int?
    let created_at, updated_at: Date
    let html_url: URL
}
struct Runs: Codable { let workflow_runs: [Run] }
struct Artifact: Codable {
    let id: Int64
    let name: String
    let size_in_bytes: Int64
    let expired: Bool
    let created_at: Date
    let archive_download_url: URL
}
struct Artifacts: Codable { let artifacts: [Artifact] }
struct Asset: Codable {
    let id: Int64
    let name: String
    let size: Int64
    let created_at: Date
    let url, browser_download_url: URL
}
struct Release: Codable { let assets: [Asset] }
struct Job: Codable, Identifiable {
    let id: Int64
    let name, status: String
    let conclusion: String?
}
struct Jobs: Codable { let jobs: [Job] }
struct Account: Codable { let login: String }
struct Build: Identifiable {
    let repo: Repo
    let run: Run
    var id: Int64 { run.id }
    var color: Color {
        if run.status != "completed" { return .orange }
        return run.conclusion == "success" ? .green : run.conclusion == "failure" ? .red : .secondary
    }
    var status: String { (run.conclusion ?? run.status).replacingOccurrences(of:"_",with:" ") }
}
struct PackageFile: Identifiable {
    let id: String
    let name, repo: String
    let size: Int64
    let date: Date
    let endpoint: URL
    let artifact: Bool
    let expired: Bool
    let direct: URL?
}
enum Vault {
    static let service = "uk.zeshanbarvi.nexabuild.github"
    static var query: [String: Any] { [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:"github"] }
    static func read() -> String {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&out) == errSecSuccess, let d = out as? Data else { return "" }
        return String(data:d,encoding:.utf8) ?? ""
    }
    static func save(_ value: String) throws {
        if value.isEmpty {
            let result = SecItemDelete(query as CFDictionary)
            guard result == errSecSuccess || result == errSecItemNotFound else { throw NSError(domain:NSOSStatusErrorDomain,code:Int(result)) }
            return
        }
        let data = Data(value.utf8)
        let status = SecItemUpdate(query as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw NSError(domain:NSOSStatusErrorDomain,code:Int(status)) }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let add = SecItemAdd(q as CFDictionary,nil)
        guard add == errSecSuccess else { throw NSError(domain:NSOSStatusErrorDomain,code:Int(add)) }
    }
}
final class SafeRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard request.url?.scheme == "https" else { completionHandler(nil); return }
        var next = request
        if request.url?.host != response.url?.host { next.setValue(nil,forHTTPHeaderField:"Authorization") }
        completionHandler(next)
    }
}
struct API {
    let token: String
    static let session = URLSession(configuration:.ephemeral,delegate:SafeRedirect(),delegateQueue:nil)
    func request(_ url: URL, method: String = "GET", binary: Bool = false) -> URLRequest {
        var r = URLRequest(url:url)
        r.httpMethod = method
        r.setValue(binary ? "application/octet-stream" : "application/vnd.github+json",forHTTPHeaderField:"Accept")
        r.setValue("2022-11-28",forHTTPHeaderField:"X-GitHub-Api-Version")
        if url.host == "api.github.com", !token.isEmpty { r.setValue("Bearer "+token,forHTTPHeaderField:"Authorization") }
        return r
    }
    func url(_ path: String) -> URL { URL(string:"https://api.github.com"+path)! }
    func check(_ response: URLResponse) throws {
        guard let h = response as? HTTPURLResponse, (200..<300).contains(h.statusCode) else {
            let h = response as? HTTPURLResponse
            let code = h?.statusCode ?? -1
            var info: [String:Any] = [NSLocalizedDescriptionKey:"GitHub HTTP \(code). Check access, rate limits or expiration."]
            if let seconds = h?.value(forHTTPHeaderField:"Retry-After").flatMap(Double.init) {
                info["retryAfterDate"] = Date().addingTimeInterval(seconds)
            } else if h?.value(forHTTPHeaderField:"X-RateLimit-Remaining") == "0",
                      let reset = h?.value(forHTTPHeaderField:"X-RateLimit-Reset").flatMap(Double.init) {
                info["retryAfterDate"] = Date(timeIntervalSince1970:reset+2)
            }
            throw NSError(domain:"GitHub",code:code,userInfo:info)
        }
    }
    func get<T: Decodable>(_ path: String) async throws -> T {
        let (data,res) = try await Self.session.data(for:request(url(path)))
        try check(res)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(T.self,from:data)
    }
    func post(_ path: String) async throws {
        let (_,res) = try await Self.session.data(for:request(url(path),method:"POST"))
        try check(res)
    }
    func repos() async throws -> [Repo] {
        var all = [Repo]()
        for page in 1...100 {
            let list: [Repo] = try await get("/user/repos?per_page=100&sort=updated&page=\(page)&affiliation=owner,collaborator,organization_member")
            all += list
            if list.count < 100 { break }
        }
        return all
    }
    func download(_ file: PackageFile) async throws {
        let (tmp,res) = try await Self.session.download(for:request(file.endpoint,binary:!file.artifact))
        try check(res)
        let dir = try Store.directory(for:file)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let clean = URL(fileURLWithPath:file.name).lastPathComponent
        guard !clean.isEmpty, clean != ".", clean != "..", clean != "/" else { throw CocoaError(.fileWriteInvalidFileName) }
        let dest = dir.appendingPathComponent(file.artifact ? clean+".zip" : clean)
        if FileManager.default.fileExists(atPath:dest.path) { return }
        try FileManager.default.moveItem(at:tmp,to:dest)
        try? FileManager.default.setAttributes([.creationDate:Date()],ofItemAtPath:dest.path)
        if file.artifact {
            let archive = try Archive(url:dest,accessMode:.read)
            let extracted = dir.appendingPathComponent("Extracted",isDirectory:true)
            try FileManager.default.createDirectory(at:extracted,withIntermediateDirectories:true)
            var bytes: UInt64 = 0
            for entry in archive where entry.type == .file {
                let parts = entry.path.split(separator:"/",omittingEmptySubsequences:false)
                guard !entry.path.hasPrefix("/"), !entry.path.contains("\\"), !parts.contains(".."), !parts.contains(""), !parts.contains(".") else { continue }
                let amount = UInt64(entry.uncompressedSize)
                guard amount <= 8_000_000_000 - bytes else { throw NSError(domain:"Extraction limit",code:1,userInfo:[NSLocalizedDescriptionKey:"Archive exceeds 8 GB extraction safety limit. Original ZIP retained."]) }
                bytes += amount
                let target = extracted.appendingPathComponent(entry.path)
                try FileManager.default.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
                if !FileManager.default.fileExists(atPath:target.path) {
                    _ = try archive.extract(entry,to:target)
                    try? FileManager.default.setAttributes([.creationDate:Date()],ofItemAtPath:target.path)
                }
            }
        }
    }
}
enum Store {
    static func folder() throws -> URL {
        let url = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("Builds",isDirectory:true)
        try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
        return url
    }
    static func directory(for file: PackageFile) throws -> URL {
        try folder().appendingPathComponent(file.id,isDirectory:true)
    }
    static func contents(for file: PackageFile) -> [URL] {
        guard let dir = try? directory(for:file), let enumerator = FileManager.default.enumerator(at:dir,includingPropertiesForKeys:[.isRegularFileKey],options:[.skipsHiddenFiles]) else { return [] }
        let result = enumerator.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true }
        return newestFirst(result)
    }
    static func savedDate(_ url: URL) -> Date {
        let values = try? url.resourceValues(forKeys:[.creationDateKey,.contentModificationDateKey])
        return values?.creationDate ?? values?.contentModificationDate ?? .distantPast
    }
    static func newestFirst(_ urls: [URL]) -> [URL] {
        // Read dates once, not on every comparison. Stable ties avoid reshuffling.
        let dated = urls.map { ($0, savedDate($0)) }
        return dated.sorted { a,b in
            if a.1 != b.1 { return a.1 > b.1 }
            return a.0.path.localizedStandardCompare(b.0.path) == .orderedAscending
        }.map { $0.0 }
    }
    // Earlier versions used random directories. Adopt only exact name/size
    // matches where both the remote identity and local folder are unambiguous.
    static func adoptLegacy(_ remote: [PackageFile]) {
        guard let root = try? folder(), let dirs = try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:[.isDirectoryKey],options:[.skipsHiddenFiles]) else { return }
        let legacy = dirs.filter { UUID(uuidString:$0.lastPathComponent) != nil }
        for dir in legacy {
            guard let entries = try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:[.isRegularFileKey,.fileSizeKey],options:[.skipsHiddenFiles]) else { continue }
            let originals = entries.filter { (try? $0.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true }
            guard originals.count == 1, let original = originals.first,
                  let size = try? original.resourceValues(forKeys:[.fileSizeKey]).fileSize else { continue }
            let matching = remote.filter { f in
                let name = URL(fileURLWithPath:f.name).lastPathComponent + (f.artifact ? ".zip" : "")
                return name == original.lastPathComponent && f.size == Int64(size)
            }
            guard matching.count == 1, let f = matching.first, let destination = try? directory(for:f),
                  !FileManager.default.fileExists(atPath:destination.path) else { continue }
            // Leave duplicate or ambiguous legacy folders in Downloads.
            let duplicate = legacy.contains { other in
                guard other != dir else { return false }
                let candidate = other.appendingPathComponent(original.lastPathComponent)
                return (try? candidate.resourceValues(forKeys:[.fileSizeKey]).fileSize) == size
            }
            if !duplicate { try? FileManager.default.moveItem(at:dir,to:destination) }
        }
    }
    static func files() -> [URL] {
        guard let folder = try? folder(), let e = FileManager.default.enumerator(at:folder,includingPropertiesForKeys:[.isRegularFileKey],options:[.skipsHiddenFiles]) else { return [] }
        return newestFirst(e.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true })
    }
}
final class NotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner,.list,.sound])
    }
}
struct RunObservation: Codable {
    let statuses: [String:String]
    let checkedAt: Date
    let started: Set<String>?
}
@MainActor final class Model: ObservableObject {
    @Published var token = Vault.read()
    @Published var repos = [Repo]()
    @Published var builds = [Build]()
    @Published var files = [PackageFile]()
    @Published var local = Store.files()
    @Published var login = ""
    @Published var busy = false
    @Published var downloading = Set<String>()
    @Published var message = ""
    @Published var includeOther = UserDefaults.standard.bool(forKey:"includeOther") {
        didSet { UserDefaults.standard.set(includeOther,forKey:"includeOther") }
    }
    @Published var refreshSeconds = (UserDefaults.standard.object(forKey:"refreshSeconds") as? Int) ?? 10 {
        didSet { UserDefaults.standard.set(refreshSeconds,forKey:"refreshSeconds") }
    }
    @Published var backgroundMonitoring = (UserDefaults.standard.object(forKey:"backgroundMonitoring") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(backgroundMonitoring,forKey:"backgroundMonitoring") }
    }
    @Published var independentBulletMonitor = (UserDefaults.standard.object(forKey:"independentBulletMonitor") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(independentBulletMonitor,forKey:"independentBulletMonitor") }
    }
    var bulletMonitorSignature: String {
        [independentBulletMonitor,backgroundMonitoring,refreshSeconds>0,!token.isEmpty,notificationDelivery=="bullet",bulletStarted,bulletSuccess,bulletFailure].map { $0 ? "1" : "0" }.joined()
    }
    func publishBulletMonitor() {
        BulletBridge.publishMonitor(enabled:independentBulletMonitor && backgroundMonitoring && refreshSeconds>0 && !token.isEmpty && notificationDelivery=="bullet",started:bulletStarted,success:bulletSuccess,failure:bulletFailure)
    }
    @Published var externalKeepAlive = UserDefaults.standard.bool(forKey:"externalKeepAlive") {
        didSet { UserDefaults.standard.set(externalKeepAlive,forKey:"externalKeepAlive") }
    }
    @Published var notificationDelivery = UserDefaults.standard.string(forKey:"notificationDelivery") ?? "bullet" {
        didSet {
            UserDefaults.standard.set(notificationDelivery,forKey:"notificationDelivery")
            UserDefaults.standard.set(notificationDelivery == "bullet",forKey:"bulletEnabled")
            if notificationDelivery != "native" { UNUserNotificationCenter.current().removeAllPendingNotificationRequests() }
        }
    }
    @Published var bulletStarted = (UserDefaults.standard.object(forKey:"bulletStarted") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(bulletStarted,forKey:"bulletStarted") }
    }
    @Published var bulletSuccess = (UserDefaults.standard.object(forKey:"bulletSuccess") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(bulletSuccess,forKey:"bulletSuccess") }
    }
    @Published var bulletFailure = (UserDefaults.standard.object(forKey:"bulletFailure") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(bulletFailure,forKey:"bulletFailure") }
    }
    func deliverNative(_ kind: String, enabled: Bool) -> Bool {
        notificationDelivery == "native" && enabled
    }
    @Published var notifyStarted = (UserDefaults.standard.object(forKey:"notifyStarted") as? Bool) ?? (UserDefaults.standard.bool(forKey:"notifySuccess") || UserDefaults.standard.bool(forKey:"notifyFailure")) {
        didSet { UserDefaults.standard.set(notifyStarted,forKey:"notifyStarted") }
    }
    @Published var notifySuccess = UserDefaults.standard.bool(forKey:"notifySuccess") {
        didSet { UserDefaults.standard.set(notifySuccess,forKey:"notifySuccess") }
    }
    @Published var notifyFailure = UserDefaults.standard.bool(forKey:"notifyFailure") {
        didSet { UserDefaults.standard.set(notifyFailure,forKey:"notifyFailure") }
    }
    @Published var notificationStatus = ""
    @Published var refreshStatus = ""
    @Published var lastChecked: Date?
    private var lastFullSync: Date?
    private var retryAfter: Date?
    private var pollFailures = 0
    private var syncTask: Task<Void,Never>?
    private var lastCompletedSync: Date?
    var api: API { API(token:token) }
    static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled ||
        ((error as NSError).domain == NSURLErrorDomain && (error as NSError).code == NSURLErrorCancelled)
    }
    // The model owns this unstructured task; a disappearing tab or refresh
    // gesture cannot cancel the shared network requests.
    func enableNotifications(kind: String, enabled: Bool) async {
        var allowed = false
        if enabled {
            do {
                allowed = try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])
                notificationStatus = allowed ? "" : "Notifications are disabled in iOS Settings."
            } catch { notificationStatus=error.localizedDescription }
        }
        switch kind {
        case "started": notifyStarted=allowed
        case "success": notifySuccess=allowed
        case "failure": notifyFailure=allowed
        default: break
        }
    }
    private func notify(_ run: Run, repo: Repo, identity: String, state: String) async {
        guard notificationDelivery == "native" else { return }
        let content = UNMutableNotificationContent()
        let label = state == "started" ? "STARTED · IN PROGRESS" : state == "success" ? "SUCCESS" : "FAILED"
        content.title = label + " — " + run.name
        content.subtitle = "\(repo.name) · #\(run.run_number) · \(run.head_branch ?? "Unknown branch")"
        var details = [String]()
        if let title = run.display_title, !title.isEmpty, title != run.name { details.append(title) }
        // Fetch concrete Actions job names at notification time, not on every poll.
        // If GitHub has not created jobs yet, the workflow name remains visible.
        if let response: Jobs = try? await api.get("/repos/\(repo.full_name)/actions/runs/\(run.id)/jobs?per_page=100") {
            let relevant = response.jobs.filter { job in
                if state == "started" { return job.status == "in_progress" }
                if state == "success" { return job.conclusion == "success" }
                return ["failure","timed_out","startup_failure","action_required"].contains(job.conclusion ?? "")
            }
            if !relevant.isEmpty {
                let names = relevant.prefix(3).map(\.name).joined(separator:", ")
                let remaining = relevant.count > 3 ? " +\(relevant.count-3) more" : ""
                details.append("Jobs: "+names+remaining)
            }
        }
        if let attempt = run.run_attempt, attempt > 1 { details.append("Attempt \(attempt)") }
        if state == "failure", let reason = run.conclusion, reason != "failure" {
            details.append(reason.replacingOccurrences(of:"_",with:" ").capitalized)
        }
        content.body = details.isEmpty ? "Workflow: \(run.name)" : details.joined(separator:"\n")
        content.sound = BuildTone.selected(for:state).notificationSound
        content.threadIdentifier = repo.full_name
        content.userInfo = ["runURL":run.html_url.absoluteString,"runID":String(run.id)]
        let request = UNNotificationRequest(identifier:"build-\(identity)-\(state)",content:content,trigger:nil)
        guard notificationDelivery == "native" else { return }
        do { try await UNUserNotificationCenter.current().add(request) }
        catch { notificationStatus=error.localizedDescription }
    }
    private func observe(_ runs: [Run], repo: Repo) async -> Bool {
        let key = "nexabuild.observed.v1."+login+"."+repo.full_name
        let prior = UserDefaults.standard.data(forKey:key).flatMap { try? JSONDecoder().decode(RunObservation.self,from:$0) }
        var states = [String:String]()
        var started = Set<String>()
        var changed = false
        for run in runs {
            let identity = "\(run.id)-\(run.run_attempt ?? 1)"
            let current = run.conclusion ?? run.status
            states[identity] = current
            let old = prior?.statuses[identity]
            let alreadyStarted = (prior?.started?.contains(identity) ?? false) || old == "in_progress"
            if alreadyStarted || run.status == "in_progress" || run.status == "completed" { started.insert(identity) }
            guard let prior else { continue }
            let recent = run.updated_at >= prior.checkedAt.addingTimeInterval(-2)
            if run.status == "in_progress", !alreadyStarted, (old != nil || recent) {
                if notificationDelivery == "bullet" && bulletStarted { BulletBridge.emit(state:"started",name:run.name,number:run.run_number,eventID:"run-\(identity)-started") }
                if deliverNative("started",enabled:notifyStarted) { await notify(run,repo:repo,identity:identity,state:"started") }
            }
            let newlyFinished = run.status == "completed" &&
                (old != nil ? old != current : recent)
            guard newlyFinished else { continue }
            changed = true
            let success = current == "success"
            let failed = ["failure","timed_out","startup_failure","action_required"].contains(current)
            if success && notificationDelivery == "bullet" && bulletSuccess { BulletBridge.emit(state:"success",name:run.name,number:run.run_number,eventID:"run-\(identity)-success") }
            if failed && notificationDelivery == "bullet" && bulletFailure { BulletBridge.emit(state:"failure",name:run.name,number:run.run_number,eventID:"run-\(identity)-failure") }
            if success && deliverNative("success",enabled:notifySuccess) { await notify(run,repo:repo,identity:identity,state:"success") }
            if failed && deliverNative("failure",enabled:notifyFailure) { await notify(run,repo:repo,identity:identity,state:"failure") }
        }
        let observation = RunObservation(statuses:states,checkedAt:Date(),started:started)
        if let data = try? JSONEncoder().encode(observation) { UserDefaults.standard.set(data,forKey:key) }
        return changed
    }
    private func poll() async {
        var updated = [Build]()
        var completed = false
        do {
            for repo in repos {
                let response: Runs = try await api.get("/repos/\(repo.full_name)/actions/runs?per_page=100")
                updated += response.workflow_runs.map { Build(repo:repo,run:$0) }
                if await observe(response.workflow_runs,repo:repo) { completed = true }
            }
            builds = updated.sorted { a,b in a.run.created_at == b.run.created_at ? a.run.id > b.run.id : a.run.created_at > b.run.created_at }
            lastChecked = Date()
            pollFailures = 0
            retryAfter = nil
            refreshStatus = ""
            if completed { lastFullSync = nil }
        } catch {
            if !Self.isCancellation(error) { backOff(error) }
        }
    }
    private func backOff(_ error: Error) {
        pollFailures = min(pollFailures+1,6)
        let code = (error as NSError).code
        let delay = (code == 403 || code == 429) ? max(60,Double(5 * (1 << pollFailures))) : Double(5 * (1 << pollFailures))
        let serverDate = (error as NSError).userInfo["retryAfterDate"] as? Date
        retryAfter = max(Date().addingTimeInterval(delay), serverDate ?? .distantPast)
        refreshStatus = "Auto-refresh paused temporarily: "+error.localizedDescription
    }
    func sync(automatic: Bool = false, polling: Bool = false, background: Bool = false) async {
        if let current = syncTask { await current.value; return }
        if token.isEmpty { token = Vault.read() }
        guard !token.isEmpty else { return }
        if let retryAfter, retryAfter > Date() { return }
        if automatic && !polling, let last = lastCompletedSync, Date().timeIntervalSince(last) < 2 { return }
        let task = Task { @MainActor [self] in
            busy = true
            defer { busy = false; syncTask = nil }
            if background {
                // Monitor only workflows, avoiding expensive artifact scans offscreen.
                if !repos.isEmpty { await poll() }
            } else if polling, !repos.isEmpty, let full = lastFullSync, Date().timeIntervalSince(full) < 60 {
                await poll()
            } else {
                await performSync(quiet:polling)
            }
        }
        syncTask = task
        await task.value
    }
    private func performSync(quiet: Bool = false) async {
        if !quiet { message = "" }
        do {
            let user: Account = try await api.get("/user")
            login = user.login
            repos = try await api.repos().filter { includeOther || $0.full_name.caseInsensitiveCompare("zeshan0727/NextJailbreak") == .orderedSame }
            var b = [Build](), f = [PackageFile](), errors = [String]()
            for repo in repos {
                do {
                    let response: Runs = try await api.get("/repos/\(repo.full_name)/actions/runs?per_page=100")
                    b += response.workflow_runs.map { Build(repo:repo,run:$0) }
                    _ = await observe(response.workflow_runs,repo:repo)
                } catch { if Self.isCancellation(error) { return }; if (error as NSError).code == 403 || (error as NSError).code == 429 { backOff(error); return }; errors.append(repo.name+" runs: "+error.localizedDescription) }
                if !b.isEmpty { builds = b.sorted { a,b in a.run.created_at == b.run.created_at ? a.run.id > b.run.id : a.run.created_at > b.run.created_at } }
                do {
                    for page in 1...10 {
                        let response: Artifacts = try await api.get("/repos/\(repo.full_name)/actions/artifacts?per_page=100&page=\(page)")
                        f += response.artifacts.map { item($0,repo:repo) }
                        if response.artifacts.count < 100 { break }
                    }
                } catch { if Self.isCancellation(error) { return }; if (error as NSError).code == 403 || (error as NSError).code == 429 { backOff(error); return }; errors.append(repo.name+" artifacts: "+error.localizedDescription) }
                do {
                    for page in 1...10 {
                        let response: [Release] = try await api.get("/repos/\(repo.full_name)/releases?per_page=100&page=\(page)")
                        f += response.flatMap(\.assets).map { a in PackageFile(id:"release-\(a.id)",name:a.name,repo:repo.full_name,size:a.size,date:a.created_at,endpoint:a.url,artifact:false,expired:false,direct:a.browser_download_url) }
                        if response.count < 100 { break }
                    }
                } catch { if Self.isCancellation(error) { return }; if (error as NSError).code == 403 || (error as NSError).code == 429 { backOff(error); return }; errors.append(repo.name+" releases: "+error.localizedDescription) }
            }
            if errors.isEmpty || !b.isEmpty { builds = b.sorted { a,b in a.run.created_at == b.run.created_at ? a.run.id > b.run.id : a.run.created_at > b.run.created_at } }
            if errors.isEmpty || !f.isEmpty { files = f.sorted { a,b in a.date == b.date ? a.id.localizedStandardCompare(b.id) == .orderedDescending : a.date > b.date } }
            if errors.isEmpty { Store.adoptLegacy(files) }
            local = Store.files()
            if errors.isEmpty {
                lastCompletedSync = Date()
                lastChecked = Date()
                lastFullSync = Date()
                retryAfter = nil
                pollFailures = 0
                refreshStatus = ""
            } else {
                lastFullSync = Date()
                refreshStatus = errors.joined(separator:"\n")
                if !quiet { message = refreshStatus }
            }
        } catch {
            if !Self.isCancellation(error) {
                backOff(error)
                if !quiet { message = error.localizedDescription }
            }
        }
    }
    func item(_ a: Artifact, repo: Repo) -> PackageFile {
        PackageFile(id:"artifact-\(a.id)",name:a.name,repo:repo.full_name,size:a.size_in_bytes,date:a.created_at,endpoint:a.archive_download_url,artifact:true,expired:a.expired,direct:nil)
    }
    func saveToken(_ value: String) async {
        guard !busy else { return }
        do {
            let cleaned = value.trimmingCharacters(in:.whitespacesAndNewlines)
            if !cleaned.isEmpty { let _: Account = try await API(token:cleaned).get("/user") }
            try Vault.save(cleaned)
            token = cleaned
            repos = []; builds = []; files = []; login = ""; message = ""; lastCompletedSync = nil; lastFullSync = nil; retryAfter = nil; pollFailures = 0; lastChecked = nil; refreshStatus = ""
            await sync()
        } catch { message = error.localizedDescription }
    }
    func savedFiles(_ f: PackageFile) -> [URL] {
        // Read the published inventory so all rows update together.
        guard let dir = try? Store.directory(for:f), local.contains(where:{ $0.path.hasPrefix(dir.path+"/") }) else { return [] }
        return Store.contents(for:f)
    }
    func download(_ f: PackageFile) async {
        guard !downloading.contains(f.id), !f.expired, savedFiles(f).isEmpty else { return }
        downloading.insert(f.id)
        defer { downloading.remove(f.id); local = Store.files() }
        do { try await api.download(f) } catch { if !Self.isCancellation(error) { message = error.localizedDescription } }
    }
}
let accent = Color(red:0.45,green:0.28,blue:0.95)
struct Panel: ViewModifier {
    func body(content: Content) -> some View { content.padding(12).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16)).overlay(RoundedRectangle(cornerRadius:16).strokeBorder(Color.secondary.opacity(0.12))) }
}
extension View { func panel() -> some View { modifier(Panel()) } }
struct BuildRow: View {
    let build: Build
    var body: some View {
        HStack(spacing:12) {
            Image(systemName:"bolt.circle.fill").font(.system(size:30)).foregroundStyle(accent)
            VStack(alignment:.leading,spacing:4) {
                Text(build.run.name).font(.headline)
                Text("\(build.repo.name) · \(build.run.head_branch ?? "—") · #\(build.run.run_number)").font(.caption).foregroundStyle(.secondary)
                Text(build.run.created_at,style:.relative).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Text(build.status.capitalized).font(.caption.bold()).foregroundStyle(build.color)
        }.panel()
    }
}
struct OpenPackage: Identifiable {
    let id = UUID()
    let title: String
    let urls: [URL]
}
struct ActivitySheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems:[url],applicationActivities:nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
struct PackageContents: View {
    let package: OpenPackage
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("Choose a file to open or share") {
                    ForEach(package.urls,id:\.self) { url in
                        ShareLink(item:url) {
                            HStack(spacing:12) {
                                Image(systemName:"doc.fill").foregroundStyle(accent)
                                VStack(alignment:.leading,spacing:4) {
                                    Text(url.lastPathComponent).font(.subheadline.bold()).foregroundStyle(.primary)
                                    let size = (try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0
                                    Text(ByteCountFormatter.string(fromByteCount:Int64(size),countStyle:.file)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName:"square.and.arrow.up").foregroundStyle(accent)
                            }
                        }
                    }
                }
                Section { Text("Choose a compatible installer for IPA, TIPA or DEB packages, or save and share any file.").font(.caption).foregroundStyle(.secondary) }
            }
            .navigationTitle(package.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done"){ dismiss() } } }
        }
    }
}
struct FileRow: View {
    @EnvironmentObject var m: Model
    let f: PackageFile
    @State private var opened: OpenPackage?
    var saved: [URL] { m.savedFiles(f) }
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:f.artifact ? "archivebox.fill" : "doc.zipper").font(.title2).foregroundStyle(accent)
            VStack(alignment:.leading,spacing:4) {
                Text(f.name).font(.subheadline.bold())
                Text("\(f.repo) · \(ByteCountFormatter.string(fromByteCount:f.size,countStyle:.file))").font(.caption).foregroundStyle(.secondary)
                if !saved.isEmpty {
                    Label("Downloaded",systemImage:"checkmark.circle.fill").font(.caption2.bold()).foregroundStyle(.green)
                } else {
                    Text(f.expired ? "Expired" : f.date.formatted(date:.abbreviated,time:.shortened)).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength:4)
            if m.downloading.contains(f.id) { ProgressView() }
            else if !saved.isEmpty {
                Button { opened=OpenPackage(title:f.name,urls:saved) } label: {
                    Label("Open",systemImage:"arrow.up.forward.app").font(.caption.bold())
                }.buttonStyle(.bordered).tint(accent)
            } else {
                Button { Task { await m.download(f) } } label: {
                    Label("Download",systemImage:"arrow.down.circle").font(.caption.bold())
                }.buttonStyle(.bordered).tint(accent).disabled(f.expired)
            }
        }
        .panel()
        .contextMenu {
            if let url=f.direct { ShareLink(item:url) { Label("Share release link",systemImage:"link") } }
        }
        .sheet(item:$opened) { package in
            if package.urls.count == 1, let url=package.urls.first { ActivitySheet(url:url) }
            else { PackageContents(package:package) }
        }
    }
}
struct RunDetail: View {
    @EnvironmentObject var m: Model
    let build: Build
    @State var artifacts = [PackageFile]()
    @State var jobs = [Job]()
    @State var logs = ""
    @State var error = ""
    @State var choice = "Artifacts"
    @State var pending: String?
    var path: String { "/repos/\(build.repo.full_name)/actions/runs/\(build.run.id)" }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                BuildRow(build:build)
                Link("Open on GitHub",destination:build.run.html_url)
                Picker("Details",selection:$choice) { ForEach(["Artifacts","Jobs","Logs"],id:\.self) { Text($0) } }.pickerStyle(.segmented)
                if choice == "Artifacts" {
                    ForEach(artifacts) { FileRow(f:$0) }
                    if artifacts.isEmpty { Text("No artifacts available yet.").foregroundStyle(.secondary) }
                } else if choice == "Jobs" {
                    ForEach(jobs) { job in HStack { Text(job.name); Spacer(); Text(job.conclusion ?? job.status).foregroundStyle(.secondary) }.panel() }
                } else {
                    ForEach(jobs) { job in Button("Read \(job.name) log") { Task { await readLog(job) } }.buttonStyle(.bordered) }
                    if !logs.isEmpty { Text(logs).font(.system(.caption,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                }
                if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.red) }
                if build.run.status == "completed" { Button("Re-run workflow") { pending = "rerun" }.buttonStyle(.bordered) }
                else { Button("Cancel workflow",role:.destructive) { pending = "cancel" } }
            }.padding()
        }
        .navigationTitle("Build #\(build.run.run_number)")
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog("Confirm workflow action",isPresented:Binding(get:{pending != nil},set:{if !$0 {pending=nil}}),titleVisibility:.visible) {
            Button("Confirm",role:pending == "cancel" ? .destructive : nil) {
                guard let action = pending else { return }
                pending=nil
                Task { do { try await m.api.post(path+"/"+action); await m.sync(); error="Request accepted by GitHub." } catch { if !Model.isCancellation(error) { self.error=error.localizedDescription } } }
            }
            Button("Dismiss",role:.cancel) { pending=nil }
        }
    }
    func load() async {
        do {
            let a: Artifacts = try await m.api.get(path+"/artifacts?per_page=100")
            artifacts = a.artifacts.map { m.item($0,repo:build.repo) }.sorted { a,b in a.date == b.date ? a.id.localizedStandardCompare(b.id) == .orderedDescending : a.date > b.date }
            let j: Jobs = try await m.api.get(path+"/jobs?per_page=100")
            jobs = j.jobs
        } catch { if !Model.isCancellation(error) { self.error=error.localizedDescription } }
    }
    func readLog(_ job: Job) async {
        do {
            let api=m.api
            let (data,response)=try await API.session.data(for:api.request(api.url("/repos/\(build.repo.full_name)/actions/jobs/\(job.id)/logs")))
            try api.check(response)
            logs=String(decoding:data.suffix(500_000),as:UTF8.self)
        } catch { if !Model.isCancellation(error) { self.error=error.localizedDescription } }
    }
}
struct Home: View {
    @EnvironmentObject var m: Model
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("Personal Development Center").font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    stat("Success",m.builds.filter{$0.run.conclusion=="success"}.count,.green,"checkmark.circle.fill")
                    stat("Building",m.builds.filter{$0.run.status != "completed"}.count,.orange,"clock.fill")
                    stat("Failed",m.builds.filter{$0.run.conclusion=="failure"}.count,.red,"xmark.circle.fill")
                }
                if m.busy { ProgressView("Synchronizing GitHub…") }
                if m.token.isEmpty { Text("Connect GitHub in Settings to load your real builds.").panel() }
                Text("Latest builds").font(.title2.bold())
                ForEach(Array(m.builds.prefix(20))) { b in NavigationLink { RunDetail(build:b) } label: { BuildRow(build:b) }.buttonStyle(.plain) }
                Text("Latest packages").font(.title2.bold())
                ForEach(Array(m.files.filter{!$0.expired}.prefix(10))) { FileRow(f:$0) }
            }.padding()
        }.navigationTitle("NexaBuild").refreshable { await m.sync() }
    }
    func stat(_ title: String,_ count: Int,_ color: Color,_ icon: String) -> some View {
        VStack(spacing:5) {
            Image(systemName:icon).foregroundStyle(color)
            Text("\(count)").font(.title.bold()).foregroundStyle(color)
            Text(title).font(.caption)
        }.frame(maxWidth:.infinity).panel()
    }
}
struct ActionsView: View {
    @EnvironmentObject var m: Model
    @State var search=""
    @State var status="All"
    var repo: String? = nil
    var body: some View {
        ScrollView {
            VStack(spacing:10) {
                Picker("Status",selection:$status) { ForEach(["All","Success","Building","Failed"],id:\.self){Text($0)} }.pickerStyle(.segmented)
                ForEach(m.builds.filter { b in
                    (repo == nil || b.repo.full_name == repo) &&
                    (search.isEmpty || (b.run.name+" "+b.repo.name+" "+(b.run.head_branch ?? "")).localizedCaseInsensitiveContains(search)) &&
                    (status=="All" || (status=="Building" && b.run.status != "completed") || (status=="Success" && b.run.conclusion=="success") || (status=="Failed" && b.run.conclusion=="failure"))
                }) { b in NavigationLink { RunDetail(build:b) } label: { BuildRow(build:b) }.buttonStyle(.plain) }
            }.padding()
        }.navigationTitle(repo == nil ? "Actions" : "Project builds").searchable(text:$search).refreshable { await m.sync() }
    }
}
struct ProjectsView: View {
    @EnvironmentObject var m: Model
    @State var search=""
    var body: some View {
        ScrollView {
            VStack(spacing:10) {
                ForEach(m.repos.filter{search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)}) { repo in
                    NavigationLink { ActionsView(repo:repo.full_name) } label: {
                        HStack { Image(systemName:"folder.fill").foregroundStyle(accent); VStack(alignment:.leading){Text(repo.name).font(.headline); Text(repo.full_name).font(.caption).foregroundStyle(.secondary)}; Spacer(); Image(systemName:"chevron.right").foregroundStyle(.secondary) }.panel()
                    }.buttonStyle(.plain)
                }
            }.padding()
        }.navigationTitle("Projects").searchable(text:$search).refreshable { await m.sync() }
    }
}
struct FilesView: View {
    @EnvironmentObject var m: Model
    @State var filter="Artifacts"
    @State var search=""
    @State var pending: URL?
    var body: some View {
        ScrollView {
            VStack(spacing:10) {
                Picker("Files",selection:$filter) { ForEach(["Artifacts","Releases","Downloads"],id:\.self){Text($0)} }.pickerStyle(.segmented)
                if filter == "Downloads" {
                    ForEach(m.local.filter{search.isEmpty || $0.lastPathComponent.localizedCaseInsensitiveContains(search)},id:\.self) { url in
                        HStack {
                            Image(systemName:"doc.fill").foregroundStyle(accent)
                            VStack(alignment:.leading,spacing:4) {
                                Text(url.lastPathComponent).font(.subheadline.bold())
                                Text(Store.savedDate(url).formatted(date:.abbreviated,time:.shortened)).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            ShareLink(item:url) { Label("Open",systemImage:"square.and.arrow.up").font(.caption.bold()) }
                            Button(role:.destructive) { pending=url } label:{Image(systemName:"trash")}
                        }.panel()
                    }
                } else {
                    ForEach(m.files.filter{ $0.artifact == (filter=="Artifacts") && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }) { FileRow(f:$0) }
                }
            }.padding()
        }
        .navigationTitle("Files")
        .searchable(text:$search)
        .refreshable { await m.sync() }
        .confirmationDialog("Delete local file?",isPresented:Binding(get:{pending != nil},set:{if !$0 {pending=nil}})) {
            Button("Delete",role:.destructive) {
                if let url=pending { do { try FileManager.default.removeItem(at:url); m.local=Store.files() } catch { m.message=error.localizedDescription } }
                pending=nil
            }
        }
    }
}
struct SettingsView: View {
    @EnvironmentObject var m: Model
    @AppStorage("appearance") var appearance="System"
    @State var draft=""
    var body: some View {
        Form {
            Section("GitHub account") {
                Text(m.login.isEmpty ? (m.token.isEmpty ? "Not connected" : "Token stored") : "@"+m.login)
                SecureField("Fine-grained GitHub token",text:$draft).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Connect / update token") { let value=draft; draft=""; Task { await m.saveToken(value) } }.disabled(draft.isEmpty || m.busy)
                Link("Create GitHub access token",destination:URL(string:"https://github.com/settings/personal-access-tokens/new")!)
                Text("Use Actions: Read, Contents: Read and Metadata: Read. Actions: Write is optional for workflow controls.").font(.caption)
                Toggle("Include other repositories",isOn:$m.includeOther).disabled(m.busy).onChange(of:m.includeOther){_ in Task { await m.sync() }}
                Button("Disconnect",role:.destructive) { Task { await m.saveToken("") } }.disabled(m.busy || m.token.isEmpty)
            }
            Section("Automatic refresh") {
                Picker("Refresh interval",selection:$m.refreshSeconds) {
                    Text("Off").tag(0)
                    Text("5 seconds").tag(5)
                    Text("10 seconds").tag(10)
                }
                if let date=m.lastChecked { LabeledContent("Last checked",value:date.formatted(date:.omitted,time:.standard)) }
                if !m.refreshStatus.isEmpty { Text(m.refreshStatus).font(.caption).foregroundStyle(.orange) }
                Text("Checks workflows while NexaBuild is active. Refreshes the full file catalog periodically and after a build completes.").font(.caption)
            }
            Section("Background monitoring") {
                Toggle("Continue when switching apps",isOn:$m.backgroundMonitoring)
                Toggle("Independent RootHide bullet monitor",isOn:$m.independentBulletMonitor).disabled(!m.backgroundMonitoring)
                Text("NexaBullet 0.1.2 checks public NextJailbreak workflows independently every 65 seconds while the app process exists, even if suspended. Your GitHub token stays in Keychain. App refresh remains 5/10 seconds.").font(.caption)
                Toggle("External backgrounding support",isOn:$m.externalKeepAlive)
                    .disabled(!m.backgroundMonitoring)
                Text("Normal iOS grants only limited background time. Enable external support only if a compatible jailbreak backgrounding tweak is keeping NexaBuild running. This app never relaunches itself after force quit.").font(.caption)
                Text("Background checks use your selected interval and skip full artifact downloads. Off stops periodic monitoring.").font(.caption).foregroundStyle(.secondary)
                if let date=m.lastChecked { LabeledContent("Last checked",value:date.formatted(date:.omitted,time:.standard)) }
            }
            Section("Build notifications") {
                Picker("Delivery",selection:$m.notificationDelivery) {
                    Text("Bullet only").tag("bullet")
                    Text("Native iOS").tag("native")
                    Text("Off").tag("off")
                }
                if m.notificationDelivery == "bullet" {
                    Toggle("Build started / in progress",isOn:$m.bulletStarted)
                    Toggle("Build successful",isOn:$m.bulletSuccess)
                    Toggle("Build failed",isOn:$m.bulletFailure)
                    Button("Test bullet in 5 seconds") {
                        Task {
                            do { try await Task.sleep(nanoseconds:5_000_000_000) } catch { return }
                            BulletBridge.emit(state:"started",name:"NexaBuild test",number:1)
                        }
                    }
                    Text("Requires NexaBullet 0.1.2 on RootHide. No native iOS banners or notification permission needed in Bullet only mode. The tweak plays the chosen tone.")
                        .font(.caption)
                } else if m.notificationDelivery == "native" {
                    Toggle("Build started / in progress",isOn:Binding(get:{m.notifyStarted},set:{ value in Task { await m.enableNotifications(kind:"started",enabled:value) } }))
                    Toggle("Build successful",isOn:Binding(get:{m.notifySuccess},set:{ value in Task { await m.enableNotifications(kind:"success",enabled:value) } }))
                    Toggle("Build failed",isOn:Binding(get:{m.notifyFailure},set:{ value in Task { await m.enableNotifications(kind:"failure",enabled:value) } }))
                    if !m.notificationStatus.isEmpty { Text(m.notificationStatus).font(.caption).foregroundStyle(.orange) }
                }
                Text("Independent monitoring covers public NextJailbreak workflows. Private and other repositories still require app polling or a compatible backgrounder.").font(.caption)
            }
            Section("Notification sounds") {
                NavigationLink { ToneSettingsView() } label: { Label("Customize tones",systemImage:"waveform") }
                Text("Choose and preview a different sound for each build status.").font(.caption)
            }
            Section("Appearance") { Picker("Theme",selection:$appearance) { ForEach(["System","Light","Dark"],id:\.self){Text($0)} } }
            Section("About") {
                Text("NexaBuild 1.0.10 (11)")
                Text("Latest 100 runs per repository; up to 1,000 artifacts and releases per repository. Share downloaded files to a compatible installer.").font(.caption)
            }
        }.navigationTitle("Settings")
    }
}
@MainActor final class BackgroundSession: ObservableObject {
    @Published private(set) var graceActive = false
    private var taskID: UIBackgroundTaskIdentifier = .invalid
    private var requested = false

    func begin() {
        // Request once per departure from the foreground. Do not renew
        // expired assertions, and do not use fake audio/location services.
        guard !requested else { return }
        requested = true
        taskID = UIApplication.shared.beginBackgroundTask(withName:"NexaBuild workflow monitoring") { [weak self] in
            Task { @MainActor in self?.finish() }
        }
        graceActive = taskID != .invalid
    }

    func finish() {
        graceActive = false
        if taskID != .invalid {
            let id = taskID
            taskID = .invalid
            UIApplication.shared.endBackgroundTask(id)
        }
    }

    func reset() {
        finish()
        requested = false
    }
}
@main struct NexaBuildApp: App {
    @UIApplicationDelegateAdaptor(NotificationDelegate.self) private var notificationDelegate
    @StateObject private var m=Model()
    @StateObject private var backgroundSession=BackgroundSession()
    @AppStorage("appearance") private var appearance="System"
    @Environment(\.scenePhase) private var scenePhase
    @State private var showError=false
    private var canPoll: Bool {
        if scenePhase == .active { return true }
        return m.backgroundMonitoring && (backgroundSession.graceActive || m.externalKeepAlive)
    }
    private func updateBackgroundSession() {
        if scenePhase == .active {
            backgroundSession.reset()
        } else if m.backgroundMonitoring && m.refreshSeconds > 0 && !m.token.isEmpty {
            backgroundSession.begin()
        } else {
            backgroundSession.finish()
        }
    }
    var body: some Scene {
        WindowGroup {
            TabView {
                NavigationStack { Home() }.tabItem { Label("Home",systemImage:"house.fill") }
                NavigationStack { ProjectsView() }.tabItem { Label("Projects",systemImage:"folder.fill") }
                NavigationStack { ActionsView() }.tabItem { Label("Actions",systemImage:"bolt.fill") }
                NavigationStack { FilesView() }.tabItem { Label("Files",systemImage:"archivebox.fill") }
                NavigationStack { SettingsView() }.tabItem { Label("Settings",systemImage:"gearshape.fill") }
            }
            .environmentObject(m).tint(accent)
            .preferredColorScheme(appearance=="Dark" ? .dark : appearance=="Light" ? .light : nil)
            .onAppear {
                BulletBridge.publishTones()
                m.publishBulletMonitor()
                if m.notificationDelivery != "native" { UNUserNotificationCenter.current().removeAllPendingNotificationRequests() }
                Task { await m.sync(automatic:true) }
            }
            .onChange(of:scenePhase){phase in
                updateBackgroundSession()
                if phase == .active { Task { await m.sync(automatic:true) } }
            }
            .onChange(of:m.bulletMonitorSignature){_ in m.publishBulletMonitor() }
            .onChange(of:m.backgroundMonitoring){_ in updateBackgroundSession() }
            .onChange(of:m.refreshSeconds){_ in updateBackgroundSession() }
            .onChange(of:m.token.isEmpty){_ in updateBackgroundSession() }
            .task(id: "\(canPoll)-\(scenePhase == .active)-\(m.refreshSeconds)-\(m.token.isEmpty)") {
                guard canPoll, m.refreshSeconds > 0, !m.token.isEmpty else { return }
                if scenePhase != .active {
                    await m.sync(automatic:true,polling:true,background:true)
                }
                while !Task.isCancelled {
                    let interval = m.refreshSeconds
                    guard interval > 0 else { break }
                    do { try await Task.sleep(nanoseconds:UInt64(interval)*1_000_000_000) }
                    catch { break }
                    guard !Task.isCancelled, canPoll, m.refreshSeconds > 0, !m.token.isEmpty else { break }
                    await m.sync(automatic:true,polling:true,background:scenePhase != .active)
                }
            }
            .onChange(of:m.message){value in showError = !value.isEmpty}
            .alert("NexaBuild",isPresented:$showError){Button("OK"){m.message=""}} message:{Text(m.message)}
        }
    }
}
