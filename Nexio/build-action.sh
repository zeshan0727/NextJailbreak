#!/bin/bash
set -euo pipefail
if [ "${1:-}" = prepare ]; then
    ext=".action-build/NexioAction.appex"
    rm -rf .action-build
    mkdir -p "$ext"
    sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
    xcrun --sdk iphoneos clang -arch arm64 -isysroot "$sdk" -miphoneos-version-min=16.0 -fobjc-arc -fapplication-extension -Os -framework Foundation -framework UIKit -framework UniformTypeIdentifiers Action.m -o "$ext/NexioAction"
    cp ActionInfo.plist "$ext/Info.plist"
    chmod 755 "$ext/NexioAction"
    plutil -lint "$ext/Info.plist"
    ldid -SActionEntitlements.plist -Icom.nextsolution.nexio.action "$ext/NexioAction"
    otool -L "$ext/NexioAction"
    if otool -L "$ext/NexioAction" | grep -Ei 'libroothide|\.jbroot'; then
        echo "Unexpected RootHide dependency at launch" >&2; exit 1
    fi
    hash="$(codesign -d --verbose=4 "$ext/NexioAction" 2>&1 | sed -n 's/^CDHash=//p' | head -1 | tr 'A-F' 'a-f')"
    if ! [[ "$hash" =~ ^[0-9a-f]{40}$ ]]; then
        echo "Cannot obtain action CodeDirectory hash" >&2; exit 1
    fi
    printf '#define NX_ACTION_CDHASH "%s"\n' "$hash" > ActionHash.h
    xcrun --sdk macosx clang -fobjc-arc -Wno-deprecated-declarations -framework Foundation IdentityProbe.m -o .action-build/identity-probe
    python3 test-action-identity.py .action-build/identity-probe "$ext/NexioAction"
    normalized="$(.action-build/identity-probe "$ext/NexioAction" | sed -n '1p')"
    if ! [[ "$normalized" =~ ^[0-9a-f]{64}$ ]]; then
        echo "Cannot derive trusted action identity" >&2; exit 1
    fi
    printf '#define NX_ACTION_NORMALIZED_HASH "%s"\n' "$normalized" >> ActionHash.h
    echo "Action signature pinned for backend build: $hash"
    echo "RootHide-normalized identity: $normalized"
else
    stage="$1"
    app="$(find "$stage" -type d -name Nexio.app -print -quit)"
    test -n "$app"
    test -x .action-build/NexioAction.appex/NexioAction
    mkdir -p "$app/PlugIns"
    cp -R .action-build/NexioAction.appex "$app/PlugIns/"
    cmp .action-build/NexioAction.appex/NexioAction "$app/PlugIns/NexioAction.appex/NexioAction"
fi
