// Xero sends the browser back here with a one-time code. It is exchanged on the server and never stored in the page.
const q = new URLSearchParams(location.search), m = document.getElementById('m'); history.replaceState(null, '', '/xero');
const back = t => { m.textContent = t + ' '; const a = document.createElement('a'); a.href = '/#Xero%20Connect'; a.textContent = 'Back to nextaccountant'; m.append(a); };
if (!q.get('code')) back(q.get('error') === 'access_denied' ? 'You cancelled the Xero sign-in. Nothing changed.' : 'Xero did not complete the sign-in.');
else fetch('/api/xero/finish', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ code: q.get('code'), state: q.get('state') }) }).then(async r => { const d = await r.json(); if (!r.ok) throw new Error(d.error); location.replace('/#Xero%20Connect'); }).catch(e => back(e.message));
