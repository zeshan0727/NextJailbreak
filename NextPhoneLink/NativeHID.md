# Native Bluetooth control — Windows 0.7.0

This is a distinct HOGP accessory backend using the native Windows GATT server. No iOS private event injection, developer signing, driver, firewall exception or new DEB. USB video is unchanged. Existing RootHide control is optional legacy mode. The PC adapter must support LE peripheral mode and policy must permit Bluetooth; HID service creation, pairing and iOS host recognition are not guaranteed. Only explicit bonded subscribers may be selected; reports are addressed to that peer, with authenticated encrypted GATT access. Authorization lasts five minutes and is never automatically restored. Unlock and observe your own iPhone before enabling input; do not use on lock screen or password fields. This native accessory mode cannot independently know the lock state. Use Stop or close to disarm.

## Test
1. Start live USB mirroring, right click phone window, choose Native Bluetooth mouse / keyboard. Start accessory.
2. On unlocked iPhone enable AssistiveTouch, then Devices > Bluetooth Devices. Pair Windows; approve both sides. Refresh paired HID devices, select your iPhone and authorize.
3. Move on the test pad, confirm the on-device pointer visibly moves. Click a normal app, test hold and drag, scroll, type a short ASCII string into Notes. Native HID uses relative motion (trackpad), not exact pixel-coordinate taps. In mirror window, hover moves pointer, click acts at the actual iPhone pointer, drag and wheel send mouse reports. Keep the panel open.
4. Stop input and verify no further movement. Close the panel to stop advertising. If Bluetooth pairing or reports fail, record the specific error; do not claim functionality from service creation or notification success.

## Verification status
Source implementation only until Windows CI and physical tests pass. The BLE stack may reject service creation, authenticated pairing or report subscriptions; iOS may not classify the PC as a HID accessory. No Windows adapter or physical iPhone is available in CI. No assumption of automatic reconnect, absolute cursor alignment, or native touchscreen gestures.
