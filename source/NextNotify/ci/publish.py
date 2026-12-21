#!/usr/bin/env python3
"""Add the verified Next Notify DEBs (RootHide and rootless) to the Sileo repo. Every other package entry is kept byte for byte.

usage: publish.py <checkout of main> <RootHide deb> <sha256> <rootless deb> <sha256>
"""
import bz2, gzip, hashlib, lzma, re, shutil, subprocess, sys
from datetime import datetime, timezone
from email.utils import format_datetime
from pathlib import Path
root = Path(sys.argv[1])
builds = [(Path(sys.argv[2]), sys.argv[3], "iphoneos-arm64e", "RootHide"), (Path(sys.argv[4]), sys.argv[5], "iphoneos-arm64", "Rootless")]
PACKAGE = "com.nextsolution.nextnotify"
def check(ok, message):
    if not ok: raise SystemExit("FAIL: " + message)
digest = lambda path, name: hashlib.new(name, path.read_bytes()).hexdigest()
field = lambda block, key: (re.search(rf"(?m)^{re.escape(key)}:\s*(.+)$", block) or [None, None])[1]
split = lambda text: [b.strip("\n") for b in re.split(r"\n[ \t]*\n", text) if b.strip()]
stanzas, versions = [], set()
for deb, expected, arch, label in builds:
    check(digest(deb, "sha256") == expected, "DEB is not the verified build")
    control = subprocess.check_output(["dpkg-deb", "-f", str(deb)], text=True).strip()
    check(field(control, "Package") == PACKAGE and field(control, "Architecture") == arch, "unexpected package")
    version = field(control, "Version"); versions.add(version)
    name = f"NextNotify_{version}_{label}.deb"
    target = root / "debfiles" / name
    check(not target.exists() or digest(target, "sha256") == expected, "this version is already published with different contents")
    shutil.copy2(deb, target)
    stanzas.append("\n".join([control, f"Filename: ./debfiles/{name}", f"Size: {target.stat().st_size}",
        f"MD5sum: {digest(target, 'md5')}", f"SHA1: {digest(target, 'sha1')}", f"SHA256: {expected}"]))
check(len(versions) == 1, "the two builds have different versions")
index = root / "Packages"
before = split(index.read_text())
others = [b for b in before if field(b, "Package") != PACKAGE]
index.write_text("\n\n".join(others + stanzas) + "\n")
after = split(index.read_text())
check(after == others + stanzas, "index changed another package")
raw = index.read_bytes()
import zstandard
packed = {"gz": gzip.compress(raw, 9, mtime=0), "bz2": bz2.compress(raw, 9), "xz": lzma.compress(raw, preset=9 | lzma.PRESET_EXTREME),
          "zst": zstandard.ZstdCompressor(level=19).compress(raw)}
unpack = {"gz": gzip.decompress, "bz2": bz2.decompress, "xz": lzma.decompress, "zst": lambda b: zstandard.ZstdDecompressor().decompress(b)}
for suffix, data in packed.items():
    (root / f"Packages.{suffix}").write_bytes(data)
    check(unpack[suffix]((root / f"Packages.{suffix}").read_bytes()) == raw, "bad Packages." + suffix)
release = root / "Release"; text = release.read_text()
check("Origin: Next Jailbreak" in text, "not the Next Jailbreak repo")
check(not re.search(r"(?m)^(MD5Sum|SHA\d+):", text), "Release now lists checksums; update this script first")
if before != after:
    text = re.sub(r"(?m)^Version: (\d+)\.(\d+)\.(\d+)$", lambda m: f"Version: {m[1]}.{m[2]}.{int(m[3]) + 1}", text)
release.write_text(re.sub(r"(?m)^Date:.*$", "Date: " + format_datetime(datetime.now(timezone.utc), usegmt=True), text))
print(f"Added {PACKAGE} {version}; {len(others)} other entries unchanged")
