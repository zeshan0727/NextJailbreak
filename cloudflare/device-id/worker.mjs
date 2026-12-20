import view from './generated-view.mjs';
import * as asn1 from 'asn1js';
import * as pki from 'pkijs';

const SITE = 'https://nextjailbreak.com';
const API = 'https://device.nextjailbreak.com';
const COOKIE = '__Host-nj_lookup';
const headers = {
  'Cache-Control':'private, no-store, max-age=0', 'Referrer-Policy':'no-referrer',
  'X-Content-Type-Options':'nosniff', 'X-Robots-Tag':'noindex',
  'Content-Security-Policy':"default-src 'none'; frame-ancestors 'none'",
};
const cors={
  'Access-Control-Allow-Origin':SITE, 'Access-Control-Allow-Credentials':'true',
  'Access-Control-Allow-Methods':'POST, OPTIONS','Access-Control-Allow-Headers':'Content-Type'
};
const send = (body, status=200, extra={}) => new Response(body, {status, headers:{...headers,...extra}});
const cookie = (id, seconds) => ({'Set-Cookie':COOKIE+'='+id+'; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age='+seconds});
const back = code => send(null, 301, {Location:API+'/view/#'+code});
const bytes = new TextEncoder();
const decode = new TextDecoder();
const rand = n => crypto.getRandomValues(new Uint8Array(n));
const encode = a => btoa(String.fromCharCode(...new Uint8Array(a))).replaceAll('+','-').replaceAll('/','_').replace(/=+$/,'');
const unpack = s => Uint8Array.from(atob(s.replaceAll('-','+').replaceAll('_','/')), c=>c.charCodeAt(0));
const keyFor = env => crypto.subtle.importKey('raw',unpack(env.RETURN_KEY),'AES-GCM',false,['encrypt','decrypt']);
async function seal(env,purpose,data,seconds){
  const iv = rand(12);
  const cipher = await crypto.subtle.encrypt({name:'AES-GCM',iv,additionalData:bytes.encode(purpose)},await keyFor(env),
    bytes.encode(JSON.stringify([Date.now()+seconds*1000,data])));
  return encode([...iv,...new Uint8Array(cipher)]);
}
async function open(env,purpose,ticket){
  if(!/^[A-Za-z0-9_-]{40,1200}$/.test(ticket)) throw Error();
  const a=unpack(ticket);
  const raw=await crypto.subtle.decrypt({name:'AES-GCM',iv:a.slice(0,12),additionalData:bytes.encode(purpose)},await keyFor(env),a.slice(12));
  const [expiry,data]=JSON.parse(decode.decode(raw));
  if(Date.now()>=expiry) throw Error();
  return data;
}
function profile(challenge){
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>PayloadType</key><string>Profile Service</string>
<key>PayloadVersion</key><integer>1</integer>
<key>PayloadIdentifier</key><string>com.nextjailbreak.device.lookup</string>
<key>PayloadUUID</key><string>${crypto.randomUUID().toUpperCase()}</string>
<key>PayloadDisplayName</key><string>Next Jailbreak — Device Details</string>
<key>PayloadOrganization</key><string>Next Jailbreak</string>
<key>PayloadDescription</key><string>Installing sends your UDID, serial number, model identifier and OS build to device.nextjailbreak.com for display in Safari. No device management or settings changes.</string>
<key>PayloadContent</key><dict>
<key>URL</key><string>${API}/receive</string>
<key>Challenge</key><string>${challenge}</string>
<key>DeviceAttributes</key><array><string>UDID</string><string>SERIAL</string><string>PRODUCT</string><string>VERSION</string></array>
</dict></dict></plist>`;
}
async function limited(req,limit){
  if(!req.body || Number(req.headers.get('content-length'))>limit) throw Error();
  const reader=req.body.getReader(), a=new Uint8Array(limit);
  let i=0;
  for(;;){
    const {done,value}=await reader.read();
    if(done) return a.slice(0,i);
    if(i+value.length>limit){await reader.cancel();throw Error()}
    a.set(value,i);i+=value.length;
  }
}
// Check CMS integrity only. This display tool does not attest device identity.
async function readSigned(raw){
  const ber=asn1.fromBER(raw);
  if(ber.offset!==raw.length) throw Error();
  const info=new pki.ContentInfo({schema:ber.result});
  if(info.contentType!==pki.ContentInfo.SIGNED_DATA) throw Error();
  const cms=new pki.SignedData({schema:info.content});
  if(cms.signerInfos.length!==1 || !cms.certificates?.length ||
     !await cms.verify({signer:0,checkChain:false})) throw Error();
  const xml=decode.decode(cms.encapContentInfo.eContent.getValue());
  if(xml.length>32768 || !xml.includes('<plist') || !xml.includes('</plist>')) throw Error();
  const fields={};
  const pairs=/<key>\s*(UDID|SERIAL|PRODUCT|VERSION|CHALLENGE)\s*<\/key>\s*<(string|data)>([^<]*)<\/\2>/g;
  for(const [,k,format,s] of xml.matchAll(pairs)){
    if(k in fields) throw Error();
    fields[k]=format==='data'?atob(s.replace(/\s/g,'')):s.trim();
  }
  if(!/^(?:[a-f0-9]{40}|[a-f0-9]{8}-[a-f0-9]{16})$/i.test(fields.UDID||'')) throw Error();
  return {challenge:fields.CHALLENGE, details:{
    udid:fields.UDID,
    serial:/^[a-z0-9]{8,18}$/i.test(fields.SERIAL||'')?fields.SERIAL:null,
    product:/^(iPhone|iPad|iPod)\d{1,3},\d{1,3}$/.test(fields.PRODUCT||'')?fields.PRODUCT:null,
    build:/^\d{1,3}[A-Z][0-9a-zA-Z]{1,12}$/.test(fields.VERSION||'')?fields.VERSION:null
  }};
}
export default {
  async fetch(req,env){
    const u=new URL(req.url), path=u.pathname;
    if(u.origin!==API) return send('Not found',404);
    const same=req.headers.get('origin')===SITE;
    const sid=req.headers.get('cookie')?.match(/(?:^|;\s*)__Host-nj_lookup=([\w-]{43})(?:;|$)/)?.[1];
    try{
      if(path==='/view/' && req.method==='GET'){
        const nonce=encode(rand(18));
        return send(view.replaceAll('__NONCE__',nonce),200,{
          'Content-Type':'text/html; charset=utf-8',
          'Cross-Origin-Opener-Policy':'same-origin','Referrer-Policy':'same-origin',
          'X-Frame-Options':'DENY',
          'Content-Security-Policy':"default-src 'none'; script-src 'nonce-"+nonce+"'; style-src 'nonce-"+nonce+"'; connect-src 'self'; img-src https://nextjailbreak.com; frame-ancestors 'none'; base-uri 'none'; form-action https://www.paypal.com https://paypal.com https://*.paypal.com"
        });
      }
      if(path==='/health' && req.method==='GET'){
        await keyFor(env);
        return send('device-lookup-v1');
      }
      if(path==='/receive' && req.method==='POST'){
        const {challenge,details}=await readSigned(await limited(req,131072));
        const session=await open(env,'profile',challenge);
        // Only an encrypted return value travels in the fragment. No KV, logs or query parameters.
        return back('result='+await seal(env,'result:'+session,details,180));
      }
      if(path==='/device.mobileconfig' && req.method==='GET'){
        if(!sid) return back('cookies');
        return send(profile(await seal(env,'profile',sid,540)),200,{
          'Content-Type':'application/x-apple-aspen-config',
          'Content-Disposition':'attachment; filename="Next-Jailbreak.mobileconfig"'
        });
      }
      if(path==='/start' && same){
        if(req.method==='OPTIONS')return send(null,204,cors);
        if(req.method==='POST'){
          await keyFor(env);
          return send(null,204,{...cors,...cookie(encode(rand(32)),720)});
        }
      }
      // Only the private display origin can open a ticket.
      if(req.headers.get('origin')!==API)return send('Forbidden',403);
      if(req.method==='POST' && path==='/result' && sid){
        const details=await open(env,'result:'+sid,decode.decode(await limited(req,1200)));
        return send(JSON.stringify(details),200,{'Content-Type':'application/json',...cookie('',0)});
      }
      return send('Unavailable',404);
    }catch{
      return path==='/receive'?back('failed'):send('Request unavailable',400);
    }
  }
};
