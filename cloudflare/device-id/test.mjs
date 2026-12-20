import worker from './worker.mjs';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';

const env={RETURN_KEY:Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString('base64')};
const origin='https://nextjailbreak.com';
const api='https://device.nextjailbreak.com';
const call=(path,headers={},body)=>worker.fetch(new Request(api+path,{method:body==null?'GET':'POST',headers,body}),env);
const start=async()=> (await call('/start',{origin},'')).headers.get('set-cookie').split(';')[0];
const dir=mkdtempSync(tmpdir()+'/nj-test-');
try{
  execFileSync('openssl',['req','-new','-x509','-nodes','-newkey','rsa:2048','-sha256','-days','1','-subj','/CN=Fixture','-keyout',dir+'/key','-out',dir+'/cert'],{stdio:'ignore'});
  function sign(input){
    return execFileSync('openssl',['cms','-sign','-binary','-signer',dir+'/cert','-inkey',dir+'/key','-nodetach','-outform','DER','-md','sha256'],{input});
  }
  assert.equal((await call('/start',{origin:'https://example.org'},'')).status,403);
  assert.equal((await call('/receive',{},'unsigned')).headers.get('location'),api+'/view/#failed');
  for(const includeSerial of [true,false]){
    const cookie=await start();
    const res=await call('/device.mobileconfig',{cookie});
    assert.equal(res.headers.get('Content-Type'),'application/x-apple-aspen-config');
    const xml=await res.text();
    const p=JSON.parse(execFileSync('python3',['-c','import sys,json,plistlib; print(json.dumps(plistlib.loads(sys.stdin.buffer.read())))'],{input:xml}));
    assert.equal(p.PayloadType,'Profile Service');
    assert.deepEqual(p.PayloadContent.DeviceAttributes,['UDID','SERIAL','PRODUCT','VERSION']);
    assert.equal(p.PayloadContent.URL,api+'/receive');
    const udid='00008120-00123456789ABCDE';
    const payload='<plist version="1.0"><dict><key>CHALLENGE</key><string>'+p.PayloadContent.Challenge+'</string><key>UDID</key><string>'+udid+'</string><key>PRODUCT</key><string>iPhone15,3</string><key>VERSION</key><string>20A362</string>'+(includeSerial?'<key>SERIAL</key><string>EXAMPLE123</string>':'')+'</dict></plist>';
    const raw=sign(payload);
    const url=(await call('/receive',{},raw)).headers.get('location');
    assert.ok(url.startsWith(api+'/view/#result='));
    assert.ok(!url.includes(udid) && !url.includes('EXAMPLE'));
    const ticket=url.split('=')[1];
    const page=await call('/view/');
    assert.match(page.headers.get('content-security-policy'),/frame-ancestors 'none'/);
    const markup=await page.text();
    assert.doesNotMatch(markup,/monetag|quge5|googletagmanager/i);
    const form=markup.match(/<form [^>]*id="renewal"[\s\S]+?<\/form>/)[0];
    assert.match(form,/action="https:\/\/www.paypal.com\/cgi-bin\/webscr"/);
    assert.match(form,/name="custom" value="NJRENEWAL_V1"/);
    assert.doesNotMatch(markup,/\$100\b|renewal budget/i);
    assert.match(markup,/id="device-panel" hidden/);
    assert.match(form,/<dialog id="review-sheet"/);
    assert.deepEqual([...form.matchAll(/name="amount" type="radio" value="([^"]+)"/g)].map(m=>m[1]),['3.00','4.50','7.00','10.00']);
    assert.deepEqual([...form.matchAll(/<data value="([0-9]+)">([^<]+)<\/data>/g)].map(m=>m[2]),['1 Month','3 Months','6 Months','12 Months']);
    assert.doesNotMatch(markup,/% share/);
    assert.doesNotMatch(form,/name="(?:udid|serial|device|product|model)"| checked/);
    assert.match(page.headers.get('content-security-policy'),/form-action https:\/\/www.paypal.com/);
    new Function(markup.match(/<script nonce="[^"]+">([\s\S]+?)<\/script>/)[1]);
    assert.equal((await call('/result',{origin,cookie},ticket)).status,403);
    assert.equal((await call('/result',{origin:api,cookie:await start()},ticket)).status,400);
    assert.equal((await call('/result',{origin:api,cookie},'ABC'+ticket)).status,400);
    const output=await call('/result',{origin:api,cookie},ticket);
    assert.equal(output.headers.has('access-control-allow-origin'),false);
    assert.match(output.headers.get('set-cookie'),/Max-Age=0/);
    assert.deepEqual(await output.json(),{udid,product:'iPhone15,3',serial:includeSerial?'EXAMPLE123':null,build:'20A362'});
    raw[raw.indexOf(udid)]^=1;
    assert.equal((await call('/receive',{},raw)).headers.get('location'),api+'/view/#failed');
    const now=Date.now;
    Date.now=()=>now()+750000;
    assert.equal((await call('/result',{origin:api,cookie},ticket)).status,400);
    assert.equal((await call('/receive',{},sign(payload))).headers.get('location'),api+'/view/#failed');
    Date.now=now;
  }
  console.log('Profile, CMS integrity, partial results, expiry, tampering and browser isolation passed.');
} finally{rmSync(dir,{recursive:true,force:true})}
