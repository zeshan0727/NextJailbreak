import assert from 'node:assert/strict';
import worker from './worker.mjs';

let calls, verdict, githubStatus;
globalThis.fetch = async (url, init) => {
  calls.push({url: String(url), init});
  if (String(url).includes('paypal')) { if (verdict === 'DOWN') throw new Error('down'); return new Response(verdict); }
  return new Response(null, {status: githubStatus});
};
const base = {txn_id: '1AB23456CD789012E', payment_status: 'Completed', receiver_email: 'amara@zeshanbarvi.uk', business: 'amara@zeshanbarvi.uk',
  mc_gross: '1.99', mc_currency: 'USD', custom: 'NEXTLOCK|NJ-AAAA-0001-0001-0001-0001-0001|com.nextsolution.lockglyphtime|iPhone15,3|16.4',
  item_name: 'NextLock License — NJ-AAAA', payer_email: 'buyer@example.com', first_name: 'Buyer'};
async function send(change = {}, env = {GITHUB_DISPATCH_TOKEN: 't\n'}, v = 'VERIFIED', gh = 204) {
  calls = []; verdict = v; githubStatus = gh;
  const body = new URLSearchParams({...base, ...change}).toString();
  const r = await worker.fetch(new Request('https://pay.nextjailbreak.com/paypal/ipn', {method: 'POST', body}), env);
  return {status: r.status, result: r.headers.get('X-License-IPN'), calls, body};
}
let r = await send();
assert.deepEqual([r.status, r.result, r.calls.length], [200, 'accepted', 2]);
assert.equal(new TextDecoder().decode(r.calls[0].init.body), 'cmd=_notify-validate&' + r.body);
const sent = r.calls[1].init.body;
assert.equal(r.calls[1].init.headers.Authorization, 'Bearer t');
assert.equal(JSON.parse(sent).event_type, 'license-ipn');
assert.equal(JSON.parse(sent).client_payload.ipn.amount, '1.99');
assert.ok(!/buyer/i.test(sent), 'no buyer details leave the worker');
for (const [name, args, status, result, count] of [
  ['forged', [{}, undefined, 'INVALID'], 200, 'invalid', 1],
  ['paypal down', [{}, undefined, 'DOWN'], 502, 'paypal-unreachable', 1],
  ['no token', [{}, {}], 503, 'token-missing', 1],
  ['github refuses', [{}, undefined, 'VERIFIED', 401], 503, 'github-unreachable', 2],
  ['pending', [{payment_status: 'Pending'}], 200, 'ignored', 0],
  ['other merchant', [{receiver_email: 'x@y.z', business: 'x@y.z'}], 200, 'ignored', 0],
  ['other product', [{custom: 'SHOES|1'}], 200, 'ignored', 0],
  ['sandbox', [{test_ipn: '1'}], 200, 'ignored', 0],
  ['refund', [{payment_status: 'Refunded', parent_txn_id: 'P1', mc_gross: '-1.99'}], 200, 'accepted', 2],
]) {
  r = await send(...args);
  assert.deepEqual([r.status, r.result, r.calls.length], [status, result, count], name);
}
assert.equal((await worker.fetch(new Request('https://pay.nextjailbreak.com/paypal/ipn'), {})).status, 405);
assert.equal((await (await worker.fetch(new Request('https://pay.nextjailbreak.com/health'), {})).json()).github, 'token-missing');
githubStatus = 204; calls = [];
assert.equal((await (await worker.fetch(new Request('https://pay.nextjailbreak.com/health'), {GITHUB_DISPATCH_TOKEN: 't'})).json()).ok, true);
console.log('license-ipn worker: all tests passed');
