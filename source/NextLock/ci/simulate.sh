#!/usr/bin/env bash
# Runs the real engine and settings pages in the iOS Simulator, checks behaviour, takes screenshots.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"; OUT="$1"; WORK="$(mktemp -d)"; ID=com.nextjailbreak.nextlock.simhost; PREF=com.nextsolution.lockglyphtime
mkdir -p "$OUT"; cd "$SRC"
APP="$WORK/SimHost.app"; mkdir -p "$APP" "$WORK/Preferences.framework"
SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"; ARCH="$(uname -m)"
# Link stub for the simulator's own Preferences.framework.
cat > "$WORK/Preferences.framework/Preferences.tbd" <<T
--- !tapi-tbd
tbd-version:     4
targets:         [ $ARCH-ios-simulator ]
install-name:    '/System/Library/PrivateFrameworks/Preferences.framework/Preferences'
exports:
  - targets:         [ $ARCH-ios-simulator ]
    objc-classes:    [ PSListController, PSSpecifier, PSTableCell, PSViewController, PSListItemsController ]
    objc-ivars:      [ PSListController._specifiers ]
...
T
FLAGS=(-target "$ARCH-apple-ios16.0-simulator" -isysroot "$SDK" -fobjc-arc -fblocks -g -DNL_SIM -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unguarded-availability-new -I .)
LIBS=(-framework UIKit -framework Foundation -framework CoreText -framework ImageIO -framework QuartzCore -framework CoreGraphics -framework PhotosUI -framework UniformTypeIdentifiers)
xcrun clang "${FLAGS[@]}" Tweak.m NLConfig.m NLAssets.m NLCanvas.m prefs/*.m tests/SimHost.m -o "$APP/SimHost" "${LIBS[@]}" -F "$WORK" -framework Preferences
cp prefs/Resources/*.png "$APP/"
cat > "$APP/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string><key>CFBundleExecutable</key><string>SimHost</string><key>CFBundleName</key><string>SimHost</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string>
<key>MinimumOSVersion</key><string>16.0</string><key>UILaunchScreen</key><dict/><key>UIDeviceFamily</key><array><integer>1</integer></array></dict></plist>
P
codesign -s - -f "$APP"
xcrun simctl list runtimes available
RUNTIME="$(xcrun simctl list runtimes available -j | python3 -c 'import json,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x["platform"]=="iOS"]; r.sort(key=lambda x:[int(p) for p in x["version"].split(".")]); print(r[0]["identifier"])')"
echo "Runtime: $RUNTIME"
DEV="$(xcrun simctl create NextLock com.apple.CoreSimulator.SimDeviceType.iPhone-14-Pro-Max "$RUNTIME")"
trap 'xcrun simctl shutdown "$DEV" >/dev/null 2>&1 || true; xcrun simctl delete "$DEV" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$DEV"; xcrun simctl bootstatus "$DEV" -b >/dev/null
xcrun simctl ui "$DEV" appearance dark; xcrun simctl install "$DEV" "$APP"
rm -rf /tmp/NextLockPhotos; mkdir -p /tmp/NextLockPhotos/Fonts; cp tests/photo.jpg /tmp/NextLockPhotos/frame1.png; cp tests/sticker.png /tmp/NextLockPhotos/frame2.png
pref() { xcrun simctl spawn "$DEV" defaults write "$PREF" "$@"; }
reset() { xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true; xcrun simctl spawn "$DEV" defaults delete "$PREF" >/dev/null 2>&1 || true; }
shot() { local name="$1" wait="$2"; shift 2
  xcrun simctl launch --console-pty "$DEV" "$ID" "$@" > "$OUT/$name.log" 2>&1 & local p=$!; sleep "$wait"
  if ! kill -0 $p 2>/dev/null; then echo "FAIL: $name exited"; tail -60 "$OUT/$name.log"; cat ~/Library/Logs/DiagnosticReports/SimHost*.ips 2>/dev/null | head -c 7000; exit 1; fi
  xcrun simctl io "$DEV" screenshot --type=jpeg "$OUT/$name.jpg" >/dev/null 2>&1
  xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true; wait $p 2>/dev/null || true
  grep -h SIMHOST "$OUT/$name.log" | sed -E "s/.*SIMHOST/$name:/" || true; }
full() { pref customTimeEnabled -bool YES; pref timeFont "System Rounded"; pref timeFontWeight -int 7; pref customDateEnabled -bool YES; pref dateColor '#FFD9B8FF'; pref customBatteryIconEnabled -bool YES; pref customBatteryPercentEnabled -bool YES; pref iconEnabled -bool YES; pref iconColor '#FFD9B8FF'
  pref photoFrame1Enabled -bool YES; pref photoFrameWidth -int 150; pref photoFrameHeight -int 200; pref photoFrame1OffsetX -int -90; pref photoFrame1OffsetY -int 80; pref photoFrame2Enabled -bool YES; pref photoFrame2Width -int 120; pref photoFrame2Height -int 110; pref photoFrame2OffsetX -int 100; pref photoFrame2OffsetY -int 40; }
reset; shot 01-off 5 -scene lock
pref customTimeEnabled -bool YES; pref customDateEnabled -bool YES; shot 02-original 5 -scene lock
reset; full; shot 03-full 6 -scene lock
shot 04-widgets 6 -scene widgets
reset; pref customTimeEnabled -bool YES; pref timeLayout -int 1; pref timeFont "Didot"; pref timeScale -float 1.5; pref timeMinuteColor '#F2C98FFF'; pref timeOffsetX -int -90; pref customDateEnabled -bool YES; pref dateFormat 'EEE d MMM'; pref dateOffsetX -int -90; pref dateOffsetY -int 340; shot 05-stacked 5 -scene lock
reset; pref customTimeEnabled -bool YES; pref timeFont "System Rounded"; pref timeOutline -int 2; pref timeOutlineWidth -float 3; pref timeShadowEnabled -bool YES; pref timeShadowColor '#9FD3FFFF'; pref timeShadowRadius -int 14; pref timeShadowOpacity -float 1; pref timeShadowOffsetY -int 0; pref timeRotation -int -8; pref customClockShowSeconds -bool YES; shot 06-glow 5 -scene lock
reset; pref customTimeEnabled -bool YES; pref timeFont "Zapfino"; pref timeScale -float 3; pref timeItalic -bool YES; shot 07-huge-script 5 -scene lock
reset; full
shot 10-root 5 -scene root; shot 11-time 5 -scene time; shot 12-time-mid 5 -scene time -scroll 700; shot 13-time-end 5 -scene time -scroll 9000
shot 14-date 5 -scene date; shot 15-photos 5 -scene photos; shot 16-photos-end 5 -scene photos -scroll 9000; shot 17-icon 5 -scene icon; shot 18-battery 5 -scene battery; shot 19-hide 5 -scene hide
shot 20-font 6 -scene font; shot 21-arrange 6 -scene arrange
xcrun simctl ui "$DEV" appearance light; shot 22-root-light 5 -scene root; xcrun simctl ui "$DEV" appearance dark
reset; pref customTimeEnabled -bool YES; pref customDateEnabled -bool YES
xcrun simctl launch --console-pty "$DEV" "$ID" -scene tests > "$OUT/99-tests.log" 2>&1 & P=$!
for i in $(seq 1 90); do grep -qE 'TESTS OK|FAIL' "$OUT/99-tests.log" && break; kill -0 $P 2>/dev/null || break; sleep 1; done
grep -h SIMHOST "$OUT/99-tests.log" | sed -E 's/.*SIMHOST //'
grep -q 'TESTS OK' "$OUT/99-tests.log" || { echo 'FAIL: tests did not finish'; tail -50 "$OUT/99-tests.log"; cat ~/Library/Logs/DiagnosticReports/SimHost*.ips 2>/dev/null | head -c 7000; exit 1; }
xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true

echo "=== The simulator's real SpringBoard ==="
set +e
xcrun clang "${FLAGS[@]}" -DNL_SIM_LOCK -dynamiclib Tweak.m NLConfig.m NLAssets.m NLCanvas.m tests/SpringBoardShim.m -o "$WORK/NextLock.dylib" "${LIBS[@]}" && codesign -s - -f "$WORK/NextLock.dylib"
cp "$WORK/NextLock.dylib" /tmp/NextLockSim.dylib
reset; full; pref photoFrame1Enabled -bool NO
sb() { xcrun simctl spawn "$DEV" launchctl setenv DYLD_INSERT_LIBRARIES /tmp/NextLockSim.dylib; xcrun simctl spawn "$DEV" launchctl stop com.apple.SpringBoard; sleep 25; }
( xcrun simctl spawn "$DEV" log stream --style compact --predicate 'eventMessage CONTAINS "NextLock"' > "$OUT/90-springboard.log" 2>&1 & echo $! > "$WORK/log.pid" )
sb; xcrun simctl io "$DEV" screenshot --type=jpeg "$OUT/90-springboard.jpg"
kill "$(cat "$WORK/log.pid")"; tail -80 "$OUT/90-springboard.log" | cut -c1-400
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | tail -5
cp ~/Library/Logs/DiagnosticReports/SpringBoard*.ips "$OUT/" 2>/dev/null
true
