import json,plistlib,struct,sys,zipfile
def ents(b):
    base=0
    if b[:4]==b'\xca\xfe\xba\xbe':
        base=[struct.unpack_from('>5I',b,8+20*i) for i in range(struct.unpack_from('>I',b,4)[0])][-1][2]
    m=struct.unpack_from('<I',b,base)[0]
    if m not in(0xfeedfacf,0xfeedface): return None
    n=struct.unpack_from('<I',b,base+16)[0]; o=base+(32 if m==0xfeedfacf else 28); r={'sig':False,'enc':0,'ent':None}
    for _ in range(n):
        c,s=struct.unpack_from('<II',b,o)
        if c==0x2c or c==0x21: r['enc']=struct.unpack_from('<I',b,o+16)[0]
        if c==0x1d:
            off=base+struct.unpack_from('<I',b,o+8)[0]; mg,ln,cnt=struct.unpack_from('>3I',b,off)
            if mg==0xfade0cc0:
                r['sig']=True
                for i in range(cnt):
                    t,p=struct.unpack_from('>II',b,off+12+8*i); g,l=struct.unpack_from('>II',b,off+p)
                    if t==0: r['id']=b[off+p+struct.unpack_from('>I',b,off+p+20)[0]:].split(b'\0',1)[0].decode()
                    if t==5: r['ent']=plistlib.loads(b[off+p+8:off+p+l])
                    if t==0x10000: r['cms']=l
        o+=s
    return r
for f in sys.argv[1:]:
    print('##',f); same={}
    with zipfile.ZipFile(f) as z:
        for n in z.namelist():
            b=z.read(n)
            if len(b)>64 and b[:4] in(b'\xcf\xfa\xed\xfe',b'\xca\xfe\xba\xbe'):
                r=ents(b)
                if r: same.setdefault(json.dumps({k:v for k,v in r.items() if k!='id'},default=str,sort_keys=True),[]).append(n.split('.app/')[-1])
        for n in z.namelist():
            if n.count('/')==2 and n.endswith('.app/Info.plist'):
                i=plistlib.loads(z.read(n)); print(sorted(i)); print({k:i.get(k) for k in('CFBundleExecutable','UIFileSharingEnabled','CFBundleURLTypes','DTPlatformName')})
    for k,v in same.items(): print(len(v),v[:6],k.replace('1','I')[:900])
