# Next Phone Control 0.1.2 — hardware test
Requires Windows 0.5.5 and iOS 16 developer disk image mounted. Same saved 5-digit PIN. Activate on unlocked iPhone. Pair and verify the first USB screenshot before launching an app. Click Open selected app after a frame is visible, or open the app manually on iPhone. LaunchServices call runs separately from SpringBoard main queue. Screen geometry is included in handshake; no post-launch size request. Main queue consent checks are bounded; stop or lock still ends authorization. Portrait snapshots, experimental mouse and ASCII input. No screenshot files or Apple credentials. Five-minute session; three wrong PIN attempts close activation; long-press idle control button to reset. Device verification pending.

Windows 0.5.6 uses the owner's Go-iOS at Documents/NextPhoneTools/ios.exe for capture. It checks mounted images and attempts a local iOS 16.0 image mount when firmware can be verified. Go-iOS writes each frame to a temporary file, removed after reading. DEB 0.1.2 is unchanged.


0.1.3: updated touch event masks, pressure, and coordinates; experimental hardware testing needed. Windows 0.5.7 uses a bundled persistent USB Instruments helper. No screen file writes or network server. Go-iOS in Documents remains required for mounted-image preparation. The existing PIN and 5-minute authorization remain.


Windows 0.5.8 retains DEB 0.1.3. Screen capture no longer holds the input queue; one active and one pending input maximum. Pending input expires after 850ms; only explicit device busy rejections can be retried briefly. Unknown execution results are not retried. No new DEB required.


0.1.4: separate digitizer hand and finger transition masks, zero tip pressure and optional contact radius. While connected, the visible TEST button counts UIKit touch-up events. Without touching the real phone, click TEST 0 in the Windows mirror: an increment to TEST 1 confirms delivery to this on-device target. An accepted request alone does not establish actual delivery. No sender ID impersonation, no new privileges, and no change to local PIN activation or session expiry. General app interaction must be independently verified. Compatible with Windows 0.5.7 and 0.5.8.


0.1.5: experimental separately registered single-contact virtual HID touchscreen replaces anonymous digitizer event dispatch; report errors returned explicitly; registration and actual UIKit delivery require device verification. No additional entitlements or sender impersonation. USB session still requires local activation and expires on lock or after five minutes. Windows 0.6.6 supported. If registration is rejected, the agent fails closed.


0.1.6: retain virtual digitizer when registration succeeds; on rejection, try a run-loop-scheduled existing event client with corrected hand/finger range, pressure and transition masks. No sender spoofing, added privileges, or lock bypass. Ping reports the selected backend and original registration error. A successful dispatch is not proof of actual touch delivery: click the visible TEST button from Windows without touching the phone, and confirm the counter changes. Physical-device testing pending. Existing USB session, PIN, lock expiry and mirror builds unchanged.


0.1.7: align the scheduled-client contact geometry with the earlier NextAgent implementation, omitting its fixed sender identifier. Require a real UIKit TEST button callback during a requested test gesture before accepting general touch or keyboard input. The button displays TEST OK only after that callback. Do not physically press TEST during the Windows-driven test. This is an experimental delivery check, not proof that every app will accept touch. USB activation, saved PIN, lock and expiry guards remain. No new privileges, no additional app dependency, no Windows change. Hardware verification pending.
