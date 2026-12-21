# Next Notify

Notify Island 1.0.21, Notify Glow 1.0.11 and the Glow runtime 1.0.8 merged into one RootHide package, `com.nextsolution.nextnotify`.

| File | What it is |
| --- | --- |
| `Island.xm` | Notification card, replies, privacy, banner replacement. Owns the only `NCNotificationShortLookViewController` hook. |
| `Glow.xm` | Glow effects, and the card-following glow. |
| `FloatingEngine.inc` | Floating app icons and MedTrack pills (runtime 1.0.8, unchanged). |
| `NNBridge.h` | The only calls between the two engines. |
| `NNGeometry.h` | Card outline, shared by the engine and the Settings preview. |
| `prefs/` | One settings bundle: `NNPages.m` (hub, Island, Glow, Floating), `NGController.m` (plist pages from Notify Glow). |
| `tests/` | Simulator host that runs the real engine and settings code. |

Settings keep the original domain `com.nextsolution.unlockvibrate` and every original key, so saved settings and photos carry over. The one new key is `NextNotifyGlowFollowsCard` (default on).

`com.nextsolution.nextaura.runtime.preferences` is not part of this package: other NextAura tweaks depend on it and Next Notify does not use it.

Build: `make package FINALPACKAGE=1` with the RootHide Theos fork and the iOS 16.5 SDK. CI does this in `.github/workflows/next-notify.yml`.
