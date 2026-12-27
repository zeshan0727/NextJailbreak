// Business rules ported from Accountants 6.1.124 (FIX126). Pure functions, no I/O.
const EPS = 1e-9;
export const round = (v, d = 2) => { const f = 10 ** d, x = Math.abs(+v || 0) * f; return Math.sign(v) * Math.round(x + EPS * Math.max(1, x) / 1e3) / f || 0; }; // half away from zero
export const r2 = v => round(v, 2), r4 = v => round(v, 4);
export const sum = (rows, k) => rows.reduce((t, r) => t + (+(typeof k === 'function' ? k(r) : r[k]) || 0), 0);
export const pad = (n, w = 2) => String(n).padStart(w, '0');
export const today = () => { const d = new Date(); return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`; };
export const dim = (y, m) => new Date(Date.UTC(y, m, 0)).getUTCDate();
const D = s => { const m = /^(\d{4})-(\d\d)-(\d\d)/.exec(s || ''); return m ? Date.UTC(+m[1], m[2] - 1, +m[3]) : NaN; };
const S = t => new Date(t).toISOString().slice(0, 10);
export const addDays = (s, n) => S(D(s) + n * 864e5);
export const daysBetween = (a, b) => Math.round((D(b) - D(a)) / 864e5);
export const inclusive = (a, b) => daysBetween(a, b) + 1;
const MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
export const monthName = m => MON[m - 1];
export const fmtDate = s => { const m = /^(\d{4})-(\d\d)-(\d\d)/.exec(s || ''); return m ? `${m[3]}-${MON[m[2] - 1]}-${m[1]}` : s || ''; };
export const money = v => (+v || 0).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
// Accepts 2026-09-30, 30/09/2026, 30-Sep-2026 and Excel serials. Day comes first in slash dates, as in Qatar.
export function toDate(v) {
  if (v == null || v === '') return ''; if (typeof v === 'number') return v > 20000 && v < 80000 ? S(Math.round((v - 25569) * 864e5)) : '';
  const s = String(v).trim(); let m;
  if ((m = /^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})/.exec(s))) return ok(+m[1], +m[2], +m[3]);
  if ((m = /^(\d{1,2})[-/. ](\d{1,2})[-/. ](\d{4}|\d\d)\b/.exec(s))) return ok(yr(m[3]), +m[2], +m[1]) || ok(yr(m[3]), +m[1], +m[2]); // day first, then month first, the same order as Windows
  if ((m = /^(\d{1,2})[-/. ]?([A-Za-z]{3})[a-z]*[-/., ]*(\d{4}|\d\d)\b/.exec(s))) return ok(yr(m[3]), MON.findIndex(x => x.toLowerCase() === m[2].toLowerCase()) + 1, +m[1]);
  if ((m = /^([A-Za-z]{3})[a-z]* (\d{1,2}),? (\d{4})/.exec(s))) return ok(+m[3], MON.findIndex(x => x.toLowerCase() === m[1].toLowerCase()) + 1, +m[2]);
  return '';
  function yr(y) { return y.length === 2 ? 2000 + +y : +y; }
  function ok(y, mo, d) { return mo >= 1 && mo <= 12 && d >= 1 && d <= dim(y, mo) ? `${y}-${pad(mo)}-${pad(d)}` : ''; }
}
// Joining or service date of an employee, looked up the way Windows does, then in the original import row.
export const serviceDate = e => { if (!e) return ''; const d = toDate(e.ServiceStart) || toDate(e.JoinDate); if (d) return d; let j = {}; try { j = JSON.parse(e.LegacyJson) || {}; } catch { } for (const k of Object.keys(j)) if (/^(service_?start(_?date)?|gratuity_?service_?start|joining_?date|join_?date|date_?of_?join(ing)?|doj)$/i.test(k.replace(/[ /.-]+/g, '_'))) { const x = toDate(j[k]); if (x) return x; } return ''; };
// Air ticket entitlement: every 2 years, or yearly where the company or employee is on an annual ticket. Tracking starts August 2026; older cycles count as settled.
export const TICKET_START = '2026-08-01';
export function ticketStatus(e, pays, year, month, annual) {
  const cyc = annual ? 1 : 2, adv = (d, n = cyc) => `${+d.slice(0, 4) + n}-${d.slice(5, 7)}-01`, sel = `${year}-${pad(month)}-01`, P = pays.map(p => ({ ...p, d: p.d.slice(0, 7) + '-01' })).filter(p => p.d >= TICKET_START).sort((a, b) => a.d.localeCompare(b.d)), now = P.filter(p => p.d === sel), prior = P.filter(p => p.d < sel).at(-1), basis = serviceDate(e), last = P.at(-1);
  let due = prior ? adv(prior.d) : basis ? adv(basis.slice(0, 7) + '-01') : ''; while (due && due < TICKET_START) due = adv(due);
  const out = { basis, policy: annual ? 'Every year' : 'Every 2 years', last: last ? last.d : '', lastManual: !!last?.manual, paid: r2(sum(now, 'a')), eligible: false, paidNow: now.length > 0, next: due, status: '' };
  if (sel < TICKET_START) { out.status = 'Not due, tracking starts Aug 2026'; return out; } if (now.length) { out.status = now.some(p => p.manual) ? 'Paid this month (manual)' : 'Paid this month'; out.next = adv(sel); return out; }
  if (!due) { out.status = 'Review: joining date missing'; return out; } while (due < sel) due = adv(due); out.next = due; out.eligible = due === sel; out.status = out.eligible ? 'Eligible this month' : 'Not due'; return out;
}
export function num(v) { if (typeof v === 'number') return v; let s = String(v ?? '').trim().replace(/,/g, '').replace(/QAR/i, '').replace('$', '').trim(); const neg = /^\(.*\)$/.test(s); if (neg) s = s.slice(1, -1); const n = parseFloat(s); return isNaN(n) || !/^[-+]?[\d.]+(e[-+]?\d+)?$/i.test(s) ? 0 : neg ? -n : n; }

/* amount box: 1,200*2+5% style arithmetic, no code evaluation */
export function amount(input) {
  const t = String(input ?? '').replace(/×/g, '*').replace(/÷/g, '/').replace(/−/g, '-'); if (!t.trim() || t.length > 160) return null;
  let p = 0; const skip = () => { while (/\s/.test(t[p] || '')) p++; }, take = c => { skip(); if (t[p] !== c) return false; p++; return true; };
  const expr = () => { let v = term(); for (;;) { if (take('+')) v += term(); else if (take('-')) v -= term(); else return v; } };
  const term = () => { let v = fac(); for (;;) { if (take('*')) v *= fac(); else if (take('/')) { const d = fac(); if (!d) throw 0; v /= d; } else return v; } };
  const fac = () => { if (take('+')) return fac(); if (take('-')) return -fac(); let v; if (take('(')) { v = expr(); if (!take(')')) throw 0; } else { skip(); const m = /^[\d.,]+/.exec(t.slice(p)); if (!m || !/^(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d*)?$|^\.\d+$/.test(m[0])) throw 0; p += m[0].length; v = parseFloat(m[0].replace(/,/g, '')); } if (take('%')) v /= 100; return v; };
  try { const v = r2(expr()); skip(); return p === t.length && v > 0 && v <= 999999999999.99 ? v : null; } catch { return null; }
}
export function words(amt, cur = 'QAR') {
  const U = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen'], T = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];
  const w = n => { if (!n) return 'Zero'; const out = []; for (const [s, name] of [[1e9, 'Billion'], [1e6, 'Million'], [1e3, 'Thousand'], [100, 'Hundred']]) if (n >= s) { out.push(w(Math.floor(n / s)) + ' ' + name); n %= s; } if (n >= 20) { out.push(T[Math.floor(n / 10)]); n %= 10; } if (n) out.push(U[n]); return out.join(' '); };
  const c = Math.round(r2(amt) * 100), whole = Math.floor(c / 100), cents = c % 100, q = cur.toUpperCase() === 'QAR';
  return `${q ? 'Qatari Riyals' : cur.toUpperCase()} ${w(whole)}${cents ? ` and ${w(cents)} ${q ? 'Dirhams' : 'Cents'}` : ''} Only`;
}

/* tasks */
export const REPEATS = ['None', 'Daily', 'Weekly', 'Monthly', 'Quarterly', 'Yearly'];
export function nextDue(due, anchor, rule) {
  const time = (anchor || due).slice(10) || 'T09:00', a = anchor || due, day = +a.slice(8, 10);
  if (rule === 'Daily') return addDays(due, 1) + time; if (rule === 'Weekly') return addDays(due, 7) + time;
  let y = +due.slice(0, 4), m = +due.slice(5, 7);
  if (rule === 'Yearly') { y++; m = +a.slice(5, 7); } else { m += rule === 'Quarterly' ? 3 : 1; if (m > 12) { m -= 12; y++; } }
  return `${y}-${pad(m)}-${pad(Math.min(day, dim(y, m)))}${time}`;
}

/* compliance */
export const minor = v => { const n = typeof v === 'number' ? v : amount(v); return n == null || !(n > 0) ? null : Math.round(n * 100); };
export const whtMinor = gross => Math.floor(gross * 500 / 10000 + 0.5);
export const whtContractDue = (signed, start) => addDays(start && start < signed ? start : signed, 30);
export const whtRemitDue = paid => { let y = +paid.slice(0, 4), m = +paid.slice(5, 7) + 1; if (m > 12) { m = 1; y++; } return `${y}-${pad(m)}-15`; };
export const whtReview = p => p.TaxStatus === 'Exempt / reviewed' ? 'Exempt — review documentation' : p.TaxStatus !== 'Taxable 5%' ? '5% indicative — tax scope review' : p.FilingEvidence && p.FilingRef ? 'Filed — proof attached' : !p.DeclarationEvidence || !p.DeclarationReference ? 'WARNING — declaration missing' : 'WHT due — not yet filed';
export const posDays = last => /^\d{4}-/.test(last || '') ? Math.max(0, daysBetween(last, today())) : null;
export const posState = (status, limit, days) => status !== 'Active' ? status : days == null ? 'Activity unknown' : limit <= 0 ? 'No rule configured' : days >= limit ? 'Deactivation risk' : days >= Math.max(0, limit - 1) ? 'Urgent' : days >= Math.max(0, limit - 2) ? 'Warning' : 'Current';

/* HR */
export const FIXED = ['BasicSalary', 'HRA', 'Transport', 'Telephone', 'Fuel', 'Skills', 'Merit', 'OtherAllowance'];
export const fixedPay = e => sum(FIXED, k => e[k]);
export const LEAVE_BASELINE = '2026-08-31';
export function accrual(from, to) { let cur = addDays(from, 1), t = 0; if (to <= from) return 0; while (cur <= to) { const y = +cur.slice(0, 4), m = +cur.slice(5, 7), n = dim(y, m), end = `${y}-${pad(m)}-${pad(n)}`, seg = end < to ? end : to; t += 2.5 * inclusive(cur, seg) / n; cur = addDays(seg, 1); } return round(t, 8); }
export function leaveBalance(e, asOf) { const base = toDate(e.LeaveBalanceAsOf) || LEAVE_BASELINE; const accrued = accrual(base, asOf); return { base, accrued, available: round((+e.LeaveOpeningDays || 0) + accrued + (+e.LeaveManualAdjustment || 0) - (+e.LeaveDeducted || 0), 8) }; }
export function gratuity(start, end, daysPerYear, history, fullFixed, e) {
  if (end < start) throw new Error('Service end cannot be before service start.'); if (!(daysPerYear > 0)) throw new Error('Days per year must be more than zero.');
  const h = history.map(x => ({ ...x, d: toDate(x.EffectiveFrom) })).sort((a, b) => (a.d || '0').localeCompare(b.d || '0')), P = [];
  if (!h.length) P.push([start, end, e]); else { let act = h[0], cur = start; for (const x of h) if (x.d && x.d <= start) act = x; for (const x of h) { if (!x.d || x.d <= start || x.d > end) continue; P.push([cur, addDays(x.d, -1), act]); cur = x.d; act = x; } P.push([cur, end, act]); }
  const lines = P.filter(p => p[1] >= p[0]).map(([a, b, x]) => { const days = inclusive(a, b), years = days / 365.25, basis = fullFixed ? fixedPay(x) : +x.BasicSalary || 0; return { from: a, to: b, days, years, basis: r2(basis), raw: basis / 30 * daysPerYear * years }; });
  return { years: daysBetween(start, end) / 365.25, lines: lines.map(l => ({ ...l, amount: r2(l.raw) })), total: r2(sum(lines, 'raw')) };
}
// Leave salary due through payroll: each calendar month uses its own number of days.
export function naturalPayroll(monthly, from, to) { let cur = from, t = 0; while (cur <= to) { const y = +cur.slice(0, 4), m = +cur.slice(5, 7), n = dim(y, m), end = `${y}-${pad(m)}-${pad(n)}`, seg = end < to ? end : to; t += monthly * inclusive(cur, seg) / n; cur = addDays(seg, 1); } return r2(t); }
export const LEAVE_TYPES = ['Vacation Leave', 'Leave Encashment', 'Leave Days Only — Salary via Payroll', 'Unpaid Leave'];
export function leaveSettlement(q) { // q: employee, type, from, to, encashDays, workingDays, includeWorking, otherFixed, hraBasis, hraFrom, hraTo, otherAmount, otherDetails, deductions, fullFixed
  const e = q.employee, encash = /encash/i.test(q.type), unpaid = /unpaid/i.test(q.type), daysOnly = unpaid || /days only|via payroll/i.test(q.type);
  if (!q.from || (!encash && !q.to)) throw new Error('Choose the leave dates.'); const to = encash ? q.from : q.to; if (to < q.from) throw new Error('Leave end cannot be before leave start.');
  const days = encash ? +q.encashDays : inclusive(q.from, to); if (!(days > 0)) throw new Error('Leave days must be more than zero.');
  const y = +q.from.slice(0, 4), m = +q.from.slice(5, 7), div = dim(y, m), suggested = +q.from.slice(8, 10) - 1, work = encash || daysOnly || !q.includeWorking ? 0 : +q.workingDays;
  if (work < 0 || work > div) throw new Error(`Working days must be between 0 and ${div}.`);
  const bal = q.balance ?? leaveBalance(e, addDays(q.from, -1)).available; if (!unpaid && days > bal + 1e-7) throw new Error(`Requested ${days} leave days, but only ${bal.toFixed(2)} are available.`);
  const c = [], add = (key, item, salary, d, amt, final) => { if (Math.abs(salary) < 1e-7 && Math.abs(amt) < 1e-7) return; c.push({ key, item, salary, days: d, calc: r2(amt), final: r2(final ?? amt) }); };
  let hraPay = 0, hraDays = 0, hraMonths = 0; const hb = daysOnly ? 'None' : q.hraBasis || 'None';
  if (hb !== 'None') {
    if (!(e.HRA > 0)) throw new Error('This employee has no HRA.'); if (!q.hraFrom || !q.hraTo || q.hraTo < q.hraFrom) throw new Error('Choose valid HRA dates.');
    if (hb === 'Specified full months') { if (q.hraFrom.slice(8) !== '01' || +q.hraTo.slice(8, 10) !== dim(+q.hraTo.slice(0, 4), +q.hraTo.slice(5, 7))) throw new Error('Full-month HRA must start on the 1st and end on the last day of a month.'); hraMonths = (+q.hraTo.slice(0, 4) - +q.hraFrom.slice(0, 4)) * 12 + +q.hraTo.slice(5, 7) - +q.hraFrom.slice(5, 7) + 1; hraPay = r2(e.HRA * hraMonths); hraDays = hraMonths * 30; }
    else { hraDays = inclusive(q.hraFrom, q.hraTo); hraPay = r2(e.HRA / 30 * hraDays); }
    if (e.HRABalanceSet && hraDays > (+e.HRABalanceDays || 0) + 1e-4) throw new Error(`HRA covers ${hraDays} days but only ${e.HRABalanceDays} are available.`);
  }
  let viaPayroll = 0;
  if (unpaid) add('UNPAID_LEAVE', 'Unpaid leave — estimated payroll deduction', fixedPay(e), days, -naturalPayroll(fixedPay(e), q.from, to), 0);
  else if (daysOnly) { const b = q.fullFixed ? fixedPay(e) : (+e.BasicSalary || 0) + (+e.HRA || 0); viaPayroll = naturalPayroll(b, q.from, to); add('PAYROLL_LEAVE_EXPECTED', 'Expected leave salary via payroll — not paid here', b, days, viaPayroll, 0); }
  if (work > 0) {
    const ws = `${y}-${pad(m)}-01`, we = addDays(q.from, -1), over = (a1, a2, b1, b2) => { const s = a1 > b1 ? a1 : b1, t = a2 < b2 ? a2 : b2; return t < s ? 0 : inclusive(s, t); }; let wh = work;
    if (hb === 'Specified full months' && over(ws, `${y}-${pad(m)}-${pad(div)}`, q.hraFrom, q.hraTo)) wh = 0; else if (hb === 'Prorated days' && we >= ws) wh = Math.max(0, work - Math.min(over(ws, we, q.hraFrom, q.hraTo), work));
    FIXED.forEach((k, i) => { const v = +e[k] || 0; if (v) add('WORKING_' + k.toUpperCase(), 'Working salary - ' + ['Basic', 'HRA', 'Transport', 'Telephone', 'Fuel', 'Skills', 'Merit', 'Other allowance'][i], v, k === 'HRA' ? wh : work, v / div * (k === 'HRA' ? wh : work)); });
  }
  if (hraPay) add('HRA_PAYMENT', hraMonths ? `HRA payment - ${hraMonths} full month(s)` : `HRA payment - ${hraDays} day(s)`, +e.HRA, hraDays, hraPay);
  if (!daysOnly) { const lv = v => encash ? v / 30 * days : naturalPayroll(v, q.from, to); add('LEAVE_BASIC', 'Basic leave salary', +e.BasicSalary || 0, days, lv(+e.BasicSalary || 0)); if (q.otherFixed) FIXED.slice(2).forEach((k, i) => { const v = +e[k] || 0; if (v) add('LEAVE_' + k.toUpperCase(), 'Leave salary - ' + ['Transport', 'Telephone', 'Fuel', 'Skills', 'Merit', 'Other allowance'][i], v, days, lv(v)); }); }
  if (!daysOnly && q.otherAmount > 0) { if (!q.otherDetails) throw new Error('Describe the other earning.'); add('OTHER_EARNING', 'Other earning - ' + q.otherDetails, 0, 0, +q.otherAmount); }
  const ded = daysOnly ? [] : (q.deductions || []).filter(d => +d.Amount); for (const d of ded) if (!(d.Amount > 0) || !d.Description) throw new Error('Each deduction needs a description and a positive amount.');
  const gross = r2(sum(c, 'final')), deductions = r2(sum(ded, 'Amount')); const S1 = f => r2(sum(c.filter(f), 'final'));
  return { days, to, suggested, work, div, balance: bal, remaining: unpaid ? bal : round(bal - days, 8), deducted: unpaid ? 0 : days, components: c, deductions: ded, gross, totalDeductions: deductions, net: r2(gross - deductions), working: S1(x => x.key.startsWith('WORKING_')), basic: S1(x => x.key === 'LEAVE_BASIC'), hra: S1(x => x.key === 'HRA_PAYMENT'), otherFixed: S1(x => x.key.startsWith('LEAVE_') && x.key !== 'LEAVE_BASIC'), other: S1(x => x.key === 'OTHER_EARNING'), hraDays, hraMonths, viaPayroll };
}

/* payroll and provisions */
const nh = s => String(s ?? '').toLowerCase().replace(/[^a-z0-9]/g, '');
export function table(rows, need) { // locate the header row and return objects with tolerant header access
  for (let i = 0; i < Math.min(rows.length, 25); i++) { const m = new Map(rows[i].map((h, c) => [nh(h), c]).filter(x => x[0])); if (need.every(g => [].concat(g).some(h => m.has(nh(h))))) return { header: i, cols: rows[i].map(h => String(h ?? '').trim()), rows: rows.slice(i + 1).map((r, k) => { const get = (...h) => { for (const x of h) { const c = m.get(nh(x)); if (c !== undefined && r[c] !== undefined && r[c] !== '') return r[c]; } return ''; }; return { row: i + k + 2, raw: r, get, text: (...h) => String(get(...h)).trim(), num: (...h) => num(get(...h)) }; }).filter(x => x.raw.some(v => String(v ?? '').trim())) }; }
  return null;
}
export function readPayroll(rows, year, month) {
  const t = table(rows, ['Emp NO', 'Entity', 'Total Credit', 'Total Debit', 'Net payable (202301)', ['Emp Name', 'Employee']]);
  if (!t) throw new Error('This is not the payroll export. It needs Emp NO, Entity, Employee, Total Credit, Total Debit and Net payable (202301).');
  const hasPD = t.cols.some(x => nh(x) === nh('Pay days'));
  return t.rows.map(r => {
    const N = r.num, d = toDate(r.get('Pay date')) || `${year}-${pad(month)}-${pad(dim(year, month))}`; if (!r.text('Emp NO') && !r.text('Emp Name', 'Employee')) return null;
    const regular = r2(N('Total Pay Basic', 'Pay Basic (504103)') + N('Pay HRA (504104)') + N('Pay transport (504106)') + N('Pay fuel (504128)') + N('Pay skills (504110)') + N('Pay telephone (504105)') + N('Pay merit (504119)') + N('Pay other (504107)'));
    return { employee_id: r.text('Emp NO'), name: r.text('Emp Name', 'Employee'), entity: r.text('Entity'), position: r.text('Position'), pay_date: d, pay_status: r.text('Pay status', 'Finance Status', 'HR Mgr Status'), pay_category: r.text('Pay category'), regular_pay: regular, arrears: N('Pay arrears (504119)', 'Arrears (504119)'), ticket: N('Pay addition ticket (202303)', 'Air ticket (202303)'), leave_salary: N('Leave salary (202302)', 'Pay leave salary (202302)'), trip: N('Pay addition trip (504125)', 'Trip (504125)'), gratuity_addition: N('Pay addition gratuity (202304)', 'Gratuity (202304)'), other_addition: N('Pay addition other (504119)', 'Salary adjustment (504119)'), ot: N('Pay ot (504121)', 'OT (504121)'), hot: N('Pay hot (504122)', 'HOT (504122)'), cash_advance: N('Pay deduction cash advance (102105)', 'Cash adv deduct (102105)'), loan: N('Pay deduction loan (102105)', 'Loan deduct (102105)'), other_deduction: N('Pay deduction other (504119)', 'Other deduct (504119)'), bank_deduction: N('Pay deduction bank (401803)', 'Bank deduct (401803)'), staff_receivables: N('Pay staff receivables (102105)', 'Staff receivables (102105)'), social_insurance: N('Employee - Social Insurance @ 9% (202524)'), saned: N('Employee - Saned @ 0.75% (202524)'), retro_tax: N('Retro Tax (202524)'), gross: N('Total Credit'), deductions: N('Total Debit'), net: N('Net payable (202301)'), 'Pay days': hasPD ? N('Pay days') : undefined, Basic: N('Basic'), HRA: N('HRA'), Transport: N('Transport'), Telephone: N('Telephone'), Fuel: N('Fuel'), Skills: N('Skills'), Merit: N('Merit'), Other: N('Other'), hr_remarks: r.text('HR remarks'), finance_remarks: r.text('Finance remarks') };
  }).filter(Boolean);
}
export const NET_ACCOUNT = 'Payroll, Wage & Other Liability (827)';
export const suggestDebit = pos => /coach|trainer|fitness instructor/i.test(pos || '') ? 'Cost of Goods Sold- Coaching (310)' : 'Wages and Salaries (477)';
export function payrollJournal(lines, rule, opt = {}) {
  const J = [], push = (Account, l, Description, Debit, Credit) => { const d = r2(Debit || 0), c = r2(Credit || 0); if (Math.abs(d) > 0.004 || Math.abs(c) > 0.004) J.push({ Account, EmployeeNo: l?.employee_id || '', Employee: l?.name || '', Description, Debit: d, Credit: c }); };
  for (const l of lines) { const a = rule(l), inc = opt.incentives ? r2(l.other_addition) : 0;
    push(a.debit, l, inc ? 'Salary / payroll excluding Air Ticket and Staff Incentives' : 'Salary / payroll excluding Air Ticket', r2(l.gross - l.ticket) - inc); if (inc) push('Staff Incentives', l, 'Staff Incentives', inc);
    push(opt.ticketAccount || 'Air Ticket Provision', l, 'Air Ticket paid from provision', l.ticket);
    for (const [acc, d, k] of [[a.advance, 'Cash Advance Deduction', 'cash_advance'], [a.advance, 'Loan Deduction', 'loan'], ['Other Payroll Deduction', 'Other Deduction', 'other_deduction'], ['Bank Deduction', 'Bank Deduction', 'bank_deduction'], [a.advance, 'Staff Receivables', 'staff_receivables'], ['Employee Social Insurance Payable', 'Employee Social Insurance', 'social_insurance'], ['Employee Saned Payable', 'Employee Saned', 'saned'], ['Payroll Tax Payable', 'Retro Tax', 'retro_tax']]) push(acc, l, d, 0, l[k]); }
  push(NET_ACCOUNT, null, 'Net payroll payable', 0, sum(lines, 'net')); return J;
}
export function readProvisions(rows, ctx) { // ctx(empNo,name,entity) -> {full, fullFixed, split}
  const t = table(rows, ['EMP NO', 'Employee', 'Entity', 'Leave balance', 'Leave salary (504108)', 'Airpassage (504109)', 'Gratuity (504111)']); if (!t) throw new Error('This is not the provisions export. It needs EMP NO, Employee, Entity, Leave balance, Leave salary (504108), Airpassage (504109) and Gratuity (504111).');
  return t.rows.filter(r => r.text('EMP NO') || r.text('Employee')).map(r => { const no = r.text('EMP NO'), name = r.text('Employee'), entity = r.text('Entity'), c = ctx(no, name, entity), raw = r.num('Leave salary (504108)'), bal = r.num('Leave balance'), g = r4(r.num('Gratuity (504111)')); const leave = c.fullFixed ? r4(c.full > 0 ? c.full * bal / 30 : 0) : r4(raw), ticket = c.fullFixed ? 0 : r4(r.num('Airpassage (504109)')); return { EmployeeNo: no, EmployeeName: name, Entity: entity, Basic: r.num('Basic (504103)'), FullFixedSalary: r2(c.full), ServiceDays: r.num('Service days'), LeaveBalance: bal, RawLeaveSalary: raw, LeaveProvision: leave, Airfare: r.num('Airfair'), AirTicketProvision: ticket, GratuityProvision: g, ChargeLeave: r4(leave * c.split), ChargeGratuity: r4(g * c.split), NeedsReview: c.fullFixed && !(c.full > 0) ? 'Full salary is missing in the employee master' : '' }; });
}

/* cost calculator */
const key = s => String(s ?? '').trim().toLowerCase().replace(/\s+/g, ' ');
const norm = s => String(s ?? '').normalize('NFD').replace(/\p{Mn}/gu, '').toLowerCase().replace(/&/g, ' and ').replace(/[^a-z0-9]+/g, ' ').trim();
export function costRow(row, master, rules) {
  let m = null, inactive = false; const scopedKey = row.Category ? master.filter(x => key(x.ItemName) === key(`${String(row.ItemName).trim()} [Sales category: ${row.Category.trim()}]`)) : [];
  if (scopedKey.length) { m = scopedKey.length === 1 && scopedKey[0].IsActive ? scopedKey[0] : null; inactive = !m; }
  else { const ex = master.filter(x => key(x.ItemName) === key(row.ItemName)); m = ex.find(x => x.IsActive) || null; if (!m && ex.length) inactive = true; else if (!m) { const n = norm(row.ItemName), v = new Set([n]); if (n.startsWith('mixture ')) v.add(n.slice(8).trim()); if (n.startsWith('mixture and co ')) v.add(n.slice(15).trim()); const nn = master.filter(x => v.has(norm(x.ItemName))); m = nn.find(x => x.IsActive) || null; if (!m && nn.length) inactive = true; } }
  if (inactive) return Object.assign(row, { Status: 'Inactive', Notes: 'Matching Cost Master item is inactive', MatchSource: 'Cost Master' });
  const item = String(row.ItemName).toLowerCase(), rule = !m || m.Cost == null ? rules.filter(r => r.IsActive && r.CostValue != null).find(r => { const f = (r.MatchField || '').toLowerCase(), t = (r.MatchText || '').trim().toLowerCase(); return t && (f.includes('contains') ? item.includes(t) : false) || t && /product|item/.test(f) && item === t; }) : null;
  const method = m?.CostMethod ?? rule?.CostMethod ?? '', value = m?.Cost ?? rule?.CostValue ?? null, review = /review/i.test(m?.ReviewStatus || '');
  Object.assign(row, { CostMethod: method, CostValue: value, ReportingCategory: m?.ReportingCategory ?? rule?.ReportingCategory ?? '', Supplier: m?.Supplier ?? rule?.Supplier ?? '', Category: m?.Category || row.Category || '', MatchSource: m && m.Cost != null ? 'Cost Master' : rule ? 'Batch Rule' : '', Notes: '' });
  if (value == null) return Object.assign(row, { CostToUse: null, TotalCost: null, Status: review ? 'Needs Review' : 'Cost N/A', Notes: m?.SourceNote || 'No saved cost' });
  if (/percent|%/i.test(method)) { row.TotalCost = row.SalesAmount * value / 100; row.CostToUse = Math.abs(row.Quantity) > 1e-6 ? row.TotalCost / row.Quantity : (row.UnitPrice || 0) * value / 100; } else { row.CostToUse = value; row.TotalCost = value * row.Quantity; }
  if (review && !rule) Object.assign(row, { Status: 'Needs Review', Notes: m.SourceNote || '' }); else if (!row.ReportingCategory) Object.assign(row, { Status: 'Missing Reporting Category', Notes: 'Saved cost is available but Reporting Category is blank' }); else { row.Status = 'Ready'; if (rule) row.Notes = `Batch Rule '${rule.MatchText}' applied`; }
  return row;
}
export function gymCategory(product, category, revenue) { const p = key(product), c = key(category), x = r2(Math.abs(revenue)); if (c.includes('private training - athletes') || p.includes('personal training') && c.includes('athlete')) return 'PT - Ath'; if (p.includes('open gym')) return 'Open Gym'; if ((p.includes('drop-in') || /drop.ins/.test(c)) && x === 100) return '01 Months'; if (x === 900) return 'PT'; if ([800, 860, 1160].includes(x)) return '01 Months'; if (x === 3000 || x === 3200) return '03 Months'; if (x >= 4000 && x <= 6000) return '06 Months'; if (x >= 8000 && x <= 11500) return '12 Months'; return ''; }
export function readSales(rows, master, rules) {
  const gym = table(rows, ['Product', 'Revenue Category', 'Expected Revenue', 'Net Revenue']);
  if (gym) return { type: 'Gym', rows: gym.rows.map(r => {
    const product = r.text('Product'), N = r.num; if (!product) return null; const qty = N('Quantity Sold'), back = N('Quantity Returned'), rev = N('Expected Revenue'), gross = N('Gross Revenue'), ref = N('Refunded Revenue'), net = N('Net Revenue'), cat = r.text('Revenue Category'), refund = Math.abs(ref) > 1e-6 || Math.abs(back) > 1e-6 || /refund/i.test(r.text('Status')); if (!refund && !net && !gross && !rev) return null;
    const row = { SourceRow: r.row, Placement: r.text('Location'), ItemName: product, RevenueCategory: cat, Category: '', Quantity: qty, QtyReturned: back, UnitPrice: qty ? rev / qty : 0, SalesAmount: rev, DiscountAmount: N('Discount Amount ($)'), GrossRevenue: gross, RefundedRevenue: ref, NetRevenue: net, IsRefund: refund ? 1 : 0 };
    const probe = costRow({ ...row }, master, rules); if (probe.MatchSource || probe.Status === 'Inactive' || /merchandise/i.test(cat)) { if (probe.Status === 'Cost N/A') { probe.Status = probe.Notes === 'No saved cost' ? 'Missing Merchandise Item' : 'Missing Merchandise Cost'; probe.Notes = probe.Status; } return probe; }
    row.UnitPrice = null; row.ReportingCategory = gymCategory(product, cat, rev); return Object.assign(row, row.ReportingCategory ? { Status: 'Ready', MatchSource: 'Strict price rule' } : { Status: 'Unclassified Membership / Service Price', Notes: `Price ${money(Math.abs(rev))} requires manual review` });
  }).filter(Boolean) };
  const std = table(rows, [['Item Name', 'Item', 'Product', 'Description'], ['Total Sold', 'Quantity', 'QTY', 'Qty Sold', 'Sold Qty'], ['Total Amount', 'Sales', 'Net Sales', 'Amount', 'Revenue']]); if (!std) throw new Error('This is not a supported sold-items report. It needs an item name, a quantity and a sales amount column.');
  return { type: 'Standard', rows: std.rows.map(r => { const item = r.text('Item Name', 'Item', 'Product', 'Description'); if (!item) return null; const qty = r.num('Total Sold', 'Quantity', 'QTY', 'Qty Sold', 'Sold Qty'), amt = r.num('Total Amount', 'Sales', 'Net Sales', 'Amount', 'Revenue'), up = r.get('Price', 'Unit Price', 'Selling Price'); return costRow({ SourceRow: r.row, Placement: r.text('Placement', 'Location', 'Branch'), Category: r.text('Category'), ItemCode: r.text('Item Code', 'SKU', 'Code'), ItemName: item, Quantity: qty, UnitPrice: up === '' ? qty ? amt / qty : null : num(up), SalesAmount: amt, GrossRevenue: amt, NetRevenue: amt, IsRefund: 0 }, master, rules); }).filter(Boolean) };
}
export const needsReview = s => !!s && !/^(ready|excluded|report generated)/i.test(s);

/* projects and bank */
export function ledger(invoices, payments, label, upTo) { const R = [...invoices.map(i => ({ Date: toDate(i.InvoiceDate), Type: 'Invoice', Reference: i.InvoiceNumber, Project: label(i.ProjectId), Description: i.Description, Debit: +i.Amount || 0, Credit: 0 })), ...payments.map(p => ({ Date: toDate(p.PaymentDate), Type: p.IsAdvance ? 'Advance' : 'Payment', Reference: p.ReceiptNo || p.Reference, Project: label(p.ProjectId), Description: p.Notes, Debit: 0, Credit: +p.Amount || 0 }))].filter(r => r.Date && r.Date <= upTo).sort((a, b) => a.Date.localeCompare(b.Date) || (a.Type !== 'Invoice') - (b.Type !== 'Invoice') || String(a.Reference).localeCompare(String(b.Reference))); let b = 0; for (const r of R) r.Balance = b = r2(b + r.Debit - r.Credit); return R; }
export function readBank(rows) {
  const t = table(rows, [['Date', 'Transaction Date', 'Txn Date', 'Posting Date', 'Value Date', 'Trans Date'], ['Description', 'Narration', 'Narrative', 'Details', 'Particulars', 'Transaction Details', 'Remarks']]); if (!t) throw new Error('No statement header found. It needs a date column and a description column.');
  const out = [], bad = []; for (const r of t.rows) { const d = toDate(r.get('Transaction Date', 'Txn Date', 'Trans Date', 'Posting Date', 'Date', 'Value Date')); if (!d) { if (r.raw.some(v => typeof v === 'number')) bad.push(r.row); continue; } const amt = r.get('Amount', 'Transaction Amount', 'Net Amount'), dr = Math.abs(r.num('Debit', 'Debit Amount', 'Withdrawal', 'Withdrawals', 'Dr', 'Paid Out')), cr = Math.abs(r.num('Credit', 'Credit Amount', 'Deposit', 'Deposits', 'Cr', 'Paid In')); let a = dr || cr ? cr - dr : num(amt); if (!dr && !cr && /^(d|dr|debit)$/i.test(r.text('Type', 'Dr/Cr', 'DR/CR', 'CR/DR', 'Indicator'))) a = -Math.abs(a); const bal = r.get('Balance', 'Running Balance', 'Closing Balance', 'Available Balance'); if (!a) continue; out.push({ row: r.row, date: d, text: r.text('Description', 'Narration', 'Narrative', 'Transaction Details', 'Details', 'Particulars', 'Remarks'), ref: r.text('Reference', 'Ref', 'Ref No', 'Reference No', 'Cheque No', 'Transaction Reference'), amount: r2(a), balance: bal === '' ? null : num(bal) }); }
  if (out.length > 1 && out[0].date > out[out.length - 1].date) out.reverse(); let breaks = 0; for (let i = 1; i < out.length; i++) if (out[i].balance != null && out[i - 1].balance != null && Math.abs(out[i - 1].balance + out[i].amount - out[i].balance) > 0.011) { out[i].gap = true; breaks++; }
  const f = out[0], l = out[out.length - 1]; return { lines: out, bad, breaks, opening: f?.balance != null ? r2(f.balance - f.amount) : null, closing: l?.balance ?? null, movement: r2(sum(out, 'amount')) };
}
export const bankNorm = s => String(s ?? '').toUpperCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
export function bankMatch(line, cands, rules) { const text = ' ' + bankNorm(line.text + ' ' + line.ref) + ' ', hit = r => { const n = bankNorm(r); return n.length >= 3 && text.includes(' ' + n + ' '); }; const c = cands.filter(x => Math.abs(x.amount - line.amount) < 0.005 && Math.abs(daysBetween(x.date, line.date)) <= 7).map(x => ({ ...x, score: (hit(x.ref) ? 4 : 0) + (hit(x.name) ? 2 : 0) + (x.date === line.date ? 1 : 0) })).sort((a, b) => b.score - a.score); const rule = rules.filter(r => text.includes(' ' + bankNorm(r.text) + ' ') && (!r.dir || r.dir === Math.sign(line.amount))).sort((a, b) => b.text.length - a.text.length)[0]; if (c.length && c[0].score >= 1 && (c.length === 1 || c[0].score > c[1].score)) return { kind: 'match', to: c[0] }; if (rule) return { kind: 'rule', rule }; if (c.length) return { kind: 'maybe', options: c }; return { kind: 'open' }; }

/* ---------- journals for Xero ---------- */
export const monthLong = m => ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'][m - 1];
export const monthEnd = (y, m) => `${y}-${pad(m)}-${pad(dim(y, m))}`;
// Whole cents per line, so the lines always add up to the rounded total (largest remainder first).
export function allocate(list) { const raw = list.map(x => (+x || 0) * 100), out = raw.map(x => Math.floor(x + 1e-6)), left = Math.round(raw.reduce((a, b) => a + b, 0)) - out.reduce((a, b) => a + b, 0); raw.map((x, i) => [x - out[i], i]).sort((a, b) => b[0] - a[0] || a[1] - b[1]).slice(0, Math.max(0, left)).forEach(([, i]) => out[i]++); return out; }
const PROV = [['Leave Salary', 'leave', 'chargeLeave', 'LeaveExpenseCode', 'LeaveProvisionCode'], ['Gratuity', 'gratuity', 'chargeGratuity', 'GratuityExpenseCode', 'GratuityProvisionCode'], ['Air Ticket', 'ticket', '', 'AirTicketExpenseCode', 'AirTicketProvisionCode']];
export function provisionJournal(id, rows, map, name = x => x) { // returns one balanced list of lines per company
  const R = [...rows].sort((a, b) => a.no.localeCompare(b.no, 'en', { numeric: true })), out = {}, exp = {}, add = (e, sec, desc, k, cents) => { if (cents) (out[e] ||= []).push({ section: sec, desc: desc.slice(0, 240), role: k, code: map[e]?.[k] || '', amount: cents / 100 }); }, cost = (e, sec, k, cents, no) => { const x = ((exp[e] ||= {})[sec] ||= { k, cents: 0, who: new Set() }); x.cents += cents; if (cents) x.who.add(no); };
  if (!R.length) throw new Error('This period has no lines.'); const dup = R.find((r, i) => i && r.no.toLowerCase() === R[i - 1].no.toLowerCase()); if (dup) throw new Error(`${dup.no} appears twice. Fix the provision lines first.`); const none = R.find(r => !r.no); if (none) throw new Error(`${none.name} has no employee number.`);
  for (const [sec, a, c, dr, cr] of PROV) { const G = allocate(R.map(r => r[a])), H = allocate(R.map(r => c ? r[c] : 0)); R.forEach((r, i) => { const g = G[i], x = H[i], who = `Employee ${r.no} - ${r.name} - `; if (!g && !x) return; if (x && (!r.charge || r.charge === id)) throw new Error(`Choose the company that pays the charged part for ${r.name}.`); cost(id, sec, dr, g - x, r.no); if (x) { add(id, sec, `${who}Intercompany charge receivable from ${name(r.charge)}`, 'IntercompanyReceivableCode', x); cost(r.charge, sec, dr, x, r.no); add(r.charge, sec, `${who}Intercompany provision payable to ${name(id)}`, 'IntercompanyPayableCode', -x); } add(id, sec, `${who}${sec} provision liability`, cr, -g); }); }
  for (const [e, S] of Object.entries(exp)) out[e] = [...Object.entries(S).filter(([, x]) => x.cents).map(([sec, x]) => ({ section: sec, desc: `${sec} provision expense - consolidated (${x.who.size} employee${x.who.size === 1 ? '' : 's'})`, role: x.k, code: map[e]?.[x.k] || '', amount: x.cents / 100 })), ...(out[e] || [])];
  return out;
}
export const DEFERRED = /^0?(3|6|12)\s*MONTHS?\b/i;
const ROLE = { net: ['Collections net', '621'], deferred: ['Deferred membership income', '815'], disc: ['Sales discounts', '315'], ret: ['Sales returns and refunds', '245'], merch: ['Merchandise sales, all suppliers', '220'], cogs: ['Merchandise cost of sales', '314'] };
export function revenueJournal(items) { // one location, one closed month; amounts are positive for debit
  const cats = new Map(), problems = [], lines = [], deferred = {}; let net = 0, disc = 0, ret = 0, merch = 0, cogs = 0; const push = (role, desc, amount, code = '') => { amount = r2(amount); if (amount) lines.push({ role, desc, amount, code }); };
  for (const r of items) { const s = +r.SalesAmount || 0, d = -Math.abs(+r.DiscountAmount || 0), f = -Math.abs(+r.RefundedRevenue || 0), n = +r.NetRevenue || 0; let k = String(r.ReportingCategory || '').trim().toUpperCase(); if (!k) { if (f) k = 'REFUNDS'; else if (s || n) { problems.push(`${r.ItemName} has no reporting category.`); continue; } else continue; } if (Math.abs(s + d + f - n) > 0.02) problems.push(`${r.ItemName}: sales less discount and refund is not the net amount.`); if (/review|missing|n\/a|inactive/i.test(r.Status || '') && !/^(ready|excluded|report generated)/i.test(r.Status)) problems.push(`${r.ItemName} still needs review.`); const c = cats.get(k) || cats.set(k, { k, s: 0, d: 0, f: 0, n: 0, c: 0, merch: false }).get(k); c.s += s; c.d += d; c.f += f; c.n += n; c.c += +r.TotalCost || 0; if (/merch/i.test(r.RevenueCategory || '') || +r.TotalCost) c.merch = true; net += n; }
  const plain = [], vend = [];
  for (const c of [...cats.values()].sort((a, b) => a.k.localeCompare(b.k))) { const m = DEFERRED.exec(c.k); if (m) { if (Math.abs(c.f) > 0.005 || c.n < 0) problems.push(`${c.k} has a refund. Refunds on long memberships need a manual journal.`); const mo = +m[1]; deferred[mo] = r2((deferred[mo] || 0) + c.n); plain.push(['deferred', `Deferred income - ${mo} months memberships`, -c.n, ROLE.deferred[1]]); continue; } disc -= c.d; ret -= c.f; if (c.merch && c.k !== 'REFUNDS') { merch += c.s; cogs += c.c; if (r2(c.c)) vend.push([`cost:${c.k}`, `Cost of goods - ${c.k}`, -c.c]); } else plain.push([`sales:${c.k}`, `Sales - ${c.k}`, -c.s, /^0?1\s*MONTHS?\b|^OPEN GYM/.test(c.k) ? '210' : /^PT\b/.test(c.k) ? '230' : '']); }
  for (const x of plain) push(...x); push('merch', ROLE.merch[0], -merch, ROLE.merch[1]); push('disc', ROLE.disc[0], disc, ROLE.disc[1]); push('ret', ROLE.ret[0], ret, ROLE.ret[1]); const col = r2(-sum(lines, 'amount')); if (Math.abs(col - r2(net)) > 0.05) problems.push(`The journal does not agree with net collections (${money(col)} against ${money(net)}).`); lines.unshift({ role: 'net', desc: ROLE.net[0], amount: col, code: ROLE.net[1] });
  for (const x of vend) push(...x); const cost = r2(-sum(lines.filter(l => l.role.startsWith('cost:')), 'amount')); if (cost) lines.push({ role: 'cogs', desc: ROLE.cogs[0], amount: cost, code: ROLE.cogs[1] });
  return { lines, deferred, net: r2(net), problems: [...new Set(problems)] };
}
export function releases(deferred, start) { // equal monthly releases of long memberships; the first months take the odd cents
  const out = [], last = +start.slice(8) === dim(+start.slice(0, 4), +start.slice(5, 7)); for (const [mo, amt] of Object.entries(deferred)) { const n = +mo, c = Math.round(amt * 100), b = Math.floor(c / n), odd = c - b * n; if (c > 0) for (let i = 0; i < n; i++) { const t = +start.slice(0, 4) * 12 + +start.slice(5, 7) - 1 + i, y = Math.floor(t / 12), m = t % 12 + 1; out.push({ months: n, no: i + 1, date: `${y}-${pad(m)}-${pad(last ? dim(y, m) : Math.min(+start.slice(8), dim(y, m)))}`, amount: (b + (i < odd ? 1 : 0)) / 100 }); } } return out;
}

/* ---------- sales PDF against the invoice register ---------- */
export const invKey = n => String(n || '').trim().toUpperCase().replace(/\s+/g, ' ').replace(/^INVOICE /, '').trim();
const letters = s => String(s || '').toUpperCase().replace(/[^\p{L}\p{N}]/gu, ''), sameName = (a, b) => { a = letters(a); b = letters(b); return !!a && !!b && (a === b || b.length >= 8 && a.includes(b)); };
export function compareSales(pdf, saved, same = () => false) { // same(pdfRow, savedRow): the names differ but it is a known customer
  const issues = [], add = (Month, Invoice, Kind, Detail, row) => issues.push({ Month, Invoice, Kind, Detail, row }), mon = d => /^\d{4}-\d\d-\d\d$/.test(d || '') ? +d.slice(5, 7) : 0, group = L => { const m = new Map(); for (const r of L) { const k = invKey(r.InvoiceNumber); (m.get(k) || m.set(k, []).get(k)).push(r); } return m; }, src = group(pdf.filter(r => !r.IsHold)), loc = group(saved);
  for (const [k, L] of src) { if (L.length !== 1 || !k) { for (const r of L) add(mon(r.InvoiceDate), r.InvoiceNumber, 'Duplicate in the PDF', 'This invoice number is printed more than once, or is empty.', r); continue; } const r = L[0], m = mon(r.InvoiceDate), S = loc.get(k); if (!m) { add(0, r.InvoiceNumber, 'Date not readable', r.InvoiceDate || ''); continue; } if (!S) { add(m, r.InvoiceNumber, r.IsCancelled ? 'Cancelled, not in the register' : 'Missing from the register', [r.ProjectCode, r.RawCustomer, 'QAR ' + money(r.Amount)].filter(Boolean).join(' | '), r); continue; } if (S.length !== 1) { add(m, r.InvoiceNumber, 'Duplicate in the register', 'Saved more than once.'); continue; } const o = S[0];
    if (!!+o.IsCancelled !== !!r.IsCancelled) add(m, r.InvoiceNumber, 'Cancelled in one place only', r.IsCancelled ? 'The PDF shows it as cancelled.' : 'The register shows it as cancelled.'); if (o.InvoiceDate !== r.InvoiceDate || r2(o.Amount) !== r2(r.Amount)) add(m, r.InvoiceNumber, 'Amount or date differs', `PDF ${fmtDate(r.InvoiceDate)} QAR ${money(r.Amount)}; saved ${fmtDate(o.InvoiceDate)} QAR ${money(o.Amount)}`); if (!r.IsCancelled && (letters(r.ProjectCode) !== letters(o.ProjectCode) || r.Reference && letters(r.Reference) !== letters(o.CustomerReference) || !sameName(r.RawCustomer, o.CustomerName) && !sameName(o.CustomerName, r.RawCustomer) && !same(r, o))) add(m, r.InvoiceNumber, 'Customer or project differs', `PDF ${[r.ProjectCode, r.RawCustomer, r.Reference].filter(Boolean).join(' / ')}; saved ${[o.ProjectCode, o.CustomerName, o.CustomerReference].filter(Boolean).join(' / ')}`); }
  for (const [k, L] of loc) { if (L.length > 1) for (const r of L) add(+r.Month, r.InvoiceNumber, 'Duplicate in the register', 'Saved more than once.'); if (!src.has(k)) for (const r of L.filter(r => !+r.IsCancelled)) add(+r.Month, r.InvoiceNumber, 'Not in the PDF', `QAR ${money(r.Amount)} | ${r.CustomerName}`); }
  for (const r of pdf.filter(r => r.IsHold && (r.Amount > 0 || src.has(invKey(r.InvoiceNumber))))) add(mon(r.InvoiceDate), r.InvoiceNumber, 'On hold in the PDF', 'Check the original page. A held row is not an invoice.');
  const A = pdf.filter(r => !r.IsHold && !r.IsCancelled), B = saved.filter(r => !+r.IsCancelled), periods = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 0].map(m => { const a = A.filter(r => !m || mon(r.InvoiceDate) === m), b = B.filter(r => !m || +r.Month === m), pa = r2(sum(a, 'Amount')), pb = r2(sum(b, 'Amount')), n = issues.filter(i => !m || i.Month === m).length; return { Month: m, PdfCount: a.length, SystemCount: b.length, PdfSales: pa, SystemSales: pb, Difference: r2(pa - pb), Issues: n, Status: !n && a.length === b.length && pa === pb ? a.length ? 'Matches' : '' : 'Review' }; });
  return { issues, periods, hold: pdf.filter(r => r.IsHold).length, cancelled: pdf.filter(r => r.IsCancelled).length };
}

/* payroll salary check: port of the Windows BuildSalaryChecks (attendance policy from November 2026) */
export const salaryPolicyApplies = (y, m) => y * 12 + m >= 2026 * 12 + 11;
const isAttendance = r => !/encash/i.test(r.SettlementType || ''), isFinal = r => /^finalized$/i.test(r.Status || ''), isUnpaidKind = k => /^unpaid leave$/i.test(k || ''), isPayrollPaid = k => !isUnpaidKind(k) && /days only|salary via payroll/i.test(k || '');
const leaveDates = r => { const a = toDate(r.LeaveStart), b = toDate(r.LeaveEnd), o = []; if (!a || !b || b < a) return o; for (let d = a; d <= b; d = addDays(d, 1)) o.push(d); return o; };
const overridesOf = r => { const t = String(r.PayrollAssignment || '').trim(), m = {}; if (!t) return m; if (/^\d{4}-\d{2}$/.test(t)) { for (const d of leaveDates(r)) m[d] = t; return m; } const ok = new Set(leaveDates(r)); for (const it of t.split(';').filter(Boolean)) { const [d, v] = it.split('='); if (!ok.has(d) || !/^\d{4}-\d{2}$/.test(v || '') || m[d]) throw new Error('Invalid leave payroll assignment.'); m[d] = v; } if (!Object.keys(m).length) throw new Error('Empty leave payroll assignment.'); return m; };
const dueDays = (r, key) => { const m = overridesOf(r); return leaveDates(r).filter(d => (m[d] || d.slice(0, 7)) === key).length; }, assignedHere = (r, key) => Object.values(overridesOf(r)).includes(key), deferredHere = (r, key) => Object.entries(overridesOf(r)).some(([d, v]) => d.slice(0, 7) === key && v !== key);
export function calendarMonthExpectation(barjous, basic, hra, other, absence, paid, div) { const ab = Math.min(absence, div), pd = Math.min(paid, ab), total = basic + hra + Math.max(0, other), elig = barjous ? total : basic + hra, working = total * (div - ab) / div, leave = elig * pd / div, fixed = r2(working + leave), w = r2(working); return { working: w, leave: r2(fixed - w), fixed, review: absence > div }; }
export function payrollReconcile(regular, leaveRef, other, gross, ded, net, expectedFixed, linked) { const t = 0.05, without = Math.abs(gross - regular - other) <= t, withL = Math.abs(gross - regular - other - leaveRef) <= t, inc = !without && withL ? leaveRef : 0, actual = r2(regular + (linked ? inc : 0)), nonFixed = r2(other + (linked ? 0 : inc)), eg = r2(expectedFixed + nonFixed); return { valid: without || withL, included: inc, actualFixed: actual, otherEarnings: nonFixed, expectedGross: eg, expectedNet: r2(eg - ded), netBalanced: Math.abs(gross - ded - net) <= t }; }
// ctx: { y, m, barjous, line, employee, history (salary rows for the employee), leaves (employee's settlements, any type), rule }
export function salaryCheck({ y, m, barjous, line: l, employee: e, history, leaves, rule }) {
  const D = dim(y, m), key = `${y}-${pad(m)}`, first = `${key}-01`, last = `${key}-${pad(D)}`, n = v => +v || 0, M = v => money(v);
  const recs = (leaves || []).filter(isAttendance), att = { days: new Set(), deferred: new Set(), overlap: false, invalid: false };
  for (const r of recs.filter(isFinal)) { try { const ds = leaveDates(r); if (!ds.length || r.EarlyReturnJson) { att.invalid = true; continue; } const mp = overridesOf(r); for (const d of ds) { const t = mp[d] || d.slice(0, 7); if (t === key) { if (att.days.has(d)) att.overlap = true; att.days.add(d); } else if (d.slice(0, 7) === key) { if (att.deferred.has(d)) att.overlap = true; att.deferred.add(d); } } } catch { att.invalid = true; } }
  const safeDue = r => { try { return dueDays(r, key); } catch { return 0; } }, relevant = r => { try { return dueDays(r, key) > 0 || deferredHere(r, key); } catch { return true; } };
  const current = recs.filter(relevant), finals = current.filter(isFinal), pending = current.some(r => !isFinal(r)), A = att.days.size, Def = att.deferred.size;
  const h = (history || []).filter(x => toDate(x.EffectiveFrom) && toDate(x.EffectiveFrom) <= last).sort((a, b) => toDate(b.EffectiveFrom).localeCompare(toDate(a.EffectiveFrom)))[0];
  const src = h ? { ...h, OtherAllowance: h.OtherAllowance } : e || {}, master = r2(fixedPay(src)), basic = n(src.BasicSalary), hra = n(src.HRA), others = r2(master - basic - hra);
  const leaveRef = n(l.leave_salary), paySel = rule?.Mode === 'BasicHraThroughPayroll', active = !!e && (e.IsActive === undefined || +e.IsActive === 1 || e.IsActive === true);
  const settled = finals.some(r => !isPayrollPaid(r.SettlementType) && !/days only|salary via payroll/i.test(r.SettlementType || '') && n(r.TotalPayable) > 0.05 && safeDue(r) > 0);
  const missRef = leaveRef > 0.05 && (!+rule?.ImportedLeaveSalaryConfirmedUnpaid || Math.abs(n(rule?.ImportedLeaveSalaryAmount) - leaveRef) > 0.05), missSet = settled && !+rule?.FinalizedSettlementConfirmedUnpaid;
  let exBlocked = paySel && (missRef || missSet || !e || !active || basic + hra <= 0.004 || others < -0.005 || barjous);
  const imported = l['Pay days'] ?? l.pay_days, impDays = imported === undefined || imported === null || imported === '' ? null : n(imported);
  const srcKeys = ['Basic', 'HRA', 'Transport', 'Telephone', 'Fuel', 'Skills', 'Merit', 'Other'], sourceFixed = r2(srcKeys.reduce((t, k) => t + n(l[k]), 0));
  const join = toDate(e?.ServiceStart) || toDate(e?.JoinDate), partialJoin = !!join && join > first && join <= last, cutoff = active && !partialJoin;
  let payDays = cutoff ? Math.max(0, D - A) : impDays ?? D;
  const due = finals.filter(r => safeDue(r) > 0), unpaidDays = due.filter(r => isUnpaidKind(r.SettlementType)).reduce((t, r) => t + safeDue(r), 0); let paidDays = due.filter(r => isPayrollPaid(r.SettlementType)).reduce((t, r) => t + safeDue(r), 0);
  const late = due.some(r => { try { return assignedHere(r, key); } catch { return false; } }), explicitAbsence = unpaidDays > 0 || late;
  const sepDays = due.filter(r => !isUnpaidKind(r.SettlementType) && !isPayrollPaid(r.SettlementType)).reduce((t, r) => t + safeDue(r), 0), sepThrough = sepDays > 0 && paySel && !!+rule?.FinalizedSettlementConfirmedUnpaid && !missRef; if (sepThrough) paidDays += sepDays; const sepReview = sepDays > 0 && !sepThrough;
  const valid = master > 0.004 && basic >= 0 && hra >= 0 && others >= -0.005;
  let blocked = att.overlap || att.invalid || pending || A > D || (A > 0 && (partialJoin || !active)) || sepReview || (!valid && cutoff);
  const auto = cutoff && valid && A > 0; if (cutoff) exBlocked = false;
  const inactiveNo = !!e && !active && impDays !== null && impDays <= 0.004, activeZero = !!e && active && !barjous && !cutoff && payDays <= 0.004; let noDue = inactiveNo || activeZero;
  const partialExit = !!e && !active && payDays > 0.004 && payDays < D - 0.004, prorate = !noDue && (partialJoin || partialExit || (!barjous && payDays > 0.004 && payDays < D - 0.004));
  let expected = noDue ? 0 : master; if (prorate && master > 0.004) expected = r2(master * Math.min(Math.max(payDays, 0), D) / D);
  const applyLeave = auto || (!cutoff && paySel && !exBlocked && !barjous && !noDue && !partialJoin && !partialExit && payDays > 0.004 && payDays < D - 0.004);
  let working = expected, leavePay = 0;
  if (cutoff && valid) { const c = calendarMonthExpectation(barjous, basic, hra, others, A, Math.min(A, paidDays), D); expected = c.fixed; working = c.working; leavePay = c.leave; blocked ||= c.review; noDue = A >= D && expected <= 0.004; }
  else if (applyLeave) { expected = r2(basic + hra + Math.max(0, others) * payDays / D); working = expected; }
  const otherE = n(l.arrears) + n(l.other_addition) + n(l.ticket) + n(l.trip) + n(l.gratuity_addition) + n(l.ot) + n(l.hot), rec = payrollReconcile(n(l.regular_pay), leaveRef, otherE, n(l.gross), n(l.deductions), n(l.net), expected, auto && paidDays > 0);
  const actual = auto ? rec.actualFixed : n(l.regular_pay), grossReview = !rec.valid || !rec.netBalanced, canCompare = !!e && (master > 0.004 || noDue), srcAvail = sourceFixed > 0.004, srcMatch = noDue || !srcAvail || Math.abs(master - sourceFixed) <= 0.05;
  const whole = [n(l.regular_pay), basic, hra].every(v => Math.abs(v - Math.round(v)) <= 0.004), paidMatch = canCompare && (applyLeave ? Math.abs(actual - expected) <= (whole ? 1 : 0.05) + 1e-6 : Math.abs(actual - expected) <= 0.05), variance = r2(actual - expected);
  let status, ok = false;
  if (!e) status = 'Employee not found'; else if (blocked) status = 'Leave records need review'; else if (grossReview) status = 'HR gross/net totals need review';
  else if (inactiveNo && Math.abs(n(l.regular_pay)) <= 0.05) [status, ok] = ['Inactive / no salary due', true]; else if (inactiveNo) status = `Fixed pay QAR ${M(l.regular_pay)} despite inactive / 0 days`;
  else if (activeZero && Math.abs(n(l.regular_pay)) <= 0.05) [status, ok] = ['0 pay days / no fixed salary due', true]; else if (activeZero) status = `Fixed pay QAR ${M(l.regular_pay)} despite 0 pay days`;
  else if (exBlocked) status = 'Leave pay basis blocked: review'; else if (master <= 0.004) status = 'HR fixed salary unavailable'; else if (srcAvail && !srcMatch) status = `Fixed setup differs QAR ${M(Math.abs(sourceFixed - master))}`;
  else if (auto && explicitAbsence && paidMatch) [status, ok] = ['Leave adjustment matched', true]; else if (applyLeave && paidMatch) [status, ok] = [Math.abs(variance) > 0.05 ? 'Leave salary via payroll (QAR rounding)' : 'Leave salary via payroll', true];
  else if (variance < -0.05) status = `Underpaid QAR ${M(-variance)}`; else if (variance > 0.05) status = `Overpaid QAR ${M(variance)}`; else [status, ok] = ['Match', true];
  const notes = [`Pay days ${payDays.toFixed(2)}/${D}; imported ${impDays === null ? 'not in file' : impDays.toFixed(2)}`, `Salary period ${fmtDate(first)} to ${fmtDate(last)}; ${A} leave day(s) this payroll, ${Def} deferred to another payroll`];
  if (unpaidDays > 0) notes.push(`Full fixed salary deduction for unpaid leave: QAR ${M(master * unpaidDays / D)} (already in expected fixed earnings; do not deduct twice).`);
  if (explicitAbsence) notes.push(`Unpaid leave: ${unpaidDays} day(s); paid leave via payroll: ${paidDays} day(s); historical assignment: ${late ? 'Yes' : 'No'}`);
  if (cutoff) { notes.push(`Salary month divisor: ${D} calendar days. Full monthly fixed salary less verified attendance adjustments; imported pay days are comparison only.`); if (finals.length) notes.push('Finalized leave settlement(s): ' + finals.map(r => `${r.RecordId || r.Id} (${r.SettlementType}, ${fmtDate(r.LeaveStart)} to ${fmtDate(r.LeaveEnd)})`).join(', ')); else if (impDays !== null && impDays < D - 0.004) notes.push('HR reports fewer pay days but no finalized leave applies in this salary period. Record the missing leave or investigate; full monthly salary is the starting expectation.'); if (sepReview) notes.push('Separate vacation settlement with a payout: working salary shown provisionally. If payroll already pays the leave, settle it as "Leave Days Only — Salary via Payroll", or confirm the settlement was NOT paid separately.'); if (A > D) notes.push('Leave days exceed the salary-month divisor. Review the allocation.'); }
  if (current.some(r => r.EarlyReturnJson)) notes.push('Early return recorded: review this employee in the Windows salary check.');
  if (blocked) notes.push('Review draft, overlapping or invalid leave records or conflicting leave-pay bases before accepting payroll. Overlapping days are counted once.');
  if (inactiveNo) notes.push('Inactive employee with 0 pay days: expected fixed salary = QAR 0'); else if (activeZero) notes.push('0 pay days: expected regular fixed salary = QAR 0'); else if (barjous) notes.push('Barjous control: paid leave does not reduce contractual fixed salary');
  if (!noDue && partialJoin) notes.push('Partial-month basis: employee joined during the month'); else if (!noDue && partialExit) notes.push('Partial-month basis: inactive employee / final-month pay days'); else if (applyLeave) notes.push(`${auto ? 'Finalized leave settlement' : 'Manual no-advance-leave-salary basis'}: Basic QAR ${M(basic)} + HRA QAR ${M(hra)} at full monthly rate; other fixed QAR ${M(others)} × ${payDays}/${D} calendar days`); else if (!noDue && prorate) notes.push('Expected fixed salary prorated from effective pay days'); else if (!noDue) notes.push('Expected fixed salary = full contractual salary');
  if (leaveRef > 0.05) notes.push(`Imported leave salary QAR ${M(leaveRef)} is a reference amount from the file, not proof of payment.`);
  if (srcAvail) notes.push(srcMatch ? 'Payroll fixed setup agrees with HR master' : `Payroll fixed setup QAR ${M(sourceFixed)} vs HR QAR ${M(master)}`);
  if (grossReview) notes.push('Imported gross must equal known earnings (with or without the leave salary reference) and net must equal gross less deductions.');
  if (l.hr_remarks) notes.push('HR remarks: ' + String(l.hr_remarks).trim());
  const details = [`Contract fixed: QAR ${M(master)}`, `Working salary: QAR ${M(working)}`, `Leave via payroll: QAR ${M(leavePay)}`, `Expected fixed: QAR ${M(expected)}`, `Actual fixed: QAR ${M(actual)}`, `Other earnings: QAR ${M(rec.otherEarnings)}`, `Expected gross: QAR ${M(rec.expectedGross)}`, `HR gross: QAR ${M(l.gross)}`, `Deductions: QAR ${M(l.deductions)}`, `Expected net: QAR ${M(rec.expectedNet)}`, `HR net: QAR ${M(l.net)}`];
  return { status, ok, master, expected, actual, variance, payDays, leaveDays: A, deferred: Def, working, leavePay, notes, details, settlement: !current.length ? (impDays !== null && impDays < D - 0.004 ? 'Not linked' : 'No leave') : blocked ? 'Review records' : Def ? `${A}d here, ${Def}d deferred` : `${A}d, ${finals.length} linked`, sepReview, separateDays: sepDays };
}
