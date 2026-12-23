// Asks Havoc whether an iPhone owns one of our tweaks and answers with a signed license.
// Secrets: HAVOC_TOKEN (Havoc's DRM token) and SIGNING_KEY (P-256 private key, PKCS8, base64).
// The UDID is used for the one question to Havoc. It is never stored, logged or sent back.
const PACKAGES = new Set(['com.nextsolution.rotor']);
const HAVOC = 'https://havoc.app/api/v1/drm';
const SALT = 'nextjailbreak-hardware-id-v2';       // same Device ID as RTLDeviceID in the tweak
const text = new TextEncoder();
const b64 = a => btoa(String.fromCharCode(...new Uint8Array(a)));
const unb64 = s => Uint8Array.from(atob(s), c => c.charCodeAt(0));
const send = (body, status = 200) => Response.json(body, { status, headers: { 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' } });
const curve = { name: 'ECDSA', namedCurve: 'P-256' };

export async function deviceID(udid) {
  const h = await crypto.subtle.digest('SHA-256', text.encode(`${SALT}|${udid.toUpperCase()}`));
  const hex = [...new Uint8Array(h)].map(b => b.toString(16).padStart(2, '0')).join('').toUpperCase();
  return ['NJ', ...Array.from({ length: 6 }, (_, i) => hex.slice(i * 4, i * 4 + 4))].join('-');
}
// WebCrypto signs as r|s; iOS 15 reads DER.
export function der(raw) {
  const int = a => { let i = 0; while (i < a.length - 1 && !a[i]) i++; a = a.slice(i); return [2, a.length + (a[0] >> 7), ...(a[0] >> 7 ? [0] : []), ...a]; };
  const r = new Uint8Array(raw), body = [...int(r.slice(0, 32)), ...int(r.slice(32))];
  return new Uint8Array([0x30, body.length, ...body]);
}
async function publicKey(env) {
  const key = await crypto.subtle.importKey('pkcs8', unb64(env.SIGNING_KEY), curve, true, ['sign']);
  const j = await crypto.subtle.exportKey('jwk', key), part = s => unb64(s.replaceAll('-', '+').replaceAll('_', '/').padEnd(44, '='));
  return b64(new Uint8Array([4, ...part(j.x), ...part(j.y)]));
}
async function license(env, name, udid) {
  const line = ['nj-havoc-1', name, await deviceID(udid), new Date().toISOString().slice(0, 10)].join('|');
  const key = await crypto.subtle.importKey('pkcs8', unb64(env.SIGNING_KEY), curve, false, ['sign']);
  return { active: true, license: line, signature: b64(der(await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, text.encode(line)))) };
}
async function owns(env, udid, model, identifier) {
  const r = await fetch(HAVOC, { method: 'POST', headers: { 'Content-Type': 'application/json', token: env.HAVOC_TOKEN }, body: JSON.stringify({ udid, model, identifier }), signal: AbortSignal.timeout(9000) });
  const status = (await r.json()).status;
  if (status === 'completed') return true;
  if (status === 'failed') return false;
  throw Error('havoc');                             // a problem on Havoc's side or ours, never "not bought"
}
export default {
  async fetch(req, env) {
    const path = new URL(req.url).pathname;
    if (req.method === 'GET' && path === '/health') return send({ service: 'havoc-license-1' });
    if (req.method === 'GET' && path === '/v1/key') return send({ key: await publicKey(env) });
    if (req.method !== 'POST' || path !== '/v1/check') return send({ error: 'not found' }, 404);
    if (env.LIMIT && !(await env.LIMIT.limit({ key: req.headers.get('cf-connecting-ip') || '-' })).success) return send({ error: 'slow down' }, 429);
    let q; try { const body = await req.text(); if (body.length > 400) throw 0; q = JSON.parse(body); } catch { return send({ error: 'bad request' }, 400); }
    if (!/^([0-9a-f]{40}|[0-9A-F]{8}-[0-9A-F]{16})$/i.test(q?.udid) || !/^[A-Za-z]{4,12}\d{1,2},\d{1,2}$/.test(q?.model) || !PACKAGES.has(q?.package)) return send({ error: 'bad request' }, 400);
    try { return send(await owns(env, q.udid, q.model, q.package) ? await license(env, q.package, q.udid) : { active: false }); }
    catch { return send({ error: 'unavailable' }, 502); }
  },
};
