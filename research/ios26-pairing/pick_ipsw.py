# Pick the newest iOS 26.x IPSW for a device from api.ipsw.me and print GitHub env lines.
import json, sys
d = json.load(open(sys.argv[1]))
fws = [f for f in d.get('firmwares', []) if str(f.get('version', '')).startswith('26.')]
if not fws:
    sys.exit('no iOS 26 firmware listed')
key = lambda f: tuple(int(x) for x in f['version'].split('.') if x.isdigit())
f = max(fws, key=key)
print(f"IPSW_URL={f['url']}")
print(f"IPSW_VER={f['version']}")
print(f"IPSW_BUILD={f['buildid']}")
