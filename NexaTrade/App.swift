import SwiftUI
import UIKit
import Foundation
import Security

struct Candle: Identifiable {
    let time: Date
    var open: Double
    var high: Double
    var low: Double
    var close: Double
    var id: Date { time }
}
struct Market: Identifiable {
    let epic: String
    let name: String
    var id: String { epic }
}
struct RankedMarket: Identifiable {
    let market: Market
    let rank: MarketRank
    var id: String { market.epic }
}
enum APIError: LocalizedError {
    case invalid, http(Int,String)
    var errorDescription: String? {
        switch self { case .invalid: return "Unexpected broker response"; case .http(let code, let detail): return "Capital.com HTTP \(code) · \(detail)" }
    }
}
private struct DemoCredentials: Codable {
    let identifier: String
    let key: String
    let password: String
}
private enum DemoCredentialStore {
    private static var query: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"uk.zeshanbarvi.nexatrade.capital.demo",
         kSecAttrAccount as String:"demo-credentials-v1",
         kSecAttrSynchronizable as String:false]
    }
    static func load() throws -> DemoCredentials? {
        var q=query
        q[kSecReturnData as String]=true
        q[kSecMatchLimit as String]=kSecMatchLimitOne
        var result: CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&result)
        if status==errSecItemNotFound { return nil }
        guard status==errSecSuccess, let data=result as? Data else {
            throw NSError(domain:"NexaTrade.Keychain",code:Int(status))
        }
        return try JSONDecoder().decode(DemoCredentials.self,from:data)
    }
    static func save(_ credentials: DemoCredentials) throws {
        let data=try JSONEncoder().encode(credentials)
        let attributes:[String:Any]=[kSecValueData as String:data,kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status=SecItemUpdate(query as CFDictionary,attributes as CFDictionary)
        if status==errSecItemNotFound {
            var item=query
            for (key,value) in attributes { item[key]=value }
            status=SecItemAdd(item as CFDictionary,nil)
        }
        guard status==errSecSuccess else { throw NSError(domain:"NexaTrade.Keychain",code:Int(status)) }
    }
    static func remove() throws {
        let status=SecItemDelete(query as CFDictionary)
        guard status==errSecSuccess || status==errSecItemNotFound else { throw NSError(domain:"NexaTrade.Keychain",code:Int(status)) }
    }
}
private struct OpenAIKeyStore {
    private static let query:[String:Any] = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"uk.zeshanbarvi.nexatrade.openai",kSecAttrAccount as String:"personal-agent-key",kSecAttrSynchronizable as String:false]
    static func load() -> String {
        var q=query; q[kSecReturnData as String]=true; q[kSecMatchLimit as String]=kSecMatchLimitOne
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,let data=result as? Data else { return "" }
        return String(data:data,encoding:.utf8) ?? ""
    }
    static func save(_ key:String) throws {
        let attributes:[String:Any]=[kSecValueData as String:Data(key.utf8),kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status=SecItemUpdate(query as CFDictionary,attributes as CFDictionary)
        if status==errSecItemNotFound { var item=query; for (k,v) in attributes { item[k]=v }; status=SecItemAdd(item as CFDictionary,nil) }
        guard status==errSecSuccess else { throw NSError(domain:"NexaTrade.OpenAI.Keychain",code:Int(status)) }
    }
    static func remove() throws {
        let status=SecItemDelete(query as CFDictionary)
        guard status==errSecSuccess || status==errSecItemNotFound else { throw NSError(domain:"NexaTrade.OpenAI.Keychain",code:Int(status)) }
    }
}
private enum AgentConnectionError:LocalizedError {
    case invalid, http(Int), rejected(Int,String), failed, expired, diagnostic(String)
    var errorDescription:String? {
        switch self {
        case .invalid:return "Invalid or incomplete agent response"
        case .http(let code):return "OpenAI HTTP "+String(code)+(code==401 ? " · check API key":code==403 ? " · check project permissions":code==404 ? " · agent not accessible in this project":code==429 ? " · quota or billing limit":"")
        case .rejected(let code,let detail):return "OpenAI HTTP "+String(code)+" · "+detail
        case .failed:return "Agent turn failed or requires additional action"
        case .expired:return "Agent decision expired"
        case .diagnostic(let detail):return detail
        }
    }
}
@MainActor final class Terminal: ObservableObject {
    @Published var identifier = ""
    @Published var apiKey = ""
    @Published var password = ""
    @Published var rememberAccount = false
    @Published var autoConnect = false
    @Published private(set) var hasSavedAccount = false
    @Published private(set) var connecting = false
    @Published private(set) var credentialStatus = "Not saved"
    private var restoredAccount = false
    private var loginAttempt = UUID()
    private var pendingCredentials: DemoCredentials?
    private let autoConnectPreference = "nexatrade.demo.autoConnect"
    @Published var search = "Gold"
    @Published var markets: [Market] = []
    @Published var selected: Market?
    @Published var candles: [Candle] = []
    @Published var quote: Quote?
    @Published var status = "Disconnected"
    @Published var authenticated = false
    @Published var armed = false
    @Published var targetPercent = 0.5
    @Published var stopPercent = 0.25
    @Published var responsiveEntries = true
    @Published var quickExitMode = true
    @Published var smartLockEnabled = true
    @Published var exposureCap = 50.0
    @Published var useAccountPreset = true
    private static func defaultSmallAccount() -> Bool {
        let defaults=UserDefaults.standard
        if defaults.object(forKey:"nexatrade.paper.small") != nil { return defaults.bool(forKey:"nexatrade.paper.small") }
        if let data=defaults.data(forKey:"nexatrade.paper.v1"), let previous=try? JSONDecoder().decode(PaperLedger.self,from:data), previous.position != nil { return false }
        return true
    }
    @Published private(set) var smallAccount = Terminal.defaultSmallAccount()
    @Published var cashMode = true
    @Published var cashTarget = 5.0
    @Published var protectProfit = true
    @Published var protectionTrigger = 2.0
    @Published var cooldownSeconds = 15
    @Published var adaptiveCooldown = true
    @Published var maxPositions = 2
    @Published private(set) var liveQuotes: [String:Quote] = [:]
    private var trackedEpics = Set<String>()
    private var secondaryBars: [String:[Candle]] = [:]
    private var secondarySpreads: [String:[(Date,Double)]] = [:]
    private var secondaryStatus: [String:(Bool,Date)] = [:]
    private var secondaryChecking = Set<String>()
    private var secondarySignals: [String:LocalMarketAgent.Signal] = [:]
    private var secondarySignalTimes: [String:Date] = [:]
    @Published var decision = "Connect a market to begin"
    @Published var agentEnabled = true
    @Published var cloudEnabled = false
    let cloudAgentID="agent_6b1f95164568819183d420f652f7e284"
    @Published var cloudAccessToken = OpenAIKeyStore.load()
    @Published private(set) var cloudConnected = false
    @Published private(set) var cloudTesting = false
    @Published private(set) var cloudStatus = "Off · zero inference usage"
    @Published private(set) var cloudSpend = 0.0
    @Published private(set) var cloudEstimatedCost = 0.0
    @Published private(set) var cloudUsageUnknown = 0
    @Published private(set) var cloudBatchSize = 0
    @Published private(set) var cloudSkipped = 0
    private var cloudFingerprints: [String:CloudMarketFingerprint] = [:]
    private var cloudScoutMarkets: [Market] = []
    private var cloudBatchReadyAt = Date.distantFuture
    private var cloudScanCompleted = false
    @Published var cloudDailyCents = 0
    @Published private(set) var cloudSessionID = ""
    private var validatedCloudKey = ""
    private var cloudRequestBlocked = false
    private let cloudAPI:URLSession = {
        let c=URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest=25; c.timeoutIntervalForResource=30
        return URLSession(configuration:c)
    }()
    @Published private(set) var cloudReviews: [String:String] = [:]
    private var cloudVotes: [String:CloudTradeCommand] = [:]
    private var cloudRequestID = UUID()
    private var cloudTask: Task<Void,Never>?
    private var lastCloudRequest = Date.distantPast
    @Published var decisionAgentsEnabled = true
    private var agentTicks: [String:[Quote]] = [:]
    @Published private(set) var agentDecisions: [String:String] = [:]
    @Published var agentReport = "Waiting for completed market candles"
    private var lastAgentCandle: Date?
    private var agentSignal: LocalMarketAgent.Signal?
    @Published var watchlist: [Market] = []
    @Published var scannerEnabled = false
    @Published var automaticUniverse = true
    @Published private(set) var rankedMarkets: [RankedMarket] = []
    @Published private(set) var scanStatus = "Start Bot to scan markets"
    @Published private(set) var scanChecked = 0
    @Published private(set) var scanEligible = 0
    private var scanTask: Task<Void,Never>?
    private var discoveredMarkets: [Market] = []
    private var discoveryAt = Date.distantPast
    private var selectedAt = Date()
    @Published var timeExitEnabled = false
    @Published var maximumHoldMinutes = 1
    @Published var exitStatus = "No open paper position"
    @Published var resolution = "MINUTE"
    @Published var notes: [String] = []
    @Published var ledger: PaperLedger = {
        let small=Terminal.defaultSmallAccount()
        let key=small ? "nexatrade.paper.100" : "nexatrade.paper.v1"
        if let data = UserDefaults.standard.data(forKey:key),
           let old = try? JSONDecoder().decode(PaperLedger.self, from: data) { return old }
        return PaperLedger(balance:small ? 100 : 10000)
    }()
    private let base = "https://demo-api-capital.backend-capital.com/api/v1/"
    private var cst = ""
    private var security = ""
    private var socket: URLSessionWebSocketTask?
    private var reader: Task<Void,Never>?
    private var pinger: Task<Void,Never>?
    private var lastTick: Date?
    private var lastQuote: Quote?
    private var spreadSamples: [(Date,Double)] = []
    private var watchdog: Task<Void,Never>?
    private var suspended = false
    private var inBackground = false
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var reconnectTask: Task<Void,Never>?
    private var generation = UUID()
    private var marketTradeable = false
    private var statusChecked = Date.distantPast
    private var checkingStatus = false
    private let api = URLSession(configuration: .ephemeral)
    var equity: Double {
        ledger.balance + ledger.positions.reduce(0.0){ total,p in
            guard let q=liveQuotes[p.epic] else { return total }
            return total+p.pnl(p.exitPrice(q))
        }
    }
    func freshCombinedPnL(at now: Date) -> Double? {
        guard !ledger.positions.isEmpty, ledger.positions.allSatisfy({liveQuotes[$0.epic]?.valid(at:now)==true}) else { return nil }
        return ledger.positions.reduce(0.0){ total,p in
            guard let q=liveQuotes[p.epic] else { return total }
            return total+p.pnl(p.exitPrice(q))
        }
    }
    private func cloudRequest(_ path:String,key:String,method:String="GET") -> URLRequest {
        var req=URLRequest(url:URL(string:"https://api.openai.com/v1/"+path)!)
        req.httpMethod=method
        req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        req.setValue("agents=v1",forHTTPHeaderField:"OpenAI-Beta")
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        return req
    }
    func testCloudConnection() async {
        guard !cloudTesting else { return }
        let key=cloudAccessToken.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !key.isEmpty else { cloudStatus="Enter OpenAI API key"; return }
        cloudTesting=true; cloudConnected=false; validatedCloudKey=""; clearCloud()
        cloudStatus="Verifying saved agent…"
        defer { cloudTesting=false }
        do {
            let (data,response)=try await cloudAPI.data(for:cloudRequest("agents/"+cloudAgentID,key:key))
            guard let http=response as? HTTPURLResponse else { throw AgentConnectionError.invalid }
            guard (200..<300).contains(http.statusCode) else { throw AgentConnectionError.http(http.statusCode) }
            guard let json=try JSONSerialization.jsonObject(with:data) as? [String:Any],json["id"] as? String==cloudAgentID,json["model"] as? String=="gpt-6-luna" else { throw AgentConnectionError.invalid }
            guard key==cloudAccessToken.trimmingCharacters(in:.whitespacesAndNewlines) else { return }
            try OpenAIKeyStore.save(key)
            refreshCloudCost(); validatedCloudKey=key; cloudConnected=true; cloudRequestBlocked=false; cloudStatus="NEXT TRADE verified · GPT-6 Luna · key saved on device"
        } catch { cloudStatus=error.localizedDescription }
    }
    func forgetCloudKey() {
        cloudEnabled=false; cloudConnected=false; validatedCloudKey=""; cloudAccessToken=""; clearCloud()
        do { try OpenAIKeyStore.remove(); cloudStatus="OpenAI key removed" }
        catch { cloudStatus="Keychain removal failed; retry" }
    }
    func cloudKeyChanged() {
        cloudConnected=false; validatedCloudKey=""; cloudEnabled=false; clearCloud()
        cloudStatus="Connect & Test after editing key"
    }
    private func refreshCloudCost(now:Date=Date()) {
        let d=UserDefaults.standard
        let day=Int(floor(now.timeIntervalSince1970/86400))
        let reserved=d.integer(forKey:"nexatrade.agent.utcDay")==day ? d.integer(forKey:"nexatrade.agent.reservedCents"):0
        let costs=(d.dictionary(forKey:"nexatrade.agent.usage."+String(day)) ?? [:]).compactMapValues{$0 as? Double}
        cloudSpend=Double(reserved)/100
        cloudEstimatedCost=costs.values.reduce(0,+)
        cloudUsageUnknown=max(0,reserved-costs.count)
    }
    private func recordCloudCost(sessionID:String,usage:[String:Any]?,day:Int) {
        guard let cost=LunaCostEstimate.usd(usage) else { refreshCloudCost(); return }
        let d=UserDefaults.standard
        let key="nexatrade.agent.usage."+String(day)
        var costs=(d.dictionary(forKey:key) ?? [:]).compactMapValues{$0 as? Double}
        costs[sessionID]=cost
        d.set(costs,forKey:key)
        refreshCloudCost()
    }
    private func reserveCloudSession(now:Date) -> Bool {
        let day=Int(floor(now.timeIntervalSince1970/86400))
        let d=UserDefaults.standard
        let oldDay=d.integer(forKey:"nexatrade.agent.utcDay")
        let reserved=oldDay==day ? d.integer(forKey:"nexatrade.agent.reservedCents"):0
        refreshCloudCost(now:now)
        guard reserved<min(12,max(0,cloudDailyCents)) else { cloudStatus="Daily AI allowance exhausted or zero"; return false }
        d.set(day,forKey:"nexatrade.agent.utcDay"); d.set(reserved+1,forKey:"nexatrade.agent.reservedCents")
        refreshCloudCost(now:now)
        return true
    }
    private func cloudJSON(_ req:URLRequest,key:String) async throws -> [String:Any] {
        let (data,response)=try await cloudAPI.data(for:req)
        try Task.checkCancellation()
        guard let http=response as? HTTPURLResponse else { throw AgentConnectionError.invalid }
        let root=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any]
        guard (200..<300).contains(http.statusCode) else {
            let error=root?["error"] as? [String:Any]
            let detail=[error?["param"] as? String ?? "",error?["code"] as? String ?? "",error?["message"] as? String ?? "Request rejected"].filter{!$0.isEmpty}.joined(separator:" · ")
            throw AgentConnectionError.rejected(http.statusCode,String(detail.replacingOccurrences(of:key,with:"[redacted]").prefix(350)))
        }
        guard let root=root else { throw AgentConnectionError.diagnostic("OpenAI returned a non-JSON HTTP response") }
        return root
    }
    private func runCloudSession(input:String,key:String,usageDay:Int) async throws -> ([[String:Any]],String) {
        let schema:[String:Any]=["type":"object","additionalProperties":false,"required":["reviews"],"properties":["reviews":["type":"array","items":["type":"object","additionalProperties":false,"required":["epic","action","reason"],"properties":["epic":["type":"string"],"action":["type":"string","enum":["BUY","SELL","WAIT","HOLD","CLOSE"]],"reason":["type":"string"]]]]]]
        let agent:[String:Any]=["model":"gpt-6-luna","tools":[],"multi_agent":["enabled":false],"reasoning":["effort":"low","summary":NSNull()],"text":["verbosity":"low","format":["type":"json_schema","schema":schema]]]
        let requestTag=UUID().uuidString
        let body:[String:Any]=["agent_id":cloudAgentID,"agent":agent,"environment":["type":"none"],"input":input,"stream":false,"spend_control":["limit":1],"metadata":["nexatrade_request":requestTag]]
        let deadline=Date().addingTimeInterval(27)
        var req=cloudRequest("agents/sessions",key:key,method:"POST")
        req.setValue("application/json",forHTTPHeaderField:"Accept")
        req.timeoutInterval=15
        req.httpBody=try JSONSerialization.data(withJSONObject:body)
        cloudSessionID=""
        cloudStatus="Creating agent session · "+requestTag
        let session=try await cloudJSON(req,key:key)
        guard let id=session["id"] as? String,!id.isEmpty,id.utf8.allSatisfy({($0>=48 && $0<=57)||($0>=65 && $0<=90)||($0>=97 && $0<=122)||$0==95||$0==45}) else { throw AgentConnectionError.diagnostic("Session created without a usable ID") }
        cloudSessionID=id
        var lastState="queued"
        while Date()<deadline {
            try Task.checkCancellation()
            var poll=cloudRequest("agents/sessions/"+id+"/turns",key:key)
            poll.timeoutInterval=6
            let result=try await cloudJSON(poll,key:key)
            guard let turns=result["data"] as? [[String:Any]] else { throw AgentConnectionError.diagnostic("Turn list has no data array") }
            let roots=turns.filter{ $0["subagent_id"]==nil || $0["subagent_id"] is NSNull }
            guard roots.count<=1 else { throw AgentConnectionError.diagnostic("Unexpected multiple root turns") }
            if let turn=roots.first,let state=turn["status"] as? String {
                lastState=state
                cloudStatus="Agent turn · "+state
                if ["failed","cancelled","incomplete","completed"].contains(state) { recordCloudCost(sessionID:id,usage:turn["usage"] as? [String:Any],day:usageDay) }
                if ["failed","cancelled","incomplete"].contains(state) {
                    let detail=turn["error"] as? [String:Any]
                    let message=detail?["message"] as? String ?? state
                    throw AgentConnectionError.diagnostic("Agent turn: "+String(message.replacingOccurrences(of:key,with:"[redacted]").prefix(300)))
                }
                if state=="completed" {
                    guard let turnID=turn["id"] as? String,!turnID.isEmpty,turnID.utf8.allSatisfy({($0>=48 && $0<=57)||($0>=65 && $0<=90)||($0>=97 && $0<=122)||$0==95||$0==45}) else { throw AgentConnectionError.diagnostic("Completed turn missing ID") }
                    var itemsReq=cloudRequest("agents/sessions/"+id+"/turns/"+turnID+"/items",key:key)
                    itemsReq.timeoutInterval=6
                    let items=try await cloudJSON(itemsReq,key:key)
                    guard items["has_more"] as? Bool != true else { throw AgentConnectionError.diagnostic("Unexpected paginated agent output") }
                    guard let reviews=AgentReviewParser.completedReviews(items) else { throw AgentConnectionError.diagnostic("Completed turn has no valid final reviews JSON; inspect session in OpenAI") }
                    return (reviews,id)
                }
            }
            try await Task.sleep(nanoseconds:1_000_000_000)
        }
        throw AgentConnectionError.diagnostic("Decision deadline exceeded · last turn status: "+lastState+" · no new trade")
    }
    func clearCloud() {
        cloudRequestID=UUID(); cloudTask?.cancel(); cloudTask=nil; cloudVotes.removeAll(); cloudReviews.removeAll()
        if !cloudEnabled { cloudStatus="Off · no new API usage" } else if !cloudRequestBlocked { cloudStatus="Waiting for review" }
    }
    private func cloudCommand(_ q: Quote, position: Position?) -> String? {
        guard cloudEnabled,let command=cloudVotes[q.epic],command.valid(q:q,position:position,now:Date()) else { return nil }
        return command.action
    }
    private func cloudEntry(_ q: Quote,risk: SpreadRisk) {
        guard cloudEnabled,armed,ledger.positions.count<maxPositions,ledger.position(for:q.epic)==nil else { return }
        guard let command=cloudCommand(q,position:nil) else { agentDecisions[q.epic]="OpenAI: waiting for fresh command"; requestCloudReview(); return }
        guard command=="BUY" || command=="SELL" else { agentDecisions[q.epic]="OpenAI: WAIT"; return }
        let long=command=="BUY"
        let plan=ledger.plan(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:risk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,decisionAgents:true)
        guard let p=plan.position else { agentDecisions[q.epic]="Risk gate: "+plan.reason; return }
        ledger.store(p)
        cloudVotes.removeValue(forKey:q.epic)
        save(); agentDecisions[q.epic]="OpenAI: "+command+" executed"; decision=agentDecisions[q.epic] ?? ""; log(q.epic+" · "+decision)
    }
    func requestCloudReview(manual:Bool=false) {
        guard cloudEnabled,!cloudRequestBlocked,cloudTask==nil,Date().timeIntervalSince(lastCloudRequest)>=60 else { return }
        let key=cloudAccessToken.trimmingCharacters(in:.whitespacesAndNewlines)
        guard cloudConnected,!key.isEmpty,key==validatedCloudKey else { cloudStatus="Connect & Test OpenAI first"; return }
        let now=Date()
        if armed && scannerEnabled && ledger.positions.isEmpty && (!cloudScanCompleted || now<cloudBatchReadyAt) { cloudStatus="Waiting for initial multi-market scan"; return }
        var fingerprints:[String:CloudMarketFingerprint]=[:]
        var rows:[[String:Any]]=[]
        var snapshots:[String:(Double,Double,UUID?)]=[:]
        let open=ledger.positions.map{$0.epic}
        let candidates=rankedMarkets.map{$0.market.epic}+cloudScoutMarkets.map{$0.epic}
        var seen=Set<String>()
        let reviewEpics=(armed || manual) ? open+candidates+Array(trackedEpics).sorted() : open
        for epic in reviewEpics where rows.count<6 {
            guard seen.insert(epic).inserted,let q=liveQuotes[epic],q.valid(at:now) else { continue }
            let bars=epic==selected?.epic ? candles : (secondaryBars[epic] ?? [])
            let seconds:Double=resolution=="MINUTE_5" ? 300 : resolution=="MINUTE_15" ? 900 : 60
            let completed=Array(bars.filter{$0.time.timeIntervalSince1970+seconds<=now.timeIntervalSince1970}.suffix(20))
            guard completed.count>=10,let newest=completed.last,now.timeIntervalSince(newest.time)<seconds*3 else { continue }
            let closes=completed.map{$0.close}
            let range=completed.suffix(10).reduce(0.0){$0+max(0,$1.high-$1.low)}/10
            guard range.isFinite,range>0 else { continue }
            let p=ledger.position(for:epic)
            let tradable=epic==selected?.epic ? marketTradeable && now.timeIntervalSince(statusChecked)<30 : secondaryStatus[epic]?.0==true && now.timeIntervalSince(secondaryStatus[epic]?.1 ?? .distantPast)<30
            guard tradable else { continue }
            if p==nil {
                guard ledger.positions.count<maxPositions,q.ask-q.bid<range else { continue }
                let samples=epic==selected?.epic ? spreadSamples : (secondarySpreads[epic] ?? [])
                guard samples.count>=6 else { continue }
                let risk=SpreadRisk(typicalSpread:SpreadRisk.median(samples.dropLast().map{$0.1}),recentRange:range)
                guard !risk.isSpike(q) else { continue }
                let history=ledger.trades.filter{$0.position.epic==epic}
                let wait=adaptiveCooldown ? ReentryPolicy.delay(spread:q.ask-q.bid,candleRange:range,spike:risk.isSpike(q),consecutiveLosses:history.prefix(while:{$0.pnl<0}).count,lastWasLoss:(history.first?.pnl ?? 0)<0):cooldownSeconds
                if let last=history.first,now.timeIntervalSince(last.time)<Double(wait) { continue }
                // Check both directions without selecting one. Never pay for an entry
                // that the existing native execution/risk policy would reject.
                let feasible=[true,false].contains { side in
                    ledger.plan(q,long:side,targetPct:targetPercent/100,stopPct:stopPercent/100,cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:risk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,decisionAgents:true,now:now).position != nil
                }
                guard feasible else { continue }
            }
            let bias=rankedMarkets.first(where:{$0.market.epic==epic}).map{$0.rank.long ? "BUY":"SELL"} ?? "WAIT"
            let momentum=q.mid-closes[max(0,closes.count-3)]
            fingerprints[epic]=CloudMarketFingerprint(midpoint:q.mid,spread:q.ask-q.bid,range:range,positionID:p?.id,pnl:p.map{$0.pnl($0.exitPrice(q))} ?? 0,peak:p?.peakProfit ?? 0,bias:bias,momentum:momentum)
            let row:[String:Any]=["epic":epic,"bid":q.bid,"ask":q.ask,"quote_epoch":q.time.timeIntervalSince1970,"range":range,"closes":closes,"local_bias":bias,"position":p.map{$0.long ? "BUY":"SELL"} ?? "NONE","pnl":p.map{$0.pnl($0.exitPrice(q))} ?? 0,"planned_loss":p.map{max(0,-$0.pnl($0.stop))} ?? 0,"entry":p?.entry ?? 0,"stop":p?.stop ?? 0,"size":p?.size ?? 0,"peak":p?.peakProfit ?? 0,"held_seconds":p.map{max(0,now.timeIntervalSince($0.opened))} ?? 0,"mid_ticks":Array((agentTicks[epic] ?? []).suffix(6).map{$0.mid})]
            rows.append(row)
            snapshots[epic]=(q.mid,range,p?.id)
        }
        cloudBatchSize=rows.count
        guard !rows.isEmpty else { cloudStatus="No executable fresh opportunities · no AI charge"; return }
        // A manual request can deliberately recheck; automatic requests need a
        // new candidate, material move, changed spread or position state.
        let changed=fingerprints.contains { epic,fingerprint in
            guard let previous=cloudFingerprints[epic] else { return true }
            return fingerprint.differs(from:previous)
        }
        guard manual || changed else { cloudSkipped+=1; cloudStatus="Unchanged market conditions · AI request skipped"; lastCloudRequest=now; return }
        guard let data=try? JSONSerialization.data(withJSONObject:["markets":rows]),let input=String(data:data,encoding:.utf8) else { return }
        guard reserveCloudSession(now:now) else { return }
        for (epic,fingerprint) in fingerprints { cloudFingerprints[epic]=fingerprint }
        lastCloudRequest=now
        let g=generation
        let requestID=UUID(); cloudRequestID=requestID
        cloudStatus="Reviewing "+String(rows.count)+" instruments"
        cloudTask=Task { [weak self] in
            guard let self=self else { return }
            defer { if self.generation==g && self.cloudRequestID==requestID { self.cloudTask=nil } }
            do {
                let (reviews,sessionID)=try await self.runCloudSession(input:input,key:key,usageDay:Int(floor(now.timeIntervalSince1970/86400)))
                guard !Task.isCancelled,self.generation==g,self.cloudRequestID==requestID,self.cloudEnabled else { return }
                self.cloudSessionID=sessionID
                guard Date().timeIntervalSince(now)<30 else { throw AgentConnectionError.expired }
                guard reviews.count==snapshots.count else { throw AgentConnectionError.diagnostic("Agent returned "+String(reviews.count)+" decisions for "+String(snapshots.count)+" instruments") }
                var votes:[String:CloudTradeCommand]=[:]
                var summaries:[String:String]=[:]
                for review in reviews {
                    guard let epic=review["epic"] as? String,let snapshot=snapshots[epic],
                          let action=review["action"] as? String,["BUY","SELL","WAIT","HOLD","CLOSE"].contains(action),
                          let reason=review["reason"] as? String,votes[epic]==nil else { continue }
                    votes[epic]=CloudTradeCommand(action:action,epic:epic,positionID:snapshot.2,observedAt:now,midpoint:snapshot.0,range:snapshot.1)
                    summaries[epic]=action+" · "+String(reason.prefix(160))
                }
                guard votes.count==snapshots.count else { throw AgentConnectionError.diagnostic("Agent output contains missing, duplicate or unknown instrument decisions") }
                self.cloudVotes=votes; self.cloudReviews=summaries
                self.cloudStatus="OpenAI commands received · "+String(votes.count)+" markets"
            } catch {
                guard !Task.isCancelled,self.generation==g,self.cloudRequestID==requestID else { return }
                self.cloudVotes.removeAll()
                if case AgentConnectionError.rejected(let code,_) = error, [400,401,403,404,422,429].contains(code) {
                    self.cloudRequestBlocked=true
                    self.cloudStatus=error.localizedDescription+" · requests paused; Connect & Test to retry"
                } else { self.cloudRequestBlocked=true; self.cloudStatus=error.localizedDescription+" · requests paused; Connect & Test to retry" }
            }
        }
    }
    func log(_ value: String) {
        notes.insert(Date().formatted(date: .omitted, time: .standard) + "  " + value, at: 0)
        if notes.count > 100 { notes.removeLast() }
    }
    func save() {
        if let data = try? JSONEncoder().encode(ledger) { UserDefaults.standard.set(data, forKey: smallAccount ? "nexatrade.paper.100" : "nexatrade.paper.v1") }
    }
    var startingBalance: Double { smallAccount ? 100 : 10000 }
    var accountPreset: AccountRiskPreset { AccountRiskPreset(startingBalance:startingBalance,currentBalance:ledger.balance) }
    var effectiveExposure: Double { useAccountPreset ? min(exposureCap,accountPreset.exposure) : exposureCap }
    var plannedLossCap: Double { useAccountPreset ? accountPreset.plannedLoss : max(0,ledger.balance*0.01) }
    var profitActivation: Double {
        if quickExitMode && smartLockEnabled { return Position.minimumQuickProfit }
        return useAccountPreset ? accountPreset.activation : Position.minimumQuickProfit
    }
    func switchPaperAccount(_ small: Bool) {
        guard !armed, ledger.position==nil, small != smallAccount else { return }
        save()
        let key=small ? "nexatrade.paper.100" : "nexatrade.paper.v1"
        if let data=UserDefaults.standard.data(forKey:key),
           let stored=try? JSONDecoder().decode(PaperLedger.self,from:data) { ledger=stored }
        else { ledger=PaperLedger(balance:small ? 100 : 10000) }
        smallAccount=small
        UserDefaults.standard.set(small,forKey:"nexatrade.paper.small")
        exposureCap=small ? 50 : 100
        useAccountPreset=true
        decision="Paper account switched"
        if let p=ledger.position, authenticated { Task { await choose(Market(epic:p.epic,name:p.epic)) } }
    }
    func toggleBot() {
        if armed {
            armed=false; scanTask?.cancel(); scanTask=nil
            scanStatus="Scanner paused"; decision="Paused — managing any open position"; return
        }
        guard authenticated else { decision="Connect Capital.com demo first"; return }
        agentEnabled=true; decisionAgentsEnabled=true; responsiveEntries=false; quickExitMode=true; smartLockEnabled=true
        protectProfit=true; timeExitEnabled=false; scannerEnabled=true; adaptiveCooldown=true
        armed=true; decision="Bot active — scanning for suitable paper entry"
        log("One-tap Smart Profit Lock preset enabled")
        startScanner()
    }
    private func request(_ path: String, query: [URLQueryItem] = [], body: [String:Any]? = nil) async throws -> ([String:Any],HTTPURLResponse) {
        guard var components = URLComponents(string: base + path) else { throw APIError.invalid }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw APIError.invalid }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if path == "session" {
            req.setValue(pendingCredentials?.key ?? apiKey, forHTTPHeaderField: "X-CAP-API-KEY")
        } else {
            req.setValue(cst, forHTTPHeaderField: "CST")
            req.setValue(security, forHTTPHeaderField: "X-SECURITY-TOKEN")
        }
        if let body = body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data,response) = try await api.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalid }
        guard (200..<300).contains(http.statusCode) else {
            let raw = ((try? JSONSerialization.jsonObject(with:data)) as? [String:Any])?["errorCode"] as? String ?? "Request rejected"
            let safe = raw.filter { $0.isLetter || $0.isNumber || ".-_ ".contains($0) }
            throw APIError.http(http.statusCode,String(safe.prefix(100)))
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String:Any] else { throw APIError.invalid }
        return (json,http)
    }
    var canConnect: Bool {
        !connecting && ((!identifier.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && !apiKey.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && !password.isEmpty) || (hasSavedAccount && apiKey.isEmpty && password.isEmpty))
    }
    func restoreAccount() async {
        guard !restoredAccount else { return }
        restoredAccount=true
        do {
            if let saved=try DemoCredentialStore.load() {
                hasSavedAccount=true
                rememberAccount=true
                identifier=saved.identifier
                credentialStatus="Saved in iOS Keychain"
                autoConnect=UserDefaults.standard.bool(forKey:autoConnectPreference)
                if autoConnect { await connect() }
            }
        } catch {
            credentialStatus="Keychain unavailable — enter credentials manually"
        }
    }
    func setRemember(_ enabled: Bool) {
        rememberAccount=enabled
        if enabled {
            credentialStatus=hasSavedAccount ? "Saved in iOS Keychain" : "Will save after successful demo login"
        } else { forgetAccount() }
    }
    func setAutoConnect(_ enabled: Bool) {
        autoConnect=enabled && rememberAccount
        UserDefaults.standard.set(autoConnect,forKey:autoConnectPreference)
    }
    func forgetAccount() {
        disconnect()
        setAutoConnect(false)
        rememberAccount=false
        identifier=""; apiKey=""; password=""
        do {
            try DemoCredentialStore.remove()
            hasSavedAccount=false
            credentialStatus="Saved credentials removed"
        } catch {
            hasSavedAccount=false
            credentialStatus="Could not delete Keychain item — retry Forget saved account"
        }
    }
    func connect() async {
        guard !connecting else { return }
        let typed = !apiKey.isEmpty || !password.isEmpty
        let credentials: DemoCredentials
        if typed {
            credentials=DemoCredentials(identifier:identifier.trimmingCharacters(in:.whitespacesAndNewlines),key:apiKey.trimmingCharacters(in:.whitespacesAndNewlines),password:password)
        } else {
            do {
                guard let saved=try DemoCredentialStore.load(), rememberAccount else { status="Enter demo credentials"; return }
                credentials=saved
            } catch { status="Saved credentials unavailable"; return }
        }
        guard !credentials.identifier.isEmpty,!credentials.key.isEmpty,!credentials.password.isEmpty else { status="Enter all three demo credential fields"; return }
        disconnect()
        let attempt=UUID(); loginAttempt=attempt; connecting=true
        pendingCredentials=credentials
        status="Connecting to Capital.com demo"
        defer {
            if loginAttempt==attempt { connecting=false; pendingCredentials=nil }
        }
        do {
            let (_,http) = try await request("session", body:["identifier":credentials.identifier,"password":credentials.password,"encryptedPassword":false])
            guard loginAttempt==attempt else { return }
            guard let a=http.value(forHTTPHeaderField:"CST"),let b=http.value(forHTTPHeaderField:"X-SECURITY-TOKEN") else { throw APIError.invalid }
            cst=a; security=b; authenticated=true; identifier=credentials.identifier
            if rememberAccount {
                do {
                    try DemoCredentialStore.save(credentials)
                    hasSavedAccount=true
                    credentialStatus="Saved in iOS Keychain"
                } catch { credentialStatus="Keychain save failed — credentials not confirmed saved" }
            }
            password=""; apiKey=""
            status="Demo authenticated"; log(status)
            if let p=ledger.position { await choose(Market(epic:p.epic,name:p.epic)) }
            else if let m=selected { await choose(m) }
            else { await findMarkets() }
        } catch {
            guard loginAttempt==attempt else { return }
            status=error.localizedDescription; log(status)
        }
    }
    func findMarkets() async {
        guard authenticated else { return }
        do {
            let (json,_) = try await request("markets",query:[URLQueryItem(name:"searchTerm",value:search)])
            markets = (json["markets"] as? [[String:Any]] ?? []).compactMap { m in
                guard let epic=m["epic"] as? String else { return nil }
                return Market(epic:epic,name:m["instrumentName"] as? String ?? epic)
            }
            log("Market search: \(markets.count) results")
        } catch { log(error.localizedDescription) }
    }
    func stopStream() {
        generation=UUID(); clearCloud(); cloudScanCompleted=false; cloudBatchReadyAt = .distantFuture; cloudScoutMarkets=[]; reconnectTask?.cancel(); reconnectTask=nil; scanTask?.cancel(); scanTask=nil; reader?.cancel(); pinger?.cancel(); watchdog?.cancel(); socket?.cancel(with:.goingAway,reason:nil)
        socket=nil; reader=nil; pinger=nil; watchdog=nil; quote=nil; lastTick=nil; lastQuote=nil; spreadSamples.removeAll(); liveQuotes.removeAll(); trackedEpics.removeAll(); secondaryBars.removeAll(); secondarySpreads.removeAll(); secondaryStatus.removeAll(); secondaryChecking.removeAll(); secondarySignals.removeAll(); secondarySignalTimes.removeAll(); agentTicks.removeAll(); agentDecisions.removeAll()
        if ledger.position != nil { exitStatus="Waiting for fresh broker quote" }
        marketTradeable=false; statusChecked = .distantPast; checkingStatus=false
    }
    func disconnect() {
        loginAttempt=UUID(); connecting=false; pendingCredentials=nil
        armed=false; endBackgroundGrace(); stopStream(); authenticated=false; cst=""; security=""; status="Disconnected"; suspended=false
        discoveredMarkets=[]; discoveryAt = .distantPast; rankedMarkets=[]; scanChecked=0; scanEligible=0; scanStatus="Disconnected"
    }
    func date(_ s: String) -> Date? {
        let f=ISO8601DateFormatter()
        let value=s.hasSuffix("Z") || s.contains("+") ? s : s+"Z"
        f.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        if let d=f.date(from:value) { return d }
        f.formatOptions=[.withInternetDateTime]
        return f.date(from:value)
    }
    func loadHistory() async {
        guard let m=selected else { return }
        let g=generation
        do {
            let (json,_) = try await request("prices/"+m.epic,query:[.init(name:"resolution",value:resolution),.init(name:"max",value:"100")])
            let result=(json["prices"] as? [[String:Any]] ?? []).compactMap { p -> Candle? in
                guard let t=p["snapshotTimeUTC"] as? String, let d=date(t),
                    let o=(p["openPrice"] as? [String:Any])?["bid"] as? Double,
                    let h=(p["highPrice"] as? [String:Any])?["bid"] as? Double,
                    let l=(p["lowPrice"] as? [String:Any])?["bid"] as? Double,
                    let c=(p["closePrice"] as? [String:Any])?["bid"] as? Double else { return nil }
                return Candle(time:d,open:o,high:h,low:l,close:c)
            }.sorted { $0.time < $1.time }
            if generation==g { candles=result; log("Loaded \(result.count) broker candles") }
        } catch { log(error.localizedDescription) }
    }
    func checkMarket(_ m: Market, generation g: UUID) async {
        guard !checkingStatus else { return }
        checkingStatus=true
        defer { if generation==g { checkingStatus=false } }
        do {
            let (json,_) = try await request("markets/"+m.epic)
            guard generation==g else { return }
            let snapshot=json["snapshot"] as? [String:Any]
            marketTradeable = snapshot?["marketStatus"] as? String == "TRADEABLE"
            statusChecked=Date()
        } catch { if generation==g { statusChecked = .distantPast; log("Entry status check failed: "+error.localizedDescription) } }
    }
    func choose(_ m: Market, keepArmed: Bool? = nil) async {
        guard authenticated, !suspended else { return }
        let desired=keepArmed ?? armed
        // Reconnecting or changing charts preserves the user's in-memory run intent.
        stopStream(); selected=m; selectedAt=Date(); candles=[]; lastAgentCandle=nil; agentSignal=nil; agentReport="Loading market history"; status="Loading broker market"; armed=desired
        let g=generation
        await loadHistory()
        guard generation==g else { return }
        await checkMarket(m,generation:g)
        guard generation==g else { return }
        let ws=api.webSocketTask(with:URL(string:"wss://api-streaming-capital.backend-capital.com/connect")!)
        socket=ws; ws.resume()
        do {
            trackedEpics=Set([m.epic]+ledger.positions.map{$0.epic})
            try await send(ws,destination:"marketData.subscribe",payload:["epics":Array(trackedEpics).sorted()])
            guard generation==g else { return }
            status="Waiting for live quotes"
            if armed { startScanner() }
            reader=Task { [weak self] in
                guard let self=self else { return }
                do {
                    while !Task.isCancelled {
                        let msg=try await ws.receive()
                        guard self.generation==g else { return }
                        switch msg {
                        case .string(let s): self.handle(Data(s.utf8))
                        case .data(let d): self.handle(d)
                        @unknown default: break
                        }
                    }
                } catch {
                    if self.generation==g { self.status="Stream lost — retrying"; self.log(self.status); self.scheduleReconnect() }
                }
            }
            pinger=Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                    guard !Task.isCancelled, let self=self, self.generation==g else { return }
                    do { try await self.send(ws,destination:"ping",payload:nil) }
                    catch { if self.generation==g { self.status="Stream lost — retrying"; self.scheduleReconnect() }; return }
                }
            }
            watchdog=Task { [weak self] in
                let started=Date()
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    guard !Task.isCancelled, let self=self, self.generation==g else { return }
                    let now=Date()
                    let open=self.ledger.positions
                    let staleOpen=open.contains { p in
                        let knownClosed = p.epic==self.selected?.epic ? (!self.marketTradeable && self.statusChecked != .distantPast && now.timeIntervalSince(self.statusChecked)<30) : (self.secondaryStatus[p.epic]?.0==false && now.timeIntervalSince(self.secondaryStatus[p.epic]?.1 ?? .distantPast)<30)
                        return !knownClosed && now.timeIntervalSince(self.liveQuotes[p.epic]?.time ?? started)>30
                    }
                    let staleSelected=now.timeIntervalSince(self.lastTick ?? started)>30
                    if staleOpen || (open.isEmpty && staleSelected) {
                        if self.armed && self.scannerEnabled && open.isEmpty && self.liveQuotes.values.contains(where:{$0.valid(at:now)}) {
                            self.status="Chart quote unavailable — scanning other live markets"
                            continue
                        }
                        self.exitStatus="No fresh quote — reconnecting; execution waiting"
                        self.decision="Feed interrupted — run intent retained; waiting for fresh quotes"
                        self.log("Quote stream stale; reconnecting")
                        Task { [weak self] in
                            guard let self=self, self.generation==g else { return }
                            await self.choose(m)
                        }
                        return
                    }
                }
            }
        } catch { if generation==g { stopStream(); status=error.localizedDescription; scheduleReconnect() } }
    }
    private func send(_ ws: URLSessionWebSocketTask,destination:String,payload:[String:Any]?) async throws {
        var m:[String:Any]=["destination":destination,"correlationId":UUID().uuidString,"cst":cst,"securityToken":security]
        if let p=payload { m["payload"]=p }
        let data=try JSONSerialization.data(withJSONObject:m)
        try await ws.send(.string(String(decoding:data,as:UTF8.self)))
    }
    private func handle(_ data: Data) {
        guard let json=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] else { return }
        if json["status"] as? String == "ERROR" { status="Broker stream error — reconnecting"; stopStream(); scheduleReconnect(); return }
        guard json["destination"] as? String == "quote", let p=json["payload"] as? [String:Any],
              let epic=p["epic"] as? String, trackedEpics.contains(epic), let b=p["bid"] as? Double,
              let a=p["ofr"] as? Double, let timestamp=p["timestamp"] as? Double else { return }
        let q=Quote(epic:epic,bid:b,ask:a,time:Date(timeIntervalSince1970:timestamp/1000))
        guard q.valid(at:Date()), liveQuotes[epic].map({q.time >= $0.time}) ?? true else { return }
        if let prior=liveQuotes[epic], prior.time==q.time, prior.bid==q.bid, prior.ask==q.ask { return }
        liveQuotes[epic]=q
        if cloudEnabled && (armed || !ledger.positions.isEmpty) { requestCloudReview() }
        var ticks=agentTicks[epic] ?? []
        if ticks.last.map({$0.mid != q.mid}) ?? true { ticks.append(q) }
        ticks.removeAll{q.time.timeIntervalSince($0.time)>15}
        agentTicks[epic]=Array(ticks.suffix(30))
        if epic != selected?.epic { handleSecondary(q); return }
        if let previous=lastQuote, previous.time==q.time, previous.bid==q.bid, previous.ask==q.ask { return }
        lastTick=q.time; lastQuote=q; quote=q; status="Live quotes • Capital.com"
        spreadSamples.removeAll{q.time.timeIntervalSince($0.0)>120}
        spreadSamples.append((q.time,q.ask-q.bid))
        if spreadSamples.count>120 { spreadSamples.removeFirst(spreadSamples.count-120) }
        if Date().timeIntervalSince(statusChecked)>15, let m=selected, !checkingStatus {
            let g=generation; Task { await checkMarket(m,generation:g) }
        }
        if let p=ledger.position(for:q.epic) {
            // Require confirmed tradability before simulated execution.
            if !marketTradeable || Date().timeIntervalSince(statusChecked)>=30 {
                exitStatus="Broker reports market not tradable — exit waiting"
            } else {
                let timed=ExitPolicy.timeLimitReached(enabled:timeExitEnabled,opened:p.opened,minutes:maximumHoldMinutes)
                let oldStop=p.stop
                let oldPeak=p.peakProfit
                let command=cloudCommand(q,position:p)
                let exit=command==nil && decisionAgentsEnabled && DecisionAgents.earlyExit(position:p,quotes:agentTicks[q.epic] ?? [],range:spreadRisk.recentRange,now:Date())
                if let t=ledger.evaluate(q,timeLimit:timed,agentExit:exit,cloudExit:command=="CLOSE",cloudHold:command=="HOLD") {
                    cloudVotes.removeValue(forKey:q.epic)
                    save(); exitStatus="Closed: "+t.reason; log(t.reason+" • "+t.pnl.formatted(.currency(code:"USD"))); return
                }
                if ledger.position(for:q.epic)?.stop != oldStop || ledger.position(for:q.epic)?.peakProfit != oldPeak { save() }
                if let peak=ledger.position(for:q.epic)?.peakProfit { exitStatus="Smart lock armed · peak "+peak.formatted(.currency(code:"USD")) }
                else { exitStatus="Monitoring "+(p.long ? "BID":"ASK")+(p.quickExit == true ? " • waiting for minimum profit touch":" • target or stop not reached")+(timeExitEnabled ? " • timer on":" • no time limit") }
            }
        }
        let seconds: Double = resolution=="MINUTE_5" ? 300 : resolution=="MINUTE_15" ? 900 : 60
        let bucket=Date(timeIntervalSince1970:floor(q.time.timeIntervalSince1970/seconds)*seconds)
        if let last=candles.last, last.time==bucket {
            candles[candles.count-1].high=max(last.high,b)
            candles[candles.count-1].low=min(last.low,b)
            candles[candles.count-1].close=b
        } else if candles.last.map({$0.time<bucket}) ?? true {
            candles.append(Candle(time:bucket,open:b,high:b,low:b,close:b))
            if candles.count>120 { candles.removeFirst() }
        }
        guard armed else { decision="Paused — no new entries"; return }
        guard ledger.positions.count<maxPositions, ledger.position(for:q.epic)==nil else { decision="Managing open positions"; return }
        // The timed ranker runs independently of quotes; it never switches an open position.
        guard marketTradeable, Date().timeIntervalSince(statusChecked)<30 else { decision="Waiting for tradable market confirmation"; return }
        guard spreadSamples.count>=6 else { decision="Learning current instrument spread"; return }
        guard candles.count>=21 else { decision="Waiting for 20 completed candles"; return }
        if let last=ledger.trades.first(where:{$0.position.epic==q.epic})?.time {
            let wait=effectiveCooldown
            let remaining=max(0,Double(wait)-Date().timeIntervalSince(last))
            if remaining>0 { decision="Re-entry cooldown · "+String(Int(ceil(remaining)))+"s remaining"; return }
        }
        if cloudEnabled { cloudEntry(q,risk:spreadRisk); return }
        let completed=Array(candles.dropLast())
        let closed=completed.suffix(20).map { $0.close }
        let fast=closed.suffix(5).reduce(0,+)/5
        let slow=closed.reduce(0,+)/20
        guard slow>0 else { decision="Invalid candle history"; return }
        let long: Bool
        let recentMove=q.bid-(closed.dropLast(2).last ?? q.bid)
        let fallback=abs(recentMove)>max((q.ask-q.bid)*0.25,q.mid*0.00005) ? (recentMove>0) : nil
        var usedResponsive=false
        if agentEnabled {
            if lastAgentCandle != completed.last?.time {
                lastAgentCandle=completed.last?.time
                agentSignal=LocalMarketAgent.analyze(completed.map{$0.close})
            }
            guard let signal=agentSignal else { agentReport="Need at least 40 usable completed candles"; decision="Agent waiting for training history"; return }
            agentReport=String(format:"Up score %.1f%% · %d training samples · trend %.2f · momentum %.2f",signal.probabilityUp*100,signal.samples,signal.trend,signal.momentum)
            if decisionAgentsEnabled {
                guard let agreed=DecisionAgents.direction(closes:completed.map{$0.close},q:q,range:spreadRisk.recentRange,model:signal) else { decision="Agents disagree — WAIT"; agentDecisions[q.epic]=decision; return }
                long=agreed
            } else if let direction=signal.direction { long=direction }
            else if responsiveEntries, let direction=fallback { long=direction; usedResponsive=true }
            else { decision="Agent uncertain — waiting for measurable momentum"; return }
        } else {
            let momentum=(closed.last ?? slow)-(closed.dropLast(3).last ?? slow)
            if abs(fast-slow)/slow>0.0005 && (fast>slow ? momentum>0:momentum<0) {
                long=fast>slow
            } else if responsiveEntries, let direction=fallback {
                long=direction; usedResponsive=true
            } else { decision="Waiting for trend or measurable momentum"; return }
            agentReport=usedResponsive ? "Responsive paper momentum" : "Classic strategy selected"
        }
        let plan=ledger.plan(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:spreadRisk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,decisionAgents:decisionAgentsEnabled)
        guard let proposed=plan.position else { decision=plan.reason; agentDecisions[q.epic]=decision; return }
        let recent=Array(completed.suffix(10))
        let avgRange=recent.reduce(0.0){$0+max(0,$1.high-$1.low)}/Double(recent.count)
        guard avgRange>0 else { decision="No measurable market volatility"; return }
        if quickExitMode {
            // Require enough recent price movement to plausibly clear the spread.
            guard q.ask-q.bid < avgRange else { decision="Quick mode: spread exceeds typical recent candle range"; return }
            guard abs(proposed.effectiveTarget-proposed.entry)+(q.ask-q.bid)<=avgRange*2+1e-9 else { decision="Profit target too far for recent movement"; return }
        } else if agentEnabled || usedResponsive {
            let horizon=timeExitEnabled ? Double(maximumHoldMinutes)*60/seconds : 5.0
            let movementBudget=avgRange*max(1,min(12,horizon))
            let requiredMove=abs(proposed.target-proposed.entry)+(q.ask-q.bid)
            guard requiredMove<=movementBudget else {
                decision=String(format:"Target + spread %.4f exceeds recent movement budget %.4f",requiredMove,movementBudget)
                return
            }
        } else {
            guard q.ask-q.bid<avgRange*0.5 else { decision="Spread too wide for recent volatility"; return }
        }
        if ledger.open(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:spreadRisk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,decisionAgents:decisionAgentsEnabled) {
            save()
            decision=long ? "BUY position opened" : "SELL position opened"
            agentDecisions[q.epic]=decision
            log("Paper "+(long ? "BUY":"SELL")+(usedResponsive ? " · responsive momentum" : agentEnabled ? " · local ML agent":" · classic strategy"))
            log("Estimated initial spread cost "+plan.spreadCost.formatted(.currency(code:"USD")))
        } else { decision="Quote or position changed before entry" }
    }
    // Explicit user-initiated paper test: bypasses direction and volatility signals,
    // not quote freshness, broker tradability, position, spread or sizing checks.
    func testEntry(long: Bool) {
        guard authenticated, let q=quote, q.valid(at:Date()), marketTradeable,
              Date().timeIntervalSince(statusChecked)<30 else {
            decision="Test entry blocked — waiting for fresh tradable quote"; log(decision); return
        }
        let result=ledger.plan(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,
            cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:spreadRisk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,decisionAgents:decisionAgentsEnabled)
        guard result.position != nil else { decision=result.reason; log(decision); return }
        guard ledger.open(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,
            cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:spreadRisk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,decisionAgents:decisionAgentsEnabled) else {
            decision="Test entry blocked — quote or position changed"; log(decision); return
        }
        armed=false
        save()
        decision="Manual paper test opened — automatic exits active"
        log(decision+" · "+(long ? "BUY":"SELL"))
        log("Initial spread cost "+result.spreadCost.formatted(.currency(code:"USD")))
    }
    var spreadRisk: SpreadRisk {
        // Only completed candles, and samples for the currently subscribed market.
        let recent=Array(candles.dropLast().suffix(10))
        let avg=recent.isEmpty ? 0 : recent.reduce(0.0){$0+max(0,$1.high-$1.low)}/Double(recent.count)
        let previous=spreadSamples.dropLast().map{$0.1}
        return SpreadRisk(typicalSpread:previous.count>=5 ? SpreadRisk.median(previous):nil,recentRange:avg)
    }
    var effectiveCooldown: Int {
        guard adaptiveCooldown else { return cooldownSeconds }
        guard let q=quote, q.valid(at:Date()) else { return 120 }
        let risk=spreadRisk
        let history=ledger.trades.filter{$0.position.epic==q.epic}
        let losses=history.prefix(while:{$0.pnl<0}).count
        return ReentryPolicy.delay(spread:q.ask-q.bid,candleRange:risk.recentRange,spike:risk.isSpike(q),consecutiveLosses:losses,lastWasLoss:(history.first?.pnl ?? 0)<0)
    }
    var spreadSummary: String {
        guard let q=quote, q.valid(at:Date()) else { return "Waiting for fresh BID/ASK" }
        let risk=spreadRisk
        let minimum=risk.minimumDistance(q)/q.bid*100
        return String(format:"Spread %.6f%% · stop must exceed %.6f%%", (q.ask-q.bid)/q.mid*100,minimum)
    }
    var entryPreview: String {
        guard let q=quote, q.valid(at:Date()), ledger.positions.count<maxPositions else { return "No fresh quote or all slots occupied" }
        let plan=ledger.plan(q,long:true,targetPct:targetPercent/100,stopPct:stopPercent/100,
            cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:spreadRisk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,decisionAgents:decisionAgentsEnabled)
        guard let p=plan.position else { return plan.reason }
        let spreadText=plan.spreadCost.formatted(.currency(code:"USD"))
        let lossText=abs(p.pnl(p.stop)).formatted(.currency(code:"USD"))
        let bufferText=abs(p.exitPrice(q)-p.stop).formatted(.number.precision(.fractionLength(2...8)))
        let activationText=p.profitActivation.formatted(.currency(code:"USD"))
        let moveText=abs(p.effectiveTarget-p.entry).formatted(.number.precision(.fractionLength(6)))
        return ["Indicative BUY · spread "+spreadText,
                "planned stop loss "+lossText,
                "stop buffer "+bufferText,
                "activation "+activationText,
                "target move "+moveText].joined(separator:" · ")
    }
    private func refreshSecondary(_ epic: String) async {
        let g=generation
        guard !secondaryChecking.contains(epic) else { return }
        secondaryChecking.insert(epic)
        defer { if generation==g { secondaryChecking.remove(epic) } }
        do {
            let (detail,_)=try await request("markets/"+epic)
            guard generation==g, trackedEpics.contains(epic) else { return }
            let snap=detail["snapshot"] as? [String:Any]
            secondaryStatus[epic]=(snap?["marketStatus"] as? String == "TRADEABLE",Date())
        } catch {
            if generation==g { secondaryStatus[epic]=(false,Date()) }
        }
    }
    private func handleSecondary(_ q: Quote) {
        let epic=q.epic
        let now=Date()
        if now.timeIntervalSince(secondaryStatus[epic]?.1 ?? .distantPast)>15 {
            Task { await refreshSecondary(epic) }
        }
        var spreads=secondarySpreads[epic] ?? []
        spreads.removeAll{q.time.timeIntervalSince($0.0)>120}
        spreads.append((q.time,q.ask-q.bid))
        if spreads.count>120 { spreads.removeFirst(spreads.count-120) }
        secondarySpreads[epic]=spreads
        var bars=secondaryBars[epic] ?? []
        let seconds:Double=resolution=="MINUTE_5" ? 300 : resolution=="MINUTE_15" ? 900 : 60
        let bucket=Date(timeIntervalSince1970:floor(q.time.timeIntervalSince1970/seconds)*seconds)
        if let last=bars.last, last.time==bucket {
            bars[bars.count-1].high=max(last.high,q.bid)
            bars[bars.count-1].low=min(last.low,q.bid)
            bars[bars.count-1].close=q.bid
        } else if bars.last.map({$0.time<bucket}) ?? true {
            bars.append(Candle(time:bucket,open:q.bid,high:q.bid,low:q.bid,close:q.bid))
            if bars.count>120 { bars.removeFirst() }
        }
        secondaryBars[epic]=bars
        if let p=ledger.position(for:epic) {
            guard secondaryStatus[epic]?.0==true, now.timeIntervalSince(secondaryStatus[epic]?.1 ?? .distantPast)<30 else { return }
            let timed=ExitPolicy.timeLimitReached(enabled:timeExitEnabled,opened:p.opened,minutes:maximumHoldMinutes)
            let recent=Array((secondaryBars[epic] ?? []).dropLast().suffix(10))
            let range=recent.isEmpty ? 0 : recent.reduce(0.0){$0+max(0,$1.high-$1.low)}/Double(recent.count)
            let command=cloudCommand(q,position:p)
            let exit=command==nil && decisionAgentsEnabled && DecisionAgents.earlyExit(position:p,quotes:agentTicks[epic] ?? [],range:range,now:now)
            if let t=ledger.evaluate(q,timeLimit:timed,agentExit:exit,cloudExit:command=="CLOSE",cloudHold:command=="HOLD") {
                cloudVotes.removeValue(forKey:epic)
                save(); agentDecisions[epic]=t.reason; log(epic+" · "+t.reason+" · "+t.pnl.formatted(.currency(code:"USD")))
            } else if ledger.position(for:epic)?.peakProfit != p.peakProfit || ledger.position(for:epic)?.stop != p.stop { save() }
            return
        }
        guard armed,scannerEnabled,ledger.positions.count<maxPositions,spreads.count>=6,bars.count>=21,
              secondaryStatus[epic]?.0==true,now.timeIntervalSince(secondaryStatus[epic]?.1 ?? .distantPast)<30,
              (cloudEnabled || rankedMarkets.contains(where:{$0.market.epic==epic})) else { return }
        let completed=Array(bars.dropLast())
        guard let newest=completed.last,now.timeIntervalSince(newest.time)<seconds*3 else { return }
        let closes=completed.map{$0.close}
        let range=completed.suffix(10).reduce(0.0){$0+max(0,$1.high-$1.low)}/10
        let risk=SpreadRisk(typicalSpread:SpreadRisk.median(spreads.dropLast().map{$0.1}),recentRange:range)
        guard range>0,q.ask-q.bid<range,!risk.isSpike(q) else { return }
        let history=ledger.trades.filter{$0.position.epic==epic}
        let wait=adaptiveCooldown ? ReentryPolicy.delay(spread:q.ask-q.bid,candleRange:range,spike:risk.isSpike(q),consecutiveLosses:history.prefix(while:{$0.pnl<0}).count,lastWasLoss:(history.first?.pnl ?? 0)<0):cooldownSeconds
        if let last=history.first,now.timeIntervalSince(last.time)<Double(wait) { return }
        if cloudEnabled { cloudEntry(q,risk:risk); return }
        let move=q.bid-closes[closes.count-3]
        let fallback:Bool?=abs(move)>max((q.ask-q.bid)*0.25,q.mid*0.00005) ? move>0:nil
        let fast=closes.suffix(5).reduce(0,+)/5
        let slow=closes.suffix(20).reduce(0,+)/20
        guard slow>0 else { return }
        let classic:Bool?=abs(fast-slow)/slow>0.0005 && (fast>slow ? move>0:move<0) ? fast>slow:nil
        if secondarySignalTimes[epic] != newest.time {
            secondarySignalTimes[epic]=newest.time
            secondarySignals[epic]=LocalMarketAgent.analyze(closes)
        }
        if agentEnabled && secondarySignals[epic]==nil { return }
        let direction=decisionAgentsEnabled ? DecisionAgents.direction(closes:closes,q:q,range:range,model:secondarySignals[epic]) : (agentEnabled ? (secondarySignals[epic]?.direction ?? (responsiveEntries ? fallback:nil)) : (classic ?? (responsiveEntries ? fallback:nil)))
        guard let long=direction else { agentDecisions[epic]="Agents disagree — WAIT"; return }
        let plan=ledger.plan(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:risk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,decisionAgents:decisionAgentsEnabled,now:now)
        guard let p=plan.position,abs(p.effectiveTarget-p.entry)+(q.ask-q.bid)<=range*(quickExitMode ? 2 : 5)+1e-9 else { agentDecisions[epic]=plan.reason; return }
        if ledger.open(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:risk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,decisionAgents:decisionAgentsEnabled,now:now) {
            save(); agentDecisions[epic]=long ? "BUY approved" : "SELL approved"; log(epic+" · "+(long ? "BUY":"SELL")+" · parallel paper entry")
        }
    }
    private func updateSubscriptions(_ g: UUID) async {
        guard generation==g, let ws=socket else { return }
        var desired=Set(ledger.positions.map{$0.epic})
        if let m=selected { desired.insert(m.epic) }
        if cloudEnabled {
            // Stream up to six eligible/scouted instruments, including multiple
            // candidates from the same group. Entry concentration rules stay intact.
            for m in rankedMarkets.map({$0.market})+cloudScoutMarkets where desired.count<6 { desired.insert(m.epic) }
        } else {
            var groups=Set(ledger.positions.map{ExposureGroup.of($0.epic)})
            for candidate in rankedMarkets where desired.count<maxPositions+1 {
                let epic=candidate.market.epic
                if desired.contains(epic) { continue }
                if groups.insert(ExposureGroup.of(epic)).inserted { desired.insert(epic) }
            }
        }
        let removed=trackedEpics.subtracting(desired)
        let added=desired.subtracting(trackedEpics)
        do {
            if !removed.isEmpty { try await send(ws,destination:"marketData.unsubscribe",payload:["epics":Array(removed).sorted()]) }
            guard generation==g else { return }
            if !added.isEmpty { try await send(ws,destination:"marketData.subscribe",payload:["epics":Array(added).sorted()]) }
            guard generation==g else { return }
            trackedEpics=desired
            if !added.isEmpty || !cloudScanCompleted { cloudBatchReadyAt=Date().addingTimeInterval(8) }
            cloudScanCompleted=true
            for e in removed { liveQuotes.removeValue(forKey:e); secondarySpreads.removeValue(forKey:e); secondaryStatus.removeValue(forKey:e) }
            scanStatus="Streaming "+String(desired.count)+" markets · "+String(ledger.positions.count)+"/"+String(maxPositions)+" positions"
        } catch { if generation==g { log("Parallel subscription failed: "+error.localizedDescription); stopStream(); scheduleReconnect() } }
    }
    private func scannerActive(_ g: UUID) -> Bool {
        !Task.isCancelled && generation==g && authenticated && armed && !suspended
    }
    private func startScanner() {
        scanTask?.cancel()
        let g=generation
        scanTask=Task { [weak self] in
            guard let self=self else { return }
            while self.scannerActive(g) {
                if self.scannerEnabled && self.ledger.positions.count<self.maxPositions {
                    let winner=await self.rankScan(g)
                    guard self.scannerActive(g) else { return }
                    if self.socket==nil {
                        if let m=winner?.market ?? (self.cloudEnabled ? self.cloudScoutMarkets.first:nil) {
                            Task { [weak self] in
                                guard let self=self,self.scannerActive(g) else { return }
                                await self.choose(m,keepArmed:true)
                            }
                            return
                        }
                    } else { await self.updateSubscriptions(g) }
                } else { self.scanStatus="Managing "+String(self.ledger.positions.count)+" open positions" }
                try? await Task.sleep(nanoseconds:45_000_000_000)
            }
        }
    }
    private func scannerUniverse(_ g: UUID) async -> [Market] {
        if automaticUniverse && Date().timeIntervalSince(discoveryAt)>900 {
            var found:[Market]=[]
            // Curated liquid-market search terms; accept only verified broker epics,
            // never construct a market or a quote from a guessed symbol.
            let searches:[(String,[String])]=[
                ("EUR/USD",["EURUSD"]),("GBP/USD",["GBPUSD"]),("AUD/USD",["AUDUSD"]),
                ("NZD/USD",["NZDUSD"]),("Gold",["GOLD","XAUUSD"]),("Silver",["SILVER","XAGUSD"]),
                ("US 500",["US500","SP500","SPX500"]),("US Tech 100",["US100","NASDAQ100","USTEC","USATECH"]),
                ("US 30",["US30","DJI","DJ30"]),("Bitcoin",["BTCUSD"]),("Ethereum",["ETHUSD"])]
            for (term,epics) in searches {
                guard scannerActive(g), scannerEnabled else { return [] }
                do {
                    let (json,_)=try await request("markets",query:[.init(name:"searchTerm",value:term)])
                    if let row=(json["markets"] as? [[String:Any]])?.first(where:{ item in
                        guard let epic=item["epic"] as? String else { return false }
                        return epics.contains(epic.uppercased())
                    }), let epic=row["epic"] as? String {
                        found.append(Market(epic:epic,name:row["instrumentName"] as? String ?? epic))
                    }
                } catch {
                    if !scannerActive(g) { return [] }
                    if case APIError.http(429,_) = error { scanStatus="Broker rate limit — retry later"; return [] }
                }
                try? await Task.sleep(nanoseconds:200_000_000)
            }
            guard scannerActive(g) else { return [] }
            discoveredMarkets=found
            discoveryAt=found.isEmpty ? Date().addingTimeInterval(-840) : Date()
        }
        var candidates=watchlist
        if let selected=selected { candidates.insert(selected,at:0) }
        if automaticUniverse { candidates.append(contentsOf:discoveredMarkets) }
        var seen=Set<String>()
        return Array(candidates.filter{seen.insert($0.epic).inserted}.prefix(16))
    }
    private func rankScan(_ g: UUID) async -> RankedMarket? {
        scanStatus="Discovering broker markets…"
        let candidates=await scannerUniverse(g)
        guard scannerActive(g), scannerEnabled, ledger.positions.count<maxPositions else { return nil }
        if candidates.isEmpty {
            rankedMarkets=[]; cloudScoutMarkets=[]; scanChecked=0; scanEligible=0
            scanStatus="No available markets found — retrying"
            return nil
        }
        var results:[RankedMarket]=[]
        var scouts:[(Market,Double)]=[]
        var checked=0, unavailable=0
        let interval: Double = resolution=="MINUTE_5" ? 300 : resolution=="MINUTE_15" ? 900 : 60
        let scanResolution=resolution
        for m in candidates {
            guard scannerActive(g), scannerEnabled, ledger.positions.count<maxPositions, resolution==scanResolution else { return nil }
            scanStatus="Checking "+m.name+" ("+String(checked+1)+"/"+String(candidates.count)+")"
            checked+=1
            do {
                // Historical prices first, snapshot last, so ranking uses a fresh broker timestamp.
                let (history,_)=try await request("prices/"+m.epic,query:[.init(name:"resolution",value:scanResolution),.init(name:"max",value:"60")])
                guard scannerActive(g), scannerEnabled, ledger.positions.count<maxPositions else { return nil }
                let (detail,_)=try await request("markets/"+m.epic)
                guard scannerActive(g), scannerEnabled, ledger.positions.count<maxPositions else { return nil }
                guard let snap=detail["snapshot"] as? [String:Any],
                      snap["marketStatus"] as? String == "TRADEABLE",
                      let bid=snap["bid"] as? Double, let ask=snap["offer"] as? Double,
                      let timestamp=snap["updateTimeUTC"] as? String, let t=date(timestamp),
                      (snap["delayTime"] as? Double ?? 0)==0 else { unavailable+=1; continue }
                let q=Quote(epic:m.epic,bid:bid,ask:ask,time:t)
                let now=Date()
                guard q.valid(at:now) else { unavailable+=1; continue }
                let bars=(history["prices"] as? [[String:Any]] ?? []).compactMap { row -> Candle? in
                    guard let stamp=row["snapshotTimeUTC"] as? String, let time=date(stamp),
                          time.timeIntervalSince1970+interval<=now.timeIntervalSince1970,
                          let h=(row["highPrice"] as? [String:Any])?["bid"] as? Double,
                          let l=(row["lowPrice"] as? [String:Any])?["bid"] as? Double,
                          let close=(row["closePrice"] as? [String:Any])?["bid"] as? Double,
                          h.isFinite,l.isFinite,close.isFinite,close>0,h>=l else { return nil }
                    return Candle(time:time,open:close,high:h,low:l,close:close)
                }.sorted{$0.time<$1.time}
                guard bars.count>=20, let newest=bars.last, now.timeIntervalSince(newest.time)<interval*3 else { unavailable+=1; continue }
                secondaryBars[m.epic]=bars
                secondaryStatus[m.epic]=(true,now)
                let closes=bars.map{$0.close}
                let ranges=bars.map{max(0,$0.high-$0.low)}
                let avgRange=ranges.suffix(10).reduce(0,+)/10
                guard avgRange>0, ask-bid<avgRange else { continue }
                if cloudEnabled { scouts.append((m,1-(ask-bid)/avgRange)) }
                let model=agentEnabled ? LocalMarketAgent.analyze(closes):nil
                let fast=closes.suffix(5).reduce(0,+)/5
                let slow=closes.suffix(20).reduce(0,+)/20
                let move=q.bid-closes[closes.count-3]
                let fallback:Bool?=abs(move)>max((ask-bid)*0.25,q.mid*0.00005) ? move>0:nil
                let classic:Bool?=abs(fast-slow)/slow>0.0005 && (fast>slow ? move>0:move<0) ? fast>slow:nil
                let direction=decisionAgentsEnabled ? DecisionAgents.direction(closes:closes,q:q,range:avgRange,model:model) : (agentEnabled ? (model?.direction ?? (responsiveEntries ? fallback:nil)) : (classic ?? (responsiveEntries ? fallback:nil)))
                guard let long=cloudEnabled ? (direction ?? (move>=0)) : direction else { continue }
                let risk=SpreadRisk(typicalSpread:nil,recentRange:avgRange)
                let plan=ledger.plan(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,
                    cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),
                    adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,
                    exposureCap:effectiveExposure,spreadRisk:risk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,decisionAgents:cloudEnabled || decisionAgentsEnabled,now:now)
                guard let position=plan.position else { continue }
                let strength=model.map{abs($0.probabilityUp-0.5)*2} ?? min(1,abs(move)/avgRange)
                if let score=MarketRank.evaluate(quote:q,closes:closes,ranges:ranges,position:position,signalStrength:strength,now:now) {
                    results.append(RankedMarket(market:m,rank:score))
                }
            } catch {
                unavailable+=1
                if case APIError.http(429,_) = error { scanStatus="Broker rate limit — retry in 45 seconds"; return nil }
            }
            try? await Task.sleep(nanoseconds:200_000_000)
        }
        guard scannerActive(g), scannerEnabled, ledger.positions.count<maxPositions else { return nil }
        rankedMarkets=results.sorted{$0.rank.score>$1.rank.score}
        cloudScoutMarkets=scouts.sorted{$0.1>$1.1}.map{$0.0}
        scanChecked=checked; scanEligible=results.count
        if let best=rankedMarkets.first {
            scanStatus="Best candidate: "+best.market.name+" · "+String(results.count)+"/"+String(checked)+" qualified"
        } else {
            scanStatus="No qualifying market · "+String(checked)+" checked · "+String(unavailable)+" unavailable/stale"
        }
        return rankedMarkets.first
    }
    func toggleWatch(_ m: Market) {
        if let i=watchlist.firstIndex(where:{$0.epic==m.epic}) { watchlist.remove(at:i) }
        else if watchlist.count<5 { watchlist.append(m) }
    }
    func manualClose(_ epic: String) {
        guard let q=liveQuotes[epic], (epic==selected?.epic ? marketTradeable && Date().timeIntervalSince(statusChecked)<30 : secondaryStatus[epic]?.0==true && Date().timeIntervalSince(secondaryStatus[epic]?.1 ?? .distantPast)<30),
              let t=ledger.evaluate(q,manual:true) else { log("Cannot close without a fresh quote or while market is reported closed"); return }
        save(); exitStatus="Closed: "+t.reason; log("Manual exit • "+t.pnl.formatted(.currency(code:"USD")))
    }
    private func scheduleReconnect() {
        guard authenticated,!suspended,reconnectTask==nil else { return }
        let g=generation
        reconnectTask=Task { [weak self] in
            try? await Task.sleep(nanoseconds:5_000_000_000)
            guard !Task.isCancelled,let self=self,self.generation==g else { return }
            self.reconnectTask=nil
            guard self.authenticated,!self.suspended else { return }
            if let m=self.selected { await self.choose(m) }
            else if self.armed { self.startScanner() }
        }
    }
    private func endBackgroundGrace() {
        let task=backgroundTask
        backgroundTask = .invalid
        if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
    }
    func suspend() {
        guard !inBackground else { return }
        inBackground=true
        guard authenticated, armed || !ledger.positions.isEmpty else {
            suspended=true; stopStream(); return
        }
        // Finite, OS-managed grace period only; no fabricated audio/location modes.
        backgroundTask=UIApplication.shared.beginBackgroundTask(withName:"Paper trade checkpoint") { [weak self] in
            Task { @MainActor in
                guard let self=self,self.inBackground else { return }
                self.suspended=true
                self.save()
                self.stopStream()
                self.status="iOS background time ended — execution paused; resumes on return"
                self.endBackgroundGrace()
            }
        }
        if backgroundTask == .invalid {
            suspended=true; save(); stopStream()
            status="Background execution unavailable — resumes on return"
        } else { log("App in background — limited iOS execution window") }
    }
    func resume() async {
        guard inBackground || suspended else { return }
        inBackground=false
        endBackgroundGrace()
        let wasSuspended=suspended
        suspended=false
        guard authenticated else { return }
        let now=Date()
        let staleOpen=ledger.positions.contains { liveQuotes[$0.epic]?.valid(at:now) != true }
        let staleFeed=liveQuotes.values.allSatisfy { !$0.valid(at:now) }
        if wasSuspended || socket==nil || staleOpen || staleFeed {
            if let m=selected { await choose(m) }
            else if let p=ledger.positions.first { await choose(Market(epic:p.epic,name:p.epic)) }
            else if armed { startScanner() }
        } else if armed && scanTask==nil { startScanner() }
    }
    func reconnectSelected() async { if authenticated, let m=selected { await choose(m) } }
}
struct CandleChart: View {
    let candles:[Candle]
    var position: Position? = nil
    var body: some View {
        Canvas { context,size in
            guard let ch=candles.map({$0.high}).max(), let cl=candles.map({$0.low}).min(), !candles.isEmpty else { return }
            let high=max(ch,position?.effectiveTarget ?? ch,position?.stop ?? ch,position?.entry ?? ch)
            let low=min(cl,position?.effectiveTarget ?? cl,position?.stop ?? cl,position?.entry ?? cl)
            let range=max(high-low,abs(high)*0.00001,0.000001)
            let plotWidth=max(1,size.width-72)
            let width=plotWidth/CGFloat(candles.count)
            func y(_ v:Double)->CGFloat { 8+(size.height-16)*CGFloat((high-v)/range) }
            for i in 0...4 {
                let level=size.height*CGFloat(i)/4
                var path=Path(); path.move(to:CGPoint(x:0,y:level)); path.addLine(to:CGPoint(x:plotWidth,y:level))
                let value=high-(high-low)*Double(i)/4
                context.draw(Text(value.formatted(.number.precision(.fractionLength(2)))).font(.system(size:9)).foregroundColor(.secondary),at:CGPoint(x:plotWidth+34,y:max(6,min(size.height-6,level))))
                context.stroke(path,with:.color(.secondary.opacity(0.15)))
            }
            for (i,c) in candles.enumerated() {
                let x=(CGFloat(i)+0.5)*width
                let color:Color=c.close>=c.open ? .green:.red
                var wick=Path(); wick.move(to:CGPoint(x:x,y:y(c.high))); wick.addLine(to:CGPoint(x:x,y:y(c.low)))
                context.stroke(wick,with:.color(color),lineWidth:1)
                let rect=CGRect(x:x-width*0.3,y:min(y(c.open),y(c.close)),width:max(1,width*0.6),height:max(1,abs(y(c.open)-y(c.close))))
                context.fill(Path(rect),with:.color(color))
            }
            if let p=position {
                let lines:[(Double,Color,String)]=[(p.entry,.blue,"Entry"),(p.effectiveTarget,.green,"TP"),(p.stop,.red,"SL")]
                for (price,color,label) in lines {
                    var line=Path(); line.move(to:CGPoint(x:0,y:y(price))); line.addLine(to:CGPoint(x:plotWidth,y:y(price)))
                    context.stroke(line,with:.color(color),style:StrokeStyle(lineWidth:1,dash:[4,3]))
                    context.draw(Text(label).font(.system(size:10,weight:.bold)).foregroundColor(color),at:CGPoint(x:18,y:y(price)-8))
                }
            }
        }.frame(height:300)
        .overlay { if candles.isEmpty { Text("Connect to load real candles").foregroundStyle(.secondary) } }
    }
}
struct Root: View {
    @StateObject var vm=Terminal()
    @Environment(\.scenePhase) var phase
    @AppStorage("nexatrade.appearance") private var appearance=0
    @State private var marketPicker=false
    var body: some View {
        TabView {
            homeTab
            marketsTab
            botTab
            portfolioTab
            settingsTab
        }.tint(.green).preferredColorScheme(appearance==1 ? .light : appearance==2 ? .dark : nil)
        .task { await vm.restoreAccount() }
        .onChange(of:phase){v in if v == .background { vm.suspend() } else if v == .active { Task { await vm.resume() } }}
    }
    private var liveEquityHeader: some View {
        TimelineView(.periodic(from:.now,by:1)) { ctx in
            HStack(alignment:.top,spacing:12) {
                VStack(alignment:.leading,spacing:5) {
                    Text("Virtual equity").font(.caption).foregroundStyle(.secondary)
                    Text(vm.equity,format:.currency(code:"USD"))
                        .font(.system(size:34,weight:.semibold,design:.rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                    if !vm.ledger.positions.isEmpty && vm.freshCombinedPnL(at:ctx.date)==nil {
                        Text("Quote unavailable / stale").font(.caption2).foregroundStyle(.orange)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
                Divider()
                VStack(alignment:.leading,spacing:5) {
                    Text("Combined live P&L").font(.caption).foregroundStyle(.secondary)
                    if let pnl=vm.freshCombinedPnL(at:ctx.date) {
                        let remaining=vm.ledger.positions.reduce(0.0){ total,p in
                            guard let q=vm.liveQuotes[p.epic],p.peakProfit==nil else { return total }
                            return total+max(0,p.pnl(p.effectiveTarget)-p.pnl(p.exitPrice(q)))
                        }
                        let shade: Color=pnl<0 ? .red : pnl>0 ? .green : .secondary
                        Text((pnl>0 ? "+":"")+pnl.formatted(.currency(code:"USD")))
                            .font(.system(size:34,weight:.semibold,design:.rounded))
                            .monospacedDigit().foregroundStyle(shade).lineLimit(1).minimumScaleFactor(0.55)
                        Text("To activation: "+remaining.formatted(.currency(code:"USD").precision(.fractionLength(2...4))))
                            .font(.caption).foregroundStyle(shade)
                        Text(String(vm.ledger.positions.count)+"/"+String(vm.maxPositions)+" open").font(.caption2)
                    } else if vm.ledger.position != nil {
                        Text("—").font(.system(size:34,weight:.semibold,design:.rounded)).foregroundStyle(.orange)
                        Text("Waiting for fresh quote").font(.caption2).foregroundStyle(.orange)
                    } else {
                        Text("—").font(.system(size:34,weight:.semibold,design:.rounded)).foregroundStyle(.secondary)
                        Text("No open position").font(.caption2).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }
    }

    private var homeTab: some View {
        NavigationStack {
                ScrollView {
                    VStack(alignment:.leading,spacing:16) {
                        Text("NexaTrade AI").font(.largeTitle.bold())
                        Text("PAPER ONLY · CAPITAL.COM").font(.caption.bold()).foregroundStyle(.green)
                        liveEquityHeader
                        HStack { metric("Balance",vm.ledger.balance.formatted(.currency(code:"USD"))); metric("Trades",String(vm.ledger.trades.count)) }
                        Text(vm.status).font(.footnote)
                        Text(vm.scanStatus).font(.caption).foregroundStyle(.secondary)
                        Text(vm.decision).font(.caption).foregroundStyle(.secondary)
                        ForEach(vm.ledger.positions) { p in
                            GroupBox("Open paper position") {
                                VStack(alignment:.leading,spacing:8) {
                                    Text(p.epic+" · "+(p.long ? "LONG":"SHORT")).font(.headline)
                                    Text("Entry \(p.entry)  •  Units \(p.size.formatted(.number.precision(.fractionLength(4))))")
                                    Text((p.smartLock == true ? "Lock activation: " : "Take-profit: ")+p.effectiveTarget.formatted(.number.precision(.fractionLength(2...8)))).foregroundStyle(.green)
                                    if let peak=p.peakProfit { Text("Peak profit: "+peak.formatted(.currency(code:"USD"))).foregroundStyle(.green) }
                                    Text("Stop \(p.stop)").foregroundStyle(.red)
                                    if let bid=p.openingBid, let ask=p.openingAsk {
                                        Text("Entry BID "+bid.formatted()+" · ASK "+ask.formatted()).font(.caption)
                                        Text("Initial spread cost "+((ask-bid)*p.size).formatted(.currency(code:"USD"))).font(.caption)
                                    }
                                    TimelineView(.periodic(from:.now,by:1)) { ctx in
                                        VStack(alignment:.leading,spacing:6) {
                                            if let q=vm.liveQuotes[p.epic], q.valid(at:ctx.date) {
                                                let price=p.exitPrice(q)
                                                Text("Exit "+(p.long ? "BID":"ASK")+": "+price.formatted())
                                                Text("Unrealized P&L: "+p.pnl(price).formatted(.currency(code:"USD"))).foregroundStyle(p.pnl(price)>=0 ? Color.green:Color.red)
                                                if p.quickExit == true {
                                                    Text((p.smartLock == true ? "Smart lock activation: " : "Minimum profit: ")+p.profitActivation.formatted(.currency(code:"USD"))+(p.smartLock == true ? " · exit on first decline" : " · first touch · no maximum")).font(.caption)
                                                    Text("Distance to TP: "+max(0,p.long ? p.effectiveTarget-price : price-p.effectiveTarget).formatted(.number.precision(.fractionLength(2...8))))
                                                } else {
                                                    Text("Distance to target: "+max(0,p.long ? p.target-price : price-p.target).formatted())
                                                    ProgressView(value:min(1,max(0,p.pnl(price)/max(0.000001,p.pnl(p.target)))))
                                                }
                                                Text(p.peakProfit != nil ? "Profit lock monitoring" : "Monitoring executable quote").font(.caption)
                                            } else { Text("Exit monitor waiting for fresh quote").font(.caption).foregroundStyle(.orange) }
                                            Text("Held: "+max(0,Int(ctx.date.timeIntervalSince(p.opened))).formatted()+" seconds").font(.caption)
                                        }
                                    }
                                    Button("Reconnect market feed"){Task{await vm.reconnectSelected()}}
                                    Button("Close paper position",role:.destructive){vm.manualClose(p.epic)}
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }
                        }
                        Button(vm.armed ? "Pause Bot" : "Start Bot"){vm.toggleBot()}.buttonStyle(.borderedProminent).disabled(!vm.armed && !vm.authenticated)
                        Text("Pause blocks new entries; exits continue while connected. App switching retains run intent; iOS may suspend execution after a limited background window. Foreground resumes automatically; a fresh launch requires Start Bot.").font(.caption).foregroundStyle(.secondary)
                    }.padding()
                }.navigationTitle("Overview").navigationBarTitleDisplayMode(.inline)
            }.tabItem { Label("Home",systemImage:"chart.line.uptrend.xyaxis") }
    }

    private var marketsTab: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    marketPickerButton
                    Text(vm.selected?.name ?? "Select a market").font(.title2.bold())
                    marketQuote
                    marketTimeframe
                    marketChart
                    Text("Broker bid candles • virtual fills use bid/ask")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding()
            }.navigationTitle("Markets")
        }.tabItem { Label("Markets", systemImage: "chart.bar.xaxis") }
    }

    private var marketPickerButton: some View {
        Button {
            marketPicker = true
        } label: {
            HStack {
                Image(systemName: "magnifyingglass")
                Text(vm.selected?.name ?? "Choose live market")
                Spacer()
                Image(systemName: "chevron.down")
            }.padding(12)
        }
        .buttonStyle(.bordered)
        .disabled(!vm.authenticated)
        .sheet(isPresented: $marketPicker) {
            marketPickerSheet
        }
    }

    private var marketPickerSheet: some View {
        NavigationStack {
            List {
                HStack {
                    TextField("Search instrument", text: $vm.search)
                    Button("Search") { Task { await vm.findMarkets() } }
                }
                ForEach(Array(vm.markets.prefix(30))) { market in
                    marketPickerRow(market)
                }
            }
            .navigationTitle("Markets")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { marketPicker = false }
                }
            }
        }
    }

    private func marketPickerRow(_ market: Market) -> some View {
        let starred = vm.watchlist.contains { $0.epic == market.epic }
        return HStack {
            Button {
                marketPicker = false
                Task { await vm.choose(market) }
            } label: {
                VStack(alignment: .leading) {
                    Text(market.name)
                    Text(market.epic).font(.caption).foregroundStyle(.secondary)
                }
            }.buttonStyle(.plain)
            Spacer()
            Button {
                vm.toggleWatch(market)
            } label: {
                Image(systemName: starred ? "star.fill" : "star")
            }.buttonStyle(.borderless)
        }
    }

    private var marketQuote: some View {
        TimelineView(.periodic(from: Date(), by: 1.0)) { context in
            if let quote = vm.quote {
                marketQuoteDetails(quote, now: context.date)
            } else {
                Text(vm.status).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func marketQuoteDetails(_ quote: Quote, now: Date) -> some View {
        let valid = quote.valid(at: now)
        let spread = quote.ask - quote.bid
        let percentage = quote.mid > 0 ? spread / quote.mid * 100 : 0.0
        let spreadText = String(format: "Spread: %.4f · %.3f%%", spread, percentage)
        return VStack(alignment: .leading) {
            Text(valid ? "LIVE BID / ASK" : "STALE QUOTE")
                .font(.caption.bold())
                .foregroundStyle(valid ? Color.green : Color.orange)
            HStack {
                metric("Bid", quote.bid.formatted())
                metric("Ask", quote.ask.formatted())
            }
            Text(quote.time.formatted()).font(.caption)
            Text(spreadText).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var marketTimeframe: some View {
        Picker("Timeframe", selection: $vm.resolution) {
            Text("1m").tag("MINUTE")
            Text("5m").tag("MINUTE_5")
            Text("15m").tag("MINUTE_15")
        }
        .pickerStyle(.segmented)
        .onChange(of: vm.resolution) { _ in
            if let market = vm.selected { Task { await vm.choose(market) } }
        }
    }

    private var marketChart: some View {
        let position: Position? = vm.ledger.positions.first{$0.epic==vm.selected?.epic}
        return VStack(alignment: .leading) {
            CandleChart(candles: vm.candles, position: position)
            marketChartTimes
        }
    }

    @ViewBuilder private var marketChartTimes: some View {
        if let first = vm.candles.first, let last = vm.candles.last {
            HStack {
                Text(first.time.formatted(date: .omitted, time: .shortened))
                Spacer()
                Text(last.time.formatted(date: .omitted, time: .shortened))
            }.font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var botTab: some View {
        NavigationStack {
                Form {
                    Section("Quick profit engine") {
                        Button(vm.armed ? "Pause Bot" : "Start Bot"){vm.toggleBot()}.buttonStyle(.borderedProminent).disabled(!vm.armed && !vm.authenticated)
                        Text("Start enables cooperating decision agents, smart lock, adaptive cooldown and market ranking; timer OFF. Your trade amount and stop percentage are retained.").font(.caption)
                        Toggle("Minimum-profit target",isOn:$vm.quickExitMode)
                        if vm.quickExitMode { Toggle("Smart Profit Lock",isOn:$vm.smartLockEnabled) }
                        if vm.quickExitMode {
                            Text((vm.smartLockEnabled ? "First-profit activation: " : "Activation ceiling: ")+vm.profitActivation.formatted(.currency(code:"USD"))+(vm.smartLockEnabled ? " · ratchet every higher executable tick, exit on first decline. Actual quote may be below peak or negative." : " · close on first qualifying quote.")).font(.caption)
                        } else {
                            Picker("Profit target",selection:$vm.cashMode) { Text("USD").tag(true); Text("Percent").tag(false) }.pickerStyle(.segmented)
                            if vm.cashMode {
                                Stepper("Profit: $\(vm.cashTarget,specifier:"%.0f")",value:$vm.cashTarget,in:1...100,step:1)
                            } else {
                                Stepper("Target: \(vm.targetPercent,specifier:"%.2f")%",value:$vm.targetPercent,in:0.05...20,step:0.05)
                            }
                            Toggle("Break-even / trailing protection",isOn:$vm.protectProfit)
                            if vm.protectProfit { Stepper("Protection trigger: $\(vm.protectionTrigger,specifier:"%.0f")",value:$vm.protectionTrigger,in:1...100,step:1) }
                        }
                        Toggle("Adaptive re-entry cooldown",isOn:$vm.adaptiveCooldown)
                        if vm.adaptiveCooldown {
                            Text("Current cooldown: \(vm.effectiveCooldown) sec").font(.caption)
                            Text("Automatically adjusts to spread, recent price range and consecutive losses. Fresh entry signal and risk checks still required.").font(.caption)
                        } else {
                            Stepper("Re-entry cooldown: \(vm.cooldownSeconds) sec",value:$vm.cooldownSeconds,in:5...120,step:5)
                        }
                        Toggle("Responsive paper entries",isOn:$vm.responsiveEntries).disabled(vm.decisionAgentsEnabled)
                        Text("Allows measurable short-term momentum when the classic or ML signal is uncertain. Still applies spread, movement and risk checks.").font(.caption).foregroundStyle(.secondary)
                        Text(vm.decision).font(.caption)
                        Text("Smart lock arms on the first actual $0.01 profit, never waits for the account target. Instrument-aware entry still rejects trades where $0.01 exceeds two recent typical candle ranges including spread.").font(.caption)
                        Text(vm.spreadSummary).font(.caption).foregroundStyle(.secondary)
                        Text(vm.entryPreview).font(.caption).foregroundStyle(.secondary)
                    }
                    Section("Manual paper test") {
                        HStack {
                            Button("Test BUY"){vm.testEntry(long:true)}.buttonStyle(.bordered)
                            Spacer()
                            Button("Test SELL"){vm.testEntry(long:false)}.buttonStyle(.bordered)
                        }.disabled(vm.quote==nil || vm.ledger.position != nil)
                        Text("Opens one simulated position without waiting for a strategy signal. Pauses automatic entries, but target, stop and time exits remain active.").font(.caption)
                    }
                    Section("AI agent · experimental") {
                        Toggle("Multi-agent decision engine",isOn:$vm.decisionAgentsEnabled).onChange(of:vm.decisionAgentsEnabled){ if $0 { vm.agentEnabled=true; vm.responsiveEntries=false } }
                        Toggle("Local ML agent",isOn:$vm.agentEnabled).disabled(vm.decisionAgentsEnabled)
                        Text("Local signal agreement, spread-aware sizing, projected reward/risk and adverse momentum exit agents. Each instrument is evaluated independently. Cloud mode replaces local directional agreement and discretionary exits while commands are fresh.").font(.caption)
                        ForEach(vm.agentDecisions.keys.sorted(),id:\.self){epic in Text(epic+": "+(vm.agentDecisions[epic] ?? "")).font(.caption2)}
                        Text(vm.agentReport).font(.caption)
                        Text("Trains a small directional model on completed candles. Adapts size to spread and target. Scores are not calibrated probabilities or proof of profit.").font(.caption).foregroundStyle(.secondary)
                    }
                    Section("Scanner and risk") {
                        Stepper("Maximum open positions: \(vm.maxPositions)",value:$vm.maxPositions,in:1...2).disabled(vm.armed || !vm.ledger.positions.isEmpty)
                        Toggle("Balance-based risk preset",isOn:$vm.useAccountPreset)
                        TextField("Max exposure USD",value:$vm.exposureCap,format:.number).keyboardType(.decimalPad)
                        Text("Effective exposure cap: "+vm.effectiveExposure.formatted(.currency(code:"USD"))).font(.caption)
                        if vm.decisionAgentsEnabled && vm.quickExitMode && vm.smartLockEnabled { Text("Agent risk ceiling: $0.02 per new position, before gaps; combined account cap still applies.").font(.caption) }
                        Text("Planned loss cap: "+vm.plannedLossCap.formatted(.currency(code:"USD"))+" · activation ceiling: "+vm.profitActivation.formatted(.currency(code:"USD"))).font(.caption)
                        Text("Preset uses 0.25% planned loss, 0.05% profit ceiling in non-lock quick mode (smart lock activates at one cent), and up to half of available starting capital as unleveraged exposure. Stop and spread checks may further reduce size or reject entry.").font(.caption)
                        Toggle("Smart market scanner",isOn:$vm.scannerEnabled)
                        Toggle("Discover markets automatically",isOn:$vm.automaticUniverse)
                        Text(vm.watchlist.isEmpty ? "No manual watchlist required when auto discovery is on." : "Watchlist: "+vm.watchlist.map{$0.name}.joined(separator:", ")).font(.caption)
                        Text(vm.scanStatus).font(.subheadline.bold())
                        Text("Checked "+String(vm.scanChecked)+" · Qualified "+String(vm.scanEligible)).font(.caption)
                        ForEach(vm.rankedMarkets.prefix(5)){candidate in
                            VStack(alignment:.leading,spacing:3) {
                                HStack { Text(candidate.market.name).font(.subheadline.bold()); Spacer(); Text(candidate.rank.long ? "BUY bias":"SELL bias").font(.caption) }
                                Text("Score "+candidate.rank.score.formatted(.number.precision(.fractionLength(2)))+" · Spread "+candidate.rank.relativeSpread.formatted(.percent.precision(.fractionLength(3)))+" · Cost "+candidate.rank.spreadCost.formatted(.currency(code:"USD"))).font(.caption2)
                            }
                        }
                        Text("Ranks up to 16 broker-discovered and starred markets using snapshots and completed candles. Streams ranked candidates and all open positions concurrently; one per asset group. Scores are heuristic, not probabilities.").font(.caption)
                        Stepper("Stop: \(vm.stopPercent,specifier:"%.2f")%",value:$vm.stopPercent,in:0.05...10,step:0.05)
                        Text("Spread-aware stop validation is always on. Unsafe entries are skipped, never silently widened. Shared exposure and planned risk · no leverage. Actual losses can exceed planned risk.")
                        Toggle("Optional time-based exit",isOn:$vm.timeExitEnabled)
                        if vm.timeExitEnabled { Stepper("Maximum hold: \(vm.maximumHoldMinutes) min",value:$vm.maximumHoldMinutes,in:1...60) }
                        Text(vm.timeExitEnabled ? "Warning: the timer can close a losing position. Stop-loss remains active." : "Timer disabled: positions remain open until profit, protective stop or manual close. No guaranteed recovery.").font(.caption)
                        Text(vm.exitStatus).font(.caption)
                        Text("Classic mode uses 5/20 moving-average, momentum and spread/volatility filters. Local ML is experimental.").font(.caption)
                    }
                    Section("Decision log"){ ForEach(Array(vm.notes.enumerated()),id:\.offset){item in Text(item.element).font(.caption)} }
                }.navigationTitle("Bot")
            }.tabItem{Label("Bot",systemImage:"cpu")}
    }

    private var portfolioTab: some View {
        NavigationStack {
                List {
                    Section("Realized paper results") {
                        Text(vm.ledger.balance-vm.startingBalance,format:.currency(code:"USD")).font(.title.bold())
                        Text("Closed trades: \(vm.ledger.trades.count) · Wins: \(vm.ledger.trades.filter{$0.pnl>0}.count)")
                        Text("Virtual balance: "+vm.ledger.balance.formatted(.currency(code:"USD")))
                        Text("Win rate: "+winRateText)
                        Text("Gross gains: "+grossGainsText)
                        Text("Gross losses: "+grossLossesText)
                        if vm.ledger.trades.isEmpty { Text("No finalized trades yet").foregroundStyle(.secondary) }
                        ForEach(vm.ledger.trades){t in
                            VStack(alignment:.leading){
                                HStack {Text(t.position.epic); Spacer();Text(t.pnl,format:.currency(code:"USD")).foregroundStyle(t.pnl>=0 ? Color.green:Color.red)}
                                Text(t.reason+" · "+t.time.formatted()).font(.caption)
                                Text((t.position.long ? "BUY":"SELL")+" · Entry "+t.position.entry.formatted()+" → Exit "+t.exit.formatted()).font(.caption)
                                Text("Held "+max(0,Int(t.time.timeIntervalSince(t.position.opened))).formatted()+" seconds").font(.caption)
                            }
                        }
                    }
                }.navigationTitle("Portfolio")
            }.tabItem{Label("Portfolio",systemImage:"wallet.pass")}
    }

    private var settingsTab: some View {
        NavigationStack {
                Form {
                    Section("Capital.com demo only"){
                        TextField("Account identifier / email",text:$vm.identifier).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("API key",text:$vm.apiKey)
                        SecureField("API key password",text:$vm.password)
                        Toggle("Remember account & API",isOn:Binding(get:{vm.rememberAccount},set:{vm.setRemember($0)}))
                        if vm.rememberAccount {
                            Toggle("Auto-connect on launch",isOn:Binding(get:{vm.autoConnect},set:{vm.setAutoConnect($0)}))
                        }
                        Text(vm.credentialStatus).font(.caption).foregroundStyle(.secondary)
                    }
                    Section("Connection") {
                        Button(connectButtonTitle){Task{await vm.connect()}}.disabled(!vm.canConnect)
                        Button("Disconnect",role:.destructive){vm.disconnect();vm.setAutoConnect(false)}
                        Button("Forget saved account",role:.destructive){vm.forgetAccount()}
                        Text(vm.status).font(.caption)
                        Text("Optional device-only Keychain storage. Auto-connect never enables automated paper entries. No broker order endpoints exist in this build.").font(.caption)
                    }
                    Section("OpenAI decision-maker · paper only") {
                        Toggle("OpenAI controls paper trades",isOn:$vm.cloudEnabled).onChange(of:vm.cloudEnabled){ _ in vm.clearCloud() }
                        LabeledContent("Saved agent",value:"NEXT TRADE")
                        Text(vm.cloudAgentID).font(.caption2).textSelection(.enabled)
                        LabeledContent("Model",value:"GPT-6 Luna")
                        SecureField("OpenAI API key",text:$vm.cloudAccessToken).textInputAutocapitalization(.never).autocorrectionDisabled().onChange(of:vm.cloudAccessToken){_ in vm.cloudKeyChanged()}
                        Button(vm.cloudTesting ? "Checking…" : "Connect & Test"){Task{await vm.testCloudConnection()}}.disabled(vm.cloudTesting || vm.cloudAccessToken.isEmpty)
                        Button("Forget OpenAI key",role:.destructive){vm.forgetCloudKey()}
                        Picker("Daily AI allowance",selection:$vm.cloudDailyCents){Text("Off · $0").tag(0);Text("$0.03").tag(3);Text("$0.06").tag(6);Text("$0.12").tag(12)}
                        Button("Request market decisions"){vm.requestCloudReview(manual:true)}.disabled(!vm.cloudEnabled || !vm.cloudConnected || vm.cloudDailyCents==0)
                        Text(vm.cloudStatus).font(.caption)
                        Text("Ready for next review: "+String(vm.cloudBatchSize)+" markets · unchanged checks skipped: "+String(vm.cloudSkipped)).font(.caption)
                        Text("Daily session limits reserved: "+vm.cloudSpend.formatted(.currency(code:"USD"))).font(.caption)
                        Text("Estimated token cost today: "+vm.cloudEstimatedCost.formatted(.currency(code:"USD").precision(.fractionLength(6)))).font(.caption)
                        Text("Sessions without recorded usage: "+String(vm.cloudUsageUnknown)+" · cost estimate excludes missing usage and cache-write charges. See OpenAI billing for final charges.").font(.caption2).foregroundStyle(.secondary)
                        Link("OpenAI usage dashboard",destination:URL(string:"https://platform.openai.com/usage")!)
                        if !vm.cloudSessionID.isEmpty { Text(vm.cloudSessionID).font(.caption2).textSelection(.enabled) }
                        Text("Direct Luna agent · up to six fresh, risk-eligible instruments per review. Automatic calls require a material change; manual requests can recheck. 1-cent session reservation, max 12/day, at least 60s apart. No exact billing guarantee. Local stops remain active.").font(.caption)
                        ForEach(vm.cloudReviews.keys.sorted(),id:\.self){epic in Text(epic+": "+(vm.cloudReviews[epic] ?? "")).font(.caption2)}
                    }
                    Section("Paper account") {
                        Picker("Starting balance",selection:Binding(get:{vm.smallAccount},set:{vm.switchPaperAccount($0)})){Text("$100 test").tag(true);Text("$10,000 legacy").tag(false)}.disabled(vm.armed || vm.ledger.position != nil)
                        Text("Separate saved paper balances and histories. Pause and close any position before switching.").font(.caption)
                    }
                    Section("Appearance"){Picker("Theme",selection:$appearance){Text("System").tag(0);Text("Light").tag(1);Text("Dark").tag(2)}}
                    Section("Test limitations"){Text("Local simulated USD unit ledger; no contract multipliers, FX, financing, additional fees or broker execution. Do not treat results as broker account returns.")}
                }.navigationTitle("Settings")
            }.tabItem{Label("Settings",systemImage:"gearshape")}
    }

    private var connectButtonTitle: String {
        if vm.connecting { return "Connecting…" }
        if vm.hasSavedAccount && vm.apiKey.isEmpty && vm.password.isEmpty {
            return "Connect saved demo account"
        }
        return "Connect demo"
    }

    private var winRateText: String {
        let trades=vm.ledger.trades
        guard !trades.isEmpty else { return "—" }
        let wins=trades.filter { $0.pnl>0 }.count
        let rate=Double(wins)/Double(trades.count)
        return rate.formatted(.percent.precision(.fractionLength(1)))
    }
    private var grossGainsText: String {
        let amount=vm.ledger.trades.reduce(0.0) { $0 + max(0,$1.pnl) }
        return amount.formatted(.currency(code:"USD"))
    }
    private var grossLossesText: String {
        let amount=vm.ledger.trades.reduce(0.0) { $0 + min(0,$1.pnl) }
        return amount.formatted(.currency(code:"USD"))
    }
    func metric(_ label:String,_ value:String)->some View {
        VStack(alignment:.leading){Text(label).font(.caption).foregroundStyle(.secondary);Text(value).font(.headline)}.frame(maxWidth:.infinity,alignment:.leading)
    }
}
@main struct NexaTradeApp: App { var body: some Scene { WindowGroup { Root() } } }
