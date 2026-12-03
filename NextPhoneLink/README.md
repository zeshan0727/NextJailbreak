# Next Phone Link 0.1.0
Native iOS 16+ SwiftUI and Windows .NET 8 WPF LAN synchronization test. Use the dedicated Actions workflow to build the unsigned IPA and Windows x64 EXE. Pair only on a trusted private network.


## iOS 0.6.0 redesign
Home, Files and Settings tabs; existing USB/Wi-Fi/Bluetooth transport and Keychain pairing retained. Photo picker and document scanner, shared notes, search, transfer progress, and local exported-file actions. Local deletion leaves completed transfer metadata and internal payload; it does not delete the Windows copy. Notification forwarding is Windows ANCS; no RootHide remote-control package required. Screen mirroring/control development discontinued. This release does not update Windows. Background file sync still depends on iOS lifecycle restrictions. UI/hardware validation pending.


Windows 0.6.0 + iOS 0.6.1: USB starts by default, Wi-Fi is opt-in in Settings. View-only USB mirror with manual clipboard copy (no remote input). The trusted Apple USB service and developer disk image are required. Notification filters, selected-device reconnect, and linked-file deletion sync. Deletion is explicit or opt-in for a live folder; the original internal recovery payload is retained. Updated iOS required to apply Windows deletion records. No automatic iPhone-to-Windows deletion. Native PDF preview is not included; open with default app. Hardware validation pending.


Windows 0.6.1: larger phone-shaped mirror canvas, separate maximized preview, actual-pixel zoom, full-resolution clipboard capture, background screenshot decoding and latest-frame rendering. The measured capture FPS/latency is shown; Instruments screenshot service is not a video encoder and real hardware speed remains to be tested. Existing iOS 0.6.1 is unchanged.

Windows 0.6.2 replaces the embedded screen mirror with one standalone transparent phone-shaped window. Open from the dashboard; minimize and close controls, drag to move, scroll or +/- to resize, Ctrl+C or copy button for native screenshot. Closing stops capture; minimizing does not. Existing iOS 0.6.1 compatible.


## Experimental Live USB (Windows 0.6.3 + iOS 0.6.2)
ReplayKit user-started screen broadcast delivers encrypted JPEG frames at up to 20 samples/s (not a measured FPS guarantee) at 900px short edge. No audio, no remote input, no Windows listener or driver changes. Uses shared App Group and short-lived, single-use preparation; HMAC mutual authentication and AES-GCM per-frame sequence binding. Close Windows mirror to end the broadcast, or stop in iOS Control Center. Screenshot mode retained for exact native-resolution clipboard and older iOS builds. App Group/extension registration with TrollStore, actual USB reachability, memory and throughput require physical-device testing. No H.264 decoder in this first test.
