#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
command -v xcodegen >/dev/null || { echo 'Install XcodeGen: brew install xcodegen'; exit 1; }
python3 make-icon.py
xcodegen generate
xcodebuild -project NextPhoneLink.xcodeproj -scheme NextPhoneLink -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
mkdir -p ../dist/ios
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/Payload"
cp -R build/Build/Products/Release-iphoneos/NextPhoneLink.app "$stage/Payload/"
output="$(cd ../dist/ios && pwd)/NextPhoneLink-0.6.3-unsigned.ipa"
app="$stage/Payload/NextPhoneLink.app"
extension="$app/PlugIns/NextPhoneBroadcast.appex/NextPhoneBroadcast"
test -f "$extension"
plist="$app/PlugIns/NextPhoneBroadcast.appex/Info.plist"
python3 - "$plist" <<'PY'
import plistlib,sys
with open(sys.argv[1],"rb") as f:
    p=plistlib.load(f)
e=p["NSExtension"]
assert p["CFBundleIdentifier"]=="uk.zeshanbarvi.nextphonelink.broadcast",p
assert p["CFBundlePackageType"]=="XPC!",p
assert tuple(map(int,p["MinimumOSVersion"].split("."))) <= (16,0),p
assert e["NSExtensionPointIdentifier"]=="com.apple.broadcast-services-upload",e
assert e["NSExtensionPrincipalClass"].endswith(".SampleHandler"),e
assert e["RPBroadcastProcessMode"]=="RPBroadcastProcessModeSampleBuffer",e
print("ReplayKit extension metadata validated")
PY
command -v ldid >/dev/null || { echo 'Install ldid to preserve the shared App Group entitlement for TrollStore'; exit 1; }
ldid -SMirror.entitlements "$app/NextPhoneLink"
ldid -SMirror.entitlements "$extension"
ldid -e "$extension" | grep -q group.uk.zeshanbarvi.nextphonelink.mirror
(cd "$stage" && zip -qr "$output" Payload)
echo "$output (unsigned; sign or install with a compatible TrollStore workflow)"
