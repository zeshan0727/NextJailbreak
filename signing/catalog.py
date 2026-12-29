import hashlib, json, os, plistlib, sys
from datetime import date
from pathlib import Path

e = os.environ; req = json.loads(Path(sys.argv[1]).read_text())
p = Path('install/apps.json'); d = json.loads(p.read_text())
a = [x for x in d['apps'] if x['id'] == e['APP_ID']]
new = req.get('new')
if new:  # add the entry; the lines below fill in the file
    assert not a and new['bundleId'].lower() not in {x['bundleId'].lower() for x in d['apps']}, 'Already on the App Bucket'
    raw = (Path(sys.argv[1]).parent / new['icon']).read_bytes()
    icon = f"/install/icons/{e['APP_ID']}-{hashlib.sha256(raw).hexdigest()[:12]}.png"; Path(icon[1:]).write_bytes(raw)
    a = [dict(id=e['APP_ID'], name=new['name'], version=req['version'], build=req['build'], platform='iPhone', minimumOS=f"iOS {e['MIN_OS']}+",
              bundleId=new['bundleId'], icon=icon, manifest='', available=True, status='', downloadURL='', sha256='', sizeBytes=0,
              storage='Cloudflare R2', duplicateSigned=False, tweakCount=0, customIcon=False, signedByNextSigner=True)]
    d['apps'].insert(0, a[0]); image = {'needs-shine': False, 'url': 'https://nextjailbreak.com' + icon}
    Path(f"install/{e['APP_ID']}.plist").write_bytes(plistlib.dumps({'items': [{
        'assets': [{'kind': 'software-package', 'url': ''}, {'kind': 'display-image', **image}, {'kind': 'full-size-image', **image}],
        'metadata': {'bundle-identifier': new['bundleId'], 'bundle-version': req['build'], 'kind': 'software', 'title': new['name']}}]}, sort_keys=False))
assert len(a) == 1 and (a[0]['version'], str(a[0]['build'])) == (req['version'], req['build']), 'Entry changed meanwhile'
a = a[0]; pp = Path(f"install/{e['APP_ID']}.plist"); m = plistlib.loads(pp.read_bytes()); i = m['items'][0]
assert i['metadata']['bundle-identifier'] == a['bundleId']
next(x for x in i['assets'] if x['kind'] == 'software-package')['url'] = e['URL']
v = Path(e['MANIFEST']); v.parent.mkdir(parents=True, exist_ok=True)
for f in (pp, v):
    f.write_bytes(plistlib.dumps(m, sort_keys=False))
a.update(manifest='/' + str(v), downloadURL=e['URL'], sha256=e['SHA'], sizeBytes=int(e['SIZE']),
         available=True, status='Ready to install', signedByNextSigner=True)
d['updated'] = date.today().isoformat()
p.write_text(json.dumps(d, indent=2, ensure_ascii=False) + '\n')
print(a['name'])
