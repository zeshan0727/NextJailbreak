#!/usr/bin/env python3
"""Build-only verification of RootHide signature normalization."""
import hashlib
import pathlib
import struct
import subprocess
import sys
import tempfile

probe, executable = sys.argv[1:]
original = bytearray(pathlib.Path(executable).read_bytes())

def inspect(path):
    return subprocess.check_output([probe, str(path)], text=True).strip().splitlines()

base = inspect(executable)
assert len(base) >= 2 and len(base[0]) == 64
ncmds = struct.unpack_from("<I", original, 16)[0]
off = 32
brand_offsets = []
signature = None
for _ in range(ncmds):
    cmd, length = struct.unpack_from("<II", original, off)
    if cmd == 0x19 and original[off+8:off+16] == b"__TEXT\0\0":
        brand_offsets = [off+16, off+72+24]
    elif cmd == 0x1d:
        signature = struct.unpack_from("<II", original, off+8)
    off += length
assert len(brand_offsets) == 2 and signature
sig, siglen = signature
assert struct.unpack_from(">I", original, sig)[0] == 0xfade0cc0
count = struct.unpack_from(">I", original, sig+8)[0]
directories = []
for i in range(count):
    typ, rel = struct.unpack_from(">II", original, sig+12+i*8)
    if typ != 0 and not 0x1000 <= typ <= 0x1005:
        continue
    cd = sig+rel
    hash_off = struct.unpack_from(">I", original, cd+16)[0]
    limit = struct.unpack_from(">I", original, cd+32)[0]
    size, typ, _, shift = struct.unpack_from("BBBB", original, cd+36)
    directories.append((cd+hash_off, size, typ, min(limit, 1<<shift)))
assert directories

def rehash_first_pages(data):
    for offset, size, typ, n in directories:
        alg = {1: hashlib.sha1, 2: hashlib.sha256, 3: hashlib.sha256, 4: hashlib.sha384}[typ]
        data[offset:offset+size] = alg(data[:n]).digest()[:size]

with tempfile.TemporaryDirectory() as directory:
    root = pathlib.Path(directory)
    branded = bytearray(original)
    # Emulate the actual RootHide first-section branding and page hash update.
    branded[brand_offsets[1]:brand_offsets[1]+8] = bytes.fromhex("583412fedcba9876")
    rehash_first_pages(branded)
    p = root/"branded"
    p.write_bytes(branded)
    after = inspect(p)
    assert after[0] == base[0], "RootHide branding should preserve normalized identity"
    assert not set(base[1:]).intersection(after[1:]), "Branded kernel hashes must differ"
    # An unrelated executable modification must not be normalized away.
    modified = bytearray(branded)
    modified[off+16] ^= 1
    rehash_first_pages(modified)
    p = root/"modified"
    p.write_bytes(modified)
    assert inspect(p)[0] != base[0], "Unexpected code changes must not authenticate"
    # An inconsistent page digest may never be accepted as a validated directory.
    bad = bytearray(branded)
    for offset, size, typ, n in directories:
        bad[offset] ^= 1
    p = root/"bad"
    p.write_bytes(bad)
    assert subprocess.run([probe,str(p)],capture_output=True).returncode != 0
print("Identity verification fixtures passed: original, branded, unrelated edit, invalid page digest.")
