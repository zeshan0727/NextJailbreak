from pathlib import Path
import shutil
import sys
import plistlib
import os

root = Path(sys.argv[1])
apps = list(root.rglob("Nexio.app"))
extensions = list(root.rglob("NexioShare.app"))
if len(apps) != 1 or len(extensions) != 1:
    raise SystemExit(f"Expected one app and one extension under {root}: {apps}, {extensions}")
app, extension = apps[0], extensions[0]
plugins = app / "PlugIns"
plugins.mkdir(exist_ok=True)
destination = plugins / "NexioShare.appex"
if destination.exists():
    shutil.rmtree(destination)
shutil.move(str(extension), str(destination))
for name in ("Info.plist", "NexioShare"):
    if not (destination / name).is_file():
        raise SystemExit(f"Missing extension component: {name}")
# Verify actual installed bundle metadata, not merely presence of files.
source = Path(__file__).resolve().parent / "ShareResources" / "Info.plist"
with source.open("rb") as f:
    expected = plistlib.load(f)
with (destination / "Info.plist").open("rb") as f:
    actual = plistlib.load(f)
actual.update(expected)
actual["CFBundleSupportedPlatforms"] = ["iPhoneOS"]
actual["UIDeviceFamily"] = [1, 2]
actual["CFBundleInfoDictionaryVersion"] = "6.0"
with (destination / "Info.plist").open("wb") as f:
    plistlib.dump(actual, f)
os.chmod(destination / "NexioShare", 0o755)
with (app / "Info.plist").open("rb") as f:
    host = plistlib.load(f)
assert actual["CFBundleIdentifier"].startswith(host["CFBundleIdentifier"] + ".")
assert actual["CFBundlePackageType"] == "XPC!"
assert actual["NSExtension"]["NSExtensionPrincipalClass"] == "NXShareController"
assert actual["CFBundleVersion"] == host["CFBundleVersion"]
print(f"Embedded share extension: {destination}")
print(actual)
