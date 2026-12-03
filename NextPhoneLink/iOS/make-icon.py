import math,struct,zlib
from pathlib import Path
N=1024
def clamp(x):return min(1,max(0,x))
def rr(x,y,l,t,r,b,rad):
    cx=max(l+rad-x,0,x-r+rad);cy=max(t+rad-y,0,y-b+rad)
    return clamp(rad-math.hypot(cx,cy)+0.5)
def line(x,y,a,b,c,d,w):
    vx=c-a;vy=d-b
    k=clamp(((x-a)*vx+(y-b)*vy)/(vx*vx+vy*vy))
    return clamp(w/2-math.hypot(x-a-k*vx,y-b-k*vy)+0.5)
def mix(base,over,a):return tuple(int(v+(w-v)*a) for v,w in zip(base,over))
rows=[]
for y in range(N):
    row=bytearray()
    for x in range(N):
        v=(x+y)/2048
        color=(int(25+20*v),int(66+37*v),int(157+62*v))
        if 120<x<905 and 200<y<810:
            # Desktop and phone outlines, with bright cyan screens.
            a=rr(x,y,325,238,876,653,46);color=mix(color,(244,249,255),a)
            a=rr(x,y,350,263,851,628,29);color=mix(color,(40,87,182),a)
            a=rr(x,y,573,650,628,736,14);color=mix(color,(244,249,255),a)
            a=rr(x,y,480,716,721,751,17);color=mix(color,(244,249,255),a)
            a=rr(x,y,146,361,402,785,50);color=mix(color,(245,250,255),a)
            a=rr(x,y,170,385,378,761,31);color=mix(color,(26,70,160),a)
            a=rr(x,y,239,397,309,414,8);color=mix(color,(245,250,255),a)
            a=rr(x,y,230,733,318,743,5);color=mix(color,(245,250,255),a)
            # Bidirectional sync arrows.
            for seg in [(438,398,720,398),(720,398,660,338),(720,398,660,458),(720,525,438,525),(438,525,498,465),(438,525,498,585)]:
                color=mix(color,(135,236,255),line(x,y,*seg,23))
        row.extend(color)
    rows.append(b'\0'+row)
def chunk(typ,data):return struct.pack('>I',len(data))+typ+data+struct.pack('>I',zlib.crc32(typ+data)&0xffffffff)
p=Path(__file__).parent/'Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png'
p.write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',N,N,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(b''.join(rows),9))+chunk(b'IEND',b''))
