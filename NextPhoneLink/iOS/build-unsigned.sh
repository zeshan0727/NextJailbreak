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
output="$(cd ../dist/ios && pwd)/NextPhoneLink-0.7.4-unsigned.ipa"
app="$stage/Payload/NextPhoneLink.app"
extension="$app/PlugIns/NextPhoneBroadcast.appex/NextPhoneBroadcast"
test -f "$extension"
plist="$app/PlugIns/NextPhoneBroadcast.appex/Info.plist"
python3 - "$plist" "$app/Info.plist" <<'PY'
import plistlib,sys
with open(sys.argv[1],"rb") as f:
    p=plistlib.load(f)
with open(sys.argv[2],"rb") as f:
    app=plistlib.load(f)
assert app["CFBundleIdentifier"]=="uk.zeshanbarvi.nextphonelink",app
for info in (app,p):
    assert info["CFBundleShortVersionString"]=="0.7.4",info
    assert str(info["CFBundleVersion"])=="22",info
    assert tuple(map(int,info["MinimumOSVersion"].split("."))) <= (16,0),info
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
for binary in "$app/NextPhoneLink" "$extension"; do
    entitlements="$(ldid -e "$binary")"
    printf '%s\n' "$entitlements" | grep -Fq group.uk.zeshanbarvi.nextphonelink.mirror
done
rm -f "$output"
(cd "$stage" && zip -qr "$output" Payload)
unzip -tq "$output"
echo "$output (unsigned; sign or install with a compatible TrollStore workflow)"
