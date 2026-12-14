# NexaTrade AI 0.1.0 — first device test
Native SwiftUI iOS 16+, system/light/dark appearance, Capital.com demo REST authentication and historical bid candles, streaming quotes, on-device paper engine, local ledger. No real or demo broker orders are transmitted. The user must enter a Capital.com API key and its custom password in Settings; never commit secrets. Demo authentication endpoint is hardcoded. Select one instrument in Markets, then enable automated paper entries. Initial virtual balance USD 10,000; 1% planned risk, $300 daily realized-loss cap, no leverage, single position. Experimental moving-average strategy, adjustable percentage take-profit and stop-loss (defaults 0.5% / 0.25%); exits use executable-side quotes and can exceed stop loss on gaps. Unit multiplier 1 and USD accounting are simplifications; spread is modeled, fees, financing, FX, depth and broker execution are not. App must be foreground and connected; locking stops stream and disarms entries, reconnect manually. Open positions persist and will only be evaluated when valid tradable quotes arrive again. This is not a cloud service, trained AI, or validated strategy. No automatic real-money mode. GitHub workflow builds unsigned IPA; installation requires appropriate signing or compatible installer. Live account and device testing pending.

## v0.1.1
Paper exit evaluation now runs before the REST entry freshness gate, with explicit closed-market check. Foreground recovery, 30-second stale quote reconnect and optional time exit, off by default. Local paper positions cannot close while app is suspended or no fresh quote is available. Existing ledger retained.

## v0.2.0
Default $5 simulated price P&L target, percentage mode, $2 optional break-even/trailing trigger, 5-minute optional time exit enabled, 30-second cooldown, trend/momentum/volatility/spread filters, diagnostic status, watchlist rotation (one market at a time, max five, only while flat), separate market picker, chart labels and position overlays. Spread modeled; fees, financing, FX and contract multipliers remain excluded. Session recovery uses existing tokens; expiration requires manual login. Paper ledger remains local, no real broker orders.
## v0.2.2
Optional device-only Keychain storage of demo email, API key and API password after successful login. Optional automatic connection on launch; paper entries remain disarmed. Disconnect disables auto-connect, Forget saved account deletes the Keychain record. No credentials stored in UserDefaults or committed. Keychain support requires device testing, particularly with unsigned/TrollStore installation.

## v0.2.4
Paper trading no longer stops new entries when daily realized losses exceed $300; position sizing uses 1% of remaining positive virtual balance without a daily risk-budget deduction. All quote, spread, strategy, cooldown and single-position guards remain. Daily loss reporting remains available. Real-money execution remains absent; real-money mode must have separately validated risk controls before introduction.

## v0.3.0
Experimental on-device logistic classifier trained on completed candle history, with transparent directional score and sample count; no external model API key. Cash-target adaptive sizing limits simulated spread cost to 45% of target, retaining 1% maximum planned risk and all quote/market/capital protections. Recent candle range heuristic may still reject trades; no forced trading. Classic mode available. Foreground-only, no broker orders; not validated for profitability.

## v0.3.1
Adaptive cash sizing in both strategies, optional responsive momentum fallback (enabled by default for paper testing), entry plan preview, and explicit Test BUY/SELL buttons with fresh/tradable quote and risk/spread checks. Manual tests pause automatic entries but retain exits. No forced automatic trades or real broker orders.

## v0.3.2
Default quick-profit mode closes on the first fresh executable quote with at least one cent simulated positive P&L, no fixed maximum profit. Defaults to 15s cooldown and 1 minute optional time exit. Stop-loss and spread/tradability checks remain. Fixed-target mode remains optional. Existing positions retain their original exit settings. Not a validated strategy; small wins may be outweighed by losses and omitted broker costs.

## v0.3.3
Time-based exit defaults OFF, including after updating or relaunching. Optional timer remains available in Bot settings, with a loss warning. Quick profit and protective stop still work, including for existing positions according to their original entry rules. Recovery is not guaranteed and positions can remain open longer. Added regression tests for losing quotes after the prior one-minute deadline, subsequent recovery, and protective stop.

## v0.3.4
Minimum-profit take-profit target explicitly enabled by default. Exact first-touch price computed from $0.01 simulated P&L and units; uses executable bid/ask, actual qualifying quote price, no maximum profit cap. Chart shows TP line, including legacy quick positions. Timer remains off. Stop-loss retained. Fixed USD/percent alternatives retained. Added long/short first-touch regression tests.

## v0.4.0
Smart Profit Lock activates at one cent, raises the high-water P&L and exits on the first adverse quote (not unchanged ticks), with no guaranteed fill. One-tap Start Bot enables the preset without changing trade exposure or stop settings. Separate $100 paper account preserves legacy $10k history. Default $100 notional exposure cap; no leverage, one position, 1% planned risk. Watchlist scanning still rotates and needs user-starred markets. Demo quotes and local paper execution only; not a validated live CFD simulator.

## v0.4.1
Always-on app spread risk: each subscription learns its own recent quote spread (median of up to 120 samples over two minutes); auto entries wait for six quotes. Reject current spread spikes above 1.5x recent median (with tiny relative floor). Require configured stop distance to exceed spread plus twice the larger of current/typical spread, and spread plus 25% recent candle range. Do not widen stop, and maintain exposure/1% planned loss caps. Manual test entries use current spread checks even during warmup. Log opening bid/ask, show indicative spread, required stop, spread cost and executable stop buffer. Non-USD FX conversion, contract sizing and additional fees remain unmodeled; actual gaps may exceed planned risk. Paper only.

## v0.4.2
One-tap preset enables adaptive re-entry cooldown. Market-aware deterministic delay 5–120 seconds based on current spread / recent completed candle range, spread spikes and loss streak. Recomputed on fresh quotes, not an ML-trained timing model. Direction remains independently selected by local ML/classic/responsive signals. Manual cooldown remains optional. All v0.4.1 spread-aware stop guards retained. Paper only.

## v0.4.3
Home header displays virtual equity alongside large signed live position P&L, red for loss and green for profit. Shows remaining simulated USD P&L to TP/lock activation, or the high-water profit once Smart Profit Lock activates. Missing or stale quotes and flat accounts display a neutral placeholder instead of a false zero. No strategy changes.

## v0.4.4
Default balance-based paper preset: 0.25% planned loss budget, 0.05% Smart Profit Lock activation rounded to cents (minimum $0.01), exposure capped at 50% of lesser of current and starting balance plus user cap. $100 paper account default when no prior preference or active legacy position; other ledgers preserved. User may disable preset; existing position activation unchanged. No broker execution, contract/FX/fee model, or guaranteed stop fills. Tests cover scaling and lock activation.

## v0.4.5
Smart scanner discovers a curated set of eight broker search terms, accepts matching broker-returned epics, includes current and starred markets, and ranks up to 12 candidates using fresh tradable REST snapshots, completed candle range, relative spread, estimated spread cost, direction signal and momentum. Rechecks at roughly 45-second intervals after each scan. No entry from ranking itself: selected market must meet the existing streaming, spread-learning, cooldown and risk requirements. No switching while a paper position is open. Start Bot can initiate discovery before selecting an instrument. The ranking is heuristic, not proven profitable; broker quote timing, fees, contracts, availability and iOS foreground limits remain.

## v0.5.0
Two-position paper ledger with backwards-compatible saved history, one position per instrument and coarse asset-group exclusion (not statistical correlation). Combined exposure and risk caps split by configured slots; existing positions retained and reserved. Ranked scanner subscribes multiple markets using a shared WebSocket; secondary bars, spread samples, status and signal caches are independent. Exit and profit lock per epic, combined P&L and individual close controls. No live orders; broker quantity, fees and FX remain unmodeled. Tests added for independent exits, duplicate rejection and shared budgets.

## v0.5.1
Instrument-aware profit activation: cap at account target, estimate attainable P&L from two recent typical candle ranges minus opening spread multiplied by units; round down to cents, reject when below $0.01. Applied to new entries and ranking, not retroactively to open positions. Automatic universe expanded to 11 verified-symbol search terms plus watchlist, max 16 ranked; prioritize low relative spread and adequate movement, penalize excessive relative volatility. No forced timer, leverage, or wider stops. Paper-only simplified accounting. Two-range heuristic is not a time or profit forecast.

## v0.5.2
Smart Profit Lock always arms at the first actual $0.01 executable P&L; legacy restored open smart-lock positions also use this threshold, regardless of persisted minimumProfit. A higher observed profit ratchets the peak; first decline closes at the observed quote. No retroactive peak reconstruction or artificial fill. Instrument-aware feasibility still screens new entries; non-lock quick targets retain their adaptive ceiling. Tests cover old saved $0.05 activation on both BUY and SELL. Paper only.

## v0.5.3
Keep bot run intent in memory across app switching, chart changes and reconnects. Use finite UIApplication background task to checkpoint and continue only while iOS grants runtime; expiration saves the ledger and stops feeds, preserving intent for automatic foreground reconnect. No indefinite iOS background execution, no persisted armed state across fresh launch, no artificial background modes. Manual Pause and Disconnect still stop new entries. Manual position close no longer pauses unrelated entries. Retains first-cent smart lock fix from v0.5.2.

## v0.8.0 — Native bot restored
Restores the verified v0.5.3 (Build 22) native engine baseline, prior to the multi-agent and OpenAI integrations. Restores the original responsive on-device signal model and classic strategy, first-cent Smart Profit Lock, adaptive cooldown, independent positions, and native reconnect/background-grace behavior. Removes all OpenAI networking, agent UI, budget requests, and obsolete gateway source from the current branch. On launch attempts to delete only the former OpenAI key from device Keychain; does not revoke the provider key. Bundle ID and paper ledger storage keys unchanged, preserving compatible balances/trades on in-place upgrades. The $100 preset returns to v0.5.3 risk limits: up to $0.25 combined planned stop-loss, $0.125 per slot at two slots. Actual losses may exceed planned stops; no profitability guarantee. Paper-only; no real order endpoints. The original baseline passed CI; this rollback requires a new build and device validation.

## v0.8.1
Compact scrollable home trade list with per-position close button, independent live four-decimal P&L, BUY/SELL, entry, quote, age, lock state and optional expanded details. Single reconnect button. Default four positions, configurable 1–10, one per instrument and two distinct instruments per asset group. All open feeds retained, scan additional candidates independently; per-slot allocations continue to share the existing total exposure and planned risk budget. Manual close verifies position identity, manual entry no longer pauses the bot. More slots can reduce position size and restrict first-cent target feasibility; not a promise of more entries. Paper only.

## v0.8.2
Selected-market mode is default; Start does not force the scanner. Optional auto scan. Responsive momentum can work during model warm-up. Same-instrument positions independently evaluated by UUID; staggered same-direction additions require five seconds and favorable price movement. No opposite hedging or averaging down. Adaptive size can use up to half the shared exposure/risk budget if needed to meet the first-cent feasibility gate; existing combined limits and spread/stop checks retained. No guaranteed entry or profit. Paper only.

## v0.8.3
Optional simultaneous opposing paper positions on one market, enabled by default. Native directional signals still govern automatic entries. Five-second spacing applies across directions, and same-side additions require favorable movement relative to the last entry of that side. Both directions consume full gross exposure and planned stop-loss capacity; no leverage or risk offset. Displays remaining shared exposure and risk capacity. No guarantee of ten affordable positions or profit. Tests cover mixed sides, independent UUID closure, disabled opposing mode and shared limits. No OpenAI or real orders.

## v0.8.5
Restore native first-cent Smart Profit Lock and exclusively use the original $100 paper ledger. No larger account or risk override in UI. Gross exposure <= $50 and combined planned loss <= $0.25, scaling down if balance declines, never scaling up above initial capital if profitable. Existing $100 history and positions retained; other ledgers are left on device but inaccessible. Opposing same-market entries and independent exits remain, with existing spacing and market/risk filters. No AI, leverage or real orders. Actual paper losses can exceed stop estimates on price gaps. Requires CI and device validation.

## v1.0.0
Demo/Live environment picker with separate device-only Keychain credentials and official Capital.com REST hosts. Fresh launch defaults Demo; saved accounts reconnect when selected. Switch requires no open paper positions; demo bot disarms. Live is read-only: session authentication, matching current-account balance/available/P&L, open positions snapshot, quotes/history and broker dealing rules. No broker order calls; local bot and paper exits explicitly blocked in Live. Fixed $100 demo history unchanged. Completed-candle RSI14 (Wilder), EMA9/21/50, MACD12/26/9, ATR14 and Bollinger20/2; informational only, not changed entry strategy. Requires live account authentication and device tests; no credential access in development.
