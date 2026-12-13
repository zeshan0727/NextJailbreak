from pathlib import Path
from PIL import Image, ImageDraw
import json
out=Path(__file__).resolve().parent/'Assets.xcassets'
app=out/'AppIcon.appiconset'
app.mkdir(parents=True,exist_ok=True)
im=Image.new('RGB',(1024,1024))
p=im.load()
for y in range(1024):
    for x in range(1024):
        t=(x+y)/2046
        p[x,y]=(int(50+80*t),int(75-26*t),int(185+50*t))
d=ImageDraw.Draw(im)
# Layered build-package glyph
for y in (635,510,385):
    d.line([(235,y),(512,y+142),(789,y),(512,y-142),(235,y)], fill='white',width=35,joint='curve')
d.polygon([(512,140),(626,198),(512,256),(398,198)], fill='white')
im.save(app/'Icon.png')
(out/'Contents.json').write_text(json.dumps({'info':{'author':'xcode','version':1}}))
(app/'Contents.json').write_text(json.dumps({'images':[{'filename':'Icon.png','idiom':'universal','platform':'ios','size':'1024x1024'}],'info':{'author':'xcode','version':1}}))
