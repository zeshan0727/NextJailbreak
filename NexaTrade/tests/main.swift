import Foundation
let t=Date()
func q(_ bid:Double,_ ask:Double,_ time:Date=t)->Quote { Quote(epic:"TEST",bid:bid,ask:ask,time:time) }
var ledger=PaperLedger()
assert(ledger.open(q(9.99,10),long:true,targetPct:0.1,stopPct:0.025,now:t))
assert(abs(ledger.position!.size-400)<0.00001)
assert(ledger.evaluate(q(10.99,11.01),now:t)==nil)
assert(ledger.evaluate(q(11,11.02),now:t)?.reason=="Take-profit")
assert(abs(ledger.balance-10400)<0.0001)
assert(ledger.open(q(10,10.01),long:false,targetPct:0.01,stopPct:0.005,now:t))
assert(ledger.evaluate(q(9.88,9.89),now:t)?.reason=="Take-profit")
assert(!ledger.open(q(10,10.01,t.addingTimeInterval(-15)),long:true,targetPct:0.01,stopPct:0.005,now:t))
assert(!ledger.open(q(9,10),long:true,targetPct:0.01,stopPct:0.005,now:t))
assert(ledger.open(q(9.99,10),long:true,targetPct:0.01,stopPct:0.005,now:t))
assert(ledger.evaluate(q(9.94,9.95),now:t)?.reason=="Stop-loss")
assert(ledger.open(q(9.99,10),long:true,targetPct:0.1,stopPct:0.025,now:t))
assert(ledger.evaluate(q(10.01,10.02),timeLimit:true,now:t)?.reason=="Time limit")
assert(ledger.position==nil)
assert(ledger.evaluate(q(11,11.01),now:t)==nil)
assert(ledger.trades.count==4)
assert(ledger.open(q(9.99,10),long:true,targetPct:0.1,stopPct:0.025,now:t))
assert(ledger.evaluate(q(11,11.01,t.addingTimeInterval(-20)),now:t)==nil)
assert(ledger.evaluate(q(11,11.01),now:t)?.reason=="Take-profit")
print("Paper engine tests passed")

var quick=PaperLedger()
assert(quick.open(q(9.999,10),long:true,targetPct:0.1,stopPct:0.025,cashTarget:5,now:t))
let p=quick.position!
assert(abs(p.pnl(p.target)-5)<0.0001)
assert(quick.evaluate(q(p.target-0.0001,p.target),now:t)==nil)
assert(quick.evaluate(q(p.target,p.target+0.001),now:t)?.reason=="Take-profit")
var trail=PaperLedger()
assert(trail.open(q(9.999,10),long:true,targetPct:0.1,stopPct:0.025,cashTarget:20,protection:2,now:t))
assert(trail.evaluate(q(10.01,10.011),now:t)==nil)
assert(trail.position!.stop>=10)
assert(trail.evaluate(q(10,10.001),now:t)?.reason=="Profit protection")
var costly=PaperLedger()
assert(!costly.open(q(9.95,10),long:true,targetPct:0.1,stopPct:0.025,cashTarget:5,now:t))
print("Quick profit and protection tests passed")

var afterLoss=PaperLedger()
let losingPosition=Position(id:UUID(),epic:"TEST",long:true,entry:10,size:400,target:11,stop:9.75,opened:t)
afterLoss.trades=[ClosedTrade(position:losingPosition,exit:9,reason:"Stop-loss",time:t)]
afterLoss.balance=9600
assert(afterLoss.dailyLoss < -300)
assert(afterLoss.open(q(9.99,10),long:true,targetPct:0.1,stopPct:0.025,now:t))
assert(abs(afterLoss.position!.size * (afterLoss.position!.entry-afterLoss.position!.stop) - 96)<0.0001)
var depleted=PaperLedger()
depleted.balance=0
assert(!depleted.open(q(9.99,10),long:true,targetPct:0.1,stopPct:0.025,now:t))
print("Paper-only daily loss lockout removal tests passed")

var adaptive=PaperLedger()
let wide=Quote(epic:"BTC",bid:47618.7,ask:47668.7,time:t)
let original=adaptive.plan(wide,long:true,targetPct:0.005,stopPct:0.0025,cashTarget:5,now:t)
assert(original.position==nil)
let adapted=adaptive.plan(wide,long:true,targetPct:0.005,stopPct:0.0025,cashTarget:5,adaptiveSize:true,now:t)
assert(adapted.position != nil)
assert(adapted.spreadCost<=2.25+0.00001)
assert(abs(adapted.position!.pnl(adapted.position!.target)-5)<0.00001)
assert(adapted.position!.size*(adapted.position!.entry-adapted.position!.stop)<=100)
let rising=(0..<90).map{100*pow(1.001,Double($0))}
let falling=(0..<90).map{100*pow(0.999,Double($0))}
assert(LocalMarketAgent.analyze(rising)?.direction==true)
assert(LocalMarketAgent.analyze(falling)?.direction==false)
assert(LocalMarketAgent.analyze(Array(repeating:100.0,count:90))==nil)
assert(LocalMarketAgent.analyze(Array(repeating:100.0,count:20))==nil)
print("Adaptive sizing and local ML tests passed")

let eth=Quote(epic:"ETH",bid:1471.55,ask:1473.30,time:t)
let ethPlan=adaptive.plan(eth,long:true,targetPct:0.005,stopPct:0.0025,cashTarget:5,adaptiveSize:true,now:t)
assert(ethPlan.position != nil)
assert(ethPlan.spreadCost<=2.25+0.00001)
assert(abs(ethPlan.position!.pnl(ethPlan.position!.target)-5)<0.00001)
assert(adaptive.plan(eth,long:true,targetPct:0.005,stopPct:0.0025,cashTarget:5,now:t).position==nil)
print("ETH adaptive sizing regression passed")

var rapid=PaperLedger()
assert(rapid.open(q(9.99,10),long:true,targetPct:0.005,stopPct:0.025,quickExit:true,now:t))
assert(rapid.evaluate(q(9.99,10),now:t)==nil)
assert(rapid.evaluate(q(10,10.01),now:t)==nil)
let small=rapid.evaluate(q(10.001,10.011),now:t)!
assert(small.reason=="Quick profit" && small.pnl>0 && small.pnl<5)
assert(rapid.open(q(10,10.01),long:false,targetPct:0.005,stopPct:0.025,quickExit:true,now:t))
assert(rapid.evaluate(q(9.99,10),now:t)==nil)
let shortWin=rapid.evaluate(q(9.98,9.99),now:t)!
assert(shortWin.reason=="Quick profit" && shortWin.pnl>0)
assert(rapid.open(q(9.99,10),long:true,targetPct:0.005,stopPct:0.025,quickExit:true,now:t))
assert(rapid.evaluate(q(11,11.01),now:t)!.pnl>5)
assert(rapid.open(q(9.99,10),long:true,targetPct:0.005,stopPct:0.025,quickExit:true,now:t))
assert(rapid.evaluate(q(9.7,9.71),now:t)?.reason=="Stop-loss")
print("Variable quick profit long/short and stop tests passed")

var noTimer=PaperLedger()
assert(noTimer.open(q(9.99,10),long:true,targetPct:0.005,stopPct:0.025,quickExit:true,now:t))
let later=t.addingTimeInterval(62)
let opened=noTimer.position!.opened
assert(!ExitPolicy.timeLimitReached(opened:opened,minutes:1,now:later))
assert(noTimer.evaluate(q(9.98,9.99,later),timeLimit:ExitPolicy.timeLimitReached(opened:opened,minutes:1,now:later),now:later)==nil)
assert(noTimer.position != nil)
let recovered=t.addingTimeInterval(120)
assert(noTimer.evaluate(q(10.01,10.02,recovered),timeLimit:ExitPolicy.timeLimitReached(opened:opened,minutes:1,now:recovered),now:recovered)?.reason=="Quick profit")
assert(noTimer.open(q(9.99,10),long:true,targetPct:0.005,stopPct:0.025,quickExit:true,now:t))
assert(noTimer.evaluate(q(9.70,9.71,later),timeLimit:ExitPolicy.timeLimitReached(opened:t,minutes:1,now:later),now:later)?.reason=="Stop-loss")
assert(ExitPolicy.timeLimitReached(enabled:true,opened:t,minutes:1,now:later))
assert(!ExitPolicy.timeLimitReached(enabled:true,opened:t,minutes:1,now:t.addingTimeInterval(59)))
print("Optional time exit and recovery regression tests passed")

var firstTouch=PaperLedger()
assert(firstTouch.open(q(9.99,10),long:true,targetPct:0.005,stopPct:0.025,quickExit:true,now:t))
let longTP=firstTouch.position!.effectiveTarget
assert(abs(firstTouch.position!.pnl(longTP)-0.01)<1e-8)
assert(firstTouch.evaluate(q(longTP-0.000001,longTP),now:t)==nil)
assert(firstTouch.evaluate(q(longTP,longTP+0.01),now:t)?.reason=="Quick profit")
assert(firstTouch.open(q(10,10.01),long:false,targetPct:0.005,stopPct:0.025,quickExit:true,now:t))
let shortTP=firstTouch.position!.effectiveTarget
assert(firstTouch.evaluate(q(shortTP,shortTP+0.000001),now:t)==nil)
assert(firstTouch.evaluate(q(shortTP-0.01,shortTP),now:t)?.reason=="Quick profit")
assert(firstTouch.open(q(9.99,10),long:true,targetPct:0.005,stopPct:0.025,quickExit:true,now:t))
assert(firstTouch.evaluate(q(10.10,10.11),now:t)!.pnl>0.01)
print("Minimum-profit target first-touch and uncapped fill tests passed")

var ratchet=PaperLedger(balance:100)
assert(ratchet.open(q(9.999,10),long:true,targetPct:0.005,stopPct:0.025,quickExit:true,smartLock:true,exposureCap:20,now:t))
assert(ratchet.position!.size*ratchet.position!.entry<=20)
assert(ratchet.evaluate(q(10.015,10.016),now:t)==nil)
assert(abs(ratchet.position!.peakProfit!-0.03)<1e-8)
assert(ratchet.evaluate(q(10.03,10.031),now:t)==nil)
assert(abs(ratchet.position!.peakProfit!-0.06)<1e-8)
assert(ratchet.evaluate(q(10.03,10.031),now:t)==nil)
let ratchetExit=ratchet.evaluate(q(10.02,10.021),now:t)!
assert(ratchetExit.reason=="Smart Profit Lock" && abs(ratchetExit.pnl-0.04)<1e-8)
assert(ratchet.open(q(10,10.001),long:false,targetPct:0.005,stopPct:0.025,quickExit:true,smartLock:true,exposureCap:20,now:t))
assert(ratchet.evaluate(q(9.98,9.985),now:t)==nil)
assert(ratchet.evaluate(q(9.96,9.97),now:t)==nil)
assert(ratchet.evaluate(q(9.97,9.98),now:t)?.reason=="Smart Profit Lock")
print("Smart Profit Lock and capped exposure tests passed")

let spreadGuard=SpreadRisk(typicalSpread:50,recentRange:30)
var spreadLedger=PaperLedger(balance:100)
assert(spreadLedger.plan(wide,long:true,targetPct:0.005,stopPct:0.0025,quickExit:true,exposureCap:100,spreadRisk:spreadGuard,now:t).position==nil)
let safeBTC=spreadLedger.plan(wide,long:true,targetPct:0.005,stopPct:0.004,quickExit:true,exposureCap:100,spreadRisk:spreadGuard,now:t)
assert(safeBTC.position != nil)
assert(abs(safeBTC.position!.pnl(safeBTC.position!.stop))<=1.00000001)
assert(abs(safeBTC.position!.pnl(wide.bid)+safeBTC.spreadCost)<1e-8)
let spike=Quote(epic:"BTC",bid:47618.7,ask:47718.7,time:t)
assert(spreadLedger.plan(spike,long:true,targetPct:0.005,stopPct:0.01,quickExit:true,spreadRisk:spreadGuard,now:t).position==nil)
let fx=Quote(epic:"EURUSD",bid:1.10000,ask:1.10006,time:t)
let fxGuard=SpreadRisk(typicalSpread:0.00006,recentRange:0.0002)
assert(spreadLedger.plan(fx,long:false,targetPct:0.005,stopPct:0.0001,quickExit:true,spreadRisk:fxGuard,now:t).position==nil)
let goodFX=spreadLedger.plan(fx,long:false,targetPct:0.005,stopPct:0.001,quickExit:true,spreadRisk:fxGuard,now:t)
assert(goodFX.position != nil)
assert(goodFX.position!.stop>fx.ask)
assert(SpreadRisk.median([0.03,0.01,0.02])==0.02)
print("Instrument spread, spike, stop buffer and risk tests passed")

assert(ReentryPolicy.delay(spread:0.1,candleRange:1,spike:false,consecutiveLosses:0,lastWasLoss:false)==5)
assert(ReentryPolicy.delay(spread:0.5,candleRange:1,spike:false,consecutiveLosses:0,lastWasLoss:false)==20)
assert(ReentryPolicy.delay(spread:0.1,candleRange:1,spike:false,consecutiveLosses:1,lastWasLoss:true)==30)
assert(ReentryPolicy.delay(spread:0.1,candleRange:1,spike:false,consecutiveLosses:2,lastWasLoss:true)==60)
assert(ReentryPolicy.delay(spread:0.1,candleRange:1,spike:false,consecutiveLosses:3,lastWasLoss:true)==120)
assert(ReentryPolicy.delay(spread:0.1,candleRange:1,spike:true,consecutiveLosses:0,lastWasLoss:false)==120)
assert(ReentryPolicy.delay(spread:0.1,candleRange:0,spike:false,consecutiveLosses:0,lastWasLoss:false)==120)
print("Adaptive re-entry policy tests passed")

let preset100=AccountRiskPreset(startingBalance:100,currentBalance:100)
assert(abs(preset100.plannedLoss-0.25)<1e-8)
assert(abs(preset100.activation-0.05)<1e-8)
assert(preset100.exposure==50)
let depletedPreset=AccountRiskPreset(startingBalance:100,currentBalance:80)
assert(abs(depletedPreset.plannedLoss-0.20)<1e-8)
assert(abs(depletedPreset.activation-0.04)<1e-8)
assert(AccountRiskPreset(startingBalance:100,currentBalance:150).plannedLoss==preset100.plannedLoss)
var presetLedger=PaperLedger(balance:100)
assert(presetLedger.open(q(9.99,10),long:true,targetPct:0.005,stopPct:0.025,quickExit:true,smartLock:true,exposureCap:preset100.exposure,maxPlannedLoss:preset100.plannedLoss,profitActivation:preset100.activation,now:t))
let presetPosition=presetLedger.position!
assert(abs(presetPosition.pnl(presetPosition.stop))<=0.25+1e-8)
assert(presetPosition.entry*presetPosition.size<=50)
assert(presetPosition.profitActivation==0.01)
assert(presetLedger.evaluate(q(10.005,10.015),now:t)==nil && presetLedger.position!.peakProfit==nil)
assert(presetLedger.evaluate(q(10.03,10.04),now:t)==nil && presetLedger.position!.peakProfit != nil)
assert(presetLedger.evaluate(q(10.06,10.07),now:t)==nil && presetLedger.position!.peakProfit != nil)
assert(presetLedger.evaluate(q(10.055,10.065),now:t)?.reason=="Smart Profit Lock")
print("Balance-scaled exposure, stop and profit activation tests passed")

var rankingLedger=PaperLedger(balance:100)
let rankQuote=Quote(epic:"RANK",bid:100,ask:100.01,time:t)
let rankPlan=rankingLedger.plan(rankQuote,long:true,targetPct:0.005,stopPct:0.02,quickExit:true,exposureCap:50,maxPlannedLoss:0.25,profitActivation:0.05,now:t)
let rankPosition=rankPlan.position!
let rankCloses=(0..<40).map{99.0+Double($0)*0.025}
let rankRanges=Array(repeating:0.2,count:40)
let goodRank=MarketRank.evaluate(quote:rankQuote,closes:rankCloses,ranges:rankRanges,position:rankPosition,signalStrength:0.4,now:t)
assert(goodRank != nil)
let wideRank=Quote(epic:"RANK",bid:100,ask:100.3,time:t)
assert(MarketRank.evaluate(quote:wideRank,closes:rankCloses,ranges:rankRanges,position:rankPosition,signalStrength:0.4,now:t)==nil)
let oldRank=Quote(epic:"RANK",bid:100,ask:100.01,time:t.addingTimeInterval(-60))
assert(MarketRank.evaluate(quote:oldRank,closes:rankCloses,ranges:rankRanges,position:rankPosition,signalStrength:0.4,now:t)==nil)
let mediumRank=Quote(epic:"RANK",bid:100,ask:100.06,time:t)
let medium=MarketRank.evaluate(quote:mediumRank,closes:rankCloses,ranges:rankRanges,position:rankPosition,signalStrength:0.4,now:t)
assert(medium != nil && goodRank!.score>medium!.score)
print("Market ranking regression tests passed")

var parallel=PaperLedger(balance:100)
let gq=Quote(epic:"GOLD",bid:99.99,ask:100,time:t)
let eq=Quote(epic:"EURUSD",bid:1.10,ask:1.10001,time:t)
assert(parallel.open(gq,long:true,targetPct:0.005,stopPct:0.005,quickExit:true,smartLock:true,exposureCap:50,maxPlannedLoss:0.25,maxPositions:2,now:t))
assert(!parallel.open(gq,long:false,targetPct:0.005,stopPct:0.005,exposureCap:50,maxPlannedLoss:0.25,maxPositions:2,now:t))
assert(parallel.open(eq,long:false,targetPct:0.005,stopPct:0.005,quickExit:true,smartLock:true,exposureCap:50,maxPlannedLoss:0.25,maxPositions:2,now:t))
assert(parallel.positions.count==2 && parallel.reservedExposure<=50+1e-8 && parallel.reservedRisk<=0.25+1e-8)
let goldUp=Quote(epic:"GOLD",bid:100.1,ask:100.11,time:t)
assert(parallel.evaluate(goldUp,now:t)==nil)
assert(parallel.position(for:"GOLD")?.peakProfit != nil && parallel.position(for:"EURUSD")?.peakProfit==nil)
assert(parallel.evaluate(Quote(epic:"GOLD",bid:100.08,ask:100.09,time:t),now:t)?.reason=="Smart Profit Lock")
assert(parallel.positions.count==1 && parallel.position(for:"EURUSD") != nil)
let roundTrip=try! JSONDecoder().decode(PaperLedger.self,from:JSONEncoder().encode(parallel))
assert(roundTrip.positions.count==1)
print("Parallel ledger, shared budgets and independent exits passed")

assert(InstrumentProfitPolicy.activation(accountTarget:0.05,size:0.00625,spread:0.5,range:1.5)==0.01)
assert(InstrumentProfitPolicy.activation(accountTarget:0.05,size:0.00625,spread:0.5,range:0.1)==nil)
assert(InstrumentProfitPolicy.activation(accountTarget:0.05,size:1,spread:0.01,range:1)==0.05)
var instrumentLedger=PaperLedger(balance:100)
let goldQuote=Quote(epic:"GOLD",bid:3999.5,ask:4000,time:t)
let goldRisk=SpreadRisk(typicalSpread:0.5,recentRange:1.5)
let adjustedGold=instrumentLedger.plan(goldQuote,long:true,targetPct:0.005,stopPct:0.0025,quickExit:true,smartLock:true,exposureCap:50,spreadRisk:goldRisk,maxPlannedLoss:0.25,profitActivation:0.05,maxPositions:2,instrumentAwareProfit:true,now:t)
assert(adjustedGold.position?.profitActivation==0.01)
assert(abs(adjustedGold.position!.effectiveTarget-4000)+0.5<=3)
assert(instrumentLedger.plan(goldQuote,long:true,targetPct:0.005,stopPct:0.0025,quickExit:true,exposureCap:50,spreadRisk:SpreadRisk(typicalSpread:0.5,recentRange:0.4),maxPlannedLoss:0.25,profitActivation:0.05,maxPositions:2,instrumentAwareProfit:true,now:t).position==nil)
print("Instrument-aware profit activation and unreachable-target tests passed")

var oldLockLedger=PaperLedger(balance:100)
assert(oldLockLedger.open(q(9.99,10),long:true,targetPct:0.005,stopPct:0.025,quickExit:true,smartLock:true,exposureCap:20,profitActivation:0.05,now:t))
oldLockLedger.position!.minimumProfit=0.05
oldLockLedger=try! JSONDecoder().decode(PaperLedger.self,from:JSONEncoder().encode(oldLockLedger))
assert(oldLockLedger.position!.profitActivation==0.01)
assert(oldLockLedger.evaluate(q(10.02,10.03),now:t)==nil)
assert(abs(oldLockLedger.position!.peakProfit!-0.04)<1e-8)
assert(oldLockLedger.evaluate(q(10.02,10.03),now:t)==nil)
let oldLockExit=oldLockLedger.evaluate(q(10.015,10.025),now:t)!
assert(oldLockExit.reason=="Smart Profit Lock" && abs(oldLockExit.pnl-0.03)<1e-8)
assert(oldLockLedger.open(q(10,10.01),long:false,targetPct:0.005,stopPct:0.025,quickExit:true,smartLock:true,exposureCap:20,profitActivation:0.05,now:t))
oldLockLedger.position!.minimumProfit=0.05
assert(oldLockLedger.evaluate(q(9.97,9.98),now:t)==nil)
assert(abs(oldLockLedger.position!.peakProfit!-0.04)<1e-8)
assert(oldLockLedger.evaluate(q(9.975,9.985),now:t)?.reason=="Smart Profit Lock")
print("Restored legacy thresholds and first-cent BUY/SELL ratchet tests passed")

var many=PaperLedger(balance:100)
let multiEpics=["GOLD","SILVER","EURUSD","GBPUSD","US500","US100","BTCUSD","ETHUSD"]
for (idx,epic) in multiEpics.enumerated() {
    let quote=Quote(epic:epic,bid:99.99,ask:100,time:t)
    assert(many.open(quote,long:idx%2==0,targetPct:0.005,stopPct:0.005,exposureCap:50,maxPlannedLoss:0.25,maxPositions:8,now:t))
}
assert(many.positions.count==8 && many.reservedExposure<=50+1e-8 && many.reservedRisk<=0.25+1e-8)
assert(!many.open(Quote(epic:"GOLD",bid:99.99,ask:100,time:t),long:false,targetPct:0.005,stopPct:0.005,exposureCap:50,maxPlannedLoss:0.25,maxPositions:10,now:t))
let oldMany=try! JSONDecoder().decode(PaperLedger.self,from:JSONEncoder().encode(many))
assert(oldMany.positions.count==8)
assert(many.evaluate(Quote(epic:"SILVER",bid:99.99,ask:100,time:t),manual:true,now:t)?.position.epic=="SILVER")
assert(many.positions.count==7 && many.position(for:"GOLD") != nil && many.position(for:"SILVER")==nil)
print("Multi-position shared cap, persistence and independent close tests passed")

var stackLedger=PaperLedger(balance:100)
let stackFirst=Quote(epic:"GOLD",bid:3690.0,ask:3690.5,time:t)
let stackRisk=SpreadRisk(typicalSpread:0.5,recentRange:1.2)
assert(stackLedger.open(stackFirst,long:true,targetPct:0.005,stopPct:0.0025,quickExit:true,smartLock:true,exposureCap:50,spreadRisk:stackRisk,maxPlannedLoss:0.25,maxPositions:4,instrumentAwareProfit:true,allowStacking:true,now:t))
let stackLater=t.addingTimeInterval(8)
let stackNext=Quote(epic:"GOLD",bid:3691.1,ask:3691.6,time:stackLater)
assert(stackLedger.open(stackNext,long:true,targetPct:0.005,stopPct:0.0025,quickExit:true,smartLock:true,exposureCap:50,spreadRisk:stackRisk,maxPlannedLoss:0.25,maxPositions:4,instrumentAwareProfit:true,allowStacking:true,now:stackLater))
assert(stackLedger.positions(for:"GOLD").count==2)
assert(stackLedger.reservedExposure<=50+1e-8 && stackLedger.reservedRisk<=0.25+1e-8)
let secondID=stackLedger.positions(for:"GOLD")[1].id
assert(stackLedger.evaluate(stackNext,manual:true,positionID:secondID,now:stackLater)?.position.id==secondID)
assert(stackLedger.positions(for:"GOLD").count==1)
print("Adaptive sizing and independent same-instrument exits passed")

var dualLedger=PaperLedger(balance:100)
let dualRisk=SpreadRisk(typicalSpread:0.5,recentRange:2)
let dualBuy=Quote(epic:"GOLD",bid:3690.0,ask:3690.5,time:t)
assert(dualLedger.open(dualBuy,long:true,targetPct:0.005,stopPct:0.0025,quickExit:true,smartLock:true,exposureCap:50,spreadRisk:dualRisk,maxPlannedLoss:0.25,maxPositions:10,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:true,now:t))
let dualTime=t.addingTimeInterval(8)
let dualSell=Quote(epic:"GOLD",bid:3688.0,ask:3688.5,time:dualTime)
assert(!dualLedger.open(dualSell,long:false,targetPct:0.005,stopPct:0.0025,quickExit:true,smartLock:true,exposureCap:50,spreadRisk:dualRisk,maxPlannedLoss:0.25,maxPositions:10,instrumentAwareProfit:true,allowStacking:true,now:dualTime))
assert(dualLedger.open(dualSell,long:false,targetPct:0.005,stopPct:0.0025,quickExit:true,smartLock:true,exposureCap:50,spreadRisk:dualRisk,maxPlannedLoss:0.25,maxPositions:10,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:true,now:dualTime))
assert(!dualLedger.open(dualSell,long:false,targetPct:0.005,stopPct:0.0025,quickExit:true,smartLock:true,exposureCap:50,spreadRisk:dualRisk,maxPlannedLoss:0.25,maxPositions:10,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:true,now:dualTime))
let dualThirdTime=t.addingTimeInterval(16)
let dualThird=Quote(epic:"GOLD",bid:3686.8,ask:3687.3,time:dualThirdTime)
assert(dualLedger.open(dualThird,long:false,targetPct:0.005,stopPct:0.0025,quickExit:true,smartLock:true,exposureCap:50,spreadRisk:dualRisk,maxPlannedLoss:0.25,maxPositions:10,instrumentAwareProfit:true,allowStacking:true,allowOppositePositions:true,now:dualThirdTime))
assert(dualLedger.positions.count==3 && dualLedger.reservedExposure<=50+1e-8 && dualLedger.reservedRisk<=0.25+1e-8)
let dualLongID=dualLedger.positions.first(where:{$0.long})!.id
assert(dualLedger.evaluate(dualThird,manual:true,positionID:dualLongID,now:dualThirdTime)?.position.id==dualLongID)
assert(dualLedger.positions.count==2 && dualLedger.positions.allSatisfy{!$0.long})
print("Independent opposing paper entries and shared gross risk tests passed")

let fixedCapitalGrowth=AccountRiskPreset(startingBalance:100,currentBalance:150)
assert(abs(fixedCapitalGrowth.exposure-50)<1e-9)
assert(abs(fixedCapitalGrowth.plannedLoss-0.25)<1e-9)
let fixedCapitalDrawdown=AccountRiskPreset(startingBalance:100,currentBalance:80)
assert(abs(fixedCapitalDrawdown.exposure-40)<1e-9)
assert(abs(fixedCapitalDrawdown.plannedLoss-0.20)<1e-9)
print("Fixed $100 capital risk ceilings verified")

let increasingBars=(1...80).map{ i in TechnicalBar(high:Double(i)+1,low:Double(i)-0.5,close:Double(i)) }
let increasingIndicators=TechnicalIndicators.calculate(increasingBars)!
assert(increasingIndicators.rsi==100)
assert(increasingIndicators.ema9!>increasingIndicators.ema21!)
assert(increasingIndicators.macd!>0 && increasingIndicators.macdSignal != nil)
assert(abs(increasingIndicators.atr!-2)<1e-9)
let flatBars=Array(repeating:TechnicalBar(high:101,low:99,close:100),count:80)
let flatIndicators=TechnicalIndicators.calculate(flatBars)!
assert(flatIndicators.rsi==50 && flatIndicators.macd==0 && flatIndicators.bollingerUpper==100 && flatIndicators.bollingerLower==100)
assert(TechnicalIndicators.calculate(Array(flatBars.prefix(10)))?.rsi==nil)
print("Completed-candle technical indicator tests passed")

let signalQuote=Quote(epic:"TEST",bid:10,ask:10.01,time:t)
let buyIndicators=TechnicalSnapshot(rsi:60,ema9:10,ema21:9,ema50:8,macd:0.2,macdSignal:0.1,atr:0.3,bollingerUpper:11,bollingerMiddle:10,bollingerLower:9)
assert(TradeSignal.evaluate(buyIndicators,quote:signalQuote,previousClose:9.9) == .buy)
let liveTestRisk=SpreadRisk(typicalSpread:0.01,recentRange:0.3)
assert(LiveRiskCheck.plan(balance:10,available:10,quote:signalQuote,long:true,minimumSize:1,lotSize:1,leverage:1,minimumStop:0.01,stopUnit:"POINTS",decimals:2,stopPercent:0.25,spreadRisk:liveTestRisk)==nil)
assert(LiveRiskCheck.plan(balance:100,available:100,quote:signalQuote,long:true,minimumSize:1,lotSize:1,leverage:10,minimumStop:0.01,stopUnit:"POINTS",decimals:2,stopPercent:0.25,spreadRisk:liveTestRisk)==nil)
assert(LiveRiskCheck.plan(balance:100,available:100,quote:signalQuote,long:true,minimumSize:1,lotSize:1,leverage:1,minimumStop:0.01,stopUnit:"POINTS",decimals:2,stopPercent:0.25,spreadRisk:liveTestRisk) != nil)
var liveTrack=LiveExitTracker(plannedLoss:0.025)
assert(!liveTrack.shouldClose(pnl:0.008))
assert(!liveTrack.shouldClose(pnl:0.015))
assert(!liveTrack.shouldClose(pnl:0.02))
assert(liveTrack.shouldClose(pnl:0.018))
print("Signal and live funded-risk checks passed")

let agreement=SignalAssessment.evaluate(buyIndicators,quote:signalQuote,previousClose:9.9)
assert(agreement.side == .buy && agreement.score==100)
let bearishAgreement=SignalAssessment(side:.sell,score:85)
assert(SignalExitPolicy.invalidated(long:true,pnl:-0.05,plannedLoss:0.10,assessment:bearishAgreement,held:20))
assert(!SignalExitPolicy.invalidated(long:true,pnl:-0.01,plannedLoss:0.10,assessment:bearishAgreement,held:20))
assert(!SignalExitPolicy.invalidated(long:true,pnl:-0.05,plannedLoss:0.10,assessment:SignalAssessment(side:.sell,score:75),held:20))
let aiReviewFixture:[String:Any]=["status":"completed","output":[["type":"message","role":"assistant","status":"completed","content":[["type":"output_text","text":"{\"bias\":\"BULLISH\",\"action\":\"BUY\",\"confidence\":85,\"reason\":\"Aligned momentum\"}"]]]]]
assert(SignalAIResult.parse(aiReviewFixture)?.confidence==85)
assert(SignalAIResult.parse(["status":"incomplete","output":[]])==nil)
print("Indicator agreement, AI response validation and adverse-signal exit tests passed")

assert(abs(TradeChartMath.combined([0.02,-0.01,0.03])!-0.04)<1e-9)
assert(TradeChartMath.combined([0.02,nil])==nil)
assert(TradeChartMath.combined([])==0)
print("All-position P&L aggregation tests passed")

let waitReviewFixture:[String:Any]=["status":"completed","output":[["type":"message","role":"assistant","status":"completed","content":[["type":"output_text","text":"{\"bias\":\"BEARISH\",\"action\":\"WAIT\",\"confidence\":82,\"reason\":\"Spread too wide\"}"]]]]]
assert(SignalAIResult.parse(waitReviewFixture)?.action == .wait)
assert(SignalAIResult.parse(waitReviewFixture)?.bias == .bearish)
print("AI bias and WAIT response validation passed")

let chartFixture:[String:Any]=["status":"completed","output":[["type":"message","role":"assistant","status":"completed","content":[["type":"output_text","text":"{\"reviews\":[{\"slot\":0,\"action\":\"HOLD\",\"price\":null},{\"slot\":1,\"action\":\"CLOSE_AT\",\"price\":99.5}]}"]]]]]
assert(ChartReviewEnvelope.parse(chartFixture,sides:[true,false],bid:100,ask:100.1,atr:1)?.count==2)
assert(ChartReviewEnvelope.parse(chartFixture,sides:[true,true],bid:100,ask:100.1,atr:1)==nil)
assert(ChartReviewEnvelope.parse(chartFixture,sides:[true],bid:100,ask:100.1,atr:1)==nil)
print("Chart review validation passed")

let amountQuote=Quote(epic:"TEST",bid:9.99,ask:10,time:t)
var amountLedger=PaperLedger(balance:100)
assert(amountLedger.open(amountQuote,long:true,targetPct:0.01,stopPct:0.005,exposureCap:50,maxPlannedLoss:0.25,maxPositions:2,requestedExposure:2,now:t))
assert(abs(amountLedger.positions[0].size*amountLedger.positions[0].entry-2)<1e-9)
assert(amountLedger.open(Quote(epic:"OTHER",bid:9.99,ask:10,time:t),long:false,targetPct:0.01,stopPct:0.005,exposureCap:50,maxPlannedLoss:0.25,maxPositions:2,requestedExposure:1,now:t))
assert(!amountLedger.open(Quote(epic:"THIRD",bid:9.99,ask:10,time:t),long:true,targetPct:0.01,stopPct:0.005,maxPositions:2,requestedExposure:1,now:t))
assert(LiveRiskCheck.plan(balance:100,available:100,quote:signalQuote,long:true,minimumSize:1,lotSize:1,leverage:1,minimumStop:0.01,stopUnit:"POINTS",decimals:2,stopPercent:0.25,spreadRisk:liveTestRisk,requestedExposure:2,sizeIncrement:1)==nil)
print("Requested exposure and two-position cap tests passed")

let microGold=Quote(epic:"GOLD",bid:3700,ask:3700.5,time:t)
let microSpreadRisk=SpreadRisk(typicalSpread:0.5,recentRange:1.75)
var microLedger=PaperLedger(balance:100)
let microPlan=microLedger.plan(microGold,long:true,targetPct:0.01,stopPct:0.0025,quickExit:true,smartLock:true,exposureCap:50,spreadRisk:microSpreadRisk,maxPlannedLoss:0.25,maxPositions:2,instrumentAwareProfit:true,requestedExposure:0.10,now:t)
assert(microPlan.position != nil)
assert(abs(microPlan.position!.entry*microPlan.position!.size-0.10)<1e-9)
assert(microPlan.position!.profitActivation==0.01 && microPlan.reason.hasPrefix("Small paper trade"))
let twoDollarPlan=microLedger.plan(microGold,long:true,targetPct:0.01,stopPct:0.0025,quickExit:true,smartLock:true,exposureCap:50,spreadRisk:microSpreadRisk,maxPlannedLoss:0.25,maxPositions:2,instrumentAwareProfit:true,requestedExposure:2,now:t)
assert(twoDollarPlan.position != nil && abs(twoDollarPlan.position!.entry*twoDollarPlan.position!.size-2)<1e-9)
assert(microLedger.plan(microGold,long:true,targetPct:0.01,stopPct:0.0025,quickExit:true,smartLock:true,exposureCap:50,spreadRisk:microSpreadRisk,maxPlannedLoss:0.25,maxPositions:2,instrumentAwareProfit:true,now:t).position != nil)
assert(microLedger.plan(microGold,long:true,targetPct:0.01,stopPct:0.0025,quickExit:true,smartLock:true,exposureCap:50,spreadRisk:microSpreadRisk,maxPlannedLoss:0.25,maxPositions:2,instrumentAwareProfit:true,requestedExposure:26,now:t).position == nil)
print("Exact small paper amounts and retained risk ceiling tests passed")

let aiExitIdentity=AIExitIdentity(id:"deal1",long:true,entry:10,size:0.2)
assert(aiExitIdentity.matches(AIExitIdentity(id:"deal1",long:true,entry:10,size:0.2)))
assert(!aiExitIdentity.matches(AIExitIdentity(id:"deal2",long:true,entry:10,size:0.2)))
assert(!aiExitIdentity.matches(AIExitIdentity(id:"deal1",long:false,entry:10,size:0.2)))
assert(!aiExitIdentity.matches(AIExitIdentity(id:"deal1",long:true,entry:10,size:0.1)))
assert(AIExitIdentity.fresh(requested:t,now:t.addingTimeInterval(3),originalMid:10,currentMid:10.1,originalATR:1,currentATR:1))
assert(!AIExitIdentity.fresh(requested:t,now:t.addingTimeInterval(16),originalMid:10,currentMid:10,originalATR:1,currentATR:1))
assert(!AIExitIdentity.fresh(requested:t,now:t.addingTimeInterval(3),originalMid:10,currentMid:10.5,originalATR:1,currentATR:1))
var aiExitLedger=PaperLedger(balance:100)
assert(aiExitLedger.open(amountQuote,long:true,targetPct:0.01,stopPct:0.005,requestedExposure:2,now:t))
let aiClosed=aiExitLedger.evaluate(amountQuote,manual:true,positionID:aiExitLedger.positions[0].id,aiExit:true,now:t)
assert(aiClosed?.reason=="AI CLOSE NOW" && aiExitLedger.positions.isEmpty)
print("AI close identity, freshness and paper exit tests passed")


// Margin sizing must be explicitly enabled and never reduces full-notional stop risk.
let marginQuote=Quote(epic:"MARGIN-TEST",bid:9.9999,ask:10,time:t)
let marginSpread=SpreadRisk(typicalSpread:0.0001,recentRange:0.04)
assert(LiveRiskCheck.verifiedMarginRate(leverage:20,factor:1,unit:"PERCENTAGE")==0.05)
assert(LiveRiskCheck.verifiedMarginRate(leverage:20,factor:10,unit:"PERCENTAGE")==0.1)
assert(LiveRiskCheck.verifiedMarginRate(leverage:20,factor:nil,unit:"PERCENTAGE")==nil)
assert(LiveRiskCheck.verifiedMarginRate(leverage:20,factor:5,unit:"POINTS")==nil)
assert(LiveRiskCheck.verifiedMarginRate(leverage:0,factor:5,unit:"PERCENTAGE")==nil)
assert(LiveRiskCheck.leverageMatches(actual:10,configured:20,rate:0.1))
assert(!LiveRiskCheck.leverageMatches(actual:5,configured:20,rate:0.1))
assert(!LiveRiskCheck.leverageMatches(actual:30,configured:20,rate:0.1))
func marginTest(_ requested:Double=1,leverage:Double=10,rate:Double?=0.1,maxSize:Double?=100,balance:Double=10,available:Double=10,reserved:Double=0,reservedRisk:Double=0)->LiveRiskTicket? {
    LiveRiskCheck.plan(balance:balance,available:available,quote:marginQuote,long:true,minimumSize:0.3,lotSize:1,leverage:leverage,minimumStop:0.0001,stopUnit:"POINTS",decimals:4,stopPercent:0.01,spreadRisk:marginSpread,requestedExposure:requested,sizeIncrement:0.1,reservedExposure:reserved,reservedRisk:reservedRisk,marginRate:rate,maximumSize:maxSize)
}
let marginTicket=marginTest()
assert(marginTicket != nil)
assert(abs(marginTicket!.margin-1)<1e-7)
assert(abs(marginTicket!.exposure-10)<1e-7)
assert(marginTicket!.plannedLoss<=0.0125 && marginTicket!.plannedLoss>0)
assert(marginTest(rate:nil)==nil) // leverage not permitted in fully funded mode
assert(marginTest(rate:0.05)==nil) // underestimates the broker margin
assert(marginTest(maxSize:nil)==nil)
assert(marginTest(maxSize:0.2)==nil)
assert(marginTest(maxSize:0.5)!.size<=0.5+1e-9)
assert(marginTest(0.2)==nil) // minimum quantity does not fit
assert(marginTest(3)==nil) // per-trade ceiling on $10
assert(marginTest(reserved:4.1)==nil) // aggregate margin ceiling
assert(marginTest(reservedRisk:0.024)==nil) // aggregate planned loss cannot be bypassed
assert(marginTest(30,balance:1000,available:1000)==nil) // strict $100 funded-capital ceiling

// $40 minimum notional can fit margin but still fails the unchanged planned-loss limit.
let goldLike=Quote(epic:"GOLD-LIKE",bid:3999.9,ask:4000,time:t)
let goldSpread=SpreadRisk(typicalSpread:0.1,recentRange:2)
assert(abs(4000*0.01/20-2)<1e-9)
assert(LiveRiskCheck.minimumPlannedLoss(quote:goldLike,long:true,minimumSize:0.01,minimumStop:0.1,stopUnit:"POINTS",decimals:2,stopPercent:0.25,spreadRisk:goldSpread)!>0.0125)
assert(LiveRiskCheck.plan(balance:10,available:10,quote:goldLike,long:true,minimumSize:0.01,lotSize:1,leverage:100,minimumStop:0.1,stopUnit:"POINTS",decimals:2,stopPercent:0.25,spreadRisk:goldSpread,requestedExposure:1,sizeIncrement:0.01,marginRate:0.01,maximumSize:10)==nil)
print("Explicit margin opt-in, conservative broker rate, quantity, funding, and full-notional risk tests passed")


// Screenshot regression: $10.80 funding, $36.82 minimum notional, 20x
// configured leverage, $2 margin budget and a 0.25% price stop.
let observedGold=Quote(epic:"GOLD-LIKE-50",bid:3681.9,ask:3682,time:t)
let observedSpread=SpreadRisk(typicalSpread:0.1,recentRange:2)
func observedGoldPlan(_ percent:Double,reserved:Double=0,available:Double=10.80,requested:Double=2)->LiveRiskTicket? {
    LiveRiskCheck.plan(balance:10.80,available:available,quote:observedGold,long:true,minimumSize:0.01,lotSize:1,leverage:20,minimumStop:0.1,stopUnit:"POINTS",decimals:2,stopPercent:0.25,spreadRisk:observedSpread,requestedExposure:requested,sizeIncrement:0.01,reservedRisk:reserved,marginRate:0.05,maximumSize:10,marginRiskPercent:percent)
}
let observedOld=LiveRiskCheck.plannedRiskLimits(balance:10.80,available:10.80,marginMode:true,marginRiskPercent:0.125)!
assert(abs(observedOld.perOrder-0.0135)<1e-9)
let observedNew=LiveRiskCheck.plannedRiskLimits(balance:10.80,available:10.80,marginMode:true,marginRiskPercent:1)!
assert(abs(observedNew.perOrder-0.108)<1e-9 && abs(observedNew.aggregate-0.108)<1e-9)
assert(observedGoldPlan(0.125)==nil)
let observedTicket=observedGoldPlan(1)
assert(observedTicket != nil)
assert(abs(observedTicket!.size-0.01)<1e-9)
assert(abs(observedTicket!.exposure-36.82)<1e-9)
assert(abs(observedTicket!.margin-1.841)<1e-9)
assert(observedTicket!.plannedLoss>0.09 && observedTicket!.plannedLoss<0.108)
assert(observedGoldPlan(1,reserved:0.02)==nil) // aggregate cap, no double risk
assert(observedGoldPlan(1,requested:1)==nil) // broker minimum still enforced
assert(observedGoldPlan(2)==nil) // unapproved risk setting rejected
assert(observedGoldPlan(1,available:0.9)==nil)
let legacyLimits=LiveRiskCheck.plannedRiskLimits(balance:10.80,available:10.80,marginMode:false,marginRiskPercent:1)!
assert(abs(legacyLimits.perOrder-0.0135)<1e-9 && abs(legacyLimits.aggregate-0.027)<1e-9)
let cappedLimits=LiveRiskCheck.plannedRiskLimits(balance:1000,available:1000,marginMode:true,marginRiskPercent:1)!
assert(cappedLimits.perOrder==1 && cappedLimits.aggregate==1)
assert(LiveRiskCheck.plannedRiskLimits(balance:10.8,available:10.8,marginMode:true,marginRiskPercent:Double.nan)==nil)
print("Small-balance Gold fixture, bounded risk presets, strict aggregate and funding regression tests passed")


// Live market-order fills: normal price movement is not an exact-quote match.
let oneTapGold=observedTicket!
assert(oneTapGold.acceptsFill(level:3682.15,stop:oneTapGold.stop,size:0.01,long:true,allowMarketMovement:true))
assert(oneTapGold.acceptsFill(level:3681.85,stop:oneTapGold.stop,size:0.01,long:true,allowMarketMovement:true))
assert(!oneTapGold.acceptsFill(level:3683.5,stop:oneTapGold.stop,size:0.01,long:true,allowMarketMovement:true))
assert(!oneTapGold.acceptsFill(level:3682.15,stop:oneTapGold.stop-0.1,size:0.01,long:true,allowMarketMovement:true))
assert(!oneTapGold.acceptsFill(level:3682.15,stop:oneTapGold.stop,size:0.02,long:true,allowMarketMovement:true))
assert(!oneTapGold.acceptsFill(level:3682.15,stop:oneTapGold.stop,size:0.01,long:true,allowMarketMovement:false))
guard let tightFunding=observedGoldPlan(1,requested:1.841) else {
    fatalError("Exact minimum Gold margin must be feasible despite floating-point rounding")
}
assert(abs(tightFunding.margin-1.841)<1e-9)
assert(observedGoldPlan(1,requested:1.840999)==nil)
assert(!tightFunding.acceptsFill(level:3682.15,stop:tightFunding.stop,size:0.01,long:true,allowMarketMovement:true))
guard let nearFunding=observedGoldPlan(1,requested:1.84103) else {
    fatalError("Gold minimum order must fit the slightly larger margin budget")
}
assert(!nearFunding.acceptsFill(level:3682.15,stop:nearFunding.stop,size:0.01,long:true,allowMarketMovement:true))
guard let tightRisk=observedGoldPlan(1,reserved:0.0158) else {
    fatalError("Gold minimum order must fit the remaining 0.0922 planned loss")
}
assert(!tightRisk.acceptsFill(level:3682.15,stop:tightRisk.stop,size:0.01,long:true,allowMarketMovement:true))
print("Bounded live fill movement, funded/risk limits and strict stop verification tests passed")


// AI review takes exclusive ownership of discretionary profit exits for the
// reviewed live market. Protective exits never depend on an AI answer.
var reviewedTrack=LiveExitTracker(plannedLoss:0.10)
assert(reviewedTrack.exitReason(pnl:0.01)==nil)
assert(reviewedTrack.peak != nil)
assert(reviewedTrack.exitReason(pnl:0.009,aiOwnsProfit:true)==nil)
assert(reviewedTrack.peak==nil)
for pnl in [0.01,0.021,0.019,0.10,0.08,0.001,0.0] {
    assert(reviewedTrack.exitReason(pnl:pnl,aiOwnsProfit:true)==nil)
    assert(reviewedTrack.peak==nil)
}
assert(reviewedTrack.exitReason(pnl:-0.10,aiOwnsProfit:true) == .plannedLoss)
assert(reviewedTrack.exitReason(pnl:0.05,protected:false,aiOwnsProfit:true) == .protectiveStop)
assert(reviewedTrack.exitReason(pnl:-0.05,adverseSignal:true,aiOwnsProfit:true) == .adverseSignal)
assert(reviewedTrack.exitReason(pnl:0.025)==nil) // fresh baseline on stopping AI review
assert(reviewedTrack.exitReason(pnl:0.024) == .profitRatchet)
assert(LiveExitControl.aiControlsProfit(reviewRunning:true,reviewedEpic:"GOLD",positionEpic:"GOLD"))
assert(!LiveExitControl.aiControlsProfit(reviewRunning:true,reviewedEpic:"GOLD",positionEpic:"EURUSD"))
assert(!LiveExitControl.aiControlsProfit(reviewRunning:false,reviewedEpic:"GOLD",positionEpic:"GOLD"))
let reviewEpoch=UUID(), changedEpoch=UUID()
assert(LiveExitControl.allowsLocalSubmission(reason:.profitRatchet,aiOwnsProfit:false,scheduledEpoch:reviewEpoch,currentEpoch:reviewEpoch))
assert(!LiveExitControl.allowsLocalSubmission(reason:.profitRatchet,aiOwnsProfit:true,scheduledEpoch:reviewEpoch,currentEpoch:reviewEpoch))
assert(!LiveExitControl.allowsLocalSubmission(reason:.profitRatchet,aiOwnsProfit:false,scheduledEpoch:reviewEpoch,currentEpoch:changedEpoch))
for reason in [LiveLocalExitReason.protectiveStop,.plannedLoss,.adverseSignal] {
    assert(LiveExitControl.allowsLocalSubmission(reason:reason,aiOwnsProfit:true,scheduledEpoch:reviewEpoch,currentEpoch:changedEpoch))
}
print("AI profit ownership, local fallback, protective exits and queued exit cancellation tests passed")
