from pathlib import Path
import shutil
import sys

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
print(f"Embedded share extension: {destination}")
