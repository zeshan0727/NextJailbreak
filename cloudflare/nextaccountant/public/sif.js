// WPS salary information file (SIF) checker: compares a bank file with the payroll in this period and the employee records.
import { S, h, api, toast, btn, pick, grid, dialog, edit, setSetting, jset, list } from './core.js';
import * as C from './calc.js';

const BANKS = { QIIB: 'QIIB', IIB: 'QIIB', CBQ: 'CBQA', QNB: 'QNBA', QIB: 'QISB', DBQ: 'DOHB', DOHB: 'DOHB', MAR: 'MAFR', ABQ: 'ABQQ', AHB: 'AHLI', QDB: 'QDBA', HSBC: 'BBME', SCB: 'SCBL', ARB: 'ARAB', BBQ: 'BBQQ', KCB: 'KLJI', QIC: 'QIIC' };
const norm = v => String(v ?? '').replace(/\s/g, '').toUpperCase(), idk = v => String(v ?? '').trim().toLowerCase(), key = v => String(v ?? '').toLowerCase().normalize('NFKD').replace(/[^a-z]/g, '');
const ibanOk = v => { const t = norm(v); if (!/^QA\d{2}[A-Z]{4}[A-Z0-9]{21}$/.test(t)) return false; let r = 0; for (const ch of t.slice(4) + t.slice(0, 4)) { const d = /\d/.test(ch) ? ch : String(ch.charCodeAt(0) - 55); for (const x of d) r = (r * 10 + +x) % 97; } return r === 1; };
export const mask = v => { const t = norm(v); return t ? (t.length > 8 ? `${t.slice(4, 8)}…${t.slice(-4)}` : `…${t.slice(-4)}`) : ''; };
const csv = t => t.replace(/^\uFEFF/, '').split(/\r?\n/).filter(l => l.trim()).map(l => { const o = []; let c = '', q = false; for (let i = 0; i < l.length; i++) { const ch = l[i]; if (q) { if (ch === '"' && l[i + 1] === '"') { c += '"'; i++; } else if (ch === '"') q = false; else c += ch; } else if (ch === '"') q = true; else if (ch === ',') { o.push(c.trim()); c = ''; } else c += ch; } o.push(c.trim()); return o; });

export function readSif(text) {
  const R = csv(text); if (R.length < 3 || !/employer eid/i.test(R[0][0] || '')) throw new Error('This is not a WPS salary information file (SIF). The first line must start with Employer EID.');
  const H = Object.fromEntries(R[0].map((k, i) => [k, R[1][i] ?? ''])), cols = R[2], n = v => +String(v || 0).replace(/,/g, '') || 0;
  const rows = R.slice(3).map(r => Object.fromEntries(cols.map((k, i) => [k, r[i] ?? '']))).filter(r => Object.values(r).some(Boolean)).map(r => ({ seq: +r['Record Sequence'], qid: norm(r['Employee QID']), name: r['Employee Name'], bank: norm(r['Employee Bank Short Name']), iban: norm(r['Employee Account']), freq: r['Salary Frequency'], days: n(r['Number of Working days']), net: n(r['Net Salary']), basic: n(r['Basic Salary']), hours: n(r['Extra hours']), extra: n(r['Extra income']), ded: n(r['Deductions']), reason: r['Deduction Reason Code'], hra: n(r['Housing Allowance']), food: n(r['Food Allowance']), tr: n(r['Transportation Allowance']), otA: n(r['Over Time Allowance']), notes: r['Notes / Comments'] }));
  return { eid: H['Employer EID'], payer: norm(H['Payer IBAN']), payerBank: H['Payer Bank Short Name'], month: H['Salary Year and Month'], total: n(H['Total Salaries']), count: n(H['Total Records']), created: `${H['File Creation Date'] || ''} ${H['File Creation Time'] || ''}`.trim(), rows };
}

export function checkSif(F, { p, lines, staff, profiles, approved }) {
  F = Array.isArray(F) ? F : [F]; const multi = F.length > 1, all = F.flatMap(f => f.rows.map((r, i) => ({ ...r, idx: i + 1, file: f.name || '' })));
  const head = [], D = C.dim(p.Year, p.Month), mine = staff.filter(s => s.EntityId === p.EntityId), byIban = new Map(mine.filter(s => s.AccountNo).map(s => [norm(s.AccountNo), s])), byName = new Map(mine.map(s => [key(s.Name), s])), prof = new Map(profiles.map(x => [x.EmployeeId, x]));
  const add = (lv, t) => head.push({ lv, t }), sum = C.r2(C.sum(all, r => r.net));
  for (const f of F) { const pre = multi ? `${f.name}: ` : '', fs = C.r2(C.sum(f.rows, r => r.net)), add2 = (lv, t) => add(lv, pre + t);
  if (f.month !== `${p.Year}${C.pad(p.Month)}`) add2('bad', `Salary month in the file is ${f.month}; this payroll is ${p.Year}${C.pad(p.Month)}.`);
  if (Math.abs(fs - f.total) > 0.004) add2('bad', `Header total ${C.money(f.total)} differs from the rows ${C.money(fs)}.`);
  if (f.count !== f.rows.length) add2('bad', `Header says ${f.count} records; the file has ${f.rows.length}.`);
  if (!ibanOk(f.payer)) add2('bad', 'The payer IBAN fails the bank checksum.'); }
  if (!/^approved$/i.test(p.Status || '')) add('warn', `This payroll is not approved yet (status ${p.Status || 'none'}).`);
  const used = new Map(), seenIban = new Map(), rows = all.map((r, i) => {
    const iss = [], warn = [], s = byIban.get(r.iban) || byName.get(key(r.name)), l = s && lines.find(x => idk(x.employee_id) === idk(s.EmployeeNo)), pr = s && prof.get(s.Id);
    if (r.seq !== r.idx) warn.push('Record sequence out of order'); if (seenIban.has(r.iban)) iss.push(`Same IBAN also on row ${seenIban.get(r.iban)}`); else seenIban.set(r.iban, i + 1);
    if (!/^\d{11}$/.test(r.qid)) iss.push('QID must be 11 digits');
    if (!ibanOk(r.iban)) iss.push('IBAN fails the bank checksum'); else if (BANKS[r.bank] && BANKS[r.bank] !== r.iban.slice(4, 8)) iss.push(`Bank ${r.bank} does not match the IBAN bank code ${r.iban.slice(4, 8)}`);
    if (Math.abs(r.basic + r.extra - r.ded - r.net) > 0.004) iss.push(`Basic + extra income − deductions = ${C.money(r.basic + r.extra - r.ded)}, not the net ${C.money(r.net)}`);
    if (r.ded > 0.004 && !String(r.reason).trim()) iss.push('Deduction without a reason code');
    if (!(r.days > 0 && r.days <= D)) warn.push(`Working days ${r.days} (month has ${D})`);
    if (r.freq && r.freq.toUpperCase() !== 'M') warn.push(`Salary frequency ${r.freq}`);
    let status = '', pay = null;
    if (!s) iss.push('Not found among this company\'s employees');
    else {
      const k0 = s.EmployeeNo.toLowerCase(); if (used.has(k0)) iss.push(`Paid twice: also on row ${used.get(k0)}`); else used.set(k0, i + 1);
      if (!l) iss.push('Not in this payroll'); else pay = +l.net || 0;
      const ap = approved[s.EmployeeNo.toLowerCase()];
      if (l && Math.abs(r.net - pay) > 0.004) { if (ap && Math.abs(ap.amount - r.net) <= 0.004 && Math.abs(ap.payroll - pay) <= 0.004) status = `Approved difference: ${ap.reason}`; else iss.push(`Net ${C.money(r.net)} differs from payroll net ${C.money(pay)} by ${C.money(r.net - pay)}`); }
      for (const [a, b, t] of [[r.basic, +s.BasicSalary || 0, 'Basic'], [r.hra, +s.HRA || 0, 'Housing'], [r.tr, +s.Transport || 0, 'Transport']]) if (Math.abs(a - b) > 0.004) warn.push(`${t} ${C.money(a)} vs salary master ${C.money(b)}`);
      const known = norm(s.AccountNo || pr?.EmployeeAccount); if (!known) warn.push('IBAN is not on the employee record: confirm it from the bank letter'); else if (known !== r.iban) iss.push('IBAN differs from the employee record');
      if (pr?.EmployeeQid && norm(pr.EmployeeQid) !== r.qid) iss.push('QID differs from the employee SIF profile');
      if (s.PayCategory && !/bank|wps/i.test(s.PayCategory)) warn.push(`Employee record says pay by ${s.PayCategory}`);
      if (!+s.IsActive) warn.push('Employee is inactive');
    }
    const lv = iss.length ? 'bad' : warn.length ? 'warn' : 'ok';
    return { i: i + 1, file: r.file, name: r.name, no: s?.EmployeeNo || '', net: r.net, pay, basic: r.basic, hra: r.hra, tr: r.tr, iban: mask(r.iban), lv, status: [...iss, ...warn].join('; ') || status || 'Matches payroll and employee record', approvedNote: status, sif: r, emp: s };
  });
  for (const l of lines) if ((+l.net || 0) > 0.004 && !used.has(String(l.employee_id).toLowerCase())) { const s = mine.find(x => idk(x.EmployeeNo) === idk(l.employee_id)); if (!s || /bank|wps/i.test(s.PayCategory || 'bank')) add('warn', `${l.name} (${l.employee_id}) is in the payroll with net ${C.money(l.net)} but not in the file.`); }
  const bad = head.some(x => x.lv === 'bad') || rows.some(r => r.lv === 'bad'), warn = head.some(x => x.lv === 'warn') || rows.some(r => r.lv === 'warn');
  return { head, rows, sum, verdict: bad ? 'Do not upload' : warn ? 'Review before upload' : 'Safe to upload', lv: bad ? 'bad' : warn ? 'warn' : 'ok' };
}

const report = (F, r, p, company) => [`Company: ${company}; payroll ${p.Year}-${C.pad(p.Month)} status ${p.Status || 'none'}; ${F.length} file(s), all rows total ${r.sum}.`, ...F.map(f => `File ${f.name}: month ${f.month}, ${f.rows.length} records, header total ${f.total}, payer IBAN ${mask(f.payer)}.`), 'File-level checks: ' + (r.head.map(x => `[${x.lv}] ${x.t}`).join(' | ') || 'none'), 'Rows (IBAN shown as bank code and last 4 digits; QIDs withheld):',
  ...r.rows.map(x => `${x.i}. ${F.length > 1 ? `[${x.file}] ` : ''}${x.name} (${x.no || 'no match'}): file net ${x.net}, payroll net ${x.pay ?? 'n/a'}, basic ${x.basic}, housing ${x.hra}, transport ${x.tr}, master ${x.emp ? `${+x.emp.BasicSalary || 0}/${+x.emp.HRA || 0}/${+x.emp.Transport || 0}, pay by ${x.emp.PayCategory || '?'}` : 'n/a'}, IBAN ${x.iban}; checker: [${x.lv}] ${x.status}`), `Checker verdict: ${r.verdict}`].join('\n');

export async function sifCheck(p, lines, staff, company) {
  const files = await pick('.csv,.txt', true); if (!files?.length) return;
  const f = await Promise.all(files.map(async x => { try { return { ...readSif(await x.text()), name: x.name }; } catch (e) { throw new Error(`${x.name}: ${e.message}`); } })), profiles = await list('HrEmployeeSifProfiles', { limit: 5000 }).catch(() => []), akey = `Web.SifApproved.${p.EntityId}`;
  const run = () => checkSif(f, { p, lines, staff, profiles, approved: jset(akey, {}) || {} });
  let r = run(); const body = h('div', {}), ai = h('div', {});
  const approve = x => edit(`Approve bank amount · ${x.name}`, [['reason', 'Reason (for example: contract amount, employee reimburses the difference)', 'text', { need: true }]], {}, async v => { const reason = String(v.reason || '').trim(); if (reason.length < 5) throw new Error('Enter a reason.'); const a = jset(akey, {}) || {}; a[x.no.toLowerCase()] = { amount: x.net, payroll: x.pay, reason, by: S.me?.user || '', at: new Date().toISOString() }; await setSetting(akey, a); toast('Approved; it stays approved while both amounts stay the same'); r = run(); draw(); });
  const draw = () => body.replaceChildren(
    h('p', { style: 'margin:0 0 6px' }, h('span', { class: 'tag ' + (r.lv === 'ok' ? 'ok' : 'bad'), style: 'font-size:14px' }, r.verdict), ` ${f.length} file(s), ${r.rows.length} records, total ${C.money(r.sum)}. ` + f.map(x => `${x.name}: ${x.rows.length} records, ${C.money(x.total)}`).join('; ')),
    ...(r.head.length ? [h('ul', { style: 'margin:6px 0 10px;padding-left:18px' }, r.head.map(x => h('li', { class: x.lv === 'bad' ? 'bad' : '' }, x.t)))] : []),
    grid([['i', '#', 'num'], ...(f.length > 1 ? [['file', 'File']] : []), ['name', 'Employee'], ['no', 'No.'], ['net', 'File net', 'money', { sum: true }], ['pay', 'Payroll net', 'money', { sum: true }], ['basic', 'Basic', 'money'], ['hra', 'Housing', 'money'], ['tr', 'Transport', 'money'], ['iban', 'IBAN'], { k: 'status', label: 'Check', show: x => h('span', { class: 'tag ' + (x.lv === 'ok' ? 'ok' : 'bad'), style: 'white-space:normal;display:inline-block;max-width:320px;line-height:1.35' }, x.status) }, { k: 'a', label: '', show: x => x.lv === 'bad' && x.no && x.pay !== null && /differs from payroll net/.test(x.status) ? btn('Approve amount', () => approve(x)) : '' }], r.rows, { id: 'sifcheck' }), ai);
  draw();
  const askAi = async () => { ai.replaceChildren(h('p', { class: 'mute' }, 'Asking ZEE…')); try { const { result: a, model } = await api('aisif', { text: report(f, r, p, company) }); ai.replaceChildren(h('h3', {}, `ZEE review: ${a.verdict}`), h('p', {}, a.summary), ...(a.findings.length ? [h('ul', { style: 'padding-left:18px' }, a.findings.map(x => h('li', {}, h('b', {}, x.employee + ': '), x.issue, x.action ? ` → ${x.action}` : '')))] : []), ...(a.warnings.length ? [h('p', { class: 'mute' }, a.warnings.join(' '))] : []), h('p', { class: 'mute', style: 'font-size:12px' }, `AI review by ${model}. Only masked data was sent: QIDs withheld, IBANs reduced to the bank code and last 4 digits. The checks above decide; the AI explains.`)); } catch (e) { ai.replaceChildren(h('p', { class: 'bad' }, e.message)); } };
  const dlg = dialog(`SIF check · ${company} · ${C.monthName(p.Month)} ${p.Year}`, [body], [btn('Ask ZEE to review (AI)', askAi), h('span', { class: 'grow' }), btn('Close', () => dlg.close())], 'wide xwide');
}
