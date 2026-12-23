"""Writes manifest.plist and install.html for an over-the-air install."""
import os, plistlib, sys, urllib.parse

out, name, base = sys.argv[1:]
plistlib.dump({"items": [{"assets": [{"kind": "software-package", "url": f"{base}/{name}.ipa"}],
                          "metadata": {"bundle-identifier": "com.nextsolution.nextwatchlink", "bundle-version": os.environ["VERSION"],
                                       "kind": "software", "title": "NextWatch Link"}}]}, open(f"{out}/manifest.plist", "wb"))
go = "itms-services://?action=download-manifest&url=" + urllib.parse.quote(f"{base}/manifest.plist", safe="")
open(f"{out}/install.html", "w").write(f"""<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex,nofollow"><title>Install NextWatch Link</title>
<style>body{{font:17px/1.5 -apple-system,system-ui,sans-serif;background:#0e121c;color:#fff;text-align:center;padding:56px 24px;margin:0}}a.b{{display:inline-block;background:#2f6fe4;color:#fff;padding:14px 32px;border-radius:14px;text-decoration:none;font-weight:600;margin:18px}}a{{color:#a9c1f0}}p{{color:#c2c9d6;max-width:30em;margin:1em auto}}</style></head>
<body><h1>NextWatch Link</h1><p>Version {os.environ["VERSION"]} ({os.environ["GITHUB_RUN_NUMBER"]})</p><a class="b" href="{go}">Install</a><br><a href="{base}/{name}.ipa">Download the IPA</a>
<p>Open this page in Safari on the iPhone your watch is paired with. If the app isn't on the watch after a minute, open the Watch app, scroll to NextWatch Link and tap Install.</p></body></html>""")
