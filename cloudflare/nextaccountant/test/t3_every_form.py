import asyncio
from playwright.async_api import async_playwright
import os; URL=os.environ['NA_URL']; PW=os.environ['NA_PASS']; errs=[]
from PIL import Image
Image.new('RGB',(600,300),(200,220,240)).save('scan.jpg')
import subprocess
async def main():
  async with async_playwright() as p:
    b=await p.chromium.launch(executable_path='/usr/bin/google-chrome',args=['--no-sandbox'])
    x=await b.new_context(viewport={'width':1400,'height':900}); pg=await x.new_page()
    pg.on('pageerror',lambda e:errs.append('PAGEERR '+str(e)[:300]))
    await pg.goto(URL); await pg.wait_for_selector('#user'); await pg.fill('#user','zeshan0727'); await pg.fill('#pass',PW); await pg.click('button[type=submit]'); await pg.wait_for_selector('.shell'); await pg.wait_for_timeout(1500)
    await pg.select_option('#company','1'); await pg.wait_for_timeout(1500)
    clean="()=>{document.querySelectorAll('dialog').forEach(d=>{try{d.close()}catch{};d.remove()});document.querySelectorAll('.toast').forEach(t=>t.remove())}"
    ser=0
    async def fill(d):
        nonlocal ser
        for f in await d.locator('label.f').all():
            if not await f.is_visible(): continue
            lab=(await f.locator('span').first.inner_text()) if await f.locator('span').count() else ''
            c=f.locator('input,select,textarea').first
            if not await c.count() or await c.is_disabled(): continue
            tag=await c.evaluate('e=>e.tagName'); ty=await c.evaluate('e=>e.type'); val=await c.input_value() if ty not in('checkbox','file') else 'x'
            ser+=1
            if tag=='SELECT':
                if not val:
                    o=await c.locator('option').evaluate_all('o=>o.map(x=>x.value).filter(x=>x)')
                    if o: await c.select_option(o[0])
            elif ty=='checkbox' or val: pass
            elif ty=='date': await c.fill('2026-12-10')
            elif ty=='datetime-local': await c.fill('2026-12-10T10:00')
            elif ty=='number': await c.fill('5')
            elif await c.get_attribute('inputmode')=='decimal': await c.fill('150.75')
            elif 'email' in lab.lower(): await c.fill('a@b.co')
            elif 'currency' in lab.lower(): await c.fill('QAR')
            else: await c.fill(f'Test value {ser}')
        for z in await d.locator('button:has-text("Add file"),button:has-text("Choose file"),button:has-text("Replace")').all():
            try:
                async with pg.expect_file_chooser(timeout=2000) as fc: await z.click()
                await (await fc.value).set_files('scan.jpg')
            except Exception as e: errs.append('no chooser '+str(e)[:60])
    for n in await pg.locator('.nav button').all_inner_texts():
        if n=='Settings': continue
        await pg.locator('.nav button',has_text=n).first.click(); await pg.wait_for_timeout(1800); k=await pg.locator('.view .tabs button').count()
        for t in range(max(1,k)):
            if k: await pg.locator('.view .tabs button').nth(t).click(); await pg.wait_for_timeout(1500)
            tn=await pg.locator('.view .tabs button').nth(t).inner_text() if k else ''
            nb=pg.locator('.view .bar button.pri:visible')
            if not await nb.count(): continue
            lab=await nb.first.inner_text()
            if not lab.startswith(('New','Add')): print(f'{n}/{tn}: skip "{lab}"'); continue
            before=await pg.locator('.view tbody tr').count(); await nb.first.click(); await pg.wait_for_timeout(1800); d=pg.locator('dialog[open]').last
            if not await d.count(): print(f'{n}/{tn}: NO DIALOG',await pg.locator('.toast').all_inner_texts()); await pg.evaluate(clean); continue
            await fill(d); sv=d.locator('footer button.pri').last
            if not await sv.count(): print(f'{n}/{tn}: no save button'); await pg.evaluate(clean); continue
            await sv.click(); await pg.wait_for_timeout(1500); ts=await pg.locator('.toast').all_inner_texts(); er=await pg.locator('.toast.err').count()
            await pg.evaluate(clean); after=await pg.locator('.view tbody tr').count(); res='ERR' if er else 'ok'
            # reopen and edit
            ed=''
            if after>before or (after and not er):
                try:
                    await pg.locator('.view tbody tr').first.click(position={'x':5,'y':5}); await pg.wait_for_timeout(1800); d=pg.locator('dialog[open]').last
                    if await d.count():
                        s2=d.locator('footer button.pri').last
                        if await s2.count() and (await s2.inner_text())=='Save': await s2.click(); await pg.wait_for_timeout(1200); ed='edit ' + ('ERR '+str(await pg.locator('.toast').all_inner_texts()) if await pg.locator('.toast.err').count() else 'ok')
                        else: ed='opens'
                    else: ed='no detail '+str(await pg.locator('.toast').all_inner_texts())
                except Exception as e: ed='edit exc '+str(e)[:100]
            await pg.evaluate(clean); print(f'{n}/{tn}: {res} {before}->{after} {ts if er else ""} {ed}')
    # voucher with attachment
    await pg.locator('.nav button',has_text='Payments').first.click(); await pg.wait_for_timeout(2000)
    A='''async([p,b])=>{const r=await fetch('/api/'+p,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(b)});return r.json()}'''
    f=(await pg.evaluate(A,['list',{'table':'PaymentVoucherFiles','order':'PaymentVoucherId','desc':True,'limit':1}]))[0]; print(f['VoucherPdf'],f['PackagePdf'])
    by=await pg.evaluate("async p=>[...new Uint8Array(await(await fetch('/api/file?p='+encodeURIComponent(p))).arrayBuffer())]",f['PackagePdf'] or f['VoucherPdf']); open('v.pdf','wb').write(bytes(by))
    await b.close()
  print('\n'.join(dict.fromkeys(errs)) or 'NO PAGE ERRORS')
asyncio.run(main())
