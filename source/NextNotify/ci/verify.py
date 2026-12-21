#!/usr/bin/env python3
"""Check the finished Next Notify DEB before it may be published."""
import hashlib, pathlib, plistlib, re, subprocess, sys, tempfile
deb = pathlib.Path(sys.argv[1])
src = pathlib.Path(__file__).resolve().parent.parent
run = lambda *a: subprocess.check_output([str(x) for x in a], text=True, errors="replace")
def check(ok, message):
    if not ok: raise SystemExit("FAIL: " + message)
    print("ok  ", message)
field = lambda name: run("dpkg-deb", "-f", deb, name).strip()
control = dict(re.findall(r"(?m)^([\w-]+): (.*)$", (src / "control").read_text()))
for key in ("Package", "Name", "Version", "Architecture", "Depends", "Conflicts", "Replaces", "Description"):
    check(field(key) == control[key], f"control {key} = {control[key][:60]}")
check("runtime.preferences" not in run("dpkg-deb", "-f", deb), "does not touch the shared Aura Preferences Runtime")
out = pathlib.Path(tempfile.mkdtemp())
run("dpkg-deb", "-x", deb, out)
files = {str(p.relative_to(out)) for p in out.rglob("*") if p.is_file()}
print("\n".join(sorted(files)))
lib, bundle = "Library/MobileSubstrate/DynamicLibraries/", "Library/PreferenceBundles/NextNotifyPrefs.bundle/"
expected = {lib + "NextNotify.dylib", lib + "NextNotify.plist", bundle + "NextNotifyPrefs", "Library/PreferenceLoader/Preferences/NextNotify.plist"}
expected |= {bundle + p.name for p in (src / "prefs/Resources").iterdir()}
check(files == expected, f"exactly the {len(expected)} expected files, no leftovers from the old packages")
check(plistlib.loads((out / lib / "NextNotify.plist").read_bytes())["Filter"]["Bundles"] == ["com.apple.springboard"], "loads into SpringBoard only")
entry = plistlib.loads((out / "Library/PreferenceLoader/Preferences/NextNotify.plist").read_bytes())["entry"]
check(entry["bundle"] == "NextNotifyPrefs" and entry["detail"] == "NNHubController", "one Settings entry opens the hub")
dylib, prefs = out / lib / "NextNotify.dylib", out / bundle / "NextNotifyPrefs"
for binary in (dylib, prefs):
    check({"arm64", "arm64e"} <= set(run("lipo", "-archs", binary).split()), f"{binary.name} has arm64 and arm64e")
    check(run("codesign", "-dv", binary) is not None, f"{binary.name} is signed")
engine, ui = run("strings", "-a", dylib), run("strings", "-a", prefs)
for marker in ("NANNotificationCard", "NGFFloatEngine", "NNCardGlowView", "NextNotifyGlowFollowsCard", f"[Next Notify] {control['Version']} island engine loaded", f"[Next Notify] {control['Version']} glow engine loaded", "attend: clear supported", "previewTapped:", "attendAllTapped:", "NNWireView", "resizePanel:"):
    check(marker in engine, "engine contains " + marker)
for marker in ("NNHubController", "NNIslandController", "NNGlowController", "NNFloatingController", "NGController", "NGFloatingAppsController"):
    check(marker in ui, "settings contain " + marker)
check("Preferences.framework/Preferences" in run("otool", "-L", prefs), "settings link the system Preferences framework")
print("SHA256", hashlib.sha256(deb.read_bytes()).hexdigest(), deb.name, deb.stat().st_size, "bytes")
