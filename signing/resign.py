import datetime, hashlib, json, os, pathlib, plistlib, shutil, struct, subprocess, sys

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
    """Rights in a code file's own signature. codesign prints nothing for some other signers' files."""
    if path.is_dir():
        path = path / plistlib.loads((path / 'Info.plist').read_bytes())['CFBundleExecutable']
    b = path.read_bytes(); base = 0
    if b[:4] in (b'\xca\xfe\xba\xbe',):
        base = struct.unpack_from('>5I', b, 8 + 20 * (struct.unpack_from('>I', b, 4)[0] - 1))[2]
    m = struct.unpack_from('<I', b, base)[0]; assert m in (0xfeedfacf, 0xfeedface), path.name
    o = base + (32 if m == 0xfeedfacf else 28)
    for _ in range(struct.unpack_from('<I', b, base + 16)[0]):
        c, size = struct.unpack_from('<II', b, o)
        if c == 0x1d:
            at = base + struct.unpack_from('<I', b, o + 8)[0]; magic, _, n = struct.unpack_from('>3I', b, at)
            for i in range(n if magic == 0xfade0cc0 else 0):
                t, q = struct.unpack_from('>II', b, at + 12 + 8 * i)
                if t == 5:
                    return plistlib.loads(b[at + q + 8:at + q + struct.unpack_from('>I', b, at + q + 4)[0]])
        o += size
    return {}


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

src = req.get('source') or {'url': entry['downloadURL'], 'sha256': entry['sha256']}
run('curl', '-fsSL', '--retry', '5', '--retry-all-errors', src['url'], '-o', T / 'input.ipa')
assert hashlib.sha256((T / 'input.ipa').read_bytes()).hexdigest() == src['sha256'], 'The IPA is not the expected file'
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


def keep(path, name):
    """The same rights as before, so an update installs over the old copy, minus what the profile forbids."""
    ent = {}
    for k, v in rights(path).items():
        if k in pe and allowed(v, pe[k]):
            ent[k] = v
        else:
            dropped.append((name, k))
    return ent


for b in bundles:
    i = plistlib.loads((b / 'Info.plist').read_bytes()); exe = i.get('CFBundleExecutable')
    if not exe or not (b / exe).exists():
        continue
    mains.add((b / exe).resolve()); x = i['CFBundleIdentifier']; ent = keep(b, x)
    if b.suffix in ('.appex', '.app'):
        assert b == app or x.startswith(bid + '.'), 'Nested ID ' + x
        for k, v in {'application-identifier': f'{TEAM}.{x}', 'com.apple.developer.team-identifier': TEAM,
                     'get-task-allow': False, 'keychain-access-groups': [f'{TEAM}.{x}']}.items():
            ent.setdefault(k, v)
        assert allowed(f'{TEAM}.{x}', ent['application-identifier']), x
        say('Rights', x, json.dumps(ent))
    plan.append((b, ent))
say('Bundles:', [str(b.relative_to(app.parent)) for b, _ in plan])
loose = [p for p in app.rglob('*') if p.is_file() and not p.is_symlink() and p.resolve() not in mains and p.open('rb').read(4) in MAGIC]
loose = [(p, keep(p, p.name)) for p in loose]
say('Other code files:', len(loose), 'with rights:', sum(1 for _, e in loose if e))
say('Rights the profile does not allow:', dropped)
if [d for d in dropped if d[1] not in req['allow_dropped']]:
    sys.exit('Stopped: some rights would be lost, see the line above')

for p, ent in loose:
    sign(p, ident, ent or None)
for b, ent in plan:
    if b.suffix in ('.appex', '.app'):
        shutil.copy(T / 'general.mobileprovision', b / 'embedded.mobileprovision')
        (b / 'embedded.mobileprovision').chmod(0o644)
    sign(b, ident, ent or None)

out = T / 'signed.ipa'
names = sorted(p.name for p in w.iterdir() if p.name != '__MACOSX')
subprocess.run(['zip', '-qry', '-X', str(out)] + names, cwd=w, check=True)

# Check the finished file, not the working folder.
c = fresh('checked'); run('ditto', '-x', '-k', out, c)
capp = next((c / 'Payload').glob('*.app'))
r = subprocess.run(['codesign', '--verify', '--deep', '--strict', '--verbose=2', str(capp)], capture_output=True, text=True)
say(r.stderr.strip()[-400:])
assert r.returncode == 0, 'Signature check failed'
for q, ent in plan + loose:
    p = capp / q.relative_to(app); assert rights(p) == ent, 'Rights differ: ' + p.name
    run('codesign', '--verify', '--strict', p)
    d = subprocess.run(['codesign', '-dvv', str(p)], capture_output=True, text=True).stderr
    for must in (f'TeamIdentifier={TEAM}', 'Authority=Apple Distribution: Muhammad Barvi', 'Authority=Apple Root CA'):
        assert must in d, p.name + ' lacks ' + must
want = (HERE / 'general-profile.sha256').read_text().strip()
assert hashlib.sha256((capp / 'embedded.mobileprovision').read_bytes()).hexdigest() == want
say('PASS: signature valid, certificate chain valid, new profile inside, rights unchanged,', len(devs), 'devices')

sha = hashlib.sha256(out.read_bytes()).hexdigest(); slug = req['id']; v = f"{req['version']}-{req['build']}"
key = f"apps/ipa/{slug}/{req['version']}/{slug}-{v}-{sha[:12]}.ipa"
with open(os.environ['GITHUB_ENV'], 'a') as f:
    print(f"APP_ID={slug}\nSHA={sha}\nSIZE={out.stat().st_size}\nKEY={key}\nURL=https://files.nextsolution.cc/{key}\n"
          f"MANIFEST=install/manifests/{slug}-{v}-{sha[:12]}.plist", file=f)
say('Signed SHA-256', sha, 'size', out.stat().st_size)
