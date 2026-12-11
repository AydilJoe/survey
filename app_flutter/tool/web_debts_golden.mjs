// Runs the web app's own Debts tab (#tab-debts in app/index.html, renderDebts,
// the debt half of renderStats and renderWindfallSimulator in app/script.js)
// in headless Chromium and writes test/golden/entries/debts.json:
//
//   views{}   per vault: the vault as rendered, the list rows (name, the
//             duplicate-name number, balance, badge, due words, meta line,
//             progress, ibra' line), the summary card, the words the
//             portfolio's terms put on the labels, and per strategy the
//             payoff card (months, interest, stall warning, where extra goes,
//             the comparison with Avalanche, the order with its dates)
//   windfall  per vault and lump sum: the "what if" rows
//   adds      the Add debt form filled in and submitted (kind pills, brand
//             pick, APR preset, the Islamic preview, what the browser's own
//             checks refuse, the free limit), with what changed in the vault
//   edits     the edit dialog per debt kind: what it shows, what changed
//   deletes   Delete with its toast and Undo
//   paidOff   the "paid off" sheet's words
//   bulk      "Pay this month's minimums": the rows, the total, and what
//             Confirm payments booked
//   form      the APR presets and the Islamic contracts with their notes
//
// test/debts_test.dart requires the Dart port to show the same. Re-run after
// changing the Debts code in the web app:
//
//   node app_flutter/tool/web_debts_golden.mjs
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
const PORT = 8734;

const card = (id, name, balance, apr, min, dueDay, extra) =>
  ({ id, name, balance, apr, minPayment: min, dueDay, kind: 'standard', ...(extra || {}) });
const islamic = (id, name, contract, principal, totalProfit, tenureMonths, balance, dueDay, extra) => ({
  id, name, kind: 'islamic', contract, principal, totalProfit, tenureMonths, balance, dueDay,
  minPayment: +((principal + totalProfit) / tenureMonths).toFixed(2), apr: 0, ...(extra || {}),
});
const plan = (id, name, balance, installment, monthsLeft, extra) =>
  ({ id, name, kind: 'installment', balance, installment, minPayment: installment, monthsLeft, apr: 0, ...(extra || {}) });

// Each vault is only debts (and what the tab reads beside them).
const VIEWS = {
  cards: {
    extraMonthly: 300,
    debts: [
      card('d-mbb1', 'Maybank', 4200, 18, 150, 12),
      card('d-ptptn', 'PTPTN', 9800, 1, 200, 28),
      card('d-mbb2', 'maybank ', 1800, 15, 90, 10),
      card('d-cimb', 'CIMB card', 650, 17, 60, 1),
    ],
  },
  islamic: {
    extraMonthly: 500,
    debts: [
      islamic('d-pf', 'Personal financing', 'tawarruq', 20000, 4000, 60, 12000, 10),
      islamic('d-car', 'Car', 'aitab', 60000, 15000, 108, 40000, 5),
      card('d-visa', 'Visa', 3000, 18, 150, 25),
    ],
  },
  plans: {
    extraMonthly: 0,
    debts: [
      plan('d-atome', 'Atome', 297, 99, 3, { termMonths: 6, brand: 'atome', dueDay: 11 }),
      plan('d-shopee', 'SPayLater', 400, 100, 4, { dueDay: 15 }),
      plan('d-half', 'Phone plan', 500, 0, -1),
      islamic('d-new', 'Home financing', 'musharakah', 0, 0, 0, 300000, null),
    ],
  },
  stall: {
    extraMonthly: 0,
    debts: [
      card('d-big', 'Old card', 20000, 24, 100, 3),
      card('d-small', 'Store card', 800, 12, 40, 20),
    ],
  },
  lockin: {
    extraMonthly: 200,
    debts: [
      card('d-loan', 'Personal loan', 15000, 8, 450, 7, { extraEffect: 'full_settlement_only', lockInPenaltyPct: 3 }),
      card('d-card', 'Card', 2500, 18, 100, 18),
      card('d-free', 'Zero-rate plan', 1200, 0, 100, 22),
    ],
  },
  single: {
    extraMonthly: 100,
    debts: [card('d-one', 'Only card', 5000, 16, 200, 14)],
  },
  noSavings: {
    extraMonthly: 50,
    debts: [plan('d-p1', 'Laptop plan', 1200, 200, 6, { termMonths: 12 }), plan('d-p2', 'Sofa plan', 600, 150, 4)],
  },
  big: {
    extraMonthly: 0,
    debts: [card('d-home', 'Home loan', 1250000, 4.2, 6500, 1), card('d-tiny', 'Tiny', 0.5, 10, 0.5, 30)],
  },
  empty: { extraMonthly: 0, debts: [] },
};
const STRATEGIES = ['avalanche', 'snowball', 'cfi', 'hybrid'];
const WINDFALL = [
  ['cards', 1000], ['cards', 8000], ['islamic', 5000], ['islamic', 45000],
  ['lockin', 2000], ['lockin', 16000], ['noSavings', 600], ['stall', 3000],
  ['single', 0], ['single', 6000], ['empty', 500],
];

// Add debt form. `base` is the vault it starts from; `f` the fields as typed.
const ADDS = [
  { id: 'card', base: 'single', kind: 'standard', f: { name: 'Maybank Visa', balance: '4200', apr: '18', minPayment: '150', dueDay: '12' } },
  { id: 'card-rule', base: 'single', kind: 'standard', f: { name: 'Car loan', balance: '38000', apr: '3.5', minPayment: '900', extraEffect: 'full_settlement_only', lockInPenaltyPct: '2.5' } },
  { id: 'card-penalty-over', base: 'single', kind: 'standard', f: { name: 'Home loan', balance: '300000', apr: '4.3', minPayment: '1500', lockInPenaltyPct: '25' } },
  { id: 'card-blank', base: 'single', kind: 'standard', f: { name: 'Store card' } },
  { id: 'card-spaces', base: 'single', kind: 'standard', f: { name: '   ', balance: '100', apr: '10', minPayment: '10' } },
  { id: 'card-day0', base: 'single', kind: 'standard', f: { name: 'Card', balance: '1000', apr: '15', minPayment: '50', dueDay: '0' } },
  { id: 'card-huge', base: 'single', kind: 'standard', f: { name: 'Card', balance: '200000000', apr: '15', minPayment: '50' } },
  { id: 'card-preset', base: 'single', kind: 'standard', preset: '3.5', f: { name: 'Myvi', balance: '30000', minPayment: '600' } },
  { id: 'card-preset-card', base: 'single', kind: 'standard', preset: '17', f: { name: 'Visa', balance: '3000', minPayment: '150' } },
  { id: 'plan', base: 'single', kind: 'installment', f: { name: 'Atome — phone', installment: '99', monthsLeft: '3', termMonths: '6', dueDay: '11' } },
  { id: 'plan-picked', base: 'single', kind: 'installment', brand: 'spaylater', f: { name: 'Shopee sofa', installment: '150', monthsLeft: '4' } },
  { id: 'plan-term-short', base: 'single', kind: 'installment', f: { name: 'Sofa', installment: '150', monthsLeft: '5', termMonths: '2' } },
  { id: 'plan-no-months', base: 'single', kind: 'installment', f: { name: 'Laptop', installment: '200' } },
  { id: 'plan-gated', base: 'noSavings', kind: 'installment', f: {} },
  { id: 'islamic', base: 'single', kind: 'islamic', f: { name: 'Personal financing', contract: 'tawarruq', principal: '20000', totalProfit: '4000', tenureMonths: '60', monthsPaid: '24', dueDay: '10' } },
  { id: 'islamic-new', base: 'single', kind: 'islamic', f: { name: 'Car', contract: 'aitab', principal: '60000', totalProfit: '15000', tenureMonths: '108' } },
  { id: 'islamic-no-principal', base: 'single', kind: 'islamic', f: { name: 'Home', contract: 'musharakah', tenureMonths: '360' } },
  { id: 'islamic-at-limit', base: 'lockin', kind: 'islamic', f: { name: 'Home financing', contract: 'musharakah', principal: '400000', totalProfit: '350000', tenureMonths: '420', monthsPaid: '36' } },
  { id: 'over-limit', base: 'lockin', kind: 'standard', f: { name: 'Fourth card', balance: '500', apr: '15', minPayment: '50' } },
];
// Edit dialog: `debt` in vault `base`, fields changed as `f`.
const EDITS = [
  { id: 'card', base: 'cards', debt: 'd-cimb', f: { balance: '500', apr: '15', minPayment: '50', dueDay: '5' } },
  { id: 'card-rule', base: 'lockin', debt: 'd-loan', f: { extraEffect: '', lockInPenaltyPct: '' } },
  { id: 'card-rule-set', base: 'lockin', debt: 'd-card', f: { extraEffect: 'no_savings', lockInPenaltyPct: '1.25' } },
  { id: 'card-name-blank', base: 'cards', debt: 'd-cimb', f: { name: '' } },
  { id: 'card-huge', base: 'cards', debt: 'd-cimb', f: { balance: '200000000' } },
  { id: 'card-zero', base: 'single', debt: 'd-one', f: { balance: '0' } },
  { id: 'plan', base: 'plans', debt: 'd-atome', f: { monthsLeft: '2', termMonths: '' } },
  { id: 'plan-rename', base: 'plans', debt: 'd-shopee', f: { name: 'Atome sofa' } },
  { id: 'plan-finish', base: 'plans', debt: 'd-half', f: { installment: '100', monthsLeft: '5' } },
  { id: 'plan-done', base: 'noSavings', debt: 'd-p2', f: { monthsLeft: '0' } },
  { id: 'islamic', base: 'islamic', debt: 'd-pf', f: { monthsPaid: '30' } },
  { id: 'islamic-finish', base: 'plans', debt: 'd-new', f: { principal: '400000', totalProfit: '350000', tenureMonths: '420', monthsPaid: '24', dueDay: '1' } },
  { id: 'islamic-contract', base: 'islamic', debt: 'd-car', f: { contract: 'ijarah' } },
];
const DELETES = [{ base: 'cards', debt: 'd-ptptn' }, { base: 'plans', debt: 'd-atome' }];
// The paid-off sheet: these debts reach zero in that vault (`paid` adds a
// logged payment first).
const PAID_OFF = [
  { base: 'cards', cleared: ['d-cimb'], paid: 650 },
  { base: 'single', cleared: ['d-one'] },
  { base: 'lockin', cleared: ['d-card', 'd-free'], paid: 300 },
  { base: 'noSavings', cleared: ['d-p1', 'd-p2'] },
];

// "Pay this month's minimums": `payments` logged first, then rows changed
// (`uncheck`, `amount`) before Confirm.
const BULK = [
  { id: 'cards', base: 'cards', payments: [['d-cimb', 60], ['d-ptptn', 50]] },
  { id: 'plans', base: 'plans' },
  { id: 'over', base: 'single', amount: { 'd-one': '9000' } },
  { id: 'none', base: 'cards', uncheck: ['d-mbb1', 'd-ptptn', 'd-mbb2', 'd-cimb'] },
  { id: 'empty', base: 'empty' },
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

  const result = await p.evaluate(async ({ VIEWS, STRATEGIES, WINDFALL, ADDS, EDITS, DELETES, PAID_OFF, BULK }) => {
    document.querySelectorAll('dialog[open]').forEach((d) => d.close());
    const tick = () => new Promise((r) => setTimeout(r, 0));
    const text = (el) => (el ? el.textContent.replace(/\s+/g, ' ').trim() : null);
    const hidden = (el) => !el || el.hidden;
    // The tab as rendered, with the milestone and paid-off sheets kept quiet.
    async function load(v, strategy) {
      state = coerceState({ ...emptyState(), lastOpenedMonth: '2026-12', debts: v.debts, extraMonthly: v.extraMonthly, payoffStrategy: strategy });
      checkDebtsPaidOff = () => {};
      renderAll();
      await tick();
    }
    const rowsNow = () => [...document.querySelectorAll('#list-debt > li[data-id]')].map((li) => {
      const meta = li.querySelector(':scope > .meta');
      const badge = li.querySelector('.installment-badge');
      const due = li.querySelector('.debt-due');
      const prog = li.querySelector('.inst-progress');
      const ibra = li.querySelector('.ibra-row');
      const metaRow = li.querySelector('.meta-row:not(.ibra-row)');
      const setup = metaRow && metaRow.querySelector('.needs-setup-note');
      return {
        id: li.dataset.id,
        name: text(li.querySelector('.name')),
        dup: text(li.querySelector('.dup-suffix')),
        balance: text(meta),
        long: meta.classList.contains('is-long'),
        balanceTitle: meta.getAttribute('title'),
        badge: badge ? { text: text(badge), setup: badge.classList.contains('needs-setup'), islamic: badge.classList.contains('islamic-badge') } : null,
        due: due ? { text: text(due), cls: [...due.classList].filter((c) => c !== 'debt-due').join(' ') } : null,
        setup: setup ? text(setup) : null,
        meta: setup || !metaRow ? null : [...metaRow.children].map((s) => text(s)),
        progress: prog ? { title: prog.getAttribute('title'), width: prog.querySelector('i').style.width } : null,
        ibra: ibra ? [...ibra.children].map((s) => text(s)) : null,
        pay: li.querySelector('.quick-pay').getAttribute('aria-label'),
        more: li.querySelector('.row-more').getAttribute('aria-label'),
      };
    });
    const summaryNow = () => ({
      total: text(document.getElementById('stat-debt-total')),
      apr: text(document.getElementById('stat-debt-apr')),
      banner: text(document.getElementById('stat-debt-banner')),
      bannerSub: hidden(document.getElementById('stat-debt-banner-sub')) ? null : text(document.getElementById('stat-debt-banner-sub')),
      cardHidden: hidden(document.getElementById('debt-card')),
      payoffHidden: hidden(document.getElementById('payoff-card')),
      empty: [...document.querySelectorAll('#list-debt > li:not([data-id])')].map((li) => text(li)),
      terms: [...document.querySelectorAll('#tab-debts [data-term]')].map((el) => [el.dataset.term, text(el)]),
      freeCount: hidden(document.querySelector('[data-free-count=debts]')) ? null : text(document.querySelector('[data-free-count=debts]')),
    });
    const payoffNow = () => {
      const months = document.getElementById('stat-months');
      const target = document.getElementById('payoff-target');
      const compare = document.getElementById('payoff-compare');
      const stall = document.getElementById('stall-warning');
      return {
        months: text(months),
        monthsTitle: months.title || null,
        interest: text(document.getElementById('stat-interest')),
        stall: hidden(stall) ? null : text(stall),
        target: hidden(target) ? null : { text: text(target), bold: text(target.querySelector('strong')) },
        compare: hidden(compare) ? null : text(compare),
        order: [...document.querySelectorAll('#payoff-order > li')].map((li) => ({
          name: text(li.querySelector('.debt-name')),
          detail: text(li.querySelector('.debt-detail')),
          eta: text(li.querySelector('.payoff-eta')),
          empty: li.classList.contains('empty') ? text(li) : null,
        })),
      };
    };

    const views = {};
    for (const [name, v] of Object.entries(VIEWS)) {
      await load(v, 'avalanche');
      const view = { state: JSON.parse(JSON.stringify(state)), rows: rowsNow(), summary: summaryNow(), payoff: {} };
      for (const s of STRATEGIES) {
        await load(v, s);
        view.payoff[s] = payoffNow();
      }
      views[name] = view;
    }

    const windfall = [];
    for (const [name, lump] of WINDFALL) {
      await load(VIEWS[name], 'avalanche');
      const input = document.getElementById('windfall-amount');
      input.value = String(lump);
      renderWindfallSimulator();
      const outEl = document.getElementById('windfall-results');
      windfall.push({
        view: name,
        lump,
        hidden: hidden(outEl),
        hint: text(outEl.querySelector('p.hint')),
        rows: [...outEl.querySelectorAll('.windfall-row')].map((li) => ({
          name: text(li.querySelector('strong')),
          best: !!li.querySelector('.windfall-best-badge'),
          muted: li.classList.contains('is-muted'),
          detail: text(li.querySelector('.windfall-row-detail')),
        })),
      });
      input.value = '';
    }
    // ---- the forms
    const toastEl = () => document.getElementById('toast');
    const clearToast = () => { const t = toastEl(); if (t) t._toast = null; };
    const toastOf = () => { const t = toastEl(); return t && t._toast ? t._toast.message : null; };
    const actionsOf = () => { const t = toastEl(); return t && t._toast ? t._toast.actions.map((a) => a.label) : []; };
    const noRender = (fn) => { const real = renderAll; renderAll = () => {}; try { fn(); } finally { renderAll = real; } };
    const changedFrom = (wasJson) => {
      const was = JSON.parse(wasJson);
      const changed = {};
      for (const [k, v] of Object.entries(state)) {
        if (JSON.stringify(v) !== JSON.stringify(was[k])) changed[k] = JSON.parse(JSON.stringify(v));
      }
      return changed;
    };
    const paywall = () => {
      const d = document.getElementById('paywall-dialog');
      const open = !!(d && d.open);
      const reason = open ? text(document.getElementById('paywall-reason')) : null;
      if (open) d.close();
      return open ? reason : null;
    };
    const invalidOf = (form) => [...form.querySelectorAll('input, select')].filter((el) => !el.disabled && !el.checkValidity()).map((el) => el.name);
    const sel = document.getElementById('debt-apr-preset');
    const form = {
      aprPresets: [...sel.querySelectorAll('optgroup')].map((g) => ({
        group: g.label,
        options: [...g.querySelectorAll('option')].map((o) => ({ value: o.value, label: text(o), effect: o.dataset.extraEffect || null })),
      })),
      aprPrompt: text(sel.querySelector('option[value=""]')),
      contracts: ISLAMIC_CONTRACTS.map((c) => ({ ...c })),
      extraEffects: [...document.querySelectorAll('#debt-extra-effect option')].map((o) => [o.value, text(o)]),
    };

    const adds = [];
    const df = document.getElementById('form-debt');
    for (const c of ADDS) {
      await load(VIEWS[c.base], 'avalanche');
      df.reset();
      setDebtKind('standard');
      clearToast();
      const from = JSON.stringify(state);
      df.querySelector(`.debt-type-pills .pill[data-debt-kind="${c.kind}"]`).click();
      const kindNow = document.getElementById('debt-kind').value;
      const gated = paywall();
      const set = (name, v) => {
        const el = df.querySelector(`[name="${name}"]`);
        el.value = v;
        el.dispatchEvent(new Event('input', { bubbles: true }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
      };
      for (const [k, v] of Object.entries(c.f)) set(k, v);
      if (c.brand) document.getElementById('debt-brand').value = c.brand;
      if (c.preset) {
        sel.value = c.preset;
        sel.dispatchEvent(new Event('change', { bubbles: true }));
      }
      const shown = {
        kind: kindNow,
        apr: df.querySelector('[name=apr]').value,
        extraEffect: df.querySelector('[name=extraEffect]').value,
        preview: text(document.getElementById('islamic-preview')) || null,
        contractNote: kindNow === 'islamic' ? text(document.getElementById('debt-contract-note')) : null,
        swatch: text(document.getElementById('debt-brand-swatch')) || null,
      };
      const valid = df.checkValidity();
      const invalid = invalidOf(df);
      noRender(() => df.requestSubmit());
      adds.push({ ...c, shown, gatedOnPill: gated, valid, invalid, changed: changedFrom(from), toast: toastOf(), paywall: paywall() });
      document.querySelectorAll('dialog[open]').forEach((d) => d.close());
    }

    const edits = [];
    const ef = document.getElementById('edit-form');
    for (const c of EDITS) {
      await load(VIEWS[c.base], 'avalanche');
      clearToast();
      openEditDialog('debt', c.debt);
      const shown = {
        title: text(document.getElementById('edit-title')),
        fields: Object.fromEntries([...ef.querySelectorAll('#edit-fields input, #edit-fields select')].map((el) => [el.name, el.value])),
        labels: [...ef.querySelectorAll('#edit-fields label.field > span:first-child')].map((el) => text(el)),
        hints: [...ef.querySelectorAll('#edit-fields p.hint')].map((el) => text(el)),
      };
      for (const [k, v] of Object.entries(c.f)) {
        const el = ef.querySelector(`[name="${k}"]`);
        el.value = v;
        el.dispatchEvent(new Event('input', { bubbles: true }));
      }
      const before = JSON.stringify(state);
      const valid = ef.checkValidity();
      const invalid = invalidOf(ef);
      noRender(() => ef.requestSubmit());
      edits.push({ ...c, shown, valid, invalid, changed: changedFrom(before), toast: toastOf(), open: document.getElementById('edit-dialog').open });
      if (document.getElementById('edit-dialog').open) document.getElementById('edit-dialog').close();
    }

    const deletes = [];
    for (const c of DELETES) {
      await load(VIEWS[c.base], 'avalanche');
      clearToast();
      const from = JSON.stringify(state);
      const btn = document.querySelector(`#list-debt button[data-action='delete-debt'][data-id='${c.debt}']`);
      noRender(() => btn.click());
      deletes.push({ ...c, changed: changedFrom(from), toast: toastOf(), actions: actionsOf() });
    }

    const paidOff = [];
    for (const c of PAID_OFF) {
      await load(VIEWS[c.base], 'avalanche');
      const cleared = state.debts.filter((d) => c.cleared.includes(d.id));
      if (c.paid) {
        state.dailyExpenses.push({ id: 'pay-1', kind: 'debt', debtId: c.cleared[0], amount: c.paid, date: '2026-12-09', note: '' });
      }
      cleared.forEach((d) => { d.balance = 0; });
      showDebtPaidOff(cleared);
      paidOff.push({
        ...c,
        title: text(document.getElementById('debt-paid-title')),
        sub: text(document.getElementById('debt-paid-sub')),
        stats: [...document.querySelectorAll('#debt-paid-stats li')].map((li) => text(li)),
        done: text(document.getElementById('debt-paid-done')),
      });
      document.getElementById('debt-paid-dialog').close();
    }

    const bulk = [];
    for (const c of BULK) {
      await load(VIEWS[c.base], 'avalanche');
      for (const [debtId, amount] of c.payments || []) {
        state.dailyExpenses.push({ id: `p-${debtId}`, kind: 'debt', debtId, amount, date: '2026-12-02', note: '' });
      }
      renderAll();
      await tick();
      clearToast();
      openBulkDebtPayDialog();
      const rowEls = () => [...document.querySelectorAll('#bulk-debt-rows .bulk-debt-row')];
      for (const row of rowEls()) {
        const id = row.dataset.debtId;
        if ((c.uncheck || []).includes(id)) {
          const cb = row.querySelector("input[name='row-checked']");
          cb.checked = false;
          cb.dispatchEvent(new Event('change', { bubbles: true }));
        }
        if (c.amount && c.amount[id] != null) {
          const a = row.querySelector('[data-row-amount]');
          a.value = c.amount[id];
          a.dispatchEvent(new Event('input', { bubbles: true }));
        }
      }
      const shown = {
        date: document.getElementById('bulk-debt-default-date').value,
        empty: text(document.querySelector('#bulk-debt-rows .empty-state')) || null,
        rows: rowEls().map((row) => ({
          id: row.dataset.debtId,
          name: text(row.querySelector('div > div')),
          label: text(row.querySelector('.row-meta')),
          checked: row.querySelector("input[name='row-checked']").checked,
          disabled: row.querySelector("input[name='row-checked']").disabled,
          amount: row.querySelector('[data-row-amount]').value,
          aria: row.querySelector('[data-row-amount]').getAttribute('aria-label'),
        })),
        total: text(document.getElementById('bulk-debt-total')),
      };
      const from = JSON.stringify(state);
      noRender(() => document.getElementById('btn-bulk-debt-confirm').click());
      const notice = document.getElementById('toast');
      bulk.push({ ...c, shown, changed: changedFrom(from), toast: toastOf(), notify: notice && notice._toast ? notice._toast.message : null });
      document.querySelectorAll('dialog[open]').forEach((d) => d.close());
    }

    return { views, windfall, form, adds, edits, deletes, paidOff, bulk };
  }, { VIEWS, STRATEGIES, WINDFALL, ADDS, EDITS, DELETES, PAID_OFF, BULK });

  if (errors.length) throw new Error(`page errors:\n${errors.join('\n')}`);
  mkdirSync(out, { recursive: true });
  writeFileSync(path.join(out, 'debts.json'), `${JSON.stringify(result, null, 1)}\n`);
  const n = Object.keys(result.views).length;
  console.log(`debts.json: ${n} vaults × ${STRATEGIES.length} strategies, ${result.windfall.length} windfall cases, ` +
    `${result.adds.length} adds, ${result.edits.length} edits, ${result.deletes.length} deletes, ${result.paidOff.length} paid-off sheets, ${result.bulk.length} bulk pays`);
  await b.close();
} finally {
  server.kill();
}
