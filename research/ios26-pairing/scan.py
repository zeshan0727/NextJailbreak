# Search extracted dylibs for Apple Watch pairing markers. Prints text only.
import os, sys
root = sys.argv[1]
markers = {
    'pairing UUID 9AA4730F': [b'9AA4730F-B25C-4CC3-B821-C931559FC196', b'9aa4730f-b25c-4cc3-b821-c931559fc196'],
    'GATT svc D0611E78': [b'D0611E78-BBB4-4591-A5F8-487910AE4366', b'd0611e78-bbb4-4591-a5f8-487910ae4366'],
    'GATT svc 9FA480E0': [b'9FA480E0-4967-4542-9390-D343DC5D04AE', b'9fa480e0-4967-4542-9390-d343dc5d04ae'],
    'GATT chr 8667556C': [b'8667556C-9A37-4C91-84ED-54EE27D90049', b'8667556c-9a37-4c91-84ed-54ee27d90049'],
    'GATT chr AF0BADB1': [b'AF0BADB1-5B99-43CD-917A-A77BC549E3CC', b'af0badb1-5b99-43cd-917a-a77bc549e3cc'],
    'gizmoPairingVersion': [b'gizmoPairingVersion'],
    'isAltAccountGizmo': [b'isAltAccountGizmo'],
    'SuppressUHPConfusion': [b'SuppressUHPConfusion'],
    'networkrelay_pairing': [b'networkrelay_pairing'],
    'EPDiscovererManager': [b'EPDiscovererManager'],
    'EPSagaTransactionExtensiblePairing': [b'EPSagaTransactionExtensiblePairing'],
    'ProximityPairing': [b'ProximityPairing'],
    'FE25 literal': [b'FE25', b'fe25'],
    'maxPairingCompatibilityVersion': [b'maxPairingCompatibilityVersion'],
}
hits = {k: [] for k in markers}
files = 0
for dirpath, _, names in os.walk(root):
    for n in names:
        p = os.path.join(dirpath, n)
        try:
            data = open(p, 'rb').read()
        except OSError:
            continue
        files += 1
        rel = os.path.relpath(p, root)
        for k, pats in markers.items():
            c = sum(data.count(x) for x in pats)
            if c:
                hits[k].append((c, rel))
print(f'Scanned {files} files')
for k, v in hits.items():
    v.sort(reverse=True)
    print(f'\n## {k}: {len(v)} image(s)')
    for c, rel in v[:25]:
        print(f'  {c:5d}  {rel}')
