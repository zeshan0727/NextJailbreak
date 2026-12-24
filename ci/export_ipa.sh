#!/bin/bash
# Archives the iPhone app with its watch app and exports an ad hoc IPA, all signed by Xcode.
set -euo pipefail
OUT="$1"; T="$RUNNER_TEMP/sign"; mkdir -p "$T"; K="$T/k.keychain-db"; KP="$(uuidgen)"; echo "::add-mask::$KP"
L="$HOME/Library/Keychains/login.keychain-db"
trap 'security default-keychain -s "$L" || true; security list-keychains -d user -s "$L" || true; security delete-keychain "$K" 2>/dev/null || true; rm -rf "$T"' EXIT
printf '%s' "$P12" | base64 -D > "$T/cert.p12"
security create-keychain -p "$KP" "$K"; security set-keychain-settings -lut 3600 "$K"; security unlock-keychain -p "$KP" "$K"
security import "$T/cert.p12" -k "$K" -P "$P12_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security -T /usr/bin/xcodebuild >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KP" "$K" >/dev/null
security list-keychains -d user -s "$K" $(security list-keychains -d user | tr -d '"'); security default-keychain -s "$K"
security find-identity -v -p codesigning "$K"
security cms -D -i "$RUNNER_TEMP/p.mobileprovision" > "$T/p.plist" 2>/dev/null
UUID="$(/usr/libexec/PlistBuddy -c 'Print UUID' "$T/p.plist")"; TEAM="$(/usr/libexec/PlistBuddy -c 'Print TeamIdentifier:0' "$T/p.plist")"
for d in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles"; do mkdir -p "$d"; cp "$RUNNER_TEMP/p.mobileprovision" "$d/$UUID.mobileprovision"; done
fail() { grep -E 'error:' "$1" | sort -u | head -30 || true; tail -30 "$1"; exit 1; }
xcodebuild -project NextWatchLink.xcodeproj -scheme Host -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build -archivePath "$T/a.xcarchive" \
  CURRENT_PROJECT_VERSION="$GITHUB_RUN_NUMBER" DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" PROVISIONING_PROFILE_SPECIFIER="$UUID" \
  OTHER_CODE_SIGN_FLAGS="--keychain $K" archive > "$RUNNER_TEMP/archive.log" 2>&1 || fail "$RUNNER_TEMP/archive.log"
ls "$T/a.xcarchive/Products/Applications"; test -d "$T/a.xcarchive/Products/Applications/NextWatchLink.app/Watch/NextWatchLinkWatch.app"
python3 - "$T/o.plist" "$TEAM" "$UUID" <<'PY'
import plistlib, sys
out, team, uuid = sys.argv[1:]
plistlib.dump({"method": "release-testing", "signingStyle": "manual", "teamID": team, "signingCertificate": "Apple Distribution", "thinning": "<none>",
               "provisioningProfiles": {"com.nextsolution.nextwatchlink": uuid, "com.nextsolution.nextwatchlink.watchkitapp": uuid}}, open(out, "wb"))
PY
xcodebuild -exportArchive -archivePath "$T/a.xcarchive" -exportOptionsPlist "$T/o.plist" -exportPath "$T/e" > "$RUNNER_TEMP/export.log" 2>&1 || fail "$RUNNER_TEMP/export.log"
ls "$T/e"; mv "$T/e/"*.ipa "$OUT"
