#!/usr/bin/env bash
# Build the engine + settings for the simulator, screenshot each scene, stress-test.
set -euo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"; OUT="$1"; WORK="$(mktemp -d)"; ID=com.nextjailbreak.nextnotify.simhost; PREF=com.nextsolution.unlockvibrate
mkdir -p "$OUT"
git clone -q --depth 1 https://github.com/theos/logos "$WORK/logos"
cd "$SRC"
for f in Island Glow; do perl "$WORK/logos/bin/logos.pl" -c generator=internal "$f.xm" > "$WORK/$f.mm"; done
APP="$WORK/SimHost.app"; mkdir -p "$APP"
SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
FLAGS=(-target "$(uname -m)-apple-ios16.0-simulator" -isysroot "$SDK" -fobjc-arc -fblocks -g -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unguarded-availability-new -I "$SRC" -I "$SRC/tests/stubs" -I "$SRC/prefs")
for f in "$WORK/Island.mm" "$WORK/Glow.mm" prefs/NNPrefs.m prefs/NNPreview.m prefs/NNPages.m prefs/NGController.m tests/SimHost.m; do
  xcrun clang "${FLAGS[@]}" -c "$f" -o "$WORK/$(basename "$f").o"
done
xcrun clang++ "${FLAGS[@]}" "$WORK"/*.o -o "$APP/SimHost" -framework UIKit -framework Foundation -framework CoreFoundation -framework QuartzCore -framework CoreGraphics -framework CoreMotion -framework AudioToolbox -framework PhotosUI
cp prefs/Resources/* "$APP/"
cat > "$APP/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string><key>CFBundleExecutable</key><string>SimHost</string><key>CFBundleName</key><string>SimHost</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string>
<key>MinimumOSVersion</key><string>16.0</string><key>UILaunchScreen</key><dict/><key>UIDeviceFamily</key><array><integer>1</integer></array></dict></plist>
P
codesign -s - -f "$APP"
RUNTIME="$(xcrun simctl list runtimes available -j | python3 -c 'import json,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x["platform"]=="iOS"]; r.sort(key=lambda x:[int(p) for p in x["version"].split(".")]); print(r[0]["identifier"])')"
echo "Runtime: $RUNTIME"
DEV="$(xcrun simctl create NextNotify com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro-Max "$RUNTIME")"
trap 'xcrun simctl shutdown "$DEV" >/dev/null 2>&1 || true; xcrun simctl delete "$DEV" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$DEV"; xcrun simctl bootstatus "$DEV" -b >/dev/null
xcrun simctl ui "$DEV" appearance dark
xcrun simctl install "$DEV" "$APP"
pref() { xcrun simctl spawn "$DEV" defaults write "$PREF" "$@"; }
reset() { xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true; xcrun simctl spawn "$DEV" defaults delete "$PREF" >/dev/null 2>&1 || true; pref NotificationGlowDuration -float 10; pref NotificationGlowPulse -bool NO; pref NotificationIslandDismissTime -int 20; }
shot() { # name wait args...
  local name="$1" wait="$2"; shift 2
  xcrun simctl launch --console-pty "$DEV" "$ID" "$@" > "$OUT/$name.log" 2>&1 &
  local p=$!; sleep "$wait"
  if ! kill -0 $p 2>/dev/null; then echo "FAIL: $name exited early"; cat "$OUT/$name.log"; exit 1; fi
  xcrun simctl io "$DEV" screenshot --type=jpeg "$OUT/$name.jpg" >/dev/null 2>&1
  xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true; wait $p 2>/dev/null || true
  grep -h SIMHOST "$OUT/$name.log" | sed "s/^/$name: /" || true
}
reset; shot 01-hub 5 -scene hub
shot 02-hub-end 5 -scene hub -scroll 2000
shot 03-island 4 -scene island
shot 04-island-end 4 -scene island -scroll 2000
shot 05-glow 4 -scene glow
shot 06-glow-end 4 -scene glow -scroll 2000
shot 07-floating 4 -scene floating
shot 08-floating-end 4 -scene floating -scroll 2000
xcrun simctl ui "$DEV" appearance light; shot 08a-hub-light 4 -scene hub; shot 08b-island-light 4 -scene island; xcrun simctl ui "$DEV" appearance dark
shot 10-card 4 -scene card
pref NotificationGlowStyle -int 2; shot 11-expanded-full 5 -scene card -then expand
reset; shot 12-locked-dot 4 -scene card -locked YES
reset; pref NextNotifyGlowFollowsCard -bool NO; shot 13-follow-off 4 -scene card
reset; pref NotificationIslandEnabled -bool NO; shot 14-island-off 4 -scene card
for n in 0 2 3 4; do reset; pref NotificationIslandShapeStyle -int $n; shot 2$n-shape 4 -scene card; done
reset; pref NotificationIslandShapeStyle -int 3; pref NotificationIslandVerticalPosition -float 0.5; shot 25-middle 4 -scene card
reset; shot 26-test-button 4 -scene test
reset; pref NotificationGlowPulse -bool YES; pref NotificationGlowDuration -float 3; pref NotificationIslandDismissTime -int 2
xcrun simctl launch --console-pty "$DEV" "$ID" -scene stress > "$OUT/99-stress.log" 2>&1 & P=$!
for i in $(seq 1 90); do grep -q 'SIMHOST STRESS OK' "$OUT/99-stress.log" && break; kill -0 $P 2>/dev/null || break; sleep 1; done
xcrun simctl io "$DEV" screenshot --type=jpeg "$OUT/99-stress.jpg" >/dev/null 2>&1 || true
xcrun simctl terminate "$DEV" "$ID" >/dev/null 2>&1 || true
grep -h SIMHOST "$OUT/99-stress.log" || { echo 'FAIL: stress run did not finish'; tail -40 "$OUT/99-stress.log"; ls ~/Library/Logs/DiagnosticReports | tail; cat ~/Library/Logs/DiagnosticReports/SimHost*.ips 2>/dev/null | head -c 6000; exit 1; }
