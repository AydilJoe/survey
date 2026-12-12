// Runs the web app's own CSV code (app/csv.js, in the real app, in headless
// Chromium) and writes what it produces next to the Flutter tests:
//
//   test/golden/csv/rich.state.json   a rich vault (the e2e round-trip one)
//   test/golden/csv/rich.csv          toCSV() of it
//   test/golden/csv/rich.import.json  fromCSV() of that file
//   test/golden/csv/<name>.import.json  fromCSV() of each test/golden/csv/<name>.in.csv
//
// test/csv_test.dart requires the Dart port to give the same file and the
// same imported vault. Re-run after changing csv.js or a coerce function:
//
//   node app_flutter/tool/web_csv_golden.mjs
import { spawn, spawnSync } from 'node:child_process';
import { readFileSync, readdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const here = path.dirname(fileURLToPath(import.meta.url));
const repo = path.resolve(here, '..', '..');
const out = path.resolve(here, '..', 'test', 'golden', 'csv');
const require = createRequire(import.meta.url);
let chromium;
try { ({ chromium } = require('playwright')); } catch { ({ chromium } = await import('playwright')); }

// 9am in Kuala Lumpur, the same "now" the Dart tests use.
const NOW = new Date('2026-12-10T09:00:00+08:00');
const PORT = 8731;
const server = spawn('python3', ['-m', 'http.server', String(PORT)], { cwd: repo, stdio: 'ignore' });
const base = `http://127.0.0.1:${PORT}`;
try {
  for (let i = 0; i < 50; i++) {
    try { if ((await fetch(`${base}/app/index.html`)).ok) break; } catch {}
    await new Promise((r) => setTimeout(r, 200));
  }
  const b = await chromium.launch();
  const ctx = await b.newContext({ timezoneId: 'Asia/Kuala_Lumpur' });
  await ctx.addInitScript(() => {
    window.ICLOUD_WEB_CONFIG = { apiToken: '' };
    window.DUITFUL_MILESTONE_SHEETS = false;
    window.DUITFUL_SETUP = false;
    window.DUITFUL_CONFIRM = 'native';
    window.DUITFUL_KIRA_DATE = '2026-11-26';
    // Ids in order, so the files are stable from run to run.
    let n = 0;
    crypto.randomUUID = () => `00000000-0000-4000-8000-${String(++n).padStart(12, '0')}`;
  });
  const p = await ctx.newPage();
  await p.clock.setFixedTime(NOW);
  const errors = [];
  p.on('pageerror', (e) => errors.push(e.message));
  p.on('dialog', (d) => d.accept());
  await p.goto(`${base}/app/index.html`);
  await p.waitForTimeout(500);
  await p.click('#btn-start-open');
  await p.waitForTimeout(1200);

  // emptyState(): what a new vault and every import start from.
  writeFileSync(path.join(out, 'empty_state.json'), JSON.stringify(await p.evaluate(() => emptyState()), null, 1) + '\n');

  // The e2e suite's rich vault ("CSV round trip is lossless").
  const result = await p.evaluate(() => {
    document.querySelectorAll('dialog[open]').forEach((d) => d.close());
    const m0 = currentMonthISO(), m1 = shiftMonth(m0, -1), m2 = shiftMonth(m0, -2), m3 = shiftMonth(m0, -3);
    const d = (m, day) => `${m}-${String(day).padStart(2, '0')}`;
    let seq = 0;
    const uidN = () => `id-${++seq}`;
    const card = { id: uidN(), name: 'Visa Platinum', balance: 5000, apr: 18, minPayment: 250, dueDay: 20, kind: 'standard' };
    const card2 = { id: uidN(), name: 'Mastercard Gold', balance: 1200, apr: 15, minPayment: 60, dueDay: 5, kind: 'standard', extraEffect: 'no_savings', lockInPenaltyPct: 3 };
    const isl = coerceDebt({ id: uidN(), name: 'Car financing', balance: 30000, apr: 0, minPayment: 700, dueDay: 1, kind: 'islamic', contract: 'murabahah', principal: 40000, totalProfit: 8000, tenureMonths: 72 });
    const bnpl = coerceDebt({ id: uidN(), name: 'Atome phone', balance: 900, apr: 0, minPayment: 150, dueDay: 12, kind: 'installment', installment: 150, monthsLeft: 6, termMonths: 12, brand: 'atome' });
    state.debts.push(card, card2, isl, bnpl);
    state.savings.push({ id: uidN(), createdAt: 1700000000000, name: 'Emergency fund', target: 10000, current: 1500 });
    const goal = state.savings[0];
    const pool = { id: uidN(), name: 'Makan', limit: 800, color: POOL_COLORS[1], active: true, rollover: true, monthlyLimits: { [m1]: 900 }, createdAt: 1700000000000 };
    state.budgetPools.push(pool);
    const w1 = walletSave({ name: 'Maybank', type: 'bank', provider: 'maybank', opening: 2000, openingDate: d(m3, 1) }).wallet;
    const w2 = walletSave({ name: 'Cash, "petty"', type: 'cash', opening: 300, openingDate: d(m3, 1) }).wallet;
    for (const m of [m3, m2, m1, m0]) {
      state.income.push({ id: uidN(), name: 'Salary', amount: 6000, month: m, day: 25, repeatNext: true, walletId: w1.id });
      state.expenses.push({ id: uidN(), name: 'Rent', amount: 1500, month: m, day: 1, repeatNext: true, budgetPoolId: pool.id, budgetPoolName: pool.name });
    }
    state.expenses[1].paidDate = d(m2, 1);
    state.expenses[2].plannedAmount = 1450.5;
    state.income.push({ id: uidN(), name: 'Refund · Shopee', amount: 45.5, month: m1, day: 3, repeatNext: false, category: 'Refund', note: 'Maybank statement', source: 'statement' });
    state.income.push({ id: uidN(), name: 'From Ali', amount: 120, month: m0, day: 2, repeatNext: false, category: 'Money in', note: 'Maybank2u' });
    state.expenses.push({ id: uidN(), name: 'Netflix', amount: 54.9, month: m0, day: 7, repeatNext: true, fx: { code: 'USD', amount: 12.99, rate: 4.2263, base: 'MYR', fetched_at: '2026-01-01T00:00:00Z' } });
    const ent = (o) => { const e = { id: uidN(), createdAt: 1700000000000, note: '', ...o }; state.dailyExpenses.push(e); return e; };
    ent({ kind: 'expense', date: d(m2, 4), amount: 35, category: 'Food', note: 'nasi lemak, "special"\nwith egg', walletId: w2.id, budgetPoolId: pool.id, budgetPoolName: pool.name });
    ent({ kind: 'expense', date: d(m2, 10), amount: 2500, category: 'Shopping', note: 'laptop', cardDebtId: card.id, cardDebtName: card.name });
    ent({ kind: 'expense', date: d(m1, 11), amount: 380.4, category: 'Travel', note: 'flight', cardDebtId: card2.id, cardDebtName: card2.name });
    ent({ kind: 'expense', date: d(m0, 2), amount: 99, category: 'Health', note: 'clinic', cardDebtId: card.id, cardDebtName: card.name });
    ent({ kind: 'expense', date: d(m1, 15), amount: 62.3, category: 'Groceries', note: 'TESCO', source: 'statement', walletId: w1.id });
    const dental = ent({ kind: 'expense', date: d(m1, 18), amount: 210, category: 'Medical', note: 'dental' });
    ent({ kind: 'expense', date: d(m0, 3), amount: 42.26, category: 'Subscriptions', note: 'chatgpt', fx: { code: 'USD', amount: 10, rate: 4.226, base: 'MYR', fetched_at: null } });
    ent({ kind: 'debt', date: d(m1, 20), amount: 400, debtId: card.id, debtName: card.name, budgetPoolId: SYSTEM_DEBT_POOL_ID, budgetPoolName: 'Debt' });
    ent({ kind: 'debt', date: d(m0, 1), amount: 700, debtId: isl.id, debtName: isl.name });
    ent({ kind: 'saving', date: d(m1, 26), amount: 500, savingId: goal.id, savingName: goal.name, walletId: w1.id });
    state.monthlyMinSums[m2] = 1160; state.monthlyMinSums[m1] = 1160.5;
    walletMove(w1.id, w2.id, 200, d(m1, 5), 'ATM');
    walletAdjust(w2.id, 50, d(m0, 1));
    state.walletLast = w1.id;
    state.ownAccounts = ['AHMAD BIN ALI'];
    state.extraMonthly = 150.25;
    state.payoffStrategy = 'snowball';
    state.kiraStats = { voiceLogged: 3, receiptsRead: 2, splitsMatched: 0, day12Dismissed: false };
    state.voiceLearn = { 'teh tarik': { kind: 'spend', category: 'Food', at: 1700000000000 } };
    const bill = ent({ kind: 'expense', date: d(m1, 12), amount: 180, category: 'Food', note: 'Dinner' });
    const rec = coerceSplitOut({ id: uidN(), kind: 'split', title: 'Dinner', date: d(m1, 12), total: 180, expenseId: bill.id, note: 'Birthday',
      people: [{ id: 'p-siti', name: 'Siti', amount: 60, note: 'Ayam 50 · charges 10', status: 'open', repayments: [] },
               { id: 'p-ali', name: 'Ali', amount: 60, status: 'open', repayments: [] }] });
    splitOutList().push(rec);
    splitRecordRepayment(rec.people[0].id, 60, d(m0, 1));
    splitRecordRepayment(rec.people[1].id, 20, d(m1, 16));
    const owe = ent({ kind: 'expense', date: d(m1, 3), amount: 25, category: 'Split', note: 'Paid Abu · Movie' });
    splitInList().push(coerceSplitIn({ id: 'in-abu', from: 'Abu', title: 'Movie', date: d(m1, 2), amount: 25, status: 'settled', settledDate: d(m1, 3), expenseId: owe.id }));
    splitState().me = 'Aina';
    splitState().payTo = [{ label: 'DuitNow', value: '012-345 6789' }, { label: 'Maybank', value: '1234|5678', walletId: w1.id }];
    splitState().payToEnabled = true;
    state.investments.push(coerceInvestment({ id: uidN(), createdAt: 1700000000000, name: 'ASB', kind: 'balance', account: 'ASB', balance: 5000, valuations: [{ date: d(m2, 28), value: 4800 }, { date: d(m1, 28), value: 5000 }], flows: [{ date: d(m2, 1), amount: 4800 }], dividends: [{ date: d(m1, 30), amount: 210, reinvested: true }] }));
    state.investments.push(coerceInvestment({ id: uidN(), createdAt: 1700000000000, name: 'Public Mutual', kind: 'units', account: 'Unit trust', units: 1234.5, unitPrice: 0.81, costBasis: 900, expectedReturn: 5 }));
    state.investPlan = coerceInvestPlan({ enabled: true, currentAge: 34, retireAge: 58, realReturn: 3.5, targetMonthly: 4000, monthlyContribution: 800 });
    state.shariah = coerceShariah({ ...state.shariah, enabled: true, zakatEnabled: true, goldPrice: 420, haulStart: d(m3, 1), history: [{ id: uidN(), date: d(m2, 15), amount: 100 }] });
    const t = taxState(); t.enabled = true; t.year = 2026; t.spouse = true; t.children = 2;
    t.claims.push({ id: uidN(), relief: 'medical', sub: 'dental', amount: 210, date: dental.date, entryId: dental.id, note: 'Dr Tan, "molar"', receiptId: '', docIds: [] });
    t.figures['2026'] = { pcb: 3000, epf: 7920, income: 72000 };
    t.skipped = [bill.id];
    state.tax = coerceTax(t);
    state.milestones = { 'paid-1k': '2026-12-01' };
    state.homeLayout = coerceHomeLayout({ v: 1, cards: [{ id: 'debts' }, { id: 'hero' }, { id: 'today' }, { id: 'goal', opts: { goalId: goal.id } }, { id: 'networth' }] });
    save();
    const snapshot = JSON.parse(JSON.stringify(state));
    const csv = toCSV();
    const imported = JSON.parse(JSON.stringify(fromCSV(csv)));
    return { snapshot, csv, imported, legacyCards: lastCsvImportInfo.legacyCards };
  });
  writeFileSync(path.join(out, 'rich.state.json'), JSON.stringify(result.snapshot, null, 1) + '\n');
  writeFileSync(path.join(out, 'rich.csv'), result.csv);
  writeFileSync(path.join(out, 'rich.import.json'), JSON.stringify({ legacyCards: result.legacyCards, state: result.imported }, null, 1) + '\n');
  console.log(`rich: ${result.csv.split('\n').length - 2} rows`);

  // Hand-written and older files.
  for (const f of readdirSync(out).filter((x) => x.endsWith('.in.csv')).sort()) {
    const text = readFileSync(path.join(out, f), 'utf8');
    const r = await p.evaluate((t) => {
      try {
        const s = JSON.parse(JSON.stringify(fromCSV(t)));
        return { legacyCards: lastCsvImportInfo.legacyCards, state: s };
      } catch (e) { return { error: String(e.message || e) }; }
    }, text);
    writeFileSync(path.join(out, f.replace('.in.csv', '.import.json')), JSON.stringify(r, null, 1) + '\n');
    console.log(`${f}: ${r.error ? 'error ' + r.error : 'ok'}`);
  }
  // The web app's own lists the import reads, as a generated Dart file:
  // wallet brands (from TXN_PROVIDERS), the debt brand catalogue and every
  // built-in tax pack's reliefs with their sub-reliefs.
  const tables = await p.evaluate(() => {
    const wallet = walletBrands().map((b) => ({ id: b.id, name: b.name, type: b.type, packages: b.packages }));
    const brands = BRAND_CATALOGUE.map((b) => ({ id: b.id, name: b.name, color: b.color, ink: b.ink, group: b.group, match: b.match }));
    const palette = BRAND_FALLBACK_PALETTE.map((p) => ({ color: p.color, ink: p.ink }));
    const tax = {};
    for (const code of [...TAX_PACK_SET]) {
      const r = taxResolveBuiltIn(code);
      taxLoadRules(r.data, false, r.code);
      tax[code] = Object.fromEntries(TAX_CATALOG.filter((c) => !c.auto).map((c) => [c.id, (c.subs || []).map((x) => x.id)]));
    }
    coerceTax(state.tax); // back to the vault's own rules
    return { wallet, brands, palette, tax };
  });
  const dart = [
    '// GENERATED by tool/web_csv_golden.mjs from the web app (app/). Do not edit.',
    '// Wallet brands come from TXN_PROVIDERS (script.js) via walletBrands(),',
    '// debt brands and their colours from BRAND_CATALOGUE (brands.js), tax reliefs from each',
    '// built-in pack (tax-data.js, tax-packs.js).',
    '// ignore_for_file: lines_longer_than_80_chars',
    '',
    `const List<Map<String, Object>> kWalletBrands = ${JSON.stringify(tables.wallet)};`,
    '',
    `const List<Map<String, Object>> kDebtBrands = ${JSON.stringify(tables.brands)};`,
    '',
    '// The colours a debt with no brand gets, picked by its name (brandAutoColor).',
    `const List<Map<String, String>> kBrandFallbackPalette = ${JSON.stringify(tables.palette)};`,
    '',
    `const Map<String, Map<String, List<String>>> kTaxReliefs = ${JSON.stringify(tables.tax)};`,
    '',
  ].join('\n').replace(/\$/g, '\\$');
  const tablesFile = path.resolve(here, '..', 'lib', 'data', 'web_tables.g.dart');
  writeFileSync(tablesFile, dart);
  // Formatted like the rest of lib/ when the Dart SDK is on PATH.
  spawnSync('dart', ['format', tablesFile], { stdio: 'ignore' });
  console.log(`tables: ${tables.wallet.length} wallet brands, ${tables.brands.length} debt brands, packs ${Object.keys(tables.tax).join(' ')}`);
  if (errors.length) console.log('page errors:', errors);
  await b.close();
} finally {
  server.kill();
}
