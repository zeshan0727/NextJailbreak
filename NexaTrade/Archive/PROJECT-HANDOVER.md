# NexaTrade AI — paused project handover

**Status:** Development paused at owner request, 17 December 2026 (Qatar time).
**Final app:** 1.1.7, Build 53 (iOS 16+, unsigned IPA, bundle uk.zeshanbarvi.nexatrade).
**Final app source commit:** 5ee0ced70acc386c5ba6a43c628e4e8b5ce1667f
**Original development branch:** `agent/nexatrade-ai-v0.1`.
**Archive branch:** `archive/nexatrade-ai-v1.1.7-build53`.

## Owner's reason for pausing

Live trade submission worked in the user's device testing; two trades reportedly closed automatically at USD 0.01 profit while AI suggested HOLD. The owner considered the small profit not worth the waiting and risk, and chose to close/pause this project for now. Build 53 addresses the conflict between the local one-cent profit lock and active AI review. Its live behavior was not subsequently confirmed on-device; the project is not a validated profitable trading strategy.

## Preserved features and test state

- SwiftUI source, project settings, assets, README/version history, engine tests, and GitHub Actions build workflow are preserved at the final source commit.
- Capital.com demo/live connection, explicit single-tap user-directed entry, market screening, broker minimum-size/margin checks, read-only leverage, strict USD 100 funded-capital ceiling, two-position limit and bounded planned-loss presets are retained.
- Build 53: reviewed live market's AI chart review controls profit exits, with local one-cent profit lock paused during review; verified CLOSE NOW attempts immediate automatic exit, HOLD does not trigger a discretionary local profit exit, and CLOSE_AT remains advisory. Local stop/loss protection remains independent. Stopping review restores the local lock; other markets retain their own local management.
- GitHub Actions run [50001459154](https://github.com/zeshan0727/NextJailbreak/actions/runs/50001459154): engine regression tests, project generation, iOS compile, unsigned IPA packaging and artifact upload all passed. Real-money execution and AI exit behavior are not certified or guaranteed.
- Final release binary in this directory: `NexaTrade-AI-1.1.7-unsigned.ipa` (750801 bytes).
- SHA-256 of IPA: `d4fe76095aa7795ceb7731995a46b4deb7fe30fb660c16d2a3b8e74fa5758c4f`.
- Original Actions artifact ID: 17091047961; original ZIP SHA-256: `285ce8953628696200d352d1cdd64f8dd032ad50e9156eb1da74b9f0f149f9bc`. The IPA is preserved independently of the temporary Actions artifact.
- No new live orders, account changes, or scheduled trading actions were performed as part of archiving. API keys, credentials and broker/private on-device trade history are deliberately not copied to GitHub.

## Resuming later

Resume from final source commit or archive branch; use the existing workflow on the development branch if a new build is desired. Before resuming live tests, review execution reliability, spread, fees and costs, risk exposure, position reconciliation, and economic viability of the strategy. This is an unsigned test build, not an App Store release. This archive is a checkpoint, not a deployment or activation of trading.
