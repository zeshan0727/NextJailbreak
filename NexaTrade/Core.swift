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
    let opened: Date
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
struct PaperLedger: Codable {
    var balance = 10000.0
    var position: Position?
    var trades: [ClosedTrade] = []
    var lastExit: Date?
    var dailyLoss: Double {
        trades.filter { Calendar.current.isDateInToday($0.time) }.reduce(0) { $0 + min(0,$1.pnl) }
    }
    mutating func open(_ q: Quote, long: Bool, targetPct: Double, stopPct: Double, cashTarget: Double? = nil, protection: Double? = nil, now: Date = Date()) -> Bool {
        guard position == nil, q.valid(at: now), balance.isFinite, balance > 0,
              targetPct.isFinite, stopPct.isFinite, (0.0001...0.2).contains(targetPct),
              (0.0001...0.1).contains(stopPct) else { return false }
        let entry = long ? q.ask : q.bid
        let spread = q.ask - q.bid
        let distance = entry * stopPct
        guard spread < distance * 0.5 else { return false }
        // Paper-only: no daily realized-loss lockout or daily risk-budget deduction.
        let availableRisk = balance * 0.01
        let size = min(balance/entry, availableRisk/distance)
        guard size.isFinite, size > 0 else { return false }
        let targetDistance: Double
        if let cash = cashTarget {
            guard cash.isFinite, cash > 0 else { return false }
            targetDistance = cash / size
        } else { targetDistance = entry * targetPct }
        guard targetDistance.isFinite, targetDistance > 0, targetDistance < entry, spread < targetDistance * 0.5 else { return false }
        position = Position(id: UUID(), epic: q.epic, long: long, entry: entry, size: size,
            target: entry + (long ? targetDistance : -targetDistance),
            stop: entry * (1 + (long ? -stopPct : stopPct)), protection: protection, opened: now)
        return true
    }
    @discardableResult mutating func evaluate(_ q: Quote, manual: Bool = false, timeLimit: Bool = false, now: Date = Date()) -> ClosedTrade? {
        guard var p = position, p.epic == q.epic, q.valid(at: now) else { return nil }
        let price = p.exitPrice(q)
        if let trigger = p.protection, trigger > 0 {
            let best = p.bestPrice ?? p.entry
            p.bestPrice = p.long ? max(best,price) : min(best,price)
            if p.pnl(p.bestPrice ?? p.entry) >= trigger {
                let trail = trigger / p.size
                let candidate = p.long ? max(p.entry,(p.bestPrice ?? price)-trail) : min(p.entry,(p.bestPrice ?? price)+trail)
                p.stop = p.long ? max(p.stop,candidate) : min(p.stop,candidate)
            }
            position = p
        }
        let hitTarget = p.long ? price >= p.target : price <= p.target
        let hitStop = p.long ? price <= p.stop : price >= p.stop
        guard hitTarget || hitStop || manual || timeLimit else { return nil }
        let trade = ClosedTrade(position: p, exit: price, reason: hitStop ? ((p.long ? p.stop >= p.entry : p.stop <= p.entry) ? "Profit protection" : "Stop-loss") : hitTarget ? "Take-profit" : manual ? "Manual" : "Time limit", time: now)
        balance += trade.pnl
        trades.insert(trade, at: 0)
        position = nil
        lastExit = now
        return trade
    }
}
