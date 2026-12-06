#!/usr/bin/env python3
"""Update only Next Log Collector entry in the existing Sileo index."""
import sys, pathlib, subprocess, hashlib, gzip, bz2, lzma, email.utils, datetime, re
repo, deb, icon = map(pathlib.Path, sys.argv[1:4])
pkg="com.nextjailbreak.nextlogcollector"
version="0.2.0"
arch="iphoneos-arm64e"
dest=repo/"debfiles"/"NextLogCollector_0.2.0_RootHide.deb"
def fields(s):
    return dict(re.findall(r"^([A-Za-z0-9-]+):[ \t]*(.*)$",s,re.M))
control=subprocess.check_output(["dpkg-deb","-f",str(deb)],text=True).strip()
f=fields(control)
assert (f.get("Package"),f.get("Version"),f.get("Architecture"))==(pkg,version,arch)
release=repo/"Release"
release_text=release.read_text()
# Do not invalidate a signed/checksummed index; stop if repo layout changed.
assert not re.search(r"^(MD5Sum|SHA1|SHA256|SHA512):",release_text,re.M)
assert not (repo/"InRelease").exists() and not (repo/"Release.gpg").exists()
index=repo/"Packages"
old=index.read_text().strip().split("\n\n")
kept=[s for s in old if not (fields(s).get("Package")==pkg and fields(s).get("Architecture")==arch)]
data=deb.read_bytes()
dest.parent.mkdir(exist_ok=True)
dest.write_bytes(data)
extra={"Filename":"./"+str(dest.relative_to(repo)),"Size":str(len(data)),"MD5sum":hashlib.md5(data).hexdigest(),"SHA1":hashlib.sha1(data).hexdigest(),"SHA256":hashlib.sha256(data).hexdigest()}
assert not any(k in f for k in extra)
entry=control+"\n"+"\n".join(k+": "+v for k,v in extra.items())
encoded=("\n\n".join(kept+[entry])+"\n\n").encode()
assert sum(fields(s).get("Package")==pkg and fields(s).get("Architecture")==arch for s in encoded.decode().strip().split("\n\n"))==1
index.write_bytes(encoded)
(repo/"Packages.gz").write_bytes(gzip.compress(encoded,mtime=0))
(repo/"Packages.bz2").write_bytes(bz2.compress(encoded))
(repo/"Packages.xz").write_bytes(lzma.compress(encoded))
release.write_text(re.sub(r"^Date:.*$", "Date: "+email.utils.format_datetime(datetime.datetime.now(datetime.timezone.utc),usegmt=True),release_text,flags=re.M))
dep=repo/"depictions"
dep.mkdir(exist_ok=True)
(dep/"nextlogcollector.png").write_bytes(icon.read_bytes())
(dep/"nextlogcollector.html").write_text("""<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="theme-color" content="#081122"><title>Next Log Collector 0.2.0 | Next Jailbreak</title><link rel="stylesheet" href="../site.css"></head><body><main><article class="article"><span class="eyebrow">Next Jailbreak · Developer Utilities</span><img src="nextlogcollector.png" alt="Next Log Collector icon" width="100" height="100" style="border-radius:22px"><h1>Next Log Collector</h1><p class="lead">On-device app and tweak diagnostics, floating console, saved recordings and selected-target runtime UI inspection.</p><div class="card"><h2>Version 0.2.0</h2><p>New Next Jailbreak identity and app icon. Includes automatic capture, issue markers, local log export, and focused Control Center runtime snapshots.</p><h2>Compatibility</h2><p>RootHide, iOS 16.0 and later. Tested on iPhone 14 Pro Max running iOS 16.0; other firmware versions are unverified. Runtime UI diagnostics currently support SpringBoard-hosted tweaks. Review exported logs before sharing.</p><p><a href="https://nextjailbreak.com">Next Jailbreak</a></p></div></article></main></body></html>""")
print("Updated package entry and four index formats; retained",len(kept),"other entries")
