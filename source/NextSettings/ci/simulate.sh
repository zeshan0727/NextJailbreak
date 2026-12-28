#!/usr/bin/env bash
# The tweak inside the real Settings app of the oldest iOS simulator here, for pictures.
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"; OUT="$1"; W="$(mktemp -d)"; mkdir -p "$OUT"; cd "$SRC"; A="$(uname -m)"; SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"; xcodebuild -version | head -1
xcrun clang -target "$A-apple-ios16.0-simulator" -isysroot "$SDK" -fobjc-arc -fblocks -g -O1 -dynamiclib -DNX_SIM -Wno-deprecated-declarations -Wno-nullability-completeness -I . Tweak.m NXPaint.m NXSkin.m NXHome.m tests/Scene.m -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -o "$W/NextSettings.dylib" || exit 1
codesign -s - -f "$W/NextSettings.dylib"
R="$(xcrun simctl list runtimes available -j | python3 -c 'import json,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x["platform"]=="iOS"]; r.sort(key=lambda x:[int(p) for p in x["version"].split(".")]); print(r[0]["identifier"])')"; echo "Runtime: $R"
D="$(xcrun simctl create NextSettings com.apple.CoreSimulator.SimDeviceType.iPhone-14-Pro-Max "$R")"; trap 'xcrun simctl shutdown "$D" >/dev/null 2>&1; xcrun simctl delete "$D" >/dev/null 2>&1' EXIT
xcrun simctl boot "$D"; xcrun simctl bootstatus "$D" -b >/dev/null; P=com.apple.Preferences
xcrun simctl launch "$D" $P; sleep 40; xcrun simctl io "$D" screenshot --type=jpeg "$OUT/apple.jpg" >/dev/null 2>&1; xcrun simctl terminate "$D" $P; sleep 2      # the first start of a new iOS is slow
shot() { # name, look, first page, scene, sample
  xcrun simctl ui "$D" appearance "$2"; xcrun simctl spawn "$D" defaults write com.nextsolution.nextsettings style -int "$3"; xcrun simctl spawn "$D" defaults write com.nextsolution.nextsettings starts -int 0
  env ${5:+SIMCTL_CHILD_NX_SAMPLE=1} SIMCTL_CHILD_NX_SCENE="$4" SIMCTL_CHILD_DYLD_INSERT_LIBRARIES="$W/NextSettings.dylib" xcrun simctl launch --console-pty "$D" $P > "$OUT/$1.log" 2>&1 & p=$!; sleep "${WAIT:-13}"
  kill -0 $p 2>/dev/null || { echo "FAIL: $1 exited"; tail -5 "$OUT/$1.log"; ls -t ~/Library/Logs/DiagnosticReports/Preferences* 2>/dev/null | head -1 | xargs -I{} head -c 9000 {} > "$OUT/$1.crash.txt"; }
  xcrun simctl io "$D" screenshot --type=jpeg "$OUT/$1.jpg" >/dev/null 2>&1; xcrun simctl terminate "$D" $P >/dev/null 2>&1; wait $p 2>/dev/null
}
shot tiles dark 0 home yes; shot tiles-light light 0 home yes; shot rail dark 1 home; shot rail-deep dark 1 deep; shot rail-light light 1 home yes; shot general dark 0 open:gear; shot access light 0 open:access; shot apps dark 0 tab1; shot tweaks light 0 tab2; shot search dark 0 tab3
grep -hE 'SCENE ok|SCENE opening|NextSettings\]' "$OUT"/*.log | cut -c1-260 || true
