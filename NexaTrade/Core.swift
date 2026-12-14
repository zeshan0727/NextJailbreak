import Foundation

struct Quote: Codable {
    let epic: String
    let bid: Double
    let ask: Double
    let time: Date
    var mid: Double { (bid + ask) / 2 }
    func valid(at now: Date) -> Bool {
        bid.isFinite && ask.isFinite && bid > 0 && ask >= bid && now.timeIntervalSince(time) >= -3 && now.timeIntervalSince(time) <= 10
    }
}
// All distances are in the instrument's own quote units, not assumed USD or pips.
struct SpreadRisk {
    let typicalSpread: Double?
    let recentRange: Double
    static func median(_ values: [Double]) -> Double? {
        let sorted=values.filter{$0.isFinite && $0>=0}.sorted()
        guard !sorted.isEmpty else { return nil }
        let n=sorted.count
        return n%2==0 ? (sorted[n/2-1]+sorted[n/2])/2 : sorted[n/2]
    }
    func minimumDistance(_ q: Quote) -> Double {
        let spread=q.ask-q.bid
        let reference=max(spread,typicalSpread ?? spread)
        return max(spread+2*reference,spread+max(0,recentRange)*0.25)
    }
    func isSpike(_ q: Quote) -> Bool {
        guard let typical=typicalSpread else { return false }
        return q.ask-q.bid>max(typical*1.5,q.mid*0.000001)
    }
}
// Deterministic market-aware policy; the directional model remains separate.
struct ReentryPolicy {
    static func delay(spread: Double, candleRange: Double, spike: Bool, consecutiveLosses: Int, lastWasLoss: Bool) -> Int {
        if spike || !spread.isFinite || !candleRange.isFinite || candleRange<=0 || spread<0 { return 120 }
        let ratio=spread/candleRange
        var delay = ratio<0.15 ? 5 : ratio<0.35 ? 10 : ratio<0.65 ? 20 : ratio<1 ? 45 : 90
        if lastWasLoss { delay=max(delay,30) }
        if consecutiveLosses>=2 { delay=max(delay,60) }
        if consecutiveLosses>=3 { delay=120 }
        return delay
    }
}
// Paper-only defaults: scale down with depleted capital, never automatically
// increase the risk budget above the selected account's starting capital.
struct AccountRiskPreset {
    let startingBalance: Double
    let currentBalance: Double
    var capital: Double { max(0,min(startingBalance,currentBalance)) }
    var plannedLoss: Double { capital*0.0025 }
    var activation: Double { max(0.01,(capital*0.0005*100).rounded()/100) }
    var exposure: Double { capital*0.5 }
}
// Estimate an attainable activation using recent executable-price range.
// A range is not a forecast or a guarantee of a fill.
struct InstrumentProfitPolicy {
    static func activation(accountTarget: Double, size: Double, spread: Double, range: Double) -> Double? {
        guard accountTarget.isFinite, accountTarget>0,size.isFinite,size>0,spread.isFinite,spread>=0,range.isFinite,range>0 else { return nil }
        // At most two typical candle ranges, including clearing the entry spread.
        let movementBudget=2*range-spread
        guard movementBudget>0 else { return nil }
        let attainable=movementBudget*size
        let minimum=Position.minimumQuickProfit
        guard attainable>=minimum else { return nil }
        // Retain the account ceiling; round down so we never exceed movement budget.
        return max(minimum,min(accountTarget,floor(attainable*100+1e-9)/100))
    }
}
// Independent local decision roles. Scores and movement budgets are heuristics,
// not calibrated probabilities or a prediction of execution speed.
enum DecisionAgents {
    static func direction(closes: [Double], q: Quote, range: Double, model: LocalMarketAgent.Signal?) -> Bool? {
        guard closes.count>=20,range.isFinite,range>0,let model=model,let direction=model.direction else { return nil }
        let fast=closes.suffix(5).reduce(0,+)/5
        let slow=closes.suffix(20).reduce(0,+)/20
        let move=q.bid-closes[closes.count-3]
        let threshold=max(q.ask-q.bid,range*0.12)
        guard slow>0,abs(move)>threshold,abs(fast-slow)>range*0.10 else { return nil }
        return (fast>slow)==direction && (move>0)==direction ? direction:nil
    }
    static func stopDistance(q: Quote, entry: Double, configured: Double, risk: SpreadRisk) -> Double? {
        let required=risk.minimumDistance(q)
        let proposed=max(required*1.05,risk.recentRange*0.65)
        guard proposed.isFinite,proposed>required,proposed<=entry*configured else { return nil }
        return proposed
    }
    static func viable(position p: Position, q: Quote, risk: SpreadRisk) -> Bool {
        let loss=max(0,-p.pnl(p.stop))
        let reward=(2*risk.recentRange-(q.ask-q.bid))*p.size
        return loss>0 && reward>=1.5*loss && (q.ask-q.bid)*p.size<=loss*0.4
    }
    static func earlyExit(position p: Position, quotes: [Quote], range: Double, now: Date) -> Bool {
        guard range.isFinite,range>0,quotes.count>=6,let q=quotes.last,q.epic==p.epic,
              q.valid(at:now),p.pnl(p.exitPrice(q))<0,p.peakProfit==nil,
              now.timeIntervalSince(p.opened)>=5 else { return false }
        let recent=Array(quotes.filter{$0.epic==p.epic && $0.time>=p.opened && now.timeIntervalSince($0.time)<=15}.suffix(6))
        guard recent.count==6,let first=recent.first,let last=recent.last,last.time.timeIntervalSince(first.time)>=3 else { return false }
        let sign=p.long ? 1.0 : -1.0
        let steps=zip(recent.dropFirst(),recent).map{($0.0.mid-$0.1.mid)*sign}
        let openingMid=((p.openingBid ?? p.entry)+(p.openingAsk ?? p.entry))/2
        let threshold=max(last.ask-last.bid,range*0.2)
        return steps.filter{$0<0}.count>=4 && (last.mid-first.mid)*sign < -threshold && (last.mid-openingMid)*sign < -threshold
    }
}
struct CloudTradeCommand {
    let action: String
    let epic: String
    let positionID: UUID?
    let observedAt: Date
    let midpoint: Double
    let range: Double
    func valid(q: Quote, position: Position?, now: Date) -> Bool {
        guard q.epic==epic,q.valid(at:now),position?.id==positionID,
              now.timeIntervalSince(observedAt)>=0,now.timeIntervalSince(observedAt)<=30,
              midpoint.isFinite,range.isFinite,range>0 else { return false }
        if position != nil { return action=="CLOSE" || action=="HOLD" }
        return ["BUY","SELL","WAIT"].contains(action) && abs(q.mid-midpoint)<=range*0.25
    }
}
struct Position: Codable, Identifiable {
    let id: UUID
    let epic: String
    let long: Bool
    let entry: Double
    let size: Double
    let target: Double
    var stop: Double
    var protection: Double? = nil
    var bestPrice: Double? = nil
    var quickExit: Bool? = nil
    var smartLock: Bool? = nil
    var peakProfit: Double? = nil
    var openingBid: Double? = nil
    var openingAsk: Double? = nil
    var minimumProfit: Double? = nil
    let opened: Date
    static let minimumQuickProfit = 0.01
    var profitActivation: Double {
        // The smart ratchet arms at the first actual cent of profit, including
        // positions restored from versions that persisted a higher target.
        if quickExit == true && smartLock == true { return Self.minimumQuickProfit }
        return minimumProfit ?? Self.minimumQuickProfit
    }
    var effectiveTarget: Double {
        quickExit == true ? entry + (long ? 1 : -1) * profitActivation / size : target
    }
    func exitPrice(_ q: Quote) -> Double { long ? q.bid : q.ask }
    func pnl(_ price: Double) -> Double { (price-entry) * size * (long ? 1 : -1) }
}
struct ClosedTrade: Codable, Identifiable {
    let position: Position
    let exit: Double
    let reason: String
    let time: Date
    var id: UUID { position.id }
    var pnl: Double { position.pnl(exit) }
}
enum ExitPolicy {
    static func timeLimitReached(enabled: Bool = false, opened: Date, minutes: Int, now: Date = Date()) -> Bool {
        enabled && minutes > 0 && now.timeIntervalSince(opened) >= Double(minutes)*60
    }
}
enum ExposureGroup {
    static func of(_ epic: String) -> String {
        let e=epic.uppercased()
        if ["GOLD","XAU","SILVER","XAG","PLATINUM","PALLADIUM"].contains(where:{e.contains($0)}) { return "metals" }
        if ["BTC","ETH","BITCOIN","ETHEREUM","SOLUSD","XRP"].contains(where:{e.contains($0)}) { return "crypto" }
        if ["EUR","GBP","JPY","CHF","CAD","AUD","NZD"].contains(where:{e.contains($0)}) { return "fx" }
        if ["US500","SP500","SPX","US100","NASDAQ","USTEC","USATECH","US30","DAX"].contains(where:{e.contains($0)}) { return "indices" }
        return "other"
    }
}
struct PaperLedger: Codable {
    var balance = 10000.0
    var position: Position?
    var additionalPositions: [Position]? = nil
    var positions: [Position] { (position.map{[$0]} ?? []) + (additionalPositions ?? []) }
    var reservedExposure: Double { positions.reduce(0){$0+$1.entry*$1.size} }
    var reservedRisk: Double { positions.reduce(0){$0+max(0,-$1.pnl($1.stop))} }
    func position(for epic: String) -> Position? { positions.first{$0.epic==epic} }
    mutating func store(_ p: Position) {
        if position?.id==p.id || position==nil { position=p; return }
        var rest=additionalPositions ?? []
        if let i=rest.firstIndex(where:{$0.id==p.id}) { rest[i]=p } else { rest.append(p) }
        additionalPositions=rest
    }
    mutating func remove(_ id: UUID) {
        var rest=additionalPositions ?? []
        if position?.id==id { position=rest.isEmpty ? nil : rest.removeFirst() }
        else { rest.removeAll{$0.id==id} }
        additionalPositions=rest
    }
    var trades: [ClosedTrade] = []
    var lastExit: Date?
    var dailyLoss: Double {
        trades.filter { Calendar.current.isDateInToday($0.time) }.reduce(0) { $0 + min(0,$1.pnl) }
    }
    struct EntryPlan {
        let position: Position?
        let reason: String
        let spreadCost: Double
        init(_ reason: String, position: Position? = nil, spreadCost: Double = 0) {
            self.position=position; self.reason=reason; self.spreadCost=spreadCost
        }
    }
    func plan(_ q: Quote, long: Bool, targetPct: Double, stopPct: Double, cashTarget: Double? = nil, protection: Double? = nil, adaptiveSize: Bool = false, quickExit: Bool = false, smartLock: Bool = false, exposureCap: Double? = nil, spreadRisk: SpreadRisk? = nil, maxPlannedLoss: Double? = nil, profitActivation: Double = Position.minimumQuickProfit, maxPositions: Int = 1, instrumentAwareProfit: Bool = false, decisionAgents: Bool = false, now: Date = Date()) -> EntryPlan {
        let slots=max(1,min(2,maxPositions))
        guard positions.count<slots else { return EntryPlan("All position slots occupied") }
        guard position(for:q.epic)==nil else { return EntryPlan("Instrument already has an open position") }
        let group=ExposureGroup.of(q.epic)
        guard !positions.contains(where:{ExposureGroup.of($0.epic)==group}) else { return EntryPlan("Asset-group concentration blocked") }
        guard q.valid(at:now) else { return EntryPlan("Stale or invalid quote") }
        guard balance.isFinite, balance > 0 else { return EntryPlan("Virtual balance exhausted") }
        guard targetPct.isFinite, stopPct.isFinite, (0.0001...0.2).contains(targetPct), (0.0001...0.1).contains(stopPct) else { return EntryPlan("Invalid target or stop settings") }
        let entry=long ? q.ask:q.bid
        let spread=q.ask-q.bid
        var distance=entry*stopPct
        if decisionAgents {
            guard let risk=spreadRisk,let adjusted=DecisionAgents.stopDistance(q:q,entry:entry,configured:stopPct,risk:risk) else { return EntryPlan("Risk agent: spread-safe stop exceeds configured limit") }
            distance=adjusted
        }
        if let risk=spreadRisk {
            if risk.isSpike(q) { return EntryPlan("Spread spike — waiting for normal quotes") }
            let required=risk.minimumDistance(q)
            if distance <= required {
                return EntryPlan(String(format:"Stop too close: %.6f%% selected, must exceed %.6f%% for current spread and noise",stopPct*100,required/entry*100))
            }
        } else if spread >= distance*0.5 { return EntryPlan("Spread exceeds half the stop distance") }
        var totalRisk=min(balance*0.01,maxPlannedLoss ?? balance*0.01)
        if decisionAgents && quickExit && smartLock { totalRisk=min(totalRisk,2*Position.minimumQuickProfit*Double(slots)) }
        let availableRisk=min(totalRisk/Double(slots),totalRisk-reservedRisk)
        guard availableRisk.isFinite, availableRisk>0, profitActivation.isFinite, profitActivation>0 else { return EntryPlan("Invalid account risk budget") }
        let exposure = exposureCap ?? balance
        guard exposure.isFinite, exposure > 0 else { return EntryPlan("Invalid trade exposure") }
        let totalExposure=min(balance,exposure)
        let availableExposure=min(totalExposure/Double(slots),totalExposure-reservedExposure)
        var size=min(availableExposure/entry,availableRisk/distance)
        if let cash=cashTarget {
            guard cash.isFinite,cash>0 else { return EntryPlan("Cash target must be positive") }
            if adaptiveSize && spread>0 {
                // Keep immediate spread cost below 45% of the simulated profit target.
                size=min(size,cash*0.45/spread)
            }
        }
        guard size.isFinite,size>0 else { return EntryPlan("Insufficient virtual capital") }
        // Minimum positive P&L is a first-touch threshold, not a cap on the fill.
        let activationCeiling=quickExit && smartLock ? Position.minimumQuickProfit : profitActivation
        var activation=activationCeiling
        if quickExit && instrumentAwareProfit {
            guard let risk=spreadRisk, let adjusted=InstrumentProfitPolicy.activation(accountTarget:activationCeiling,size:size,spread:spread,range:risk.recentRange) else {
                return EntryPlan("Even $0.01 profit requires excessive movement at this size",spreadCost:spread*size)
            }
            activation=adjusted
        }
        let targetDistance=quickExit ? activation/size : (cashTarget.map{$0/size} ?? entry*targetPct)
        guard targetDistance.isFinite,targetDistance>0,targetDistance<entry else { return EntryPlan("Target distance is outside supported range") }
        if !quickExit && spread>=targetDistance*0.5 { return EntryPlan("Spread cost too high for target",spreadCost:spread*size) }
        var p=Position(id:UUID(),epic:q.epic,long:long,entry:entry,size:size,target:entry+(long ? targetDistance:-targetDistance),
            stop:entry+(long ? -distance:distance),protection:protection,quickExit:quickExit,smartLock:smartLock,opened:now)
        p.openingBid=q.bid; p.openingAsk=q.ask; p.minimumProfit=activation
        if decisionAgents {
            guard let risk=spreadRisk,DecisionAgents.viable(position:p,q:q,risk:risk) else { return EntryPlan("Risk agent: insufficient projected reward versus stop and spread",spreadCost:spread*size) }
        }
        return EntryPlan("Risk and spread checks passed",position:p,spreadCost:spread*size)
    }
    mutating func open(_ q: Quote, long: Bool, targetPct: Double, stopPct: Double, cashTarget: Double? = nil, protection: Double? = nil, adaptiveSize: Bool = false, quickExit: Bool = false, smartLock: Bool = false, exposureCap: Double? = nil, spreadRisk: SpreadRisk? = nil, maxPlannedLoss: Double? = nil, profitActivation: Double = Position.minimumQuickProfit, maxPositions: Int = 1, instrumentAwareProfit: Bool = false, decisionAgents: Bool = false, now: Date = Date()) -> Bool {
        let result=plan(q,long:long,targetPct:targetPct,stopPct:stopPct,cashTarget:cashTarget,protection:protection,adaptiveSize:adaptiveSize,quickExit:quickExit,smartLock:smartLock,exposureCap:exposureCap,spreadRisk:spreadRisk,maxPlannedLoss:maxPlannedLoss,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:instrumentAwareProfit,decisionAgents:decisionAgents,now:now)
        guard let p=result.position else { return false }
        store(p)
        return true
    }
    @discardableResult mutating func evaluate(_ q: Quote, manual: Bool = false, timeLimit: Bool = false, agentExit: Bool = false, cloudExit: Bool = false, cloudHold: Bool = false, now: Date = Date()) -> ClosedTrade? {
        guard var p = position(for:q.epic), q.valid(at: now) else { return nil }
        let price = p.exitPrice(q)
        if let trigger = p.protection, trigger > 0 {
            let best = p.bestPrice ?? p.entry
            p.bestPrice = p.long ? max(best,price) : min(best,price)
            if p.pnl(p.bestPrice ?? p.entry) >= trigger {
                let trail = trigger / p.size
                let candidate = p.long ? max(p.entry,(p.bestPrice ?? price)-trail) : min(p.entry,(p.bestPrice ?? price)+trail)
                p.stop = p.long ? max(p.stop,candidate) : min(p.stop,candidate)
            }
            store(p)
        }
        // Ratchet only on favorable executable quotes. A repeated price is not a reversal.
        // Fill at the actual observed quote; a gap can exceed the protected level.
        var lockReversal = false
        if p.smartLock == true && p.quickExit == true {
            let profit=p.pnl(price)
            if let peak=p.peakProfit {
                if profit < peak - 1e-9 && (!cloudHold || profit <= max(Position.minimumQuickProfit,peak*0.5)+1e-9) { lockReversal=true }
                else if profit > peak { p.peakProfit=profit }
            } else if profit >= p.profitActivation - 1e-9 {
                p.peakProfit=profit
            }
            store(p)
        }
        let quickProfit = p.smartLock != true && p.quickExit == true && (p.long ? price >= p.effectiveTarget : price <= p.effectiveTarget) && p.pnl(price) >= p.profitActivation - 1e-9
        let hitTarget = p.quickExit != true && (p.long ? price >= p.target : price <= p.target)
        let hitStop = p.long ? price <= p.stop : price >= p.stop
        guard lockReversal || quickProfit || hitTarget || hitStop || manual || timeLimit || agentExit || cloudExit else { return nil }
        let trade = ClosedTrade(position: p, exit: price, reason: hitStop ? ((p.long ? p.stop >= p.entry : p.stop <= p.entry) ? "Profit protection" : "Stop-loss") : lockReversal ? "Smart Profit Lock" : quickProfit ? "Quick profit" : hitTarget ? "Take-profit" : manual ? "Manual" : cloudExit ? "OpenAI: CLOSE" : agentExit ? "Agent: adverse momentum" : "Time limit", time: now)
        balance += trade.pnl
        trades.insert(trade, at: 0)
        remove(p.id)
        lastExit = now
        return trade
    }
}

// Experimental, locally trained logistic classifier. Labels are subsequent
// three-bar price direction; training excludes the current feature row and
// any outcomes not yet observable in completed candles. No external service.
struct LocalMarketAgent {
    struct Signal {
        let probabilityUp: Double
        let samples: Int
        let trend: Double
        let momentum: Double
        var direction: Bool? {
            if probabilityUp >= 0.56 { return true }
            if probabilityUp <= 0.44 { return false }
            return nil
        }
    }
    static func analyze(_ closes: [Double]) -> Signal? {
        guard closes.count>=40, closes.allSatisfy({$0.isFinite && $0>0}) else { return nil }
        let n=closes.count
        func features(_ i:Int)->[Double] {
            let price=closes[i]
            let fast=closes[(i-4)...i].reduce(0,+)/5
            let slow=closes[(i-19)...i].reduce(0,+)/20
            let recent=(i-9...i).map { abs(closes[$0]/closes[$0-1]-1) }
            let scale=max(0.0001,recent.reduce(0,+)/10)
            func clip(_ x:Double)->Double { max(-4,min(4,x)) }
            return [1,clip((fast/slow-1)/scale),clip((price/closes[i-3]-1)/scale),clip((price/closes[i-1]-1)/scale)]
        }
        var rows:[([Double],Double)]=[]
        for i in 19..<(n-3) {
            let change=closes[i+3]/closes[i]-1
            if abs(change)>0.00001 { rows.append((features(i),change>0 ? 1:0)) }
        }
        guard rows.count>=12 else { return nil }
        var w=[0.0,0.0,0.0,0.0]
        func logistic(_ z:Double)->Double { 1/(1+exp(-max(-30,min(30,z)))) }
        for _ in 0..<50 {
            var gradient=[0.0,0.0,0.0,0.0]
            for (x,y) in rows {
                let score=zip(w,x).reduce(0.0){$0+$1.0*$1.1}
                let error=logistic(score)-y
                for j in 0..<4 { gradient[j]+=error*x[j] }
            }
            for j in 0..<4 {
                let penalty=j==0 ? 0.0:0.08*w[j]
                w[j]-=0.08*(gradient[j]/Double(rows.count)+penalty)
            }
        }
        let x=features(n-1)
        let p=logistic(zip(w,x).reduce(0.0){$0+$1.0*$1.1})
        return Signal(probabilityUp:p,samples:rows.count,trend:x[1],momentum:x[2])
    }
}

// Ranking is a screening heuristic, not a prediction of profitability.
// Execution still requires a fresh streaming quote and all local entry checks.
struct MarketRank {
    let epic: String
    let score: Double
    let relativeSpread: Double
    let rangeRatio: Double
    let spreadCost: Double
    let momentum: Double
    let long: Bool
    static func evaluate(quote q: Quote, closes: [Double], ranges: [Double],
                         position p: Position, signalStrength: Double, now: Date = Date()) -> MarketRank? {
        guard q.valid(at:now), closes.count>=20, ranges.count>=10,
              closes.allSatisfy({$0.isFinite && $0>0}), ranges.allSatisfy({$0.isFinite && $0>=0}),
              p.size.isFinite, p.size>0, signalStrength.isFinite else { return nil }
        let meanRange=ranges.suffix(10).reduce(0,+)/10
        let spread=q.ask-q.bid
        guard meanRange>0, spread<meanRange else { return nil }
        let ratio=spread/meanRange
        let relative=spread/q.mid
        let move=abs(q.bid-closes[closes.count-3])/meanRange
        let required=abs(p.effectiveTarget-p.entry)+spread
        guard required<=meanRange*5 else { return nil }
        let cost=spread*p.size
        let costRatio=cost/max(0.01,abs(p.pnl(p.stop)))
        let strength=max(0,min(1,signalStrength))
        // Prefer adequate movement at low relative cost, not maximum volatility.
        let volatilityPenalty=min(2,max(0,meanRange/q.mid*1000-1)*0.4)
        let score=3*(1-ratio)+min(2,move)+strength-volatilityPenalty-min(2,costRatio)-min(1,relative*1000)-min(2,required/(meanRange*5))
        guard score.isFinite else { return nil }
        return MarketRank(epic:q.epic,score:score,relativeSpread:relative,rangeRatio:ratio,spreadCost:cost,momentum:move,long:p.long)
    }
}

 
// Parse only completed assistant final answers, never commentary or partial output.
enum AgentReviewParser {
    static func completedReviews(_ response:[String:Any]) -> [[String:Any]]? {
        guard let items=response["data"] as? [[String:Any]],response["has_more"] as? Bool != true else { return nil }
        let messages=items.filter {
            $0["type"] as? String=="message" && $0["role"] as? String=="assistant" && $0["status"] as? String=="completed" && $0["phase"] as? String != "commentary"
        }
        guard messages.count==1,let content=messages[0]["content"] as? [[String:Any]],!content.isEmpty,content.allSatisfy({$0["type"] as? String=="output_text" && $0["text"] is String}) else { return nil }
        let text=content.compactMap{$0["text"] as? String}.joined()
        guard let json=(try? JSONSerialization.jsonObject(with:Data(text.utf8))) as? [String:Any],Set(json.keys)==Set(["reviews"]),let reviews=json["reviews"] as? [[String:Any]],!reviews.isEmpty,reviews.count<=6 else { return nil }
        var seen=Set<String>()
        for r in reviews {
            guard Set(r.keys)==Set(["epic","action","reason"]),let epic=r["epic"] as? String,!epic.isEmpty,seen.insert(epic).inserted,let action=r["action"] as? String,["BUY","SELL","WAIT","HOLD","CLOSE"].contains(action),r["reason"] is String else { return nil }
        }
        return reviews
    }
}


// Avoid paid duplicate decisions unless a price/spread/regime or position state
// materially changes. Comparisons are in each instrument's own quote units.
struct CloudMarketFingerprint {
    let midpoint: Double
    let spread: Double
    let range: Double
    let positionID: UUID?
    let pnl: Double
    let peak: Double
    let bias: String
    let momentum: Double
    func differs(from old: CloudMarketFingerprint) -> Bool {
        if positionID != old.positionID || bias != old.bias { return true }
        let scale=max(range,old.range,1e-12)
        if abs(midpoint-old.midpoint)>=scale*0.25 ||
           abs(spread-old.spread)>=max(scale*0.08,old.spread*0.25) ||
           abs(range-old.range)>=scale*0.25 ||
           abs(momentum-old.momentum)>=scale*0.30 { return true }
        if positionID != nil && (abs(pnl-old.pnl)>=0.01 || abs(peak-old.peak)>=0.01) { return true }
        return false
    }
}
enum LunaCostEstimate {
    // Standard token pricing in USD; cache writes and billing adjustments not exposed.
    static func usd(_ usage:[String:Any]?) -> Double? {
        guard let usage=usage,let input=usage["input_tokens"] as? Int,
              let output=usage["output_tokens"] as? Int,input>=0,output>=0 else { return nil }
        let cached=(usage["input_tokens_details"] as? [String:Any])?["cached_tokens"] as? Int ?? 0
        guard cached>=0,cached<=input else { return nil }
        return (Double(input-cached)*0.10+Double(cached)*0.01+Double(output)*0.50)/1_000_000
    }
}
