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
struct EligibleMarketRow:Identifiable {
    let market:Market
    let eligible:Bool
    let minimum:Double?
    let reason:String
    var minimumMargin:Double?=nil
    var configuredLeverage:Double?=nil
    var id:String {market.epic}
}
struct RankedMarket: Identifiable {
    let market: Market
    let rank: MarketRank
    var id: String { market.epic }
}
enum APIError: LocalizedError {
    case invalid, http(Int,String)
    var errorDescription: String? {
        switch self { case .invalid: return "Unexpected broker response"; case .http(let code, let detail): return code == 0 ? "Trade blocked · "+detail : "Capital.com HTTP \(code) · \(detail)" }
    }
}
enum BrokerMode:String,CaseIterable,Identifiable {
    case demo,live
    var id:String { rawValue }
    var label:String { self == .demo ? "Demo":"Live" }
    var base:String { self == .demo ? "https://demo-api-capital.backend-capital.com/api/v1/":"https://api-capital.backend-capital.com/api/v1/" }
}
struct BrokerBalance {
    let accountID:String
    let currency:String
    let balance:Double
    let available:Double
    let pnl:Double
    let checked:Date
}
struct BrokerPositionRow:Identifiable {
    let id:String
    let epic:String
    let direction:String
    let size:Double
    let level:Double?
    let upl:Double?
    let stopLevel:Double?
    let leverage:Double?
    let contractSize:Double?
    let currency:String?
    let observed:Date?
    let tradeable:Bool
}
struct BrokerHistoryRow:Identifiable {
    let id:String
    let instrument:String
    let note:String
    let timestamp:String
    let amount:String
    let currency:String
    let state:String
}
struct BrokerMarketRules {
    let minimumSize:Double?
    let minimumSizeUnit:String?
    let sizeIncrement:Double?
    let minimumStop:Double?
    let stopUnit:String?
    let lotSize:Double?
    let currency:String?
    let instrumentType:String?
    let decimals:Int?
}
struct LiveTicket {
    let account:String
    let epic:String
    let side:TradeSignal
    let risk:LiveRiskTicket
    let requestedAmount:Double
    let marginMode:Bool
    let marginRiskPercent:Double
}
private struct ManagedLiveDeal:Codable {
    let id:String
    let epic:String
    let direction:String
    let size:Double
    let stop:Double
    var opened:Date? = nil
    var tracker:LiveExitTracker
    // Before margin mode, all verified positions were 1:1. Optional fields preserve old records.
    var leverage:Double?=nil
    var marginRate:Double?=nil
    var verifiedMarginRate:Double {marginRate ?? 1}
    func matchesLeverage(_ actual:Double?)->Bool {
        guard let actual=actual else {return false}
        let expected=leverage ?? 1
        return actual==expected && LiveRiskCheck.leverageMatches(actual:actual,configured:expected,rate:verifiedMarginRate)
    }
}
private enum SignalKeyStore {
    private static let query:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"uk.zeshanbarvi.nexatrade.signalverification",kSecAttrAccount as String:"openai-key-v1",kSecAttrSynchronizable as String:false]
    static func load()->String {
        var q=query; q[kSecReturnData as String]=true; q[kSecMatchLimit as String]=kSecMatchLimitOne
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,let data=result as? Data else { return "" }
        return String(data:data,encoding:.utf8) ?? ""
    }
    static func save(_ key:String)throws {
        let attrs:[String:Any]=[kSecValueData as String:Data(key.utf8),kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status=SecItemUpdate(query as CFDictionary,attrs as CFDictionary)
        if status==errSecItemNotFound { var item=query; for (k,v) in attrs { item[k]=v }; status=SecItemAdd(item as CFDictionary,nil) }
        guard status==errSecSuccess else { throw NSError(domain:"NexaTrade.SignalKeychain",code:Int(status)) }
    }
    static func remove()throws {
        let status=SecItemDelete(query as CFDictionary)
        guard status==errSecSuccess || status==errSecItemNotFound else { throw NSError(domain:"NexaTrade.SignalKeychain",code:Int(status)) }
    }
}
private struct ChartReviewInput {
    var identity:AIExitIdentity {AIExitIdentity(id:id,long:long,entry:entry,size:size)}
    let id:String
    let long:Bool
    let entry:Double
    let size:Double
    let pnl:Double
    let stop:Double?
}
struct ChartReviewLine:Identifiable {
    let id:String
    let long:Bool
    let entry:Double
    let decision:ChartReviewDecision
}
private struct ChartReviewSnapshot {
    let generation:UUID
    let epic:String
    let frame:String
    let candle:Date
    let mid:Double
    let atr:Double
    let observed:Date
    let lines:[ChartReviewLine]
}
private struct AIExitAuthorization {
    let loop:UUID
    let generation:UUID
    let account:String
    let mode:BrokerMode
    let epic:String
    let frame:String
    let candle:Date
    let requested:Date
    let mid:Double
    let atr:Double
    let position:AIExitIdentity
}
private struct SignalReview {
    let result:SignalAIResult
    let generation:UUID
    let epic:String
    let timeframe:String
    let candle:Date
    let midpoint:Double
    let atr:Double
    let observed:Date
}
private struct DemoCredentials: Codable {
    let identifier: String
    let key: String
    let password: String
}
private enum DemoCredentialStore {
    private static func query(_ mode:BrokerMode) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"uk.zeshanbarvi.nexatrade.capital."+mode.rawValue,
         kSecAttrAccount as String:mode.rawValue+"-credentials-v1",
         kSecAttrSynchronizable as String:false]
    }
    static func load(_ mode:BrokerMode) throws -> DemoCredentials? {
        var q=query(mode)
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
    static func save(_ credentials: DemoCredentials,mode:BrokerMode) throws {
        let data=try JSONEncoder().encode(credentials)
        let attributes:[String:Any]=[kSecValueData as String:data,kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status=SecItemUpdate(query(mode) as CFDictionary,attributes as CFDictionary)
        if status==errSecItemNotFound {
            var item=query(mode)
            for (key,value) in attributes { item[key]=value }
            status=SecItemAdd(item as CFDictionary,nil)
        }
        guard status==errSecSuccess else { throw NSError(domain:"NexaTrade.Keychain",code:Int(status)) }
    }
    static func remove(_ mode:BrokerMode) throws {
        let status=SecItemDelete(query(mode) as CFDictionary)
        guard status==errSecSuccess || status==errSecItemNotFound else { throw NSError(domain:"NexaTrade.Keychain",code:Int(status)) }
    }
}
@MainActor final class Terminal: ObservableObject {
    @Published private(set) var brokerMode:BrokerMode = .demo
    @Published private(set) var brokerBalance:BrokerBalance?
    @Published private(set) var brokerPositions:[BrokerPositionRow]=[]
    @Published private(set) var brokerRules:BrokerMarketRules?
    @Published private(set) var brokerSnapshotStatus="Not connected"
    @Published private(set) var brokerHistory:[BrokerHistoryRow]=[]
    @Published private(set) var historyStatus="Refresh to load last 7 days"
    private var historyLoading=false
    private var activeAccountID=""
    private var refreshingBroker=false
    @Published private(set) var liveBusy=false
    @Published private(set) var liveOrderStatus="Live orders not armed"
    @Published var aiVerificationEnabled=false { didSet { if !aiVerificationEnabled { stopAIReview() } } }
    @Published var signalAPIKey=SignalKeyStore.load()
    @Published private(set) var aiReviewStatus="Ready · review on request"
    @Published private(set) var aiReviewRunning=false
    @Published private(set) var chartReviewRunning=false
    @Published private(set) var chartReviewStatus="AI trade review"
    @Published private(set) var lastAIExitStatus:String?
    private var chartReviewTask:Task<Void,Never>?
    private var chartReviewID=UUID()
    private var liveProfitControlEpoch=UUID()
    private var chartReviewSnapshot:ChartReviewSnapshot?
    private var aiReviewTask:Task<Void,Never>?
    private var aiLoopID=UUID()
    @Published private(set) var aiBusy=false
    @Published private(set) var aiCallsToday=0
    private var signalReview:SignalReview?
    private var aiRevision=UUID()
    private let aiSession:URLSession = {
        let config=URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest=20; config.timeoutIntervalForResource=25
        return URLSession(configuration:config)
    }()
    private var liveMonitor:Task<Void,Never>?
    private var managedLive:[ManagedLiveDeal]=[]
    private var pendingLive=false
    var liveUnresolved:Bool { pendingLive }
    var liveManagedID:String? { managedLive.first?.id }
    func managesLive(_ id:String)->Bool { managedLive.contains{$0.id==id} }
    private var liveStateKey:String { "nexatrade.live.managed."+activeAccountID }
    private var pendingStateKey:String { "nexatrade.live.pending."+activeAccountID }
    var isLive:Bool { brokerMode == .live }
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
    private var autoConnectPreference:String { "nexatrade."+brokerMode.rawValue+".autoConnect" }
    @Published var search = "Gold"
    @Published var markets: [Market] = []
    @Published private(set) var eligibilityRows:[EligibleMarketRow]=[]
    @Published private(set) var eligibilityStatus="Check markets for your chosen USD amount"
    @Published private(set) var eligibilityRunning=false
    @Published private(set) var eligibilityCheckedAt:Date?
    private var eligibilityID=UUID()
    private var eligibilityAmount:Double?
    private var eligibilityMode:BrokerMode?
    private var eligibilityMarginMode:Bool?
    private var eligibilityRiskPercent:Double?
    var eligibilityCurrent:Bool {eligibilityAmount==tradeAmountUSD && eligibilityMode==brokerMode && eligibilityMarginMode==usesMarginAmount && eligibilityRiskPercent==effectiveLiveRiskPercent}
    func cancelEligibility() {
        eligibilityID=UUID();eligibilityRunning=false
    }
    @Published var selected: Market?
    @Published var candles: [Candle] = []
    @Published var quote: Quote?
    @Published var status = "Disconnected"
    @Published var authenticated = false
    private let armed = false
    @Published var targetPercent = 0.5
    @Published var stopPercent = 0.25
    @Published var responsiveEntries = true
    @Published var quickExitMode = true
    @Published var smartLockEnabled = true
    // One dedicated $100 paper ledger. Never import a larger account's balance.
    private static let fixedPaperKey = "nexatrade.paper.100"
    @Published var cashMode = true
    @Published var cashTarget = 5.0
    @Published var protectProfit = true
    @Published var protectionTrigger = 2.0
    @Published var cooldownSeconds = 15
    @Published var adaptiveCooldown = true
    @Published var allowOppositePositions = UserDefaults.standard.object(forKey:"nexatrade.native.oppositePositions") as? Bool ?? true {
        didSet { UserDefaults.standard.set(allowOppositePositions,forKey:"nexatrade.native.oppositePositions") }
    }
    let maxPositions=2
    @Published private(set) var leveragedMarginEnabled=UserDefaults.standard.bool(forKey:"nexatrade.native.leveragedMargin")
    var usesMarginAmount:Bool {isLive && leveragedMarginEnabled}
    // User-approved Build 50 preset for opt-in live margin mode. Existing
    // exposure/paper modes keep their previous limits; lower presets persist.
    @Published private(set) var marginRiskPercent:Double = {
        let stored=UserDefaults.standard.object(forKey:"nexatrade.native.marginRiskPercent") as? Double ?? 1.0
        return LiveRiskCheck.marginRiskPercentOptions.contains(stored) ? stored:LiveRiskCheck.legacyRiskPercent
    }()
    var effectiveLiveRiskPercent:Double {usesMarginAmount ? marginRiskPercent:LiveRiskCheck.legacyRiskPercent}
    func setMarginRiskPercent(_ percent:Double) {
        guard usesMarginAmount,canChangeMarginMode,LiveRiskCheck.marginRiskPercentOptions.contains(percent) else {return}
        marginRiskPercent=percent
        UserDefaults.standard.set(percent,forKey:"nexatrade.native.marginRiskPercent")
        cancelEligibility();eligibilityRows=[];eligibilityCheckedAt=nil
        eligibilityStatus="Planned-loss preset changed · check markets again"
        liveOrderStatus="Margin planned-loss limit "+percent.formatted()+"% per order; aggregate at most 1%"
    }
    var indicativeLiveLossCeiling:Double? {
        guard let b=brokerBalance,b.currency=="USD",Date().timeIntervalSince(b.checked)<=10 else {return nil}
        return LiveRiskCheck.plannedRiskLimits(balance:b.balance,available:b.available,marginMode:usesMarginAmount,marginRiskPercent:effectiveLiveRiskPercent)?.perOrder
    }
    var canChangeMarginMode:Bool {
        guard isLive,authenticated,let b=brokerBalance,Date().timeIntervalSince(b.checked)<=10 else {return false}
        return brokerPositions.isEmpty && managedLive.isEmpty && !pendingLive && !liveBusy
    }
    func setLeveragedMargin(_ enabled:Bool) {
        guard canChangeMarginMode else {return}
        leveragedMarginEnabled=enabled
        UserDefaults.standard.set(enabled,forKey:"nexatrade.native.leveragedMargin")
        cancelEligibility();eligibilityRows=[];eligibilityCheckedAt=nil
        eligibilityStatus="Amount mode changed · check markets again"
        liveOrderStatus=enabled ? "Margin mode · broker leverage is read-only":"Fully funded mode · 1:1 required"
    }
    @Published var tradeAmountUSD:Double = {
        let value=UserDefaults.standard.object(forKey:"nexatrade.native.tradeAmountUSD") as? Double ?? 2
        return value.isFinite && (0.01...25).contains(value) ? value:2
    }() {
        didSet {
            if validTradeAmount { UserDefaults.standard.set(tradeAmountUSD,forKey:"nexatrade.native.tradeAmountUSD") }
            if isLive,oldValue != tradeAmountUSD,!liveBusy,!pendingLive {
                liveOrderStatus="Budget changed · fresh checks on next tap"
            }
        }
    }
    var validTradeAmount:Bool { tradeAmountUSD.isFinite && (0.01...25).contains(tradeAmountUSD) }
    // Upper bound only. Remaining exposure and loss limits are verified in preflight.
    var fundedTradeCeiling:Double? {
        guard let b=brokerBalance,b.currency=="USD",b.balance.isFinite,b.available.isFinite,Date().timeIntervalSince(b.checked)<=10 else {return nil}
        return max(0,min(100,b.balance,b.available))*0.25
    }
    var indicativeMinimumExposure:Double? {
        guard let r=brokerRules,r.currency=="USD",r.lotSize==1,r.minimumSizeUnit=="POINTS",let minimum=r.minimumSize,minimum.isFinite,minimum>0,let q=quote,q.epic==selected?.epic,q.valid(at:Date()),Date().timeIntervalSince(statusChecked)<30 else {return nil}
        let value=minimum*q.ask
        return value.isFinite ? value:nil
    }
    var entrySlotsAvailable:Bool {
        isLive ? brokerBalance != nil && brokerPositions.count<maxPositions && managedLive.count<maxPositions && !pendingLive:ledger.positions.count<maxPositions
    }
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
        let key=Terminal.fixedPaperKey
        if let data = UserDefaults.standard.data(forKey:key),
           let old = try? JSONDecoder().decode(PaperLedger.self, from: data) { return old }
        return PaperLedger(balance:100)
    }()
    private var base:String { brokerMode.base }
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
    func log(_ value: String) {
        notes.insert(Date().formatted(date: .omitted, time: .standard) + "  " + value, at: 0)
        if notes.count > 100 { notes.removeLast() }
    }
    func save() {
        if let data = try? JSONEncoder().encode(ledger) { UserDefaults.standard.set(data, forKey: Self.fixedPaperKey) }
    }
    var startingBalance: Double { 100 }
    var accountPreset: AccountRiskPreset { AccountRiskPreset(startingBalance:startingBalance,currentBalance:ledger.balance) }
    var effectiveExposure: Double { accountPreset.exposure }
    var plannedLossCap: Double { accountPreset.plannedLoss }
    var profitActivation: Double {
        if quickExitMode && smartLockEnabled { return Position.minimumQuickProfit }
        return accountPreset.activation
    }
    private func request(_ path: String, query: [URLQueryItem] = [], body: [String:Any]? = nil, method:String?=nil) async throws -> ([String:Any],HTTPURLResponse) {
        let verb=method ?? (body==nil ? "GET":"POST")
        let closeID=String(path.dropFirst("positions/".count))
        let authorizedMutation=isLive && liveBusy && authenticated && ((verb=="POST" && path=="positions") || (verb=="DELETE" && path.hasPrefix("positions/") && safeDealID(closeID)))
        guard (verb=="GET" && body==nil) || (verb=="POST" && path=="session") || authorizedMutation else { throw APIError.invalid }
        guard var components = URLComponents(string: base + path) else { throw APIError.invalid }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw APIError.invalid }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.httpMethod=verb
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if path == "session" && verb=="POST" {
            req.setValue(pendingCredentials?.key ?? apiKey, forHTTPHeaderField: "X-CAP-API-KEY")
        } else {
            req.setValue(cst, forHTTPHeaderField: "CST")
            req.setValue(security, forHTTPHeaderField: "X-SECURITY-TOKEN")
        }
        if let body = body {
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
    func switchBrokerMode(_ mode:BrokerMode) async {
        guard mode != brokerMode,!connecting,!liveBusy else { return }
        guard !isLive || (managedLive.isEmpty && !pendingLive && brokerPositions.isEmpty && brokerBalance != nil) else { liveOrderStatus="Resolve live positions or uncertain requests before switching"; return }
        guard ledger.positions.isEmpty else { decision="Close demo paper positions before switching"; return }
        disconnect()
        brokerMode=mode
        selected=nil; candles=[]; markets=[]; watchlist=[]; quote=nil
        identifier=""; apiKey=""; password=""; rememberAccount=false; autoConnect=false; hasSavedAccount=false
        credentialStatus="Not saved"
        decision=mode == .live ? "Live · one-tap user-directed entries":"Demo · $100 paper account"
        do {
            if let saved=try DemoCredentialStore.load(mode) {
                identifier=saved.identifier; rememberAccount=true; hasSavedAccount=true
                autoConnect=UserDefaults.standard.bool(forKey:autoConnectPreference)
                credentialStatus="Saved in iOS Keychain"
                await connect()
            } else { status="Enter "+mode.label+" credentials in Settings" }
        } catch { credentialStatus="Keychain unavailable" }
    }
    func refreshBrokerAccount() async {
        guard isLive,authenticated,!refreshingBroker,!activeAccountID.isEmpty else { return }
        refreshingBroker=true
        let attempt=loginAttempt
        defer { if loginAttempt==attempt { refreshingBroker=false } }
        do {
            let (json,_)=try await request("accounts")
            guard loginAttempt==attempt,isLive,authenticated else { return }
            guard let accounts=json["accounts"] as? [[String:Any]],
                  let row=accounts.first(where:{$0["accountId"] as? String==activeAccountID}),
                  let b=row["balance"] as? [String:Any],let balance=b["balance"] as? Double,
                  let available=b["available"] as? Double,let pnl=b["profitLoss"] as? Double,
                  let currency=row["currency"] as? String else { throw APIError.invalid }
            brokerBalance=BrokerBalance(accountID:activeAccountID,currency:currency,balance:balance,available:available,pnl:pnl,checked:Date())
            let (positions,_)=try await request("positions")
            guard loginAttempt==attempt,isLive,authenticated else { return }
            guard let rows=positions["positions"] as? [[String:Any]] else { throw APIError.invalid }
            brokerPositions=rows.compactMap { row in
                guard let p=row["position"] as? [String:Any],let m=row["market"] as? [String:Any],
                      let id=p["dealId"] as? String,let epic=m["epic"] as? String,
                      let side=p["direction"] as? String,let size=p["size"] as? Double else { return nil }
                return BrokerPositionRow(id:id,epic:epic,direction:side,size:size,level:p["level"] as? Double,upl:p["upl"] as? Double,stopLevel:p["stopLevel"] as? Double,leverage:p["leverage"] as? Double,contractSize:p["contractSize"] as? Double,currency:p["currency"] as? String,observed:(m["updateTimeUTC"] as? String).flatMap{date($0)},tradeable:m["marketStatus"] as? String=="TRADEABLE")
            }
            guard brokerPositions.count==rows.count else { brokerPositions=[]; throw APIError.invalid }
            brokerSnapshotStatus="Broker snapshot · "+Date().formatted(date:.omitted,time:.standard)
            if !liveBusy { reconcileManagedLive() }
        } catch {
            guard loginAttempt==attempt else { return }
            brokerSnapshotStatus="Refresh failed · "+error.localizedDescription
            brokerPositions=[]; brokerBalance=nil
        }
    }
    private func completedSignalBars(now:Date)->[Candle] {
        let seconds:Double=resolution=="MINUTE_5" ? 300:resolution=="MINUTE_15" ? 900:60
        return candles.filter{$0.time.addingTimeInterval(seconds)<=now}
    }
    private func signalInput(now:Date)->(Quote,[Candle],TechnicalSnapshot)? {
        guard authenticated,let q=quote,q.valid(at:now),q.epic==selected?.epic,marketTradeable,now.timeIntervalSince(statusChecked)<30 else { return nil }
        let seconds:Double=resolution=="MINUTE_5" ? 300:resolution=="MINUTE_15" ? 900:60
        let bars=completedSignalBars(now:now)
        guard let last=bars.last,now.timeIntervalSince(last.time)<seconds*3,
              let indicators=TechnicalIndicators.calculate(bars.map{TechnicalBar(high:$0.high,low:$0.low,close:$0.close)}) else { return nil }
        return (q,bars,indicators)
    }
    var signalAssessment:SignalAssessment {
        guard let (q,bars,t)=signalInput(now:Date()),let last=bars.last else { return .waiting }
        return SignalAssessment.evaluate(t,quote:q,previousClose:last.close)
    }
    func refreshBrokerHistory() async {
        guard isLive,authenticated,!historyLoading,!liveBusy else { return }
        historyLoading=true
        let attempt=loginAttempt
        defer { if loginAttempt==attempt { historyLoading=false } }
        historyStatus="Loading last 7 days…"
        let fmt=DateFormatter()
        fmt.locale=Locale(identifier:"en_US_POSIX");fmt.timeZone=TimeZone(secondsFromGMT:0);fmt.dateFormat="yyyy-MM-dd'T'HH:mm:ss"
        let now=Date()
        do {
            let (json,_)=try await request("history/transactions",query:[.init(name:"from",value:fmt.string(from:now.addingTimeInterval(-7*86400))),.init(name:"to",value:fmt.string(from:now)),.init(name:"type",value:"TRADE")])
            guard loginAttempt==attempt,isLive else { return }
            guard let rows=json["transactions"] as? [[String:Any]] else { throw APIError.invalid }
            brokerHistory=rows.enumerated().compactMap { index,row in
                guard row["transactionType"] as? String=="TRADE" else { return nil }
                let ref=row["reference"] as? String ?? ""
                let amount=(row["size"] as? String) ?? (row["size"] as? NSNumber)?.stringValue ?? "—"
                return BrokerHistoryRow(id:ref+"-"+String(index),instrument:row["instrumentName"] as? String ?? "Trade",note:row["note"] as? String ?? "",timestamp:row["dateUtc"] as? String ?? row["date"] as? String ?? "",amount:amount,currency:row["currency"] as? String ?? "",state:row["status"] as? String ?? "")
            }.sorted{$0.timestamp>$1.timestamp}
            historyStatus="Last 7 days · "+String(brokerHistory.count)+" broker trade transactions"
        } catch { if loginAttempt==attempt { brokerHistory=[];historyStatus="History unavailable · "+error.localizedDescription } }
    }
    var currentSignal:TradeSignal { signalAssessment.side }
    var currentAIResult:SignalAIResult? {
        guard aiVerificationEnabled,let r=signalReview,let (q,bars,t)=signalInput(now:Date()),
              r.generation==generation,r.epic==q.epic,r.timeframe==resolution,r.candle==bars.last?.time,
              Date().timeIntervalSince(r.observed)>=0,Date().timeIntervalSince(r.observed)<=60,
              abs(q.mid-r.midpoint)<=min(r.atr,t.atr ?? r.atr)*0.25 else { return nil }
        return r.result
    }
    var signalCanEnter:Bool {
        let local=signalAssessment
        guard local.side != .wait else { return false }
        if !aiVerificationEnabled { return true }
        guard let ai=currentAIResult else { return false }
        return ai.action==local.side && ai.confidence>=75
    }
    func invalidateAI() {
        aiRevision=UUID(); signalReview=nil; aiReviewStatus="Verification required"
    }
    func stopAIReview() {
        aiLoopID=UUID(); aiReviewRunning=false
        aiReviewTask?.cancel(); aiReviewTask=nil
        invalidateAI()
        aiReviewStatus="Review stopped"
    }
    func toggleAIReview() {
        if aiReviewRunning { stopAIReview(); return }
        stopChartReview()
        guard aiVerificationEnabled,!signalAPIKey.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {
            aiReviewStatus="Enter API key in Settings"; return
        }
        let id=UUID(); aiLoopID=id; aiReviewRunning=true
        aiReviewStatus="Continuous review active"
        aiReviewTask=Task { [weak self] in
            while !Task.isCancelled {
                guard let self=self,self.aiLoopID==id,self.aiReviewRunning else { return }
                let started=Date()
                if !self.inBackground && !self.suspended && !self.liveBusy {
                    await self.verifySignal()
                }
                guard !Task.isCancelled,self.aiLoopID==id else { return }
                let delay=max(0.25,3-Date().timeIntervalSince(started))
                try? await Task.sleep(nanoseconds:UInt64(delay*1_000_000_000))
            }
        }
    }
    var chartReviewCount:Int {
        guard let epic=selected?.epic else { return 0 }
        return isLive ? brokerPositions.filter{$0.epic==epic}.count:ledger.positions(for:epic).count
    }
    private func chartReviewInputs(now:Date)->[ChartReviewInput]? {
        guard let epic=selected?.epic,let q=quote,q.epic==epic,q.valid(at:now) else { return nil }
        if isLive {
            guard let balance=brokerBalance,now.timeIntervalSince(balance.checked)>=0,now.timeIntervalSince(balance.checked)<=10 else { return nil }
            let rows=brokerPositions.filter{$0.epic==epic}
            let inputs=rows.compactMap { p -> ChartReviewInput? in
                guard p.tradeable,["BUY","SELL"].contains(p.direction),let entry=p.level,let pnl=p.upl,
                      p.currency==balance.currency,let observed=p.observed,now.timeIntervalSince(observed)>=(-3),now.timeIntervalSince(observed)<=10,
                      entry.isFinite,entry>0,p.size.isFinite,p.size>0,pnl.isFinite else { return nil }
                return ChartReviewInput(id:p.id,long:p.direction=="BUY",entry:entry,size:p.size,pnl:pnl,stop:p.stopLevel)
            }
            return inputs.count==rows.count ? inputs.sorted{$0.id<$1.id}:nil
        }
        return ledger.positions(for:epic).map{p in ChartReviewInput(id:p.id.uuidString,long:p.long,entry:p.entry,size:p.size,pnl:p.pnl(p.exitPrice(q)),stop:p.stop)}.sorted{$0.id<$1.id}
    }
    var currentChartReviews:[ChartReviewLine] {
        let now=Date()
        guard chartReviewRunning,let snap=chartReviewSnapshot,
              let (q,bars,t)=signalInput(now:now),let atr=t.atr,
              snap.generation==generation,snap.epic==q.epic,snap.frame==resolution,snap.candle==bars.last?.time,
              now.timeIntervalSince(snap.observed)>=0,now.timeIntervalSince(snap.observed)<=15,
              abs(q.mid-snap.mid)<=min(atr,snap.atr)*0.25,
              let rows=chartReviewInputs(now:now),rows.map({$0.id})==snap.lines.map({$0.id}) else { return [] }
        return snap.lines.filter{r in
            guard let price=r.decision.price else { return true }
            return r.long ? price>q.bid:price<q.ask
        }
    }
    private func liveAIControlsProfit(for epic:String)->Bool {
        isLive && LiveExitControl.aiControlsProfit(reviewRunning:chartReviewRunning,reviewedEpic:selected?.epic,positionEpic:epic)
    }
    private func resetLiveProfitControl(for epic:String?) {
        guard isLive else {return}
        liveProfitControlEpoch=UUID()
        guard let epic=epic else {return}
        var changed=false
        for i in managedLive.indices where managedLive[i].epic==epic {
            if managedLive[i].tracker.peak != nil {
                managedLive[i].tracker.peak=nil
                changed=true
            }
        }
        if changed {persistLiveState()}
    }
    func stopChartReview() {
        if chartReviewRunning {resetLiveProfitControl(for:selected?.epic)}
        chartReviewID=UUID();chartReviewTask?.cancel();chartReviewTask=nil
        chartReviewRunning=false;chartReviewSnapshot=nil;chartReviewStatus="AI review stopped"
    }
    func toggleChartReview() {
        if chartReviewRunning { stopChartReview();return }
        guard !signalAPIKey.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { chartReviewStatus="Add OpenAI key in Settings";return }
        guard chartReviewCount>0 else { chartReviewStatus="No open trades";return }
        stopAIReview()
        lastAIExitStatus=nil
        let id=UUID();chartReviewID=id;chartReviewRunning=true;chartReviewStatus="Review active"
        resetLiveProfitControl(for:selected?.epic)
        chartReviewTask=Task { [weak self] in
            while !Task.isCancelled {
                guard let self=self,self.chartReviewID==id,self.chartReviewRunning else { return }
                let started=Date()
                if !self.inBackground && !self.suspended && !self.liveBusy {
                    if self.chartReviewCount==0 && self.authenticated && (!self.isLive || self.brokerBalance != nil) {
                        self.stopChartReview();self.chartReviewStatus=self.lastAIExitStatus ?? "No open trades";return
                    }
                    await self.reviewChartPositions(loop:id)
                }
                guard !Task.isCancelled,self.chartReviewID==id else {return}
                let delay=max(0.25,3-Date().timeIntervalSince(started))
                try? await Task.sleep(nanoseconds:UInt64(delay*1_000_000_000))
            }
        }
    }
    private func reviewChartPositions(loop:UUID) async {
        guard chartReviewID==loop,chartReviewRunning,!aiBusy,!liveBusy,!inBackground,!suspended else { return }
        let now=Date(),key=signalAPIKey.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !key.isEmpty else {stopChartReview();chartReviewStatus="API key required";return}
        guard let (q,bars,t)=signalInput(now:now),let last=bars.last,let atr=t.atr,atr>0,
              let rsi=t.rsi,let fast=t.ema9,let slow=t.ema21,let ema50=t.ema50,let macd=t.macd,let signal=t.macdSignal,
              let rows=chartReviewInputs(now:now),!rows.isEmpty,rows.count<=10 else {chartReviewStatus="Waiting for fresh trade data";return}
        let g=generation,frame=resolution,account=activeAccountID,mode=brokerMode
        aiBusy=true;defer{aiBusy=false}
        let details:[[String:Any]]=rows.enumerated().map { i,p in
            var item:[String:Any]=["slot":i,"side":p.long ? "BUY":"SELL","entry":p.entry,"size":p.size,"pnl":p.pnl]
            if let stop=p.stop,stop.isFinite {item["stop"]=stop}
            return item
        }
        let indicators:[String:Double]=["rsi":rsi,"ema9":fast,"ema21":slow,"ema50":ema50,"macd":macd,"signal":signal,"atr":atr]
        let history:[[String:Double]]=bars.suffix(20).map{["high":$0.high,"low":$0.low,"close":$0.close]}
        let data:[String:Any]=["market":q.epic,"timeframe":frame,"bid":q.bid,"ask":q.ask,"indicators":indicators,"candles":history,"positions":details,"currency":isLive ? (brokerBalance?.currency ?? "USD"):"USD"]
        let item:[String:Any]=["type":"object","properties":["slot":["type":"integer"],"action":["type":"string","enum":["HOLD","CLOSE_NOW","CLOSE_AT"]],"price":["type":["number","null"]]],"required":["slot","action","price"],"additionalProperties":false]
        let schema:[String:Any]=["type":"object","properties":["reviews":["type":"array","items":item]],"required":["reviews"],"additionalProperties":false]
        do {
            let input=try JSONSerialization.data(withJSONObject:data)
            let format:[String:Any]=["type":"json_schema","name":"chart_review","strict":true,"schema":schema]
            let body:[String:Any]=["model":"gpt-6-luna","store":false,"reasoning":["effort":"low"],"max_output_tokens":512,"instructions":"Review supplied open positions only. Exactly one review per slot. HOLD, CLOSE_NOW, or CLOSE_AT. CLOSE_NOW can trigger a market exit in the app; choose HOLD if evidence is insufficient. CLOSE_AT is advisory: a plausible favorable future executable price within two ATR, above bid for BUY, below ask for SELL. Price null for HOLD or CLOSE_NOW. Never widen stops, override native protection, or claim certainty. Do not invent external data or submit orders.","input":String(decoding:input,as:UTF8.self),"text":["format":format]]
            var req=URLRequest(url:URL(string:"https://api.openai.com/v1/responses")!)
            req.httpMethod="POST";req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization");req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.httpBody=try JSONSerialization.data(withJSONObject:body)
            let d=UserDefaults.standard,day=Int(floor(now.timeIntervalSince1970/86400))
            let count=d.integer(forKey:"nexatrade.signal.ai.day")==day ? d.integer(forKey:"nexatrade.signal.ai.calls"):0
            d.set(day,forKey:"nexatrade.signal.ai.day");d.set(count+1,forKey:"nexatrade.signal.ai.calls");aiCallsToday=count+1
            chartReviewStatus="Reviewing…"
            let (payload,response)=try await aiSession.data(for:req)
            guard !Task.isCancelled,!inBackground,chartReviewID==loop,chartReviewRunning,generation==g,resolution==frame,
                  signalAPIKey.trimmingCharacters(in:.whitespacesAndNewlines)==key else {return}
            guard let http=response as? HTTPURLResponse,(200..<300).contains(http.statusCode) else {
                let code=(response as? HTTPURLResponse)?.statusCode ?? 0
                stopChartReview();chartReviewStatus="AI stopped · HTTP "+String(code);return
            }
            guard let json=try JSONSerialization.jsonObject(with:payload) as? [String:Any],
                  let decisions=ChartReviewEnvelope.parse(json,sides:rows.map{$0.long},bid:q.bid,ask:q.ask,atr:atr) else {
                stopChartReview();chartReviewStatus="AI stopped · invalid response";return
            }
            let lines=decisions.map{r in ChartReviewLine(id:rows[r.slot].id,long:rows[r.slot].long,entry:rows[r.slot].entry,decision:r)}
            chartReviewSnapshot=ChartReviewSnapshot(generation:g,epic:q.epic,frame:frame,candle:last.time,mid:q.mid,atr:atr,observed:now,lines:lines)
            let valid=currentChartReviews
            chartReviewStatus=valid.isEmpty ? "Market changed · refreshing":"Review active"
            // Only validated CLOSE_NOW actions. No HOLD or CLOSE_AT order mutation.
            let exits=valid.filter{$0.decision.action == .close}
            for line in exits {
                guard let p=rows.first(where:{$0.id==line.id}) else {continue}
                let auth=AIExitAuthorization(loop:loop,generation:g,account:account,mode:mode,epic:q.epic,frame:frame,candle:last.time,requested:now,mid:q.mid,atr:atr,position:p.identity)
                guard aiExitStillValid(auth),!liveBusy else {continue}
                if isLive {
                    guard !pendingLive,managesLive(line.id) else {
                        lastAIExitStatus="AI CLOSE NOW · external or uncertain deal requires manual close"
                        continue
                    }
                    // Detach cancellation of the review loop from an already submitted
                    // broker request. Stopping review still prevents any unsent exit.
                    let execution=Task { await self.performLiveClose(line.id,automatic:true,ai:auth) }
                    await execution.value
                } else if let id=UUID(uuidString:line.id) {
                    manualClose(q.epic,positionID:id,aiExit:true)
                    if !ledger.positions.contains(where:{$0.id==id}) {
                        lastAIExitStatus="AI closed paper trade"
                    }
                }
                chartReviewSnapshot=nil
                if let status=lastAIExitStatus {chartReviewStatus=status}
                if Task.isCancelled || chartReviewID != loop || pendingLive {break}
            }
        } catch {
            if chartReviewID==loop && !Task.isCancelled {stopChartReview();chartReviewStatus="AI stopped · network/API error"}
        }
    }
    private func aiExitStillValid(_ auth:AIExitAuthorization)->Bool {
        let now=Date()
        guard chartReviewRunning,chartReviewID==auth.loop,generation==auth.generation,
              brokerMode==auth.mode,activeAccountID==auth.account,authenticated,!inBackground,!suspended,
              resolution==auth.frame,selected?.epic==auth.epic,
              let (q,bars,t)=signalInput(now:now),bars.last?.time==auth.candle,let atr=t.atr,
              AIExitIdentity.fresh(requested:auth.requested,now:now,originalMid:auth.mid,currentMid:q.mid,originalATR:auth.atr,currentATR:atr),
              let rows=chartReviewInputs(now:now),let p=rows.first(where:{$0.id==auth.position.id}),
              auth.position.matches(p.identity) else {return false}
        return true
    }
    func saveSignalKey() {
        let key=signalAPIKey.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !key.isEmpty else { aiReviewStatus="Enter an OpenAI API key"; return }
        do { try SignalKeyStore.save(key); aiReviewStatus="Key saved on device · verify a signal to test" }
        catch { aiReviewStatus="Keychain save failed" }
    }
    func forgetSignalKey() {
        stopChartReview()
        invalidateAI(); aiVerificationEnabled=false; signalAPIKey=""
        do { try SignalKeyStore.remove(); aiReviewStatus="API key removed" }
        catch { aiReviewStatus="Keychain removal failed" }
    }
    func verifySignal() async {
        guard aiVerificationEnabled,!chartReviewRunning,!aiBusy,!liveBusy,!inBackground,!suspended else { return }
        let key=signalAPIKey.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !key.isEmpty else { aiReviewStatus="Enter API key in Settings"; return }
        let now=Date()
        guard let (q,bars,t)=signalInput(now:now),let last=bars.last,let atr=t.atr,atr>0 else { aiReviewStatus="Waiting for fresh market data"; return }
        let local=SignalAssessment.evaluate(t,quote:q,previousClose:last.close)
        guard t.rsi != nil,t.ema9 != nil,t.ema21 != nil,t.ema50 != nil,t.macd != nil,t.macdSignal != nil else { aiReviewStatus="Waiting for complete indicators"; return }
        let d=UserDefaults.standard,day=Int(floor(now.timeIntervalSince1970/86400))
        let count=d.integer(forKey:"nexatrade.signal.ai.day")==day ? d.integer(forKey:"nexatrade.signal.ai.calls"):0
        aiCallsToday=count
        let g=generation,frame=resolution,revision=UUID()
        aiRevision=revision; aiBusy=true
        defer { aiBusy=false }
        let barData:[[String:Double]]=bars.suffix(30).map{["high":$0.high,"low":$0.low,"close":$0.close]}
        let indicatorData:[String:Double]=["rsi":t.rsi ?? 0,"ema9":t.ema9 ?? 0,"ema21":t.ema21 ?? 0,"ema50":t.ema50 ?? 0,"macd":t.macd ?? 0,"macdSignal":t.macdSignal ?? 0,"atr":atr,"bbUpper":t.bollingerUpper ?? 0,"bbLower":t.bollingerLower ?? 0]
        let marketData:[String:Any]=["epic":q.epic,"timeframe":frame,"bid":q.bid,"ask":q.ask,"quote_epoch":q.time.timeIntervalSince1970,"local_direction":local.side.rawValue,"indicator_agreement":local.score,"indicators":indicatorData,"completed_bars":barData]
        let schema:[String:Any]=["type":"object","properties":["bias":["type":"string","enum":["BULLISH","BEARISH","NEUTRAL"]],"action":["type":"string","enum":["BUY","SELL","WAIT"]],"confidence":["type":"integer"],"reason":["type":"string"]],"required":["bias","action","confidence","reason"],"additionalProperties":false]
        do {
            let input=try JSONSerialization.data(withJSONObject:marketData)
            guard let inputText=String(data:input,encoding:.utf8) else { throw APIError.invalid }
            let format:[String:Any]=["type":"json_schema","name":"signal_review","strict":true,"schema":schema]
            let body:[String:Any]=["model":"gpt-6-luna","store":false,"reasoning":["effort":"low"],"max_output_tokens":512,"instructions":"Review only the supplied selected-market snapshot. Independently assess indicator alignment, spread and momentum. Return market bias BULLISH, BEARISH or NEUTRAL and action BUY, SELL or WAIT. BUY requires bullish bias; SELL requires bearish bias. WAIT may have any bias. Confidence is a subjective evidence score 0-100, not a win probability. Prefer WAIT for conflicting or insufficient evidence. Reason at most 8 words. Never claim future certainty or invent market/news data. No execution authority or sizing changes.","input":inputText,"text":["format":format]]
            var req=URLRequest(url:URL(string:"https://api.openai.com/v1/responses")!)
            req.httpMethod="POST"; req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization"); req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.httpBody=try JSONSerialization.data(withJSONObject:body)
            d.set(day,forKey:"nexatrade.signal.ai.day"); d.set(count+1,forKey:"nexatrade.signal.ai.calls"); aiCallsToday=count+1
            aiReviewStatus="Luna reviewing…"
            let (data,response)=try await aiSession.data(for:req)
            guard !Task.isCancelled,!inBackground,aiRevision==revision,generation==g,aiVerificationEnabled,signalAPIKey.trimmingCharacters(in:.whitespacesAndNewlines)==key else { return }
            guard let http=response as? HTTPURLResponse,(200..<300).contains(http.statusCode) else {
                let code=(response as? HTTPURLResponse)?.statusCode ?? 0
                stopAIReview(); aiReviewStatus="Review stopped · HTTP "+String(code)+" · check API access / quota"; return
            }
            guard let json=try JSONSerialization.jsonObject(with:data) as? [String:Any],let result=SignalAIResult.parse(json) else { stopAIReview(); aiReviewStatus="Review stopped · incomplete AI response"; return }
            signalReview=SignalReview(result:result,generation:g,epic:q.epic,timeframe:frame,candle:last.time,midpoint:q.mid,atr:atr,observed:now)
            aiReviewStatus=currentAIResult==nil ? "Market changed · review expired":"Review complete"
        } catch {
            if aiRevision==revision && !Task.isCancelled { stopAIReview(); aiReviewStatus="Review stopped · check network and API access" }
        }
    }
    func acceptPaperSignal(_ side:TradeSignal) {
        guard !isLive,side != .wait,currentSignal==side,signalCanEnter else { decision="Signal changed or AI verification required"; return }
        scanTask?.cancel(); scanTask=nil
        quickExitMode=true; smartLockEnabled=true; timeExitEnabled=false
        testEntry(long:side.long,managedSignal:true)
    }
    private func safeDealID(_ id:String)->Bool {
        !id.isEmpty && id.count<=128 && id.utf8.allSatisfy{($0>=48 && $0<=57)||($0>=65 && $0<=90)||($0>=97 && $0<=122)||$0==45||$0==95}
    }
    private func loadLiveState() {
        guard !activeAccountID.isEmpty else { return }
        let d=UserDefaults.standard
        pendingLive=d.bool(forKey:pendingStateKey)
        if let data=d.data(forKey:liveStateKey) {
            if let deals=try? JSONDecoder().decode([ManagedLiveDeal].self,from:data) { managedLive=deals }
            else if let old=try? JSONDecoder().decode(ManagedLiveDeal.self,from:data) { managedLive=[old] }
            else { managedLive=[];pendingLive=true }
        } else { managedLive=[] }
        liveOrderStatus=pendingLive ? "Uncertain prior order · review in Capital.com; new entries blocked":"Live ready for preflight"
    }
    private func persistLiveState() {
        guard !activeAccountID.isEmpty else { return }
        let d=UserDefaults.standard
        d.set(pendingLive,forKey:pendingStateKey)
        if !managedLive.isEmpty,let data=try? JSONEncoder().encode(managedLive) { d.set(data,forKey:liveStateKey) }
        else { d.removeObject(forKey:liveStateKey) }
        d.synchronize()
    }
    private func startLiveMonitor() {
        liveMonitor?.cancel()
        let attempt=loginAttempt
        liveMonitor=Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds:3_000_000_000)
                guard !Task.isCancelled,let self=self,self.loginAttempt==attempt,self.isLive,self.authenticated else { return }
                if !self.suspended && !self.inBackground && !self.liveBusy && (!self.managedLive.isEmpty || !self.brokerPositions.isEmpty || Date().timeIntervalSince(self.brokerBalance?.checked ?? .distantPast)>7) {
                    await self.refreshBrokerAccount()
                }
            }
        }
    }
    private func reconcileManagedLive() {
        guard !pendingLive,!managedLive.isEmpty else { return }
        let openIDs=Set(brokerPositions.map{$0.id})
        managedLive.removeAll{!openIDs.contains($0.id)}
        var exitRequest:(id:String,reason:LiveLocalExitReason)?
        for index in managedLive.indices {
            var deal=managedLive[index]
            guard let p=brokerPositions.first(where:{$0.id==deal.id}),
                  p.epic==deal.epic,p.direction==deal.direction,abs(p.size-deal.size)<1e-8,p.currency=="USD",p.contractSize==1,deal.matchesLeverage(p.leverage) else {
                liveOrderStatus="Managed deal changed externally · check broker"; continue
            }
            guard let pnl=p.upl,p.tradeable,let observed=p.observed,Date().timeIntervalSince(observed)>=(-3),Date().timeIntervalSince(observed)<=10 else {continue}
            let protected=p.stopLevel.map{deal.direction=="BUY" ? $0>=deal.stop-1e-8:$0<=deal.stop+1e-8} ?? false
            let assessment=selected?.epic==deal.epic ? signalAssessment:.waiting
            let cut=SignalExitPolicy.invalidated(long:deal.direction=="BUY",pnl:pnl,plannedLoss:deal.tracker.plannedLoss,assessment:assessment,held:deal.opened.map{Date().timeIntervalSince($0)} ?? 0)
            let reason=deal.tracker.exitReason(pnl:pnl,protected:protected,adverseSignal:cut,aiOwnsProfit:liveAIControlsProfit(for:deal.epic))
            managedLive[index]=deal
            if let reason=reason {
                // Protective exits take precedence over profit-only requests.
                if exitRequest==nil || (exitRequest?.reason == .profitRatchet && reason != .profitRatchet) {
                    exitRequest=(deal.id,reason)
                }
            }
        }
        persistLiveState()
        if let exit=exitRequest {
            let epoch=liveProfitControlEpoch
            liveOrderStatus=exit.reason.rawValue+" · exit requested"
            Task { await self.performLiveClose(exit.id,automatic:true,ai:nil,localReason:exit.reason,profitEpoch:epoch) }
        } else {
            let reviewed=managedLive.filter{liveAIControlsProfit(for:$0.epic)}.count
            liveOrderStatus=reviewed>0 ? "AI profit control · "+String(reviewed)+" reviewed · loss protection active":"Managing "+String(managedLive.count)+" verified live trades"
        }
    }
    private func livePreflight(_ side:TradeSignal) async throws -> LiveTicket {
        let requested=tradeAmountUSD,marginMode=usesMarginAmount,riskPercent=effectiveLiveRiskPercent
        let attempt=loginAttempt,g=generation
        // A scheduled read-only refresh may already be in progress. Wait briefly,
        // rather than treating the collision as an absent signal or position slot.
        for _ in 0..<30 {
            if !refreshingBroker { break }
            try await Task.sleep(nanoseconds:100_000_000)
        }
        guard !refreshingBroker else { throw APIError.http(0,"Broker account refresh still running; try again") }
        guard loginAttempt==attempt,generation==g,!inBackground,!suspended,!Task.isCancelled else { throw APIError.http(0,"Account or market changed") }
        guard validTradeAmount else { throw APIError.http(0,"Enter a USD amount from $0.01 to $25") }
        guard isLive,authenticated,!pendingLive,managedLive.count<maxPositions,side != .wait,currentSignal==side,signalCanEnter,let market=selected else { throw APIError.http(0,"Fresh signal and free position slot required") }
        await refreshBrokerAccount()
        guard loginAttempt==attempt,generation==g,let b=brokerBalance,b.currency=="USD",Date().timeIntervalSince(b.checked)<10,
              brokerPositions.count<maxPositions,Set(brokerPositions.map{$0.id})==Set(managedLive.map{$0.id}) else { throw APIError.http(0,"Two-trade limit or unverified broker positions; refresh account") }
        var reservedExposure=0.0,reservedRisk=0.0
        for p in brokerPositions {
            guard let deal=managedLive.first(where:{$0.id==p.id}),let level=p.level,let stop=p.stopLevel,
                  p.currency=="USD",p.contractSize==1,deal.matchesLeverage(p.leverage),p.epic==deal.epic,p.direction==deal.direction,
                  abs(p.size-deal.size)<1e-8,level.isFinite,level>0,stop.isFinite,stop>0,
                  (deal.direction=="BUY" ? stop>=deal.stop-1e-8:stop<=deal.stop+1e-8) else { throw APIError.http(0,"Existing position protection cannot be verified") }
            reservedExposure+=level*p.size*deal.verifiedMarginRate
            reservedRisk+=max(deal.tracker.plannedLoss,abs(level-stop)*p.size)
        }
        let (orders,_)=try await request("workingorders")
        guard let working=orders["workingOrders"] as? [[String:Any]],working.isEmpty else { throw APIError.http(0,"Existing working orders or unavailable order snapshot") }
        let (prefs,_)=try await request("accounts/preferences")
        if brokerPositions.contains(where:{$0.epic==market.epic}),prefs["hedgingMode"] as? Bool != true { throw APIError.http(0,"Separate same-market deals require broker hedging mode") }
        let (detail,_)=try await request("markets/"+market.epic)
        guard loginAttempt==attempt,generation==g,currentSignal==side,signalCanEnter,let q=quote,q.epic==market.epic,q.valid(at:Date()) else { throw APIError.http(0,"Market or signal changed") }
        guard let instrument=detail["instrument"] as? [String:Any],instrument["epic"] as? String==market.epic else {throw APIError.http(0,"Broker contract details unavailable")}
        guard instrument["currency"] as? String=="USD" else {throw APIError.http(0,"Contract currency is not verified USD")}
        guard let lot=instrument["lotSize"] as? Double,lot==1 else {throw APIError.http(0,"Unit contract size not verified")}
        guard let type=instrument["type"] as? String,let leverages=prefs["leverages"] as? [String:Any],
              let leverage=(leverages[type] as? [String:Any])?["current"] as? Double else {throw APIError.http(0,"Broker leverage unavailable for this instrument")}
        let marginRate:Double?
        if marginMode {
            guard let rate=LiveRiskCheck.verifiedMarginRate(leverage:leverage,factor:instrument["marginFactor"] as? Double,unit:instrument["marginFactorUnit"] as? String) else {
                throw APIError.http(0,"Broker margin percentage or leverage is not verified")
            }
            marginRate=rate
        } else {
            guard leverage==1 else {throw APIError.http(0,"Broker leverage is "+leverage.formatted()+"x; fully funded mode requires 1:1")}
            marginRate=nil
        }
        guard let rules=detail["dealingRules"] as? [String:Any],let minRule=rules["minDealSize"] as? [String:Any],minRule["unit"] as? String=="POINTS",
              let minimum=minRule["value"] as? Double,let incrementRule=rules["minSizeIncrement"] as? [String:Any],let increment=incrementRule["value"] as? Double,let stopRule=rules["minStopOrProfitDistance"] as? [String:Any],
              let minStop=stopRule["value"] as? Double,let stopUnit=stopRule["unit"] as? String else {throw APIError.http(0,"Broker quantity, increment or stop rules unavailable")}
        let maxRule=rules["maxDealSize"] as? [String:Any]
        let maxSize=maxRule?["value"] as? Double
        if marginMode {guard maxRule?["unit"] as? String=="POINTS",incrementRule["unit"] as? String=="POINTS",let maxSize=maxSize,maxSize.isFinite,maxSize>=minimum else {throw APIError.http(0,"Broker maximum size or quantity increments unverified")}}
        guard let snap=detail["snapshot"] as? [String:Any],snap["marketStatus"] as? String=="TRADEABLE",
              let decimals=snap["decimalPlacesFactor"] as? Int,let delay=snap["delayTime"] as? Double,delay==0 else {throw APIError.http(0,"Market not tradable or fresh undelayed quote unavailable")}
        let fundedLimit=max(0,min(min(100,b.balance,b.available)*0.25,min(100,b.balance,b.available)*0.5-reservedExposure))
        guard requested<=fundedLimit+1e-9 else {throw APIError.http(0,"Amount exceeds funded "+(marginMode ? "margin":"exposure")+" limit "+fundedLimit.formatted(.currency(code:"USD")))}
        let entry=side.long ? q.ask:q.bid
        let minimumFunded=minimum*entry*(marginRate ?? 1)
        guard requested+1e-9>=minimumFunded else {throw APIError.http(0,"Amount below broker minimum "+(marginMode ? "estimated margin ":"exposure ")+minimumFunded.formatted(.currency(code:"USD").precision(.fractionLength(2...4))))}
        guard let limits=LiveRiskCheck.plannedRiskLimits(balance:b.balance,available:b.available,marginMode:marginMode,marginRiskPercent:riskPercent,reservedRisk:reservedRisk) else {throw APIError.http(0,"Planned-loss budget unavailable")}
        let lossLimit=limits.perOrder
        if let minLoss=LiveRiskCheck.minimumPlannedLoss(quote:q,long:side.long,minimumSize:minimum,minimumStop:minStop,stopUnit:stopUnit,decimals:decimals,stopPercent:stopPercent,spreadRisk:spreadRisk),minLoss>lossLimit+1e-9 {
            throw APIError.http(0,"Minimum order planned loss "+minLoss.formatted(.currency(code:"USD").precision(.fractionLength(4)))+" exceeds limit "+max(0,lossLimit).formatted(.currency(code:"USD").precision(.fractionLength(4))))
        }
        guard Date().timeIntervalSince(b.checked)<10 else {throw APIError.http(0,"Account snapshot expired during checks; try again")}
        guard requested==tradeAmountUSD,marginMode==usesMarginAmount,riskPercent==effectiveLiveRiskPercent,!inBackground,!suspended,!Task.isCancelled,let risk=LiveRiskCheck.plan(balance:b.balance,available:b.available,quote:q,long:side.long,minimumSize:minimum,lotSize:lot,leverage:leverage,minimumStop:minStop,stopUnit:stopUnit,decimals:decimals,stopPercent:stopPercent,spreadRisk:spreadRisk,requestedExposure:requested,sizeIncrement:increment,reservedExposure:reservedExposure,reservedRisk:reservedRisk,marginRate:marginRate,maximumSize:maxSize,marginRiskPercent:riskPercent) else {
            throw APIError.http(0,"Minimum size, stop, spread or first-cent feasibility fails risk checks")
        }
        return LiveTicket(account:b.accountID,epic:market.epic,side:side,risk:risk,requestedAmount:requested,marginMode:marginMode,marginRiskPercent:riskPercent)
    }
    private func confirmedDeal(_ reference:String) async throws -> [String:Any] {
        guard safeDealID(reference) else { throw APIError.invalid }
        for _ in 0..<5 {
            do { let (result,_)=try await request("confirms/"+reference); return result }
            catch APIError.http(404,_) { try await Task.sleep(nanoseconds:700_000_000) }
        }
        throw APIError.invalid
    }
    // A tap on the clearly labelled live-order button authorizes exactly one
    // attempt. Fetch fresh broker rules and signal once; no preview/requote loop.
    func executeLiveSignal(_ side:TradeSignal) async {
        guard !liveBusy,!pendingLive,isLive,authenticated,!inBackground,!suspended else { return }
        liveBusy=true
        liveOrderStatus="Checking live signal, funding and broker rules…"
        defer { liveBusy=false }
        do {
            let checked=try await livePreflight(side)
            guard !Task.isCancelled,!inBackground,!suspended,isLive,authenticated,
                  checked.account==activeAccountID,checked.epic==selected?.epic,
                  checked.side==currentSignal,signalCanEnter,
                  checked.requestedAmount==tradeAmountUSD,checked.marginMode==usesMarginAmount,
                  checked.marginRiskPercent==effectiveLiveRiskPercent else {
                throw APIError.http(0,"Signal, amount or account changed before submission")
            }
            liveOrderStatus="Submitting one live order…"
            pendingLive=true; persistLiveState()
            let (reply,_)=try await request("positions",body:["epic":checked.epic,"direction":checked.side.rawValue,"size":checked.risk.size,"stopLevel":checked.risk.stop])
            guard let reference=reply["dealReference"] as? String else { throw APIError.invalid }
            let confirmation=try await confirmedDeal(reference)
            if confirmation["dealStatus"] as? String=="REJECTED" {
                pendingLive=false; persistLiveState(); liveOrderStatus="Broker rejected order"; return
            }
            guard confirmation["dealStatus"] as? String=="ACCEPTED",
                  let affected=confirmation["affectedDeals"] as? [[String:Any]],affected.count==1,
                  affected[0]["status"] as? String=="OPENED",let id=affected[0]["dealId"] as? String,safeDealID(id),!managesLive(id) else { throw APIError.invalid }
            let (actual,_)=try await request("positions/"+id)
            guard let p=actual["position"] as? [String:Any],let m=actual["market"] as? [String:Any],
                  p["dealId"] as? String==id,m["epic"] as? String==checked.epic,
                  p["direction"] as? String==checked.side.rawValue,let size=p["size"] as? Double,abs(size-checked.risk.size)<1e-8,
                  p["currency"] as? String=="USD",p["contractSize"] as? Double==1,let actualLeverage=p["leverage"] as? Double,
                  LiveRiskCheck.leverageMatches(actual:actualLeverage,configured:checked.risk.leverage,rate:checked.risk.marginRate),
                  let level=p["level"] as? Double,let stop=p["stopLevel"] as? Double,level.isFinite,level>0,stop.isFinite,stop>0,
                  checked.risk.acceptsFill(level:level,stop:stop,size:size,long:checked.side.long,allowMarketMovement:checked.marginMode) else {
                liveOrderStatus="Order accepted but fill/stop verification failed · close or check Capital.com immediately"
                await refreshBrokerAccount(); return
            }
            managedLive.append(ManagedLiveDeal(id:id,epic:checked.epic,direction:checked.side.rawValue,size:size,stop:stop,opened:Date(),tracker:LiveExitTracker(plannedLoss:max(checked.risk.plannedLoss,abs(level-stop)*size)),leverage:actualLeverage,marginRate:checked.risk.marginRate))
            pendingLive=false; persistLiveState()
            await refreshBrokerAccount()
            liveOrderStatus="Live trade confirmed · automatic profit/loss management"
        } catch {
            liveOrderStatus=error.localizedDescription+(pendingLive ? " · outcome uncertain; do not retry. Check Capital.com.":"")
        }
    }
    func closeLiveDeal(_ id:String) async {
        await performLiveClose(id,automatic:false,ai:nil)
    }
    private func localExitStillAllowed(_ id:String,reason:LiveLocalExitReason,epoch:UUID?)->Bool {
        guard let deal=managedLive.first(where:{$0.id==id}) else {return false}
        return LiveExitControl.allowsLocalSubmission(reason:reason,aiOwnsProfit:liveAIControlsProfit(for:deal.epic),scheduledEpoch:epoch,currentEpoch:liveProfitControlEpoch)
    }
    private func performLiveClose(_ id:String,automatic:Bool,ai:AIExitAuthorization?,localReason:LiveLocalExitReason?=nil,profitEpoch:UUID?=nil) async {
        guard isLive,authenticated,!liveBusy,safeDealID(id),brokerPositions.contains(where:{$0.id==id}) else { return }
        if automatic {
            guard !pendingLive,managesLive(id),ai != nil || localReason != nil else { return }
            if let reason=localReason, !localExitStillAllowed(id,reason:reason,epoch:profitEpoch) {return}
        }
        if let ai=ai {
            guard !refreshingBroker,ai.position.id==id,aiExitStillValid(ai) else {return}
            lastAIExitStatus="AI CLOSE NOW · submitting"
        }
        liveBusy=true
        defer { liveBusy=false }
        let wasPending=pendingLive
        do {
            let (detail,_)=try await request("positions/"+id)
            guard let p=detail["position"] as? [String:Any],p["dealId"] as? String==id else { throw APIError.invalid }
            if let ai=ai {
                guard aiExitStillValid(ai),!pendingLive,let deal=managedLive.first(where:{$0.id==id}),
                      let m=detail["market"] as? [String:Any],m["epic"] as? String==ai.epic,
                      m["marketStatus"] as? String=="TRADEABLE",let side=p["direction"] as? String,["BUY","SELL"].contains(side),
                      let entry=p["level"] as? Double,let size=p["size"] as? Double,
                      p["currency"] as? String=="USD",p["contractSize"] as? Double==1,deal.matchesLeverage(p["leverage"] as? Double),
                      ai.position.matches(AIExitIdentity(id:id,long:side=="BUY",entry:entry,size:size)) else {
                    lastAIExitStatus="AI exit skipped · position or market changed";return
                }
            }
            if let reason=localReason, !localExitStillAllowed(id,reason:reason,epoch:profitEpoch) {
                liveOrderStatus="Queued local profit exit cancelled · review mode changed"
                return
            }
            pendingLive=true; persistLiveState()
            let (reply,_)=try await request("positions/"+id,method:"DELETE")
            guard let reference=reply["dealReference"] as? String else { throw APIError.invalid }
            let confirmation=try await confirmedDeal(reference)
            if confirmation["dealStatus"] as? String=="REJECTED" {
                pendingLive=wasPending; persistLiveState(); liveOrderStatus="Broker rejected close"
                if ai != nil {lastAIExitStatus="AI exit rejected by broker"}
                return
            }
            guard confirmation["dealStatus"] as? String=="ACCEPTED" else { throw APIError.invalid }
            await refreshBrokerAccount()
            guard brokerBalance != nil,!brokerPositions.contains(where:{$0.id==id}) else { throw APIError.invalid }
            managedLive.removeAll{$0.id==id}
            pendingLive=wasPending; persistLiveState()
            if ai != nil {
                liveOrderStatus="AI CLOSE NOW · broker confirmed closed"
                lastAIExitStatus=liveOrderStatus;log(liveOrderStatus)
            } else if let reason=localReason {
                liveOrderStatus=reason.rawValue+" · broker confirmed closed"
                log(liveOrderStatus)
            } else {liveOrderStatus="Broker confirmed position closed"}
        } catch {
            liveOrderStatus=error.localizedDescription+(pendingLive ? " · outcome uncertain; check broker before retrying":"")
            if ai != nil {lastAIExitStatus=pendingLive ? "AI exit uncertain · check Capital.com":"AI exit failed · "+error.localizedDescription}
        }
    }
    func restoreAccount() async {
        guard !restoredAccount else { return }
        restoredAccount=true
        // Remove only the retired cloud-agent credential; preserve broker credentials.
        let retiredKey:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"uk.zeshanbarvi.nexatrade.openai",kSecAttrAccount as String:"personal-agent-key",kSecAttrSynchronizable as String:false]
        let retiredStatus=SecItemDelete(retiredKey as CFDictionary)
        if retiredStatus != errSecSuccess && retiredStatus != errSecItemNotFound { log("Retired OpenAI key could not be removed from Keychain") }
        do {
            if let saved=try DemoCredentialStore.load(brokerMode) {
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
        guard !liveBusy else { return }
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
        guard !liveBusy else { return }
        disconnect()
        setAutoConnect(false)
        rememberAccount=false
        identifier=""; apiKey=""; password=""
        do {
            try DemoCredentialStore.remove(brokerMode)
            hasSavedAccount=false
            credentialStatus="Saved credentials removed"
        } catch {
            hasSavedAccount=false
            credentialStatus="Could not delete Keychain item — retry Forget saved account"
        }
    }
    func connect() async {
        guard !connecting,!liveBusy else { return }
        let typed = !apiKey.isEmpty || !password.isEmpty
        let credentials: DemoCredentials
        if typed {
            credentials=DemoCredentials(identifier:identifier.trimmingCharacters(in:.whitespacesAndNewlines),key:apiKey.trimmingCharacters(in:.whitespacesAndNewlines),password:password)
        } else {
            do {
                guard let saved=try DemoCredentialStore.load(brokerMode), rememberAccount else { status="Enter "+brokerMode.label+" credentials"; return }
                credentials=saved
            } catch { status="Saved credentials unavailable"; return }
        }
        guard !credentials.identifier.isEmpty,!credentials.key.isEmpty,!credentials.password.isEmpty else { status="Enter all three "+brokerMode.label+" credential fields"; return }
        disconnect()
        let attempt=UUID(); loginAttempt=attempt; connecting=true
        pendingCredentials=credentials
        status="Connecting to Capital.com "+brokerMode.label
        defer {
            if loginAttempt==attempt { connecting=false; pendingCredentials=nil }
        }
        do {
            let (session,http) = try await request("session", body:["identifier":credentials.identifier,"password":credentials.password,"encryptedPassword":false])
            guard loginAttempt==attempt else { return }
            guard let a=http.value(forHTTPHeaderField:"CST"),let b=http.value(forHTTPHeaderField:"X-SECURITY-TOKEN") else { throw APIError.invalid }
            cst=a; security=b; authenticated=true; identifier=credentials.identifier
            if rememberAccount {
                do {
                    try DemoCredentialStore.save(credentials,mode:brokerMode)
                    hasSavedAccount=true
                    credentialStatus="Saved in iOS Keychain"
                } catch { credentialStatus="Keychain save failed — credentials not confirmed saved" }
            }
            password=""; apiKey=""
            activeAccountID=session["currentAccountId"] as? String ?? ""
            status=brokerMode.label+" authenticated"; log(status)
            if isLive {
                loadLiveState()
                await refreshBrokerAccount()
                startLiveMonitor()
            }
            guard loginAttempt==attempt else { return }
            if !isLive,let p=ledger.position { await choose(Market(epic:p.epic,name:p.epic)) }
            else if let m=selected { await choose(m) }
            else { await findMarkets() }
        } catch {
            guard loginAttempt==attempt else { return }
            status=error.localizedDescription; log(status)
        }
    }
    // Read-only screening; no signal is required and no order can be submitted here.
    func scanEligibility() async {
        guard authenticated,validTradeAmount,!eligibilityRunning,!liveBusy,!inBackground,!suspended else {return}
        let id=UUID(),attempt=loginAttempt,mode=brokerMode,amount=tradeAmountUSD,frame=resolution,stop=stopPercent,marginMode=usesMarginAmount,riskPercent=effectiveLiveRiskPercent
        eligibilityID=id;eligibilityRunning=true;eligibilityRows=[];eligibilityCheckedAt=nil
        eligibilityAmount=amount;eligibilityMode=mode;eligibilityMarginMode=marginMode;eligibilityRiskPercent=riskPercent
        defer {if eligibilityID==id {eligibilityRunning=false}}
        func active()->Bool {
            !Task.isCancelled && eligibilityID==id && loginAttempt==attempt && authenticated &&
            brokerMode==mode && tradeAmountUSD==amount && resolution==frame && stopPercent==stop && usesMarginAmount==marginMode && effectiveLiveRiskPercent==riskPercent &&
            !inBackground && !suspended && !liveBusy
        }
        var prefs:[String:Any]=[:]
        var funding:BrokerBalance?
        var reservedExposure=0.0,reservedRisk=0.0
        if mode == .live {
            guard !refreshingBroker,!pendingLive else {eligibilityStatus="Refresh account or resolve pending orders first";return}
            await refreshBrokerAccount()
            guard active(),let b=brokerBalance,b.currency=="USD",brokerPositions.count<maxPositions,
                  Set(brokerPositions.map{$0.id})==Set(managedLive.map{$0.id}) else {
                eligibilityStatus="Live account unavailable, unverified positions or two slots occupied";return
            }
            funding=b
            for p in brokerPositions {
                guard let deal=managedLive.first(where:{$0.id==p.id}),let level=p.level,let sl=p.stopLevel,
                      p.currency=="USD",p.contractSize==1,deal.matchesLeverage(p.leverage),p.epic==deal.epic,p.direction==deal.direction,
                      abs(p.size-deal.size)<1e-8,level.isFinite,level>0,sl.isFinite,sl>0,
                      (deal.direction=="BUY" ? sl>=deal.stop-1e-8:sl<=deal.stop+1e-8) else {
                    eligibilityStatus="Cannot verify existing position protection";return
                }
                reservedExposure+=level*p.size*deal.verifiedMarginRate
                reservedRisk+=max(deal.tracker.plannedLoss,abs(level-sl)*p.size)
            }
            do {
                let (orders,_)=try await request("workingorders")
                guard active(),let rows=orders["workingOrders"] as? [[String:Any]],rows.isEmpty else {
                    eligibilityStatus="Existing or unverified working orders";return
                }
                let (result,_)=try await request("accounts/preferences")
                guard active() else {return}
                prefs=result
            } catch {if active(){eligibilityStatus="Cannot verify broker preferences · "+error.localizedDescription};return}
        } else if ledger.positions.count>=maxPositions {
            eligibilityStatus="Both paper position slots occupied";return
        }
        let terms=["EUR/USD","USD/JPY","GBP/USD","AUD/USD","NZD/USD","USD/CHF","USD/CAD","Natural Gas","Silver","Gold","Copper","Crude Oil","Apple","Ford","Vodafone","Bitcoin","Ethereum","XRP","Dogecoin"]
        var candidates:[Market]=[]
        var seen=Set<String>()
        func add(_ m:Market) {
            if safeDealID(m.epic),seen.insert(m.epic).inserted {candidates.append(m)}
        }
        if let m=selected {add(m)}
        for m in watchlist {add(m)}
        // Broker-returned EPICs, not an exact hard-coded symbol whitelist.
        for term in terms {
            guard active() else {return}
            eligibilityStatus="Discovering "+term
            do {
                let (result,_)=try await request("markets",query:[.init(name:"searchTerm",value:term)])
                guard active() else {return}
                let rows=result["markets"] as? [[String:Any]] ?? []
                let matched=rows.filter{($0["marketStatus"] as? String) == "TRADEABLE"}
                for row in (matched.isEmpty ? rows:matched).prefix(2) {
                    if let epic=row["epic"] as? String {add(Market(epic:epic,name:row["instrumentName"] as? String ?? epic))}
                }
            } catch {
                if case APIError.http(429,_)=error {eligibilityStatus="Broker rate limit · try again later";return}
            }
            try? await Task.sleep(nanoseconds:250_000_000)
        }
        let list=Array(candidates.prefix(40))
        let interval:Double=frame=="MINUTE_5" ? 300:frame=="MINUTE_15" ? 900:60
        for (index,m) in list.enumerated() {
            guard active() else {return}
            eligibilityStatus="Checking "+String(index+1)+"/"+String(list.count)+" · "+m.name
            do {
                let (history,_)=try await request("prices/"+m.epic,query:[.init(name:"resolution",value:frame),.init(name:"max",value:"20")])
                guard active() else {return}
                let (detail,_)=try await request("markets/"+m.epic)
                guard active() else {return}
                let row=screenMarket(m,detail:detail,history:history,interval:interval,amount:amount,stop:stop,funding:funding,prefs:prefs,reservedExposure:reservedExposure,reservedRisk:reservedRisk,marginMode:marginMode,riskPercent:riskPercent)
                eligibilityRows.append(row)
            } catch {
                if !active(){return}
                eligibilityRows.append(EligibleMarketRow(market:m,eligible:false,minimum:nil,reason:"Broker data unavailable · "+error.localizedDescription))
                if case APIError.http(429,_)=error {eligibilityStatus="Broker rate limit · partial results";eligibilityCheckedAt=Date();return}
            }
            try? await Task.sleep(nanoseconds:250_000_000)
        }
        guard active() else {return}
        eligibilityCheckedAt=Date()
        let count=eligibilityRows.filter{$0.eligible}.count
        eligibilityStatus=list.isEmpty ? "No instruments returned by broker":String(count)+" of "+String(list.count)+" qualify · signals checked separately"
    }
    private func screenMarket(_ m:Market,detail:[String:Any],history:[String:Any],interval:Double,amount:Double,stop:Double,funding:BrokerBalance?,prefs:[String:Any],reservedExposure:Double,reservedRisk:Double,marginMode:Bool,riskPercent:Double)->EligibleMarketRow {
        var minimum:Double?
        var minimumMargin:Double?
        var configuredLeverage:Double?
        func result(_ reason:String,_ eligible:Bool=false)->EligibleMarketRow {
            EligibleMarketRow(market:m,eligible:eligible,minimum:minimum,reason:reason,minimumMargin:minimumMargin,configuredLeverage:configuredLeverage)
        }
        let now=Date()
        guard let snap=detail["snapshot"] as? [String:Any],let instrument=detail["instrument"] as? [String:Any],
              instrument["epic"] as? String==m.epic,
              let bid=snap["bid"] as? Double,let ask=snap["offer"] as? Double,
              let rules=detail["dealingRules"] as? [String:Any] else {return result("Incomplete dealing rules or quote")}
        let minRule=rules["minDealSize"] as? [String:Any]
        let minSize=minRule?["value"] as? Double
        let lot=instrument["lotSize"] as? Double
        if let size=minSize,size.isFinite,size>0,ask.isFinite,ask>0,lot==1,instrument["currency"] as? String=="USD",minRule?["unit"] as? String=="POINTS" {minimum=size*ask}
        guard snap["marketStatus"] as? String=="TRADEABLE" else {return result("Market closed or not tradable")}
        guard let timestamp=snap["updateTimeUTC"] as? String,let date=date(timestamp),snap["delayTime"] as? Double==0 else {return result("Fresh undelayed quote unavailable")}
        let q=Quote(epic:m.epic,bid:bid,ask:ask,time:date)
        guard q.valid(at:now) else {return result("Stale broker quote")}
        // The existing paper math treats price*units as USD; non-USD quotes
        // cannot be screened accurately until FX conversion is implemented.
        guard instrument["currency"] as? String=="USD" else {return result("Non-USD quote · FX conversion not supported")}
        let bars=(history["prices"] as? [[String:Any]] ?? []).compactMap { row -> (Date,Double)? in
            guard let stamp=row["snapshotTimeUTC"] as? String,let d=self.date(stamp),d.addingTimeInterval(interval)<=now,
                  let h=(row["highPrice"] as? [String:Any])?["bid"] as? Double,
                  let l=(row["lowPrice"] as? [String:Any])?["bid"] as? Double,h.isFinite,l.isFinite,h>=l,l>0 else {return nil}
            return (d,h-l)
        }.sorted{$0.0<$1.0}
        guard bars.count>=10,let last=bars.last,now.timeIntervalSince(last.0)<interval*3 else {return result("Not enough recent candles")}
        let range=bars.suffix(10).map{$0.1}.reduce(0,+)/10
        let risk=SpreadRisk(typicalSpread:nil,recentRange:range)
        if let b=funding {
            let capital=min(100,b.balance,b.available)
            let limit=max(0,min(capital*0.25,capital*0.5-reservedExposure))
            guard lot==1 else {return result("Unit contract size not verified")}
            guard let type=instrument["type"] as? String,let leverages=prefs["leverages"] as? [String:Any],
                  let leverage=(leverages[type] as? [String:Any])?["current"] as? Double else {return result("Broker leverage unavailable")}
            configuredLeverage=leverage
            let marginRate:Double?
            if marginMode {
                guard let rate=LiveRiskCheck.verifiedMarginRate(leverage:leverage,factor:instrument["marginFactor"] as? Double,unit:instrument["marginFactorUnit"] as? String) else {return result("Broker margin percentage unavailable")}
                marginRate=rate
                minimumMargin=minimum.map{$0*rate}
            } else {
                guard leverage==1 else {return result("Broker leverage "+leverage.formatted()+"x; fully funded mode requires 1:1")}
                marginRate=nil
            }
            guard amount<=limit+1e-9 else {return result("Amount exceeds funded "+(marginMode ? "margin":"exposure")+" limit "+limit.formatted(.currency(code:"USD")))}
            guard let minSize=minSize,minSize.isFinite,minSize>0,minRule?["unit"] as? String=="POINTS",
                  let step=(rules["minSizeIncrement"] as? [String:Any])?["value"] as? Double,
                  let sr=rules["minStopOrProfitDistance"] as? [String:Any],let minStop=sr["value"] as? Double,
                  let unit=sr["unit"] as? String,let decimals=snap["decimalPlacesFactor"] as? Int else {return result("Broker quantity or stop rules missing")}
            let maxRule=rules["maxDealSize"] as? [String:Any]
            let maxSize=maxRule?["value"] as? Double
            if marginMode {guard maxRule?["unit"] as? String=="POINTS",(rules["minSizeIncrement"] as? [String:Any])?["unit"] as? String=="POINTS",let maxSize=maxSize,maxSize.isFinite,maxSize>=minSize else {return result("Broker maximum size or quantity increments unverified")}}
            let fundedMinimum=minSize*q.bid*(marginRate ?? 1)
            guard amount+1e-9>=fundedMinimum else {return result("Below minimum "+(marginMode ? "estimated margin":"exposure")+" "+fundedMinimum.formatted(.currency(code:"USD").precision(.fractionLength(2...4))))}
            if brokerPositions.contains(where:{$0.epic==m.epic}),prefs["hedgingMode"] as? Bool != true {return result("Separate position requires hedging mode")}
            guard let limits=LiveRiskCheck.plannedRiskLimits(balance:b.balance,available:b.available,marginMode:marginMode,marginRiskPercent:riskPercent,reservedRisk:reservedRisk) else {return result("Planned-loss budget unavailable")}
            let lossLimit=limits.perOrder
            let losses=[true,false].compactMap{long in
                LiveRiskCheck.minimumPlannedLoss(quote:q,long:long,minimumSize:minSize,minimumStop:minStop,stopUnit:unit,decimals:decimals,stopPercent:stop,spreadRisk:risk)
            }
            if let lowest=losses.min(),lowest>lossLimit+1e-9 {
                return result("Minimum planned loss "+lowest.formatted(.currency(code:"USD").precision(.fractionLength(4)))+" exceeds limit "+max(0,lossLimit).formatted(.currency(code:"USD").precision(.fractionLength(4))))
            }
            let passes=[true,false].filter{long in
                LiveRiskCheck.plan(balance:b.balance,available:b.available,quote:q,long:long,minimumSize:minSize,lotSize:1,leverage:leverage,minimumStop:minStop,stopUnit:unit,decimals:decimals,stopPercent:stop,spreadRisk:risk,requestedExposure:amount,sizeIncrement:step,reservedExposure:reservedExposure,reservedRisk:reservedRisk,marginRate:marginRate,maximumSize:maxSize,marginRiskPercent:riskPercent) != nil
            }
            guard !passes.isEmpty else {return result("Minimum size, stop, spread or first-cent feasibility failed")}
            return result(passes.count==2 ? "BUY / SELL screening passed":"Only "+(passes[0] ? "BUY":"SELL")+" screening passed",true)
        }
        // Demo fractional sizing is not a promise of a live broker order.
        let plans=[true,false].map{long in
            ledger.plan(q,long:long,targetPct:targetPercent/100,stopPct:stop/100,quickExit:true,smartLock:true,exposureCap:effectiveExposure,spreadRisk:risk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:allowOppositePositions,requestedExposure:amount,now:now)
        }
        let passed=plans.filter{$0.position != nil}
        guard !passed.isEmpty else {return result(plans[0].reason)}
        let warning=passed.contains{$0.reason.hasPrefix("Small paper trade")}
        return result(warning ? "Paper only · $0.01 lock may take longer":"Paper sizing checks passed",true)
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
        invalidateAI()
        generation=UUID(); reconnectTask?.cancel(); reconnectTask=nil; scanTask?.cancel(); scanTask=nil; reader?.cancel(); pinger?.cancel(); watchdog?.cancel(); socket?.cancel(with:.goingAway,reason:nil)
        socket=nil; reader=nil; pinger=nil; watchdog=nil; quote=nil; lastTick=nil; lastQuote=nil; spreadSamples.removeAll(); liveQuotes.removeAll(); trackedEpics.removeAll(); secondaryBars.removeAll(); secondarySpreads.removeAll(); secondaryStatus.removeAll(); secondaryChecking.removeAll(); secondarySignals.removeAll(); secondarySignalTimes.removeAll()
        brokerRules=nil
        if !isLive && ledger.position != nil { exitStatus="Waiting for fresh broker quote" }
        marketTradeable=false; statusChecked = .distantPast; checkingStatus=false
    }
    func disconnect() {
        guard !liveBusy else { return }
        cancelEligibility();eligibilityRows=[];eligibilityCheckedAt=nil;eligibilityStatus="Connect to check markets"
        stopAIReview()
        stopChartReview()
        liveMonitor?.cancel(); liveMonitor=nil; managedLive=[]; pendingLive=false
        loginAttempt=UUID(); connecting=false; pendingCredentials=nil
        endBackgroundGrace(); stopStream(); authenticated=false; cst=""; security=""; status="Disconnected"; suspended=false
        activeAccountID=""; brokerBalance=nil; brokerPositions=[]; brokerRules=nil; refreshingBroker=false; brokerSnapshotStatus="Not connected"
        brokerHistory=[];historyLoading=false;historyStatus="Refresh to load last 7 days"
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
            let rules=json["dealingRules"] as? [String:Any]
            func rule(_ key:String)->Double? { (rules?[key] as? [String:Any])?["value"] as? Double }
            let instrument=json["instrument"] as? [String:Any]
            let snapshotData=json["snapshot"] as? [String:Any]
            brokerRules=BrokerMarketRules(minimumSize:rule("minDealSize"),minimumSizeUnit:(rules?["minDealSize"] as? [String:Any])?["unit"] as? String,sizeIncrement:rule("minSizeIncrement"),minimumStop:rule("minStopOrProfitDistance"),stopUnit:(rules?["minStopOrProfitDistance"] as? [String:Any])?["unit"] as? String,lotSize:instrument?["lotSize"] as? Double,currency:instrument?["currency"] as? String,instrumentType:instrument?["type"] as? String,decimals:snapshotData?["decimalPlacesFactor"] as? Int)
            let snapshot=json["snapshot"] as? [String:Any]
            marketTradeable = snapshot?["marketStatus"] as? String == "TRADEABLE"
            statusChecked=Date()
        } catch { if generation==g { statusChecked = .distantPast; log("Entry status check failed: "+error.localizedDescription) } }
    }
    func choose(_ m: Market, keepArmed: Bool? = nil) async {
        guard authenticated, !suspended,!liveBusy else { return }
        if chartReviewRunning,selected?.epic != m.epic {
            resetLiveProfitControl(for:selected?.epic)
            resetLiveProfitControl(for:m.epic)
            chartReviewSnapshot=nil
        }
        stopStream(); selected=m; selectedAt=Date(); candles=[]; lastAgentCandle=nil; agentSignal=nil; agentReport="Loading market history"; status="Loading broker market"
        let g=generation
        await loadHistory()
        guard generation==g else { return }
        await checkMarket(m,generation:g)
        guard generation==g else { return }
        let ws=api.webSocketTask(with:URL(string:"wss://api-streaming-capital.backend-capital.com/connect")!)
        socket=ws; ws.resume()
        do {
            trackedEpics=Set([m.epic]+(isLive ? []:ledger.positions.map{$0.epic}))
            try await send(ws,destination:"marketData.subscribe",payload:["epics":Array(trackedEpics).sorted()])
            guard generation==g else { return }
            status="Waiting for live quotes"
            scanStatus="Selected market · "+m.name+" · manual entries"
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
                    let open=self.isLive ? []:self.ledger.positions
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
        if epic != selected?.epic { handleSecondary(q); return }
        if let previous=lastQuote, previous.time==q.time, previous.bid==q.bid, previous.ask==q.ask { return }
        lastTick=q.time; lastQuote=q; quote=q; status="Live quotes • Capital.com"
        spreadSamples.removeAll{q.time.timeIntervalSince($0.0)>120}
        spreadSamples.append((q.time,q.ask-q.bid))
        if spreadSamples.count>120 { spreadSamples.removeFirst(spreadSamples.count-120) }
        if Date().timeIntervalSince(statusChecked)>15, let m=selected, !checkingStatus {
            let g=generation; Task { await checkMarket(m,generation:g) }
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
        if !isLive && !ledger.positions(for:q.epic).isEmpty {
            if marketTradeable && Date().timeIntervalSince(statusChecked)<30 { managePositions(q) }
            else { exitStatus="Waiting for tradable market confirmation" }
        }
        // Quote callbacks never create positions.
    }
    private func testEntry(long: Bool,managedSignal:Bool=false) {
        guard !isLive,currentSignal != .wait,currentSignal.long==long,signalCanEnter else { decision="Fresh user-selected signal required"; return }
        guard validTradeAmount,entrySlotsAvailable else {decision="Invalid amount or two trades already open";return}
        guard authenticated, let q=quote, q.valid(at:Date()), marketTradeable,
              Date().timeIntervalSince(statusChecked)<30 else {
            decision="Test entry blocked — waiting for fresh tradable quote"; log(decision); return
        }
        let result=ledger.plan(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,
            cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:spreadRisk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:allowOppositePositions,requestedExposure:tradeAmountUSD)
        guard var position=result.position else { decision=result.reason; log(decision); return }
        if managedSignal { position.signalManaged=true }
        ledger.store(position)
        save()
        decision="Paper trade opened · automatic exits active"
        if result.reason.hasPrefix("Small paper trade") { log(result.reason) }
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
        let side=currentSignal == .sell ? false:true
        let plan=ledger.plan(q,long:side,targetPct:targetPercent/100,stopPct:stopPercent/100,
            cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:spreadRisk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:allowOppositePositions,requestedExposure:tradeAmountUSD)
        guard let p=plan.position else { return plan.reason }
        let spreadText=plan.spreadCost.formatted(.currency(code:"USD").precision(.fractionLength(2...6)))
        let lossText=abs(p.pnl(p.stop)).formatted(.currency(code:"USD").precision(.fractionLength(2...6)))
        let bufferText=abs(p.exitPrice(q)-p.stop).formatted(.number.precision(.fractionLength(2...8)))
        let activationText=p.profitActivation.formatted(.currency(code:"USD"))
        let moveText=abs(p.effectiveTarget-p.entry).formatted(.number.precision(.fractionLength(6)))
        let details=["Indicative "+(side ? "BUY":"SELL")+" · spread "+spreadText,
                "planned stop loss "+lossText,
                "stop buffer "+bufferText,
                "activation "+activationText,
                "target move "+moveText].joined(separator:" · ")
        return plan.reason.hasPrefix("Small paper trade") ? plan.reason+"\n"+details:details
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
            if (secondaryBars[epic]?.count ?? 0)<50 { await loadSecondaryExitHistory(epic,generation:g) }
        } catch {
            if generation==g { secondaryStatus[epic]=(false,Date()) }
        }
    }
    private func loadSecondaryExitHistory(_ epic:String,generation g:UUID) async {
        do {
            let (json,_)=try await request("prices/"+epic,query:[.init(name:"resolution",value:resolution),.init(name:"max",value:"100")])
            guard generation==g,trackedEpics.contains(epic) else { return }
            let history=(json["prices"] as? [[String:Any]] ?? []).compactMap { p -> Candle? in
                guard let t=p["snapshotTimeUTC"] as? String,let stamp=date(t),
                      let o=(p["openPrice"] as? [String:Any])?["bid"] as? Double,
                      let h=(p["highPrice"] as? [String:Any])?["bid"] as? Double,
                      let l=(p["lowPrice"] as? [String:Any])?["bid"] as? Double,
                      let c=(p["closePrice"] as? [String:Any])?["bid"] as? Double else { return nil }
                return Candle(time:stamp,open:o,high:h,low:l,close:c)
            }
            var merged:[Date:Candle]=[:]
            for b in history { merged[b.time]=b }
            for b in secondaryBars[epic] ?? [] { merged[b.time]=b }
            secondaryBars[epic]=Array(merged.values.sorted{$0.time<$1.time}.suffix(120))
        } catch { if generation==g { log(epic+" · exit history unavailable") } }
    }
    private func exitAssessment(_ q:Quote,now:Date)->SignalAssessment {
        let seconds:Double=resolution=="MINUTE_5" ? 300:resolution=="MINUTE_15" ? 900:60
        let bars=(q.epic==selected?.epic ? candles:(secondaryBars[q.epic] ?? [])).filter{$0.time.addingTimeInterval(seconds)<=now}
        guard q.valid(at:now),let last=bars.last,now.timeIntervalSince(last.time)<seconds*3,
              let t=TechnicalIndicators.calculate(bars.map{TechnicalBar(high:$0.high,low:$0.low,close:$0.close)}) else { return .waiting }
        return SignalAssessment.evaluate(t,quote:q,previousClose:last.close)
    }
    private func managePositions(_ q:Quote) {
        guard !isLive else { return }
        let now=Date()
        let analysis=exitAssessment(q,now:now)
        var changed=false
        for p in ledger.positions(for:q.epic) {
            let timed=false
            let assessment=analysis
            let risk=max(0,-p.pnl(p.stop))
            let cut=SignalExitPolicy.invalidated(long:p.long,pnl:p.pnl(p.exitPrice(q)),plannedLoss:risk,assessment:assessment,held:now.timeIntervalSince(p.opened))
            if let t=ledger.evaluate(q,timeLimit:timed,positionID:p.id,signalExit:cut,now:now) {
                changed=true
                exitStatus="Closed: "+t.reason
                log(q.epic+" · "+t.reason+" · "+t.pnl.formatted(.currency(code:"USD")))
            } else if let updated=ledger.positions.first(where:{$0.id==p.id}),updated.stop != p.stop || updated.peakProfit != p.peakProfit || updated.bestPrice != p.bestPrice { changed=true }
        }
        if changed { save() }
    }
    private func handleSecondary(_ q: Quote) {
        guard !isLive else { return }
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
        if !ledger.positions(for:epic).isEmpty {
            guard secondaryStatus[epic]?.0==true, now.timeIntervalSince(secondaryStatus[epic]?.1 ?? .distantPast)<30 else { return }
            managePositions(q)
        }
        // Secondary quote callbacks manage existing positions only.
    }
    private func updateSubscriptions(_ g: UUID) async {
        guard generation==g, let ws=socket else { return }
        var desired=Set(ledger.positions.map{$0.epic})
        if let m=selected { desired.insert(m.epic) }
        // All existing positions keep their subscriptions, even if the user
        // lowers the entry capacity. Extra candidates compete for free slots.
        let streamLimit=max(6,maxPositions+2)
        for candidate in rankedMarkets where desired.count<streamLimit {
            let epic=candidate.market.epic
            if !desired.contains(epic) { desired.insert(epic) }
        }
        let removed=trackedEpics.subtracting(desired)
        let added=desired.subtracting(trackedEpics)
        do {
            if !removed.isEmpty { try await send(ws,destination:"marketData.unsubscribe",payload:["epics":Array(removed).sorted()]) }
            guard generation==g else { return }
            if !added.isEmpty { try await send(ws,destination:"marketData.subscribe",payload:["epics":Array(added).sorted()]) }
            guard generation==g else { return }
            trackedEpics=desired
            for e in removed { liveQuotes.removeValue(forKey:e); secondarySpreads.removeValue(forKey:e); secondaryStatus.removeValue(forKey:e) }
            scanStatus="Streaming "+String(desired.count)+" markets · "+String(ledger.positions.count)+"/"+String(maxPositions)+" positions"
        } catch { if generation==g { log("Parallel subscription failed: "+error.localizedDescription); stopStream(); scheduleReconnect() } }
    }
    func refreshTradingMode() {
        scanTask?.cancel(); scanTask=nil
        if scannerEnabled {
            if armed { startScanner() }
        } else {
            scanStatus="Selected market only · "+(selected?.name ?? "choose a market")
            rankedMarkets=[]
            if let m=selected,authenticated { Task { await choose(m) } }
        }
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
                        if let winner=winner {
                            Task { [weak self] in
                                guard let self=self,self.scannerActive(g) else { return }
                                await self.choose(winner.market,keepArmed:true)
                            }
                            return
                        }
                    } else { await self.updateSubscriptions(g) }
                } else if self.scannerEnabled { self.scanStatus="Managing "+String(self.ledger.positions.count)+" open positions" }
                else { self.scanStatus="Selected market only · "+(self.selected?.name ?? "choose a market"); return }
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
            rankedMarkets=[]; scanChecked=0; scanEligible=0
            scanStatus="No available markets found — retrying"
            return nil
        }
        var results:[RankedMarket]=[]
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
                let model=agentEnabled ? LocalMarketAgent.analyze(closes):nil
                let fast=closes.suffix(5).reduce(0,+)/5
                let slow=closes.suffix(20).reduce(0,+)/20
                let move=q.bid-closes[closes.count-3]
                let fallback:Bool?=abs(move)>max((ask-bid)*0.25,q.mid*0.00005) ? move>0:nil
                let classic:Bool?=abs(fast-slow)/slow>0.0005 && (fast>slow ? move>0:move<0) ? fast>slow:nil
                let direction=agentEnabled ? (model?.direction ?? (responsiveEntries ? fallback:nil)) : (classic ?? (responsiveEntries ? fallback:nil))
                guard let long=direction else { continue }
                let risk=SpreadRisk(typicalSpread:nil,recentRange:avgRange)
                let plan=ledger.plan(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,
                    cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),
                    adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,
                    exposureCap:effectiveExposure,spreadRisk:risk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:allowOppositePositions,now:now)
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
    func manualClose(_ epic: String,positionID:UUID?=nil,aiExit:Bool=false) {
        guard !isLive else { return }
        guard let current=ledger.positions.first(where:{$0.epic==epic && (positionID==nil || $0.id==positionID)}) else { return }
        guard let q=liveQuotes[epic], (epic==selected?.epic ? marketTradeable && Date().timeIntervalSince(statusChecked)<30 : secondaryStatus[epic]?.0==true && Date().timeIntervalSince(secondaryStatus[epic]?.1 ?? .distantPast)<30),
              let t=ledger.evaluate(q,manual:true,positionID:current.id,aiExit:aiExit) else { log("Cannot close without a fresh quote or while market is reported closed"); return }
        save(); exitStatus="Closed: "+t.reason; log((aiExit ? "AI CLOSE NOW • ":"Manual exit • ")+t.pnl.formatted(.currency(code:"USD")))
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
        invalidateAI()
        chartReviewSnapshot=nil
        if chartReviewRunning { chartReviewStatus="Paused in background" }
        if aiReviewRunning { aiReviewStatus="Review paused in background" }
        guard authenticated,!isLive, armed || !ledger.positions.isEmpty else {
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
        if isLive { await refreshBrokerAccount() }
        let staleOpen = !isLive && ledger.positions.contains { liveQuotes[$0.epic]?.valid(at:now) != true }
        let staleFeed=liveQuotes.values.allSatisfy { !$0.valid(at:now) }
        if wasSuspended || socket==nil || staleOpen || staleFeed {
            if let m=selected { await choose(m) }
            else if !isLive,let p=ledger.positions.first { await choose(Market(epic:p.epic,name:p.epic)) }
            else if armed { startScanner() }
        } else if armed && scanTask==nil { startScanner() }
    }
    func reconnectSelected() async { if authenticated, let m=selected { await choose(m) } }
}
struct ChartExitLine {
    let price:Double
    let label:String
    let color:Color
    let advisory:Bool
}
struct CandleChart: View {
    let candles:[Candle]
    var position: Position? = nil
    var liveBid:Double? = nil
    var extraLines:[ChartExitLine]=[]
    var body: some View {
        Canvas { context,size in
            guard let ch=candles.map({$0.high}).max(), let cl=candles.map({$0.low}).min(), !candles.isEmpty else { return }
            let extras=extraLines.filter{$0.price.isFinite && $0.price>0}
            let high=max(ch,position?.effectiveTarget ?? ch,position?.stop ?? ch,position?.entry ?? ch,liveBid ?? ch,extras.map{$0.price}.max() ?? ch)
            let low=min(cl,position?.effectiveTarget ?? cl,position?.stop ?? cl,position?.entry ?? cl,liveBid ?? cl,extras.map{$0.price}.min() ?? cl)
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
                let lines:[(Double,Color,String)]=[(p.entry,.blue,"Entry"),(p.effectiveTarget,.green,p.quickExit==true && p.smartLock==true ? "Lock":"TP"),(p.stop,.red,"SL")]
                for (price,color,label) in lines {
                    var line=Path(); line.move(to:CGPoint(x:0,y:y(price))); line.addLine(to:CGPoint(x:plotWidth,y:y(price)))
                    context.stroke(line,with:.color(color),style:StrokeStyle(lineWidth:1,dash:[4,3]))
                    context.draw(Text(label).font(.system(size:10,weight:.bold)).foregroundColor(color),at:CGPoint(x:18,y:y(price)-8))
                }
            }
            // AI targets are visual guidance only; the real stop/lock stays visible.
            var labelY:[CGFloat]=[]
            for (index,marker) in extras.enumerated() {
                let yy=y(marker.price)
                var line=Path();line.move(to:CGPoint(x:0,y:yy));line.addLine(to:CGPoint(x:plotWidth,y:yy))
                context.stroke(line,with:.color(marker.color),style:StrokeStyle(lineWidth:marker.advisory ? 1.5:1,dash:marker.advisory ? [7,3]:[4,3]))
                // Keep nearby advisory labels apart without moving their actual lines.
                var ly=max(7,min(size.height-7,yy-8))
                for _ in 0..<extras.count {
                    if labelY.contains(where:{abs($0-ly)<12}) {ly=max(7,min(size.height-7,ly+12))}
                    else {break}
                }
                labelY.append(ly)
                let x=min(max(24,plotWidth-30),CGFloat(46+(index%3)*62))
                context.draw(Text(marker.label).font(.system(size:9,weight:.bold)).foregroundColor(marker.color),at:CGPoint(x:x,y:ly))
            }
            if let bid=liveBid {
                let yy=y(bid)
                var line=Path();line.move(to:CGPoint(x:0,y:yy));line.addLine(to:CGPoint(x:plotWidth,y:yy))
                context.stroke(line,with:.color(.orange),lineWidth:1.5)
                let rect=CGRect(x:plotWidth+1,y:max(0,min(size.height-18,yy-9)),width:70,height:18)
                context.fill(Path(roundedRect:rect,cornerRadius:3),with:.color(.orange))
                context.draw(Text(bid.formatted(.number.precision(.fractionLength(2...5)))).font(.system(size:9,weight:.bold)).foregroundColor(.black),at:CGPoint(x:rect.midX,y:rect.midY))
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
    @State private var eligibleOnly=false
    @State private var expandedTrades=Set<UUID>()
    @State private var closeCandidate:BrokerPositionRow?
    @State private var showCloseConfirmation=false
    private var mainTabs:some View {
        TabView {
            homeTab
            marketsTab
            signalsTab
            portfolioTab
            settingsTab
        }
    }
    var body:some View {
        mainTabs.tint(.green).preferredColorScheme(appearance==1 ? .light : appearance==2 ? .dark : nil)
        .task { await vm.restoreAccount() }
        .alert("Close real-money position?",isPresented:$showCloseConfirmation,presenting:closeCandidate){ p in
            Button("Close "+p.direction,role:.destructive){Task{await vm.closeLiveDeal(p.id)}}
            Button("Cancel",role:.cancel){}
        } message:{p in Text(p.epic+" · size "+p.size.formatted()+" · closes at broker market price.")}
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

    private func compactPositionRow(_ p:Position) -> some View {
        TimelineView(.periodic(from:.now,by:1)) { ctx in
            let live=vm.liveQuotes[p.epic].flatMap { $0.valid(at:ctx.date) ? $0:nil }
            let pnl=live.map { p.pnl(p.exitPrice($0)) }
            VStack(alignment:.leading,spacing:5) {
                HStack(spacing:8) {
                    VStack(alignment:.leading,spacing:3) {
                        HStack(spacing:5) {
                            Text(p.epic).font(.subheadline.bold()).lineLimit(1)
                            Text(p.long ? "BUY":"SELL").font(.caption2.bold()).foregroundStyle(p.long ? Color.green:Color.red)
                            if p.peakProfit != nil {
                                Image(systemName:"lock.fill").font(.caption2).foregroundStyle(.green).accessibilityLabel("Profit lock active")
                            }
                        }
                        Text("Entry "+p.entry.formatted(.number.precision(.fractionLength(2...6)))+" · "+String(max(0,Int(ctx.date.timeIntervalSince(p.opened))))+"s")
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength:4)
                    VStack(alignment:.trailing,spacing:3) {
                        if let value=pnl {
                            Text((value>0 ? "+":"")+value.formatted(.currency(code:"USD").precision(.fractionLength(2...4))))
                                .font(.subheadline.bold().monospacedDigit()).foregroundStyle(value>=0 ? Color.green:Color.red).lineLimit(1).minimumScaleFactor(0.65)
                        } else { Text("Stale").font(.caption).foregroundStyle(.orange) }
                        if let q=live { Text((p.long ? "Bid ":"Ask ")+p.exitPrice(q).formatted(.number.precision(.fractionLength(2...6)))).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Button {
                        vm.manualClose(p.epic,positionID:p.id)
                    } label: {
                        Image(systemName:"xmark.circle.fill").font(.title3).foregroundStyle(.red).frame(width:38,height:44)
                    }.buttonStyle(.plain).disabled(live==nil).accessibilityLabel("Close "+p.epic+" paper trade")
                }
                Button {
                    if expandedTrades.contains(p.id) { expandedTrades.remove(p.id) } else { expandedTrades.insert(p.id) }
                } label: {
                    HStack(spacing:4) {
                        Text(expandedTrades.contains(p.id) ? "Hide details":"Details")
                        Image(systemName:expandedTrades.contains(p.id) ? "chevron.up":"chevron.down")
                        Spacer()
                        if let peak=p.peakProfit { Text("Peak "+peak.formatted(.currency(code:"USD").precision(.fractionLength(2...4)))).foregroundStyle(.green) }
                        else if let value=pnl,p.quickExit==true { Text("To lock "+max(0,p.profitActivation-value).formatted(.currency(code:"USD").precision(.fractionLength(2...4)))) }
                    }.font(.caption2).foregroundStyle(.secondary)
                }.buttonStyle(.plain)
                if expandedTrades.contains(p.id) {
                    Divider()
                    Text("Units "+p.size.formatted(.number.precision(.fractionLength(2...8))))
                    Text("Stop "+p.stop.formatted(.number.precision(.fractionLength(2...6)))).foregroundStyle(.red)
                    Text((p.smartLock==true ? "Lock activation ":"Target ")+p.effectiveTarget.formatted(.number.precision(.fractionLength(2...6)))).foregroundStyle(.green)
                    if let bid=p.openingBid,let ask=p.openingAsk {
                        Text("Spread cost "+((ask-bid)*p.size).formatted(.currency(code:"USD").precision(.fractionLength(2...4))))
                    }
                    if let q=live { Text("Distance to target "+max(0,p.long ? p.effectiveTarget-p.exitPrice(q):p.exitPrice(q)-p.effectiveTarget).formatted(.number.precision(.fractionLength(2...6)))) }
                }
            }.font(.caption).padding(.horizontal,10).padding(.vertical,6)
                .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:10))
        }
    }

    private var modePicker:some View {
        Picker("Account",selection:Binding(get:{vm.brokerMode},set:{mode in Task { await vm.switchBrokerMode(mode) }})) {
            Text("Demo").tag(BrokerMode.demo)
            Text("Live").tag(BrokerMode.live)
        }.pickerStyle(.segmented).disabled(vm.connecting || vm.liveBusy || !vm.ledger.positions.isEmpty || (vm.isLive && (vm.liveManagedID != nil || vm.liveUnresolved || !vm.brokerPositions.isEmpty)))
    }
    private var brokerAccountPanel:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("LIVE ACCOUNT · MANUAL ENTRIES").font(.caption.bold()).foregroundStyle(.orange)
            if let b=vm.brokerBalance {
                Text("Account ••••"+String(b.accountID.suffix(4))).font(.caption).foregroundStyle(.secondary)
                HStack { metric("Broker balance",b.balance.formatted(.currency(code:b.currency))); metric("Available",b.available.formatted(.currency(code:b.currency))) }
                HStack { metric("Broker P&L",b.pnl.formatted(.currency(code:b.currency))); metric("Open positions",String(vm.brokerPositions.count)) }
                Text("As of "+b.checked.formatted(date:.omitted,time:.standard)).font(.caption2)
            }
            Text(vm.brokerSnapshotStatus).font(.caption).foregroundStyle(.secondary)
            Button("Refresh live account"){Task{await vm.refreshBrokerAccount()}}.buttonStyle(.bordered).disabled(!vm.authenticated)
            Text("Live entries submit on your BUY/SELL tap. Two verified positions maximum; $100 funded-capital ceiling. AI review controls profit exits for the reviewed market; protective exits remain active. Optional margin mode uses broker leverage without changing broker settings.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private var homeTab: some View {
        NavigationStack {
                ScrollView {
                    VStack(alignment:.leading,spacing:16) {
                        Text("NexaTrade AI").font(.largeTitle.bold())
                        modePicker
                        NavigationLink("Exit manager & risk settings"){botTab}.font(.subheadline)
                        if vm.isLive {
                            brokerAccountPanel
                            livePositionPanel
                            Text(vm.status).font(.caption)
                            technicalPanel()
                        } else {
                        Text("PAPER ONLY · CAPITAL.COM").font(.caption.bold()).foregroundStyle(.green)
                        liveEquityHeader
                        HStack { metric("Balance",vm.ledger.balance.formatted(.currency(code:"USD"))); metric("Trades",String(vm.ledger.trades.count)) }
                        Text(vm.status).font(.footnote)
                        Text(vm.scanStatus).font(.caption).foregroundStyle(.secondary)
                        Text(vm.decision).font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Text("Open trades").font(.headline)
                            Text(String(vm.ledger.positions.count)+"/"+String(vm.maxPositions)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Spacer()
                            Button { Task { await vm.reconnectSelected() } } label: {
                                Image(systemName:"arrow.clockwise").font(.subheadline).frame(width:44,height:36)
                            }.accessibilityLabel("Reconnect market feed")
                        }
                        if vm.ledger.positions.isEmpty {
                            Text("No open paper trades").font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            LazyVStack(spacing:6) {
                                ForEach(vm.ledger.positions) { p in
                                    compactPositionRow(p)
                                }
                            }
                        }
                        Text("Exit manager · "+(vm.ledger.positions.isEmpty ? "Waiting for your entry":"Monitoring positions")).font(.subheadline.bold()).foregroundStyle(.green)
                        Text("Open trades only from Signals. Exit monitoring requires fresh quotes and active app execution.").font(.caption).foregroundStyle(.secondary)
                        }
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
                    technicalPanel(showClose:true)
                    if let r=vm.brokerRules {
                        VStack(alignment:.leading,spacing:4) {
                            Text("Broker dealing rules").font(.headline)
                            Text("Minimum size: "+indicatorText(r.minimumSize)+" · Increment: "+indicatorText(r.sizeIncrement)).font(.caption)
                            Text("Minimum stop/target distance: "+indicatorText(r.minimumStop)+" "+(r.stopUnit ?? "")).font(.caption)
                        }
                    }
                    Text("Broker bid candles • virtual fills use bid/ask")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding()
            }.navigationTitle("Markets")
        }.tabItem { Label("Markets", systemImage: "chart.bar.xaxis") }
    }

    private func indicatorText(_ value:Double?,digits:Int=5)->String {
        value.map{$0.formatted(.number.precision(.fractionLength(0...digits)))} ?? "—"
    }
    private func technicalPanel(showClose:Bool=false)->some View {
        let seconds:Double=vm.resolution=="MINUTE_5" ? 300 : vm.resolution=="MINUTE_15" ? 900:60
        let now=Date()
        let bars=vm.candles.filter{$0.time.addingTimeInterval(seconds)<=now}
        let snapshot=TechnicalIndicators.calculate(bars.map{TechnicalBar(high:$0.high,low:$0.low,close:$0.close)})
        return VStack(alignment:.leading,spacing:9) {
            HStack {
                Text("Technical indicators").font(.headline)
                Spacer(minLength:4)
                if showClose { chartCloseControl }
            }
            Text("Completed "+(vm.resolution=="MINUTE_5" ? "5m":vm.resolution=="MINUTE_15" ? "15m":"1m")+" candles · "+String(bars.count)).font(.caption).foregroundStyle(.secondary)
            if let last=bars.last {
                Text("Last close "+last.time.addingTimeInterval(seconds).formatted(date:.abbreviated,time:.shortened)+(now.timeIntervalSince(last.time)>seconds*3 ? " · stale":"")).font(.caption2).foregroundStyle(.secondary)
            }
            HStack {
                metric("RSI 14",indicatorText(snapshot?.rsi,digits:2))
                Text(snapshot?.rsi.map{$0>=70 ? "Overbought":$0<=30 ? "Oversold":"Neutral"} ?? "Warming up")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let rsi=snapshot?.rsi { ProgressView(value:rsi,total:100).tint(rsi>=70 ? .orange:rsi<=30 ? .blue:.green) }
            HStack { metric("EMA 9",indicatorText(snapshot?.ema9)); metric("EMA 21",indicatorText(snapshot?.ema21)); metric("EMA 50",indicatorText(snapshot?.ema50)) }
            HStack { metric("MACD 12/26",indicatorText(snapshot?.macd)); metric("Signal 9",indicatorText(snapshot?.macdSignal)); metric("ATR 14",indicatorText(snapshot?.atr)) }
            HStack { metric("BB upper",indicatorText(snapshot?.bollingerUpper)); metric("BB middle",indicatorText(snapshot?.bollingerMiddle)); metric("BB lower",indicatorText(snapshot?.bollingerLower)) }
            Text("Indicators are informational, not guaranteed signals. Missing history displays —.").font(.caption2).foregroundStyle(.secondary)
        }.padding(12).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:12))
    }
    @ViewBuilder private var chartCloseControl:some View {
        if vm.isLive {
            liveChartCloseControl
        } else {
            paperChartCloseControl
        }
    }
    @ViewBuilder private var liveChartCloseControl:some View {
        let rows=vm.brokerPositions.filter{$0.epic==vm.selected?.epic}
        if rows.count==1,let row=rows.first {
            Button("Close") { selectLiveChartClose(row) }
                .font(.caption.bold()).buttonStyle(.bordered).tint(.red)
                .disabled(vm.liveBusy || !vm.authenticated)
        } else if !rows.isEmpty {
            Menu {
                ForEach(rows) { row in liveChartCloseItem(row) }
            } label: {
                chartCloseMenuLabel(rows.count)
            }.tint(.red).disabled(vm.liveBusy || !vm.authenticated)
        }
    }
    @ViewBuilder private var paperChartCloseControl:some View {
        let rows=vm.ledger.positions.filter{$0.epic==vm.selected?.epic}
        if rows.count==1,let p=rows.first {
            Button("Close") { vm.manualClose(p.epic,positionID:p.id) }
                .font(.caption.bold()).buttonStyle(.bordered).tint(.red)
                .disabled(!vm.authenticated)
        } else if !rows.isEmpty {
            Menu {
                ForEach(rows) { p in paperChartCloseItem(p) }
            } label: {
                chartCloseMenuLabel(rows.count)
            }.tint(.red).disabled(!vm.authenticated)
        }
    }
    private func selectLiveChartClose(_ row:BrokerPositionRow) {
        closeCandidate=row
        showCloseConfirmation=true
    }
    private func chartCloseMenuLabel(_ count:Int)->some View {
        Label("Close ("+String(count)+")",systemImage:"xmark.circle")
            .font(.caption.bold())
    }
    private func liveChartCloseItem(_ row:BrokerPositionRow)->some View {
        let entry=indicatorText(row.level)
        let units=indicatorText(row.size)
        let label=[row.direction,entry,units+" units"].joined(separator:" · ")
        return Button(label,role:.destructive) { selectLiveChartClose(row) }
    }
    private func paperChartCloseItem(_ p:Position)->some View {
        let entry=indicatorText(p.entry)
        let units=indicatorText(p.size)
        let side=p.long ? "BUY":"SELL"
        let label=[side,entry,units+" units"].joined(separator:" · ")
        return Button(label,role:.destructive) { vm.manualClose(p.epic,positionID:p.id) }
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
                eligibilitySection
                Section("Manual search results") {
                    ForEach(Array(vm.markets.prefix(30))) { market in
                        marketPickerRow(market)
                    }
                }
            }
            .navigationTitle("Markets")
            .task { if !vm.eligibilityCurrent || vm.eligibilityRows.isEmpty { await vm.scanEligibility() } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { marketPicker = false }
                }
            }
        }
    }

    private var eligibilitySection:some View {
        Section("Eligible markets · "+vm.tradeAmountUSD.formatted(.currency(code:"USD"))+(vm.usesMarginAmount ? " margin":" exposure")) {
            HStack {
                Button(vm.eligibilityRunning ? "Stop check":"Check markets") {
                    if vm.eligibilityRunning {vm.cancelEligibility()}
                    else {Task {await vm.scanEligibility()}}
                }.disabled(!vm.authenticated || vm.liveBusy)
                Spacer()
                Text(vm.isLive ? "Live":"Demo").font(.caption)
            }
            Text(vm.eligibilityStatus).font(.caption).foregroundStyle(.secondary)
            Toggle("Show eligible only",isOn:$eligibleOnly).font(.subheadline)
            if !vm.eligibilityCurrent {
                Text("Amount or account changed · check again").font(.caption).foregroundStyle(.orange)
            } else {
                if let checked=vm.eligibilityCheckedAt {Text("Screened "+checked.formatted(date:.omitted,time:.standard)+" · indicative, not an order approval").font(.caption2)}
                ForEach(vm.eligibilityRows.filter{!eligibleOnly || $0.eligible}){row in
                    eligibilityRow(row)
                }
                if !vm.eligibilityRunning && vm.eligibilityRows.allSatisfy({!$0.eligible}) && !vm.eligibilityRows.isEmpty {
                    Text("No eligible instruments at this amount. Turn off the filter to see rejection reasons.").font(.caption).foregroundStyle(.orange)
                }
            }
            Text("No automatic entries. Demo fractional sizing differs from live broker quantities. A fresh signal and entry preflight are still required.").font(.caption2).foregroundStyle(.secondary)
        }
    }
    private func eligibilityRow(_ row:EligibleMarketRow)->some View {
        Button {
            marketPicker=false
            Task {await vm.choose(row.market)}
        } label: {
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Text(row.market.name).font(.subheadline.bold())
                    Spacer()
                    Image(systemName:row.eligible ? "checkmark.circle.fill":"minus.circle").foregroundStyle(row.eligible ? Color.green:Color.secondary)
                }
                if let minimum=row.minimum {
                    Text("Broker minimum exposure approx. "+minimum.formatted(.currency(code:"USD"))).font(.caption2).foregroundStyle(.secondary)
                }
                if let margin=row.minimumMargin {
                    Text("Estimated minimum margin "+margin.formatted(.currency(code:"USD").precision(.fractionLength(2...4)))).font(.caption2).foregroundStyle(.secondary)
                }
                if let lev=row.configuredLeverage {Text("Broker configured leverage "+lev.formatted()+"x").font(.caption2).foregroundStyle(.secondary)}
                Text(row.reason).font(.caption).foregroundStyle(row.eligible ? Color.green:Color.secondary)
            }
        }.buttonStyle(.plain)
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
        TimelineView(.periodic(from:.now,by:1)) { ctx in
            let rows=vm.ledger.positions.filter{$0.epic==vm.selected?.epic}
            let position:Position? = !vm.isLive && rows.count==1 ? rows.first:nil
            let bid=vm.quote.flatMap{$0.valid(at:ctx.date) && $0.epic==vm.selected?.epic ? $0.bid:nil}
            VStack(alignment:.leading,spacing:8) {
                chartPnL(now:ctx.date)
                chartReviewStrip
                CandleChart(candles:vm.candles,position:position,liveBid:bid,extraLines:chartExitLines(now:ctx.date))
                marketChartTimes
                Text(bid==nil ? "Live price unavailable / stale":"Orange line · live bid").font(.caption2).foregroundStyle(bid==nil ? Color.secondary:Color.orange)
                if vm.currentChartReviews.contains(where:{$0.decision.action == .target}) {
                    Text("Purple AI TP · suggested exit only; native protection unchanged.").font(.caption2).foregroundStyle(.secondary)
                }
                if rows.count>1 && !vm.isLive { Text("Multiple positions: individual SL/lock levels in Home / Exit manager.").font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }
    private func chartExitLines(now:Date)->[ChartExitLine] {
        var lines:[ChartExitLine]=[]
        if vm.isLive,let balance=vm.brokerBalance,now.timeIntervalSince(balance.checked)>=0,now.timeIntervalSince(balance.checked)<=10 {
            let rows=vm.brokerPositions.filter{$0.epic==vm.selected?.epic}
            if rows.count==1,let p=rows.first {
                if let level=p.level {lines.append(ChartExitLine(price:level,label:"Entry",color:.blue,advisory:false))}
                if let stop=p.stopLevel {lines.append(ChartExitLine(price:stop,label:"SL",color:.red,advisory:false))}
            }
        }
        let reviews=vm.currentChartReviews
        for (i,r) in reviews.enumerated() {
            guard r.decision.action == .target,let price=r.decision.price else {continue}
            let side=r.long ? "BUY":"SELL"
            let label=reviews.count==1 ? "AI TP":"AI TP "+side+" "+String(i+1)
            lines.append(ChartExitLine(price:price,label:label,color:.purple,advisory:true))
        }
        return lines
    }
    private var chartReviewStrip:some View {
        let reviews=vm.currentChartReviews
        return VStack(alignment:.leading,spacing:4) {
            HStack(spacing:6) {
                Image(systemName:"sparkles").foregroundStyle(.secondary)
                if reviews.count==1,let r=reviews.first {chartReviewLabel(r)}
                else {Text(reviews.isEmpty ? vm.chartReviewStatus:"AI review · "+String(reviews.count)).font(.caption.bold()).lineLimit(2)}
                Spacer(minLength:4)
                Button(vm.chartReviewRunning ? "Stop":"AI Review"){vm.toggleChartReview()}
                    .font(.caption.bold()).buttonStyle(.bordered).tint(vm.chartReviewRunning ? .red:.blue)
                    .disabled(!vm.chartReviewRunning && vm.chartReviewCount==0)
            }
            if reviews.count>1 {
                ForEach(Array(reviews.enumerated()),id:\.element.id){i,r in
                    HStack {
                        Text(String(i+1)+" · "+(r.long ? "BUY ":"SELL ")+indicatorText(r.entry)).font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        chartReviewLabel(r)
                    }
                }
            }
            Text(vm.chartReviewRunning ? (vm.isLive ? "AI profit exits active · local $0.01 lock paused · loss protection active":"Auto-close active · every 3s when ready"):"CLOSE NOW auto-closes verified trades during review")
                .font(.caption2).foregroundStyle(vm.chartReviewRunning ? Color.orange:Color.secondary)
            if let status=vm.lastAIExitStatus {Text(status).font(.caption2).foregroundStyle(.secondary)}
        }.padding(.horizontal,8).padding(.vertical,4)
            .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:8))
    }
    private func chartReviewLabel(_ r:ChartReviewLine)->some View {
        let label:String
        switch r.decision.action {
        case .hold:label=r.long ? "HOLD BUY":"HOLD SELL"
        case .close:label="CLOSE NOW"
        case .target:label="CLOSE AT "+indicatorText(r.decision.price)
        }
        return Text(label).font(.caption.bold()).foregroundStyle(r.decision.action == .close ? Color.red:r.decision.action == .target ? Color.orange:Color.green).lineLimit(1).minimumScaleFactor(0.7)
    }
    private func chartPnL(now:Date)->some View {
        let epic=vm.selected?.epic
        let count=vm.isLive ? vm.brokerPositions.count:vm.ledger.positions.count
        let marketCount=vm.isLive ? vm.brokerPositions.filter{$0.epic==epic}.count:vm.ledger.positions.filter{$0.epic==epic}.count
        let total:Double?
        let market:Double?
        if vm.isLive {
            let fresh=vm.brokerBalance.map{now.timeIntervalSince($0.checked)>=0 && now.timeIntervalSince($0.checked)<=10} ?? false
            total=fresh ? TradeChartMath.combined(vm.brokerPositions.map{$0.upl}):nil
            market=fresh ? TradeChartMath.combined(vm.brokerPositions.filter{$0.epic==epic}.map{$0.upl}):nil
        } else {
            total=TradeChartMath.combined(vm.ledger.positions.map{p in vm.liveQuotes[p.epic].flatMap{$0.valid(at:now) ? p.pnl(p.exitPrice($0)):nil}})
            market=TradeChartMath.combined(vm.ledger.positions.filter{$0.epic==epic}.map{p in vm.liveQuotes[p.epic].flatMap{$0.valid(at:now) ? p.pnl(p.exitPrice($0)):nil}})
        }
        let currency=vm.isLive ? (vm.brokerBalance?.currency ?? "USD"):"USD"
        return HStack(spacing:10) {
            pnlMetric("All open trades · "+String(count),value:total,currency:currency)
            Divider()
            pnlMetric("Selected market · "+String(marketCount),value:market,currency:currency)
        }.padding(10).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:10))
    }
    private func pnlMetric(_ label:String,value:Double?,currency:String)->some View {
        VStack(alignment:.leading,spacing:3) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value.map{$0.formatted(.currency(code:currency).precision(.fractionLength(2...4)))} ?? "—")
                .font(.headline.monospacedDigit()).foregroundStyle(value.map{$0>0 ? Color.green:$0<0 ? Color.red:Color.primary} ?? .secondary)
            Text(value==nil ? "Waiting for fresh P&L":"Unrealized P&L").font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading)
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

    private var signalsTab:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    modePicker
                    marketPickerButton
                    TimelineView(.periodic(from:.now,by:1)){_ in signalCard}
                    if vm.isLive { livePositionPanel }
                }.padding()
            }.navigationTitle("Signals")
        }.tabItem{Label("Signals",systemImage:"waveform.path.ecg")}
    }
    private var signalCard:some View {
        let local=vm.signalAssessment
        let ai=vm.currentAIResult
        let shade:Color=local.side == .buy ? .green:local.side == .sell ? .red:.secondary
        return VStack(alignment:.leading,spacing:12) {
            Text(vm.selected?.name ?? "Select instrument").font(.headline)
            HStack(alignment:.firstTextBaseline) {
                Text(local.side.rawValue).font(.system(size:38,weight:.bold)).foregroundStyle(shade)
                Spacer()
                VStack(alignment:.trailing) {
                    Text(String(local.score)+"%").font(.title.bold().monospacedDigit())
                    Text("Indicator agreement").font(.caption2).foregroundStyle(.secondary)
                }
            }
            ProgressView(value:Double(local.score),total:100).tint(shade)
            Divider()
            Toggle("Verify with OpenAI",isOn:$vm.aiVerificationEnabled).font(.subheadline)
            if vm.aiVerificationEnabled {
                if let ai=ai {
                    HStack {
                        Text(ai.bias.rawValue+" · "+ai.action.rawValue).font(.headline)
                        Spacer()
                        Text(String(ai.confidence)+"%").font(.title3.bold().monospacedDigit())
                    }.foregroundStyle(ai.action == .buy ? Color.green:ai.action == .sell ? Color.red:Color.secondary)
                    Text("AI confidence · subjective score").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text(vm.aiBusy ? "Reviewing…":"No fresh AI result").font(.subheadline).foregroundStyle(.secondary)
                }
                Button(vm.aiReviewRunning ? "Stop AI review":"Start AI review"){vm.toggleAIReview()}
                    .buttonStyle(.borderedProminent).tint(vm.aiReviewRunning ? .red:.blue)
                    .disabled(!vm.aiReviewRunning && vm.liveBusy)
                Text(vm.aiReviewRunning ? (vm.aiBusy ? "Active · reviewing":"Active · every 3s when ready"):vm.aiReviewStatus).font(.caption).foregroundStyle(.secondary)
                Text("Paid requests repeat until stopped. Pauses in background; resumes on return.").font(.caption2).foregroundStyle(.secondary)
            }
            tradeAmountControl
            if vm.isLive {
                if let b=vm.brokerBalance,let ceiling=vm.fundedTradeCeiling {
                    Text("Available: "+b.available.formatted(.currency(code:b.currency))+" · "+(vm.usesMarginAmount ? "margin":"exposure")+" ceiling: "+ceiling.formatted(.currency(code:"USD"))).font(.caption).foregroundStyle(.secondary)
                } else {Text(vm.brokerSnapshotStatus).font(.caption).foregroundStyle(.secondary)}
                if let minimum=vm.indicativeMinimumExposure {
                    Text("Approx. broker minimum exposure: "+minimum.formatted(.currency(code:"USD"))).font(.caption)
                        .foregroundStyle(!vm.usesMarginAmount && minimum>vm.tradeAmountUSD ? Color.orange:Color.secondary)
                }
                if vm.usesMarginAmount,vm.eligibilityCurrent,let row=vm.eligibilityRows.first(where:{$0.id==vm.selected?.epic}),let margin=row.minimumMargin {
                    Text("Last screening · min. margin "+margin.formatted(.currency(code:"USD").precision(.fractionLength(2...4)))).font(.caption).foregroundStyle(.secondary)
                    Text(row.reason).font(.caption2).foregroundStyle(row.eligible ? Color.green:Color.orange)
                }
                Button("Check affordable markets"){eligibleOnly=false;marketPicker=true}
                    .buttonStyle(.bordered).disabled(!vm.authenticated || !vm.validTradeAmount || vm.liveBusy)
                if local.side == .wait {Text("No entry signal yet. Market eligibility can be checked independently.").font(.caption2).foregroundStyle(.secondary)}
            }
            if vm.isLive {
                Text("Real money · Tapping BUY or SELL submits one live market order after checks. No confirmation popup.").font(.caption).foregroundStyle(.orange)
            }
            signalAction(local)
            Text(vm.isLive ? vm.liveOrderStatus:vm.decision).font(.caption).foregroundStyle(.secondary)
            Text("Scores measure evidence, not win probability. Entries require your tap; exits run locally.").font(.caption2).foregroundStyle(.secondary)
        }.padding(14).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:14))
    }
    private var tradeAmountControl:some View {
        VStack(alignment:.leading,spacing:6) {
            if vm.isLive {
                Toggle("Leveraged margin",isOn:Binding(get:{vm.leveragedMarginEnabled},set:{vm.setLeveragedMargin($0)}))
                    .font(.subheadline.bold()).disabled(!vm.canChangeMarginMode)
                if vm.usesMarginAmount {
                    Text("Uses broker leverage. Losses are based on full exposure, not margin.").font(.caption2).foregroundStyle(.orange)
                    HStack {
                        Text("Planned-loss limit").font(.subheadline.bold())
                        Spacer()
                        Picker("Risk per trade",selection:Binding(get:{vm.marginRiskPercent},set:{vm.setMarginRiskPercent($0)})) {
                            ForEach(LiveRiskCheck.marginRiskPercentOptions,id:\.self){percent in
                                Text(percent.formatted()+"%").tag(percent)
                            }
                        }.pickerStyle(.menu).disabled(!vm.canChangeMarginMode)
                    }
                    if let limit=vm.indicativeLiveLossCeiling {
                        Text("Per-trade upper bound "+limit.formatted(.currency(code:"USD").precision(.fractionLength(4)))+" · aggregate maximum 1%").font(.caption2).foregroundStyle(.secondary)
                    }
                    Text("Stop execution, gaps and fees can exceed the planned-loss amount.").font(.caption2).foregroundStyle(.secondary)
                }
                if !vm.canChangeMarginMode {
                    Text("Mode can change only with a fresh account snapshot and no open or pending orders.").font(.caption2).foregroundStyle(.secondary)
                    Button("Refresh live account"){Task{await vm.refreshBrokerAccount()}}.font(.caption).buttonStyle(.bordered).disabled(!vm.authenticated || vm.liveBusy)
                }
            }
            HStack {
                Text(vm.usesMarginAmount ? "Margin budget (USD)":"Trade exposure (USD)").font(.subheadline.bold())
                Spacer()
                TextField("2.00",value:$vm.tradeAmountUSD,format:.number.precision(.fractionLength(2)))
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width:86)
                    .textFieldStyle(.roundedBorder).disabled(vm.liveBusy)
            }
            HStack {
                ForEach([1.0,2.0,5.0,10.0,25.0],id:\.self){amount in
                    Button("$"+String(Int(amount))){vm.tradeAmountUSD=amount}
                        .font(.caption.bold()).buttonStyle(.bordered)
                        .tint(vm.tradeAmountUSD==amount ? .green:.secondary).disabled(vm.liveBusy)
                }
                Spacer(minLength:0)
            }
            let count=vm.isLive ? vm.brokerPositions.count:vm.ledger.positions.count
            Text(String(count)+"/2 open · "+(vm.usesMarginAmount ? "Margin budget, not maximum loss":"Gross exposure, not margin or profit")).font(.caption2).foregroundStyle(.secondary)
            if !vm.entrySlotsAvailable { Text("No free verified position slot").font(.caption2).foregroundStyle(.orange) }
            if !vm.validTradeAmount { Text("Enter $0.01–$25").font(.caption2).foregroundStyle(.orange) }
            if vm.isLive,let limit=vm.fundedTradeCeiling,vm.tradeAmountUSD>limit+1e-9 {Text("Amount exceeds funded ceiling").font(.caption2).foregroundStyle(.orange)}
            if !vm.isLive && vm.validTradeAmount && vm.entrySlotsAvailable { Text(vm.entryPreview).font(.caption2).foregroundStyle(.secondary) }
        }
    }
    private func signalAction(_ assessment:SignalAssessment)->some View {
        let side=assessment.side
        let allowed=vm.signalCanEnter && vm.validTradeAmount && vm.entrySlotsAvailable && !vm.liveBusy && !(vm.isLive && vm.liveUnresolved)
        return Button {
            guard vm.signalCanEnter,vm.validTradeAmount,vm.entrySlotsAvailable else { return }
            if vm.isLive {
                Task { await vm.executeLiveSignal(side) }
            } else { vm.acceptPaperSignal(side) }
        } label: {
            Text(vm.isLive && vm.liveBusy ? "PROCESSING…":side == .wait ? "WAIT":side.rawValue+" · "+(vm.isLive ? "OPEN LIVE TRADE":"OPEN TRADE"))
                .font(.headline).frame(maxWidth:.infinity).padding(.vertical,8)
        }.buttonStyle(.borderedProminent).tint(side == .buy ? .green:side == .sell ? .red:.gray).disabled(!allowed)
    }
    private var livePositionPanel:some View {
        VStack(alignment:.leading,spacing:8) {
            Text("Live open positions").font(.headline)
            Text(vm.liveOrderStatus).font(.caption).foregroundStyle(.secondary)
            ForEach(vm.brokerPositions){p in
                HStack {
                    VStack(alignment:.leading){Text(p.epic+" · "+p.direction).font(.subheadline.bold());Text("Size "+indicatorText(p.size)+" · "+(vm.managesLive(p.id) ? "Managed":"External / unverified")).font(.caption)}
                    Spacer()
                    if let pnl=p.upl { Text(pnl.formatted(.currency(code:p.currency ?? "USD"))).foregroundStyle(pnl>=0 ? Color.green:Color.red).font(.subheadline.bold()) }
                    Button { closeCandidate=p; showCloseConfirmation=true } label:{Image(systemName:"xmark.circle.fill").font(.title3).foregroundStyle(.red).frame(width:44,height:44)}.buttonStyle(.plain).disabled(vm.liveBusy)
                }
            }
            if vm.brokerPositions.isEmpty { Text("No positions in latest snapshot").font(.caption) }
            Text("The broker stop remains server-side if verified. Dynamic profit management needs an active app and fresh broker data.").font(.caption2).foregroundStyle(.secondary)
        }
    }
    private var botTab: some View {
        Form {
            Section("Exit manager") {
                LabeledContent("Entry mode",value:"Manual signals only")
                LabeledContent("Status",value:vm.authenticated ? "Connected":"Disconnected")
                Text(vm.isLive ? vm.liveOrderStatus:vm.exitStatus).font(.caption)
                Text("Every open position is monitored independently. Active Live AI review replaces the local profit ratchet for the reviewed market; loss and stop protection remain active. Stopping review restores the local profit lock. No automatic entries.").font(.caption)
                if vm.isLive { livePositionPanel }
                else { ForEach(vm.ledger.positions){p in compactPositionRow(p)} }
            }
            Section("Risk") {
                LabeledContent("Starting capital",value:"$100.00")
                if !vm.isLive {
                    LabeledContent("Maximum open positions",value:"2")
                    Toggle("Allow simultaneous BUY and SELL",isOn:$vm.allowOppositePositions)
                    LabeledContent("Exposure cap",value:vm.effectiveExposure.formatted(.currency(code:"USD")))
                    LabeledContent("Planned loss cap",value:vm.plannedLossCap.formatted(.currency(code:"USD")))
                }
                Text("Stops are not guaranteed. App suspension or stale data can interrupt local exits.").font(.caption)
            }
            Section("Decision log"){ForEach(Array(vm.notes.enumerated()),id:\.offset){item in Text(item.element).font(.caption)}}
        }.navigationTitle("Exit manager")
    }

    private var portfolioTab: some View {
        NavigationStack {
                List {
                    if vm.isLive {
                        Section("Account summary"){brokerAccountPanel; TimelineView(.periodic(from:.now,by:1)){ctx in chartPnL(now:ctx.date)}}
                        Section("Live broker positions") {
                            Text(vm.brokerSnapshotStatus).font(.caption)
                            Button("Refresh positions"){Task{await vm.refreshBrokerAccount()}}.disabled(!vm.authenticated)
                            ForEach(vm.brokerPositions){p in
                                HStack { VStack(alignment:.leading){Text(p.epic+" · "+p.direction).font(.headline); Text("Size "+indicatorText(p.size)+" · Entry "+indicatorText(p.level)).font(.caption)}; Spacer(); Button("Close",role:.destructive){closeCandidate=p;showCloseConfirmation=true}.disabled(vm.liveBusy) }
                            }
                            if vm.brokerPositions.isEmpty { Text("No positions returned in current snapshot").font(.caption) }
                        }
                        Section("Previous trades · last 7 days") {
                            Button("Refresh trade history"){Task{await vm.refreshBrokerHistory()}}.disabled(!vm.authenticated || vm.liveBusy)
                            Text(vm.historyStatus).font(.caption)
                            ForEach(vm.brokerHistory){r in
                                VStack(alignment:.leading,spacing:4){
                                    HStack{Text(r.instrument).font(.headline);Spacer();Text(r.amount+" "+r.currency).font(.subheadline.monospacedDigit())}
                                    Text(r.note+" · "+r.state).font(.caption)
                                    Text(r.timestamp+" UTC").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            Text("Broker-reported trade transaction amounts; not a complete account statement.").font(.caption2)
                        }
                    } else {
                    Section("Account summary") {
                        LabeledContent("Starting capital",value:"$100.00")
                        LabeledContent("Balance",value:vm.ledger.balance.formatted(.currency(code:"USD")))
                        liveEquityHeader
                        TimelineView(.periodic(from:.now,by:1)){ctx in chartPnL(now:ctx.date)}
                    }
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
                    }
                }.navigationTitle("Portfolio").task { if vm.isLive { await vm.refreshBrokerHistory() } }
            }.tabItem{Label("Portfolio",systemImage:"wallet.pass")}
    }

    private var settingsTab: some View {
        NavigationStack {
                Form {
                    Section("Account mode"){modePicker; Text("Close open paper positions before switching. Saved credentials are separate.").font(.caption)}
                    Section("Capital.com "+vm.brokerMode.label){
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
                        Button("Disconnect",role:.destructive){vm.disconnect();vm.setAutoConnect(false)}.disabled(vm.liveBusy)
                        Button("Forget saved account",role:.destructive){vm.forgetAccount()}.disabled(vm.liveBusy)
                        Text(vm.status).font(.caption)
                        Text("Separate device-only credentials. Fresh launches default to Demo. Live orders require a confirmed signal ticket; auto management applies only to confirmed NexaTrade positions. Use Capital.com directly for emergencies.").font(.caption)
                    }
                    Section("OpenAI signal verification") {
                        LabeledContent("Model",value:"GPT-6 Luna")
                        SecureField("OpenAI API key",text:$vm.signalAPIKey).textInputAutocapitalization(.never).autocorrectionDisabled().onChange(of:vm.signalAPIKey){_ in vm.stopAIReview();vm.stopChartReview()}
                        Button("Save API key"){vm.saveSignalKey()}
                        Button("Forget API key",role:.destructive){vm.forgetSignalKey()}
                        Text(vm.aiReviewStatus).font(.caption)
                        Text("Unlimited reviews · user-started continuous review, up to one request every 3 seconds (1,200/hour). 512 output-token cap per request. Paid API rate limits and billing apply. Key stored device-only.").font(.caption2)
                    }
                    Section("Paper account") {
                        LabeledContent("Starting capital",value:"US$100.00")
                        Text("Fixed $100 Demo paper account. Existing balance and trade history are retained. Live broker balance is displayed separately.").font(.caption)
                    }
                    Section("Appearance"){Picker("Theme",selection:$appearance){Text("System").tag(0);Text("Light").tag(1);Text("Dark").tag(2)}}
                    Section("Test limitations"){Text("Local simulated USD unit ledger; no contract multipliers, FX, financing, additional fees or broker execution. Do not treat results as broker account returns.")}
                }.navigationTitle("Settings")
            }.tabItem{Label("Settings",systemImage:"gearshape")}
    }

    private var connectButtonTitle: String {
        if vm.connecting { return "Connecting…" }
        if vm.hasSavedAccount && vm.apiKey.isEmpty && vm.password.isEmpty {
            return "Connect saved "+vm.brokerMode.label+" account"
        }
        return "Connect "+vm.brokerMode.label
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
