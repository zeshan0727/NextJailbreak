import struct,zlib,math,pathlib
def png(n,path):
 def chunk(t,d):return struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d)&0xffffffff)
 out=bytearray()
 for y in range(n):
  out.append(0)
  for x in range(n):
   X,Y=x/n,y/n
   bg=(int(28+40*X),int(35+35*Y),int(95+90*X))
   edge=(.26<X<.74 and .26<Y<.74 and (min(X-.26,.74-X,Y-.26,.74-Y)<.035))
   pins=(any(abs(X-k)<.018 for k in (.36,.50,.64)) and (.16<Y<.26 or .74<Y<.84)) or (any(abs(Y-k)<.018 for k in (.36,.50,.64)) and (.16<X<.26 or .74<X<.84))
   bolt=(.39<X<.60 and .34<Y<.56 and X>.69-.59*Y and X<.83-.59*Y) or (.40<X<.61 and .48<Y<.67 and X>.73-.58*Y and X<.85-.58*Y)
   out.extend((235,245,255) if edge or pins or bolt else bg)
 path.write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',n,n,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(out,9))+chunk(b'IEND',b''))
for n,s in [(120,'@2x'),(180,'@3x')]:png(n,pathlib.Path(__file__).parent/'Resources'/('AppIcon60'+s+'.png'))
