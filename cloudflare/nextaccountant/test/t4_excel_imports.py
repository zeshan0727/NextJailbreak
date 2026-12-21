import asyncio
from playwright.async_api import async_playwright
import os; URL=os.environ['NA_URL']; PW=os.environ['NA_PASS']; errs=[]
async def main():
  async with async_playwright() as p:
    b=await p.chromium.launch(executable_path='/usr/bin/google-chrome',args=['--no-sandbox'])
    x=await b.new_context(viewport={'width':1400,'height':900}); pg=await x.new_page()
    pg.on('pageerror',lambda e:errs.append('PAGEERR '+str(e)[:300]))
    await pg.goto(URL); await pg.wait_for_selector('#user'); await pg.fill('#user','zeshan0727'); await pg.fill('#pass',PW); await pg.click('button[type=submit]'); await pg.wait_for_selector('.shell'); await pg.wait_for_timeout(1500)
    await pg.select_option('#company','1'); await pg.select_option('#month','11'); await pg.wait_for_timeout(1800)
    clean="()=>{document.querySelectorAll('dialog').forEach(d=>{try{d.close()}catch{};d.remove()});document.querySelectorAll('.toast').forEach(t=>t.remove())}"
    for n,t,lab,f in [('HR','Payroll','Import payroll','pay.xlsx'),('HR','Provisions','Import provisions','prov.xlsx'),('Bank Reconciliation',None,'Upload bank','bank.xlsx'),('Manager Reporting','Trial balances','Import Xero','tb.xlsx'),('Cost Calculator','Calculations','Upload sold','sales.xlsx')]:
        await pg.locator('.nav button',has_text=n).first.click(); await pg.wait_for_timeout(2000)
        if t: await pg.locator('.view .tabs button',has_text=t).first.click(); await pg.wait_for_timeout(2000)
        async with pg.expect_file_chooser() as fc: await pg.locator('.view button',has_text=lab).first.click()
        await (await fc.value).set_files(f); await pg.wait_for_timeout(2500)
        for step in range(4):
            d=pg.locator('dialog[open]').last; ts=await pg.locator('.toast').all_inner_texts()
            if not await d.count(): print(f'== {n}: closed; toast',ts,'rows',await pg.locator('.view tbody tr').count()); break
            print(f'== {n} step {step}:',(await d.inner_text())[:700].replace('\n',' | '),'TOAST',ts); await pg.screenshot(path=f'sx-{f[:-5]}-{step}.png')
            fb=d.locator('footer button.pri:visible')
            if not await fb.count(): break
            await fb.last.click(); await pg.wait_for_timeout(2000)
        else: print('still open', await pg.locator('.toast').all_inner_texts())
        await pg.evaluate(clean)
        r=pg.locator('.view tbody tr')
        if await r.count():
            await r.first.click(position={'x':6,'y':6}); await pg.wait_for_timeout(1200); d=pg.locator('dialog[open]').last
            if await d.count(): print('   OPEN:',(await d.inner_text())[:500].replace('\n',' | ')); await pg.screenshot(path=f'sx-{f[:-5]}-open.png')
            await pg.evaluate(clean)
    await b.close()
  print('\n'.join(dict.fromkeys(errs)) or 'NO PAGE ERRORS')
asyncio.run(main())
