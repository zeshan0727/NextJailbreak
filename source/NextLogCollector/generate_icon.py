#!/usr/bin/env python3
"""Deterministic opaque Next Jailbreak diagnostic icon; standard library only."""
import math, struct, zlib, sys
from pathlib import Path
N=1024
def segment(x,y,a,b):
    dx,dy=b[0]-a[0],b[1]-a[1]
    t=max(0,min(1,((x-a[0])*dx+(y-a[1])*dy)/(dx*dx+dy*dy)))
    return math.hypot(x-a[0]-t*dx,y-a[1]-t*dy)
def mix(a,b,t):
    return tuple(round(u+(v-u)*max(0,min(1,t))) for u,v in zip(a,b))
def chunk(k,d):
    return struct.pack(">I",len(d))+k+d+struct.pack(">I",zlib.crc32(k+d)&0xffffffff)
def draw(path):
    rows=bytearray()
    # Dark navy glass, cyan N monogram, green diagnostic waveform.
    logo=[(290,655),(290,300),(565,655),(565,300)]
    wave=[(190,758),(340,758),(410,702),(480,800),(550,733),(620,758),(835,758)]
    for y in range(N):
        rows.append(0)
        for x in range(N):
            glow=max(0,1-math.hypot(x-500,y-350)/720)
            c=mix((8,17,34),(19,57,85),glow)
            r=math.hypot(x-512,y-496)
            if 355<r<365:c=mix(c,(51,106,141),.55)
            if 228<x<628 and 245<y<710:
                d=min(segment(x,y,a,b) for a,b in zip(logo,logo[1:]))
                c=mix(c,(89,227,246),max(0,min(1,39-d)))
            if 150<x<875 and 665<y<835:
                d=min(segment(x,y,a,b) for a,b in zip(wave,wave[1:]))
                c=mix(c,(91,255,183),max(0,min(1,15-d)))
            d=math.hypot(x-730,y-330)
            c=mix(c,(100,255,183),max(0,min(1,32-d)))
            rows.extend(c)
    data=b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",N,N,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(rows,9))+chunk(b"IEND",b"")
    Path(path).write_bytes(data)
draw(sys.argv[1])
