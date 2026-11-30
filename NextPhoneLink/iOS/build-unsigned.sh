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
output="$(cd ../dist/ios && pwd)/NextPhoneLink-0.4.3-unsigned.ipa"
(cd "$stage" && zip -qr "$output" Payload)
echo "$output (unsigned; sign or install with a compatible TrollStore workflow)"
