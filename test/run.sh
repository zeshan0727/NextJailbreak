#!/bin/bash
# writeImage is taken from Encore's source as it is.
set -uo pipefail
W="$(mktemp -d)"; cd "$(dirname "$0")"
curl -fsSL --retry 3 https://raw.githubusercontent.com/px86-dev/Encore-Lite/b3be71b/scripts/modern/swiftrt/proto/packs.cpp -o "$W/packs.cpp" || exit 1
{ echo '#include <mach/mach.h>'; echo '#include <string.h>'; echo '#include <stddef.h>'; echo 'namespace {'; awk '/^void writeImage\(/{on=1} on{print} on&&/^}/{exit}' "$W/packs.cpp"; echo '}'
cat <<'C'
extern "C" {
extern const int record[8]; const int record[8] __attribute__((aligned(16))) = {0, 0, 0, 0, 0, 0, 0, 0};
__attribute__((noinline)) int work(int x) { asm volatile(""); return x * 3 + 1; }
void change(int v) { int words[2] = {v, v}; writeImage(&record[2], words, sizeof words); }
int value() { const volatile int *r = record; return r[2] == r[3] ? r[2] : -1; }
}
C
} > "$W/lib.cpp"
grep -c vm_remap "$W/lib.cpp"
clang++ -std=c++17 -O2 -arch arm64 -dynamiclib -install_name @rpath/EncoreApps16.dylib "$W/lib.cpp" -o "$W/EncoreApps16.dylib" || exit 1
clang -O2 -arch arm64 -fblocks -Wno-unused-command-line-argument -fobjc-arc -dynamiclib ../EncoreRHFix.c ../ClassNames.c ../Generics.c ../Screens.m -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -lobjc -o "$W/fix.dylib" || exit 1
clang++ -std=c++17 -O2 -arch arm64 test.cpp -o "$W/test" || exit 1
cat > "$W/e.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>com.apple.security.cs.disable-library-validation</key><true/><key>com.apple.security.cs.disable-executable-page-protection</key><true/><key>com.apple.security.cs.allow-unsigned-executable-memory</key><true/><key>com.apple.security.get-task-allow</key><true/></dict></plist>
P
codesign -f -s - -o runtime --entitlements "$W/e.plist" "$W/test"
echo "without the fix:"; "$W/test" "$W/EncoreApps16.dylib"; echo "exit $?"
echo "with the fix:"; "$W/test" "$W/EncoreApps16.dylib" "$W/fix.dylib"; echo "exit $?"
