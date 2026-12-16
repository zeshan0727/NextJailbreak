from pathlib import Path
import math, struct, zlib
# Original teal chat glyph, generated using standard library. No bundled branding.
w=h=1024
def chunk(name, data):
    return struct.pack(">I", len(data))+name+data+struct.pack(">I",zlib.crc32(name+data)&0xffffffff)
raw=bytearray()
for y in range(h):
    raw.append(0)
    for x in range(w):
        t=(x+y)/2048
        rgb=(int(11+13*t),int(32+67*t),int(52+65*t))
        dx=max(abs(x-512)-205,0);dy=max(abs(y-472)-142,0)
        bubble=dx*dx+dy*dy<=86*86
        tail=605<=y<=765 and 300<=x<=455 and x<=455-(y-605)*0.81
        if bubble or tail:
            rgb=(222,246,247)
        for cx in (375,512,649):
            d=(x-cx)**2+(y-470)**2
            if d<=32**2:rgb=(17,106,123)
        raw.extend(rgb)
out=b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",w,h,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(raw,9))+chunk(b"IEND",b"")
Path("Assets.xcassets/AppIcon.appiconset/icon.png").write_bytes(out)
