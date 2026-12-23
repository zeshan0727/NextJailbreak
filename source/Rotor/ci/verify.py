#!/usr/bin/env python3
"""Check a finished Rotor DEB."""
import hashlib, pathlib, plistlib, re, subprocess, sys, tempfile
deb = pathlib.Path(sys.argv[1]); src = pathlib.Path(__file__).resolve().parent.parent
run = lambda *a: subprocess.check_output([str(x) for x in a], text=True, errors="replace")
def check(ok, message):
    if not ok: raise SystemExit("FAIL: " + message)
    print("ok  ", message)
havoc = deb.name.startswith("RotorHavoc_"); rootless = deb.name.endswith("_Rootless.deb")
control = dict(re.findall(r"(?m)^([\w-]+): (.*)$", (src / ("havoc/control" if havoc else "control")).read_text()))
for key in ("Package", "Name", "Version", "Depends"): check(run("dpkg-deb", "-f", deb, key).strip() == control[key], f"{key} = {control[key]}")
check(control["Version"] == re.search(r'RT_VERSION "(.+)"', (src / "Rotor.h").read_text())[1], "code and package versions match")
check(run("dpkg-deb", "-f", deb, "Architecture").strip() == ("iphoneos-arm64" if rootless else "iphoneos-arm64e"), "rootless package" if rootless else "RootHide package")
out = pathlib.Path(tempfile.mkdtemp()); run("dpkg-deb", "-x", deb, out)
if rootless: out = out / "var/jb"
lib, bundle = "Library/MobileSubstrate/DynamicLibraries/", "Library/PreferenceBundles/RotorPrefs.bundle/"
files = {str(p.relative_to(out)) for p in out.rglob("*") if p.is_file()}
expected = {lib + "Rotor.dylib", lib + "Rotor.plist", bundle + "RotorPrefs", "Library/PreferenceLoader/Preferences/Rotor.plist"} | {bundle + p.name for p in (src / "prefs/Resources").iterdir()}
check(files == expected, f"exactly the {len(expected)} expected files: {sorted(files ^ expected)}")
check(plistlib.loads((out / lib / "Rotor.plist").read_bytes())["Filter"]["Bundles"] == ["com.apple.springboard"], "loads into SpringBoard only")
code = (src / "RTData.m").read_text(); page = (src / "prefs/RTSettings.m").read_text()
check(all(f'@"{k}"' in code for k in re.findall(r'key:@"(\w+)"\]', page)), "every switch in Settings is read by the tweak")
for b in (out / lib / "Rotor.dylib", out / bundle / "RotorPrefs"):
    check({"arm64", "arm64e"} <= set(run("lipo", "-archs", b).split()), f"{b.name} has arm64 and arm64e"); check(re.search(r"minos 15\.0", run("vtool", "-show-build", b)) is not None, f"{b.name} runs on iOS 15 and later")
    check(b.read_bytes().count(bytes.fromhex("fade0cc0")) >= 2, f"{b.name} is signed for both")
engine, ui = (run("strings", "-a", p) for p in (out / lib / "Rotor.dylib", out / bundle / "RotorPrefs"))
if havoc:
    for m in ("license.nextjailbreak.com/v1/check", "com.nextsolution.rotor/license.done"): check(m in engine and m in ui, "both parts have " + m)
    check("UDID and model over HTTPS" in ui, "Settings says what Activate sends")
    for m in ("paypal payment", "paypal receipt", "$1.99", "license/rotor/", "licenses/rotor.json", "githubusercontent", "Buy license"): check(m.lower() not in (engine + ui).lower(), "no trace of our own shop: " + m)
else:
  for m in ("licenses/rotor.json", "nextsolution-license-v1", "com.nextsolution.rotor/license.changed"): check(m in engine, "tweak has " + m)
  for m in ("license/rotor/", "$1.99", "Check activation"): check(m in ui, "settings have " + m)
check(not any("valueForKey:@\"firstObject\"" in p.read_text() for p in [*src.glob("*.m"), *src.glob("prefs/*.m")]), "no list shortcut that crashes on text")      # crashed 1.1.0 test 1
glyphs = next(pathlib.Path("/System/Library").glob("CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist"), None)
if glyphs:      # an icon newer than iOS 15 would be blank there
    known = plistlib.loads(glyphs.read_bytes()); new = {y for y, r in known["year_to_release"].items() if tuple(map(int, r["iOS"].split("."))) > (15, 0)}
    names = set(re.findall(r'@"([a-z0-9.]+)"', "".join(p.read_text() for p in [*src.glob("*.m"), *src.glob("prefs/*.m")]))); late = sorted(n for n in names if known["symbols"].get(n) in new and n not in ("left", "translate"))      # these two are plain words here
    check(not late, f"every icon exists on iOS 15: {late}")
else: print("skip  icon check")
print("SHA256", hashlib.sha256(deb.read_bytes()).hexdigest(), deb.name, deb.stat().st_size, "bytes")
