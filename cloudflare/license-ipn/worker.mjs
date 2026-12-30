// Instant PayPal payment messages (IPN) for tweak licenses.
//
// PayPal calls POST /paypal/ipn the moment a payment completes or is refunded.
// The message is sent back to PayPal to prove it is genuine, then GitHub is told to run
// "License PayPal Sync" right away. That workflow keeps every license rule (price, 50% off,
// duplicates, refunds) and alerts NS Admin. Buyer names and e-mails are never forwarded.
//
// Secret: GITHUB_DISPATCH_TOKEN (fine-grained, NextJailbreak only, Contents: read and write).

const VERIFY_URL = 'https://ipnpb.paypal.com/cgi-bin/webscr';
const DISPATCH_URL = 'https://api.github.com/repos/zeshan0727/NextJailbreak/dispatches';
const MERCHANT = 'amara@zeshanbarvi.uk';
const MARKERS = new Set(['MODULEGLASS', 'MODULEGLASSCC', 'CCMODULEBACKGROUNDS', 'QUICKFLOAT', 'QUICKFLOATFOLDERS', 'QFF', 'NEXTNOTIFY', 'NEXTLOCK', 'NSLOCK', 'LOCKGLYPHTIME', 'ROTOR', 'NEXTCONTROL', 'NEXTSETTINGS', 'NEXTSCENES', 'NEXTMESSAGES', 'NEXTPHONE', 'NEXTPHOTOS']);
const STATUSES = new Set(['Completed', 'Refunded', 'Reversed']);
const MAX_BODY = 32768;

const reply = (status, result) => new Response(null, {status, headers: {'X-License-IPN': result, 'Cache-Control': 'no-store'}});

function dispatch(env, eventType, payload) {
  return fetch(DISPATCH_URL, {
    method: 'POST',
    headers: {
      'Accept': 'application/vnd.github+json',
      'Authorization': `Bearer ${String(env.GITHUB_DISPATCH_TOKEN).trim()}`,
      'Content-Type': 'application/json',
      'User-Agent': 'NextJailbreak-LicenseIPN/1.0',
      'X-GitHub-Api-Version': '2022-11-28'
    },
    body: JSON.stringify(payload ? {event_type: eventType, client_payload: payload} : {event_type: eventType})
  });
}

async function ipn(request, env) {
  const raw = new Uint8Array(await request.arrayBuffer());
  if (!raw.length || raw.length > MAX_BODY) return reply(400, 'bad-request');
  const p = new URLSearchParams(new TextDecoder().decode(raw));
  const get = (name, max = 300) => String(p.get(name) || '').trim().slice(0, max);

  const paidTo = [get('receiver_email'), get('business')].map(x => x.toLowerCase());
  const marker = get('custom').split('|')[0].replace(/[\s_-]/g, '').toUpperCase();
  if (p.has('test_ipn') || !get('txn_id') || !STATUSES.has(get('payment_status')) || !paidTo.includes(MERCHANT) || !MARKERS.has(marker)) {
    return reply(200, 'ignored');
  }

  // Send back exactly the bytes PayPal sent, with the validate command in front.
  const prefix = new TextEncoder().encode('cmd=_notify-validate&');
  const body = new Uint8Array(prefix.length + raw.length);
  body.set(prefix); body.set(raw, prefix.length);
  let verdict = '';
  try {
    const response = await fetch(VERIFY_URL, {
      method: 'POST', body,
      headers: {'Content-Type': 'application/x-www-form-urlencoded', 'User-Agent': 'NextJailbreak-LicenseIPN/1.0'}
    });
    if (response.ok) verdict = (await response.text()).trim();
  } catch {}
  if (verdict === 'INVALID') return reply(200, 'invalid');
  if (verdict !== 'VERIFIED') return reply(502, 'paypal-unreachable'); // PayPal retries later

  if (!env.GITHUB_DISPATCH_TOKEN) return reply(503, 'token-missing');
  let sent = false;
  try {
    sent = (await dispatch(env, 'license-ipn', {ipn: {
      txn: get('txn_id', 40), parent: get('parent_txn_id', 40), status: get('payment_status', 20),
      amount: get('mc_gross', 20), currency: get('mc_currency', 3), custom: get('custom', 256), item: get('item_name', 160)
    }})).status === 204;
  } catch {}
  return sent ? reply(200, 'accepted') : reply(503, 'github-unreachable'); // PayPal retries later
}

let lastCheck = {at: 0, github: ''};
async function health(env) {
  if (!env.GITHUB_DISPATCH_TOKEN) return {ok: false, github: 'token-missing'};
  if (Date.now() - lastCheck.at > 300000) {
    let github = 'unreachable';
    try {
      // No workflow listens to this event; GitHub accepts it only if the token may start the license check.
      const status = (await dispatch(env, 'license-ipn-check')).status;
      github = status === 204 ? 'ready' : `token-rejected-${status}`;
    } catch {}
    lastCheck = {at: Date.now(), github};
  }
  return {ok: lastCheck.github === 'ready', github: lastCheck.github};
}

export default {
  async fetch(request, env) {
    const {pathname} = new URL(request.url);
    if (pathname === '/paypal/ipn') return request.method === 'POST' ? ipn(request, env) : reply(405, 'post-only');
    if (pathname === '/health' && request.method === 'GET') {
      return new Response(JSON.stringify(await health(env)), {headers: {'Content-Type': 'application/json', 'Cache-Control': 'no-store'}});
    }
    return reply(404, 'not-found');
  }
};
