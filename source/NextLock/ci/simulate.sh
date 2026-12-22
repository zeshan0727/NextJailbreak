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
FLAGS=(-target "$ARCH-apple-ios16.0-simulator" -isysroot "$SDK" -fobjc-arc -fblocks -g -O2 -DNL_SIM -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unguarded-availability-new -I .)
LIBS=(-framework UIKit -framework Foundation -framework CoreText -framework ImageIO -framework QuartzCore -framework CoreGraphics -framework PhotosUI -framework UniformTypeIdentifiers)
xcrun clang "${FLAGS[@]}" Tweak.m NLConfig.m NLAssets.m NLCanvas.m NLLookArt.m NLLook.c prefs/*.m tests/SimHost.m -o "$APP/SimHost" "${LIBS[@]}" -F "$WORK" -framework Preferences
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
full; shot 00-warm-up 30 -scene lock
reset; pref customTimeEnabled -bool YES; pref timeFont "Zapfino"; pref timeScale -float 3; pref timeItalic -bool YES; shot 07-huge-script 9 -scene lock
reset; full
pref photoFrame1Rotation -int -9; pref photoFrame1Border -int 9; pref photoFrame1OffsetX -int -95; pref photoFrame2Rotation -int 14; pref photoFrame2Border -int 6; pref photoFrame2BorderColor '#FFCF6BFF'; pref photoFrame2OffsetX -int 95; pref photoFrame2OffsetY -int 90
shot 08-tilt 9 -scene lock; shot 15-photos 5 -scene photos; shot 16-photos-mid 5 -scene photos -scroll 520; shot 21-arrange 5 -scene arrange
reset; pref customTimeEnabled -bool YES
shot 30-styles 9 -scene looks; shot 31-styles 9 -scene looks -scroll 590; shot 32-styles 9 -scene looks -scroll 1180
look() { reset; pref customTimeEnabled -bool YES; pref customDateEnabled -bool YES; pref timeLook -int "$1"; pref timeFont "$2"; pref timeFontWeight -int "$3"; pref timeScale -float 1.25; pref dateFont "$2"; pref dateFontWeight -int 6; }
look 5 "System Rounded" 7; shot 40-balloon 9 -scene lock; shot 41-time-page 9 -scene time; shot 42-arrange 9 -scene arrange
look 10 "System Serif / New York" 8; pref dateLook -int 10; shot 43-gold 9 -scene lock
look 1 "Avenir Next" 8; pref timeLayout -int 1; pref timeScale -float 1.6; shot 44-block-stacked 9 -scene lock
look 9 "System Rounded" 7; pref timeScale -float 4; shot 45-chrome-huge 9 -scene lock
reset; pref customTimeEnabled -bool YES; pref customDateEnabled -bool YES
xcrun simctl launch --console-pty "$DEV" "$ID" -scene tests > "$OUT/99-tests.log" 2>&1 & P=$!
for i in $(seq 1 90); do grep -qE 'TESTS OK|FAIL' "$OUT/99-tests.log" && break; kill -0 $P 2>/dev/null || break; sleep 1; done
grep -h SIMHOST "$OUT/99-tests.log" | sed -E 's/.*SIMHOST //'
grep -q 'TESTS OK' "$OUT/99-tests.log" || { echo 'FAIL: tests did not finish'; tail -50 "$OUT/99-tests.log"; cat ~/Library/Logs/DiagnosticReports/SimHost*.ips 2>/dev/null | head -c 7000; exit 1; }
xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true

reset; echo "=== Sliders ==="
xcrun simctl launch --console-pty "$DEV" "$ID" -scene sliders > "$OUT/98-sliders.log" 2>&1 & P=$!
for i in $(seq 1 420); do grep -qE 'TESTS OK|every slider' "$OUT/98-sliders.log" && break; kill -0 $P 2>/dev/null || break; sleep 1; done
grep -h SIMHOST "$OUT/98-sliders.log" | sed -E 's/.*SIMHOST //'; SLIDERS=0; grep -q 'TESTS OK' "$OUT/98-sliders.log" && SLIDERS=1
[ $SLIDERS = 1 ] || { tail -15 "$OUT/98-sliders.log"; cat ~/Library/Logs/DiagnosticReports/SimHost*.ips 2>/dev/null | head -c 5000 || true; }
xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true
[ $SLIDERS = 1 ] || { echo "FAIL: sliders"; exit 1; }
