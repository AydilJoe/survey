// Runs the web app's own Investments and Retirement cards (#tab-savings in
// app/index.html, app/investments.js: renderInvestments, the money-weighted
// return, yield on cost, the #form-investment submit with the free limit,
// the Top up / Update value / Dividend panels, the edit dialog, Delete, and
// renderInvestPlan with its dialog) in headless Chromium and writes
// test/golden/entries/invest.json:
//
//   views[]    per vault: the total, net worth line, free count, the return
//              and yield stats, the dividend line, the per-account rows and
//              each holding's row
//   adds       the add form filled in and submitted
//   topups, revalues, dividends   each panel filled in and recorded
//   edits      the edit dialog: what it showed, then what Save did
//   deletes    the question asked and the holdings afterwards
//   plans      the Retirement card for a set of plans
//   planEdits  the plan dialog's fields typed into, and the plan stored
//
// test/invest_test.dart requires the Dart port to show the same. Re-run after
// changing app/investments.js:
//
//   node app_flutter/tool/web_invest_golden.mjs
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
const PORT = 8737;

const hold = (id, name, account, extra) => ({
  id, name, account, kind: 'balance', balance: 0, units: 0, unitPrice: 0, costBasis: 0,
  zakatable: account !== 'EPF', expectedReturn: 0, createdAt: Date.UTC(2025, 0, 1),
  flows: [], valuations: [], dividends: [], ...(extra || {}),
});
const f = (date, amount) => ({ date, amount });
const v = (date, value) => ({ date, value });
const d = (date, amount, reinvested) => ({ date, amount, reinvested: !!reinvested });

const asb = hold('h-asb', 'ASB', 'ASB', {
  balance: 12000,
  flows: [f('2025-01-10', 10000), f('2025-06-01', 1500)],
  valuations: [v('2025-01-10', 10000), v('2025-06-01', 11600), v('2026-12-01', 12000)],
  dividends: [d('2025-03-01', 50), d('2025-12-31', 600, true), d('2026-03-01', 100)],
});
const epf = hold('h-epf', 'KWSP', 'EPF', {
  balance: 85000,
  flows: [f('2024-01-02', 70000), f('2025-01-02', 8000)],
  valuations: [v('2024-01-02', 70000), v('2025-01-02', 80000), v('2026-11-30', 85000)],
  dividends: [d('2026-02-28', 4500, true)],
});
const fund = hold('h-fund', 'Public Ittikal', 'Unit trust', {
  kind: 'units', units: 5000, unitPrice: 1.2345, costBasis: 5500,
  flows: [f('2026-10-01', 5500)],
  valuations: [v('2026-10-01', 5500), v('2026-12-05', 6172.5)],
});
const card = { id: 'd1', name: 'Card', balance: 3000, apr: 18, minPayment: 150, dueDay: 12, kind: 'standard' };
const goal = { id: 'g1', name: 'Emergency fund', target: 10000, current: 2000, createdAt: Date.UTC(2025, 0, 1) };

const VAULTS = {
  mixed: { investments: [asb, epf, fund], savings: [goal], debts: [card] },
  zakat: { investments: [asb, epf, fund], savings: [goal], debts: [card], zakat: true },
  young: {
    investments: [hold('h-new', 'ASB 2', 'ASB', { balance: 1000, flows: [f('2026-11-20', 1000)], valuations: [v('2026-11-20', 1000)] })],
    savings: [], debts: [],
  },
  loss: {
    investments: [hold('h-shares', 'Tech shares', 'Shares', {
      kind: 'units', units: 100, unitPrice: 2, costBasis: 500,
      flows: [f('2025-06-10', 500)], valuations: [v('2025-06-10', 500), v('2026-12-01', 200)],
    })],
    savings: [], debts: [card],
  },
  wipe: {
    investments: [hold('h-gone', 'Gold bar', 'Gold', {
      balance: 0, flows: [f('2025-01-01', 1000)], valuations: [v('2025-01-01', 1000), v('2026-11-01', 0)],
    })],
    savings: [], debts: [],
  },
  withdraw: {
    investments: [hold('h-fd', 'FD Maybank', 'FD', {
      balance: 5000, flows: [f('2025-01-01', 10000), f('2025-09-01', -6000)],
      valuations: [v('2025-01-01', 10000), v('2025-09-01', 4300), v('2026-12-01', 5000)],
      dividends: [d('2025-12-31', 350)],
    })],
    savings: [], debts: [],
  },
  noDividends: {
    investments: [hold('h-prs', 'PRS', 'PRS', {
      balance: 3000, flows: [f('2025-02-01', 3000)], valuations: [v('2025-02-01', 3000), v('2026-12-01', 3000)],
    })],
    savings: [], debts: [],
  },
  three: {
    investments: [
      hold('t1', 'ASB', 'ASB', { balance: 1000, flows: [f('2026-01-01', 1000)], valuations: [v('2026-01-01', 1000)] }),
      hold('t2', 'Tabung Haji', 'Tabung Haji', { balance: 2000, flows: [f('2026-01-01', 2000)], valuations: [v('2026-01-01', 2000)] }),
      hold('t3', 'Gold', 'Gold', { balance: 3000, flows: [f('2026-01-01', 3000)], valuations: [v('2026-01-01', 3000)] }),
    ],
    savings: [], debts: [],
  },
  four: {
    investments: ['ASB', 'Tabung Haji', 'Gold', 'Other'].map((a, i) =>
      hold(`q${i}`, `${a} ${i}`, a, { balance: 100 * (i + 1), flows: [f('2026-01-01', 100 * (i + 1))], valuations: [v('2026-01-01', 100 * (i + 1))] })),
    savings: [], debts: [],
  },
  none: { investments: [], savings: [], debts: [] },
};

const ADDS = [
  { id: 'balance-ok', base: 'none', f: { name: 'ASB', account: 'ASB', balance: '12000' } },
  { id: 'balance-blank', base: 'none', f: { name: 'Tabung Haji', account: 'Tabung Haji' } },
  { id: 'balance-zero', base: 'none', f: { name: 'PRS', account: 'PRS', balance: '0' } },
  { id: 'balance-negative', base: 'none', f: { name: 'X', account: 'Other', balance: '-5' } },
  { id: 'balance-huge', base: 'none', f: { name: 'X', account: 'Other', balance: '200000000' } },
  { id: 'name-spaces', base: 'none', f: { name: '   ', account: 'Other', balance: '100' } },
  { id: 'epf', base: 'none', f: { name: ' KWSP ', account: 'EPF', balance: '50000' } },
  { id: 'units-ok', base: 'none', kind: 'units', f: { name: 'Public Ittikal', account: 'Unit trust', units: '1000', unitPrice: '1.2345', costBasis: '1100' } },
  { id: 'units-no-cost', base: 'none', kind: 'units', f: { name: 'Maybank shares', account: 'Shares', units: '200', unitPrice: '9.12' } },
  { id: 'units-zero-price', base: 'none', kind: 'units', f: { name: 'X', account: 'Shares', units: '10', unitPrice: '0' } },
  { id: 'units-blank', base: 'none', kind: 'units', f: { name: 'X', account: 'Shares' } },
  { id: 'gated', base: 'three', f: { name: 'More gold', account: 'Gold', balance: '500' } },
  { id: 'pro-over', base: 'three', pro: true, f: { name: 'More gold', account: 'Gold', balance: '500' } },
];
const TOPUPS = [
  { base: 'mixed', h: 'h-asb', amount: '500' },
  { base: 'mixed', h: 'h-asb', amount: '-200' },
  { base: 'mixed', h: 'h-asb', amount: '-20000' },
  { base: 'mixed', h: 'h-fund', amount: '1234.5' },
  { base: 'mixed', h: 'h-asb', amount: '0' },
  { base: 'mixed', h: 'h-asb', amount: '' },
];
const REVALUES = [
  { base: 'mixed', h: 'h-asb', value: '13000' },
  { base: 'mixed', h: 'h-fund', value: '1.5' },
  { base: 'mixed', h: 'h-asb', value: '0' },
  { base: 'mixed', h: 'h-asb', value: '-1' },
  { base: 'mixed', h: 'h-asb', value: '' },
];
const DIVIDENDS = [
  { base: 'mixed', h: 'h-asb', amount: '320', date: '2026-11-30', reinvested: false },
  { base: 'mixed', h: 'h-asb', amount: '200', date: '', reinvested: true },
  { base: 'mixed', h: 'h-fund', amount: '61.7', date: '2026-12-01', reinvested: true },
  { base: 'mixed', h: 'h-epf', amount: '4000', date: '2025-12-31', reinvested: true },
  { base: 'mixed', h: 'h-asb', amount: '0', date: '2026-12-01', reinvested: false },
  { base: 'mixed', h: 'h-asb', amount: '-5', date: '2026-12-01', reinvested: false },
];
const EDITS = [
  { base: 'mixed', h: 'h-asb', f: { name: 'ASB 1', balance: '12500' } },
  { base: 'mixed', h: 'h-epf', f: { account: 'ASB' } },
  { base: 'zakat', h: 'h-epf', f: { account: 'ASB' } },
  { base: 'zakat', h: 'h-asb', f: { zakatable: false } },
  { base: 'mixed', h: 'h-fund', f: { units: '5100', unitPrice: '1.3', costBasis: '5700' } },
  { base: 'mixed', h: 'h-fund', f: { costBasis: '' } },
  { base: 'mixed', h: 'h-asb', f: { name: '  ' } },
  { base: 'mixed', h: 'h-asb', f: { balance: '-1' } },
  { base: 'mixed', h: 'h-asb', f: { balance: '' } },
];
const DELETES = [{ base: 'mixed', h: 'h-fund' }, { base: 'young', h: 'h-new' }];

const PLANS = [
  { id: 'off', base: 'mixed', plan: null },
  { id: 'basic', base: 'mixed', plan: { enabled: true, currentAge: 30, retireAge: 60, realReturn: 4, targetMonthly: 5000, monthlyContribution: 1000 } },
  { id: 'coasting', base: 'mixed', plan: { enabled: true, currentAge: 45, retireAge: 60, realReturn: 5, targetMonthly: 2000 } },
  { id: 'no-target', base: 'mixed', plan: { enabled: true } },
  { id: 'bad-horizon', base: 'mixed', plan: { enabled: true, currentAge: 60, retireAge: 55, targetMonthly: 3000 } },
  { id: 'override', base: 'mixed', plan: { enabled: true, targetPot: 2000000, targetMonthly: 5000, monthlyContribution: 500 } },
  { id: 'no-savings', base: 'mixed', plan: { enabled: true, targetMonthly: 4000, includeSavings: false } },
  { id: 'zero-return', base: 'none', plan: { enabled: true, realReturn: 0, targetMonthly: 3000, monthlyContribution: 800 } },
  { id: 'negative', base: 'young', plan: { enabled: true, realReturn: -2, targetMonthly: 2000, monthlyContribution: 300 } },
  { id: 'clamped', base: 'none', plan: { enabled: true, currentAge: 5, retireAge: 150, realReturn: 50, targetMonthly: -10 } },
  { id: 'past-target', base: 'mixed', plan: { enabled: true, currentAge: 30, retireAge: 65, realReturn: 6, targetMonthly: 1000, monthlyContribution: 2000 } },
];
// Typed into the plan dialog, one field at a time (each fires "change").
const PLAN_EDITS = [
  { base: 'none', set: [['invest-plan-current-age', '35'], ['invest-plan-retire-age', '62'], ['invest-plan-return', '0'], ['invest-plan-target-monthly', '4500.50'], ['invest-plan-contribution', '750']] },
  { base: 'none', set: [['invest-plan-current-age', ''], ['invest-plan-retire-age', '200'], ['invest-plan-return', '-30']] },
  { base: 'none', set: [['invest-plan-target-pot', '1500000'], ['invest-plan-include-savings', false]] },
  { base: 'none', set: [['invest-plan-target-pot', '1500000'], ['invest-plan-target-pot', '']] },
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
  p.on('dialog', (dl) => dl.accept());
  await p.goto(`${base}/app/index.html`);
  await p.waitForTimeout(500);
  await p.click('#btn-start-open');
  await p.waitForTimeout(1200);

  const result = await p.evaluate(async ({ VAULTS, ADDS, TOPUPS, REVALUES, DIVIDENDS, EDITS, DELETES, PLANS, PLAN_EDITS }) => {
    document.querySelectorAll('dialog[open]').forEach((dl) => dl.close());
    const tick = () => new Promise((r) => setTimeout(r, 0));
    const text = (el) => (el ? el.textContent.replace(/\s+/g, ' ').trim() : null);
    const hidden = (el) => !el || el.hidden;
    const $ = (id) => document.getElementById(id);
    async function load(name, opts = {}) {
      const { zakat, ...v } = JSON.parse(JSON.stringify(VAULTS[name]));
      state = coerceState({
        ...emptyState(), lastOpenedMonth: '2026-12', ...v, pro: !!opts.pro,
        shariah: { ...emptyShariah(), zakatEnabled: !!zakat },
        investPlan: opts.plan === undefined ? null : opts.plan,
      });
      selectedMonth = '2026-12';
      openInvestPanel = null;
      renderAll();
      await tick();
    }
    const rowsNow = () => [...document.querySelectorAll('#investments-list .invest-row')].map((r) => {
      const nameEl = r.querySelector('.invest-name');
      const dot = nameEl.querySelector('.invest-zakat-dot');
      const ret = r.querySelector('.invest-return');
      return {
        id: r.dataset.id,
        name: nameEl.firstChild ? nameEl.firstChild.textContent.trim() : '',
        account: text(nameEl.querySelector('.invest-account')),
        zakat: dot ? dot.getAttribute('aria-label') : null,
        value: text(r.querySelector('.invest-value')),
        meta: [...r.querySelectorAll('.invest-meta > span:not(.invest-return)')].map(text),
        ret: text(ret),
        retClass: ret.classList.contains('neg') ? 'neg' : ret.classList.contains('pos') ? 'pos' : null,
        retTitle: ret.getAttribute('title'),
        actions: [...r.querySelectorAll('.invest-actions button')].map((x) => x.getAttribute('aria-label') || text(x)),
      };
    });
    const cardNow = () => {
      const perf = $('invest-perf');
      const mwr = $('invest-mwr');
      const acc = $('invest-accounts');
      const fc = document.querySelector('#investments-card [data-free-count=investments]');
      return {
        total: text($('invest-total')),
        networth: hidden($('dash-invest-line')) ? null : text($('dash-invest-line')),
        freeCount: hidden(fc) ? null : text(fc),
        perf: hidden(perf) ? null : {
          mwr: text(mwr),
          mwrClass: mwr.classList.contains('neg') ? 'neg' : mwr.classList.contains('pos') ? 'pos' : null,
          mwrSub: text($('invest-mwr-sub')),
          yoc: text($('invest-yoc')),
          yocSub: text($('invest-yoc-sub')),
        },
        dividendLine: hidden($('invest-dividend-line')) ? null : text($('invest-dividend-line')),
        accounts: hidden(acc) ? null : [...acc.querySelectorAll('.invest-account-row')].map((r) => [
          text(r.querySelector('.invest-account')), text(r.querySelector('.invest-account-count')), text(r.querySelector('.invest-account-total')),
        ]),
        empty: state.investments.length ? null : text(document.querySelector('#investments-list .empty')),
        rows: rowsNow(),
      };
    };

    const views = {};
    for (const name of Object.keys(VAULTS)) {
      await load(name);
      views[name] = cardNow();
    }

    const toastEl = () => $('toast');
    const clearToast = () => { const t = toastEl(); if (t) t._toast = null; };
    const toastOf = () => { const t = toastEl(); return t && t._toast ? t._toast.message : null; };
    const noRender = (fn) => { const real = renderAll; renderAll = () => {}; try { fn(); } finally { renderAll = real; } };
    const paywall = () => {
      const dl = $('paywall-dialog');
      const open = !!(dl && dl.open);
      const reason = open ? text($('paywall-reason')) : null;
      if (open) dl.close();
      return open ? reason : null;
    };
    const invalidOf = (form) => [...form.querySelectorAll('input, select')].filter((el) => !el.disabled && !el.checkValidity()).map((el) => el.name);
    const snap = () => JSON.parse(JSON.stringify(state.investments));

    const form = $('form-investment');
    const adds = [];
    for (const c of ADDS) {
      await load(c.base, { pro: c.pro });
      form.reset();
      setInvestKind(c.kind || 'balance');
      clearToast();
      for (const [k, val] of Object.entries(c.f)) form.querySelector(`[name="${k}"]`).value = val;
      const before = JSON.stringify(state.investments);
      const valid = form.checkValidity();
      const invalid = invalidOf(form);
      noRender(() => form.requestSubmit());
      adds.push({ ...c, valid, invalid, investments: JSON.stringify(state.investments) === before ? null : snap(), toast: toastOf(), paywall: paywall() });
    }

    const panel = async (id, which) => {
      document.querySelector(`#investments-list button[data-action='invest-panel'][data-panel='${which}'][data-id='${id}']`).click();
      await tick();
    };
    const input = (id, which) => document.querySelector(`[data-invest-input="${which}"][data-id="${id}"]`);
    const record = (id, action) => document.querySelector(`#investments-list button[data-action='${action}'][data-id='${id}']`);
    const holding = (id) => JSON.parse(JSON.stringify(state.investments.find((h) => h.id === id) || null));

    const topups = [];
    for (const c of TOPUPS) {
      await load(c.base);
      clearToast();
      await panel(c.h, 'topup');
      const box = input(c.h, 'topup');
      const shown = { label: text(box.closest('label').querySelector('span')), placeholder: box.placeholder };
      box.value = c.amount;
      const before = JSON.stringify(state.investments);
      noRender(() => record(c.h, 'invest-topup').click());
      const after = input(c.h, 'topup');
      topups.push({ ...c, shown, holding: JSON.stringify(state.investments) === before ? null : holding(c.h), toast: toastOf(), placeholder: after ? after.placeholder : null });
    }

    const revalues = [];
    for (const c of REVALUES) {
      await load(c.base);
      clearToast();
      await panel(c.h, 'value');
      const box = input(c.h, 'value');
      const shown = { label: text(box.closest('label').querySelector('span')), value: box.value, hint: text(box.closest('.invest-panel').querySelector('.hint')) };
      box.value = c.value;
      const before = JSON.stringify(state.investments);
      noRender(() => record(c.h, 'invest-revalue').click());
      revalues.push({ ...c, shown, holding: JSON.stringify(state.investments) === before ? null : holding(c.h), toast: toastOf() });
    }

    const dividends = [];
    for (const c of DIVIDENDS) {
      await load(c.base);
      clearToast();
      await panel(c.h, 'dividend');
      const box = input(c.h, 'dividend');
      const dateBox = input(c.h, 'dividend-date');
      const shown = { date: dateBox.value, reinvested: text(input(c.h, 'dividend-reinvested').closest('label')) };
      box.value = c.amount;
      dateBox.value = c.date;
      input(c.h, 'dividend-reinvested').checked = c.reinvested;
      const before = JSON.stringify(state.investments);
      noRender(() => record(c.h, 'invest-dividend').click());
      const after = input(c.h, 'dividend');
      dividends.push({ ...c, shown, holding: JSON.stringify(state.investments) === before ? null : holding(c.h), toast: toastOf(), placeholder: after ? after.placeholder : null });
    }

    const edits = [];
    const ef = $('edit-form');
    for (const c of EDITS) {
      await load(c.base);
      clearToast();
      openEditDialog('investment', c.h);
      const shown = {
        title: text($('edit-title')),
        fields: Object.fromEntries([...ef.querySelectorAll('#edit-fields input, #edit-fields select')].map((el) => [el.name, el.type === 'checkbox' ? el.checked : el.value])),
        labels: [...ef.querySelectorAll('#edit-fields label.field > span')].map(text),
        hint: text(ef.querySelector('#edit-fields .hint')),
      };
      for (const [k, val] of Object.entries(c.f)) {
        const el = ef.querySelector(`[name="${k}"]`);
        if (el.type === 'checkbox') el.checked = val; else el.value = val;
      }
      const before = JSON.stringify(state.investments);
      const valid = ef.checkValidity();
      const invalid = invalidOf(ef);
      noRender(() => ef.requestSubmit());
      edits.push({ ...c, shown, valid, invalid, holding: JSON.stringify(state.investments) === before ? null : holding(c.h), open: $('edit-dialog').open });
      if ($('edit-dialog').open) $('edit-dialog').close();
    }

    const deletes = [];
    for (const c of DELETES) {
      await load(c.base);
      let asked = null;
      const real = window.confirm;
      window.confirm = (m) => { asked = m; return true; };
      document.querySelector(`#investments-list button[data-action='delete-investment'][data-id='${c.h}']`).click();
      await new Promise((r) => setTimeout(r, 30));
      window.confirm = real;
      deletes.push({ ...c, asked, ids: state.investments.map((h) => h.id) });
    }

    const plans = [];
    for (const c of PLANS) {
      await load(c.base, { plan: c.plan });
      const pill = $('invest-plan-pill');
      plans.push({
        ...c,
        card: !hidden($('invest-plan-card')),
        optin: hidden($('invest-plan-optin')) ? null : text($('invest-plan-optin')),
        stored: JSON.parse(JSON.stringify(investPlanState())),
        summary: JSON.parse(JSON.stringify(investPlanSummary())),
        shown: hidden($('invest-plan-card')) ? null : {
          pill: hidden(pill) ? null : text(pill),
          pillClass: hidden(pill) ? null : (pill.classList.contains('ok') ? 'ok' : 'warn'),
          coast: text($('invest-plan-coast')),
          coastNote: text($('invest-plan-coast-note')),
          target: text($('invest-plan-target')),
          targetSub: text($('invest-plan-target-sub')),
          current: text($('invest-plan-current')),
          currentSub: text($('invest-plan-current-sub')),
          projected: text($('invest-plan-projected')),
          projectedSub: text($('invest-plan-projected-sub')),
          line: text($('invest-plan-summary')),
        },
      });
    }

    const planEdits = [];
    for (const c of PLAN_EDITS) {
      await load(c.base, { plan: { enabled: true } });
      $('btn-invest-plan-edit').click();
      const moreOpen = [$('invest-plan-more').open];
      $('invest-plan-dialog').close();
      const steps = [];
      for (const [id, val] of c.set) {
        const el = $(id);
        if (el.type === 'checkbox') el.checked = val; else el.value = val;
        el.dispatchEvent(new Event('change', { bubbles: true }));
        await tick();
        steps.push(JSON.parse(JSON.stringify(state.investPlan)));
      }
      $('btn-invest-plan-edit').click();
      moreOpen.push($('invest-plan-more').open);
      $('invest-plan-dialog').close();
      planEdits.push({ ...c, steps, moreOpen });
    }

    return { views, adds, topups, revalues, dividends, edits, deletes, plans, planEdits };
  }, { VAULTS, ADDS, TOPUPS, REVALUES, DIVIDENDS, EDITS, DELETES, PLANS, PLAN_EDITS });

  if (errors.length) throw new Error(`page errors: ${errors.join(' | ')}`);
  mkdirSync(out, { recursive: true });
  writeFileSync(path.join(out, 'invest.json'), JSON.stringify({ vaults: VAULTS, ...result }, null, 1) + '\n');
  console.log(`invest.json: ${Object.keys(result.views).length} views, ${result.adds.length} adds, ${result.topups.length} top-ups, ${result.revalues.length} revalues, ${result.dividends.length} dividends, ${result.edits.length} edits, ${result.deletes.length} deletes, ${result.plans.length} plans, ${result.planEdits.length} plan edits`);
  await b.close();
} finally {
  server.kill();
}
