#!/usr/bin/env bash
# The real engine and Settings page in the iOS Simulator: behaviour checks, then pictures.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"; OUT="$1"; WORK="$(mktemp -d)"; ID=com.nextjailbreak.nextalerts.simhost; PREF=com.nextsolution.nextalerts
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
xcrun clang -target "$ARCH-apple-ios16.0-simulator" -isysroot "$SDK" -fobjc-arc -fblocks -g -O1 -DNAL_SIM -Wno-deprecated-declarations -Wno-nullability-completeness -I . Tweak.m NAL*.m NALPile.c prefs/NAPrefs.m tests/SimHost.m -o "$APP/SimHost" -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -F "$WORK" -framework Preferences
cp prefs/Resources/*.png prefs/Resources/catalog.json "$APP/"
cat > "$APP/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string><key>CFBundleExecutable</key><string>SimHost</string><key>CFBundleName</key><string>SimHost</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string>
<key>MinimumOSVersion</key><string>16.0</string><key>UILaunchScreen</key><dict/><key>UIDeviceFamily</key><array><integer>1</integer></array></dict></plist>
P
codesign -s - -f "$APP"
RUNTIME="$(xcrun simctl list runtimes available -j | python3 -c 'import json,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x["platform"]=="iOS"]; r.sort(key=lambda x:[int(p) for p in x["version"].split(".")]); print(r[0]["identifier"])')"; echo "Runtime: $RUNTIME"
DEV="$(xcrun simctl create NextAlerts com.apple.CoreSimulator.SimDeviceType.iPhone-14-Pro-Max "$RUNTIME")"
trap 'xcrun simctl shutdown "$DEV" >/dev/null 2>&1 || true; xcrun simctl delete "$DEV" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$DEV"; xcrun simctl bootstatus "$DEV" -b >/dev/null; xcrun simctl ui "$DEV" appearance dark; xcrun simctl install "$DEV" "$APP"
crash() { cat ~/Library/Logs/DiagnosticReports/SimHost*.ips 2>/dev/null | head -c 7000 || true; }
xcrun simctl launch --console-pty "$DEV" "$ID" -scene tests > "$OUT/tests.log" 2>&1 & P=$!
for i in $(seq 1 200); do grep -qE 'TESTS (OK|FAILED)' "$OUT/tests.log" && break; kill -0 $P 2>/dev/null || break; sleep 1; done
grep -h SIMHOST "$OUT/tests.log" | sed -E 's/.*SIMHOST //' || true
OK=1; grep -q 'TESTS OK' "$OUT/tests.log" || { OK=0; tail -30 "$OUT/tests.log"; crash; }
xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true
shot() { local name="$1"; shift; xcrun simctl launch --console-pty "$DEV" "$ID" "$@" > "$OUT/$name.log" 2>&1 & local p=$!
  for i in $(seq 1 40); do grep -qE 'up: |SETTINGS' "$OUT/$name.log" && break; sleep 0.5; done; sleep "${WAIT:-5}"
  if ! kill -0 $p 2>/dev/null; then echo "FAIL: $name exited"; tail -20 "$OUT/$name.log"; crash; OK=0; return 0; fi
  xcrun simctl io "$DEV" screenshot --type=jpeg "$OUT/$name.jpg" >/dev/null 2>&1; xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true; wait $p 2>/dev/null || true; }
xcrun simctl spawn "$DEV" defaults delete "$PREF" >/dev/null 2>&1 || true
xcrun simctl status_bar "$DEV" override --time 9:41 --batteryState discharging --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3 --dataNetwork wifi || true
sudo -n systemsetup -setusingnetworktime off >/dev/null 2>&1 || true; early() { sudo -n date "$(date +%m%d)0941" >/dev/null 2>&1 || true; }   # so the times on the notifications fit the clock
n=0; for s in tiles dayline sentence pebbles fan bullet; do early; shot $s -scene $n; n=$((n+1)); done
early; shot full -scene 5 -full; early; WAIT=12 shot reply -scene 5 -reply; early; shot off -scene 5 -off; early; shot locked -scene 0 -locked; shot settings -scene settings; WAIT=9 shot catalog -scene settings -catalog
sudo -n systemsetup -setusingnetworktime on >/dev/null 2>&1 || true
ls ~/Library/Logs/DiagnosticReports/ 2>/dev/null | grep SimHost && { OK=0; echo "FAIL: crash report"; crash; }
[ $OK = 1 ]
