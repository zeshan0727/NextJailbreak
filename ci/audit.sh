#!/bin/bash
# Checks each app in an IPA by itself: seal, certificate chain, certificate against profile, entitlements, Watch ID.
# Prints no device IDs. With "strict", any problem fails the build.
set -uo pipefail
D="$(mktemp -d)"; unzip -q "$1" -d "$D"; BAD=0; APP="$(ls -d "$D"/Payload/*.app)"
find "$D" -maxdepth 4 | sed "s|$D/||" | sort
note() { echo "$1 $2"; [ "$1" = ok ] || BAD=1; }
for B in "$APP" "$APP"/Watch/*.app; do
  echo "== $(basename "$B")"
  codesign --verify --strict --verbose=4 "$B" 2>&1 | sed "s|$D/||" ; codesign --verify --strict "$B" 2>/dev/null && note ok "seal is valid" || note BAD "seal is not valid"
  E="$B/$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$B/Info.plist")"
  for A in $(lipo -archs "$E"); do codesign --verify --strict -a "$A" "$B" 2>/dev/null && note ok "$A slice is valid" || note BAD "$A slice"; done
  codesign -dvvv "$B" 2>&1 | grep -E '^(Identifier|Format|CodeDirectory|Hash choices|Authority|TeamIdentifier|Sealed|Signature|Signed Time|Timestamp|Runtime)'
  C="$(mktemp -d)"; (cd "$C" && codesign -d --extract-certificates "$B" 2>/dev/null); codesign -d --entitlements - --xml "$B" 2>/dev/null > "$C/e.plist"
  python3 - "$C" "$B" <<'PY' || BAD=1
import fnmatch, hashlib, os, plistlib, sys
c, b = sys.argv[1:]
raw = open(b + "/embedded.mobileprovision", "rb").read()
p = plistlib.loads(raw[raw.index(b"<?xml"):raw.index(b"</plist>") + 8]); e = plistlib.load(open(c + "/e.plist", "rb")); info = plistlib.load(open(b + "/Info.plist", "rb"))
leaf = open(c + "/codesign0", "rb").read(); chain = len([f for f in os.listdir(c) if f.startswith("codesign")])
team = p["TeamIdentifier"][0]; pe = p["Entitlements"]
watch = "7a38c72d7441fd6dfd8399d36cd3d785fbdc27e083a9116b85497a7ebd232e3b"
checks = [("signing certificate is in the profile", leaf in p["DeveloperCertificates"]), ("full certificate chain (3)", chain == 3),
          ("application-identifier matches the bundle ID", e.get("application-identifier") == f"{team}.{info['CFBundleIdentifier']}"),
          ("profile covers the bundle ID", fnmatch.fnmatchcase(e.get("application-identifier", ""), pe["application-identifier"])),
          ("no entitlement missing from the profile", all(k in pe or k == "beta-reports-active" for k in e)),
          ("your Ultra 2 is in the profile", any(hashlib.sha256(d.encode()).hexdigest() == watch for d in p.get("ProvisionedDevices", [])))]
for name, ok in checks: print("ok" if ok else "BAD", name)
print("entitlements:", e); print("profile:", p["Name"], p["UUID"][:8], "expires", p["ExpirationDate"])
sys.exit(0 if all(ok for _, ok in checks) else 1)
PY
done
echo "AUDIT=$([ $BAD = 0 ] && echo clean || echo problems)"
[ "${2:-}" != strict ] || exit $BAD
