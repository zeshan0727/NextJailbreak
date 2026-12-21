import asyncio,json,zipfile,hashlib,sqlite3,io,os
from playwright.async_api import async_playwright
import os; URL=os.environ['NA_URL']; PW=os.environ['NA_PASS']; errs=[]
open('inv.pdf','wb').write(open('t.db','rb').read()[:0]+b'%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 300]>>endobj\ntrailer<</Size 4/Root 1 0 R>>\n%%EOF')
async def main():
  async with async_playwright() as p:
    b=await p.chromium.launch(executable_path='/usr/bin/google-chrome',args=['--no-sandbox'])
    x=await b.new_context(viewport={'width':1400,'height':900},accept_downloads=True); pg=await x.new_page()
    pg.on('pageerror',lambda e:errs.append('PAGEERR '+str(e)[:300]))
    await pg.goto(URL); await pg.wait_for_selector('#user'); await pg.fill('#user','zeshan0727'); await pg.fill('#pass',PW); await pg.click('button[type=submit]'); await pg.wait_for_selector('.shell'); await pg.wait_for_timeout(1500)
    api='''async([p,b,m])=>{const r=await fetch('/api/'+p,{method:m||(b===null?'GET':'POST'),headers:{'Content-Type':'application/json'},body:b===null?undefined:JSON.stringify(b)});let t=await r.text();try{t=JSON.parse(t)}catch{};return[r.status,t]}'''
    A=lambda p,b=None,m=None: pg.evaluate(api,[p,b,m])
    E=await A('list',{'table':'Entities'}); print('entities',E[0],[ (e['Id'],e['Name']) for e in E[1]])
    await pg.select_option('#company','1'); await pg.wait_for_timeout(300)
    async def nav(n,t=None):
        await pg.locator('.nav button',has_text=n).first.click(); await pg.wait_for_timeout(2000)
        if t: await pg.locator('.view .tabs button',has_text=t).first.click(); await pg.wait_for_timeout(2000)
    async def shot(n): await pg.wait_for_timeout(1800); await pg.screenshot(path=f'sh-{n}.png')
    await nav('Dashboard'); await shot('dash')
    await nav('Payments'); await shot('pay')
    await pg.locator('.view .bar button.pri').first.click(); await pg.wait_for_timeout(1800); await shot('voucher')
    print('voucher form:',(await pg.locator('dialog').last.inner_text())[:600].replace('\n',' | '))
    for lab,v in [('Pay to','Web Vendor'),('Payee','Web Vendor'),('Amount','1,234.50'),('Particulars','Web test')]:
        f=pg.locator('dialog label.f',has=pg.locator('span',has_text=lab)).locator('input,textarea')
        if await f.count(): await f.first.fill(v)
    fi=pg.locator('dialog input[type=file]')
    if await fi.count(): await fi.first.set_input_files('inv.pdf')
    pops=[]; x.on('page',lambda q:pops.append(q)); dl=[]; pg.on('download',lambda d:dl.append(d))
    await pg.locator('dialog button.pri').last.click(); await pg.wait_for_timeout(3500); await shot('aftersave')
    print('toasts',await pg.locator('.toast').all_inner_texts(),'popups',[q.url[:40] for q in pops],'downloads',[d.suggested_filename for d in dl])
    v=await A('list',{'table':'PaymentVouchers','order':'Id','desc':True,'limit':1}); print('voucher row',{k:v[1][0][k] for k in ['Id','VoucherNo','VoucherDate','Payee','Amount','RecordId']} if v[1] else v)
    vid=v[1][0]['Id']
    await pg.evaluate("[...document.querySelectorAll('dialog[open]')].forEach(d=>{d.close();d.remove()})")
    f=await A('list',{'table':'PaymentVoucherFiles','order':'Id','desc':True,'limit':1}); print('files',f[1]); f=f[1][0]; pp=await pg.evaluate("async p=>{const r=await fetch('/api/file?p='+encodeURIComponent(p));return [r.status,[...new Uint8Array(await r.arrayBuffer())]]}",f['PackagePdf'] or f['VoucherPdf']); open('v.pdf','wb').write(bytes(pp[1])); print('pdf',pp[0],len(pp[1]))
    for _ in range(1):
        await nav('Payments'); await pg.locator('.view tbody tr').first.click(); await pg.wait_for_timeout(1800); await pg.locator('dialog label.f',has=pg.locator('span',has_text='Payee')).locator('input').first.fill('Web Vendor Two'); await A('save',{'ops':[{'op':'update','table':'PaymentVouchers','key':{'Id':vid},'data':{'Amount':999}}]}); await pg.locator('dialog button.pri').last.click(); await pg.wait_for_timeout(2500); print('conflict toast',await pg.locator('.toast').all_inner_texts()); await pg.evaluate("[...document.querySelectorAll('dialog[open]')].forEach(d=>{d.close();d.remove()})")
    print('stale edit', await A('save',{'ops':[{'op':'update','table':'PaymentVouchers','key':{'Id':vid},'data':{'Payee':'X'},'base':{'Payee':'Someone else'}}]}))
    print('lock', await A('save',{'ops':[{'op':'upsert','table':'PeriodLocks','on':['EntityId','Year','Month'],'data':{'EntityId':1,'Year':2025,'Month':11,'IsLocked':1,'LockedAt':'x','LockedBy':'t'}}]}))
    print('insert into locked', await A('save',{'ops':[{'op':'insert','table':'PaymentVouchers','data':{'EntityId':1,'RecordId':'L1','VoucherNo':'L1','VoucherDate':'05-Nov-2025','Payee':'p','Amount':1}}]}))
    print('sql injection name', await A('list',{'table':'WebUsers'}), await A('list',{'table':'Entities; drop'}), await A('list',{'table':'Entities','order':'Id;--'}))
    print('users', await A('users'))
    # viewer
    k=await pg.evaluate("async()=>{const c=await import('/core.js');return c.stretch('viewer1','Temporary-Pass-12345')}")
    print('add viewer', await A('users',{'username':'viewer1','name':'V','role':'viewer','key':k}))
    y=await b.new_context(); q=await y.new_page(); await q.goto(URL); await q.wait_for_selector('#user')
    print('anon', await q.evaluate(api,['list',{'table':'Entities'},None]), await q.evaluate(api,['file?p=Data/Payments/invoice%20one.pdf',None,None]), await q.evaluate(api,['blob?sha='+'0'*64,None,None]))
    await q.fill('#user','viewer1'); await q.fill('#pass','Temporary-Pass-12345'); await q.click('button[type=submit]'); await q.wait_for_selector('#old',timeout=15000); print('must change shown; api before change:', await q.evaluate(api,['list',{'table':'Entities'},None]))
    for i,v2 in dict(old='Temporary-Pass-12345',a='Viewer-Own-Pass-9876',b='Viewer-Own-Pass-9876').items(): await q.fill('#'+i,v2)
    await q.click('button[type=submit]'); await q.wait_for_selector('.shell',timeout=15000)
    print('viewer write', await q.evaluate(api,['save',{'ops':[{'op':'insert','table':'Entities','data':{'Name':'z'}}]},None]), await q.evaluate(api,['save',{'ops':[{'op':'delete','table':'PaymentVouchers','key':{'Id':1}}]},None]), await q.evaluate(api,['wipe',{},None]), await q.evaluate(api,['users',None,None]), await q.evaluate(api,['index',None,None]))
    # cross-origin
    import urllib.request
    # backup, download
    await nav('Settings','Backup and restore'); await pg.click('button:has-text("Back up now")'); await pg.wait_for_timeout(6000); await shot('backup')
    await nav('Settings','Backup and restore')
    async with pg.expect_download(timeout=60000) as d: await pg.locator('button:has-text("Download")').first.click()
    await (await d.value).save_as('out.zip'); z=zipfile.ZipFile('out.zip'); print('zip test',z.testzip(),z.namelist()); m=json.loads(z.read('V6_BACKUP_MANIFEST.json'))
    print('hash ok',all(hashlib.sha256(z.read(f['Path'])).hexdigest().upper()==f['Sha256'] for f in m['Files']))
    open('o.db','wb').write(z.read('Data/AccountantsNext.db')); a=sqlite3.connect('t.db'); o=sqlite3.connect('o.db'); print(o.execute('pragma integrity_check').fetchone(),o.execute('pragma foreign_key_check').fetchall())
    df=[]
    for (t,) in a.execute("select name from sqlite_master where type='table' and name not like 'sqlite%'"):
        ra=a.execute(f'select * from {t}').fetchall(); ro=o.execute(f'select * from {t}').fetchall()
        if ra!=ro: df.append((t,len(ra),len(ro), len(set(ra)-set(ro))))
    print('tables that differ after edits:',df); print('extra tables', [t for (t,) in o.execute("select name from sqlite_master where type='table'") if t.startswith('Web')])
    # restore first
    await pg.wait_for_timeout(1800); await pg.locator('.view button:has-text("Restore")').last.click(); await pg.wait_for_timeout(1800); dg=pg.locator('dialog[open]').last; print('restore dlg',(await dg.inner_text())[:200].replace('\n',' | ')); i=dg.locator('input'); 
    if await i.count(): await i.first.fill('RESTORE')
    import time; t0=time.time(); await dg.locator('button').last.click(); await pg.wait_for_selector('.toast:has-text("Backup restored"), .toast.err',timeout=240000); print('restore took',round(time.time()-t0),'s',await pg.locator('.toast').all_inner_texts()); await pg.wait_for_timeout(2000); v=await A('list',{'table':'PaymentVouchers','order':'Id','desc':True,'limit':1}); assert v[1][0]['VoucherNo'].endswith('899'), 'restore did not go back: '+v[1][0]['VoucherNo']; print('after restore last voucher',v[1][0]['VoucherNo'],await pg.locator('.toast').all_inner_texts()); await shot('restored')
    await b.close()
  print('\n'.join(dict.fromkeys(errs)) or 'NO PAGE ERRORS')
asyncio.run(main())
