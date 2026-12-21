import asyncio,json,sys
from playwright.async_api import async_playwright
import os; URL=os.environ['NA_URL']; PW=os.environ['NA_PASS']
errs=[]
async def main():
  async with async_playwright() as p:
    b=await p.chromium.launch(executable_path='/usr/bin/google-chrome',args=['--no-sandbox'])
    x=await b.new_context(viewport={'width':1400,'height':900},accept_downloads=True); pg=await x.new_page()
    pg.on('pageerror',lambda e:errs.append('PAGEERR '+str(e)[:300])); pg.on('console',lambda m:errs.append('CONSOLE '+m.text[:300]) if m.type=='error' else None)
    await pg.goto(URL); await pg.wait_for_selector('.sign')
    if await pg.locator('#first').count():
        for k,v in dict(user='zeshan0727',first=os.environ['NA_SETUP'],name='Test Admin',a=PW,b=PW).items(): await pg.fill('#'+k,v)
        await pg.click('button[type=submit]')
    else:
        await pg.fill('#user','zeshan0727'); await pg.fill('#pass',PW); await pg.click('button[type=submit]')
    await pg.wait_for_selector('.shell',timeout=30000); await pg.wait_for_timeout(2500); print('signed in:',await pg.locator('.top h1').inner_text())
    await pg.screenshot(path='s1.png')
    async def imp(f):
        await pg.click('.nav button:has-text("Settings")'); await pg.click('button:has-text("Backup and restore")'); await pg.wait_for_selector('button:has-text("Import Windows backup")')
        async with pg.expect_file_chooser() as fc:
            await pg.click('button:has-text("Import Windows backup")')
            try: await pg.click('dialog button:has-text("Import anyway")',timeout=1500)
            except Exception: pass
        await (await fc.value).set_files(f)
    if 'import' in sys.argv:
        for f in ['good.zip']:
            await imp(f)
            try:
                i=pg.locator('dialog input[type=text], dialog input:not([type])').last
                await pg.wait_for_selector('dialog:has-text("Import this backup?")',timeout=6000)
                if await i.count(): 
                    print('confirm text:',(await pg.locator('dialog').last.inner_text())[:300].replace('\n',' | ')); await i.fill('IMPORT') 
                await pg.locator('dialog').last.locator('button').last.click()
            except Exception as e: print(f,'no confirm', str(e)[:80])
            try: await pg.wait_for_selector('dialog:has-text("Import complete")',timeout=90000 if f=='good.zip' else 6000); print(f,(await pg.locator('dialog').last.inner_text()).replace('\n',' | ')); await pg.click('button:has-text("Open nextaccountant")'); await pg.wait_for_timeout(1500)
            except Exception: print(f,'toast:',await pg.locator('.toast').all_inner_texts()); await pg.screenshot(path='s-'+f+'.png')
    if 'walk' in sys.argv:
        names=await pg.locator('.nav button').all_inner_texts()
        for co in ['0','1']:
            await pg.select_option('#company',co); await pg.wait_for_timeout(300)
            for n in names:
                await pg.locator('.nav button',has_text=n).first.click(); await pg.wait_for_timeout(900)
                tabs=pg.locator('.view .tabs button'); k=await tabs.count()
                for t in range(max(1,k)):
                    if k: await tabs.nth(t).click()
                    try: await pg.wait_for_function("!document.querySelector('.view').innerText.includes('Loading…')",timeout=8000)
                    except Exception: errs.append(f'STUCK {n} {t}')
                    await pg.wait_for_timeout(120)
                    txt=await pg.locator('.view').inner_text()
                    if await pg.locator('.view .bad').count() and ('Try again' in txt): errs.append(f'FAIL {n}/{t}: '+txt[:200])
                    if await pg.locator('.toast').count(): errs.append(f'TOAST {n}/{t}: '+str(await pg.locator('.toast').all_inner_texts())); await pg.evaluate("document.querySelectorAll('.toast').forEach(x=>x.remove())")
                    # open "new" dialog
                    nb=pg.locator('.view .bar button.pri:visible')
                    if co=='1' and await nb.count() and n!='Settings':
                        lab=await nb.first.inner_text()
                        if any(lab.startswith(z) for z in ['New','Add']):
                            await nb.first.click(); await pg.wait_for_timeout(900)
                            if not await pg.locator('dialog[open]').count(): errs.append(f'NODIALOG {n}/{t} {lab} '+str(await pg.locator(".toast").all_inner_texts()))
                            while await pg.locator('dialog[open]').count(): await pg.keyboard.press('Escape'); await pg.wait_for_timeout(80); await pg.evaluate("[...document.querySelectorAll('dialog[open]')].forEach(d=>{d.close();d.remove()})")
                            await pg.evaluate("document.querySelectorAll('.toast').forEach(x=>x.remove())")
        print('walked',len(names),'modules')
    await b.close()
  print('\n'.join(dict.fromkeys(errs)) or 'NO ERRORS')
asyncio.run(main())
