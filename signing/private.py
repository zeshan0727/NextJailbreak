# Signs one private app that arrives encrypted. Nothing about the app is written to the log.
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



box = T / 'box'; req = json.loads((box / 'request.json').read_text()); bid = req['bundleId']; folder = req['folder']
assert len(folder) >= 32 and folder.isalnum(), 'Folder name'
w = fresh('unpacked'); run('unzip', '-q', box / 'app.ipa', '-d', w)
apps = list((w / 'Payload').glob('*.app')); assert len(apps) == 1
app = apps[0]; info = plistlib.loads((app / 'Info.plist').read_bytes())
assert (info['CFBundleIdentifier'], info['CFBundleShortVersionString'], str(info['CFBundleVersion'])) == (bid, req['version'], req['build']), 'Not the expected app'
new = profile(T / 'general.mobileprovision'); pe = new['Entitlements']
now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
assert new['TeamIdentifier'] == [TEAM] and new['ExpirationDate'] > now
assert allowed(f'{TEAM}.{bid}', pe['application-identifier'])
certs = {hashlib.sha1(c).hexdigest() for c in new['DeveloperCertificates']}
kinds = ('.appex', '.app', '.framework')
bundles = sorted([p.parent for p in app.rglob('Info.plist') if p.parent.suffix in kinds], key=lambda p: -len(p.parts))
assert bundles == [app], 'Only one bundle is expected'
want = rights(app); assert want and all(k in pe and allowed(v, pe[k]) for k, v in want.items()), 'Rights the profile does not allow'
out = T / 'signed.ipa'; (T / 'rights.plist').write_bytes(plistlib.dumps(want))
r = subprocess.run([os.environ['ZSIGN'], '-f', '-k', str(T / 'sign.p12'), '-p', os.environ['P12_PASSWORD'], '-m', str(T / 'general.mobileprovision'),
                    '-e', str(T / 'rights.plist'), '-z', '9', '-o', str(out), str(box / 'app.ipa')], capture_output=True, text=True)
if r.returncode or not out.exists():
    sys.exit('Signing failed')
c = fresh('checked'); run('unzip', '-q', out, '-d', c); capp = next((c / 'Payload').glob('*.app'))
got = rights(capp); assert got == want, ('Rights differ', sorted(k for k in set(got) | set(want) if got.get(k) != want.get(k)))
check(capp, TEAM, certs, capp); sealed = check_files(capp)
assert plistlib.loads((capp / 'Info.plist').read_bytes()) == info, 'App details changed'
assert hashlib.sha256((capp / 'embedded.mobileprovision').read_bytes()).hexdigest() == (HERE / 'general-profile.sha256').read_text().strip()
say('PASS: signature and certificate chain valid,', sealed, 'sealed files,', len(new['ProvisionedDevices']), 'devices, until', new['ExpirationDate'].date())

if req.get('bucket'):  # for the App Bucket: the usual public place, and the details bucket.py needs for the entry
    sha = hashlib.sha256(out.read_bytes()).hexdigest(); slug = req['bucket']['id']; name = f"{slug}-{req['version']}-{req['build']}-{sha[:12]}.ipa"
    (T / 'entry.json').write_text(json.dumps({**req, 'sha': sha, 'size': out.stat().st_size, 'name': name, 'key': f"apps/ipa/{slug}/{req['version']}/{name}"}))
    sys.exit()

d = fresh('publish'); base = f"https://files.nextsolution.cc/apps/private/{folder}"; name = f"{req['file']}-{req['version']}-{req['build']}.ipa"
shutil.copy(out, d / name)
(d / 'manifest.plist').write_bytes(plistlib.dumps({'items': [{'assets': [{'kind': 'software-package', 'url': f'{base}/{name}'}], 'metadata': {'bundle-identifier': bid, 'bundle-version': req['version'], 'kind': 'software', 'title': req['title']}}]}))
(d / 'index.html').write_text((box / 'install.html').read_text().replace('__MANIFEST__', f'{base}/manifest.plist').replace('__IPA__', f'{base}/{name}'))
(T / 'where.txt').write_text(f'{folder}\n{name}\n')
