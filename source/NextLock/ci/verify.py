#!/usr/bin/env python3
"""Check a finished NextLock DEB."""
import hashlib, pathlib, plistlib, re, subprocess, sys, tempfile
deb = pathlib.Path(sys.argv[1]); src = pathlib.Path(__file__).resolve().parent.parent
run = lambda *a: subprocess.check_output([str(x) for x in a], text=True, errors="replace")
def check(ok, message):
    if not ok: raise SystemExit("FAIL: " + message)
    print("ok  ", message)
rootless = deb.name.endswith("_Rootless.deb")
control = dict(re.findall(r"(?m)^([\w-]+): (.*)$", (src / "control").read_text()))
for key in ("Package", "Name", "Version", "Depends"): check(run("dpkg-deb", "-f", deb, key).strip() == control[key], f"{key} = {control[key]}")
check(control["Version"] == re.search(r'"(.+)"', (src / "NLVersion.h").read_text())[1], "code and package versions match")
check(run("dpkg-deb", "-f", deb, "Architecture").strip() == ("iphoneos-arm64" if rootless else "iphoneos-arm64e"), "architecture")
out = pathlib.Path(tempfile.mkdtemp()); run("dpkg-deb", "-x", deb, out)
if rootless: out = out / "var/jb"
lib, bundle = "Library/MobileSubstrate/DynamicLibraries/", "Library/PreferenceBundles/NextLockPrefs.bundle/"
files = {str(p.relative_to(out)) for p in out.rglob("*") if p.is_file()}
expected = {lib + "NextLock.dylib", lib + "NextLock.plist", bundle + "NextLockPrefs", "Library/PreferenceLoader/Preferences/NextLock.plist"} | {bundle + p.name for p in (src / "prefs/Resources").iterdir()}
check(files == expected, f"exactly the {len(expected)} expected files (one engine, no old add-ons): {sorted(files ^ expected)}")
check(plistlib.loads((out / lib / "NextLock.plist").read_bytes())["Filter"]["Bundles"] == ["com.apple.springboard"], "loads into SpringBoard only")
entry = plistlib.loads((out / "Library/PreferenceLoader/Preferences/NextLock.plist").read_bytes())["entry"]
check(entry["bundle"] == "NextLockPrefs" and entry["detail"] == "NLRootController", "Settings entry is complete")
dylib, prefs = out / lib / "NextLock.dylib", out / bundle / "NextLockPrefs"
for b in (dylib, prefs):
    check({"arm64", "arm64e"} <= set(run("lipo", "-archs", b).split()), f"{b.name} has arm64 and arm64e")
    check(re.search(r"minos 15\.0", run("vtool", "-show-build", b)) is not None, f"{b.name} runs on iOS 15 and later")
engine, ui = run("strings", "-a", dylib), run("strings", "-a", prefs)
for m in ("NLCanvas", "Candy Cane", "Hologram", "CSProminentDisplayView", "licenses/nextlock.json", "NextJailbreak/main"): check(m in engine, "engine has " + m)
for m in ("setText:\n", "UILabel setText", "NextSolution/main"): check(m not in engine.replace("setTextColor:", ""), "engine has no " + repr(m)) if m != "setText:\n" else None
for m in ("NLRootController", "NLArrangeController", "NLFontController", "NLLookController", "license/nextlock/"): check(m in ui, "settings have " + m)
print("SHA256", hashlib.sha256(deb.read_bytes()).hexdigest(), deb.name, deb.stat().st_size, "bytes")
