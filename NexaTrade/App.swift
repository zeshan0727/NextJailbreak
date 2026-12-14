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
}
struct BrokerMarketRules {
    let minimumSize:Double?
    let sizeIncrement:Double?
    let minimumStop:Double?
    let stopUnit:String?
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
    private var activeAccountID=""
    private var refreshingBroker=false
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
    @Published var maxPositions = max(1,min(PaperLedger.maximumSlots,UserDefaults.standard.object(forKey:"nexatrade.native.maxPositions") as? Int ?? 4)) {
        didSet { UserDefaults.standard.set(maxPositions,forKey:"nexatrade.native.maxPositions") }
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
    func toggleBot() {
        guard !isLive else { decision="Live account is read-only in v1.0"; return }
        if armed {
            armed=false; scanTask?.cancel(); scanTask=nil
            scanStatus="Scanner paused"; decision="Paused — managing any open position"; return
        }
        guard authenticated else { decision="Connect Capital.com demo first"; return }
        agentEnabled=true; responsiveEntries=true; quickExitMode=true; smartLockEnabled=true
        protectProfit=true; timeExitEnabled=false; adaptiveCooldown=true
        guard scannerEnabled || selected != nil else { decision="Select a market first (e.g. Gold)"; return }
        armed=true
        decision=scannerEnabled ? "Bot active — scanning for suitable paper entry" : "Bot active — "+(selected?.name ?? "selected market")
        scanStatus=scannerEnabled ? "Scanning markets" : "Selected market only"
        log("One-tap Smart Profit Lock preset enabled")
        if scannerEnabled { startScanner() }
        if socket==nil,let m=selected { Task { await choose(m,keepArmed:true) } }
    }
    private func request(_ path: String, query: [URLQueryItem] = [], body: [String:Any]? = nil) async throws -> ([String:Any],HTTPURLResponse) {
        // No order endpoints: only login POST and read-only data requests are allowed.
        guard body==nil || path=="session" else { throw APIError.invalid }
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
    func switchBrokerMode(_ mode:BrokerMode) async {
        guard mode != brokerMode,!connecting else { return }
        guard ledger.positions.isEmpty else { decision="Close demo paper positions before switching"; return }
        disconnect()
        brokerMode=mode
        selected=nil; candles=[]; markets=[]; watchlist=[]; quote=nil
        identifier=""; apiKey=""; password=""; rememberAccount=false; autoConnect=false; hasSavedAccount=false
        credentialStatus="Not saved"
        decision=mode == .live ? "Live read-only · connect your Capital.com account":"Demo · $100 paper account"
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
                return BrokerPositionRow(id:id,epic:epic,direction:side,size:size,level:p["level"] as? Double)
            }
            guard brokerPositions.count==rows.count else { brokerPositions=[]; throw APIError.invalid }
            brokerSnapshotStatus="Broker snapshot · "+Date().formatted(date:.omitted,time:.standard)
        } catch {
            guard loginAttempt==attempt else { return }
            brokerSnapshotStatus="Refresh failed · "+error.localizedDescription
            brokerPositions=[]; brokerBalance=nil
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
            try DemoCredentialStore.remove(brokerMode)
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
            if isLive { await refreshBrokerAccount() }
            guard loginAttempt==attempt else { return }
            if !isLive,let p=ledger.position { await choose(Market(epic:p.epic,name:p.epic)) }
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
        generation=UUID(); reconnectTask?.cancel(); reconnectTask=nil; scanTask?.cancel(); scanTask=nil; reader?.cancel(); pinger?.cancel(); watchdog?.cancel(); socket?.cancel(with:.goingAway,reason:nil)
        socket=nil; reader=nil; pinger=nil; watchdog=nil; quote=nil; lastTick=nil; lastQuote=nil; spreadSamples.removeAll(); liveQuotes.removeAll(); trackedEpics.removeAll(); secondaryBars.removeAll(); secondarySpreads.removeAll(); secondaryStatus.removeAll(); secondaryChecking.removeAll(); secondarySignals.removeAll(); secondarySignalTimes.removeAll()
        brokerRules=nil
        if !isLive && ledger.position != nil { exitStatus="Waiting for fresh broker quote" }
        marketTradeable=false; statusChecked = .distantPast; checkingStatus=false
    }
    func disconnect() {
        loginAttempt=UUID(); connecting=false; pendingCredentials=nil
        armed=false; endBackgroundGrace(); stopStream(); authenticated=false; cst=""; security=""; status="Disconnected"; suspended=false
        activeAccountID=""; brokerBalance=nil; brokerPositions=[]; brokerRules=nil; refreshingBroker=false; brokerSnapshotStatus="Not connected"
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
            brokerRules=BrokerMarketRules(minimumSize:rule("minDealSize"),sizeIncrement:rule("minSizeIncrement"),minimumStop:rule("minStopOrProfitDistance"),stopUnit:(rules?["minStopOrProfitDistance"] as? [String:Any])?["unit"] as? String)
            let snapshot=json["snapshot"] as? [String:Any]
            marketTradeable = snapshot?["marketStatus"] as? String == "TRADEABLE"
            statusChecked=Date()
        } catch { if generation==g { statusChecked = .distantPast; log("Entry status check failed: "+error.localizedDescription) } }
    }
    func choose(_ m: Market, keepArmed: Bool? = nil) async {
        guard authenticated, !suspended else { return }
        let desired = !isLive && (keepArmed ?? armed)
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
            trackedEpics=Set([m.epic]+(isLive ? []:ledger.positions.map{$0.epic}))
            try await send(ws,destination:"marketData.subscribe",payload:["epics":Array(trackedEpics).sorted()])
            guard generation==g else { return }
            status="Waiting for live quotes"
            if armed && scannerEnabled { startScanner() }
            else if armed { scanStatus="Selected market only · "+m.name }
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
        if !isLive && !ledger.positions(for:q.epic).isEmpty {
            if !marketTradeable || Date().timeIntervalSince(statusChecked)>=30 {
                exitStatus="Broker reports market not tradable — exit waiting"
            } else {
                managePositions(q)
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
        guard !isLive else { decision="Live market monitoring · no order execution"; return }
        guard armed else { decision="Paused — no new entries"; return }
        guard ledger.positions.count<maxPositions else { decision="All position slots occupied"; return }
        // The timed ranker runs independently of quotes; it never switches an open position.
        guard marketTradeable, Date().timeIntervalSince(statusChecked)<30 else { decision="Waiting for tradable market confirmation"; return }
        guard spreadSamples.count>=6 else { decision="Learning current instrument spread"; return }
        guard candles.count>=21 else { decision="Waiting for 20 completed candles"; return }
        if let last=ledger.trades.first(where:{$0.position.epic==q.epic})?.time {
            let wait=effectiveCooldown
            let remaining=max(0,Double(wait)-Date().timeIntervalSince(last))
            if remaining>0 { decision="Re-entry cooldown · "+String(Int(ceil(remaining)))+"s remaining"; return }
        }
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
            if let signal=agentSignal {
                agentReport=String(format:"Up score %.1f%% · %d training samples · trend %.2f · momentum %.2f",signal.probabilityUp*100,signal.samples,signal.trend,signal.momentum)
            } else { agentReport="Model warming up · responsive momentum available" }
            if let direction=agentSignal?.direction { long=direction }
            else if responsiveEntries, let direction=fallback { long=direction; usedResponsive=true }
            else { decision="Waiting for measurable momentum"; return }
        } else {
            let momentum=(closed.last ?? slow)-(closed.dropLast(3).last ?? slow)
            if abs(fast-slow)/slow>0.0005 && (fast>slow ? momentum>0:momentum<0) {
                long=fast>slow
            } else if responsiveEntries, let direction=fallback {
                long=direction; usedResponsive=true
            } else { decision="Waiting for trend or measurable momentum"; return }
            agentReport=usedResponsive ? "Responsive paper momentum" : "Classic strategy selected"
        }
        let plan=ledger.plan(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:spreadRisk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:allowOppositePositions)
        guard let proposed=plan.position else { decision=plan.reason; return }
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
        if ledger.open(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:spreadRisk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:allowOppositePositions) {
            save()
            decision=long ? "BUY position opened" : "SELL position opened"
            log("Paper "+(long ? "BUY":"SELL")+(usedResponsive ? " · responsive momentum" : agentEnabled ? " · local ML agent":" · classic strategy"))
            log("Estimated initial spread cost "+plan.spreadCost.formatted(.currency(code:"USD")))
        } else { decision="Quote or position changed before entry" }
    }
    // Explicit user-initiated paper test: bypasses direction and volatility signals,
    // not quote freshness, broker tradability, position, spread or sizing checks.
    func testEntry(long: Bool) {
        guard !isLive else { decision="Live account is read-only"; return }
        guard authenticated, let q=quote, q.valid(at:Date()), marketTradeable,
              Date().timeIntervalSince(statusChecked)<30 else {
            decision="Test entry blocked — waiting for fresh tradable quote"; log(decision); return
        }
        let result=ledger.plan(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,
            cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:spreadRisk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:allowOppositePositions)
        guard result.position != nil else { decision=result.reason; log(decision); return }
        guard ledger.open(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,
            cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:spreadRisk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:allowOppositePositions) else {
            decision="Test entry blocked — quote or position changed"; log(decision); return
        }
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
            cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:spreadRisk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:allowOppositePositions)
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
    private func managePositions(_ q:Quote) {
        guard !isLive else { return }
        let now=Date()
        var changed=false
        for p in ledger.positions(for:q.epic) {
            let timed=ExitPolicy.timeLimitReached(enabled:timeExitEnabled,opened:p.opened,minutes:maximumHoldMinutes)
            if let t=ledger.evaluate(q,timeLimit:timed,positionID:p.id,now:now) {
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
        guard armed,scannerEnabled,ledger.positions.count<maxPositions,spreads.count>=6,bars.count>=21,
              secondaryStatus[epic]?.0==true,now.timeIntervalSince(secondaryStatus[epic]?.1 ?? .distantPast)<30,
              rankedMarkets.contains(where:{$0.market.epic==epic}) else { return }
        let completed=Array(bars.dropLast())
        guard let newest=completed.last,now.timeIntervalSince(newest.time)<seconds*3 else { return }
        let closes=completed.map{$0.close}
        let range=completed.suffix(10).reduce(0.0){$0+max(0,$1.high-$1.low)}/10
        let risk=SpreadRisk(typicalSpread:SpreadRisk.median(spreads.dropLast().map{$0.1}),recentRange:range)
        guard range>0,q.ask-q.bid<range,!risk.isSpike(q) else { return }
        let history=ledger.trades.filter{$0.position.epic==epic}
        let wait=adaptiveCooldown ? ReentryPolicy.delay(spread:q.ask-q.bid,candleRange:range,spike:risk.isSpike(q),consecutiveLosses:history.prefix(while:{$0.pnl<0}).count,lastWasLoss:(history.first?.pnl ?? 0)<0):cooldownSeconds
        if let last=history.first,now.timeIntervalSince(last.time)<Double(wait) { return }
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
        let direction=agentEnabled ? (secondarySignals[epic]?.direction ?? (responsiveEntries ? fallback:nil)) : (classic ?? (responsiveEntries ? fallback:nil))
        guard let long=direction else { return }
        let plan=ledger.plan(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:risk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:allowOppositePositions,now:now)
        guard let p=plan.position,abs(p.effectiveTarget-p.entry)+(q.ask-q.bid)<=range*(quickExitMode ? 2 : 5)+1e-9 else { return }
        if ledger.open(q,long:long,targetPct:targetPercent/100,stopPct:stopPercent/100,cashTarget:quickExitMode ? nil : (cashMode ? cashTarget:nil),protection:quickExitMode ? nil : (protectProfit ? protectionTrigger:nil),adaptiveSize:true,quickExit:quickExitMode,smartLock:quickExitMode && smartLockEnabled,exposureCap:effectiveExposure,spreadRisk:risk,maxPlannedLoss:plannedLossCap,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:allowOppositePositions,now:now) {
            save(); log(epic+" · "+(long ? "BUY":"SELL")+" · parallel paper entry")
        }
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
    func manualClose(_ epic: String,positionID:UUID?=nil) {
        guard !isLive else { return }
        guard let current=ledger.positions.first(where:{$0.epic==epic && (positionID==nil || $0.id==positionID)}) else { return }
        guard let q=liveQuotes[epic], (epic==selected?.epic ? marketTradeable && Date().timeIntervalSince(statusChecked)<30 : secondaryStatus[epic]?.0==true && Date().timeIntervalSince(secondaryStatus[epic]?.1 ?? .distantPast)<30),
              let t=ledger.evaluate(q,manual:true,positionID:current.id) else { log("Cannot close without a fresh quote or while market is reported closed"); return }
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
    @State private var expandedTrades=Set<UUID>()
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
        }.pickerStyle(.segmented).disabled(vm.connecting || !vm.ledger.positions.isEmpty)
    }
    private var brokerAccountPanel:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("LIVE ACCOUNT · READ ONLY").font(.caption.bold()).foregroundStyle(.orange)
            if let b=vm.brokerBalance {
                Text("Account ••••"+String(b.accountID.suffix(4))).font(.caption).foregroundStyle(.secondary)
                HStack { metric("Broker balance",b.balance.formatted(.currency(code:b.currency))); metric("Available",b.available.formatted(.currency(code:b.currency))) }
                HStack { metric("Broker P&L",b.pnl.formatted(.currency(code:b.currency))); metric("Open positions",String(vm.brokerPositions.count)) }
                Text("As of "+b.checked.formatted(date:.omitted,time:.standard)).font(.caption2)
            }
            Text(vm.brokerSnapshotStatus).font(.caption).foregroundStyle(.secondary)
            Button("Refresh live account"){Task{await vm.refreshBrokerAccount()}}.buttonStyle(.bordered).disabled(!vm.authenticated)
            Text("Live account monitoring only. No orders are placed or closed. The $100 Demo ledger is separate.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private var homeTab: some View {
        NavigationStack {
                ScrollView {
                    VStack(alignment:.leading,spacing:16) {
                        Text("NexaTrade AI").font(.largeTitle.bold())
                        modePicker
                        if vm.isLive {
                            brokerAccountPanel
                            Text(vm.status).font(.caption)
                            technicalPanel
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
                        Button(vm.armed ? "Pause Bot" : "Start Bot"){vm.toggleBot()}.buttonStyle(.borderedProminent).disabled(!vm.armed && !vm.authenticated)
                        Text("Pause blocks new entries; exits continue while connected. App switching retains run intent; iOS may suspend execution after a limited background window. Foreground resumes automatically; a fresh launch requires Start Bot.").font(.caption).foregroundStyle(.secondary)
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
                    technicalPanel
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
    private var technicalPanel:some View {
        let seconds:Double=vm.resolution=="MINUTE_5" ? 300 : vm.resolution=="MINUTE_15" ? 900:60
        let now=Date()
        let bars=vm.candles.filter{$0.time.addingTimeInterval(seconds)<=now}
        let snapshot=TechnicalIndicators.calculate(bars.map{TechnicalBar(high:$0.high,low:$0.low,close:$0.close)})
        return VStack(alignment:.leading,spacing:9) {
            Text("Technical indicators").font(.headline)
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
        let position: Position? = vm.isLive ? nil:vm.ledger.positions.first{$0.epic==vm.selected?.epic}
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
                    if vm.isLive { Section("Live mode"){Text("Read-only account monitoring. Switch to Demo for automated paper trading.")} } else {
                    Section("Quick profit engine") {
                        Button(vm.armed ? "Pause Bot" : "Start Bot"){vm.toggleBot()}.buttonStyle(.borderedProminent).disabled(!vm.armed && !vm.authenticated)
                        Text("Start enables native signals, responsive entries, smart lock and adaptive cooldown; timer OFF. Selected market is the default; scanner optional.").font(.caption)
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
                        Toggle("Responsive paper entries",isOn:$vm.responsiveEntries)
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
                        }.disabled(vm.quote==nil || vm.ledger.positions.count>=vm.maxPositions)
                        Text("Opens one simulated position without waiting for a strategy signal, subject to shared risk and instrument limits. Does not pause automatic entries.").font(.caption)
                    }
                    Section("Native market analysis") {
                        Toggle("On-device signal model",isOn:$vm.agentEnabled)
                        Text(vm.agentReport).font(.caption)
                        Text("Trains a small directional model on completed candles. Adapts size to spread and target. Scores are not calibrated probabilities or proof of profit.").font(.caption).foregroundStyle(.secondary)
                    }
                    Section("Scanner and risk") {
                        Stepper("Maximum open positions: \(vm.maxPositions)",value:$vm.maxPositions,in:1...PaperLedger.maximumSlots)
                        Toggle("Allow simultaneous BUY and SELL",isOn:$vm.allowOppositePositions)
                        Text("Paper hedging: opposing entries require an independent signal and five-second spacing. Same-side additions require favorable movement. Both directions consume gross exposure and planned-loss capacity; no leverage or risk offset.").font(.caption)
                        Text("Default 4 · configurable 1–10. Every position is managed independently.").font(.caption)
                        LabeledContent("Capital limit",value:"$100.00")
                        Text("Fixed risk policy · no leverage · no larger account or risk override").font(.caption)
                        Text("Effective exposure cap: "+vm.effectiveExposure.formatted(.currency(code:"USD"))).font(.caption)
                        Text("Exposure remaining: "+max(0,vm.effectiveExposure-vm.ledger.reservedExposure).formatted(.currency(code:"USD"))).font(.caption)
                        Text("Planned risk remaining: "+max(0,vm.plannedLossCap-vm.ledger.reservedRisk).formatted(.currency(code:"USD").precision(.fractionLength(4)))).font(.caption)
                        Text("Planned loss cap: "+vm.plannedLossCap.formatted(.currency(code:"USD"))+" · activation ceiling: "+vm.profitActivation.formatted(.currency(code:"USD"))).font(.caption)
                        Text("Preset uses 0.25% planned loss, 0.05% profit ceiling in non-lock quick mode (smart lock activates at one cent), and up to half of available starting capital as unleveraged exposure. Stop and spread checks may further reduce size or reject entry.").font(.caption)
                        Picker("Trading market",selection:$vm.scannerEnabled) { Text("Selected market").tag(false); Text("Auto scanner").tag(true) }
                            .onChange(of:vm.scannerEnabled){ _ in vm.refreshTradingMode() }
                        if vm.scannerEnabled { Toggle("Discover markets automatically",isOn:$vm.automaticUniverse) }
                        Text(vm.scannerEnabled ? "Scan multiple markets for opportunities." : "Select Gold or another market in Markets. The bot trades that instrument directly, without waiting for a scanner ranking. Existing positions on other markets remain monitored.").font(.caption)
                        Text(vm.watchlist.isEmpty ? "No manual watchlist required when auto discovery is on." : "Watchlist: "+vm.watchlist.map{$0.name}.joined(separator:", ")).font(.caption)
                        Text(vm.scanStatus).font(.subheadline.bold())
                        Text("Checked "+String(vm.scanChecked)+" · Qualified "+String(vm.scanEligible)).font(.caption)
                        ForEach(vm.rankedMarkets.prefix(5)){candidate in
                            VStack(alignment:.leading,spacing:3) {
                                HStack { Text(candidate.market.name).font(.subheadline.bold()); Spacer(); Text(candidate.rank.long ? "BUY bias":"SELL bias").font(.caption) }
                                Text("Score "+candidate.rank.score.formatted(.number.precision(.fractionLength(2)))+" · Spread "+candidate.rank.relativeSpread.formatted(.percent.precision(.fractionLength(3)))+" · Cost "+candidate.rank.spreadCost.formatted(.currency(code:"USD"))).font(.caption2)
                            }
                        }
                        Text("Ranks up to 16 broker-discovered and starred markets using snapshots and completed candles. Streams ranked candidates and all open positions concurrently; up to two distinct instruments per asset group. Scores are heuristic, not probabilities.").font(.caption)
                        Stepper("Stop: \(vm.stopPercent,specifier:"%.2f")%",value:$vm.stopPercent,in:0.05...10,step:0.05)
                        Text("Spread-aware stop validation is always on. Unsafe entries are skipped, never silently widened. Shared exposure and planned risk · no leverage. Actual losses can exceed planned risk.")
                        Toggle("Optional time-based exit",isOn:$vm.timeExitEnabled)
                        if vm.timeExitEnabled { Stepper("Maximum hold: \(vm.maximumHoldMinutes) min",value:$vm.maximumHoldMinutes,in:1...60) }
                        Text(vm.timeExitEnabled ? "Warning: the timer can close a losing position. Stop-loss remains active." : "Timer disabled: positions remain open until profit, protective stop or manual close. No guaranteed recovery.").font(.caption)
                        Text(vm.exitStatus).font(.caption)
                        Text("Classic mode uses 5/20 moving-average, momentum and spread/volatility filters. Local ML is experimental.").font(.caption)
                    }
                    }
                    Section("Decision log"){ ForEach(Array(vm.notes.enumerated()),id:\.offset){item in Text(item.element).font(.caption)} }
                }.navigationTitle("Bot")
            }.tabItem{Label("Bot",systemImage:"cpu")}
    }

    private var portfolioTab: some View {
        NavigationStack {
                List {
                    if vm.isLive {
                        Section("Live broker positions · read only") {
                            Text(vm.brokerSnapshotStatus).font(.caption)
                            Button("Refresh positions"){Task{await vm.refreshBrokerAccount()}}.disabled(!vm.authenticated)
                            ForEach(vm.brokerPositions){p in
                                VStack(alignment:.leading){Text(p.epic+" · "+p.direction).font(.headline); Text("Size "+indicatorText(p.size)+" · Entry "+indicatorText(p.level)).font(.caption)}
                            }
                            if vm.brokerPositions.isEmpty { Text("No positions returned in current snapshot").font(.caption) }
                        }
                    } else {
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
                }.navigationTitle("Portfolio")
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
                        Button("Disconnect",role:.destructive){vm.disconnect();vm.setAutoConnect(false)}
                        Button("Forget saved account",role:.destructive){vm.forgetAccount()}
                        Text(vm.status).font(.caption)
                        Text("Optional device-only Keychain storage per environment. Fresh launches default to Demo. Switching to a saved Live account reconnects read-only. No broker order endpoints exist.").font(.caption)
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
