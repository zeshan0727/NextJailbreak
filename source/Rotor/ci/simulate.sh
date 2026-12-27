#!/usr/bin/env bash
# Runs the real screens in the iOS Simulator, checks behaviour and saves a picture of every scene.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"; OUT="$1"; WORK="$(mktemp -d)"; ID=com.nextsolution.rotor.simhost; mkdir -p "$OUT"; cd "$SRC"
APP="$WORK/SimHost.app"; mkdir -p "$APP"; SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"; ARCH="$(uname -m)"
FLAGS=(-target "$ARCH-apple-ios16.0-simulator" -isysroot "$SDK" -fobjc-arc -fblocks -g -DRT_SIM -Wno-deprecated-declarations -Wno-nullability-completeness)
xcrun clang "${FLAGS[@]}" RTTheme.m RTGlass.m RTData.m RTSystem.m RTViews.m RTDial.m RTShelves.m RTBoards.m RTHeads.m RTTop.m RTStock.m RTMenu.m RTHome.m prefs/RTSettings.m tests/SimHost.m -o "$APP/SimHost" -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -framework AVFoundation -framework EventKit -framework CoreTelephony -framework Network -framework LocalAuthentication -framework MediaPlayer -lsqlite3
python3 - "$APP/Info.plist" "$ID" <<'P'
import plistlib, sys
plistlib.dump(dict(CFBundleIdentifier=sys.argv[2], CFBundleExecutable="SimHost", CFBundleName="SimHost", CFBundlePackageType="APPL", CFBundleVersion="1", CFBundleShortVersionString="1", MinimumOSVersion="16.0", UILaunchScreen={}, UIDeviceFamily=[1], NSFaceIDUsageDescription="Test"), open(sys.argv[1], "wb"))
P
codesign -s - -f "$APP"; defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false || true
RUNTIME="$(xcrun simctl list runtimes available -j | python3 -c 'import json,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x["platform"]=="iOS"]; r.sort(key=lambda x:[int(p) for p in x["version"].split(".")]); print(r[0]["identifier"])')"; echo "Runtime: $RUNTIME"
for TYPE in iPhone-14-Pro-Max iPhone-SE-3rd-generation; do
if [[ $TYPE == iPhone-SE* && -s ci/scenes.txt ]] && ! grep -q small ci/scenes.txt; then continue; fi
DEV="$(xcrun simctl create Rotor com.apple.CoreSimulator.SimDeviceType.$TYPE "$RUNTIME")"; trap 'xcrun simctl shutdown "$DEV" >/dev/null 2>&1 || true; xcrun simctl delete "$DEV" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$DEV"; xcrun simctl bootstatus "$DEV" -b >/dev/null; xcrun simctl install "$DEV" "$APP"; 
# One launch goes through every scene; the app writes its own pictures.
xcrun simctl launch --console-pty "$DEV" "$ID" -out "$OUT" -only "$(cat ci/scenes.txt 2>/dev/null || true)" > "$OUT/run-$TYPE.log" 2>&1 & P=$!
for i in $(seq 1 420); do grep -qE 'SIMHOST (DONE|FAILED)' "$OUT/run-$TYPE.log" && break; kill -0 $P 2>/dev/null || break; sleep 1; done
grep -h SIMHOST "$OUT/run-$TYPE.log" | sed -E 's/.*SIMHOST //' || true
if ! grep -qE 'SIMHOST (DONE|FAILED)' "$OUT/run-$TYPE.log"; then echo "FAIL the app stopped early"; tail -45 "$OUT/run-$TYPE.log"; sleep 5; cat ~/Library/Logs/DiagnosticReports/SimHost*.ips 2>/dev/null | head -c 6000; exit 1; fi
xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true; grep -q 'SIMHOST DONE' "$OUT/run-$TYPE.log"; xcrun simctl shutdown "$DEV" >/dev/null 2>&1 || true; xcrun simctl delete "$DEV" >/dev/null 2>&1 || true
done
