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
    return plistlib.loads(run('openssl', 'cms', '-verify', '-inform', 'DER', '-noverify', '-in', path))


def code(path):
    """Each architecture of a code file: (bytes, {slot: blob})."""
    if path.is_dir():
        path = path / plistlib.loads((path / 'Info.plist').read_bytes())['CFBundleExecutable']
    b = path.read_bytes(); parts = [b]
    if b[:4] == b'\xca\xfe\xba\xbe':
        parts = []
        for i in range(struct.unpack_from('>I', b, 4)[0]):
            _, _, off, size, _ = struct.unpack_from('>5I', b, 8 + 20 * i); parts.append(b[off:off + size])
    out = []
    for a in parts:
        m = struct.unpack_from('<I', a)[0]; assert m in (0xfeedfacf, 0xfeedface), path.name
        o = 32 if m == 0xfeedfacf else 28; blobs = {}
        for _ in range(struct.unpack_from('<I', a, 16)[0]):
            c, size = struct.unpack_from('<II', a, o)
            if c == 0x1d:
                at = struct.unpack_from('<I', a, o + 8)[0]; magic, _, n = struct.unpack_from('>3I', a, at)
                for i in range(n if magic == 0xfade0cc0 else 0):
                    t, q = struct.unpack_from('>II', a, at + 12 + 8 * i)
                    blobs[t] = a[at + q:at + q + struct.unpack_from('>I', a, at + q + 4)[0]]
            o += size
        out.append((a, blobs))
    return out


def rights(path):
    blobs = code(path)[-1][1]
    return plistlib.loads(blobs[5][8:]) if 5 in blobs else {}


def check(path, team, certs, bundle=None):
    """Check a code file the way iOS does: every page, every sealed part, and the certificate chain."""
    for a, blobs in code(path):
        assert 0 in blobs and 0x10000 in blobs, 'Not signed: ' + path.name
        for slot, cd in blobs.items():
            if slot != 0 and not 0x1000 <= slot < 0x1005:
                continue
            ver, _, hashes, _, special, pages, limit = struct.unpack_from('>7I', cd, 8)
            size, kind, _, shift = struct.unpack_from('4B', cd, 36)
            h = (lambda d: hashlib.new({1: 'sha1', 2: 'sha256'}[kind], d).digest()[:size])
            at = (lambda i: cd[hashes + i * size:hashes + (i + 1) * size])
            page = 1 << shift; assert pages == -(-limit // page), path.name
            for i in range(pages):
                assert at(i) == h(a[i * page:min((i + 1) * page, limit)]), f'Page {i} differs: {path.name}'
            sealed = {2: blobs.get(2), 5: blobs.get(5), 7: blobs.get(7)}
            if bundle:
                sealed[1] = (bundle / 'Info.plist').read_bytes(); sealed[3] = (bundle / '_CodeSignature/CodeResources').read_bytes()
            for n, d in sealed.items():
                if d is not None:
                    assert n <= special and at(-n) == h(d), f'Sealed part {n} differs: {path.name}'
            assert cd[struct.unpack_from('>I', cd, 48)[0]:].split(b'\0', 1)[0].decode() == team, path.name
        (T / 'cd.bin').write_bytes(blobs[0]); (T / 'sig.der').write_bytes(blobs[0x10000][8:])
        run('openssl', 'cms', '-verify', '-inform', 'DER', '-in', T / 'sig.der', '-content', T / 'cd.bin', '-binary', '-CAfile', T / 'apple.pem',
            '-purpose', 'any', '-ignore_critical', '-signer', T / 'signer.pem', '-out', '/dev/null')
        assert hashlib.sha1(run('openssl', 'x509', '-in', T / 'signer.pem', '-outform', 'DER')).hexdigest() in certs, path.name


def check_files(b):
    exe = plistlib.loads((b / 'Info.plist').read_bytes())['CFBundleExecutable']
    listed = plistlib.loads((b / '_CodeSignature/CodeResources').read_bytes())['files2']
    for n, e in listed.items():
        if isinstance(e, dict) and 'symlink' in e:
            continue
        assert e['hash2'] == hashlib.sha256((b / n).read_bytes()).digest(), 'Changed after signing: ' + n
    files = {str(p.relative_to(b)) for p in b.rglob('*') if p.is_file() and not p.is_symlink()}
    extra = {n for n in files - set(listed) - {exe, 'Info.plist', 'PkgInfo', '_CodeSignature/CodeResources'} if not n.endswith(('.DS_Store', 'locversion.plist'))}
    assert not extra, 'Not covered by the signature: ' + str(sorted(extra)[:5])
    return len(listed)


def allowed(value, by):
    if isinstance(by, list):
        return all(any(allowed(v, b) for b in by) for v in (value if isinstance(value, list) else [value]))
    if isinstance(by, str) and by.endswith('*'):
        return isinstance(value, str) and value.startswith(by[:-1])
    return value == by


req = json.loads((HERE / 'request.json').read_text())
listed = json.loads(pathlib.Path('site/install/apps.json').read_text())['apps']; add = req.get('new')
entry = [a for a in listed if a['id'] == req['id']]
if add:  # a new entry, signed under its own bundle ID
    bid = add['bundleId']; original = add['originalId']; src = req['source']
    assert not entry and bid.lower() not in {a['bundleId'].lower() for a in listed}, 'Already on the App Bucket'
else:
    assert len(entry) == 1 and (entry[0]['version'], str(entry[0]['build'])) == (req['version'], req['build']), 'App Bucket entry changed'
    entry = entry[0]; bid = original = entry['bundleId']
    src = req.get('source') or {'url': entry['downloadURL'], 'sha256': entry['sha256']}
run('curl', '-fsSL', '--retry', '5', '--retry-all-errors', src['url'], '-o', T / 'input.ipa')
assert hashlib.sha256((T / 'input.ipa').read_bytes()).hexdigest() == src['sha256'], 'The IPA is not the expected file'
w = fresh('unpacked'); run('unzip', '-q', T / 'input.ipa', '-d', w)
apps = list((w / 'Payload').glob('*.app')); assert len(apps) == 1
app = apps[0]; info = plistlib.loads((app / 'Info.plist').read_bytes())
assert (info['CFBundleIdentifier'], info['CFBundleShortVersionString'], str(info['CFBundleVersion'])) == (original, req['version'], req['build'])
say('App', info.get('CFBundleDisplayName'), bid, req['version'], req['build'], 'min iOS', info.get('MinimumOSVersion'))

new = profile(T / 'general.mobileprovision'); pe = new['Entitlements']
now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
assert new['TeamIdentifier'] == [TEAM] and new['ExpirationDate'] > now
assert allowed(f'{TEAM}.{bid}', pe['application-identifier'])
certs = {hashlib.sha1(c).hexdigest() for c in new['DeveloperCertificates']}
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
    if b.suffix in ('.appex', '.app') and (x + '.').startswith(original + '.'):
        x = bid + x[len(original):]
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

out = T / 'signed.ipa'; extra = []
if add:  # without this the engine writes the profile's wildcard rights
    assert sum(b.suffix in ('.appex', '.app') for b, _ in plan) == 1, 'App extensions need their own rights'
    (T / 'rights.plist').write_bytes(plistlib.dumps(plan[-1][1])); extra = ['-e', str(T / 'rights.plist')]
r = subprocess.run([os.environ['ZSIGN'], '-f', '-k', str(T / 'sign.p12'), '-p', os.environ['P12_PASSWORD'], '-m', str(T / 'general.mobileprovision'),
                    *extra, '-b', bid, '-z', '6', '-o', str(out), str(T / 'input.ipa')], capture_output=True, text=True)
if r.returncode or not out.exists():
    say(r.stdout[-1500:], r.stderr[-500:]); sys.exit('Signing failed')

# Check the finished file.
c = fresh('checked'); run('unzip', '-q', out, '-d', c)
capp = next((c / 'Payload').glob('*.app')); sealed = 0
for q, ent in plan + loose:
    p = capp / q.relative_to(app); assert rights(p) == ent, 'Rights differ: ' + p.name
    check(p, TEAM, certs, p if p.is_dir() else None)
    if p.is_dir():
        sealed += check_files(p)
a, z = ({str(p.relative_to(x)) for p in x.rglob('*') if '_CodeSignature' not in p.parts} for x in (app, capp))
a |= {'embedded.mobileprovision'}  # an unsigned original has none
assert a == z, sorted(a ^ z)[:5]
i = plistlib.loads((capp / 'Info.plist').read_bytes()); assert i == {**info, 'CFBundleIdentifier': bid}, 'App details changed'
say('Checked', len(plan) + len(loose), 'code files and', sealed, 'sealed files')
want = (HERE / 'general-profile.sha256').read_text().strip()
assert hashlib.sha256((capp / 'embedded.mobileprovision').read_bytes()).hexdigest() == want
say('PASS: signature valid, certificate chain valid, new profile inside, rights unchanged,', len(devs), 'devices')

sha = hashlib.sha256(out.read_bytes()).hexdigest(); slug = req['id']; v = f"{req['version']}-{req['build']}"
key = f"apps/ipa/{slug}/{req['version']}/{slug}-{v}-{sha[:12]}.ipa"
with open(os.environ['GITHUB_ENV'], 'a') as f:
    print(f"APP_ID={slug}\nSHA={sha}\nSIZE={out.stat().st_size}\nKEY={key}\nURL=https://files.nextsolution.cc/{key}\n"
          f"MANIFEST=install/manifests/{slug}-{v}-{sha[:12]}.plist\nMIN_OS={info['MinimumOSVersion']}", file=f)
say('Signed SHA-256', sha, 'size', out.stat().st_size)
