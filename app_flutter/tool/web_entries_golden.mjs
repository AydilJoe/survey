// Runs the web app's own All entries page (#tab-daily, renderDaily and the
// daily edit dialog in app/script.js), universal search (app/search.js),
// Reports (app/reports.js), the monthly recap (app/recap.js) and Home's Top
// spending card (renderHomeCats) in headless Chromium and writes
// test/golden/entries/reports.json:
//
//   daily      All entries per vault, filter text and wallet filter
//   edits      the edit dialog filled in and saved
//   deletes    Delete on an entry, then Undo
//   search     runSearch's groups and the sheet's text per query and scope
//   reports    the page per filter (range, kinds, category)
//   recap      recapFacts and recapTemplate per vault and day
//   homeCats   the Top spending card per vault
//
// test/reports_test.dart and test/entries_test.dart require the Dart port to
// show the same. Re-run after changing that code:
//
//   node app_flutter/tool/web_entries_golden.mjs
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
const PORT = 8740;
const AT = Date.UTC(2026, 0, 1);

let n = 0;
const spend = (id, date, amount, category, note = '', x = {}) => ({ id, createdAt: AT + (++n), kind: 'expense', date, amount, category, note, ...x });

const debts = [
  { id: 'debt-card', name: 'Visa card', kind: 'standard', balance: 1800, apr: 18, minPayment: 100, lender: 'Bank A' },
  { id: 'debt-ptptn', name: 'PTPTN', kind: 'standard', balance: 9000, apr: 1, minPayment: 200, lender: 'PTPTN' },
];
const savings = [{ id: 'g-umrah', name: 'Umrah', target: 15000, current: 2400 }];
const budgetPools = [
  { id: 'p-food', name: 'Food budget', limit: 15, rollover: false, active: true },
  { id: 'p-fun', name: 'Fun', limit: 5000, rollover: false, active: true },
];
const wallets = [
  { id: 'w-cash', name: 'Cash', type: 'cash', provider: 'cash', apps: [], alertDefault: false, opening: 100, openingDate: '2026-12-01', archived: false, createdAt: AT },
  { id: 'w-may', name: 'Maybank', type: 'bank', provider: 'maybank', apps: [], alertDefault: false, opening: 0, openingDate: '2026-12-01', archived: false, createdAt: AT },
];

const busyEntries = [
  spend('e1', '2026-12-10', 12.5, 'Food', 'Nasi lemak', { walletId: 'w-cash' }),
  spend('e2', '2026-12-10', 45, 'Transport', 'Petrol', { walletId: 'w-may' }),
  { id: 'e3', createdAt: AT + (++n), kind: 'debt', date: '2026-12-09', amount: 200, debtId: 'debt-ptptn', debtName: 'PTPTN', category: 'Debt', note: '' },
  { id: 'e4', createdAt: AT + (++n), kind: 'saving', date: '2026-12-08', amount: 300, savingId: 'g-umrah', savingName: 'Umrah', note: 'Monthly' },
  spend('e5', '2026-12-08', 89.9, 'Shopping', 'Shoes', { cardDebtId: 'debt-card', cardDebtName: 'Visa card' }),
  spend('e6', '2026-12-05', 18.2, 'Food', '', { budgetPoolId: 'p-food', budgetPoolName: 'Food budget' }),
  spend('e7', '2026-12-03', 7, '', ''),
  spend('e8', '2026-12-12', 25, 'Food', 'Dinner later'),
  spend('e9', '2026-12-01', 129, 'Bills', 'Internet'),
  spend('e10', '2026-12-02', 1200, 'Entertainment', 'Concert'),
  spend('e11', '2026-12-07', 43.2, 'Travel', 'Hotel deposit', { fx: { code: 'USD', amount: 10, rate: 4.32, fetched_at: '2026-12-07T02:00:00.000Z' } }),
  spend('e12', '2026-12-06', 50, 'Health', 'Clinic'),
  spend('e13', '2026-12-04', 80, 'Education', 'Books'),
  spend('e14', '2026-12-04', 35, 'Gifts', 'Birthday'),
  spend('n1', '2026-11-28', 40, 'Food', 'Nasi lemak'),
  spend('n2', '2026-11-15', 300, 'Transport', 'Petrol'),
  spend('n3', '2026-11-05', 22.4, 'Food', ''),
  spend('n4', '2026-11-03', 210.35, 'Groceries', 'Groceries'),
  { id: 'n5', createdAt: AT + (++n), kind: 'debt', date: '2026-11-10', amount: 500, debtId: 'debt-card', debtName: 'Visa card', category: 'Debt', note: '' },
  spend('n6', '2026-11-30', 30, 'Entertainment', ''),
  spend('n7', '2026-11-20', 14, 'Food', 'Café latte'),
  spend('n8', '2026-11-02', 2, 'Transport', 'Parking'),
  spend('o1', '2026-10-24', 15, 'Food', 'Teh tarik'),
  spend('o2', '2026-10-02', 150, 'Shopping', ''),
  spend('y1', '2025-12-25', 60, 'Food', 'Christmas dinner'),
];

const many = [];
for (let i = 0; i < 160; i++) {
  const day = 1 + (i % 28);
  const month = i < 80 ? '2026-11' : '2026-10';
  many.push(spend(`m${i}`, `${month}-${String(day).padStart(2, '0')}`, 1 + (i % 7), i % 2 ? 'Food' : 'Transport', `Item ${i}`));
}

const VAULTS = {
  empty: {},
  busy: {
    debts, savings, budgetPools, wallets, dailyExpenses: busyEntries,
    income: [
      { id: 'i1', name: 'Salary', amount: 5200, month: '2026-12', day: 1, repeatNext: true },
      { id: 'i2', name: 'Freelance', amount: 800, month: '2026-11', day: 20, repeatNext: false },
    ],
    expenses: [
      { id: 'b1', name: 'Rent', amount: 1500, month: '2026-12', day: 5, repeatNext: true },
      { id: 'b2', name: 'Internet', amount: 129, month: '2026-12', day: 20, repeatNext: true },
      { id: 'b3', name: 'Gym', amount: 99, month: '2026-12', day: 28, repeatNext: true },
    ],
    investments: [{ id: 'inv-asb', name: 'ASB', type: 'asb', units: 1000, unitPrice: 1, costBasis: 1000, valuations: [] }],
  },
  same: {
    dailyExpenses: [
      spend('s1', '2026-12-03', 100, 'Food'),
      spend('s2', '2026-11-03', 102, 'Food'),
    ],
  },
  decOnly: { dailyExpenses: [spend('d1', '2026-12-01', 30, 'Food', 'Breakfast')] },
  many: { dailyExpenses: many },
  savingsOnly: {
    savings,
    dailyExpenses: [{ id: 'x1', createdAt: AT, kind: 'saving', date: '2026-12-09', amount: 100, savingId: 'g-umrah', savingName: 'Umrah', note: '' }],
  },
};

const DAILY = [
  { vault: 'empty' },
  { vault: 'busy' },
  { vault: 'busy', q: 'nasi' },
  { vault: 'busy', q: 'PTPTN' },
  { vault: 'busy', q: 'visa' },
  { vault: 'busy', q: 'food budget' },
  { vault: 'busy', q: '12.5' },
  { vault: 'busy', q: 'oct' },
  { vault: 'busy', q: 'zzz' },
  { vault: 'busy', wallet: 'w-cash' },
  { vault: 'busy', wallet: 'none' },
  { vault: 'busy', wallet: 'w-may', q: 'nasi' },
  { vault: 'many' },
  { vault: 'many', more: 1 },
  { vault: 'savingsOnly' },
];

const EDITS = [
  { id: 'e1', f: { amount: '15', note: 'Nasi lemak ayam', category: 'Food & drink', wallet: '' } },
  { id: 'e3', f: { amount: '250' } },
  { id: 'e3', f: { amount: '50000' } },
  { id: 'e4', f: { amount: '100' } },
  { id: 'e5', f: { amount: '100' } },
  { id: 'e2', f: { amount: '' } },
  { id: 'e2', f: { amount: '-5' } },
  { id: 'e2', f: { date: '' } },
  { id: 'e2', f: { amount: '100000001' } },
  { id: 'e2', f: { date: '2026-11-01', wallet: 'w-cash' } },
  { id: 'e2', f: { category: '  ' } },
  { id: 'e11', f: { amount: '50' } },
];

const DELETES = ['e1', 'e3', 'e4', 'e5'];

const SEARCHES = [
  ['nasi'], ['nasi oct'], ['12.5'], ['50'], ['ptptn'], ['debt'], ['umrah'], ['salary'], ['rent'], ['food'],
  ['theme'], ['zakat'], ['dec'], ['24/10'], ['asb'], ['wallet'], ['cafe'], ['zzz'], ['999'], ['rm 12'],
  ['food', 'entries'], ['visa', 'debts'], ['fun', 'goals'], ['import', 'app'], ['monthly'], [''],
];

const REPORTS = [
  { vault: 'empty' },
  { vault: 'busy' },
  { vault: 'busy', preset: 'today' },
  { vault: 'busy', preset: 'thisWeek' },
  { vault: 'busy', preset: 'lastMonth' },
  { vault: 'busy', preset: 'last3Months' },
  { vault: 'busy', preset: 'custom', start: '2025-12-01', end: '2026-12-10' },
  { vault: 'busy', preset: 'custom', start: '2026-10-01', end: '2026-10-31' },
  { vault: 'busy', preset: 'custom', start: '2026-12-01', end: '2026-12-02' },
  { vault: 'busy', preset: 'custom', start: '2026-12-10', end: '2026-12-01' },
  { vault: 'busy', kinds: ['expense'] },
  { vault: 'busy', kinds: ['debt', 'saving'] },
  { vault: 'busy', kinds: [] },
  { vault: 'busy', category: 'Food' },
  { vault: 'busy', category: 'Food', kinds: ['debt'] },
  { vault: 'busy', preset: 'lastMonth', category: 'Transport' },
  { vault: 'many', preset: 'last3Months' },
  { vault: 'savingsOnly' },
];

const RECAPS = [
  { vault: 'busy', today: '2026-12-10' },
  { vault: 'busy', today: '2026-12-02' },
  { vault: 'busy', today: '2026-11-30' },
  { vault: 'decOnly', today: '2026-12-02' },
  { vault: 'same', today: '2026-12-10' },
  { vault: 'empty', today: '2026-12-10' },
  { vault: 'many', today: '2026-12-03' },
];

const server = spawn('python3', ['-m', 'http.server', String(PORT)], { cwd: repo, stdio: 'ignore' });
const base = `http://127.0.0.1:${PORT}`;
try {
  for (let i = 0; i < 50; i++) {
    try { if ((await fetch(`${base}/app/index.html`)).ok) break; } catch {}
    await new Promise((r) => setTimeout(r, 200));
  }
  const b = await chromium.launch();
  const ctx = await b.newContext({ timezoneId: 'Asia/Kuala_Lumpur', locale: 'en-MY' });
  await ctx.addInitScript(() => {
    window.ICLOUD_WEB_CONFIG = { apiToken: '' };
    window.DUITFUL_MILESTONE_SHEETS = false;
    window.DUITFUL_SETUP = false;
    window.DUITFUL_CONFIRM = 'native';
    window.DUITFUL_KIRA_DATE = '2026-11-26';
    let k = 0;
    crypto.randomUUID = () => `00000000-0000-4000-8000-${String(++k).padStart(12, '0')}`;
  });
  const p = await ctx.newPage();
  await p.clock.setFixedTime(NOW);
  const errors = [];
  p.on('pageerror', (e) => errors.push(e.message));
  p.on('dialog', (dl) => dl.accept());
  await p.goto(`${base}/app/index.html`);
  await p.waitForTimeout(500);
  await p.click('#btn-start-open');
  await p.waitForTimeout(1200);

  const result = await p.evaluate(async ({ VAULTS, DAILY, EDITS, DELETES, SEARCHES, REPORTS, RECAPS }) => {
    const tick = () => new Promise((r) => setTimeout(r, 0));
    const text = (el) => (el ? el.textContent.replace(/\s+/g, ' ').trim() : null);
    const hidden = (el) => !el || el.hidden;
    const $ = (id) => document.getElementById(id);
    const closeAll = () => document.querySelectorAll('dialog[open]').forEach((dl) => dl.close());
    const snap = (x) => JSON.parse(JSON.stringify(x));
    async function load(name) {
      const v = JSON.parse(JSON.stringify(VAULTS[name]));
      closeAll();
      state = coerceState({ ...emptyState(), lastOpenedMonth: '2026-12', ...v });
      selectedMonth = '2026-12';
      dailyWalletFilter = '';
      dailyShowLimit = DAILY_PAGE;
      searchQueries.daily = '';
      renderAll();
      await tick();
    }
    const toastOf = () => { const t = $('toast'); return t && t._toast ? t._toast.message : null; };
    const clearToast = () => { const t = $('toast'); if (t) t._toast = null; };

    const dailyNow = () => {
      const list = $('daily-list');
      const rows = [];
      for (const el of list.children) {
        if (el.classList.contains('daily-group-header')) {
          const s = el.querySelectorAll('span');
          rows.push({ day: text(s[0]), total: text(s[1]) });
        } else if (el.classList.contains('daily-entry')) {
          rows.push({
            id: el.dataset.id,
            pills: [...el.querySelectorAll('.primary-line .cat-pill')].map((x) => ({ text: text(x), cls: x.className })),
            note: text(el.querySelector('.daily-note')),
            amount: text(el.querySelector('.amount')),
            fx: text(el.querySelector('.fx-badge')),
            saving: el.querySelector('.amount').classList.contains('is-saving'),
            split: !!el.querySelector('[data-action="split-expense"]'),
          });
        } else if (el.matches('[data-daily-more]')) {
          rows.push({ more: text(el) });
        } else {
          rows.push({ empty: text(el) });
        }
      }
      const sel = $('daily-wallet-filter');
      return {
        monthTotal: text($('daily-month-total')),
        monthCount: text($('daily-month-count')),
        walletFilter: hidden(sel.closest('[data-wallet-filter-wrap]')) ? null : [...sel.options].map((o) => [o.value, o.textContent]),
        rows,
      };
    };

    const daily = [];
    for (const c of DAILY) {
      await load(c.vault);
      if (c.wallet) dailyWalletFilter = c.wallet;
      if (c.q) searchQueries.daily = c.q;
      if (c.more) dailyShowLimit += DAILY_PAGE;
      renderDaily();
      if (typeof tweenMoney === 'function') await new Promise((r) => setTimeout(r, 700));
      daily.push({ ...c, view: dailyNow() });
    }

    const edits = [];
    for (const c of EDITS) {
      await load('busy');
      clearToast();
      openDailyEditDialog(c.id);
      const dlg = $('daily-edit-dialog');
      const f = dlg.querySelector('form');
      const opened = {
        hint: text($('daily-edit-kind-hint')),
        amount: f.elements.amount.value,
        date: f.elements.date.value,
        category: f.elements.category.value,
        categoryShown: !hidden($('daily-edit-category-field')),
        note: f.elements.note.value,
        wallet: hidden(dlg.querySelector('[data-wallet-field]')) ? null : $('daily-edit-wallet').value,
        walletOptions: [...$('daily-edit-wallet').options].map((o) => [o.value, o.textContent]),
      };
      if ('amount' in c.f) f.elements.amount.value = c.f.amount;
      if ('date' in c.f) f.elements.date.value = c.f.date;
      if ('category' in c.f) f.elements.category.value = c.f.category;
      if ('note' in c.f) f.elements.note.value = c.f.note;
      if ('wallet' in c.f) $('daily-edit-wallet').value = c.f.wallet;
      $('btn-daily-edit-save').click();
      await tick();
      edits.push({
        ...c, opened,
        stillOpen: dlg.open,
        toast: toastOf(),
        entry: snap(state.dailyExpenses.find((e) => e.id === c.id)),
        debts: snap(state.debts.map((d) => [d.id, d.balance])),
        goals: snap(state.savings.map((g) => [g.id, g.current])),
      });
      closeAll();
    }

    const deletes = [];
    for (const id of DELETES) {
      await load('busy');
      clearToast();
      const before = snap(state);
      const btn = document.querySelector(`[data-action="delete-daily"][data-id="${id}"]`);
      btn.click();
      await tick();
      const after = {
        toast: toastOf(),
        ids: state.dailyExpenses.map((e) => e.id),
        debts: state.debts.map((d) => [d.id, d.balance]),
        goals: state.savings.map((g) => [g.id, g.current]),
      };
      const t = $('toast');
      t._toast.actions[0].run();
      await tick();
      deletes.push({ id, ...snap(after), undone: JSON.stringify(snap(state.dailyExpenses)) === JSON.stringify(before.dailyExpenses) && JSON.stringify(snap(state.debts)) === JSON.stringify(before.debts) && JSON.stringify(snap(state.savings)) === JSON.stringify(before.savings) });
    }

    await load('busy');
    const search = [];
    for (const [q, scope] of SEARCHES) {
      const r = runSearch(q, scope || 'all');
      const groups = {
        entries: r.entries.map((x) => ({ id: x.e.id, label: x.label, sub: x.sub })),
        recurring: r.recurring.map((x) => ({ kind: x.kind, id: x.r.id })),
        debts: r.debts.map((d) => d.id),
        goals: r.goals.map((x) => ({ type: x.type, id: x.g.id })),
        app: r.app.map((f) => f.title),
      };
      searchScope = scope || 'all';
      openSearch(q);
      await tick();
      const box = $('search-results');
      const sheet = [...box.children].map((g) => g.classList.contains('search-group')
        ? {
          head: text(g.querySelector('.search-group-head > span')),
          total: text(g.querySelector('.search-group-total')),
          rows: [...g.querySelectorAll('.search-opt')].map((o) => ({
            main: text(o.querySelector('.search-opt-main') || o.querySelector('.search-opt-more')),
            sub: text(o.querySelector('.search-opt-sub')),
            amt: text(o.querySelector('.search-opt-amt')),
            in: !!o.querySelector('.search-opt-amt.is-in'),
          })),
        }
        : { text: text(g) });
      search.push({ q, scope: scope || 'all', groups, sheet, status: text($('search-status')) });
      closeSearch({ wipe: true });
    }
    searchScope = 'all';

    const reportsNow = () => {
      const mom = $('reports-mom');
      const span = mom.querySelector('span');
      return {
        range: text($('reports-range-label')),
        total: text($('reports-total')),
        avg: text($('reports-avg')),
        count: text($('reports-count')),
        countSub: text($('reports-count-sub')),
        biggest: text($('reports-biggest-day')),
        mom: hidden(mom) ? null : { text: text(mom), cls: span ? span.className : null, title: span ? span.getAttribute('title') : null },
        spendTotal: hidden($('reports-spending-total')) ? null : text($('reports-spending-total')),
        kindNote: !hidden($('reports-spending-kind-note')),
        pieEmpty: !hidden($('reports-spending-empty')),
        slices: [...$('reports-spending-pie').children].map((x) => ({ tag: x.tagName, fill: x.getAttribute('fill'), title: text(x.querySelector('title')) })),
        legend: [...$('reports-spending-legend').querySelectorAll('li')].map((li) => ({
          swatch: li.querySelector('.spending-legend-swatch').style.background,
          name: text(li.querySelector('.spending-legend-name')),
          amount: text(li.querySelector('.spending-legend-amount')),
          pct: text(li.querySelector('.spending-legend-pct')),
          count: text(li.querySelector('.spending-legend-count')),
        })),
        trendHint: text($('reports-trend-hint')),
        trendDense: $('reports-trend').classList.contains('dense'),
        trend: [...$('reports-trend').querySelectorAll('.reports-trend-bar')].map((x) => ({
          value: text(x.querySelector('.value')), height: x.querySelector('.bar').style.height, label: text(x.querySelector('.label')), title: x.getAttribute('title'),
        })),
        trendEmpty: $('reports-trend').querySelector('.reports-trend-bar') ? null : text($('reports-trend')),
        top: [...$('reports-top').querySelectorAll('.reports-top-row')].map((x) => ({ name: text(x.querySelector('.top-name')), meta: text(x.querySelector('.top-meta')), amount: text(x.querySelector('.top-amount')) })),
        topEmpty: $('reports-top').querySelector('.reports-top-row') ? null : text($('reports-top')),
        categories: [...$('reports-category').options].map((o) => o.value),
      };
    };
    const reports = [];
    for (const c of REPORTS) {
      await load(c.vault);
      reportsState.preset = c.preset || 'thisMonth';
      reportsState.customStart = c.start || null;
      reportsState.customEnd = c.end || null;
      reportsState.kinds = new Set(c.kinds || ['expense', 'debt', 'saving']);
      reportsState.category = c.category || '__all__';
      renderReports();
      reports.push({ ...c, view: reportsNow() });
    }
    reportsState.preset = 'thisMonth';
    reportsState.kinds = new Set(['expense', 'debt', 'saving']);
    reportsState.category = '__all__';

    const recap = [];
    for (const c of RECAPS) {
      await load(c.vault);
      const f = recapFacts(c.today);
      recap.push({
        ...c,
        facts: f ? snap(f) : null,
        text: f ? recapTemplate(f) : null,
        title: f ? (f.full ? tr('{month} recap', { month: formatMonthLabel(f.month) }) : tr('{month} so far', { month: formatMonthLabel(f.month) })) : null,
        lines: f ? recapFactLines(f) : null,
      });
    }

    const homeCats = [];
    for (const v of ['empty', 'busy', 'many', 'savingsOnly']) {
      await load(v);
      renderHomeCats();
      homeCats.push({
        vault: v,
        shown: !hidden($('home-cats')),
        sub: text($('home-cats-sub')),
        rows: [...$('home-cats-list').querySelectorAll('li')].map((li) => ({
          name: text(li.querySelector('.home-cat-name')), amount: text(li.querySelector('.home-cat-amount')), width: li.querySelector('.home-cat-bar span').style.width,
        })),
      });
    }

    return { daily, edits, deletes, search, reports, recap, homeCats, features: SEARCH_FEATURES.map((f) => ({ title: f.title, where: f.where, kw: f.kw })) };
  }, { VAULTS, DAILY, EDITS, DELETES, SEARCHES, REPORTS, RECAPS });

  if (errors.length) throw new Error(`page errors: ${errors.join(' | ')}`);
  mkdirSync(out, { recursive: true });
  writeFileSync(path.join(out, 'reports.json'), JSON.stringify({ vaults: VAULTS, ...result }, null, 1) + '\n');
  console.log(`reports.json: ${result.daily.length} lists, ${result.edits.length} edits, ${result.deletes.length} deletes, ${result.search.length} searches, ${result.reports.length} reports, ${result.recap.length} recaps`);
  await b.close();
} finally {
  server.kill();
}
