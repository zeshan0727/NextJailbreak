#!/usr/bin/env python3
"""Check a finished Next Alerts DEB."""
import hashlib, pathlib, plistlib, re, subprocess, sys, tempfile
deb = pathlib.Path(sys.argv[1]); src = pathlib.Path(__file__).resolve().parent.parent
run = lambda *a: subprocess.check_output([str(x) for x in a], text=True, errors="replace")
def check(ok, message):
    if not ok: raise SystemExit("FAIL: " + message)
    print("ok  ", message)
control = dict(re.findall(r"(?m)^([\w-]+): (.*)$", (src / "control").read_text()))
for key in ("Package", "Name", "Version", "Depends"): check(run("dpkg-deb", "-f", deb, key).strip() == control[key], f"{key} = {control[key]}")
rootless = deb.name.endswith("_Rootless.deb"); kind = "Rootless" if rootless else "RootHide"
check(run("dpkg-deb", "-f", deb, "Architecture").strip() == ("iphoneos-arm64" if rootless else "iphoneos-arm64e"), kind + " architecture")
out = pathlib.Path(tempfile.mkdtemp()); run("dpkg-deb", "-x", deb, out)
if rootless: check({p.name for p in out.iterdir()} == {"var"} and {p.name for p in (out / "var").iterdir()} == {"jb"}, "everything installs under /var/jb"); out = out / "var/jb"
lib, bundle = "Library/MobileSubstrate/DynamicLibraries/", "Library/PreferenceBundles/NextAlertsPrefs.bundle/"
files = {str(p.relative_to(out)) for p in out.rglob("*") if p.is_file()}
expected = {lib + "NextAlerts.dylib", lib + "NextAlerts.plist", bundle + "NextAlertsPrefs", "Library/PreferenceLoader/Preferences/NextAlerts.plist"} | {bundle + p.name for p in (src / "prefs/Resources").iterdir()}
check(files == expected, f"exactly the {len(expected)} expected files: {sorted(files ^ expected)}")
check(plistlib.loads((out / lib / "NextAlerts.plist").read_bytes())["Filter"]["Bundles"] == ["com.apple.springboard"], "loads into SpringBoard only")
for b in (out / lib / "NextAlerts.dylib", out / bundle / "NextAlertsPrefs"):
    check({"arm64", "arm64e"} <= set(run("lipo", "-archs", b).split()), f"{b.name} has arm64 and arm64e")
    check(re.search(r"minos 15\.0", run("vtool", "-show-build", b)) is not None, f"{b.name} runs on iOS 15 and later")
load = run("otool", "-l", out / lib / "NextAlerts.dylib"); check(("/var/jb" in load) == rootless, "library search paths match " + kind)
engine = run("strings", "-a", out / lib / "NextAlerts.dylib")
for m in ("SBFLockScreenDateView", "CSProminentDisplayView", "CSQuickActionsView", "_UIStatusBar", "CSTeachableMomentsContainerView"): check(m not in engine, "leaves NextLock's " + m + " alone")
print("SHA256", hashlib.sha256(deb.read_bytes()).hexdigest(), deb.name, deb.stat().st_size, "bytes")
