// nextaccountant — private multi-company accounting workspace. Code only: no company data belongs in this repository.
import BASE from './base.sql';
import * as AI from './ai.js';
import xeroRoutes from './xero.js';
const enc = new TextEncoder();
const IDLE = 3 * 3600, MAX_AGE = 14 * 3600;         // 3 h idle matches the Windows App Lock.
const RANK = { viewer: 1, accountant: 2, admin: 3 };
const COOKIE = '__Host-na';
class Fail extends Error { constructor(status, message, extra) { super(message); this.status = status; this.extra = extra; } }
const now = () => Math.floor(Date.now() / 1000);
const iso = () => new Date().toISOString();
const hex = b => [...new Uint8Array(b)].map(x => x.toString(16).padStart(2, '0')).join('');
const rand = n => hex(crypto.getRandomValues(new Uint8Array(n)));
const sha = async v => hex(await crypto.subtle.digest('SHA-256', typeof v === 'string' ? enc.encode(v) : v));
const json = (d, s = 200, h = {}) => new Response(JSON.stringify(d), { status: s, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', ...h } });
const ident = s => { if (!/^[A-Za-z_][A-Za-z0-9_]{0,80}$/.test(s || '')) throw new Fail(400, 'Bad name: ' + s); return `"${s}"`; };
async function hmac(key, msg, hash = 'SHA-256') {
  const k = await crypto.subtle.importKey('raw', typeof key === 'string' ? enc.encode(key) : key, { name: 'HMAC', hash }, false, ['sign']);
  return new Uint8Array(await crypto.subtle.sign('HMAC', k, typeof msg === 'string' ? enc.encode(msg) : msg));
}
function same(a, b) { a = enc.encode(a); b = enc.encode(b); if (a.length !== b.length) return false; let d = 0; for (let i = 0; i < a.length; i++) d |= a[i] ^ b[i]; return d === 0; }

/* ---------- login ---------- */
// The browser stretches the password with 600,000 rounds of PBKDF2 (same as the Windows App Lock); only that derived
// key reaches the server, which stores a peppered, salted HMAC of it.
const seal = (env, salt, key) => hmac(env.AUTH_PEPPER, salt + '|' + key).then(hex);
const goodKey = k => { if (!/^[0-9a-f]{64}$/.test(k || '')) throw new Fail(400, 'Bad sign-in data.'); return k; };
async function throttle(env, key, limit, ok) {
  const row = await env.DB.prepare('SELECT Fails,Until FROM WebAttempts WHERE Key=?').bind(key).first(), t = now();
  if (row && row.Fails >= limit && row.Until > t) throw new Fail(429, `Too many attempts. Try again in ${Math.ceil((row.Until - t) / 60)} minutes.`);
  return {
    fail: () => env.DB.prepare('INSERT INTO WebAttempts(Key,Fails,Until) VALUES(?1,1,?2) ON CONFLICT(Key) DO UPDATE SET Fails=CASE WHEN Until<?3 THEN 1 ELSE Fails+1 END, Until=?2').bind(key, t + 900, t).run(),
    clear: () => env.DB.prepare('DELETE FROM WebAttempts WHERE Key=?').bind(key).run()
  };
}
function b32(s) { let bits = '', out = []; for (const c of s.replace(/=+$/, '')) bits += 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'.indexOf(c).toString(2).padStart(5, '0'); for (let i = 0; i + 8 <= bits.length; i += 8) out.push(parseInt(bits.slice(i, i + 8), 2)); return new Uint8Array(out); }
async function totp(secret, code, last) {
  const step = Math.floor(now() / 30);
  for (const s of [step, step - 1, step + 1]) {
    if (s <= last) continue;
    const m = new Uint8Array(8); new DataView(m.buffer).setUint32(4, s);
    const h = await hmac(b32(secret), m, 'SHA-1'), o = h[19] & 15;
    if (same(String(((h[o] & 127) << 24 | h[o + 1] << 16 | h[o + 2] << 8 | h[o + 3]) % 1e6).padStart(6, '0'), String(code || '').replace(/\s/g, ''))) return s;
  }
  return 0;
}
async function startSession(env, req, user) {
  const token = rand(32), t = now();
  await env.DB.batch([
    env.DB.prepare('DELETE FROM WebSessions WHERE SeenAt<? OR CreatedAt<?').bind(t - IDLE, t - MAX_AGE),
    env.DB.prepare('INSERT INTO WebSessions VALUES(?,?,?,?,?)').bind(await sha(token), user.Id, t, t, (req.headers.get('user-agent') || '').slice(0, 160)),
    env.DB.prepare('UPDATE WebUsers SET LastLogin=? WHERE Id=?').bind(iso(), user.Id)]);
  return json({ ok: true }, 200, { 'set-cookie': `${COOKIE}=${token}; Path=/; HttpOnly; Secure; SameSite=Strict; Max-Age=${MAX_AGE}` });
}
async function session(env, req) {
  const token = (req.headers.get('cookie') || '').split(/;\s*/).find(c => c.startsWith(COOKIE + '='))?.slice(COOKIE.length + 1);
  if (!token) throw new Fail(401, 'Please sign in.');
  const h = await sha(token), t = now();
  const u = await env.DB.prepare('SELECT u.*,s.CreatedAt sc,s.SeenAt ss FROM WebSessions s JOIN WebUsers u ON u.Id=s.UserId WHERE s.Hash=? AND u.Disabled=0').bind(h).first();
  if (!u || u.ss < t - IDLE || u.sc < t - MAX_AGE) throw new Fail(401, 'Your session has ended. Please sign in again.');
  if (t - u.ss > 60) await env.DB.prepare('UPDATE WebSessions SET SeenAt=? WHERE Hash=?').bind(t, h).run();
  u.session = h; return u;
}
const log = (env, u, action, detail = '') => env.DB.prepare('INSERT INTO WebLog(At,User,Action,Detail) VALUES(?,?,?,?)').bind(iso(), u.Username || String(u), action, String(detail).slice(0, 900)).run();

const open = {
  async 'GET state'(env) {
    const n = await env.DB.prepare('SELECT COUNT(*) n FROM WebUsers').first('n');
    return json({ app: 'nextaccountant', setup: n === 0, ready: !!(env.AUTH_PEPPER && (n || env.SETUP_PASSWORD)) });
  },
  // First run only: the default username plus the setup password held as a Worker secret, exchanged for a real password.
  async 'POST setup'(env, req, b) {
    if (await env.DB.prepare('SELECT COUNT(*) n FROM WebUsers').first('n')) throw new Fail(409, 'Setup is already complete. Please sign in.');
    if (!env.SETUP_PASSWORD) throw new Fail(503, 'The setup password has not been added in Cloudflare yet.');
    const gate = await throttle(env, 'setup', 10);
    if (!same(String(b.username || '').toLowerCase(), env.OWNER_USERNAME.toLowerCase()) || !same(String(b.setup || ''), env.SETUP_PASSWORD)) { await gate.fail(); throw new Fail(401, 'Username or setup password is not correct.'); }
    const salt = rand(16);
    const r = await env.DB.prepare("INSERT INTO WebUsers(Username,FullName,Role,Salt,Hash,CreatedAt) SELECT ?,?,'admin',?,?,? WHERE NOT EXISTS(SELECT 1 FROM WebUsers) RETURNING *").bind(env.OWNER_USERNAME, String(b.name || '').slice(0, 80), salt, await seal(env, salt, goodKey(b.key)), iso()).first();
    if (!r) throw new Fail(409, 'Setup is already complete. Please sign in.');
    await log(env, r, 'Owner account created'); return startSession(env, req, r);
  },
  async 'POST login'(env, req, b) {
    const name = String(b.username || '').toLowerCase().slice(0, 60), ip = req.headers.get('cf-connecting-ip') || 'local';
    const byIp = await throttle(env, 'ip:' + ip, 8), byName = await throttle(env, 'u:' + name, 25);
    const u = await env.DB.prepare('SELECT * FROM WebUsers WHERE Username=? AND Disabled=0').bind(name).first();
    const hash = await seal(env, u?.Salt || 'none', goodKey(b.key));
    if (!u || !same(hash, u.Hash)) { await byIp.fail(); await byName.fail(); throw new Fail(401, 'Username or password is not correct.'); }
    if (u.TotpOn) {
      if (!b.code) return json({ code: true });
      const s = await totp(u.TotpSecret, b.code, u.TotpLast);
      if (!s) { await byIp.fail(); await byName.fail(); throw new Fail(401, 'That 6-digit code is not correct.'); }
      await env.DB.prepare('UPDATE WebUsers SET TotpLast=? WHERE Id=?').bind(s, u.Id).run();
    }
    await byIp.clear(); await byName.clear(); await log(env, u, 'Signed in', ip);
    return startSession(env, req, u);
  }
};

/* ---------- business data ---------- */
let schemaCache = null;
async function schema(env, fresh) {
  if (schemaCache && !fresh && schemaCache.at > now() - 60) return schemaCache;
  const t = {}; // one query, so it also fits Cloudflare's free limit of 50 queries per request
  for (const c of (await env.DB.prepare("SELECT m.name tbl,p.name,p.type,p.\"notnull\" nn,p.dflt_value,p.pk FROM sqlite_master m JOIN pragma_table_info(m.name) p WHERE m.type='table' AND m.name NOT LIKE 'sqlite_%' AND m.name NOT LIKE '\\_cf%' ESCAPE '\\' AND m.name NOT LIKE 'Web%' ORDER BY m.name,p.cid").all()).results) (t[c.tbl] ||= []).push({ name: c.name, type: c.type, notnull: c.nn, dflt: c.dflt_value, pk: c.pk });
  return schemaCache = { at: now(), t };
}
const tableOf = (s, name) => { const c = s.t[name]; if (!c) throw new Fail(404, 'Unknown table ' + name); return c; };
const pkOf = (cols, row) => { const p = cols.filter(c => c.pk); return p.length ? p.map(c => c.name) : ['rowid']; };
const NOWRITE = new Set(['BusinessChangeAudit', 'SchemaVersion']);
const NATIVE = { PaymentVouchers: /^PVNATIVE-/i, ReceiptVouchers: /^RVNATIVE-/i };
const ADMIN_TABLES = new Set(['PeriodLocks', 'Entities', 'AppSettings', 'EntityAliases']);
const PERIOD = { PaymentVouchers: 'VoucherDate', ReceiptVouchers: 'ReceiptDate', SalesInvoices: 'InvoiceDate', PayrollPeriods: '@', ProvisionPeriods: '@', CostCalculationRuns: '@' };
const ym = v => { const m = /^(\d{4})-(\d\d)/.exec(v || '') || (d => isNaN(d) ? null : [0, d.getFullYear(), d.getMonth() + 1])(new Date(v || NaN)); return m && [+m[1], +m[2]]; };
async function checkLock(env, table, row, seen = new Map()) {
  if (!row || !PERIOD[table]) return;
  const p = PERIOD[table] === '@' ? [+row.Year, +row.Month] : ym(row[PERIOD[table]]); if (!p) return;
  const key = `${row.EntityId}|${p}`; if (!seen.has(key)) seen.set(key, await env.DB.prepare('SELECT 1 x FROM PeriodLocks WHERE EntityId=? AND Year=? AND Month=? AND IsLocked=1').bind(row.EntityId ?? 0, p[0], p[1]).first());
  if (seen.get(key)) throw new Fail(423, `${p[0]}-${String(p[1]).padStart(2, '0')} is locked for this company. Unlock it in Settings first.`);
}
const VIEWS = {
  vouchers: "SELECT v.*,f.AmountWords,f.PayPeriod,f.VoucherPdf,f.PackagePdf,f.RecordedAt,f.ReviewStatus,f.CaptureSource,f.CaptureConfidence,(SELECT COUNT(*) FROM PaymentAttachments a WHERE a.PaymentVoucherId=v.Id) Files FROM PaymentVouchers v LEFT JOIN PaymentVoucherFiles f ON f.PaymentVoucherId=v.Id WHERE (?1=0 OR v.EntityId=?1) ORDER BY v.Id DESC",
  codes: "SELECT EntityId,MAX(substr(VoucherNo,4,instr(substr(VoucherNo,4),'-')-1)) c FROM PaymentVouchers WHERE VoucherNo GLOB 'PV-[A-Z][A-Z]*-[0-9]*' GROUP BY EntityId",
  dups: "SELECT Id,VoucherNo,EntityId,Payee,Currency,Amount,InvoiceNo,VoucherDate FROM PaymentVouchers WHERE (?1<>'' AND lower(trim(InvoiceNo))=lower(trim(?1))) OR (?2>0 AND abs(Amount-?2)<0.005 AND ?3<>'' AND lower(trim(Payee))=lower(trim(?3))) ORDER BY Id DESC LIMIT 6",
  rdups: "SELECT Id,ReceiptNo,EntityId,ReceivedFrom,Currency,Amount,ReferenceNo,ReceiptDate FROM ReceiptVouchers WHERE EntityId=?4 AND ((?1<>'' AND lower(trim(ReferenceNo))=lower(trim(?1))) OR (?2>0 AND abs(Amount-?2)<0.005 AND ?3<>'' AND lower(trim(ReceivedFrom))=lower(trim(?3)))) ORDER BY Id DESC LIMIT 6",
  receipts: "SELECT v.*,f.AmountWords,f.ReceiptPdf,f.PackagePdf,f.RecordedAt,f.ReviewStatus,(SELECT COUNT(*) FROM ReceiptAttachments a WHERE a.ReceiptId=v.Id) Files FROM ReceiptVouchers v LEFT JOIN ReceiptVoucherFiles f ON f.ReceiptId=v.Id WHERE (?1=0 OR v.EntityId=?1) ORDER BY v.Id DESC",
  employees: "SELECT e.*,d.*,e.Id Id,s.LeaveManualAdjustment,s.HRABalanceSet,COALESCE((SELECT SUM(l.LeaveBalanceDeducted-COALESCE((SELECT CASE WHEN json_valid(a.Value) THEN json_extract(a.Value,'$.RestoredDays') ELSE 0 END FROM AppSettings a WHERE a.Key='HrLeaveEarlyReturn:'||l.RecordId),0)) FROM LeaveSettlementRecords l WHERE l.EmployeeNo=e.EmployeeNo COLLATE NOCASE AND l.EntityId=e.EntityId AND COALESCE(l.Status,'Finalized')='Finalized'),0) LeaveDeducted FROM Employees e LEFT JOIN EmployeeDetails d ON d.EmployeeId=e.Id LEFT JOIN HrNativeEmployeeState s ON s.EmployeeId=e.Id WHERE (?1=0 OR e.EntityId=?1) ORDER BY e.IsActive DESC,e.EntityId,e.Name",
  tasks: "SELECT t.*,(SELECT COUNT(*) FROM DailyTaskAttachments a WHERE a.TaskId=t.Id) Files FROM DailyTasks t WHERE (?1=0 OR t.EntityId=?1 OR t.AppliesToAllCompanies=1) ORDER BY t.Status='Completed',t.DueAt",
  invoices: "SELECT i.*,m.ProjectCode,m.RawCustomer FROM SalesInvoices i LEFT JOIN SalesInvoiceMeta m ON m.SalesInvoiceId=i.Id WHERE (?1=0 OR i.EntityId=?1) ORDER BY i.InvoiceDate DESC,i.InvoiceNumber DESC",
  customers: "SELECT c.*,(SELECT group_concat(ProjectCode,', ') FROM CustomerProjectCodes p WHERE p.CustomerId=c.Id) ProjectCodes FROM Customers c WHERE (?1=0 OR c.EntityId=?1) ORDER BY c.ContactName",
  pmcustomers: "SELECT c.*,(SELECT COUNT(*) FROM PMProjects p WHERE p.CustomerId=c.Id) Projects,(SELECT COALESCE(SUM(Amount),0) FROM PMInvoices i WHERE i.CustomerId=c.Id) Invoiced,(SELECT COALESCE(SUM(Amount),0) FROM PMPayments i WHERE i.CustomerId=c.Id) Received FROM PMCustomers c WHERE (?1=0 OR c.EntityId=?1) ORDER BY c.CustomerName",
  pmpayments: "SELECT x.*,r.ReceiptNo,r.ReceiptPdf,r.ReceiptPackagePdf,r.ProofPath FROM PMPayments x LEFT JOIN PMPaymentReceipts r ON r.PaymentId=x.Id WHERE x.CustomerId=?1 ORDER BY x.PaymentDate",
  whtpayments: "SELECT p.*,i.InvoiceNo,i.VendorId,v.Name Vendor,v.TaxStatus,v.DeclarationEvidence,v.DeclarationReference FROM WhtPayments p JOIN WhtInvoices i ON i.Id=p.InvoiceId JOIN WhtVendors v ON v.Id=i.VendorId WHERE (?1=0 OR p.EntityId=?1) ORDER BY p.PaidDate DESC",
  whtinvoices: "SELECT i.*,v.Name Vendor FROM WhtInvoices i JOIN WhtVendors v ON v.Id=i.VendorId WHERE (?1=0 OR i.EntityId=?1) ORDER BY i.InvoiceDate DESC",
  seccheques: "SELECT c.*,a.Party,a.PartyType,a.Number AgreementNo FROM SecurityCheques c JOIN SecurityAgreements a ON a.Id=c.AgreementId WHERE (?1=0 OR c.EntityId=?1) ORDER BY c.ChequeDate DESC",
  merchcats: "SELECT r.Id RunId,r.EntityId,r.Year,r.Month,COALESCE(NULLIF(TRIM(i.ReportingCategory),''),'Unclassified') Category,COUNT(*) Lines,SUM(i.Quantity) Qty,SUM(i.NetRevenue) Net,SUM(COALESCE(i.TotalCost,0)) Cost,SUM(i.TotalCost IS NULL OR i.Status LIKE '%missing%' OR i.Status LIKE '%review%' OR i.Status LIKE '%unclassified%') Blocked FROM CostCalculationRuns r JOIN CostCalculationItems i ON i.RunId=r.Id WHERE (?1=0 OR r.EntityId=?1) AND r.Year=?2 GROUP BY r.Id,5 ORDER BY r.Month DESC,5",
  runs: "SELECT Id,EntityId,Year,Month,TotalRows,TotalSales,Status FROM CostCalculationRuns WHERE (?1=0 OR EntityId=?1) ORDER BY Year DESC,Month DESC",
  tickets: "SELECT p.EntityId,l.EmployeeNo,p.Year,p.Month,SUM(l.AirTicket) Amount FROM PayrollLines l JOIN PayrollPeriods p ON p.Id=l.PayrollPeriodId LEFT JOIN HrPayrollReviewDecisions d ON d.PayrollPeriodId=p.Id WHERE l.AirTicket>0 AND COALESCE(d.Decision,'Accepted')='Accepted' AND (p.Year>2026 OR (p.Year=2026 AND p.Month>=8)) AND (?1=0 OR p.EntityId=?1) GROUP BY p.EntityId,l.EmployeeNo,p.Year,p.Month",
  tb: "SELECT a.* FROM ManagerReportAccountsV6A a WHERE a.SnapshotId=?1 ORDER BY a.AccountCode",
  payrolls: "SELECT p.*,d.Decision,d.Note,(SELECT COUNT(*) FROM PayrollLines l WHERE l.PayrollPeriodId=p.Id) Staff FROM PayrollPeriods p LEFT JOIN HrPayrollReviewDecisions d ON d.PayrollPeriodId=p.Id WHERE (?1=0 OR p.EntityId=?1) ORDER BY p.Year DESC,p.Month DESC,p.EntityId",
  provisions: "SELECT p.*,(SELECT COUNT(*) FROM ProvisionLines l WHERE l.ProvisionPeriodId=p.Id) Staff,(SELECT SUM(LeaveSalary) FROM ProvisionLines l WHERE l.ProvisionPeriodId=p.Id) Leave,(SELECT SUM(Gratuity) FROM ProvisionLines l WHERE l.ProvisionPeriodId=p.Id) Gratuity,(SELECT SUM(AirTicket) FROM ProvisionLines l WHERE l.ProvisionPeriodId=p.Id) Ticket FROM ProvisionPeriods p WHERE (?1=0 OR p.EntityId=?1) ORDER BY p.Year DESC,p.Month DESC,p.EntityId",
  dash: "SELECT (SELECT COUNT(*) FROM DailyTasks WHERE Status<>'Completed' AND (?1=0 OR EntityId=?1 OR AppliesToAllCompanies=1)) tasks,(SELECT COUNT(*) FROM PdcCheques WHERE Status='Pending' AND Direction='Issued' AND (?1=0 OR EntityId=?1)) pdc,(SELECT COUNT(*) FROM PdcCheques WHERE Status='Pending' AND Direction<>'Issued' AND (?1=0 OR EntityId=?1)) pdcIn,(SELECT COALESCE(SUM(AmountMinor),0) FROM PdcCheques WHERE Status='Pending' AND Direction='Issued' AND (?1=0 OR EntityId=?1)) pdcOut,(SELECT COUNT(*) FROM Employees WHERE IsActive=1 AND (?1=0 OR EntityId=?1)) staff,(SELECT COALESCE(SUM(Amount),0) FROM PaymentVouchers WHERE (substr(VoucherDate,1,7)=?2 OR substr(VoucherDate,4)=?3) AND Currency='QAR' AND (?1=0 OR EntityId=?1)) paid,(SELECT COALESCE(SUM(Amount),0) FROM ReceiptVouchers WHERE substr(ReceiptDate,1,7)=?2 AND Currency='QAR' AND (?1=0 OR EntityId=?1)) received,(SELECT COALESCE(SUM(Amount),0) FROM SalesInvoices WHERE substr(InvoiceDate,1,7)=?2 AND IsCancelled=0 AND (?1=0 OR EntityId=?1)) invoiced"
};
function bindable(v) { return v === undefined ? null : typeof v === 'boolean' ? +v : v !== null && typeof v === 'object' ? JSON.stringify(v) : v; }
// {$ref:['Table','KeyColumn',value]} resolves to that row's Id, so parent and child rows save in one atomic batch.
function valueSql(v, args, s) {
  if (v && v.$ref) { tableOf(s, v.$ref[0]); args.push(bindable(v.$ref[2])); return `(SELECT Id FROM ${ident(v.$ref[0])} WHERE ${ident(v.$ref[1])}=?)`; }
  args.push(bindable(v)); return '?';
}
async function saveOps(env, user, ops) {
  if (!Array.isArray(ops) || !ops.length || ops.length > 400) throw new Fail(400, 'Nothing to save.');
  const s = await schema(env), stmts = [], results = [], names = {}, seen = new Map();
  const company = async id => { if (id == null) return ''; if (!(id in names)) names[id] = (await env.DB.prepare('SELECT Name FROM Entities WHERE Id=?').bind(id).first('Name')) || ''; return names[id]; };
  const audit = async (table, action, key, before, after) => {
    const src = after || before || {}, p = PERIOD[table] && PERIOD[table] !== '@' ? ym(src[PERIOD[table]]) : src.Year && src.Month ? [src.Year, src.Month] : null;
    const clip = o => o ? JSON.stringify(o, (k, v) => typeof v === 'string' && v.length > 4000 ? v.slice(0, 4000) + '…' : v) : '';
    if (s.t.BusinessChangeAudit) stmts.push(env.DB.prepare('INSERT INTO BusinessChangeAudit(ChangedUtc,Module,Location,Company,RecordKey,Action,EffectivePeriod,BeforeJson,AfterJson) VALUES(?,?,?,?,?,?,?,?,?)').bind(iso(), 'Web · ' + user.Username, table, await company(src.EntityId ?? before?.EntityId ?? null), String(key ?? ''), action, p ? `${p[0]}-${String(p[1]).padStart(2, '0')}` : '', clip(before), clip(after)));
  };
  for (const op of ops) {
    const cols = tableOf(s, op.table), T = ident(op.table), pk = pkOf(cols);
    if (NOWRITE.has(op.table) || (ADMIN_TABLES.has(op.table) && user.Role !== 'admin' && !(op.table === 'AppSettings' && /^(Web\.|HrLeaveEarlyReturn:)/.test(op.data?.Key || op.key?.Key || '')))) throw new Fail(403, `Only an administrator can change ${op.table}.`);
    const where = (key, args) => Object.entries(key).map(([k, v]) => { if (k !== 'rowid' && !cols.some(c => c.name === k)) throw new Fail(400, `Unknown column ${k}`); return `${ident(k)}=${valueSql(v, args, s)}`; }).join(' AND ');
    if (op.table === 'AuditYearAccountMappingsV2' && op.op !== 'insert') throw new Fail(403, 'An approved audit mapping is locked. Approve a new version instead.');
    if (op.op === 'delete' || op.op === 'update') {
      if (!op.key || !Object.keys(op.key).length) throw new Fail(400, 'Record key missing.');
      const a = [], w = where(op.key, a), old = (await env.DB.prepare(`SELECT * FROM ${T} WHERE ${w} LIMIT 200`).bind(...a).all()).results;
      if (!old.length) { if (op.optional) continue; throw new Fail(404, 'That record no longer exists. Refresh and try again.'); }
      for (const o of old) await checkLock(env, op.table, o, seen);
      const own = NATIVE[op.table]; if (own && old.some(o => !own.test(o.RecordId || ''))) throw new Fail(403, 'This came from Accountants 4.x and is read only, the same as in Windows. Use Copy as new instead.');
      if (op.op === 'delete') { stmts.push(env.DB.prepare(`DELETE FROM ${T} WHERE ${w}`).bind(...a)); for (const o of old) await audit(op.table, 'DELETE', pk.map(k => o[k]).join('|'), o, null); continue; }
      const data = clean(op.data, cols, true), args = [], sets = Object.entries(data).map(([k, v]) => `${ident(k)}=${valueSql(v, args, s)}`);
      if (!sets.length) continue;
      if (op.base && (typeof op.base === 'object' ? Object.entries(op.base).some(([k, v]) => cols.some(c => c.name === k) && String(old[0][k] ?? '') !== String(v ?? '')) : cols.some(c => c.name === 'UpdatedAt') && old[0].UpdatedAt !== op.base)) throw new Fail(409, 'Someone else changed this record while you were editing. Refresh and try again.');
      await checkLock(env, op.table, { ...old[0], ...data }, seen);
      const wa = []; const w2 = where(op.key, wa);
      stmts.push(env.DB.prepare(`UPDATE ${T} SET ${sets.join(',')} WHERE ${w2}`).bind(...args, ...wa));
      const changed = Object.fromEntries(Object.keys(data).filter(k => old[0][k] !== data[k]).map(k => [k, old[0][k]]));
      if (Object.keys(changed).some(k => k !== 'UpdatedAt' && k !== 'UpdatedUtc')) await audit(op.table, 'UPDATE', pk.map(k => old[0][k]).join('|'), { EntityId: old[0].EntityId, ...changed }, Object.fromEntries(Object.keys(changed).map(k => [k, data[k]])));
    } else if (op.op === 'insert' || op.op === 'upsert') {
      const data = clean(op.data, cols, false), args = [], names2 = Object.keys(data), vals = names2.map(k => valueSql(data[k], args, s));
      if (!names2.length) throw new Fail(400, 'Nothing to save.');
      await checkLock(env, op.table, data, seen);
      let sql = `INSERT INTO ${T}(${names2.map(ident)}) VALUES(${vals})`;
      if (op.op === 'upsert') { const on = op.on || pk; const up = names2.filter(n => !on.includes(n)); sql += ` ON CONFLICT(${on.map(ident)}) DO ${up.length ? 'UPDATE SET ' + up.map(n => `${ident(n)}=excluded.${ident(n)}`) : 'NOTHING'}`; }
      if (op.unless) { sql = sql.replace(/ VALUES\((.*)\)$/s, (m, v) => ` SELECT ${v} WHERE NOT EXISTS(SELECT 1 FROM ${T} WHERE ${where(op.unless, args)})`); }
      stmts.push(env.DB.prepare(sql + (cols.some(c => c.name === 'Id') ? ' RETURNING Id' : '')).bind(...args)); results.push([stmts.length - 1, op]);
      if (!op.quiet) await audit(op.table, 'INSERT', data.RecordId || data.VoucherNo || data.Id || '', null, data);
    } else throw new Fail(400, 'Unknown operation.');
  }
  if (!stmts.length) return { ids: [] };
  let res; try { res = await env.DB.batch(stmts); } catch (e) { throw friendly(e); }
  const ids = results.map(([i, op]) => { const id = res[i].results?.[0]?.Id ?? null; if (op.unless && !res[i].results?.length) throw new Fail(409, 'That number was just used by someone else. Save again to take the next one.'); return id; });
  return { ids };
}
function friendly(e) {
  const m = String(e.message || e);
  if (/daily|quota|limit exceeded|exceeded its/i.test(m) && /limit|quota/i.test(m)) return new Fail(507, "Cloudflare's daily free database limit is used up. It resets at 3:00 AM Qatar time, or upgrade to Workers Paid to continue now. Details: " + m.slice(0, 160));
  if (/UNIQUE constraint failed: (.+?)(: SQLITE|$)/.test(m)) return new Fail(409, 'This record already exists (same ' + RegExp.$1.split(',').map(x => x.trim().split('.').pop().replace(/Id$/, '').replace('Entity', 'company').replace(/([a-z])([A-Z])/g, '$1 $2').toLowerCase()).join(' + ') + ').');
  if (/NOT NULL constraint failed: (\S+)/.test(m)) return new Fail(400, RegExp.$1.split('.').pop() + ' is required.');
  if (/CHECK constraint failed: (.+?)(:|$)/.test(m)) return new Fail(400, 'A value is outside the allowed range: ' + RegExp.$1);
  if (/FOREIGN KEY/.test(m)) return new Fail(409, 'This record is linked to other records, so it cannot be changed that way.');
  return new Fail(500, 'Database: ' + m.slice(0, 300));
}
function clean(data, cols, update) {
  const out = {}; for (const [k, v] of Object.entries(data || {})) { const c = cols.find(c => c.name === k); if (!c) throw new Fail(400, `Unknown column ${k}`); if (c.pk && k === 'Id' && (update || v == null || v === '')) continue; out[k] = v; }
  const t = iso(); for (const k of ['UpdatedAt', 'UpdatedUtc']) if (cols.some(c => c.name === k) && !(k in out)) out[k] = t;
  if (!update) for (const k of ['CreatedAt', 'CreatedUtc', 'AddedAt', 'AtUtc']) if (cols.some(c => c.name === k) && !(k in out)) out[k] = t;
  return out;
}

/* ---------- files ---------- */
const cleanPath = p => { p = String(p || '').replace(/\\/g, '/').replace(/^\/+/, ''); if (!p.startsWith('Data/') || p.split('/').some(x => x === '..' || x === '') || p.length > 600) throw new Fail(400, 'Bad file path.'); return p; };
const TYPES = { pdf: 'application/pdf', png: 'image/png', jpg: 'image/jpeg', jpeg: 'image/jpeg', webp: 'image/webp', gif: 'image/gif', heic: 'image/heic' };
const goodSha = s => { s = String(s || '').toLowerCase(); if (!/^[0-9a-f]{64}$/.test(s)) throw new Fail(400, 'Bad checksum.'); return s; };
async function putBlob(env, req, sum) {
  const size = +req.headers.get('content-length');
  if (!(size >= 0) || size > 95e6) throw new Fail(413, 'Files can be up to 95 MB.');
  try { await env.FILES.put('blobs/' + sum, req.body || new Uint8Array(0), { sha256: sum }); } catch (e) { throw new Fail(422, 'The file did not arrive intact. Please try again.'); }
  await env.DB.prepare('INSERT OR IGNORE INTO WebBlobs VALUES(?,?,?)').bind(sum, size, iso()).run();
  return size;
}

const NO_KEY = 'AI is not connected yet. Add OPENAI_API_KEY in Cloudflare, as shown under Settings, AI.';
const aiUrl = env => (env.OPENAI_BASE || 'https://api.openai.com') + '/v1/responses', aiHead = env => ({ authorization: 'Bearer ' + String(env.OPENAI_API_KEY).trim(), 'content-type': 'application/json' });
const aiModel = async env => { const m = (await env.DB.prepare("SELECT Value FROM AppSettings WHERE Key='AIModel'").first('Value').catch(() => '') || '').trim(); return /^[\w.:-]{3,80}$/.test(m) ? m : AI.DEFAULT_MODEL; };
// Archived companies keep all their records. They are only left out of "All companies" lists and totals.
const ARCHIVED = "(SELECT value FROM json_each(COALESCE((SELECT Value FROM AppSettings WHERE Key='Web.Archived' AND json_valid(Value)),'[]')))";
for (const k of Object.keys(VIEWS)) VIEWS[k] = VIEWS[k].replace(/\(\?1=0 OR ((?:\w+\.)?EntityId)=\?1/g, (m, c) => `((?1=0 AND COALESCE(${c},0) NOT IN ${ARCHIVED}) OR ${c}=?1`);
const V = 1, W = 2, A = 3;
const api = {
  'GET me': [V, async (env, u) => json({ id: u.Id, username: u.Username, name: u.FullName, role: u.Role, mustChange: !!u.MustChange, totp: !!u.TotpOn })],
  'POST logout': [V, async (env, u) => { await env.DB.prepare('DELETE FROM WebSessions WHERE Hash=?').bind(u.session).run(); return json({ ok: 1 }, 200, { 'set-cookie': `${COOKIE}=; Path=/; HttpOnly; Secure; SameSite=Strict; Max-Age=0` }); }],
  'POST password': [V, async (env, u, r, b) => {
    const gate = await throttle(env, 'pw:' + u.Id, 8);
    if (!same(await seal(env, u.Salt, goodKey(b.old)), u.Hash)) { await gate.fail(); throw new Fail(401, 'Current password is not correct.'); }
    if (b.old === b.key) throw new Fail(400, 'Choose a different password.');
    const salt = rand(16); await env.DB.batch([env.DB.prepare('UPDATE WebUsers SET Salt=?,Hash=?,MustChange=0 WHERE Id=?').bind(salt, await seal(env, salt, goodKey(b.key)), u.Id), env.DB.prepare('DELETE FROM WebSessions WHERE UserId=? AND Hash<>?').bind(u.Id, u.session)]);
    await log(env, u, 'Password changed'); return json({ ok: 1 });
  }],
  'POST totp': [V, async (env, u, r, b) => {
    if (b.off) { const s = await totp(u.TotpSecret, b.code, u.TotpLast); if (!s) throw new Fail(401, 'That 6-digit code is not correct.'); await env.DB.prepare("UPDATE WebUsers SET TotpOn=0,TotpSecret='' WHERE Id=?").bind(u.Id).run(); await log(env, u, 'Two-step off'); return json({ ok: 1 }); }
    if (u.TotpOn) throw new Fail(409, 'Two-step sign-in is already on.');
    if (!b.code) { const s = [...crypto.getRandomValues(new Uint8Array(32))].map(x => 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'[x & 31]).join(''); await env.DB.prepare('UPDATE WebUsers SET TotpSecret=? WHERE Id=?').bind(s, u.Id).run(); return json({ secret: s, link: `otpauth://totp/nextaccountant:${encodeURIComponent(u.Username)}?secret=${s}&issuer=nextaccountant` }); }
    const s = u.TotpSecret && await totp(u.TotpSecret, b.code, 0); if (!s) throw new Fail(401, 'That 6-digit code is not correct.');
    await env.DB.prepare('UPDATE WebUsers SET TotpOn=1,TotpLast=? WHERE Id=?').bind(s, u.Id).run(); await log(env, u, 'Two-step on'); return json({ ok: 1 });
  }],
  'GET users': [A, async env => json((await env.DB.prepare('SELECT Id,Username,FullName,Role,Disabled,TotpOn,MustChange,LastLogin FROM WebUsers ORDER BY Id').all()).results)],
  'POST users': [A, async (env, u, r, b) => {
    if (b.id) {
      if (b.id === u.Id && (b.role && b.role !== 'admin' || b.disabled)) throw new Fail(400, 'You cannot remove your own administrator access.');
      const t = await env.DB.prepare('SELECT * FROM WebUsers WHERE Id=?').bind(b.id).first(); if (!t) throw new Fail(404, 'User not found.');
      const role = b.role || t.Role; if (!RANK[role]) throw new Fail(400, 'Bad role.');
      const st = [env.DB.prepare('UPDATE WebUsers SET Role=?,Disabled=?,FullName=? WHERE Id=?').bind(role, b.disabled ?? t.Disabled ? 1 : 0, b.name ?? t.FullName, b.id)];
      if (b.key) { const salt = rand(16); st.push(env.DB.prepare("UPDATE WebUsers SET Salt=?,Hash=?,MustChange=1,TotpOn=0,TotpSecret='' WHERE Id=?").bind(salt, await seal(env, salt, goodKey(b.key)), b.id)); }
      if (b.key || b.disabled || role !== t.Role) st.push(env.DB.prepare('DELETE FROM WebSessions WHERE UserId=?').bind(b.id));
      await env.DB.batch(st); await log(env, u, 'User updated', `${t.Username} ${role}${b.disabled ? ' disabled' : ''}${b.key ? ' password reset' : ''}`); return json({ ok: 1 });
    }
    const name = String(b.username || '').trim(); if (!/^[\w.@-]{3,60}$/.test(name)) throw new Fail(400, 'Username needs 3 or more letters, numbers, dots or dashes.'); if (!RANK[b.role]) throw new Fail(400, 'Choose a role.');
    const salt = rand(16); try { await env.DB.prepare('INSERT INTO WebUsers(Username,FullName,Role,Salt,Hash,MustChange,CreatedAt) VALUES(?,?,?,?,?,1,?)').bind(name, String(b.name || ''), b.role, salt, await seal(env, salt, goodKey(b.key)), iso()).run(); } catch (e) { throw friendly(e); }
    await log(env, u, 'User added', `${name} ${b.role}`); return json({ ok: 1 });
  }],
  'GET log': [A, async env => json((await env.DB.prepare('SELECT * FROM WebLog ORDER BY Id DESC LIMIT 300').all()).results)],
  'GET schema': [V, async env => json((await schema(env, true)).t)],
  'POST view': [V, async (env, u, r, b) => { if (!VIEWS[b.name]) throw new Fail(404, 'Unknown view.'); const n = (VIEWS[b.name].match(/\?(\d)/g) || []).reduce((m, x) => Math.max(m, +x[1]), 0); const a = Array.from({ length: n }, (_, i) => bindable(b.args?.[i] ?? 0)); return json((await env.DB.prepare(VIEWS[b.name]).bind(...a).all()).results); }],
  'POST list': [V, async (env, u, r, b) => {
    const cols = tableOf(await schema(env), b.table), args = [], w = [];
    for (const [k, v] of Object.entries(b.where || {})) { if (!cols.some(c => c.name === k)) throw new Fail(400, 'Unknown column ' + k); if (Array.isArray(v)) { w.push(`${ident(k)} IN (SELECT value FROM json_each(?))`); args.push(JSON.stringify(v)); } else if (v === null) w.push(`${ident(k)} IS NULL`); else { w.push(`${ident(k)}=?`); args.push(bindable(v)); } }
    if (b.search) { const t = cols.filter(c => /TEXT|CHAR|^$/i.test(c.type) && !/Json$/.test(c.name)).slice(0, 14); if (t.length) { w.push('(' + t.map(c => `${ident(c.name)} LIKE ?`).join(' OR ') + ')'); t.forEach(() => args.push('%' + b.search + '%')); } }
    if (!b.all && cols.some(c => c.name === 'EntityId') && !['EntityAliases', 'PeriodLocks'].includes(b.table) && !Object.keys(b.where || {}).some(k => /Id$/.test(k))) w.push(`COALESCE(EntityId,0) NOT IN ${ARCHIVED}`);
    if (b.table === 'AppSettings') w.push("Key NOT LIKE '%Dpapi%' AND Key NOT LIKE '%Token%' AND Key NOT LIKE '%Secret%'");
    const W = w.length ? ' WHERE ' + w.join(' AND ') : '', o = b.order ? ident(b.order) + (b.desc ? ' DESC' : '') : 'rowid DESC', lim = Math.min(+b.limit || 1000, 5000);
    const sel = b.columns ? b.columns.map(c => { if (!cols.some(x => x.name === c)) throw new Fail(400, 'Unknown column ' + c); return ident(c); }).join(',') : '*';
    return json((await env.DB.prepare(`SELECT ${sel} FROM ${ident(b.table)}${W} ORDER BY ${o} LIMIT ${lim} OFFSET ${+b.offset | 0}`).bind(...args).all()).results);
  }],
  'POST locks': [A, async (env, u, r, b) => { // lock or unlock many months in one step
    const E = (b.entities || []).map(Number).filter(Number.isInteger), M = (b.months || []).map(Number).filter(m => m >= 1 && m <= 12), y = +b.year, on = b.on ? 1 : 0; if (!E.length || !M.length || !(y > 1999 && y < 2100)) throw new Fail(400, 'Choose at least one company and month.');
    const names = (await env.DB.prepare('SELECT Name FROM Entities WHERE Id IN (SELECT value FROM json_each(?)) ORDER BY Name').bind(JSON.stringify(E)).all()).results.map(x => x.Name); if (names.length !== new Set(E).size) throw new Fail(400, 'A company was not found.');
    await env.DB.batch([env.DB.prepare('INSERT INTO PeriodLocks(EntityId,Year,Month,IsLocked,LockedAt,LockedBy) SELECT e.value,?2,m.value,?3,?4,?5 FROM json_each(?1) e,json_each(?6) m WHERE true ON CONFLICT(EntityId,Year,Month) DO UPDATE SET IsLocked=excluded.IsLocked,LockedAt=excluded.LockedAt,LockedBy=excluded.LockedBy WHERE IsLocked<>excluded.IsLocked').bind(JSON.stringify(E), y, on, iso(), u.Username, JSON.stringify(M)),
      env.DB.prepare('INSERT INTO BusinessChangeAudit(ChangedUtc,Module,Location,Company,RecordKey,Action,EffectivePeriod,BeforeJson,AfterJson) VALUES(?,?,?,?,?,?,?,?,?)').bind(iso(), 'Web · ' + u.Username, 'PeriodLocks', names.join(', '), `${y}: months ${M.join(', ')}`, on ? 'LOCK' : 'UNLOCK', String(y), '', JSON.stringify({ IsLocked: on, Year: y, Months: M, Companies: names }))]); return json({ ok: 1 });
  }],
  'POST save': [W, async (env, u, r, b) => json(await saveOps(env, u, b.ops))],
  // Voucher and receipt numbers: next free number in the PREFIX0001 series, same rule as Windows.
  'POST number': [V, async (env, u, r, b) => { const m = { pv: ['PaymentVouchers', 'VoucherNo'], rv: ['ReceiptVouchers', 'ReceiptNo'] }[b.kind]; if (!m || !/^[A-Z]+-[A-Z0-9]{2,4}-\d\d$/.test(b.prefix || '')) throw new Fail(400, 'Bad number prefix.'); const L = b.prefix.length; const x = await env.DB.prepare(`SELECT MAX(CAST(substr(${m[1]},${L + 1}) AS INTEGER)) n FROM ${m[0]} WHERE substr(${m[1]},1,${L})=? COLLATE NOCASE AND length(${m[1]})=${L + 4}`).bind(b.prefix).first('n'); return json({ number: b.prefix + String((x || 0) + 1).padStart(4, '0') }); }],
  'GET ai': [V, async env => {
    const m = iso().slice(0, 7), x = await env.DB.prepare("SELECT COUNT(*) n,COALESCE(SUM(json_extract(Detail,'$.in')),0) i,COALESCE(SUM(json_extract(Detail,'$.out')),0) o FROM WebLog WHERE Action='AI read' AND At>=?").bind(m).first();
    return json({ ready: !!env.OPENAI_API_KEY, model: await aiModel(env), reads: x.n, tokensIn: x.i, tokensOut: x.o });
  }],
  'POST aicheck': [A, async (env, u) => { // a real, tiny request: proves the key, the credit and the model together
    if (!env.OPENAI_API_KEY) throw new Fail(503, NO_KEY); const model = await aiModel(env), res = await fetch(aiUrl(env), { method: 'POST', headers: aiHead(env), body: JSON.stringify({ model, store: false, input: 'Reply with the single word OK.', max_output_tokens: 200 }) }), t = await res.text();
    if (!res.ok) throw new Fail(502, AI.explain(res.status, t)); await log(env, u, 'AI key checked', model); return json({ ok: 1, model });
  }],
  'POST aisif': [W, async (env, u, r, b) => { // masked SIF checker summary in, structured review out
    if (!env.OPENAI_API_KEY) throw new Fail(503, NO_KEY); const text = String(b.text || '').slice(0, 24000); if (text.length < 20) throw new Fail(400, 'Nothing to review.');
    if (await env.DB.prepare("SELECT COUNT(*) n FROM WebLog WHERE Action='AI SIF review' AND At>=?").bind(iso().slice(0, 10)).first('n') >= 100) throw new Fail(429, 'Today\'s limit of 100 SIF reviews is used up. This protects your OpenAI credit.');
    const model = await aiModel(env); let res, t; try { res = await fetch(aiUrl(env), { method: 'POST', headers: aiHead(env), signal: AbortSignal.timeout(120000), body: JSON.stringify({ model, store: false, input: [{ role: 'user', content: [{ type: 'input_text', text: AI.SIF.prompt.join('\n') + '\n\nChecker results:\n' + text }] }], text: { format: { type: 'json_schema', name: AI.SIF.name, description: AI.SIF.about, strict: true, schema: AI.SIF.schema } } }) }); t = await res.text(); } catch { throw new Fail(504, 'OpenAI did not answer in time. The checks on screen still apply.'); }
    if (!res.ok) { await log(env, u, 'AI SIF review failed', String(res.status)); throw new Fail(502, AI.explain(res.status, t)); }
    let out, x; try { x = JSON.parse(t); out = JSON.parse(AI.outputText(x)); } catch { } await log(env, u, 'AI SIF review', JSON.stringify({ model, in: x?.usage?.input_tokens || 0, out: x?.usage?.output_tokens || 0 })); if (!out) throw new Fail(502, 'OpenAI returned no usable answer. The checks on screen still apply.'); return json({ model, result: out });
  }],
  // The file arrives as base64 text and is streamed straight through between the two halves of the request, so the server never holds or stores it.
  'PUT ai': [W, async (env, u, r) => {
    if (!env.OPENAI_API_KEY) throw new Fail(503, NO_KEY); let m; try { m = JSON.parse(decodeURIComponent(r.headers.get('x-ai') || '')); } catch { throw new Fail(400, 'Bad request.'); }
    const k = Object.hasOwn(AI.KINDS, m.kind) && AI.KINDS[m.kind], len = +r.headers.get('content-length'); if (!k) throw new Fail(400, 'Unknown document kind.'); if (!(len > 0) || !r.body) throw new Fail(400, 'The document is empty.'); if (len > k.max * 1.37e6 + 1000) throw new Fail(413, `This document is over ${k.max} MB.`);
    const today = await env.DB.prepare("SELECT COUNT(*) n FROM WebLog WHERE Action='AI read' AND At>=?").bind(iso().slice(0, 10)).first('n'); if (today >= 400) throw new Fail(429, 'Today\'s limit of 400 document reads is used up. This protects your OpenAI credit.');
    const model = await aiModel(env), parts = AI.buildRequest(m.kind, model, m, m.entity); if (!parts) throw new Fail(415, m.kind === 'approval' ? 'Approval proof must be a screenshot, photo or PDF.' : 'Use a PDF, image, Word, Excel, CSV or text file.');
    const [head, tail] = parts.map(x => enc.encode(x)), { readable, writable } = new FixedLengthStream(head.length + len + tail.length);
    const pump = (async () => { let w = writable.getWriter(); await w.write(head); w.releaseLock(); await r.body.pipeTo(writable, { preventClose: true }); w = writable.getWriter(); await w.write(tail); await w.close(); })().catch(() => {});
    let res, t; try { res = await fetch(aiUrl(env), { method: 'POST', headers: aiHead(env), body: readable, signal: AbortSignal.timeout(170000) }); t = await res.text(); await pump; } catch (e) { throw new Fail(504, 'OpenAI did not answer in time. Try again, or enter the details by hand.'); }
    if (!res.ok) { await log(env, u, 'AI read failed', `${m.kind} ${res.status}`); throw new Fail(502, AI.explain(res.status, t)); }
    let out, x; try { x = JSON.parse(t); out = JSON.parse(AI.outputText(x)); } catch { } await log(env, u, 'AI read', JSON.stringify({ kind: m.kind, file: String(m.name || '').slice(0, 120), model, in: x?.usage?.input_tokens || 0, out: x?.usage?.output_tokens || 0 }));
    if (!out) throw new Fail(502, 'OpenAI returned no usable answer for this document. Enter the details by hand.'); return json({ model, result: out });
  }],
  'POST chat': [W, async (env, u, r, b) => {
    if (!env.OPENAI_API_KEY) throw new Fail(503, NO_KEY); const msgs = (Array.isArray(b.messages) ? b.messages : []).slice(-12).filter(m => /^(user|assistant)$/.test(m?.role) && typeof m.text === 'string').map(m => ({ role: m.role, content: m.text.slice(0, 4000) })); if (msgs.at(-1)?.role !== 'user') throw new Fail(400, 'Type a question first.');
    if (await env.DB.prepare("SELECT COUNT(*) n FROM WebLog WHERE Action='AI chat' AND At>=?").bind(iso().slice(0, 10)).first('n') >= 300) throw new Fail(429, 'Today\'s limit of 300 ZEE questions is used up. This protects your OpenAI credit.');
    const E = (await env.DB.prepare(`SELECT Id,Name FROM Entities WHERE IsActive<>0 AND Id NOT IN ${ARCHIVED}`).all()).results, key = x => String(x || '').toLowerCase().replace(/^the /, '').replace(/[^a-z0-9]/g, ''), co = n => { const k = key(n); return k ? E.find(e => key(e.Name) === k) || E.find(e => key(e.Name).startsWith(k) || k.startsWith(key(e.Name))) : null; }, name = id => E.find(e => e.Id === id)?.Name || '', cur = E.find(e => e.Id === +b.company), y = +b.year || 0, mo = +b.month || 0;
    const screens = Object.keys(b.screens || {}).filter(k => /^[\w &]{2,40}$/.test(k)).slice(0, 40), model = await aiModel(env), tools = AI.CHAT_TOOLS(screens), instructions = AI.chatRules({ today: iso().slice(0, 10), company: cur?.Name || 'none, all companies', period: `${y}-${String(mo).padStart(2, '0')}`, companies: E.map(e => e.Name) }) + '\nScreens: ' + screens.map(k => `${k} (${String(b.screens[k]).slice(0, 40)})`).join('; '), actions = [], input = [...msgs]; let text = '', tin = 0, tout = 0;
    const find = async a => { const f = Object.hasOwn(AI.FIND, a.register) && AI.FIND[a.register]; if (!f) return { error: 'unknown register' }; const [from, cols, txt, ent, date, amt, cur2] = f, w = [], v = [], p = x => { v.push(x); return '?' + v.length; }, c = !a.company || a.company === 'current' ? cur : a.company === 'all' ? null : co(a.company); if (a.company && !['current', 'all'].includes(a.company) && !c) return { error: 'unknown company', companies: E.map(e => e.Name) };
      w.push(c ? `${ent}=${p(c.Id)}` : `COALESCE(${ent},0) NOT IN ${ARCHIVED}`); for (const t of String(a.text || '').split(/\s+/).filter(Boolean).slice(0, 6)) { const n = p('%' + t.replace(/[%_\\]/g, '\\$&') + '%'); w.push('(' + txt.map(x => `${x} LIKE ${n} ESCAPE '\\'`).join(' OR ') + ')'); } if (date !== "''") { if (/^\d{4}-\d\d-\d\d$/.test(a.from)) w.push(`${date}>=${p(a.from)}`); if (/^\d{4}-\d\d-\d\d$/.test(a.to)) w.push(`${date}<=${p(a.to)}`); }
      const W = w.join(' AND '), [R, T] = await env.DB.batch([env.DB.prepare(`SELECT ${cols} FROM ${from} WHERE ${W} ORDER BY ${date === "''" ? txt[0] : date + ' DESC'} LIMIT 25`).bind(...v), env.DB.prepare(`SELECT ${cur2} currency,COUNT(*) n,ROUND(SUM(${amt}),2) total FROM ${from} WHERE ${W} GROUP BY 1`).bind(...v)]);
      return { matches: T.results.reduce((n, t) => n + t.n, 0), totals: amt === '0' ? undefined : T.results, rows: R.results.map(({ EntityId, ...x }) => ({ company: name(EntityId), ...Object.fromEntries(Object.entries(x).map(([k, z]) => [k, typeof z === 'string' ? z.slice(0, 220) : z])) })) }; };
    for (let i = 0; i < 6 && !text; i++) {
      let res, t; try { res = await fetch(aiUrl(env), { method: 'POST', headers: aiHead(env), body: JSON.stringify({ model, store: false, instructions, input, tools, max_output_tokens: 3000, ...(i === 5 ? { tool_choice: 'none' } : {}) }), signal: AbortSignal.timeout(110000) }); t = await res.text(); } catch { throw new Fail(504, 'OpenAI did not answer in time. Try again.'); }
      if (!res.ok) { await log(env, u, 'AI chat failed', String(res.status)); throw new Fail(502, AI.explain(res.status, t)); } const x = JSON.parse(t); tin += x.usage?.input_tokens || 0; tout += x.usage?.output_tokens || 0; const calls = (x.output || []).filter(o => o.type === 'function_call').slice(0, 4);
      if (!calls.length) { text = AI.outputText(x) || 'I could not answer that. Try asking in another way.'; break; }
      for (const c of calls) { let a = {}, out; try { a = JSON.parse(c.arguments); } catch { } try { if (c.name === 'search_records') out = await find(a); else if (c.name === 'open_screen') { const e = a.company && a.company !== 'all' ? co(a.company) : null; if (a.company && a.company !== 'all' && !e) out = { error: 'unknown company' }; else { actions.push({ type: 'open', screen: screens.includes(a.screen) ? a.screen : '', companyId: a.company === 'all' ? 0 : e?.Id, month: a.month >= 1 && a.month <= 12 ? a.month : 0, year: a.year > 2000 && a.year < 2100 ? a.year : 0 }); out = { opened: true }; } } else if (c.name === 'draft_task') { actions.push({ type: 'task', task: { ...a, companyId: co(a.company)?.Id || cur?.Id || null } }); out = { form_opened: true, saved: false }; } else out = { error: 'unknown tool' }; } catch (e) { console.error(e); out = { error: 'search failed' }; } input.push({ type: 'function_call', call_id: c.call_id, name: c.name, arguments: c.arguments }, { type: 'function_call_output', call_id: c.call_id, output: JSON.stringify(out).slice(0, 24000) }); }
    }
    text = String(text || 'That needed too many steps. Ask for one part at a time.').slice(0, 8000); await env.DB.batch([env.DB.prepare('INSERT INTO AiAgentChatHistory(CreatedAt,Role,Text) VALUES(?,?,?)').bind(iso().slice(0, 19), 'user', msgs.at(-1).content), env.DB.prepare('INSERT INTO AiAgentChatHistory(CreatedAt,Role,Text) VALUES(?,?,?)').bind(iso().slice(0, 19), 'assistant', text)]); await log(env, u, 'AI chat', JSON.stringify({ model, in: tin, out: tout })); return json({ text, actions });
  }],
  'POST folders': [V, async env => json((await env.DB.prepare("SELECT a,CASE WHEN instr(rest,'/')>0 THEN substr(rest,1,instr(rest,'/')-1) ELSE '' END b,COUNT(*) n,SUM(Size) size FROM (SELECT CASE WHEN instr(substr(Path,6),'/')>0 THEN substr(Path,6,instr(substr(Path,6),'/')-1) ELSE '' END a,substr(Path,6+instr(substr(Path,6),'/')) rest,Size FROM WebFiles) GROUP BY 1,2 ORDER BY 1,2").all()).results)],
  'GET file': [V, async (env, u, r, b, q) => {
    const p = cleanPath(q.get('p')), f = await env.DB.prepare('SELECT * FROM WebFiles WHERE Path=?').bind(p).first();
    if (!f) throw new Fail(404, 'This file is not in storage: ' + p.split('/').pop());
    const o = await env.FILES.get('blobs/' + f.Sha); if (!o) throw new Fail(404, 'The stored file is missing.');
    const name = p.split('/').pop(), type = TYPES[name.split('.').pop().toLowerCase()];
    return new Response(o.body, { headers: { 'content-type': type || 'application/octet-stream', 'content-length': o.size, 'cache-control': 'private, no-store', 'x-content-type-options': 'nosniff', 'x-sha256': f.Sha, 'content-disposition': `${type && !q.get('dl') ? 'inline' : 'attachment'}; filename*=UTF-8''${encodeURIComponent(name).replace(/['()*]/g, c => '%' + c.charCodeAt(0).toString(16))}` } });
  }],
  'PUT file': [W, async (env, u, r, b, q) => { const p = cleanPath(q.get('p')), s = goodSha(q.get('sha')); if (q.get('new') && await env.DB.prepare('SELECT 1 x FROM WebFiles WHERE Path=?').bind(p).first()) throw new Fail(409, 'A file with that name already exists.'); const size = await putBlob(env, r, s); await env.DB.prepare('INSERT INTO WebFiles VALUES(?1,?2,?3,?4,?5) ON CONFLICT(Path) DO UPDATE SET Sha=?2,Size=?3,At=?4,ByUser=?5').bind(p, s, size, iso(), u.Username).run(); return json({ path: p }); }],
  'POST files': [V, async (env, u, r, b) => { const p = String(b.prefix || 'Data/').replace(/[%_\\]/g, '\\$&'); return json((await env.DB.prepare("SELECT Path,Size,At,ByUser FROM WebFiles WHERE Path LIKE ? ESCAPE '\\' ORDER BY Path LIMIT 6000").bind(p + '%').all()).results); }],
  ...xeroRoutes({ Fail, json, log, iso, sha, V, W, A }),
  /* backup import and export */
  'PUT blob': [A, async (env, u, r, b, q) => json({ size: await putBlob(env, r, goodSha(q.get('sha'))) })],
  'GET blob': [A, async (env, u, r, b, q) => { const o = await env.FILES.get('blobs/' + goodSha(q.get('sha'))); if (!o) throw new Fail(404, 'Missing file.'); return new Response(o.body, { headers: { 'content-type': 'application/octet-stream', 'content-length': o.size, 'cache-control': 'private, no-store' } }); }],
  'POST missing': [A, async (env, u, r, b) => json((await env.DB.prepare('SELECT value s FROM json_each(?) WHERE value NOT IN (SELECT Sha FROM WebBlobs)').bind(JSON.stringify(b.shas)).all()).results.map(x => x.s))],
  'PUT index': [A, async (env, u, r) => { // body: [[path, sha, size], ...] — swaps the live file list in one step.
    const body = await r.text(); await env.DB.batch([env.DB.prepare('DELETE FROM WebFiles WHERE Path NOT LIKE ?').bind('Data/Web/%'), env.DB.prepare("INSERT OR REPLACE INTO WebFiles SELECT json_extract(value,'$[0]'),json_extract(value,'$[1]'),json_extract(value,'$[2]'),?,? FROM json_each(?)").bind(iso(), u.Username, body)]);
    const gone = await env.DB.prepare('SELECT COUNT(*) n FROM WebFiles WHERE Sha NOT IN (SELECT Sha FROM WebBlobs)').first('n'); if (gone) throw new Fail(409, gone + ' files are listed but were not uploaded. Run the import again.'); return json({ ok: 1 });
  }],
  'POST wipe': [A, async (env, u) => { // clears business tables, children first, ready for a restore
    const list = (await env.DB.prepare("SELECT name,sql FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '\\_cf%' ESCAPE '\\' AND name NOT LIKE 'Web%'").all()).results;
    const left = new Map(list.map(t => [t.name, [...(t.sql || '').matchAll(/REFERENCES\s+"?(\w+)/gi)].map(m => m[1]).filter(n => n !== t.name)])), order = [];
    while (left.size) { const free = [...left.keys()].filter(n => ![...left].some(([k, d]) => k !== n && d.includes(n))); if (!free.length) throw new Fail(500, 'Tables refer to each other in a loop.'); for (const n of free) { order.push(n); left.delete(n); } }
    const part = order.slice(0, 40); if (part.length) await env.DB.batch(part.map(n => env.DB.prepare(`DROP TABLE ${ident(n)}`))); schemaCache = null; if (order.length <= 40) await log(env, u, 'Business data cleared for restore'); return json({ left: order.length - part.length });
  }],
  'POST ddl': [A, async (env, u, r, b) => { for (const s of b.sql) if (!/^\s*CREATE\s+(TABLE|INDEX|UNIQUE\s+INDEX)\s/i.test(s) || /["\s]Web[A-Z]\w*["\s(]/.test(s.slice(0, 90))) throw new Fail(400, 'Unexpected statement: ' + s.slice(0, 60)); try { for (let i = 0; i < b.sql.length; i += 60) await env.DB.batch(b.sql.slice(i, i + 60).map(s => env.DB.prepare(s))); } catch (e) { throw friendly(e); } schemaCache = null; return json({ ok: 1 }); }],
  // body is a JSON array of rows, passed straight to SQLite's json_each so nothing is reinterpreted on the way
  'PUT rows': [A, async (env, u, r, b, q) => { const cols = q.get('cols').split(','), body = await r.text(); try { const x = await env.DB.prepare(`INSERT INTO ${ident(q.get('table'))}(${cols.map(ident)}) SELECT ${cols.map((_, i) => `json_extract(value,'$[${i}]')`)} FROM json_each(?)`).bind(body).run(); return json({ rows: x.meta.changes }); } catch (e) { throw friendly(e); } }],
  'POST base': [A, async (env, u, r, b) => { const st = BASE.split(';\n--;\n'), i = +b.from || 0; await env.DB.batch(st.slice(i, i + 40).map(x => env.DB.prepare(x.replace(/;\s*$/, '')))); schemaCache = null; return json({ next: i + 40 < st.length ? i + 40 : null }); }],
  'GET counts': [A, async (env, u, r, b, q) => { const s = await schema(env, true), n = Object.keys(s.t), i = +q.get('from') || 0, p = n.slice(i, i + 40), out = {}; if (p.length) { const x = await env.DB.batch(p.map(t => env.DB.prepare(`SELECT COUNT(*) n FROM ${ident(t)}`))); p.forEach((t, k) => out[t] = x[k].results[0].n); } return json({ counts: out, next: i + 40 < n.length ? i + 40 : null }); }],
  'GET ddl': [A, async env => json((await env.DB.prepare("SELECT type,name,sql FROM sqlite_master WHERE sql IS NOT NULL AND type IN ('table','index') AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '\\_cf%' ESCAPE '\\' AND tbl_name NOT LIKE 'Web%'").all()).results)],
  'GET dump': [A, async (env, u, r, b, q) => { const t = q.get('table'), cols = tableOf(await schema(env), t).map(c => ident(c.name)); try { const x = await env.DB.prepare(`SELECT json_group_array(json_array(${cols})) j,COUNT(*) n,MAX(rowid) m FROM (SELECT rowid,* FROM ${ident(t)} WHERE rowid>? ORDER BY rowid LIMIT ?)`).bind(+q.get('after'), Math.min(+q.get('limit') || 200, 2000)).first(); return new Response(x.j, { headers: { 'content-type': 'application/json', 'x-count': x.n, 'x-last': x.m ?? 0, 'cache-control': 'no-store' } }); } catch (e) { if (/too big|TOOBIG|too large/i.test(e.message)) throw new Fail(413, 'smaller'); throw friendly(e); } }],
  'GET index': [A, async env => json((await env.DB.prepare('SELECT Path,Sha,Size FROM WebFiles ORDER BY Path').all()).results.map(f => [f.Path, f.Sha, f.Size]))],
  'GET backups': [V, async env => json({ list: (await env.DB.prepare('SELECT * FROM WebBackups WHERE Done=1 ORDER BY At DESC LIMIT 200').all()).results, storage: await env.DB.prepare('SELECT COUNT(*) files,COALESCE(SUM(Size),0) bytes FROM WebBlobs').first(), live: await env.DB.prepare('SELECT COUNT(*) files,COALESCE(SUM(Size),0) bytes FROM WebFiles').first() })],
  'PUT backup': [A, async (env, u, r, b, q) => { const id = q.get('id'); if (!/^[\w-]{8,60}$/.test(id)) throw new Fail(400, 'Bad backup id.'); await env.FILES.put(`backups/${id}.json`, await r.text()); await env.DB.prepare('INSERT OR REPLACE INTO WebBackups VALUES(?,?,?,?,?,?,1,?)').bind(id, q.get('kind'), iso(), q.get('source') || '', +q.get('files'), +q.get('bytes'), u.Username).run(); await log(env, u, 'Backup saved', id); return json({ ok: 1 }); }],
  'GET backup': [A, async (env, u, r, b, q) => { const id = q.get('id'); if (!/^[\w-]{8,60}$/.test(id || '')) throw new Fail(400, 'Bad backup id.'); const o = await env.FILES.get(`backups/${id}.json`); if (!o) throw new Fail(404, 'Backup not found.'); return new Response(o.body, { headers: { 'content-type': 'application/json', 'cache-control': 'no-store' } }); }]
};

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    if (!url.pathname.startsWith('/api/')) return env.ASSETS.fetch(req);
    try {
      const name = `${req.method} ${url.pathname.slice(5)}`, raw = req.method === 'PUT';
      if (req.method !== 'GET') {
        if (req.headers.get('origin') !== url.origin) throw new Fail(403, 'Request blocked.');
        if (req.method === 'POST' && !(req.headers.get('content-type') || '').startsWith('application/json')) throw new Fail(415, 'JSON expected.');
      }
      const body = req.method === 'POST' ? await req.json().catch(() => { throw new Fail(400, 'Bad request.'); }) : null;
      if (open[name]) return await open[name](env, req, body, url.searchParams);
      const h = api[name]; if (!h) throw new Fail(404, 'Not found.');
      const user = await session(env, req);
      if (RANK[user.Role] < h[0]) throw new Fail(403, 'Your account does not have access to this.');
      if (user.MustChange && !['GET me', 'POST password', 'POST logout'].includes(name)) throw new Fail(403, 'Choose your own password first.');
      return await h[1](env, user, req, body, url.searchParams);
    } catch (e) {
      if (!(e instanceof Fail)) console.error(e.stack || e);
      return json({ error: e instanceof Fail ? e.message : 'Something went wrong on the server.', retry: e.retry }, e.status || 500);
    }
  }
};
