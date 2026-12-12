// Runs the web app's own Budget Pools card (#tab-flow in app/index.html:
// renderBudgetManager, poolUsageInMonth, effectiveLimit with rollover and
// per-month limits, the #form-budget-pool submit with its Pro gates, the
// templates, Delete with Undo, the Active switch, "Copy overrides from last
// month", and Money out's pool line from attachPoolDropdownToForm in
// app/script.js) in headless Chromium and writes
// test/golden/entries/pools.json:
//
//   views[]   per vault and month: the rows (name, tags, meta line, bar,
//             colour, Active), the finished-month note, the templates, the
//             copy button and Kira's "a bit over" line
//   saves     the pool form filled in and submitted (new and edit, Free and
//             Pro): what the form showed, the toast, the paywall, the pools
//             and entries afterwards
//   deletes, actives, copies   Delete, the Active switch, Copy overrides
//   previews  Money out's pool line for a picked pool and amount
//
// test/pools_test.dart requires the Dart port to show the same. Re-run after
// changing the pool code in the web app:
//
//   node app_flutter/tool/web_pools_golden.mjs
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
const PORT = 8736;

const pool = (id, name, limit, color, extra) => ({
  id, name, limit, color, active: false, rollover: false, monthlyLimits: {}, createdAt: Date.UTC(2026, 8, 1), ...(extra || {}),
});
const debtPool = () => ({
  id: 'system-debt', name: 'Debt', limit: 0, color: '#3F4747', active: false, rollover: false, monthlyLimits: {}, system: 'debt', createdAt: Date.UTC(2026, 5, 1),
});
const spend = (id, date, amount, poolId, poolName) => ({
  id, createdAt: Date.UTC(2026, 0, 1), kind: 'expense', date, amount, category: poolName, note: '', budgetPoolId: poolId, budgetPoolName: poolName,
});
const bill = (id, name, amount, month, poolId, poolName) => ({
  id, name, amount, month, day: 5, repeatNext: true, budgetPoolId: poolId, budgetPoolName: poolName,
});
const card = { id: 'd1', name: 'Card', balance: 3000, apr: 18, minPayment: 150, dueDay: 12, kind: 'standard' };

const VAULTS = {
  mixed: {
    debts: [card],
    budgetPools: [
      debtPool(),
      pool('p-shop', 'Shopping', 500, '#E07A5F', { active: true }),
      pool('p-groc', 'Groceries', 800, '#81B29A', { rollover: true, monthlyLimits: { '2026-11': 600 }, createdAt: Date.UTC(2026, 9, 15) }),
      pool('p-subs', 'Subscriptions', 100, '#5A7BA8', { monthlyLimits: { '2026-12': 150 }, createdAt: Date.UTC(2026, 10, 20) }),
    ],
    dailyExpenses: [
      spend('e1', '2026-12-02', 120, 'p-shop', 'Shopping'),
      spend('e2', '2026-12-08', 450, 'p-shop', 'Shopping'),
      spend('e3', '2026-12-05', 300, 'p-groc', 'Groceries'),
      { id: 'e4', createdAt: Date.UTC(2026, 0, 1), kind: 'debt', date: '2026-12-03', amount: 150, debtId: 'd1', debtName: 'Card', note: '', budgetPoolId: 'system-debt', budgetPoolName: 'Debt' },
      spend('e5', '2026-11-10', 450, 'p-groc', 'Groceries'),
      spend('e6', '2026-11-15', 200, 'p-shop', 'Shopping'),
      spend('e7', '2026-10-20', 700, 'p-groc', 'Groceries'),
      spend('e8', '2026-09-05', 100, 'p-groc', 'Groceries'),
    ],
    expenses: [
      bill('x1', 'Netflix', 55, '2026-12', 'p-subs', 'Subscriptions'),
      bill('x2', 'Spotify', 15.9, '2026-12', 'p-subs', 'Subscriptions'),
      bill('x3', 'Netflix', 55, '2026-11', 'p-subs', 'Subscriptions'),
    ],
  },
  none: { debts: [], budgetPools: [], dailyExpenses: [], expenses: [] },
  debtOnly: { debts: [card], budgetPools: [debtPool()], dailyExpenses: [], expenses: [] },
  oneUnder: {
    debts: [],
    budgetPools: [debtPool(), pool('p-fun', 'Fun', 300, '#9B7EBD')],
    dailyExpenses: [spend('f1', '2026-12-04', 240, 'p-fun', 'Fun')],
    expenses: [],
  },
  zeroLimit: {
    debts: [],
    budgetPools: [pool('p-zero', 'Someday', 0, '#E6B85C', { active: true })],
    dailyExpenses: [spend('z1', '2026-12-01', 40, 'p-zero', 'Someday')],
    expenses: [],
  },
};

const VIEWS = [
  ['mixed', '2026-12'], ['mixed', '2026-11'], ['mixed', '2026-10'], ['mixed', '2026-09'], ['mixed', '2027-01'],
  ['none', '2026-12'], ['debtOnly', '2026-12'], ['oneUnder', '2026-12'], ['oneUnder', '2026-11'], ['zeroLimit', '2026-12'],
];

// The pool form. `edit` names the pool; `template` clicks a "Start with"
// chip; `f` the fields (rollover a tick, color a swatch).
const SAVES = [
  { id: 'new-ok', base: 'none', f: { name: 'Shopping', limit: '500', color: '#9B7EBD' } },
  { id: 'new-blank-name', base: 'none', f: { name: '', limit: '100' } },
  { id: 'new-spaces', base: 'none', f: { name: '   ', limit: '100' } },
  { id: 'new-limit-zero', base: 'none', f: { name: 'Fun', limit: '0' } },
  { id: 'new-limit-blank', base: 'none', f: { name: 'Fun' } },
  { id: 'new-dup', base: 'mixed', pro: true, f: { name: 'shopping ', limit: '100' } },
  { id: 'new-dup-debt', base: 'debtOnly', f: { name: 'debt', limit: '100' } },
  { id: 'new-gated', base: 'oneUnder', f: { name: 'Travel', limit: '100' } },
  { id: 'new-rollover-free', base: 'none', f: { name: 'Fun', limit: '200', rollover: true } },
  { id: 'new-override-free', base: 'none', f: { name: 'Fun', limit: '200', thisMonthOverride: '300' } },
  { id: 'new-pro-all', base: 'mixed', pro: true, f: { name: 'Travel', limit: '1000', rollover: true, thisMonthOverride: '1500', color: '#E6B85C' } },
  { id: 'template', base: 'none', template: 'Groceries', f: { limit: '600' } },
  { id: 'edit-rename', base: 'mixed', edit: 'p-shop', f: { name: 'Shopping & fun', limit: '600' } },
  { id: 'edit-keep-rollover-free', base: 'mixed', edit: 'p-groc', f: { name: 'Food' } },
  { id: 'edit-clear-override-free', base: 'mixed', edit: 'p-subs', f: { thisMonthOverride: '' } },
  { id: 'edit-same-override-free', base: 'mixed', edit: 'p-subs', f: { limit: '120' } },
  { id: 'edit-change-override-free', base: 'mixed', edit: 'p-subs', f: { thisMonthOverride: '200' } },
  { id: 'edit-override-zero', base: 'mixed', pro: true, edit: 'p-subs', f: { thisMonthOverride: '0' } },
  { id: 'edit-rollover-on-free', base: 'mixed', edit: 'p-shop', f: { rollover: true } },
  { id: 'edit-rollover-off-free', base: 'mixed', edit: 'p-groc', f: { rollover: false } },
  { id: 'edit-dup', base: 'mixed', pro: true, edit: 'p-subs', f: { name: 'GROCERIES' } },
];
const DELETES = [{ base: 'mixed', pool: 'p-shop' }, { base: 'oneUnder', pool: 'p-fun' }];
const ACTIVES = [
  { base: 'mixed', pool: 'p-groc', on: true },
  { base: 'mixed', pool: 'p-shop', on: false },
];
const COPIES = [
  { base: 'mixed', pro: false },
  { base: 'mixed', pro: true },
  { base: 'oneUnder', pro: true },
];
// Money out's line under the pool picker: `pool` picked (or left to the
// active pool / the category), `amount` typed.
const PREVIEWS = [
  { base: 'mixed', amount: '10' },
  { base: 'mixed', pool: 'p-groc', amount: '100' },
  { base: 'mixed', pool: 'p-groc', amount: '600' },
  { base: 'mixed', pool: 'p-groc', amount: '' },
  { base: 'mixed', pool: 'p-subs', amount: '' },
  { base: 'mixed', category: 'groceries', amount: '50' },
  { base: 'mixed', pool: '', amount: '50' },
  { base: 'oneUnder', pool: 'p-fun', amount: '0.5' },
  { base: 'zeroLimit', amount: '12.5' },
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

  const result = await p.evaluate(async ({ VAULTS, VIEWS, SAVES, DELETES, ACTIVES, COPIES, PREVIEWS }) => {
    document.querySelectorAll('dialog[open]').forEach((d) => d.close());
    const tick = () => new Promise((r) => setTimeout(r, 0));
    const text = (el) => (el ? el.textContent.replace(/\s+/g, ' ').trim() : null);
    const hidden = (el) => !el || el.hidden;
    async function load(name, opts = {}) {
      const v = JSON.parse(JSON.stringify(VAULTS[name]));
      state = coerceState({ ...emptyState(), lastOpenedMonth: '2026-12', ...v, pro: !!opts.pro });
      selectedMonth = opts.month || '2026-12';
      closePoolForm();
      renderAll();
      await tick();
    }
    const rowsNow = () => [...document.querySelectorAll('#budget-pool-list .pool-row')].map((r) => {
      const nameEl = r.querySelector('.pool-name');
      const fill = r.querySelector('.pool-progress .fill');
      const active = r.querySelector('input[data-action=toggle-active]');
      return {
        id: r.dataset.id,
        name: nameEl.firstChild ? nameEl.firstChild.textContent : '',
        tags: [...nameEl.querySelectorAll('.system-tag')].map((t) => text(t)),
        system: r.classList.contains('system'),
        meta: text(r.querySelector('.pool-meta')),
        width: fill.style.width,
        over: fill.classList.contains('over'),
        color: r.querySelector('.swatch').style.background,
        active: active ? active.checked : null,
        more: r.querySelector('.row-more') ? r.querySelector('.row-more').getAttribute('aria-label') : null,
      };
    });
    const cardNow = () => ({
      rows: rowsNow(),
      note: hidden(document.getElementById('pool-month-note')) ? null : text(document.getElementById('pool-month-note')),
      templates: hidden(document.getElementById('pool-templates')) ? null : [...document.querySelectorAll('#pool-templates .pool-template')].map((t) => text(t)),
      copy: !hidden(document.getElementById('btn-copy-pool-overrides')),
      kira: !hidden(document.getElementById('pool-kira-note')),
    });

    const views = [];
    for (const [name, month] of VIEWS) {
      await load(name, { month });
      views.push({ vault: name, month, ...cardNow() });
    }

    const toastEl = () => document.getElementById('toast');
    const clearToast = () => { const t = toastEl(); if (t) t._toast = null; };
    const toastOf = () => { const t = toastEl(); return t && t._toast ? t._toast.message : null; };
    const actionsOf = () => { const t = toastEl(); return t && t._toast ? t._toast.actions.map((a) => a.label) : []; };
    const noRender = (fn) => { const real = renderAll; renderAll = () => {}; try { fn(); } finally { renderAll = real; } };
    const paywall = () => {
      const d = document.getElementById('paywall-dialog');
      const open = !!(d && d.open);
      const reason = open ? text(document.getElementById('paywall-reason')) : null;
      if (open) d.close();
      return open ? reason : null;
    };
    const snap = () => JSON.parse(JSON.stringify({ budgetPools: state.budgetPools, dailyExpenses: state.dailyExpenses, expenses: state.expenses }));
    const form = document.getElementById('form-budget-pool');
    const invalidOf = () => [...form.querySelectorAll('input')].filter((el) => !el.disabled && !el.checkValidity()).map((el) => el.name);

    const saves = [];
    for (const c of SAVES) {
      await load(c.base, { pro: c.pro });
      clearToast();
      if (c.edit) {
        document.querySelector(`#budget-pool-list button[data-action='edit-pool'][data-id='${c.edit}']`).click();
      } else if (c.template) {
        document.querySelector(`#pool-templates .pool-template[data-template='${c.template}']`).click();
      } else {
        document.getElementById('btn-add-pool').click();
      }
      const gated = paywall();
      if (form.hidden) {
        saves.push({ ...c, gatedOnOpen: gated });
        continue;
      }
      await new Promise((r) => setTimeout(r, 40));
      const shown = {
        title: text(document.getElementById('pool-form-title')),
        name: form.querySelector('[name=name]').value,
        limit: form.querySelector('[name=limit]').value,
        rollover: form.querySelector('[name=rollover]').checked,
        override: form.querySelector('[name=thisMonthOverride]').value,
        overrideLabel: text(document.querySelector('#pool-more label.field > span')),
        moreOpen: document.getElementById('pool-more').open,
        color: (form.querySelector('[name=color]:checked') || {}).value || null,
        focus: document.activeElement && document.activeElement.name,
        colors: [...form.querySelectorAll('[name=color]')].map((r) => [r.value, r.getAttribute('aria-label')]),
      };
      for (const [k, v] of Object.entries(c.f)) {
        if (k === 'rollover') form.querySelector('[name=rollover]').checked = v;
        else if (k === 'color') form.querySelector(`[name=color][value='${v}']`).checked = true;
        else form.querySelector(`[name="${k}"]`).value = v;
      }
      const before = snap();
      const valid = form.checkValidity();
      const invalid = invalidOf();
      noRender(() => form.requestSubmit());
      const after = snap();
      saves.push({
        ...c, shown, valid, invalid,
        changed: JSON.stringify(after) === JSON.stringify(before) ? null : after,
        toast: toastOf(), paywall: paywall(), open: !form.hidden,
      });
    }

    const deletes = [];
    for (const c of DELETES) {
      await load(c.base);
      clearToast();
      noRender(() => document.querySelector(`#budget-pool-list button[data-action='delete-pool'][data-id='${c.pool}']`).click());
      deletes.push({ ...c, budgetPools: JSON.parse(JSON.stringify(state.budgetPools)), toast: toastOf(), actions: actionsOf() });
    }

    const actives = [];
    for (const c of ACTIVES) {
      await load(c.base);
      const box = document.querySelector(`#budget-pool-list input[data-action='toggle-active'][data-id='${c.pool}']`);
      box.checked = c.on;
      noRender(() => box.dispatchEvent(new Event('change', { bubbles: true })));
      actives.push({ ...c, active: state.budgetPools.map((pl) => [pl.id, pl.active]) });
    }

    const copies = [];
    for (const c of COPIES) {
      await load(c.base, { pro: c.pro });
      clearToast();
      noRender(() => document.getElementById('btn-copy-pool-overrides').click());
      copies.push({ ...c, monthlyLimits: state.budgetPools.map((pl) => [pl.id, pl.monthlyLimits]), toast: toastOf(), paywall: paywall() });
    }

    const previews = [];
    const daily = document.getElementById('form-daily');
    for (const c of PREVIEWS) {
      await load(c.base);
      setDailyType('expense');
      daily.reset();
      await new Promise((r) => setTimeout(r, 10));
      const pick = daily.querySelector('select[data-budget-pool]');
      const amount = daily.querySelector('input[name=amount]');
      const category = daily.querySelector('input[name=category]');
      if (c.category != null) {
        category.value = c.category;
        category.dispatchEvent(new Event('input', { bubbles: true }));
      }
      if (c.pool != null) {
        pick.value = c.pool;
        pick.dispatchEvent(new Event('change', { bubbles: true }));
      }
      amount.value = c.amount;
      amount.dispatchEvent(new Event('input', { bubbles: true }));
      const line = daily.querySelector('[data-pool-preview]');
      previews.push({
        ...c,
        picked: pick.value,
        text: hidden(line) ? null : text(line),
        tone: line.classList.contains('pool-warn-red') ? 'red' : line.classList.contains('pool-warn-yellow') ? 'yellow' : null,
      });
    }
    return { views, saves, deletes, actives, copies, previews };
  }, { VAULTS, VIEWS, SAVES, DELETES, ACTIVES, COPIES, PREVIEWS });

  if (errors.length) throw new Error(`page errors: ${errors.join(' | ')}`);
  mkdirSync(out, { recursive: true });
  writeFileSync(path.join(out, 'pools.json'), JSON.stringify({ vaults: VAULTS, ...result }, null, 1) + '\n');
  console.log(`pools.json: ${result.views.length} views, ${result.saves.length} saves, ${result.deletes.length} deletes, ${result.actives.length} actives, ${result.copies.length} copies, ${result.previews.length} previews`);
  await b.close();
} finally {
  server.kill();
}
