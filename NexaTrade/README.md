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

## v0.6.0
Cooperating on-device decision roles for every candidate and open position: local model/MA/live momentum agreement, spread-safe adaptive stop (never exceeds configured percentage), projected reward/stop >=1.5 based on two typical candle ranges, spread-cost gate, first-cent ratchet and independently tracked adverse-midpoint exit. New smart-lock positions have at most $0.02 planned loss per slot (shared account limit still applies). No forced time exit; no guarantee of actual loss/return; quiet or unsuitable markets may yield no trades. No cloud service connected. Existing positions retain original stops. Paper-only.

## v0.7.0
Optional OpenAI cloud review via private HTTPS gateway (source in agent_gateway). Off by default. Six instruments per call, fresh matching BUY/SELL required for automatic entry when enabled; local exit rules continue regardless. Cloud HOLD/CLOSE advisory. Gateway token/session configuration in memory; no OpenAI secret in IPA. Server reserves estimated usage before requests, defaults to $0/day, max 12 calls/day, no tools. Deploy and configure separately; no actual provider connection verified. Paper only.

## v0.7.1
OpenAI is primary decision-maker in cloud mode: BUY/SELL/WAIT/HOLD/CLOSE. Local directional model cannot veto the direction, but risk plan remains mandatory. Fresh commands expire after 30 seconds; position identity bound and one-shot entries. HOLD can allow a pullback above max(one cent, half the peak); hard stop and stale-cloud fallback remain. Existing 12/day and zero default spending controls retained. Paper only; gateway deployment required.

## v0.7.2 Direct Agents API (personal paper testing)
Saved NEXT TRADE agent ID prefilled. No gateway or PC required. Enter dedicated project API key, Connect & Test retrieves the saved agent metadata and verifies GPT-6 Luna, stores key in device-only Keychain; this metadata check does not test paid inference. Choose daily allowance 0/3/6/12 cents and enable cloud. Each review creates one no-sandbox streamed Agents API session with saved ID and overrides disabling tools/subagents, low reasoning, strict JSON and 1-cent session spend limit. Reserve one cent per attempt persistently by UTC day before sending, max 12/day and 60s interval; provider final charges can exceed limits. No real trading. Mobile key storage is not production-grade; use restricted dedicated project key. Commands remain time/position bound. Live authentication/inference requires user key and has not been tested.

## v0.7.3
Fix Agents API session format: JSON schema format takes type and schema only, not Responses API name/strict fields. Show bounded server error detail (redact the entered key); pause automatic requests on HTTP 400/401/403/404/422/429 until successful Connect & Test. Keep conservative local reservations, including rejected attempts. No live credentials used in development; verify on device.

## v0.7.4
Replace fragile SSE line parsing with documented non-streaming session creation and read-only root-turn polling followed by completed turn items retrieval. No repeat POST on failure, session ID displayed immediately, structured final answer parser tests, explicit deadline and turn/output errors. Requests pause after failures until successful Connect & Test. Existing daily reservations, agent ID, JSON schema and native protections unchanged. Requires live device validation.

## v0.7.5
Cloud scan streams up to six markets, including multiple candidates within an asset group while preserving existing two-position execution/concentration rules. Waits for initial scan and subscription warm-up, includes open positions first, checks candidate freshness/tradability/spread/cooldown and both sides' native risk feasibility before spending. If only one is executable, only one is reviewed; no fabricated quotes. Automatic calls require meaningful change in market or position fingerprint; manual review can explicitly recheck. Same saved agent and request caps. Token-based Luna standard price estimate from completed/failed turn usage persisted by session and UTC day, alongside unchanged conservative one-cent reservations and unknown-usage count. Cache-write fees and provider billing adjustments excluded; historical attempts may be unknown. No actual billing reconciliation or live trading. Tests cover pricing and change thresholds.
