// Runs the web app's own Zakat card (#zakat-card in app/index.html,
// app/script.js: zakatNisab, zakatBasis, zakatHaul, zakatSummary,
// renderZakat, the settings dialog and "Mark zakat paid") in headless
// Chromium and writes test/golden/entries/zakat.json:
//
//   views[]    per vault: the opt-in row or the card (pill, due, note, bar,
//              nisab line, breakdown, haul line, history) and the summary
//   enables    "Set it up": the dialog opened or not, the settings stored
//   edits      the settings dialog's fields changed one at a time
//   paid       "Mark zakat paid": the toast, history, haul and the entry
//   disable    "Stop tracking": the opt-in row, the settings kept
//
// test/zakat_test.dart requires the Dart port to show the same. Re-run after
// changing the zakat code:
//
//   node app_flutter/tool/web_zakat_golden.mjs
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
const PORT = 8738;

const hold = (id, name, account, balance) => ({
  id, name, account, kind: 'balance', balance, units: 0, unitPrice: 0, costBasis: 0,
  zakatable: account !== 'EPF', expectedReturn: 0, createdAt: Date.UTC(2025, 0, 1),
  flows: [{ date: '2025-01-01', amount: balance }], valuations: [{ date: '2025-01-01', value: balance }], dividends: [],
});
const goal = (id, name, current) => ({ id, name, target: 50000, current, createdAt: Date.UTC(2025, 0, 1) });
const sh = (x) => ({ zakatEnabled: true, nisabBasis: 'gold', ...x });

const inv = [hold('h-asb', 'ASB', 'ASB', 12000), hold('h-epf', 'KWSP', 'EPF', 85000)];
const VAULTS = {
  off: { shariah: { zakatEnabled: false }, savings: [goal('g1', 'Emergency fund', 10000)], investments: inv },
  noNisab: { shariah: sh({}), savings: [goal('g1', 'Emergency fund', 10000)], investments: inv },
  noSilver: { shariah: sh({ nisabBasis: 'silver' }), savings: [], investments: [] },
  noCustom: { shariah: sh({ nisabBasis: 'custom' }), savings: [], investments: [] },
  below: { shariah: sh({ goldPrice: 400 }), savings: [goal('g1', 'Emergency fund', 10000)], investments: inv },
  above: {
    shariah: sh({ goldPrice: 400, otherAssets: 5000, deductibles: 2000 }),
    savings: [goal('g1', 'Emergency fund', 20000), goal('g2', 'Umrah', 10000)], investments: inv,
  },
  haulRunning: {
    shariah: sh({ goldPrice: 400, otherAssets: 5000, haulStart: '2026-06-01' }),
    savings: [goal('g1', 'Emergency fund', 30000)], investments: inv,
  },
  haulOneDay: {
    shariah: sh({ goldPrice: 400, otherAssets: 5000, haulStart: '2025-12-22' }),
    savings: [goal('g1', 'Emergency fund', 30000)], investments: [],
  },
  haulDone: {
    shariah: sh({ goldPrice: 400, otherAssets: 5000, haulStart: '2025-11-01' }),
    savings: [goal('g1', 'Emergency fund', 30000)], investments: inv,
  },
  haulBelow: {
    shariah: sh({ goldPrice: 400, haulStart: '2026-06-01' }),
    savings: [goal('g1', 'Emergency fund', 1000)], investments: [],
  },
  silver: { shariah: sh({ nisabBasis: 'silver', silverPrice: 4.2 }), savings: [goal('g1', 'Emergency fund', 3000)], investments: [] },
  custom: { shariah: sh({ nisabBasis: 'custom', customNisab: 30000, otherAssets: 31000 }), savings: [], investments: [] },
  noSavings: {
    shariah: sh({ goldPrice: 400, includeSavings: false, otherAssets: 40000 }),
    savings: [goal('g1', 'Emergency fund', 20000)], investments: inv,
  },
  deductAll: {
    shariah: sh({ goldPrice: 400, otherAssets: 1000, deductibles: 50000 }),
    savings: [goal('g1', 'Emergency fund', 20000)], investments: [],
  },
  history: {
    shariah: sh({
      goldPrice: 400, otherAssets: 40000,
      history: [
        { id: 'z1', date: '2020-05-01', amount: 800 }, { id: 'z2', date: '2021-05-01', amount: 850 },
        { id: 'z3', date: '2022-05-01', amount: 900 }, { id: 'z4', date: '2023-05-01', amount: 950 },
        { id: 'z5', date: '2025-05-01', amount: 1000 }, { id: 'z6', date: '2024-05-01', amount: 975.5 },
      ],
    }),
    savings: [], investments: [],
  },
  exact: { shariah: sh({ goldPrice: 400, otherAssets: 34000 }), savings: [], investments: [] },
};

const ENABLES = [{ base: 'off' }, { base: 'off', keep: { goldPrice: 400 } }];
// Typed into the settings dialog, one field at a time (each fires "change").
const EDITS = [
  { base: 'noNisab', set: [['zakat-gold-price', '412.50'], ['zakat-haul-start', '2026-03-01'], ['zakat-other-assets', '15000'], ['zakat-deductibles', '1200']] },
  { base: 'below', set: [['zakat-gold-price', '-5'], ['zakat-gold-price', ''], ['zakat-gold-price', 'abc']] },
  { base: 'below', set: [['zakat-nisab-basis', 'silver'], ['zakat-silver-price', '4.10'], ['zakat-nisab-basis', 'custom'], ['zakat-custom-nisab', '25000']] },
  { base: 'above', set: [['zakat-include-savings', false], ['zakat-other-assets', ''], ['zakat-deductibles', '-100']] },
  { base: 'above', set: [['zakat-haul-start', '2027-03-01'], ['zakat-haul-start', '']] },
];
const PAID = [{ base: 'above' }, { base: 'haulRunning' }, { base: 'below' }, { base: 'noNisab' }];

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

  const result = await p.evaluate(async ({ VAULTS, ENABLES, EDITS, PAID }) => {
    document.querySelectorAll('dialog[open]').forEach((dl) => dl.close());
    const tick = () => new Promise((r) => setTimeout(r, 0));
    const text = (el) => (el ? el.textContent.replace(/\s+/g, ' ').trim() : null);
    const hidden = (el) => !el || el.hidden;
    const $ = (id) => document.getElementById(id);
    async function load(name, extra) {
      const { shariah, ...v } = JSON.parse(JSON.stringify(VAULTS[name]));
      state = coerceState({
        ...emptyState(), lastOpenedMonth: '2026-12', ...v,
        shariah: { ...emptyShariah(), ...shariah, ...(extra || {}) },
      });
      selectedMonth = '2026-12';
      renderAll();
      await tick();
    }
    const pairs = (id) => [...$(id).querySelectorAll('li')].map((li) => [...li.querySelectorAll('span')].map(text));
    const dialogNow = () => ({
      open: $('zakat-dialog').open,
      basis: $('zakat-nisab-basis').value,
      shown: ['zakat-gold-field', 'zakat-silver-field', 'zakat-custom-field'].filter((id) => !hidden($(id))),
      values: Object.fromEntries(['zakat-gold-price', 'zakat-silver-price', 'zakat-custom-nisab', 'zakat-haul-start', 'zakat-other-assets', 'zakat-deductibles']
        .map((id) => [id, $(id).value])),
      includeSavings: $('zakat-include-savings').checked,
    });
    const cardNow = () => {
      const pill = $('zakat-pill');
      return hidden($('zakat-card')) ? null : {
        pill: hidden(pill) ? null : text(pill),
        pillClass: hidden(pill) ? null : ['warn', 'due', 'below'].find((k) => pill.classList.contains(k)),
        due: text($('zakat-due')),
        note: text($('zakat-due-note')),
        bar: $('zakat-bar-fill').style.width,
        nisabLine: text($('zakat-nisab-line')),
        breakdown: pairs('zakat-breakdown'),
        haulLine: text($('zakat-haul-line')),
        history: pairs('zakat-history'),
      };
    };
    const shariahNow = () => JSON.parse(JSON.stringify(state.shariah));

    const views = {};
    for (const name of Object.keys(VAULTS)) {
      await load(name);
      views[name] = {
        optin: hidden($('zakat-optin')) ? null : text($('zakat-optin')),
        card: cardNow(),
        summary: JSON.parse(JSON.stringify({ ...zakatSummary(), haul: undefined })),
        haul: (() => { const h = zakatHaul(); return h ? { daysLeft: h.daysLeft, complete: h.complete } : null; })(),
      };
    }

    const enables = [];
    for (const c of ENABLES) {
      await load(c.base, c.keep);
      $('btn-zakat-enable').click();
      await tick();
      enables.push({ ...c, dialog: dialogNow(), shariah: shariahNow(), card: cardNow() });
      $('zakat-dialog').close();
    }

    const edits = [];
    for (const c of EDITS) {
      await load(c.base);
      $('btn-zakat-edit').click();
      const first = dialogNow();
      const steps = [];
      for (const [id, val] of c.set) {
        const el = $(id);
        if (el.type === 'checkbox') el.checked = val; else el.value = val;
        el.dispatchEvent(new Event('change', { bubbles: true }));
        await tick();
        steps.push({ shariah: shariahNow(), dialog: dialogNow() });
      }
      $('zakat-dialog').close();
      edits.push({ ...c, first, steps, card: cardNow() });
    }

    const toastEl = () => $('toast');
    const clearToast = () => { const t = toastEl(); if (t) t._toast = null; };
    const toastOf = () => { const t = toastEl(); return t && t._toast ? t._toast.message : null; };
    const paid = [];
    for (const c of PAID) {
      await load(c.base);
      clearToast();
      const before = state.dailyExpenses.length;
      $('btn-zakat-paid').click();
      await tick();
      paid.push({
        ...c,
        toast: toastOf(),
        shariah: shariahNow(),
        entries: JSON.parse(JSON.stringify(state.dailyExpenses.slice(before))),
        card: cardNow(),
      });
    }

    await load('above');
    $('btn-zakat-disable').click();
    await tick();
    const disable = { optin: hidden($('zakat-optin')) ? null : text($('zakat-optin')), card: cardNow(), shariah: shariahNow() };

    return { views, enables, edits, paid, disable };
  }, { VAULTS, ENABLES, EDITS, PAID });

  if (errors.length) throw new Error(`page errors: ${errors.join(' | ')}`);
  mkdirSync(out, { recursive: true });
  writeFileSync(path.join(out, 'zakat.json'), JSON.stringify({ vaults: VAULTS, ...result }, null, 1) + '\n');
  console.log(`zakat.json: ${Object.keys(result.views).length} views, ${result.enables.length} enables, ${result.edits.length} edits, ${result.paid.length} paid`);
  await b.close();
} finally {
  server.kill();
}
