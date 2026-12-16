import struct,zlib,pathlib
def chunk(t,d):
 return struct.pack(">I",len(d))+t+d+struct.pack(">I",zlib.crc32(t+d)&0xffffffff)
for n,s in [(60,""),(120,"@2x"),(180,"@3x")]:
 rows=[]
 for y in range(n):
  row=bytearray([0])
  for x in range(n):
   a,b=x*80/n,y*80/n
   frame=(12<a<68 and (17<b<20 or 60<b<63)) or (17<b<63 and (12<a<15 or 65<a<68))
   mark=(23<a<35 and abs(b-(28+a-23))<2.2) or (23<a<35 and abs(b-(52-a+23))<2.2) or (42<a<58 and abs(b-52)<2)
   row.extend((101,230,165) if frame or mark else (16,18,24))
  rows.append(row)
 data=b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",n,n,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(b"".join(rows)))+chunk(b"IEND",b"")
 pathlib.Path("SettingsApp/Resources/AppIcon"+s+".png").write_bytes(data)
