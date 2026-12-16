// Runs app/statement.js (and ocr.js's category guess) in a vm over the
// synthetic statements in tests/fixtures/statement-pdfs.mjs plus a few more
// invented here, and writes test/fixtures/statement_golden.json and
// lib/statement/statement_tables.g.dart. Every name, number and amount is
// made up: real statements never enter the repo.
// Run from the repo root: node app_flutter/tool/statement/gen_statement_golden.mjs
import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { STATEMENT_FIXTURES } from '../../../tests/fixtures/statement-pdfs.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');

// A whole top-level function's source, by name.
function grabFn(src, name) {
  const at = src.indexOf(`function ${name}(`);
  if (at < 0) throw new Error(`no ${name}`);
  let i = src.indexOf('{', at), depth = 0;
  for (; i < src.length; i++) {
    if (src[i] === '{') depth++;
    else if (src[i] === '}' && --depth === 0) break;
  }
  return src.slice(at, i + 1);
}
function grabConst(src, name) {
  const at = src.indexOf(`const ${name} = [`);
  if (at < 0) throw new Error(`no ${name}`);
  const end = src.indexOf('\n];', at);
  return src.slice(at, end + 3);
}

const ocr = read('app/ocr.js');
const script = read('app/script.js');
const NOW = Date.UTC(2026, 9, 25, 4, 0, 0); // 2026-10-25 12:00 MYT

let n = 0;
const ctx = {
  console,
  document: { getElementById: () => null, addEventListener() {}, querySelectorAll: () => [] },
  navigator: {},
  window: {},
  state: null,
  uid: () => `id${++n}`,
  tr: (s, v) => (v ? s.replace(/\{(\w+)\}/g, (_, k) => (k in v ? v[k] : `{${k}}`)) : s),
  todayISO: () => '2026-10-25',
};
vm.createContext(ctx);
vm.runInContext(`Date.now = () => ${NOW};`, ctx);
const extra = [
  grabConst(ocr, 'SCAN_CATEGORY_SEEDS'), grabFn(ocr, 'scanGuessCategory'),
  grabFn(script, 'isIslamic'), grabFn(script, 'islamicInstalment'),
  'function scanAllCategories() { const s = new Set(); for (const e of state.dailyExpenses || []) if (e.kind === "expense" && e.category) s.add(e.category); for (const c of ["Food","Groceries","Transport","Fuel","Bills","Shopping","Health","Books","Entertainment","Others"]) s.add(c); return [...s]; }',
  'function walletById(id) { return (state.wallets || []).find((w) => w.id === id) || null; }',
  'function findSystemDebtPool() { return (state.budgetPools || []).find((p) => p.system === "debt"); }',
].join('\n');
const src = read('app/statement.js');
const names = [...src.matchAll(/^(?:const|let)\s+([A-Za-z_$][\w$]*)\s*=/gm)].map((m) => m[1]);
vm.runInContext(`${extra}\n${src}\n;Object.assign(globalThis, {SCAN_CATEGORY_SEEDS, ${names.join(',')}});`, ctx);
const S = ctx;

/* ---------- more invented statements ---------- */
function sheet(lines, lh = 12) {
  const segs = [];
  lines.forEach((line, i) => { for (const [x, t] of line) segs.push([x, 800 - i * lh, t]); });
  return segs;
}
// Maybank savings account: dd/mm rows with +/- amounts, continuation lines.
function maybankAccount() {
  return [sheet([
    [[30, 'Maybank Islamic Berhad'], [380, 'TARIKH PENYATA'], [480, '31/10/26']],
    [[30, 'ALI BIN ABU'], [380, 'STATEMENT DATE']],
    [[30, 'SAVINGS ACCOUNT-I'], [380, 'NOMBOR AKAUN'], [480, '000000000000']],
    [[30, 'URUSNIAGA AKAUN / ACCOUNT TRANSACTIONS']],
    [[30, 'ENTRY DATE'], [100, 'TRANSACTION DESCRIPTION'], [380, 'AMOUNT'], [480, 'BALANCE']],
    [[30, 'BEGINNING BALANCE'], [480, '2,500.00']],
    [[30, '01/10'], [100, 'TRANSFER FR A/C'], [380, '1,800.00+'], [480, '4,300.00']],
    [[100, 'GAJI CONTOH SDN BHD']],
    [[100, '*']],
    [[30, '04/10'], [100, 'DUITNOW PAYMENT'], [380, '35.50-'], [480, '4,264.50']],
    [[100, 'KEDAI MAKAN CONTOH']],
    [[100, 'MBBQR000000']],
    [[30, '09/10'], [100, 'PAYMENT FR A/C'], [380, '250.00-'], [480, '4,014.50']],
    [[100, 'TENAGA NASIONAL']],
    [[30, '15/10'], [100, 'PROFIT PAID'], [380, '.01+'], [480, '4,014.51']],
    [[30, '20/10'], [100, 'TRANSFER TO A/C'], [380, '420.00-'], [480, '3,594.51']],
    [[100, 'CONTOH FINANCE KERETA']],
    [[30, 'ENDING BALANCE :'], [480, '3,594.51']],
    [[30, 'TOTAL DEBIT :'], [480, '705.50']],
    [[30, 'TOTAL CREDIT :'], [480, '1,800.01']],
  ])];
}
// An e-wallet statement with day-month names, CR/DR markers and no balances.
function ewalletStatement() {
  return [sheet([
    [[30, "Touch 'n Go eWallet transaction statement"]],
    [[30, 'TNG Digital Sdn Bhd'], [380, 'Statement Date'], [480, '30 Sep 2026']],
    [[30, 'Date'], [100, 'Description'], [480, 'Amount']],
    [[30, '02 Sep'], [100, 'Reload via Online Banking'], [480, '100.00 CR']],
    [[30, '03 Sep'], [100, 'TOL CONTOH PLAZA'], [480, '2.10 DR']],
    [[30, '05 Sep 2026'], [100, 'PETRONAS CONTOH JAYA'], [480, '50.00 DR']],
    [[30, '11 Sep'], [100, 'Cashback contoh'], [480, '1.20 CR']],
    [[30, '14 Sep'], [100, 'NASI LEMAK CONTOH'], [480, '-8.50']],
  ])];
}
// A card statement from an unknown bank: no layout, card words in the header.
function genericCard() {
  return [sheet([
    [[30, 'CONTOH ISLAMIC BANK'], [380, 'CREDIT CARD STATEMENT']],
    [[30, 'Visa Platinum'], [380, 'Statement Date 12/10/2026']],
    [[30, 'Date'], [100, 'Description'], [480, 'Amount']],
    [[30, 'Previous balance'], [480, '300.00']],
    [[30, '14/09/2026'], [100, 'GUARDIAN CONTOH'], [480, '32.90']],
    [[30, '20/09/2026'], [100, 'PAYMENT RECEIVED'], [480, '300.00 CR']],
    [[30, '01/10/2026'], [100, 'GRAB CONTOH'], [480, '18.00']],
    [[30, 'Closing balance'], [480, '50.90']],
  ])];
}

const FIXTURES = { ...STATEMENT_FIXTURES, maybankAccount, ewalletStatement, genericCard };

// Segments → points with an approximate Helvetica width (0.5 em per char).
const pointsOf = (pages) => pages.map((segs) => segs.map(([x, y, t, size]) => ({ x, y, w: String(t).length * (size || 8) * 0.5, s: t })));

/* ---------- a made-up vault for matching ---------- */
const baseState = () => ({
  ownAccounts: ['ALI BIN ABU'],
  dailyExpenses: [
    { id: 'e1', kind: 'expense', date: '2026-10-03', amount: 45.2, category: 'Groceries', note: 'Kedai runcit' },
    { id: 'e2', kind: 'expense', date: '2026-09-09', amount: 45, category: 'Entertainment', note: 'STREAMING CONTOH' },
    { id: 'e3', kind: 'expense', date: '2026-08-09', amount: 44, category: 'Entertainment', note: 'Streaming contoh' },
    { id: 'e4', kind: 'debt', date: '2026-10-20', amount: 420, debtId: 'd2' },
    { id: 'e5', kind: 'expense', date: '2026-09-14', amount: 8.5, category: 'Food', note: 'Sarapan' },
    { id: 'e6', kind: 'expense', date: '2026-08-14', amount: 8.5, category: 'Food', note: 'Nasi lemak contoh' },
  ],
  pendingTxns: [
    { id: 'p1', amount: 87.15, createdAt: Date.UTC(2026, 8, 17, 3) },
    { id: 'p2', kind: 'income', amount: 1.2, createdAt: Date.UTC(2026, 8, 11, 3) },
  ],
  income: [{ id: 'i1', name: 'Salary', amount: 3000, month: '2026-10', day: 1 }],
  debts: [
    { id: 'd1', name: 'EBANK BALANCE TRANSFER', kind: 'installment', balance: 2400, installment: 400, minPayment: 400, dueDay: 21 },
    { id: 'd2', name: 'Contoh Finance Kereta', kind: 'standard', balance: 30000, minPayment: 420, dueDay: 20 },
    { id: 'd3', name: 'Rumah', kind: 'islamic', balance: 200000, principal: 240000, totalProfit: 120000, tenureMonths: 360, dueDay: 1 },
    { id: 'd4', name: 'Kad lama', kind: 'standard', balance: 0, minPayment: 50, dueDay: 5 },
  ],
  expenses: [
    { id: 'b1', name: 'Utiliti Contoh', amount: 118, month: '2026-10', day: 9, repeatNext: true },
    { id: 'b2', name: 'TNB', amount: 230, month: '2026-10', day: 8, repeatNext: true },
    { id: 'b3', name: 'Internet', amount: 129, plannedAmount: 129, month: '2026-09', day: 24, repeatNext: true },
    { id: 'b4', name: 'Gym', amount: 200, month: '2026-09', day: 24, repeatNext: false },
  ],
  wallets: [
    { id: 'w1', name: 'Maybank Visa', type: 'card', provider: 'maybank' },
    { id: 'w2', name: 'Maybank Savings', type: 'bank', provider: 'maybank' },
    { id: 'w3', name: 'Cash', type: 'cash' },
    { id: 'w4', name: 'TNG', type: 'ewallet', provider: 'tng' },
    { id: 'w5', name: 'CIMB card', type: 'bank' },
    { id: 'w6', name: 'Public Bank Visa', type: 'card', provider: '' },
  ],
  budgetPools: [{ id: 'pool-debt', name: 'Debt', system: 'debt' }],
  statementLast: [],
});

const clean = (o) => JSON.parse(JSON.stringify(o));
const cases = [];
for (const [name, fn] of Object.entries(FIXTURES)) {
  const pts = pointsOf(fn());
  const lines = [];
  pts.forEach((p, i) => lines.push(...S.stmtLinesFromPoints(p, i + 1, 2.5)));
  const parsed = S.parseStatement({ lines });
  const recon = S.reconcileStatement(parsed);
  const rowIx = (r) => parsed.rows.indexOf(r);
  S.state = baseState();
  n = 0;
  const items = S.statementItems(parsed, recon);
  const subs = S.stmtSubscriptions(items, S.state.dailyExpenses, S.state.expenses, name === 'genericAccount' ? ['UTILITI CONTOH'] : []);
  const auto = S.stmtAutoMatchWallet(parsed, S.state.wallets);
  // Import with a wallet; a dup row turned on to test every path.
  const toImport = items.map((it) => ({ ...it }));
  for (const it of toImport) if (it.dup && it.kind === 'spend') it.on = true;
  const counts = S.importStatementItems(toImport, parsed.bank, 'w2');
  S.rememberStatement(parsed, 'w2');
  cases.push(clean({
    name,
    points: pts,
    lines: lines.map((l) => ({ page: l.page, y: l.y, text: l.text })),
    parsed: { ...parsed, sections: (parsed.sections || []).map((s) => ({ ...s, rows: s.rows.map(rowIx) })) },
    recon: { status: recon.status, problems: recon.problems.map((p) => (p.row ? { ...p, row: rowIx(p.row) } : p)), bad: [...recon.badRows].map(rowIx) },
    items: items.map((it) => ({ ...it, row: rowIx(it.row) })),
    subs,
    auto,
    importOn: toImport.map((it) => it.on),
    counts,
    after: { dailyExpenses: S.state.dailyExpenses, income: S.state.income, expenses: S.state.expenses, debts: S.state.debts, statementLast: S.state.statementLast },
  }));
}

/* ---------- small pieces ---------- */
const pairs = [
  ['TNB BILL PAYMENT', 'Tenaga Nasional'], ['JOMPAY UNIFI', 'TM'], ['AUTODEBIT 88219', 'Car loan'],
  ['MAYBANK CARD PAYMENT', 'MAE'], ['ICLOUD', 'Apple com bill'], ['KEDAI', 'Kedai Runcit Maju'],
  ['NETFLIX.COM', 'Netflix'], ['SHOPEE PAYLATER', 'SPayLater'], ['', 'x'],
];
const words = [
  { text: 'OPENING', x0: 60, y0: 200, x1: 170, y1: 230 }, { text: 'BALANCE', x0: 180, y0: 202, x1: 300, y1: 231 },
  { text: '1,000.00', x0: 1100, y0: 201, x1: 1240, y1: 229 },
  { text: '01/10/2026', bbox: { x0: 60, y0: 260, x1: 230, y1: 290 } }, { text: 'GAJI', x0: 250, y0: 262, x1: 320, y1: 291 },
  { text: '3,000.00', x0: 900, y0: 259, x1: 1030, y1: 288 }, { text: '4,000.00', x0: 1100, y0: 261, x1: 1240, y1: 290 },
  { text: ' ', x0: 1, y0: 1, x1: 2, y1: 2 }, { text: 'bad', x0: 'x', y0: 1, x1: 2, y1: 3 },
];
const subKeys = ['NETFLIX.COM 866-579 AMSTERDAM NLD', 'SPOTIFY P1234ABCD STOCKHOLM', 'Apple.com/bill ITUNES.COM', 'GOOGLE *YouTube Premium', 'PYMT 1234', ''];
const guesses = [['PETRONAS CONTOH', ''], ['', 'NASI LEMAK CONTOH'], ['KEDAI', 'roti canai roti telur teh tarik'], ['Guardian Contoh', ''], ['Unknown', 'nothing here'], ['MR DIY', 'mall']];
const lastIn = [
  [{ key: 'maybank-card', bank: 'Maybank', kind: 'card', end: '2026-09-15', skipped: '', wallet: 'w1' },
   { key: 'generic:CIMB', bank: 'CIMB', kind: 'account', end: '2026-08-31', skipped: '2026-08-31' },
   { key: 'generic', bank: '', kind: 'x', end: '2026-10-01', skipped: 'bad', wallet: 5 }, { end: 'nope' }, null, 'x'],
  'nope',
];
const stmtDates = [
  ['STATEMENT DATE 31/10/2026'], ['Tarikh Penyata', '  ALI', '15 OCT 26'], ['Maybank Islamic', '31/10/26', 'STATEMENT DATE'],
  ['BEGINNING BALANCE 31/10/26'], ['nothing'], ['STATEMENT DATE 31/13/2026', '5 JAN 2027'],
];
S.state = { statementLast: S.coerceStatementLast(lastIn[0]) };
const small = clean({
  nameMatch: pairs.map(([a, b]) => S.stmtNameMatch(a, b)),
  similar: pairs.map(([a, b]) => S.stmtSimilar(a, b)),
  pairs,
  words,
  wordLines: S.stmtLinesFromWords(words, 2, 1488).map((l) => ({ page: l.page, y: l.y, text: l.text })),
  subKeys: subKeys.map((s) => [s, S.stmtSubKey(s)]),
  guesses: guesses.map(([v, r]) => [v, r, S.scanGuessCategory(v, r)]),
  lastIn,
  lastOut: lastIn.map((v) => S.coerceStatementLast(v)),
  due: ['2026-10-17', '2026-10-18', '2026-11-04'].map((t) => [t, S.statementDue(t)]),
  reminders: S.statementNativeReminders().map((r) => ({ at: [r.at.getFullYear(), r.at.getMonth() + 1, r.at.getDate(), r.at.getHours()], title: r.title, body: r.body })),
  subsOff: [[' A ', 'A', 'B', 3, '', ...Array.from({ length: 120 }, (_, i) => `K${i}`)], 'x'].map((v) => [v, S.coerceStmtSubsOff(v)]),
  stmtDates: stmtDates.map((ls) => [ls, S.stmtFindStatementDate(ls.map((text) => ({ text })))]),
  headerKw: S.stmtExtractHeaderKeywords('Maybank Visa Platinum\nAmerican Express SAVINGS simpanan e-wallet master'),
});
fs.writeFileSync(path.join(root, 'app_flutter/test/fixtures/statement_golden.json'), JSON.stringify({ cases, small }, null, 1) + '\n');

/* ---------- the tables, from the JS source ---------- */
const re = (r) => {
  if (r.flags.replace(/[ig]/g, '')) throw new Error(`flags ${r.flags}`);
  if (r.source.includes("'''")) throw new Error('quote');
  return `RegExp(r'''${r.source}''', caseSensitive: ${!r.flags.includes('i')})`;
};
const str = (s) => `'${String(s).replace(/\\/g, '\\\\').replace(/'/g, "\\'").replace(/\$/g, '\\$')}'`;
let out = `// GENERATED by tool/statement/gen_statement_golden.mjs from app/statement.js\n// and app/ocr.js. Do not edit.\n// ignore_for_file: prefer_single_quotes\npart of 'statement_parse.dart';\n\n`;
out += 'final kScanCategorySeeds = <(String, RegExp)>[\n';
for (const [cat, rx] of S.SCAN_CATEGORY_SEEDS) out += `  (${str(cat)}, ${re(rx)}),\n`;
out += '];\n\nfinal kStmtBankDetectors = <StmtBankDetector>[\n';
for (const d of S.STMT_BANK_DETECTORS) {
  out += `  StmtBankDetector(\n    bank: ${str(d.bank)},\n    provider: ${str(d.provider)},\n    providers: [${d.providers.map(str).join(', ')}],\n    walletKind: ${str(d.walletKind || '')},\n    re: ${re(d.re)},\n    aliases: ${re(d.aliases)},\n  ),\n`;
}
out += '];\n\nconst kStmtBillerAliases = <List<String>>[\n';
for (const g of S.STMT_BILLER_ALIASES) out += `  [${g.map(str).join(', ')}],\n`;
out += '];\n';
fs.writeFileSync(path.join(root, 'app_flutter/lib/statement/statement_tables.g.dart'), out);
console.log(`${cases.length} statements, ${cases.map((c) => `${c.name}:${c.parsed.layout}/${c.recon.status}/${c.items.length}`).join(' ')}`);
