# NexaPlay Floating Remote 1.0.6

Requires NexaPlay 1.5.23 (47) or later and iOS 16+ jailbreak injection into SpringBoard. Install the matching RootHide or rootless DEB, respring, open NexaPlay > More > Floating Remote Tweak, enable it, reopen the app and connect a TV. No separate pairing is needed.

Tap floating button to open; drag to reposition; long press floating button to dismiss until a new connection or Reset position / show button again in app settings. Swipe down on panel handle to minimize. No lock-screen overlay. If both targets are connected, switch between TV and Cast in panel. Cast-only mode supports media and volume, not TV navigation. The app's existing experimental audio session is opt-in via companion enable/keepalive settings; suspension, lock, or app termination can interrupt connectivity. No private process assertions or remote network listener. On stale/failed status the overlay hides. Endpoint discovery uses LaunchServices container lookup and authenticated localhost IPC; on-device SpringBoard permissions and window visibility must be tested on RootHide.

Version 1.0.1 adds direct loopback TCP, scene-aware overlay, lock manager detection, and a live health indicator in app settings. Health state is diagnostic only; commands remain authenticated.


Version 1.0.6 fixes the 1.0.5 build error by selecting the active scene's key window for the reconnect failure alert. Preserves the Quick Float shortcut and saved-TV reconnect behavior from 1.0.5. Requires a NexaPlay version supporting the authenticated /reconnect route, such as 1.5.25. Device connection testing remains pending.
