#!/usr/bin/env python3
"""Check a finished Rotor DEB."""
import hashlib, pathlib, plistlib, re, subprocess, sys, tempfile
deb = pathlib.Path(sys.argv[1]); src = pathlib.Path(__file__).resolve().parent.parent
run = lambda *a: subprocess.check_output([str(x) for x in a], text=True, errors="replace")
def check(ok, message):
    if not ok: raise SystemExit("FAIL: " + message)
    print("ok  ", message)
control = dict(re.findall(r"(?m)^([\w-]+): (.*)$", (src / "control").read_text()))
for key in ("Package", "Name", "Version", "Depends"): check(run("dpkg-deb", "-f", deb, key).strip() == control[key], f"{key} = {control[key]}")
check(control["Version"] == re.search(r'RT_VERSION "(.+)"', (src / "Rotor.h").read_text())[1], "code and package versions match")
check(run("dpkg-deb", "-f", deb, "Architecture").strip() == "iphoneos-arm64e", "RootHide architecture")
out = pathlib.Path(tempfile.mkdtemp()); run("dpkg-deb", "-x", deb, out)
lib, bundle = "Library/MobileSubstrate/DynamicLibraries/", "Library/PreferenceBundles/RotorPrefs.bundle/"
files = {str(p.relative_to(out)) for p in out.rglob("*") if p.is_file()}
expected = {lib + "Rotor.dylib", lib + "Rotor.plist", bundle + "RotorPrefs", "Library/PreferenceLoader/Preferences/Rotor.plist"} | {bundle + p.name for p in (src / "prefs/Resources").iterdir()}
check(files == expected, f"exactly the {len(expected)} expected files: {sorted(files ^ expected)}")
check(plistlib.loads((out / lib / "Rotor.plist").read_bytes())["Filter"]["Bundles"] == ["com.apple.springboard"], "loads into SpringBoard only")
root = plistlib.loads((out / bundle / "Root.plist").read_bytes()); code = (src / "RTData.m").read_text(); prefs = (src / "prefs/RTPrefs.m").read_text()
check(all(f'@"{i["key"]}"' in code for i in root["items"] if "key" in i), "every switch is read by the tweak")
check(all(f'- (void){i["action"]} ' in prefs for i in root["items"] if "action" in i), "every button has its action")
for b in (out / lib / "Rotor.dylib", out / bundle / "RotorPrefs"):
    check({"arm64", "arm64e"} <= set(run("lipo", "-archs", b).split()), f"{b.name} has arm64 and arm64e"); check(re.search(r"minos 15\.0", run("vtool", "-show-build", b)) is not None, f"{b.name} runs on iOS 15 and later")
    check("Signature" in subprocess.run(["codesign", "-dvv", str(b)], capture_output=True, text=True).stderr, f"{b.name} is signed")
print("SHA256", hashlib.sha256(deb.read_bytes()).hexdigest(), deb.name, deb.stat().st_size, "bytes")
