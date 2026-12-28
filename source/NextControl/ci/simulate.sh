#!/usr/bin/env bash
# The real drawing code and Settings page in the iOS Simulator, for pictures.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"; OUT="$1"; WORK="$(mktemp -d)"; ID=com.nextjailbreak.nextcontrol.simhost; PREF=com.nextsolution.nextcontrol
mkdir -p "$OUT"; cd "$SRC"; APP="$WORK/SimHost.app"; mkdir -p "$APP" "$WORK/Preferences.framework"
SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"; ARCH="$(uname -m)"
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
xcrun clang -target "$ARCH-apple-ios16.0-simulator" -isysroot "$SDK" -fobjc-arc -fblocks -g -O1 -DNC_SIM -Wno-deprecated-declarations -Wno-nullability-completeness -I . NCSystem.m NCKit.m NCFaces.m NCFaces2.m prefs/NCPrefs.m tests/SimHost.m -o "$APP/SimHost" -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -framework AVFoundation -framework CoreLocation -framework CFNetwork -F "$WORK" -framework Preferences
cp prefs/Resources/*.png "$APP/"
cat > "$APP/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string><key>CFBundleExecutable</key><string>SimHost</string><key>CFBundleName</key><string>SimHost</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string>
<key>MinimumOSVersion</key><string>16.0</string><key>UILaunchScreen</key><dict/><key>UIDeviceFamily</key><array><integer>1</integer></array></dict></plist>
P
codesign -s - -f "$APP"
RUNTIME="$(xcrun simctl list runtimes available -j | python3 -c 'import json,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x["platform"]=="iOS"]; r.sort(key=lambda x:[int(p) for p in x["version"].split(".")]); print(r[0]["identifier"])')"; echo "Runtime: $RUNTIME"
DEV="$(xcrun simctl create NextControl com.apple.CoreSimulator.SimDeviceType.iPhone-14-Pro-Max "$RUNTIME")"
trap 'xcrun simctl shutdown "$DEV" >/dev/null 2>&1 || true; xcrun simctl delete "$DEV" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$DEV"; xcrun simctl bootstatus "$DEV" -b >/dev/null; xcrun simctl ui "$DEV" appearance dark; xcrun simctl install "$DEV" "$APP"
for s in 0 0e 1e 2e 3e settings; do
  xcrun simctl launch --console-pty "$DEV" "$ID" -scene $s > "$OUT/$s.log" 2>&1 & p=$!; sleep "${WAIT:-7}"
  kill -0 $p 2>/dev/null || { echo "FAIL: $s exited"; tail -20 "$OUT/$s.log"; cat ~/Library/Logs/DiagnosticReports/SimHost*.ips 2>/dev/null | head -c 6000; }
  xcrun simctl io "$DEV" screenshot --type=jpeg "$OUT/$s.jpg" >/dev/null 2>&1; xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true; wait $p 2>/dev/null || true
done
grep -h SIMHOST "$OUT"/*.log || true
