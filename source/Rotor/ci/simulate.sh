#!/usr/bin/env bash
# Runs the real screens in the iOS Simulator, checks behaviour and takes one screenshot per scene.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"; OUT="$1"; WORK="$(mktemp -d)"; ID=com.nextsolution.rotor.simhost; mkdir -p "$OUT"; cd "$SRC"
APP="$WORK/SimHost.app"; mkdir -p "$APP"; SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"; ARCH="$(uname -m)"
FLAGS=(-target "$ARCH-apple-ios16.0-simulator" -isysroot "$SDK" -fobjc-arc -fblocks -g -DRT_SIM -Wno-deprecated-declarations -Wno-nullability-completeness)
xcrun clang "${FLAGS[@]}" RTData.m RTSystem.m RTViews.m RTDial.m RTStock.m RTHome.m tests/SimHost.m -o "$APP/SimHost" -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -framework AVFoundation -framework EventKit -lsqlite3
python3 - "$APP/Info.plist" "$ID" <<'P'
import plistlib, sys
plistlib.dump(dict(CFBundleIdentifier=sys.argv[2], CFBundleExecutable="SimHost", CFBundleName="SimHost", CFBundlePackageType="APPL", CFBundleVersion="1", CFBundleShortVersionString="1", MinimumOSVersion="16.0", UILaunchScreen={}, UIDeviceFamily=[1]), open(sys.argv[1], "wb"))
P
codesign -s - -f "$APP"; defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false || true
RUNTIME="$(xcrun simctl list runtimes available -j | python3 -c 'import json,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x["platform"]=="iOS"]; r.sort(key=lambda x:[int(p) for p in x["version"].split(".")]); print(r[0]["identifier"])')"; echo "Runtime: $RUNTIME"
DEV="$(xcrun simctl create Rotor com.apple.CoreSimulator.SimDeviceType.iPhone-14-Pro-Max "$RUNTIME")"; trap 'xcrun simctl shutdown "$DEV" >/dev/null 2>&1 || true; xcrun simctl delete "$DEV" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$DEV"; xcrun simctl bootstatus "$DEV" -b >/dev/null; xcrun simctl install "$DEV" "$APP"; BAD=0
for scene in home gauge all search dev tools edit pick; do
  xcrun simctl launch --console-pty "$DEV" "$ID" -scene "$scene" > "$OUT/$scene.log" 2>&1 & P=$!
  for i in $(seq 1 60); do grep -qE 'SIMHOST (DONE|FAILED)' "$OUT/$scene.log" && break; kill -0 $P 2>/dev/null || break; sleep 1; done
  if grep -q 'SIMHOST' "$OUT/$scene.log" && kill -0 $P 2>/dev/null; then xcrun simctl io "$DEV" screenshot --type=jpeg "$OUT/$scene.jpg" >/dev/null 2>&1; else echo "FAIL $scene crashed"; tail -40 "$OUT/$scene.log"; cat ~/Library/Logs/DiagnosticReports/SimHost*.ips 2>/dev/null | head -c 6000; BAD=1; fi
  grep -h SIMHOST "$OUT/$scene.log" | sed -E "s/.*SIMHOST/$scene:/" || true; grep -q 'SIMHOST DONE' "$OUT/$scene.log" || BAD=1
  xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true; wait $P 2>/dev/null || true
done
exit $BAD
