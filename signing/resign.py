import datetime, hashlib, json, os, pathlib, plistlib, shutil, subprocess, sys

T = pathlib.Path(os.environ['RUNNER_TEMP']); TEAM = 'T52CDY8W32'
HERE = pathlib.Path(__file__).parent
MAGIC = {b'\xcf\xfa\xed\xfe', b'\xce\xfa\xed\xfe', b'\xca\xfe\xba\xbe', b'\xca\xfe\xba\xbf'}


def say(*a):  # the runner masks the digit one, so show it another way
    print(' '.join(map(str, a)).replace('1', 'I'), flush=True)


def run(*a, **k):
    r = subprocess.run([str(x) for x in a], capture_output=True, **k)
    if r.returncode:
        say(r.stderr.decode(errors='replace')[-600:]); sys.exit('Failed: ' + str(a[0]))
    return r.stdout


def fresh(name):
    d = T / name; d.mkdir(); return d


def profile(path):
    return plistlib.loads(run('security', 'cms', '-D', '-i', path))


def rights(path):
    r = subprocess.run(['codesign', '-d', '--entitlements', '-', '--xml', str(path)], capture_output=True)
    return plistlib.loads(r.stdout) if r.stdout.strip() else {}


def allowed(value, by):
    if isinstance(by, list):
        return all(any(allowed(v, b) for b in by) for v in (value if isinstance(value, list) else [value]))
    if isinstance(by, str) and by.endswith('*'):
        return isinstance(value, str) and value.startswith(by[:-1])
    return value == by


def sign(path, ident, ent=None):
    a = ['codesign', '--force', '--sign', ident, '--keychain', os.environ['KEYCHAIN'], '--timestamp=none', '--generate-entitlement-der']
    if ent is not None:
        f = T / 'ent.plist'; f.write_bytes(plistlib.dumps(ent)); a += ['--entitlements', str(f)]
    r = subprocess.run(a + [str(path)], capture_output=True, text=True)
    if r.returncode:
        say(r.stderr); sys.exit('codesign failed: ' + path.name)


req = json.loads((HERE / 'request.json').read_text())
entry = [a for a in json.loads(pathlib.Path('site/install/apps.json').read_text())['apps'] if a['id'] == req['id']]
assert len(entry) == 1 and (entry[0]['version'], str(entry[0]['build'])) == (req['version'], req['build']), 'App Bucket entry changed'
entry = entry[0]; bid = entry['bundleId']

run('curl', '-fsSL', '--retry', '5', '--retry-all-errors', entry['downloadURL'], '-o', T / 'input.ipa')
assert hashlib.sha256((T / 'input.ipa').read_bytes()).hexdigest() == entry['sha256'], 'Current IPA does not match the catalog'
w = fresh('unpacked'); run('ditto', '-x', '-k', T / 'input.ipa', w)
apps = list((w / 'Payload').glob('*.app')); assert len(apps) == 1
app = apps[0]; info = plistlib.loads((app / 'Info.plist').read_bytes())
assert (info['CFBundleIdentifier'], info['CFBundleShortVersionString'], str(info['CFBundleVersion'])) == (bid, req['version'], req['build'])
say('App', info.get('CFBundleDisplayName'), bid, req['version'], req['build'], 'min iOS', info.get('MinimumOSVersion'))

new = profile(T / 'general.mobileprovision'); pe = new['Entitlements']
now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
assert new['TeamIdentifier'] == [TEAM] and new['ExpirationDate'] > now
assert allowed(f'{TEAM}.{bid}', pe['application-identifier'])
ident = os.environ['IDENTITY']
assert ident.upper() in {hashlib.sha1(c).hexdigest().upper() for c in new['DeveloperCertificates']}, 'Certificate is not in the profile'
devs = new['ProvisionedDevices']; op = app / 'embedded.mobileprovision'
short = lambda ds: [d[:8] + '..' + d[-4:] for d in ds]
if op.exists():
    old = profile(op); od = set(old.get('ProvisionedDevices', []))
    say('Old profile', old['Name'], old['TeamIdentifier'], 'expires', old['ExpirationDate'].date(), 'devices', len(od), 'all devices', old.get('ProvisionsAllDevices'))
    say('Devices added since:', short(d for d in devs if d not in od), 'gone:', len(od - set(devs)))
say('New profile', new['Name'], new['UUID'], 'expires', new['ExpirationDate'].date(), 'devices', len(devs))
a19 = [d for d in devs if d.startswith('00008150-')]; assert a19, 'No A19 iPhone in the profile'
say('A19 iPhones (iPhone 17 family) in the profile:', short(a19))

# Bundles, deepest first; the app itself is last.
kinds = ('.appex', '.app', '.framework', '.xctest')
bundles = sorted([p.parent for p in app.rglob('Info.plist') if p.parent.suffix in kinds], key=lambda p: -len(p.parts))
mains, plan, dropped = set(), [], []
for b in bundles:
    i = plistlib.loads((b / 'Info.plist').read_bytes()); exe = i.get('CFBundleExecutable')
    if not exe or not (b / exe).exists():
        continue
    mains.add((b / exe).resolve()); ent = None
    if b.suffix in ('.appex', '.app'):
        x = i['CFBundleIdentifier']; assert b == app or x.startswith(bid + '.'), 'Nested ID ' + x
        ent = {'application-identifier': f'{TEAM}.{x}', 'com.apple.developer.team-identifier': TEAM,
               'get-task-allow': False, 'keychain-access-groups': [f'{TEAM}.{x}']}
        if b != app:
            ent['keychain-access-groups'].append(f'{TEAM}.{bid}')
        o = rights(b); say('Rights before', x, json.dumps(o, default=str))
        for k, v in o.items():
            if k in ent:
                continue
            if k in pe and allowed(v, pe[k]):
                ent[k] = v
            else:
                dropped.append((x, k))
        bad = [k for k, v in ent.items() if not allowed(v, pe.get(k))]
        assert not bad, bad
    plan.append((b, ent))
say('Bundles:', [str(b.relative_to(app.parent)) for b, _ in plan])
loose = [p for p in app.rglob('*') if p.is_file() and not p.is_symlink() and p.resolve() not in mains and p.open('rb').read(4) in MAGIC]
say('Other code files:', len(loose), [str(p.relative_to(app)) for p in loose][:40])
say('Rights the profile does not allow:', dropped)
if [d for d in dropped if d[1] not in req['allow_dropped']]:
    sys.exit('Stopped: some rights would be lost, see the line above')

for p in loose:
    sign(p, ident)
for b, ent in plan:
    if ent is not None:
        shutil.copy(T / 'general.mobileprovision', b / 'embedded.mobileprovision')
        (b / 'embedded.mobileprovision').chmod(0o644)
    sign(b, ident, ent)

out = T / 'signed.ipa'
names = sorted(p.name for p in w.iterdir() if p.name != '__MACOSX')
subprocess.run(['zip', '-qry', '-X', str(out)] + names, cwd=w, check=True)

# Check the finished file, not the working folder.
c = fresh('checked'); run('ditto', '-x', '-k', out, c)
capp = next((c / 'Payload').glob('*.app'))
r = subprocess.run(['codesign', '--verify', '--deep', '--strict', '--verbose=2', str(capp)], capture_output=True, text=True)
say(r.stderr.strip()[-400:])
assert r.returncode == 0, 'Signature check failed'
for p in [capp / b.relative_to(app) for b, _ in plan] + [capp / p.relative_to(app) for p in loose]:
    run('codesign', '--verify', '--strict', p)
    d = subprocess.run(['codesign', '-dvv', str(p)], capture_output=True, text=True).stderr
    for must in (f'TeamIdentifier={TEAM}', 'Authority=Apple Distribution: Muhammad Barvi', 'Authority=Apple Root CA'):
        assert must in d, p.name + ' lacks ' + must
want = (HERE / 'general-profile.sha256').read_text().strip()
assert hashlib.sha256((capp / 'embedded.mobileprovision').read_bytes()).hexdigest() == want
got = rights(capp); assert got['application-identifier'] == f'{TEAM}.{bid}' and got['get-task-allow'] is False
say('Rights after', json.dumps(got))
say('PASS: signature valid, certificate chain valid, new profile inside,', len(devs), 'devices')

sha = hashlib.sha256(out.read_bytes()).hexdigest(); slug = req['id']; v = f"{req['version']}-{req['build']}"
key = f"apps/ipa/{slug}/{req['version']}/{slug}-{v}-{sha[:12]}.ipa"
with open(os.environ['GITHUB_ENV'], 'a') as f:
    print(f"APP_ID={slug}\nSHA={sha}\nSIZE={out.stat().st_size}\nKEY={key}\nURL=https://files.nextsolution.cc/{key}\n"
          f"MANIFEST=install/manifests/{slug}-{v}-{sha[:12]}.plist", file=f)
say('Signed SHA-256', sha, 'size', out.stat().st_size)
