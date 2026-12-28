# Adds or updates one app in the App Bucket: bucket.py <entry.json> <icon.png>, run in a checkout of main
import hashlib, json, plistlib, sys
from datetime import date
from pathlib import Path

e = json.loads(Path(sys.argv[1]).read_text()); icon = Path(sys.argv[2]).read_bytes(); slug = e['bucket']['id']; title = e['title']
p = Path('install/apps.json'); d = json.loads(p.read_text()); old = [a for a in d['apps'] if a['id'] == slug]
assert len(old) < 2 and all(a['bundleId'] == e['bundleId'] for a in old), 'Another app has this name'
pic = Path(f"install/icons/{slug}-{hashlib.sha256(icon).hexdigest()[:12]}.png"); pic.write_bytes(icon)
url = f"https://files.nextsolution.cc/{e['key']}"; v = Path(f"install/manifests/{e['name'][:-4]}.plist"); image = lambda k: {'kind': k, 'needs-shine': False, 'url': f'https://nextjailbreak.com/{pic}'}
m = {'items': [{'assets': [{'kind': 'software-package', 'url': url}, image('display-image'), image('full-size-image')],
                'metadata': {'bundle-identifier': e['bundleId'], 'bundle-version': e['build'], 'kind': 'software', 'title': title}}]}
v.parent.mkdir(parents=True, exist_ok=True)
for f in (Path(f'install/{slug}.plist'), v):
    f.write_bytes(plistlib.dumps(m, sort_keys=False))
new = {'id': slug, 'name': title, 'version': e['version'], 'build': e['build'], 'platform': 'iPhone', 'minimumOS': e['bucket']['minimumOS'], 'bundleId': e['bundleId'],
       'icon': f'/{pic}', 'manifest': f'/{v}', 'available': True, 'status': 'Ready to install', 'downloadURL': url, 'sha256': e['sha'], 'sizeBytes': e['size'],
       'storage': 'Cloudflare R2', 'duplicateSigned': False, 'tweakCount': 0, 'customIcon': False, 'signedByNextSigner': True}
if old:
    old[0].update(new)
else:
    d['apps'].insert(0, new)
d['updated'] = date.today().isoformat(); p.write_text(json.dumps(d, indent=2, ensure_ascii=False) + '\n')
