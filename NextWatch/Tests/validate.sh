#!/bin/bash
set -euo pipefail
D="$1"
test -s "$D"
test "$(dpkg-deb -f "$D" Package)" = com.nextsolution.nextwatch
test "$(dpkg-deb -f "$D" Version)" = 1.2.3
test "$(dpkg-deb -f "$D" Architecture)" = iphoneos-arm64e
deps="$(dpkg-deb -f "$D" Depends | tr -d '[:space:]')"
[[ "$deps" == *"firmware(>=16.0)"* && "$deps" == *"mobilesubstrate"* ]]
dpkg-deb --info "$D"
X="$(mktemp -d)"
trap 'rm -rf "$X"' EXIT
dpkg-deb -R "$D" "$X"
sh -n "$X/DEBIAN/postinst"
test -x "$X/DEBIAN/postinst"
grep -F 'jbroot /var/mobile/Library/Logs/NextWatchDiscovery120' "$X/DEBIAN/postinst"
if grep -v '^[[:space:]]*#' "$X/DEBIAN/postinst" | grep -q 'uicache -a'; then exit 1; fi
grep -F 'jbroot(@"/var/mobile/Library/Logs/NextWatchDiscovery120")' Shared.h
if grep -E '\.jbroot-[A-Fa-f0-9]{8,}|/var/jb/' Shared.h Tweak.m Monitor/main.m "$X/DEBIAN/postinst"; then exit 1; fi
DY="$(find "$X" -type f -name NextWatch.dylib -print -quit)"
APP="$(find "$X" -type d -name NextWatchMonitor.app -print -quit)"
test -n "$DY" && test -n "$APP" || exit 1
FILTER="$(dirname "$DY")/NextWatch.plist"
BIN="$APP/NextWatchMonitor"
test -s "$DY" && test -s "$FILTER" && test -x "$BIN" || exit 1
plutil -lint "$FILTER" "$APP/Info.plist"
python3 - "$FILTER" "$APP/Info.plist" <<'PY'
import plistlib,sys
with open(sys.argv[1],'rb') as f:
    assert plistlib.load(f)=={'Filter':{'Executables':['Bridge','nanoregistryd']}}
with open(sys.argv[2],'rb') as f:
    info=plistlib.load(f)
for k,v in {'CFBundleShortVersionString':'1.2.3','CFBundleVersion':'25',
            'CFBundleExecutable':'NextWatchMonitor','CFBundleIdentifier':'com.nextsolution.nextwatchmonitor'}.items():
    assert info.get(k)==v,(k,info.get(k))
print("PASS restricted injection filter, monitor metadata and RootHide paths")
PY
for macho in "$DY" "$BIN"; do
  file "$macho"
  lipo -archs "$macho"
  lipo "$macho" -verify_arch arm64 arm64e
done
# Verify the complete control and data archives are readable before uploading.
dpkg-deb --contents "$D"
echo 'PASS package 1.2.3 iphoneos-arm64e, dependencies, plist files, maintainer script and both binaries'
