// Runs the web app's own Money out sheet (#form-daily in app/index.html, its
// submit handler in app/script.js) in headless Chromium and writes what each
// save did to test/golden/entries/money_out.json:
//
//   base       the vault every case starts from, as rendered once
//   unrendered the same before renderAll (the Debt pool and this month's
//              minimums are added by the render, test/upkeep_test.dart)
//   cases[]    the form as filled in, the top-level keys Save changed,
//              and the toast
//   derived    what the sheet offers: recent chips, category suggestions,
//              the "Paid with" cards, the debt / goal lists, the pool it
//              picks for a category, the wallet it starts on
//
// The Income sheet's cases go to test/golden/entries/income.json, from the
// same base vaults.
//
// test/money_out_test.dart and test/income_test.dart require the Dart port
// to do the same. Re-run
// after changing the Money out code in the web app:
//
//   node app_flutter/tool/web_money_out_golden.mjs
import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const here = path.dirname(fileURLToPath(import.meta.url));
const repo = path.resolve(here, '..', '..');
const out = path.resolve(here, '..', 'test', 'golden', 'entries');
const require = createRequire(import.meta.url);
let chromium;
try { ({ chromium } = require('playwright')); } catch { ({ chromium } = await import('playwright')); }

// 9am in Kuala Lumpur, the same "now" the Dart tests use.
const NOW = new Date('2026-12-10T09:00:00+08:00');
const PORT = 8732;

// The form as a person fills it in. Fields left out keep what the sheet
// shows by itself (today's date, the suggested pool, the last wallet).
const CASES = [
  { name: 'spend with a category, note and wallet', type: 'expense', amount: '12.50', category: 'Food', note: '  Nasi lemak  ', wallet: 'w-maybank' },
  { name: 'spend whose category names a pool', type: 'expense', amount: '30', category: 'makan ', note: '' },
  { name: 'spend with no category is Others', type: 'expense', amount: '8', category: '   ' },
  { name: 'spend charged to a card', type: 'expense', amount: '120', category: 'Shopping', card: 'd-visa' },
  { name: 'spend with no wallet while wallets exist', type: 'expense', amount: '5', wallet: '' },
  { name: 'spend on another day', type: 'expense', amount: '45.9', date: '2026-11-28', category: 'Transport' },
  { name: 'spend with the pool set by hand', type: 'expense', amount: '22', category: 'makan', pool: 'p-transport' },
  { name: 'spend with no pool picked', type: 'expense', amount: '7', category: 'Coffee', pool: '' },
  { name: 'zero is refused', type: 'expense', amount: '0' },
  { name: 'empty is refused', type: 'expense', amount: '' },
  { name: 'over the cap is refused', type: 'expense', amount: '100000001' },
  { name: 'the cap itself is fine', type: 'expense', amount: '100000000' },
  { name: 'pay part of a card', type: 'debt', amount: '200', target: 'debt:d-visa', note: 'Dec payment' },
  { name: 'pay more than a card owes', type: 'debt', amount: '900', target: 'debt:d-visa' },
  { name: 'pay a pay-later plan', type: 'debt', amount: '100', target: 'debt:d-atome', wallet: 'w-tng' },
  { name: 'pay debt with none to pay', type: 'debt', amount: '50', base: 'empty' },
  { name: 'save to a goal', type: 'saving', amount: '250', target: 'saving:g-emergency', note: 'Bonus' },
  { name: 'save to the second goal', type: 'saving', amount: '10.10', target: 'saving:g-trip' },
  { name: 'save with no goals', type: 'saving', amount: '50', base: 'empty' },
  { name: 'first spend in an empty vault', type: 'expense', amount: '9.90', category: 'Food', base: 'empty' },
];

// The Income sheet (#form-income-quick), the same way.
const INCOME_CASES = [
  { name: 'salary this month', amount: '5200', source: 'Salary' },
  { name: 'with a pay day, repeating, to a wallet', amount: '350.5', source: '  Freelance  ', day: '15', repeatNext: true, wallet: 'w-maybank' },
  { name: 'another month', amount: '120', source: 'Refund', month: '2026-11' },
  { name: 'zero is allowed', amount: '0', source: 'Nothing yet' },
  { name: 'no wallet while wallets exist', amount: '80', source: 'Sold a chair', wallet: '' },
  { name: 'the last day of the month', amount: '1000', source: 'Bonus', day: '31' },
  { name: 'an empty vault', amount: '3000', source: 'Salary', base: 'empty' },
  { name: 'no source is refused', amount: '50', source: '   ' },
];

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

  const result = await p.evaluate(async (cases) => {
    document.querySelectorAll('dialog[open]').forEach((d) => d.close());
    const day = 24 * 60 * 60 * 1000;
    const now = Date.now();
    const spend = (id, daysAgo, amount, category, note, extra) => ({
      id, createdAt: now - daysAgo * day, kind: 'expense',
      date: new Date(now - daysAgo * day).toISOString().slice(0, 10),
      amount, category, note, ...(extra || {}),
    });
    // The rich vault.
    state.debts.push(
      { id: 'd-visa', name: 'Visa Platinum', balance: 500, apr: 18, minPayment: 50, dueDay: 20, kind: 'standard' },
      coerceDebt({ id: 'd-atome', name: 'Atome phone', balance: 300, apr: 0, minPayment: 100, dueDay: 12, kind: 'installment', installment: 100, monthsLeft: 3, termMonths: 6, brand: 'atome' }),
      { id: 'd-ptptn', name: 'PTPTN', balance: 8000, apr: 1, minPayment: 120, dueDay: 1, kind: 'standard' },
    );
    state.savings.push(
      { id: 'g-emergency', createdAt: 1700000000000, name: 'Emergency fund', target: 5000, current: 100 },
      { id: 'g-trip', createdAt: 1700000000001, name: 'Trip to Japan', target: 6000, current: '' },
    );
    state.budgetPools.push(
      { id: 'p-transport', name: 'Transport', limit: 300, color: POOL_COLORS[2], active: false, rollover: false, monthlyLimits: {}, createdAt: 1700000000000 },
      { id: 'p-makan', name: 'Makan', limit: 800, color: POOL_COLORS[1], active: true, rollover: false, monthlyLimits: {}, createdAt: 1700000000001 },
    );
    ensureDebtPool();
    state.wallets.push(
      { id: 'w-maybank', name: 'Maybank', type: 'bank', provider: 'maybank', apps: [], alertDefault: false, opening: 1000, openingDate: '2026-11-01', archived: false },
      { id: 'w-tng', name: "Touch 'n Go", type: 'ewallet', provider: 'tng', apps: [], alertDefault: false, opening: 50, openingDate: '2026-11-01', archived: false },
      { id: 'w-old', name: 'Old cash', type: 'cash', provider: '', apps: [], alertDefault: false, opening: 0, openingDate: '2026-01-01', archived: true },
    );
    state.walletLast = 'w-tng';
    state.dailyExpenses.push(
      spend('e1', 1, 12, 'Food', 'Nasi lemak'),
      spend('e2', 2, 14, 'Food', 'nasi lemak '),
      spend('e3', 3, 11, 'Food', 'Nasi Lemak'),
      spend('e4', 4, 80, 'Food', 'Nasi lemak'),
      spend('e5', 2, 20, 'Transport', 'Grab'),
      spend('e6', 5, 25, 'Transport', 'Grab'),
      spend('e7', 6, 4.5, 'Coffee', ''),
      spend('e8', 40, 99, 'Shopping', 'Shopee'),
      spend('e9', 40, 99, 'Shopping', 'Shopee'),
      spend('e10', 40, 99, 'Shopping', 'Shopee'),
      { id: 'e11', createdAt: now - day, kind: 'debt', date: '2026-12-09', amount: 50, debtId: 'd-visa', debtName: 'Visa Platinum', note: '' },
      spend('e12', 1, 6, 'Groceries', 'Jaya Grocer'),
    );
    state.streak = coerceStreak({ activityDates: ['2026-12-08'] });
    const richRaw = JSON.stringify(state);
    const emptyRaw = JSON.stringify(emptyState());

    const form = document.getElementById('form-daily');
    const set = (sel, v, ev) => {
      const el = form.querySelector(sel);
      el.value = v;
      if (ev) el.dispatchEvent(new Event(ev, { bubbles: true }));
    };
    const tick = () => new Promise((r) => setTimeout(r, 0));
    // A fresh sheet: the form as Add leaves it, on today's date.
    async function load(json) {
      form.reset();
      state = JSON.parse(json);
      renderAll();
      form.querySelector("input[name='date']").value = todayISO();
      await tick();
    }
    function fill(c) {
      openAddEntry(c.type);
      setDailyType(c.type);
      updateDailyTargetSelect();
      set("input[name='amount']", c.amount, 'input');
      if ('date' in c) set("input[name='date']", c.date);
      if ('target' in c) set('#daily-target', c.target);
      if ('category' in c) set("input[name='category']", c.category, 'input');
      if ('card' in c) set('#daily-card', c.card, 'change');
      if ('wallet' in c) set('select[data-wallet-picker]', c.wallet, 'change');
      if ('pool' in c) set('select[data-budget-pool]', c.pool, 'change');
      if ('note' in c) set("input[name='note']", c.note);
    }
    // Every case starts from a vault as the screen shows it: rendered once
    // (renderAll adds the Debt pool and this month's minimums, among others).
    await load(richRaw);
    const rich = JSON.stringify(state);
    await load(emptyRaw);
    const empty = JSON.stringify(state);
    window.__moneyOutRich = rich;
    window.__moneyOutEmpty = empty;
    const outCases = [];
    for (const c of cases) {
      await load(c.base === 'empty' ? empty : rich);
      const toastEl = document.getElementById('toast');
      if (toastEl) toastEl._toast = null;
      fill(c);
      const shown = {
        title: document.getElementById('add-dialog-title').textContent,
        submit: document.getElementById('daily-submit-btn').textContent,
        date: form.querySelector("input[name='date']").value,
        pool: form.querySelector('select[data-budget-pool]').value,
        wallet: form.querySelector('select[data-wallet-picker]').value,
      };
      // Only what Save itself writes: the render after it (streak,
      // milestones, …) belongs to those features.
      const realRender = renderAll;
      renderAll = () => {};
      try { form.requestSubmit(); } finally { renderAll = realRender; }
      const t = document.getElementById('toast');
      // Only the top-level keys Save changed; the rest is the base.
      const was = JSON.parse(c.base === 'empty' ? empty : rich);
      const changed = {};
      for (const [k, v] of Object.entries(state)) {
        if (JSON.stringify(v) !== JSON.stringify(was[k])) changed[k] = JSON.parse(JSON.stringify(v));
      }
      outCases.push({
        ...c,
        shown,
        changed,
        toast: t && t._toast ? t._toast.message : null,
        toastActions: t && t._toast ? t._toast.actions.map((a) => a.label) : [],
      });
      closeAddEntry();
    }

    // What the sheet offers in the rich vault.
    await load(rich);
    openAddEntry('expense');
    const opts = (sel) => [...form.querySelectorAll(`${sel} option`)].map((o) => ({ value: o.value, text: o.textContent }));
    const poolFor = {};
    for (const cat of ['makan', ' MAKAN ', 'Transport', 'Shopping', '']) {
      set("input[name='category']", cat, 'input');
      poolFor[cat] = form.querySelector('select[data-budget-pool]').value;
    }
    await load(rich);
    openAddEntry('expense');
    const derived = {
      recentChips: [...document.querySelectorAll('#recent-chips-row .recent-chip')].map((b) => ({
        amount: b.dataset.recentAmount, category: b.dataset.recentCategory, note: b.dataset.recentNote,
        label: b.querySelector('.recent-chip-label').textContent,
        shown: b.querySelector('.recent-chip-amount').textContent,
        title: b.title,
      })),
      categories: [...document.querySelectorAll('#category-options option')].map((o) => o.value),
      cards: opts('#daily-card'),
      wallets: opts('select[data-wallet-picker]'),
      wallet: form.querySelector('select[data-wallet-picker]').value,
      pools: opts('select[data-budget-pool]'),
      poolFor,
      title: document.getElementById('add-dialog-title').textContent,
    };
    setDailyType('debt');
    derived.debts = opts('#daily-target');
    derived.debtLabel = document.getElementById('target-select-label').textContent;
    setDailyType('saving');
    derived.goals = opts('#daily-target');
    derived.goalLabel = document.getElementById('target-select-label').textContent;
    await load(empty);
    setDailyType('debt');
    derived.debtsEmpty = opts('#daily-target');
    setDailyType('saving');
    derived.goalsEmpty = opts('#daily-target');
    // An archived last wallet is not the default.
    const st = JSON.parse(rich);
    st.walletLast = 'w-old';
    await load(JSON.stringify(st));
    openAddEntry('expense');
    derived.walletArchivedLast = form.querySelector('select[data-wallet-picker]').value;
    return {
      base: { rich: JSON.parse(rich), empty: JSON.parse(empty) },
      unrendered: { rich: JSON.parse(richRaw), empty: JSON.parse(emptyRaw) },
      cases: outCases,
      derived,
    };
  }, CASES);

  const income = await p.evaluate(async (cases) => {
    document.querySelectorAll('dialog[open]').forEach((d) => d.close());
    const form = document.getElementById('form-income-quick');
    const tick = () => new Promise((r) => setTimeout(r, 0));
    const set = (sel, v, ev) => {
      const el = form.querySelector(sel);
      el.value = v;
      if (ev) el.dispatchEvent(new Event(ev, { bubbles: true }));
    };
    const rich = window.__moneyOutRich;
    const empty = window.__moneyOutEmpty;
    async function load(json) {
      form.reset();
      state = JSON.parse(json);
      renderAll();
      await tick();
    }
    const outCases = [];
    for (const c of cases) {
      await load(c.base === 'empty' ? empty : rich);
      const toastEl = document.getElementById('toast');
      if (toastEl) toastEl._toast = null;
      openIncomeModal();
      set("input[name='amount']", c.amount, 'input');
      set("input[name='name']", c.source, 'input');
      if ('month' in c) set("input[name='month']", c.month);
      if ('day' in c) set("input[name='day']", c.day);
      if (c.repeatNext) form.querySelector("input[name='repeatNext']").checked = true;
      if ('wallet' in c) set('select[data-wallet-picker]', c.wallet, 'change');
      const shown = {
        title: document.getElementById('income-dialog-title').textContent,
        month: form.querySelector("input[name='month']").value,
        wallet: form.querySelector('select[data-wallet-picker]').value,
      };
      const realRender = renderAll;
      renderAll = () => {};
      try { form.requestSubmit(); } finally { renderAll = realRender; }
      const was = JSON.parse(c.base === 'empty' ? empty : rich);
      const changed = {};
      for (const [k, v] of Object.entries(state)) {
        if (JSON.stringify(v) !== JSON.stringify(was[k])) changed[k] = JSON.parse(JSON.stringify(v));
      }
      const t = document.getElementById('toast');
      outCases.push({ ...c, shown, changed, toast: t && t._toast ? t._toast.message : null });
      closeIncomeModal();
    }
    return { cases: outCases };
  }, INCOME_CASES);

  if (errors.length) throw new Error(`page errors:\n${errors.join('\n')}`);
  writeFileSync(path.join(out, 'income.json'), JSON.stringify(income, null, 1) + '\n');
  console.log(`income.json: ${income.cases.length} cases`);
  mkdirSync(out, { recursive: true });
  writeFileSync(path.join(out, 'money_out.json'), JSON.stringify(result, null, 1) + '\n');
  console.log(`money_out.json: ${result.cases.length} cases`);
  await b.close();
} finally {
  server.kill();
}
