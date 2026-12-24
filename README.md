# Encore Lite RootHide Fix

Unofficial companion for [Encore Lite](https://github.com/px86-dev/Encore-Lite) on RootHide.

1. `encore-rhfix` puts `_TrollStoreLite` next to apps Encore Lite converted, which RootHide needs before it trusts a re-signed app.
2. `EncoreRHFix.dylib` replaces `vm_remap` in Encore's library, inside converted apps only: from the A12 on, iOS keeps executable
   pages in place and only `vm_protect` with `VM_PROT_COPY` may replace one.

The DEB in `deb/` holds the arm64 build, which is what every converted app runs as.
3. On iOS 16.0 (20A362, iPhone 14 Pro Max) it also mends Regex: an empty quoted literal stops the app there
   (fixed by Apple in fc36828 of swift-experimental-string-processing).

`encore-rhfix report` prints what converted apps found missing at their last launch.
4. On iOS 16.0 it supplies what Encore expects of the system and only 16.1 or later has (`standins/`): ActivityKit, whose Live Activities
   stay off, `fontDesign`, and `_PlatformViewRepresentableLayoutOptions`. Built with Swift 5.8 and the iOS 16.5 SDK. Only imports
   that are NULL are filled.

`encore-rhfix report` now saves to `/var/mobile/Documents/encore-report.txt`, with Swift's own error messages.
