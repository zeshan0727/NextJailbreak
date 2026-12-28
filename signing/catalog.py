import json, os, plistlib, sys
from datetime import date
from pathlib import Path

e = os.environ; req = json.loads(Path(sys.argv[1]).read_text())
p = Path('install/apps.json'); d = json.loads(p.read_text())
a = [x for x in d['apps'] if x['id'] == e['APP_ID']]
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
