#!/bin/bash
# Puts the watch app inside the iPhone app and signs both with the ad hoc profile.
set -euo pipefail
HOST="$1"; WATCH="$2"; OUT="$3"
T="$RUNNER_TEMP/sign"; mkdir -p "$T"
printf '%s' "$P12" | base64 -D > "$T/cert.p12"
printf '%s' "$PROFILE" | base64 -D > "$T/p.mobileprovision"
KP="$(uuidgen)"; echo "::add-mask::$KP"; K="$T/k.keychain-db"
trap 'security delete-keychain "$K" 2>/dev/null || true; rm -rf "$T"' EXIT
security create-keychain -p "$KP" "$K"; security set-keychain-settings -lut 3600 "$K"; security unlock-keychain -p "$KP" "$K"
security import "$T/cert.p12" -k "$K" -P "$P12_PASSWORD" -T /usr/bin/codesign >/dev/null
curl -fsSL --retry 3 https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer -o "$T/w.cer" && security import "$T/w.cer" -k "$K" >/dev/null 2>&1 || true
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KP" "$K" >/dev/null
security list-keychains -d user -s "$K" $(security list-keychains -d user | tr -d '"')
security cms -D -i "$T/p.mobileprovision" > "$T/p.plist" 2>/dev/null
ID="$(security find-identity -v -p codesigning "$K" | awk '/[0-9A-F]{40}/{print $2; exit}')"
test -n "$ID"
ents() { python3 - "$T/p.plist" "$1" "$2" <<'PY'
import fnmatch, plistlib, sys
p = plistlib.load(open(sys.argv[1], "rb")); team = p["TeamIdentifier"][0]; app = f"{team}.{sys.argv[2]}"
assert fnmatch.fnmatchcase(app, p["Entitlements"]["application-identifier"]), "The profile doesn't cover " + sys.argv[2]
plistlib.dump({"application-identifier": app, "com.apple.developer.team-identifier": team,
               "keychain-access-groups": [app], "get-task-allow": bool(p["Entitlements"].get("get-task-allow"))}, open(sys.argv[3], "wb"))
PY
}
W="$RUNNER_TEMP/ipa"; rm -rf "$W"; mkdir -p "$W/Payload"
cp -R "$HOST" "$W/Payload/NextWatchLink.app"; APP="$W/Payload/NextWatchLink.app"
mkdir -p "$APP/Watch"; cp -R "$WATCH" "$APP/Watch/NextWatchLinkWatch.app"; WA="$APP/Watch/NextWatchLinkWatch.app"
for pair in "$WA|com.nextsolution.nextwatchlink.watchkitapp" "$APP|com.nextsolution.nextwatchlink"; do
  B="${pair%%|*}"; I="${pair##*|}"
  test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$B/Info.plist")" = "$I"
  cp "$T/p.mobileprovision" "$B/embedded.mobileprovision"; ents "$I" "$T/e.plist"
  if [ "$B" = "$WA" ]; then find "$B" -name '*.dylib' -print0 | xargs -0 -I{} codesign -f -s "$ID" --keychain "$K" --timestamp=none {}; fi
  codesign -f -s "$ID" --keychain "$K" --timestamp=none --generate-entitlement-der --entitlements "$T/e.plist" "$B"
done
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -dvv "$WA" 2>&1 | grep -E 'Identifier|TeamIdentifier'
lipo -info "$WA/NextWatchLinkWatch"
plutil -p "$WA/Info.plist" | grep -E 'WK|Background|Bluetooth|MinimumOS|bluetooth'
(cd "$W" && zip -qry "$OUT" Payload)
