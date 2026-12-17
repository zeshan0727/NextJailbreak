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
    var signalManaged: Bool? = nil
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
    static let maximumSlots = 10
    static let maximumPerGroup = 2
    var balance = 10000.0
    var position: Position?
    var additionalPositions: [Position]? = nil
    var positions: [Position] { (position.map{[$0]} ?? []) + (additionalPositions ?? []) }
    var reservedExposure: Double { positions.reduce(0){$0+$1.entry*$1.size} }
    var reservedRisk: Double { positions.reduce(0){$0+max(0,-$1.pnl($1.stop))} }
    func position(for epic: String) -> Position? { positions.first{$0.epic==epic} }
    func positions(for epic: String) -> [Position] { positions.filter{$0.epic==epic} }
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
    func plan(_ q: Quote, long: Bool, targetPct: Double, stopPct: Double, cashTarget: Double? = nil, protection: Double? = nil, adaptiveSize: Bool = false, quickExit: Bool = false, smartLock: Bool = false, exposureCap: Double? = nil, spreadRisk: SpreadRisk? = nil, maxPlannedLoss: Double? = nil, profitActivation: Double = Position.minimumQuickProfit, maxPositions: Int = 1, instrumentAwareProfit: Bool = false, allowStacking: Bool = false, allowOppositePositions: Bool = false, requestedExposure:Double? = nil, now: Date = Date()) -> EntryPlan {
        let slots=max(1,min(Self.maximumSlots,maxPositions))
        guard positions.count<slots else { return EntryPlan("All position slots occupied") }
        let same=positions(for:q.epic)
        if !same.isEmpty {
            guard allowStacking else { return EntryPlan("Instrument already has an open position") }
            guard allowOppositePositions || same.allSatisfy({$0.long==long}) else { return EntryPlan("Opposite positions disabled") }
            if let newest=same.max(by:{$0.opened<$1.opened}),now.timeIntervalSince(newest.opened)<5 {
                return EntryPlan("Entry spacing: wait five seconds between same-market trades")
            }
            // Judge each direction against its own prior entries. A new opposing
            // paper leg needs a signal from the caller, not a favorable move on
            // an unrelated position. Same-side additions must still advance.
            if let last=same.filter({$0.long==long}).max(by:{$0.opened<$1.opened}) {
                let advance=long ? q.bid-last.entry : last.entry-q.ask
                let threshold=max(q.ask-q.bid,(spreadRisk?.recentRange ?? 0)*0.15)
                guard advance>=threshold else { return EntryPlan("Stacking: waiting for fresh favorable movement in this direction") }
            }
        }
        let group=ExposureGroup.of(q.epic)
        let groupEpics=Set(positions.filter{ExposureGroup.of($0.epic)==group}.map{$0.epic})
        guard groupEpics.contains(q.epic) || groupEpics.count<Self.maximumPerGroup else { return EntryPlan("Asset-group limit reached (2 distinct instruments)") }
        guard q.valid(at:now) else { return EntryPlan("Stale or invalid quote") }
        guard balance.isFinite, balance > 0 else { return EntryPlan("Virtual balance exhausted") }
        guard targetPct.isFinite, stopPct.isFinite, (0.0001...0.2).contains(targetPct), (0.0001...0.1).contains(stopPct) else { return EntryPlan("Invalid target or stop settings") }
        let entry=long ? q.ask:q.bid
        let spread=q.ask-q.bid
        let distance=entry*stopPct
        if let risk=spreadRisk {
            if risk.isSpike(q) { return EntryPlan("Spread spike — waiting for normal quotes") }
            let required=risk.minimumDistance(q)
            if distance <= required {
                return EntryPlan(String(format:"Stop too close: %.6f%% selected, must exceed %.6f%% for current spread and noise",stopPct*100,required/entry*100))
            }
        } else if spread >= distance*0.5 { return EntryPlan("Spread exceeds half the stop distance") }
        let totalRisk=min(balance*0.01,maxPlannedLoss ?? balance*0.01)
        let availableRisk=min(totalRisk/Double(slots),totalRisk-reservedRisk)
        guard availableRisk.isFinite, availableRisk>0, profitActivation.isFinite, profitActivation>0 else { return EntryPlan("No remaining planned-loss capacity or invalid target") }
        let exposure = exposureCap ?? balance
        guard exposure.isFinite, exposure > 0 else { return EntryPlan("Invalid trade exposure") }
        let totalExposure=min(balance,exposure)
        let availableExposure=min(totalExposure/Double(slots),totalExposure-reservedExposure)
        guard availableExposure.isFinite,availableExposure>0 else { return EntryPlan("Shared exposure capacity exhausted") }
        var size=min(availableExposure/entry,availableRisk/distance)
        // A slot count is a ceiling, not a mandatory equal allocation.
        if allowStacking && quickExit && instrumentAwareProfit,let risk=spreadRisk {
            let movement=2*risk.recentRange-spread
            if movement>0 {
                let divisor=Double(min(slots,2))
                let maxRisk=min(totalRisk/divisor,totalRisk-reservedRisk)
                let maxExposure=min(totalExposure/divisor,totalExposure-reservedExposure)
                let ceiling=min(maxRisk/distance,maxExposure/entry)
                let needed=Position.minimumQuickProfit/movement*1.05
                size=min(ceiling,max(size,needed))
            }
        }
        if let cash=cashTarget {
            guard cash.isFinite,cash>0 else { return EntryPlan("Cash target must be positive") }
            if adaptiveSize && spread>0 {
                // Keep immediate spread cost below 45% of the simulated profit target.
                size=min(size,cash*0.45/spread)
            }
        }
        if let requested=requestedExposure {
            guard requested.isFinite,requested>=0.01 else { return EntryPlan("Enter a positive USD amount") }
            guard requested<=availableExposure+1e-9,requested/entry*distance<=availableRisk+1e-9 else {
                return EntryPlan("Requested amount exceeds remaining exposure or risk")
            }
            size=requested/entry
        }
        guard size.isFinite,size>0 else { return EntryPlan("Insufficient virtual capital") }
        // Minimum positive P&L is a first-touch threshold, not a cap on the fill.
        let activationCeiling=quickExit && smartLock ? Position.minimumQuickProfit : profitActivation
        var activation=activationCeiling
        var entryMessage="Risk and spread checks passed"
        if quickExit && instrumentAwareProfit {
            guard let risk=spreadRisk,risk.recentRange.isFinite,risk.recentRange>0 else {
                return EntryPlan("Waiting for recent price range",spreadCost:spread*size)
            }
            if let adjusted=InstrumentProfitPolicy.activation(accountTarget:activationCeiling,size:size,spread:spread,range:risk.recentRange) {
                activation=adjusted
            } else if requestedExposure != nil,2*risk.recentRange-spread>0 {
                // User-tapped paper entries may test the exact requested amount.
                // A movement estimate is a warning, not a minimum order size.
                // Keep the actual first-cent lock and all other risk checks.
                let needed=ceil(100*entry*activationCeiling/(2*risk.recentRange-spread))/100
                entryMessage="Small paper trade · $0.01 lock may take longer (indicative quick-target amount "+String(format:"$%.2f",needed)+")"
            } else {
                return EntryPlan("Even $0.01 profit requires excessive movement at this size",spreadCost:spread*size)
            }
        }
        let targetDistance=quickExit ? activation/size : (cashTarget.map{$0/size} ?? entry*targetPct)
        guard targetDistance.isFinite,targetDistance>0,targetDistance<entry else { return EntryPlan("Target distance is outside supported range") }
        if !quickExit && spread>=targetDistance*0.5 { return EntryPlan("Spread cost too high for target",spreadCost:spread*size) }
        var p=Position(id:UUID(),epic:q.epic,long:long,entry:entry,size:size,target:entry+(long ? targetDistance:-targetDistance),
            stop:entry*(1+(long ? -stopPct:stopPct)),protection:protection,quickExit:quickExit,smartLock:smartLock,opened:now)
        p.openingBid=q.bid; p.openingAsk=q.ask; p.minimumProfit=activation
        return EntryPlan(entryMessage,position:p,spreadCost:spread*size)
    }
    mutating func open(_ q: Quote, long: Bool, targetPct: Double, stopPct: Double, cashTarget: Double? = nil, protection: Double? = nil, adaptiveSize: Bool = false, quickExit: Bool = false, smartLock: Bool = false, exposureCap: Double? = nil, spreadRisk: SpreadRisk? = nil, maxPlannedLoss: Double? = nil, profitActivation: Double = Position.minimumQuickProfit, maxPositions: Int = 1, instrumentAwareProfit: Bool = false, allowStacking: Bool = false, allowOppositePositions: Bool = false, requestedExposure:Double? = nil, now: Date = Date()) -> Bool {
        let result=plan(q,long:long,targetPct:targetPct,stopPct:stopPct,cashTarget:cashTarget,protection:protection,adaptiveSize:adaptiveSize,quickExit:quickExit,smartLock:smartLock,exposureCap:exposureCap,spreadRisk:spreadRisk,maxPlannedLoss:maxPlannedLoss,profitActivation:profitActivation,maxPositions:maxPositions,instrumentAwareProfit:instrumentAwareProfit,allowStacking:allowStacking,allowOppositePositions:allowOppositePositions,requestedExposure:requestedExposure,now:now)
        guard let p=result.position else { return false }
        store(p)
        return true
    }
    @discardableResult mutating func evaluate(_ q: Quote, manual: Bool = false, timeLimit: Bool = false, positionID: UUID? = nil, signalExit: Bool = false, aiExit:Bool=false, now: Date = Date()) -> ClosedTrade? {
        guard var p = positions.first(where:{$0.epic==q.epic && (positionID==nil || $0.id==positionID)}), q.valid(at: now) else { return nil }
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
                if profit < peak - 1e-9 { lockReversal=true }
                else if profit > peak { p.peakProfit=profit }
            } else if profit >= p.profitActivation - 1e-9 {
                p.peakProfit=profit
            }
            store(p)
        }
        let quickProfit = p.smartLock != true && p.quickExit == true && (p.long ? price >= p.effectiveTarget : price <= p.effectiveTarget) && p.pnl(price) >= p.profitActivation - 1e-9
        let hitTarget = p.quickExit != true && (p.long ? price >= p.target : price <= p.target)
        let hitStop = p.long ? price <= p.stop : price >= p.stop
        guard lockReversal || quickProfit || hitTarget || hitStop || manual || timeLimit || signalExit else { return nil }
        let trade = ClosedTrade(position: p, exit: price, reason: hitStop ? ((p.long ? p.stop >= p.entry : p.stop <= p.entry) ? "Profit protection" : "Stop-loss") : lockReversal ? "Smart Profit Lock" : quickProfit ? "Quick profit" : hitTarget ? "Take-profit" : manual ? (aiExit ? "AI CLOSE NOW":"Manual") : signalExit ? "Signal invalidated" : "Time limit", time: now)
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


// All technical indicators use completed, chronological broker bid candles.
// They are informational and do not change the existing native bot strategy.
struct TechnicalBar {
    let high:Double
    let low:Double
    let close:Double
}
struct TechnicalSnapshot {
    let rsi:Double?
    let ema9:Double?
    let ema21:Double?
    let ema50:Double?
    let macd:Double?
    let macdSignal:Double?
    let atr:Double?
    let bollingerUpper:Double?
    let bollingerMiddle:Double?
    let bollingerLower:Double?
}
enum TechnicalIndicators {
    static func emaSeries(_ values:[Double],period:Int)->[Double] {
        guard period>0,values.count>=period else { return [] }
        let seed=values.prefix(period).reduce(0,+)/Double(period)
        let alpha=2.0/Double(period+1)
        var out=[seed]
        for value in values.dropFirst(period) {
            out.append(alpha*value+(1-alpha)*out[out.count-1])
        }
        return out
    }
    static func wilder(_ values:[Double],period:Int)->Double? {
        guard period>0,values.count>=period else { return nil }
        var average=values.prefix(period).reduce(0,+)/Double(period)
        for x in values.dropFirst(period) { average=(average*Double(period-1)+x)/Double(period) }
        return average
    }
    static func calculate(_ bars:[TechnicalBar])->TechnicalSnapshot? {
        guard !bars.isEmpty,bars.allSatisfy({$0.high.isFinite && $0.low.isFinite && $0.close.isFinite && $0.low>0 && $0.high >= $0.low && $0.close >= $0.low && $0.close <= $0.high}) else { return nil }
        let closes=bars.map{$0.close}
        var gains:[Double]=[],losses:[Double]=[],ranges:[Double]=[]
        for i in 1..<bars.count {
            let delta=closes[i]-closes[i-1]
            gains.append(max(0,delta)); losses.append(max(0,-delta))
            let b=bars[i],previous=closes[i-1]
            ranges.append(max(b.high-b.low,abs(b.high-previous),abs(b.low-previous)))
        }
        var rsi:Double?
        if let gain=wilder(gains,period:14),let loss=wilder(losses,period:14) {
            rsi=loss==0 ? (gain==0 ? 50:100) : 100-100/(1+gain/loss)
        }
        let fast=emaSeries(closes,period:12),slow=emaSeries(closes,period:26)
        let macd=zip(fast.suffix(slow.count),slow).map{$0.0-$0.1}
        var middle:Double?,upper:Double?,lower:Double?
        if closes.count>=20 {
            let recent=Array(closes.suffix(20)),mean=recent.reduce(0,+)/20
            let deviation=sqrt(recent.reduce(0.0){$0+pow($1-mean,2)}/20)
            middle=mean;upper=mean+2*deviation;lower=mean-2*deviation
        }
        return TechnicalSnapshot(rsi:rsi,ema9:emaSeries(closes,period:9).last,ema21:emaSeries(closes,period:21).last,ema50:emaSeries(closes,period:50).last,macd:macd.last,macdSignal:emaSeries(macd,period:9).last,atr:wilder(ranges,period:14),bollingerUpper:upper,bollingerMiddle:middle,bollingerLower:lower)
    }
}


enum TradeSignal:String,Codable {
    case buy="BUY", sell="SELL", wait="WAIT"
    var long:Bool { self == .buy }
    static func evaluate(_ t:TechnicalSnapshot,quote:Quote,previousClose:Double)->TradeSignal {
        SignalAssessment.evaluate(t,quote:quote,previousClose:previousClose).side
    }
}
struct SignalAssessment {
    let side:TradeSignal
    let score:Int
    static let waiting=SignalAssessment(side:.wait,score:0)
    // Weighted indicator agreement, NOT a calibrated win probability.
    static func evaluate(_ t:TechnicalSnapshot,quote:Quote,previousClose:Double)->SignalAssessment {
        guard let rsi=t.rsi,let fast=t.ema9,let slow=t.ema21,let ema50=t.ema50,
              let macd=t.macd,let signal=t.macdSignal,let atr=t.atr,atr>0,
              quote.ask>=quote.bid,quote.ask-quote.bid<atr,previousClose.isFinite else { return .waiting }
        let momentum=quote.mid-previousClose
        func points(_ long:Bool)->Int {
            var n=0
            if long ? fast>slow:fast<slow { n+=25 }
            if long ? slow>ema50:slow<ema50 { n+=15 }
            if long ? macd>signal:macd<signal { n+=25 }
            if long ? (rsi>=50 && rsi<70):(rsi>30 && rsi<=50) { n+=20 }
            if long ? momentum>max(atr*0.03,(quote.ask-quote.bid)*0.25):momentum < -max(atr*0.03,(quote.ask-quote.bid)*0.25) { n+=15 }
            return n
        }
        let buy=points(true),sell=points(false)
        guard rsi>30,rsi<70 else { return SignalAssessment(side:.wait,score:max(buy,sell)) }
        if buy>=75,buy>sell,momentum>0 { return SignalAssessment(side:.buy,score:buy) }
        if sell>=75,sell>buy,momentum<0 { return SignalAssessment(side:.sell,score:sell) }
        return SignalAssessment(side:.wait,score:max(buy,sell))
    }
}
enum SignalExitPolicy {
    // Never widen a stop; only cut an already losing signal position early
    // when a strong contrary signal invalidates its original direction.
    static func invalidated(long:Bool,pnl:Double,plannedLoss:Double,assessment:SignalAssessment,held:Double)->Bool {
        guard pnl.isFinite,plannedLoss.isFinite,plannedLoss>0,held>=10,pnl <= -plannedLoss*0.4,
              assessment.side != .wait,assessment.score>=85 else { return false }
        return assessment.side.long != long
    }
}
enum SignalBias:String,Decodable { case bullish="BULLISH", bearish="BEARISH", neutral="NEUTRAL" }
struct SignalAIResult:Decodable {
    let bias:SignalBias
    let action:TradeSignal
    let confidence:Int
    let reason:String
    static func parse(_ response:[String:Any])->SignalAIResult? {
        guard response["status"] as? String=="completed",let items=response["output"] as? [[String:Any]] else { return nil }
        let messages=items.filter{$0["type"] as? String=="message" && $0["role"] as? String=="assistant"}
        guard messages.count==1, messages[0]["status"] as? String=="completed",
              let parts=messages[0]["content"] as? [[String:Any]],parts.count==1,parts[0]["type"] as? String=="output_text",
              let text=parts[0]["text"] as? String,
              let data=text.data(using:.utf8),
              let result=try? JSONDecoder().decode(Self.self,from:data),
              (0...100).contains(result.confidence),!result.reason.isEmpty,result.reason.count<=240,
              result.action == .wait || (result.action == .buy && result.bias == .bullish) || (result.action == .sell && result.bias == .bearish) else { return nil }
        return result
    }
}
struct LiveRiskTicket {
    let size:Double
    let entry:Double
    let stop:Double
    let exposure:Double
    let plannedLoss:Double
    let margin:Double
    let leverage:Double
    let marginRate:Double
    let fundedLimit:Double
    let plannedLossLimit:Double

    // An ordinary market-order fill can differ from the last quote. Allow
    // bounded movement only in the user's opt-in margin mode, never exceeding
    // the funded amount or the fresh per-order/remaining aggregate risk cap.
    func acceptsFill(level:Double,stop actualStop:Double,size actualSize:Double,long:Bool,allowMarketMovement:Bool)->Bool {
        guard [level,actualStop,actualSize,entry,stop,size,marginRate,fundedLimit,plannedLossLimit].allSatisfy({$0.isFinite}),
              level>0,actualStop>0,actualSize>0,abs(actualSize-size)<1e-8,
              long ? actualStop>=stop-1e-8 && actualStop<level:actualStop<=stop+1e-8 && actualStop>level else {return false}
        let actualExposure=level*actualSize
        let actualRisk=abs(level-actualStop)*actualSize
        guard actualExposure.isFinite,actualRisk.isFinite else {return false}
        if !allowMarketMovement {
            return actualRisk<=plannedLoss+1e-8 && actualExposure<=exposure+1e-8 && actualExposure*marginRate<=margin+1e-8
        }
        let drift=min(entry*0.0005,abs(entry-stop)*0.1)
        return abs(level-entry)<=drift+1e-8 && actualExposure*marginRate<=fundedLimit+1e-9 && actualRisk<=plannedLossLimit+1e-9
    }
}
enum LiveRiskCheck {
    // Live margin risk is configurable only within these bounded presets.
    // Aggregate planned loss never exceeds 1% of effective funded capital.
    static let marginRiskPercentOptions:[Double]=[0.125,0.25,0.5,1.0]
    static let legacyRiskPercent=0.125
    static func plannedRiskLimits(balance:Double,available:Double,marginMode:Bool,marginRiskPercent:Double=0.125,reservedRisk:Double=0)->(perOrder:Double,aggregate:Double)? {
        guard balance.isFinite,available.isFinite,balance>0,available>0,reservedRisk.isFinite,reservedRisk>=0 else {return nil}
        let capital=min(100,balance,available)
        let percent=marginMode ? marginRiskPercent:legacyRiskPercent
        guard marginRiskPercentOptions.contains(percent) else {return nil}
        let individual=capital*percent/100
        let aggregate=capital*min(percent*2,1)/100
        return (max(0,min(individual,aggregate-reservedRisk)),aggregate)
    }
    // Use the stricter of the verified market percentage and account leverage.
    // No guessed margin factors or automatic account preference changes.
    static func verifiedMarginRate(leverage:Double,factor:Double?,unit:String?)->Double? {
        guard leverage.isFinite,leverage>=1,let factor=factor,factor.isFinite,factor>0,factor<=100,unit=="PERCENTAGE" else {return nil}
        let rate=max(1/leverage,factor/100)
        return rate.isFinite && rate>0 && rate<=1 ? rate:nil
    }
    static func leverageMatches(actual:Double,configured:Double,rate:Double)->Bool {
        actual.isFinite && configured.isFinite && rate.isFinite && actual>=1 && actual<=configured && rate>0 && rate<=1 && 1/actual<=rate+1e-10
    }
    private static func stopPrice(quote:Quote,long:Bool,minimumStop:Double,stopUnit:String,decimals:Int,stopPercent:Double,spreadRisk:SpreadRisk)->Double? {
        guard [quote.bid,quote.ask,minimumStop,stopPercent,spreadRisk.recentRange].allSatisfy({$0.isFinite}),
              quote.bid>0,quote.ask>=quote.bid,minimumStop>=0,stopPercent>0,
              (0...8).contains(decimals),["POINTS","PERCENTAGE"].contains(stopUnit) else {return nil}
        let entry=long ? quote.ask:quote.bid
        let tick=pow(10.0,-Double(decimals))
        let distance=stopUnit=="PERCENTAGE" ? entry*minimumStop/100:minimumStop
        let stopDistance=max(entry*stopPercent/100,quote.ask-quote.bid+distance+tick,spreadRisk.minimumDistance(quote)+tick)
        let rawStop=entry+(long ? -stopDistance:stopDistance)
        let stop=long ? floor(rawStop/tick)*tick:ceil(rawStop/tick)*tick
        return stop.isFinite && stop>0 ? stop:nil
    }
    static func minimumPlannedLoss(quote:Quote,long:Bool,minimumSize:Double,minimumStop:Double,stopUnit:String,decimals:Int,stopPercent:Double,spreadRisk:SpreadRisk)->Double? {
        guard minimumSize.isFinite,minimumSize>0,let stop=stopPrice(quote:quote,long:long,minimumStop:minimumStop,stopUnit:stopUnit,decimals:decimals,stopPercent:stopPercent,spreadRisk:spreadRisk) else {return nil}
        let loss=abs((long ? quote.ask:quote.bid)-stop)*minimumSize
        return loss.isFinite ? loss:nil
    }
    static func plan(balance:Double,available:Double,quote:Quote,long:Bool,minimumSize:Double,lotSize:Double,
                     leverage:Double,minimumStop:Double,stopUnit:String,decimals:Int,stopPercent:Double,
                     spreadRisk:SpreadRisk,requestedExposure:Double?=nil,sizeIncrement:Double?=nil,reservedExposure:Double=0,reservedRisk:Double=0,marginRate:Double?=nil,maximumSize:Double?=nil,marginRiskPercent:Double=0.125)->LiveRiskTicket? {
        guard [balance,available,minimumSize,lotSize,leverage].allSatisfy({$0.isFinite}),
              balance>0,available>0,minimumSize>0,lotSize==1,leverage>=1,
              let stop=stopPrice(quote:quote,long:long,minimumStop:minimumStop,stopUnit:stopUnit,decimals:decimals,stopPercent:stopPercent,spreadRisk:spreadRisk) else {return nil}
        let rate:Double
        if let verified=marginRate {
            guard requestedExposure != nil,verified.isFinite,verified>0,verified>=1/leverage,verified<=1,let maxSize=maximumSize,maxSize.isFinite,maxSize>=minimumSize else {return nil}
            rate=verified
        } else {
            guard leverage==1 else {return nil}
            rate=1
        }
        let capital=min(100,balance,available)
        let entry=long ? quote.ask:quote.bid
        guard reservedExposure.isFinite,reservedExposure>=0,let limits=plannedRiskLimits(balance:balance,available:available,marginMode:marginRate != nil,marginRiskPercent:marginRiskPercent,reservedRisk:reservedRisk) else {return nil}
        var size=minimumSize
        if let requested=requestedExposure {
            // In margin mode these limits apply to funded margin, not notional.
            // Risk always uses full price movement times full quantity.
            let fundedLimit=min(capital*0.25,capital*0.5-reservedExposure)
            let riskLimit=limits.perOrder
            guard requested.isFinite,requested>=0.01,requested<=fundedLimit+1e-9,riskLimit>0,
                  let step=sizeIncrement,step.isFinite,step>0,entry.isFinite,entry>0,abs(entry-stop)>0 else {return nil}
            let byFunding=requested/(entry*rate)
            let maximum=marginRate == nil ? byFunding:min(byFunding,riskLimit/abs(entry-stop),maximumSize ?? 0)
            guard maximum.isFinite,maximum>=0 else {return nil}
            // Division can round an exact broker-minimum budget just below
            // minimumSize. Start at the minimum, then independently enforce
            // the original cash, risk and broker quantity bounds below.
            let increments=floor(max(0,maximum-minimumSize)/step+1e-10)
            size=minimumSize+increments*step
            guard size.isFinite,size>=minimumSize,(marginRate==nil || size<=(maximumSize ?? 0)+1e-9),entry*size*rate<=requested+1e-9,abs(entry-stop)*size<=riskLimit+1e-9 else {return nil}
        }
        let exposure=entry*size
        let margin=exposure*rate
        let risk=abs(entry-stop)*size
        guard entry>0,risk.isFinite,risk>0,exposure.isFinite,margin.isFinite,margin<=capital*0.5+1e-9,risk+reservedRisk<=limits.aggregate+1e-9,
              spreadRisk.recentRange>0,quote.ask-quote.bid<spreadRisk.recentRange,
              !spreadRisk.isSpike(quote),2*spreadRisk.recentRange-(quote.ask-quote.bid)>=0.01/size else {return nil}
        return LiveRiskTicket(size:size,entry:entry,stop:stop,exposure:exposure,plannedLoss:risk,margin:margin,leverage:leverage,marginRate:rate,fundedLimit:requestedExposure ?? margin,plannedLossLimit:limits.perOrder)
    }
}
enum LiveLocalExitReason:String {
    case protectiveStop="Protective stop missing or changed"
    case plannedLoss="Planned-loss protection"
    case adverseSignal="Adverse-signal loss protection"
    case profitRatchet="Local profit lock"
}
enum LiveExitControl {
    // AI chart review owns discretionary profit exits only for its market.
    // It does not give AI authority to bypass loss or broker-stop protection.
    static func aiControlsProfit(reviewRunning:Bool,reviewedEpic:String?,positionEpic:String)->Bool {
        reviewRunning && reviewedEpic==positionEpic
    }
    // Recheck at dispatch and after broker verification. A queued profit lock
    // cannot fire if review was started/stopped/switched while it was waiting.
    static func allowsLocalSubmission(reason:LiveLocalExitReason,aiOwnsProfit:Bool,scheduledEpoch:UUID?,currentEpoch:UUID)->Bool {
        if reason != .profitRatchet {return true}
        return !aiOwnsProfit && scheduledEpoch==currentEpoch
    }
}
struct LiveExitTracker:Codable {
    var peak:Double? = nil
    let plannedLoss:Double
    mutating func exitReason(pnl:Double,protected:Bool=true,adverseSignal:Bool=false,aiOwnsProfit:Bool=false)->LiveLocalExitReason? {
        if aiOwnsProfit {peak=nil}
        if !protected {return .protectiveStop}
        guard pnl.isFinite else {return nil}
        if pnl <= -plannedLoss {return .plannedLoss}
        if adverseSignal {return .adverseSignal}
        guard !aiOwnsProfit else {return nil}
        if let old=peak {
            if pnl<old-1e-9 {return .profitRatchet}
            peak=max(old,pnl)
        } else if pnl>=0.01-1e-9 {peak=pnl}
        return nil
    }
    mutating func shouldClose(pnl:Double)->Bool {
        exitReason(pnl:pnl) != nil
    }
}


enum TradeChartMath {
    static func combined(_ values:[Double?])->Double? {
        guard values.allSatisfy({$0?.isFinite == true}) else { return nil }
        let total=values.compactMap{$0}.reduce(0,+)
        return total.isFinite ? total:nil
    }
}

enum ChartReviewAction:String,Decodable {case hold="HOLD",close="CLOSE_NOW",target="CLOSE_AT"}
struct ChartReviewDecision:Decodable {let slot:Int;let action:ChartReviewAction;let price:Double?}
struct ChartReviewEnvelope:Decodable {
    let reviews:[ChartReviewDecision]
    static func parse(_ response:[String:Any],sides:[Bool],bid:Double,ask:Double,atr:Double)->[ChartReviewDecision]? {
        guard response["status"] as? String=="completed",let output=response["output"] as? [[String:Any]],
              !sides.isEmpty,sides.count<=10,bid.isFinite,ask.isFinite,atr.isFinite,bid>0,ask>=bid,atr>0 else {return nil}
        let messages=output.filter{$0["type"] as? String=="message" && $0["role"] as? String=="assistant"}
        guard messages.count==1,messages[0]["status"] as? String=="completed",
              let content=messages[0]["content"] as? [[String:Any]],content.count==1,
              content[0]["type"] as? String=="output_text",let text=content[0]["text"] as? String,
              let result=try? JSONDecoder().decode(Self.self,from:Data(text.utf8)),
              result.reviews.count==sides.count,Set(result.reviews.map{$0.slot})==Set(sides.indices) else {return nil}
        for r in result.reviews {
            if r.action == .target {
                guard let p=r.price,p.isFinite,p>0 else {return nil}
                let distance=sides[r.slot] ? p-bid:ask-p
                guard distance>0,distance<=atr*2 else {return nil}
            } else if r.price != nil {return nil}
        }
        return result.reviews.sorted{$0.slot<$1.slot}
    }
}

 // Compare position identity, not its changing mark-to-market P&L.
struct AIExitIdentity {
    let id:String
    let long:Bool
    let entry:Double
    let size:Double
    func matches(_ other:AIExitIdentity)->Bool {
        id==other.id && long==other.long && entry.isFinite && other.entry.isFinite &&
        size.isFinite && other.size.isFinite && entry>0 && size>0 &&
        abs(entry-other.entry)<=max(1e-10,abs(entry)*1e-10) &&
        abs(size-other.size)<=max(1e-12,abs(size)*1e-10)
    }
    static func fresh(requested:Date,now:Date,originalMid:Double,currentMid:Double,originalATR:Double,currentATR:Double)->Bool {
        let age=now.timeIntervalSince(requested)
        return age>=0 && age<=15 && originalMid.isFinite && currentMid.isFinite &&
               originalATR.isFinite && currentATR.isFinite && originalATR>0 && currentATR>0 &&
               abs(currentMid-originalMid)<=min(originalATR,currentATR)*0.25
    }
}
