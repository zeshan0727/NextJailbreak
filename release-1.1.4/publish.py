from pathlib import Path
from datetime import datetime, timezone
from email.utils import format_datetime
import json, re, html, hashlib, subprocess, shutil, sys
site=Path(sys.argv[1]).resolve()
src=Path(sys.argv[2]).resolve()
deb=Path(sys.argv[3]).resolve()
meta=json.loads((src/'metadata.json').read_text())
slug=meta['slug']; url='https://nextjailbreak.com/'+slug+'/'
now=datetime.now(timezone.utc); stamp=now.isoformat(timespec='seconds'); day=now.date().isoformat()
def write(path,content):
 p=site/path; p.parent.mkdir(parents=True,exist_ok=True); p.write_text(content,encoding='utf-8')
def text(path): return (site/path).read_text(encoding='utf-8')
def add_before(path,anchor,block):
 content=text(path)
 if slug in content:return
 if anchor not in content:raise RuntimeError(f'Missing anchor in {path}')
 write(path,content.replace(anchor,block+anchor,1))
def put_asset(name):
 p=site/'assets/articles/source-media'/name
 p.parent.mkdir(parents=True,exist_ok=True)
 subprocess.run(['rsvg-convert',str(src/name.replace('.png','.svg')),'-o',str(p)],check=True)
put_asset('screenshotframe-1-1-4-cover.png')
put_asset('screenshotframe-1-1-4-settings.png')
write(slug+'/index.html',(src/'article.html').read_text().replace('__PUBLISHED_AT__',stamp))
write('depictions/screenshotframe.html',(src/'depiction.html').read_text())
filename='ScreenshotFrame_1.1.4_RootHide.deb'
target=site/'debfiles'/filename;target.parent.mkdir(exist_ok=True);shutil.copyfile(deb,target)
binary=target.read_bytes()
fields=subprocess.check_output(['dpkg-deb','-f',str(target)],text=True).strip()
assert re.search(r'^Package: com\.nextjailbreak\.screenshotframe$',fields,re.M)
assert re.search(r'^Version: 1\.1\.4$',fields,re.M)
assert re.search(r'^Architecture: iphoneos-arm64e$',fields,re.M)
for field in ('Filename','Size','MD5sum','SHA1','SHA256','Depiction','Icon'):
 fields=re.sub(r'^'+field+r':.*\n?', '',fields,flags=re.M)
stanza=fields.strip()+'\n'+f'Filename: ./debfiles/{filename}\nSize: {len(binary)}\nMD5sum: {hashlib.md5(binary).hexdigest()}\nSHA1: {hashlib.sha1(binary).hexdigest()}\nSHA256: {hashlib.sha256(binary).hexdigest()}\nDepiction: https://nextjailbreak.com/depictions/screenshotframe.html\nIcon: https://nextjailbreak.com/CydiaIcon.png'
rows=[s.strip() for s in re.split(r'\n\s*\n',text('Packages')) if s.strip()]
# Preserve unrelated packages, and do not remove another architecture if subsequently introduced.
rows=[s for s in rows if not (re.search(r'^Package: com\.nextjailbreak\.screenshotframe$',s,re.M) and re.search(r'^Architecture: iphoneos-arm64e$',s,re.M))]
write('Packages','\n\n'.join(rows+[stanza])+'\n')
release=text('Release')
m=re.search(r'^Version: (\d+)\.(\d+)\.(\d+)$',release,re.M)
if m:release=re.sub(r'^Version: .*$',f'Version: {m[1]}.{m[2]}.{int(m[3])+1}',release,flags=re.M)
release=re.sub(r'^Date: .*$', 'Date: '+format_datetime(now,usegmt=True),release,flags=re.M)
write('Release',release)
t=html.escape(meta['title']);d=html.escape(meta['description']);image='/'+meta['image'];link='/'+slug+'/'
card=f'<article class="content-card has-visual">\n<div class="card-meta"><span class="tag">Individual Tweak Update</span><span class="tag">Next Jailbreak · RootHide</span></div>\n<a class="card-media" href="{link}" aria-label="Open {t}"><img src="{image}" alt="ScreenshotFrame illustrated device framing" width="1600" height="900" loading="lazy"></a>\n<h3>{t}</h3><p>{d}</p><a class="card-link" href="{link}">Read article →</a>\n</article>\n          '
for path,section in [('index.html','id="latest"'),('tutorials/index.html','id="verified-articles"'),('tutorials.html','id="verified-articles"')]:
 s=text(path)
 if slug not in s:
  offset=s.index('<article class="content-card',s.index(section))
  write(path,s[:offset]+card+s[offset:])
archive=f'<li class="archive-item" data-archive-entry><a href="{link}">{t}</a><p><span>Individual Tweak Update</span> · <time datetime="{day}">{day}</time></p><p>{d}</p></li>\n'
add_before('articles/index.html','<li class="archive-item" data-archive-entry>',archive)
item=f'<item>\n      <title>{t}</title>\n      <link>{url}</link>\n      <guid isPermaLink="true">{url}</guid>\n      <pubDate>{format_datetime(now,usegmt=True)}</pubDate>\n      <description>{d}</description>\n      <category>Individual Tweak Update</category>\n    </item>\n    '
add_before('feed.xml','<item>',item)
add_before('sitemap.xml','</urlset>',f'  <url><loc>{url}</loc><lastmod>{day}</lastmod><changefreq>monthly</changefreq><priority>0.8</priority></url>\n')
registry=json.loads(text('automation/published-articles.json'))
meta.update(published_at=stamp,modified_at=stamp,article_sha256=hashlib.sha256((site/slug/'index.html').read_bytes()).hexdigest(),media_sha256=hashlib.sha256((site/meta['image']).read_bytes()).hexdigest())
registry['entries']=[e for e in registry['entries'] if e.get('href','').strip('/')!=slug]
registry['entries'].insert(0,meta);registry['updated_at']=stamp
write('automation/published-articles.json',json.dumps(registry,ensure_ascii=False,indent=2)+'\n')
# Verify the exact package and public article pointers before committing.
assert hashlib.sha256(deb.read_bytes()).hexdigest()==hashlib.sha256(target.read_bytes()).hexdigest()
assert text('Packages').count('Filename: ./debfiles/'+filename)==1
for p in ('index.html','tutorials/index.html','tutorials.html','articles/index.html','feed.xml','sitemap.xml','automation/published-articles.json'):
 assert slug in text(p), p
from xml.etree import ElementTree
ElementTree.parse(site/'feed.xml');ElementTree.parse(site/'sitemap.xml')
for p in [slug+'/index.html','depictions/screenshotframe.html']:
 assert '__PUBLISHED_AT__' not in text(p)
print('Package and article validation passed; package SHA256='+hashlib.sha256(binary).hexdigest())
