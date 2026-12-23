// node test.mjs [file]: checks the worker against a stand-in for Havoc. With a file name it also
// writes a public key, Device ID and license there, for the tweak's own signature check on a Mac.
import assert from 'node:assert/strict'; import { writeFileSync } from 'node:fs'; import worker, { deviceID, der } from './worker.mjs';
const pair = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
const env = { HAVOC_TOKEN: 'secret-token', SIGNING_KEY: Buffer.from(await crypto.subtle.exportKey('pkcs8', pair.privateKey)).toString('base64') };
const udid = '00008120-001A2B3C4D5E6F70', good = { udid, model: 'iPhone15,3', package: 'com.nextsolution.rotor' };
let reply, asked; globalThis.fetch = async (url, o) => { asked = { url, ...o }; if (reply instanceof Error) throw reply; return new Response(reply); };
const ask = async (body, e = env) => { const r = await worker.fetch(new Request('https://x/v1/check', { method: 'POST', body: typeof body === 'string' ? body : JSON.stringify(body) }), e), t = await r.text(); assert(!t.includes(udid) && !t.includes('secret-token'), 'nothing private in the answer'); return [r.status, JSON.parse(t)]; };
reply = '{"status":"completed"}'; const [s, a] = await ask(good); assert.equal(s, 200); assert.equal(a.active, true);
assert.equal(asked.url, 'https://havoc.app/api/v1/drm'); assert.equal(asked.headers.token, 'secret-token'); assert.deepEqual(JSON.parse(asked.body), { udid, model: 'iPhone15,3', identifier: 'com.nextsolution.rotor' });
const [v, name, id] = a.license.split('|'); assert.deepEqual([v, name, id], ['nj-havoc-1', good.package, await deviceID(udid)]); assert.match(id, /^NJ(-[0-9A-F]{4}){6}$/);
reply = '{"status":"failed"}'; assert.deepEqual(await ask(good), [200, { active: false }]);
for (const r of ['{"status":"error","error":"bad token"}', '<html>', new Error('down')]) { reply = r; assert.equal((await ask(good))[0], 502); }     // never "not bought"
for (const b of ['', '[]', 'null', 'x'.repeat(900), { ...good, udid: 'abc' }, { ...good, package: 'com.other' }, { ...good, model: '../x' }, { ...good, udid: undefined }]) { asked = null; assert.equal((await ask(b))[0], 400); assert.equal(asked, null); }
assert.equal((await ask(good, { ...env, LIMIT: { limit: async () => ({ success: false }) } }))[0], 429); assert.equal((await worker.fetch(new Request('https://x/v1/check'), env)).status, 404);
const key = (await (await worker.fetch(new Request('https://x/v1/key'), env)).json()).key; assert.equal(key, Buffer.from(await crypto.subtle.exportKey('raw', pair.publicKey)).toString('base64'));
const nodeCrypto = await import('node:crypto'); const pub = nodeCrypto.createPublicKey({ key: Buffer.from(await crypto.subtle.exportKey('spki', pair.publicKey)), format: 'der', type: 'spki' });
reply = '{"status":"completed"}'; for (let i = 0; i < 600; i++) { const [, l] = await ask(good); assert(nodeCrypto.verify('sha256', Buffer.from(l.license), pub, Buffer.from(l.signature, 'base64')), 'signature reads as DER'); }
if (process.argv[2]) writeFileSync(process.argv[2], [key, id, a.license, a.signature].join('\n') + '\n');
console.log('worker ok: purchase, no purchase, Havoc down, bad input, rate limit, key, 600 signatures');
