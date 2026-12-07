#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
out="../../dist/windows/Inventory"
mkdir -p "$out/ThirdParty"
gcc -O2 -Wall -Wextra main.c -o "$out/NextPhoneInventory.exe" $(pkg-config --cflags --libs libimobiledevice-1.0 libplist-2.0)
# Resolve the actual PE import graph and copy only native UCRT dependencies.
declare -A seen
queue=("$out/NextPhoneInventory.exe")
while (("${#queue[@]}")); do
  f="${queue[0]}";queue=("${queue[@]:1}")
  while IFS= read -r dll; do
    dll="${dll%$'\r'}";key="${dll,,}"
    [[ -n "${seen[$key]:-}" ]] && continue
    seen[$key]=1
    source="/ucrt64/bin/$dll"
    if [[ ! -f "$source" ]]; then
      source=$(find /ucrt64/bin -maxdepth 1 -iname "$dll" -print -quit)
    fi
    if [[ -n "$source" && -f "$source" ]]; then
      cp "$source" "$out/"
      queue+=("$out/$(basename "$source")")
    fi
  done < <(objdump -p "$f" | awk '/DLL Name:/{print $3}')
done
# Record exact dependency versions and upstream source package metadata.
for dll in "$out"/*.dll; do
  [[ -f "$dll" ]] || continue
  package=$(pacman -Qoq "/ucrt64/bin/$(basename "$dll")")
  pacman -Qi "$package" >> "$out/ThirdParty/packages.txt"
  license="/ucrt64/share/licenses/$package"
  if [[ -d "$license" ]]; then cp -R "$license" "$out/ThirdParty/"; fi
done
cp main.c build.sh "$out/ThirdParty/"
printf '%s\n' 'Native helper uses dynamically linked MSYS2 packages. Exact package names and versions are in packages.txt. Corresponding package sources and recipes: https://packages.msys2.org/ and https://github.com/msys2/MINGW-packages . libimobiledevice source: https://github.com/libimobiledevice/libimobiledevice .' > "$out/ThirdParty/README.txt"
# Smoke-test outside the MSYS2 dependency PATH, so the shipped DLLs must suffice.
PATH=/usr/bin:/c/Windows/System32 "$out/NextPhoneInventory.exe" --version
