# Next Log Collector 0.1.1 — RootHide test build

One DEB installs a native Apps/Tweaks/Saved application and a SpringBoard overlay. Select only applications and tweaks you are authorized to debug. Capture is opt-in and local. The app discovers app executable paths via LaunchServices and injected dylibs via RootHide directories. The overlay reads unified-log messages matching the selected executable or dylib name and never persists unrelated entries. No private-data decoding, remote service, or global application injection.

Install in Sileo, respring, launch Next Logs, select a target, confirm, then leave the app and reproduce the issue. Drag the panel header; drag the lower-right handle to resize. Stop saves a timestamped log. Open Saved, refresh, tap a file, and use Share. Swipe to delete. Stop from the app is also available. Sessions stop after 15 minutes or 10 MiB. A respring may interrupt a capture; partial logs remain on disk. The private logging SPI and overlay visibility require validation on the target iOS 16.0 RootHide device. A silent target cannot produce diagnostics; tweak logs emitted through a shared framework may not be attributed to its dylib. No stdout/stderr interception or crash-report symbolication in this first build.

Build: RootHide Theos, iOS SDK, make package FINALPACKAGE=1. The isolated branch's Actions workflow produces a test DEB; no live Sileo repository changes.

0.1.1: dedicated signed child process owns the unified-log stream; SpringBoard only hosts the panel and consumes selected-target records. Errors remain visible until Stop. The helper has a parent-lifetime watchdog. The application list excludes known hidden apps and extensions. No private-data unredaction.

0.1.2: export uses UIDocumentPicker and explicit local-only clipboard instead of UIActivityViewController after an AirDrop icon rendering crash. Capture engine unchanged.

0.1.3: tweak-only matching uses normalized sender image names, installed Mach-O UUIDs, and exact namespace/category tokens. Tweak sessions request info/debug and fall back to standard flags if rejected. Optional explicit host context uses injection-filter executable/bundle hints (or SpringBoard/Preferences choices when unknown), and labels those entries HOST_CONTEXT, not proof of tweak attribution. No global logging settings are changed; silent code still needs developer instrumentation. App stream flags and export flow remain unchanged.

## 0.1.4 — Package-focused diagnostics

The Tweaks tab groups dylibs using installed dpkg file ownership; if metadata is unavailable or ambiguous, the component remains a separate row. Hosts are inferred from injection filters, not guaranteed runtime observations. Runtime and Preferences component counts are shown. Focused host context keeps package references and a limited stream of UI errors/faults, suppresses repetitive context and common sensitive authentication messages; it is not a complete privacy scrubber. TWEAK_IMAGE, TWEAK_UUID, TWEAK_TAG, TWEAK_REFERENCE and HOST_CONTEXT identify evidence strength. The session summary reports saved counts and the latest periodic worker statistics. UNKNOWN severity means the private event API did not expose a recognized log type. Review before sharing. Existing logs are not rewritten.

For owned tweaks, copy Instrumentation/NLCTrace.h into the tweak source and create an os_log channel with its exact dpkg package ID and a category such as layout. Use NLC_TRACE_STATE(channel, "brightness.expanded", 1) or NLC_TRACE_ERROR(channel, "layout.failed", code). Do not log user content. Existing tweaks must be rebuilt with these calls to produce new internal diagnostic events. This release does not modify any other installed tweak.
