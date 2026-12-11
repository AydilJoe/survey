// Runs the web app's own Monthly tab (#tab-flow in app/index.html, its code in
// app/script.js) in headless Chromium and writes test/golden/entries/monthly.json:
//
//   base      the vault every case starts from, as rendered once
//   bills[]   the "Recurring expenses" add form: what was filled in, the
//             top-level keys Save changed, the toast
//   edits[]   the edit sheet for an income or a bill, the same way
//   deletes[] Delete on a row: what changed and the toast
//   copies[]  "Copy from previous month" on a month: what changed, the hint
//   recur[]   autoRecurFromLastMonth (run by every render) after the app was
//             last opened in another month: what it copied and the toast
//   months{}  what the tab shows for a month: the label, both lists, totals,
//             the copy button and hint, the add buttons' words, the
//             spending calendar and a day's panel
//
// test/monthly_test.dart requires the Dart port to do the same. Re-run after
// changing the Monthly code in the web app:
//
//   node app_flutter/tool/web_monthly_golden.mjs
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
const PORT = 8733;

// The "Recurring expenses" form. Repeat starts ticked; the pool starts on
// the active pool.
const BILLS = [
  { name: 'rent with a due day', item: 'Rent', amount: '1300', day: '1' },
  { name: 'no repeat, no pool', item: 'Gym', amount: '99', repeatNext: false, pool: '' },
  { name: 'another month', item: 'Insurance', amount: '300', month: '2027-01' },
  { name: 'a pool picked by hand', item: 'Water', amount: '25.5', pool: 'p-house', day: '28' },
  { name: 'to a wallet', item: 'Phone', amount: '88', wallet: 'w-maybank' },
  { name: 'no wallet while wallets exist', item: 'Cloud', amount: '12', wallet: '' },
  { name: 'zero is allowed', item: 'Free trial', amount: '0' },
  { name: 'day 0 is no day', item: 'Parking', amount: '60', day: '0' },
  { name: 'an empty vault', item: 'Rent', amount: '900', day: '5', base: 'empty' },
  { name: 'no name is refused', item: '   ', amount: '50' },
  { name: 'a negative amount is refused', item: 'Oops', amount: '-5' },
  { name: 'over the cap is refused', item: 'Huge', amount: '100000001' },
];

// The edit sheet (openEditDialog / editForm in script.js).
const EDITS = [
  { name: 'income: name, amount, day', kind: 'income', id: 'i-bonus-dec', fields: { name: 'Year-end bonus', amount: '1500', day: '20' } },
  { name: 'income in another currency keeps its fx', kind: 'income', id: 'i-fx-nov', fields: { amount: '430' } },
  { name: 'income moved to another month', kind: 'income', id: 'i-sal-dec', fields: { month: '2027-01' } },
  { name: 'income: repeat switched on', kind: 'income', id: 'i-bonus-dec', fields: { repeatNext: true } },
  { name: 'bill: day cleared, repeat off', kind: 'expense', id: 'x-net-dec', fields: { day: '', repeatNext: false } },
  { name: 'bill: pool left alone stays', kind: 'expense', id: 'x-rent-nov', fields: { amount: '1250' } },
  { name: 'bill: pool changed', kind: 'expense', id: 'x-rent-nov', fields: { pool: 'p-makan' } },
  { name: 'bill: pool removed', kind: 'expense', id: 'x-rent-nov', fields: { pool: '' } },
  { name: 'bill: a pool added', kind: 'expense', id: 'x-ins-dec', fields: { pool: 'p-house' } },
  { name: 'bill: name trimmed', kind: 'expense', id: 'x-misc-dec', fields: { name: '  Misc stuff  ' } },
  { name: 'an empty name is refused', kind: 'expense', id: 'x-misc-dec', fields: { name: '  ' } },
  { name: 'a negative amount is refused', kind: 'income', id: 'i-bonus-dec', fields: { amount: '-1' } },
];

const DELETES = [
  { name: 'an income', kind: 'income', id: 'i-bonus-dec' },
  { name: 'a bill', kind: 'expense', id: 'x-phone-dec' },
];

const COPIES = [
  { name: 'into December from November', month: '2026-12' },
  { name: 'into January from December', month: '2027-01' },
  { name: 'twice: nothing left to copy', month: '2026-12', twice: true },
];

const RECUR = [
  { name: 'first time ever', last: null },
  { name: 'same month', last: '2026-12' },
  { name: 'a month later', last: '2026-11' },
  { name: 'months later copies only last month', last: '2026-09' },
  { name: 'a month later in an empty vault', last: '2026-11', base: 'empty' },
];

const MONTHS = ['2026-12', '2026-11', '2027-01', '2026-10'];
const PANEL_DAYS = ['2026-12-09', '2026-12-10', '2026-12-02', '2026-11-28', '2026-12-05'];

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

  const result = await p.evaluate(async ({ BILLS, EDITS, DELETES, COPIES, RECUR, MONTHS, PANEL_DAYS }) => {
    document.querySelectorAll('dialog[open]').forEach((d) => d.close());
    const tick = () => new Promise((r) => setTimeout(r, 0));
    const day = 24 * 60 * 60 * 1000;
    const now = Date.now();
    const fx = { code: 'USD', amount: 100, rate: 4.2, base: 'MYR', fetched_at: '2026-11-02T00:00:00.000Z' };
    state.lastOpenedMonth = '2026-12';
    state.income.push(
      { id: 'i-sal-nov', name: 'Salary', amount: 5200, month: '2026-11', day: 25, repeatNext: true },
      { id: 'i-side-nov', name: 'Side gig', amount: 300, month: '2026-11', day: null, repeatNext: false },
      { id: 'i-fx-nov', name: 'Upwork', amount: 420, month: '2026-11', day: 5, repeatNext: true, fx: { ...fx } },
      { id: 'i-sal-dec', name: 'Salary', amount: 5200, month: '2026-12', day: 25, repeatNext: true },
      { id: 'i-bonus-dec', name: 'Bonus', amount: 1000, month: '2026-12', day: 8, repeatNext: false, walletId: 'w-maybank' },
    );
    state.budgetPools.push(
      { id: 'p-house', name: 'Housing', limit: 2000, color: POOL_COLORS[2], active: false, rollover: false, monthlyLimits: {}, createdAt: 1700000000000 },
      { id: 'p-makan', name: 'Makan', limit: 800, color: POOL_COLORS[1], active: true, rollover: false, monthlyLimits: {}, createdAt: 1700000000001 },
    );
    state.expenses.push(
      { id: 'x-rent-nov', name: 'Rent', amount: 1200, month: '2026-11', day: 1, repeatNext: true, budgetPoolId: 'p-house', budgetPoolName: 'Housing' },
      { id: 'x-tnb-nov', name: 'TNB', amount: 150, plannedAmount: 140, month: '2026-11', day: 12, repeatNext: true },
      { id: 'x-gym-nov', name: 'Gym', amount: 99, month: '2026-11', day: 3, repeatNext: false },
      { id: 'x-phone-dec', name: 'Phone', amount: 88, month: '2026-12', day: 10, repeatNext: true, paidDate: '2026-12-09' },
      { id: 'x-rent-dec', name: 'Rent', amount: 1200, month: '2026-12', day: 1, repeatNext: true },
      { id: 'x-net-dec', name: 'Internet', amount: 129, month: '2026-12', day: 12, repeatNext: true },
      { id: 'x-ins-dec', name: 'Insurance', amount: 300, month: '2026-12', day: 20, repeatNext: true },
      { id: 'x-misc-dec', name: 'Misc', amount: 50, month: '2026-12', day: null, repeatNext: true },
    );
    state.wallets.push(
      { id: 'w-maybank', name: 'Maybank', type: 'bank', provider: 'maybank', apps: [], alertDefault: false, opening: 1000, openingDate: '2026-11-01', archived: false },
      { id: 'w-tng', name: "Touch 'n Go", type: 'ewallet', provider: 'tng', apps: [], alertDefault: false, opening: 50, openingDate: '2026-11-01', archived: false },
    );
    state.walletLast = 'w-tng';
    state.savings.push({ id: 'g-trip', createdAt: 1700000000000, name: 'Trip', target: 3000, current: 0 });
    state.debts.push({ id: 'd-visa', name: 'Visa', balance: 500, apr: 18, minPayment: 50, dueDay: 20, kind: 'standard' });
    const ent = (id, date, amount, extra) => ({ id, createdAt: now - day, kind: 'expense', date, amount, category: 'Food', note: '', ...(extra || {}) });
    state.dailyExpenses.push(
      ent('e1', '2026-12-09', 12, { note: 'Nasi lemak', createdAt: now - 2 * day }),
      ent('e2', '2026-12-09', 50, { kind: 'debt', debtId: 'd-visa', debtName: 'Visa', category: undefined, createdAt: now - day }),
      ent('e3', '2026-12-10', 4.5, { kind: 'saving', savingId: 'g-trip', savingName: 'Trip', category: undefined, note: 'Coins' }),
      ent('e4', '2026-12-03', 1500, { category: 'Shopping' }),
      ent('e5', '2026-12-05', 12000, { category: 'Car' }),
      ent('e6', '2026-12-07', 420, { category: '' }),
      ent('e7', '2026-12-08', 3100, { category: 'Travel' }),
      ent('e8', '2026-11-28', 80.4, { category: 'Groceries', note: 'Jaya' }),
      ent('e9', '2026-11-28', 9999.5, { category: 'Laptop' }),
      ent('e10', '2026-11-02', 15, { kind: 'debt', debtId: 'd-gone', debtName: 'Old card', category: undefined }),
    );
    for (const e of state.dailyExpenses) if (e.category === undefined) delete e.category;
    const richRaw = JSON.stringify(state);
    const emptyRaw = JSON.stringify({ ...emptyState(), lastOpenedMonth: '2026-12' });

    // A fresh tab: the vault loaded, then the forms as Add leaves them (the
    // pool picker suggests the active pool after a reset).
    async function load(json, month) {
      state = JSON.parse(json);
      selectedMonth = month || '2026-12';
      renderAll();
      document.querySelectorAll('form').forEach((f) => f.reset());
      await tick();
      renderAll();
      await tick();
    }
    await load(richRaw);
    const rich = JSON.stringify(state);
    await load(emptyRaw);
    const empty = JSON.stringify(state);
    const changedFrom = (wasJson) => {
      const was = JSON.parse(wasJson);
      const changed = {};
      for (const [k, v] of Object.entries(state)) {
        if (JSON.stringify(v) !== JSON.stringify(was[k])) changed[k] = JSON.parse(JSON.stringify(v));
      }
      return changed;
    };
    const toastEl = () => document.getElementById('toast');
    const clearToast = () => { const t = toastEl(); if (t) t._toast = null; };
    const toastOf = () => { const t = toastEl(); return t && t._toast ? t._toast.message : null; };
    const actionsOf = () => { const t = toastEl(); return t && t._toast ? t._toast.actions.map((a) => a.label) : []; };
    const noRender = (fn) => { const real = renderAll; renderAll = () => {}; try { fn(); } finally { renderAll = real; } };

    // Bills.
    const bills = [];
    const bf = document.getElementById('form-expense');
    for (const c of BILLS) {
      const from = c.base === 'empty' ? empty : rich;
      await load(from);
      clearToast();
      const set = (sel, v, ev) => { const el = bf.querySelector(sel); el.value = v; if (ev) el.dispatchEvent(new Event(ev, { bubbles: true })); };
      set("input[name='name']", c.item, 'input');
      set("input[name='amount']", c.amount, 'input');
      if ('day' in c) set("input[name='day']", c.day);
      if ('month' in c) set("input[name='month']", c.month, 'change');
      if (c.repeatNext === false) bf.querySelector("input[name='repeatNext']").checked = false;
      if ('pool' in c) set('select[data-budget-pool]', c.pool, 'change');
      if ('wallet' in c) set('select[data-wallet-picker]', c.wallet, 'change');
      const shown = {
        month: bf.querySelector("input[name='month']").value,
        pool: bf.querySelector('select[data-budget-pool]').value,
        poolShown: !document.getElementById('expense-pool-field').hidden,
        wallet: bf.querySelector('select[data-wallet-picker]').value,
        repeatNext: bf.querySelector("input[name='repeatNext']").checked,
        submit: bf.querySelector('button[type=submit]').textContent,
      };
      noRender(() => bf.requestSubmit());
      bills.push({ ...c, shown, changed: changedFrom(from), toast: toastOf() });
    }

    // Edits.
    const edits = [];
    const ef = document.getElementById('edit-form');
    for (const c of EDITS) {
      await load(rich);
      clearToast();
      openEditDialog(c.kind, c.id);
      const shown = {
        title: document.getElementById('edit-title').textContent,
        name: ef.querySelector("input[name='name']").value,
        amount: ef.querySelector("input[name='amount']").value,
        month: ef.querySelector("input[name='month']").value,
        day: ef.querySelector("input[name='day']").value,
        repeatNext: ef.querySelector("input[name='repeatNext']").checked,
        poolLine: document.getElementById('edit-pool-line') ? document.getElementById('edit-pool-line').textContent.replace(/\s+/g, ' ').trim() : null,
        fxHint: [...ef.querySelectorAll('p.hint')].map((x) => x.textContent.replace(/\s+/g, ' ').trim()).filter((t) => t.startsWith('Originally')),
      };
      const f = c.fields;
      const set = (sel, v) => { const el = ef.querySelector(sel); el.value = v; el.dispatchEvent(new Event('input', { bubbles: true })); };
      if ('name' in f) set("input[name='name']", f.name);
      if ('amount' in f) set("input[name='amount']", f.amount);
      if ('month' in f) set("input[name='month']", f.month);
      if ('day' in f) set("input[name='day']", f.day);
      if ('repeatNext' in f) ef.querySelector("input[name='repeatNext']").checked = f.repeatNext;
      if ('pool' in f) {
        document.getElementById('edit-pool-field').hidden = false;
        set('select[data-budget-pool]', f.pool);
      }
      const before = JSON.stringify(state);
      noRender(() => ef.requestSubmit());
      edits.push({ ...c, shown, changed: changedFrom(before), toast: toastOf(), open: document.getElementById('edit-dialog').open });
      if (document.getElementById('edit-dialog').open) document.getElementById('edit-dialog').close();
    }

    // Deletes.
    const deletes = [];
    for (const c of DELETES) {
      await load(rich);
      clearToast();
      const list = c.kind === 'income' ? 'list-income' : 'list-expense';
      const btn = document.querySelector(`#${list} button[data-action='delete-${c.kind}'][data-id='${c.id}']`);
      noRender(() => btn.click());
      deletes.push({ ...c, changed: changedFrom(rich), toast: toastOf(), actions: actionsOf() });
    }

    // Copy from previous month.
    const copies = [];
    for (const c of COPIES) {
      await load(rich, c.month);
      if (c.twice) { document.getElementById('btn-copy-prev').click(); await tick(); }
      const from = JSON.stringify(state);
      clearToast();
      document.getElementById('btn-copy-prev').click();
      await tick();
      copies.push({ ...c, changed: changedFrom(from), hint: document.getElementById('copy-prev-hint').textContent });
    }

    // Copy on a new month (autoRecurFromLastMonth).
    const recur = [];
    for (const c of RECUR) {
      const st = JSON.parse(c.base === 'empty' ? empty : rich);
      st.lastOpenedMonth = c.last;
      const from = JSON.stringify(st);
      state = JSON.parse(from);
      let r;
      noRender(() => { r = autoRecurFromLastMonth(); });
      recur.push({
        ...c,
        copied: r.copied,
        fromMonth: r.fromMonth || null,
        changed: changedFrom(from),
        toast: r.copied > 0 ? trn(r.copied, 'Copied {n} entry from {month}.', 'Copied {n} entries from {month}.', { month: formatMonthLabel(r.fromMonth) }) : null,
      });
    }

    // What the tab shows.
    const rows = (ul) => [...document.querySelectorAll(`#${ul} li`)].map((li) => li.classList.contains('empty')
      ? { empty: li.textContent.trim() }
      : {
          id: li.dataset.id,
          day: li.querySelector('.day-chip').textContent,
          dayClass: [...li.querySelector('.day-chip').classList].filter((k) => k !== 'day-chip').join(' '),
          name: li.querySelector('.name').childNodes[0].textContent,
          paid: li.querySelector('.bill-paid-tag') ? li.querySelector('.bill-paid-tag').textContent : null,
          paidTitle: li.querySelector('.bill-paid-tag') ? li.querySelector('.bill-paid-tag').title : null,
          amount: li.querySelector('.amount').childNodes[0].textContent,
          fx: li.querySelector('.fx-badge') ? li.querySelector('.fx-badge').textContent : null,
          actions: [...li.querySelectorAll('.row-menu button')].map((x) => x.textContent),
        });
    const months = {};
    for (const m of MONTHS) {
      await load(rich, m);
      const cells = [...document.querySelectorAll('#spend-cal .spend-cal-cell')];
      const view = {
        label: document.getElementById('month-label').textContent,
        income: rows('list-income'),
        bills: rows('list-expense'),
        totalIncome: document.getElementById('total-income').textContent,
        totalBills: document.getElementById('total-expense').textContent,
        copyShown: document.getElementById('btn-copy-prev').style.display !== 'none',
        copyHint: document.getElementById('copy-prev-hint').hidden ? null : document.getElementById('copy-prev-hint').textContent,
        addIncome: document.querySelector('#form-income button[type=submit]').textContent,
        addBill: document.querySelector('#form-expense button[type=submit]').textContent,
        calTotal: document.getElementById('cal-month-total').textContent,
        calOffset: cells.filter((x) => x.classList.contains('empty')).length,
        calDays: cells.filter((x) => !x.classList.contains('empty')).map((x) => ({
          date: x.dataset.calDate,
          heat: [...x.classList].filter((k) => k.startsWith('heat-'))[0] || '',
          today: x.classList.contains('today'),
          aria: x.getAttribute('aria-label'),
          amt: x.querySelector('.cal-amt') ? x.querySelector('.cal-amt').textContent : null,
        })),
        panels: {},
      };
      for (const d of PANEL_DAYS.filter((x) => x.startsWith(m))) {
        document.querySelector(`#spend-cal [data-cal-date='${d}']`).click();
        const panel = document.getElementById('spend-cal-panel');
        view.panels[d] = {
          title: panel.querySelector('.cal-panel-head strong').textContent,
          total: panel.querySelector('.cal-panel-head span').textContent,
          rows: [...panel.querySelectorAll('.cal-panel-row')].map((r) => [r.querySelector('.cal-row-label').textContent, r.querySelector('.cal-row-amt').textContent]),
          empty: panel.querySelector('.cal-panel-empty') ? panel.querySelector('.cal-panel-empty').textContent : null,
        };
        // A second tap closes it.
        document.querySelector(`#spend-cal [data-cal-date='${d}']`).click();
        view.panels[d].closesOnSecondTap = document.getElementById('spend-cal-panel').hidden;
      }
      months[m] = view;
    }
    await load(empty);
    months.empty = {
      income: rows('list-income'),
      bills: rows('list-expense'),
      copyShown: document.getElementById('btn-copy-prev').style.display !== 'none',
      calTotal: document.getElementById('cal-month-total').textContent,
    };

    return {
      base: { rich: JSON.parse(rich), empty: JSON.parse(empty) },
      bills, edits, deletes, copies, recur, months,
    };
  }, { BILLS, EDITS, DELETES, COPIES, RECUR, MONTHS, PANEL_DAYS });

  if (errors.length) throw new Error(`page errors:\n${errors.join('\n')}`);
  mkdirSync(out, { recursive: true });
  writeFileSync(path.join(out, 'monthly.json'), JSON.stringify(result, null, 1) + '\n');
  console.log(`monthly.json: ${result.bills.length} bills, ${result.edits.length} edits, ${result.copies.length} copies, ${result.recur.length} recur, ${Object.keys(result.months).length} months`);
  await b.close();
} finally {
  server.kill();
}
