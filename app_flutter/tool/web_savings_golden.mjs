// Runs the web app's own Savings goals (#tab-savings in app/index.html:
// renderSavings, renderSavingCard, the #form-saving submit, the goal half of
// the edit dialog, save-delete, checkGoalsReached and the "savings" free
// count / paywall in app/script.js and app/pro.js) in headless Chromium and
// writes test/golden/entries/savings.json:
//
//   views{}  per vault: the goal cards (name, percent, bar width, "of" and
//            "to go" lines), the empty state, the free count, the totals
//   adds     the Add goal form filled in and submitted: what the browser's
//            own checks refuse, what the submit quietly ignores, the free
//            limit, what changed in the vault and the toast
//   edits    the edit dialog: what it shows, what changed, whether it stayed
//            open
//   deletes  Delete with its toast and Undo
//   reached  the toast when a goal reaches its target
//
// test/goals_test.dart requires the Dart port to show the same. Re-run after
// changing the Savings code in the web app:
//
//   node app_flutter/tool/web_savings_golden.mjs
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
const PORT = 8735;

const goal = (id, name, target, current) => ({ id, createdAt: 1790000000000, name, target, current });

const VIEWS = {
  goals: [
    goal('g-ef', 'Emergency fund', 10000, 2500),
    goal('g-umrah', 'Umrah', 15000, 15000),
    goal('g-phone', 'Phone', 3000, 2990),
    goal('g-over', 'Laptop', 1000, 1200),
    goal('g-cents', 'Gift', 333.33, 111.11),
  ],
  odd: [
    goal('g-neg', 'Holiday', 2000, -50),
    goal('g-zero', 'Someday', 0, 300),
    goal('g-tiny', 'Coins', 100, 0.4),
  ],
  five: [1, 2, 3, 4, 5].map((i) => goal(`g-${i}`, `Goal ${i}`, 1000 * i, 100 * i)),
  six: [1, 2, 3, 4, 5, 6].map((i) => goal(`g-${i}`, `Goal ${i}`, 1000 * i, 100 * i)),
  empty: [],
};

const ADDS = [
  { id: 'ok', base: 'goals', f: { name: 'New car', target: '45000', current: '5000' } },
  { id: 'no-current', base: 'empty', f: { name: 'Umrah', target: '15000' } },
  { id: 'cents', base: 'empty', f: { name: '  Gift  ', target: '99.90', current: '0.5' } },
  { id: 'target-zero', base: 'goals', f: { name: 'Nothing', target: '0', current: '10' } },
  { id: 'target-blank', base: 'goals', f: { name: 'Blank', current: '10' } },
  { id: 'name-spaces', base: 'goals', f: { name: '   ', target: '100' } },
  { id: 'huge', base: 'goals', f: { name: 'Mansion', target: '200000000' } },
  { id: 'negative', base: 'goals', f: { name: 'Owed', target: '100', current: '-5' } },
  { id: 'over-target', base: 'empty', f: { name: 'Done already', target: '500', current: '800' } },
  { id: 'at-limit', base: 'five', f: { name: 'Sixth', target: '600' } },
];

const EDITS = [
  { id: 'rename', base: 'goals', goal: 'g-ef', f: { name: 'Rainy day' } },
  { id: 'target', base: 'goals', goal: 'g-ef', f: { target: '12000', current: '3000' } },
  { id: 'target-zero', base: 'goals', goal: 'g-ef', f: { target: '0' } },
  { id: 'target-blank', base: 'goals', goal: 'g-ef', f: { target: '' } },
  { id: 'current-blank', base: 'goals', goal: 'g-ef', f: { current: '' } },
  { id: 'current-negative', base: 'goals', goal: 'g-ef', f: { current: '-10' } },
  { id: 'name-blank', base: 'goals', goal: 'g-ef', f: { name: '' } },
  { id: 'huge', base: 'goals', goal: 'g-ef', f: { target: '200000000' } },
  { id: 'reach', base: 'goals', goal: 'g-phone', f: { current: '3000' } },
  { id: 'odd', base: 'odd', goal: 'g-neg', f: { name: 'Holiday' } },
];

const DELETES = [{ base: 'goals', goal: 'g-umrah' }, { base: 'odd', goal: 'g-zero' }];

// Goals reach their target: `set` is the new current per goal.
const REACHED = [
  { base: 'goals', set: { 'g-phone': 3000 } },
  { base: 'goals', set: { 'g-ef': 10000, 'g-phone': 3100 } },
  { base: 'goals', set: { 'g-umrah': 16000 } },
  { base: 'odd', set: { 'g-zero': 500 } },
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

  const result = await p.evaluate(async ({ VIEWS, ADDS, EDITS, DELETES, REACHED }) => {
    document.querySelectorAll('dialog[open]').forEach((d) => d.close());
    const tick = () => new Promise((r) => setTimeout(r, 0));
    const text = (el) => (el ? el.textContent.replace(/\s+/g, ' ').trim() : null);
    const hidden = (el) => !el || el.hidden;
    async function load(savings) {
      state = coerceState({ ...emptyState(), lastOpenedMonth: '2026-12', savings: JSON.parse(JSON.stringify(savings)) });
      renderAll();
      await tick();
    }
    const cardsNow = () => [...document.querySelectorAll('#savings-list .saving-card')].map((c) => ({
      id: c.dataset.id,
      name: text(c.querySelector('.saving-name')),
      pct: text(c.querySelector('.saving-pct')),
      width: c.querySelector('.progress-fill').style.width,
      meta: [...c.querySelectorAll('.saving-meta > span')].map((s) => text(s)),
      deposit: c.querySelector('[data-save-input]').getAttribute('aria-label'),
      more: c.querySelector('.row-more').getAttribute('aria-label'),
    }));
    const emptyNow = () => {
      const e = document.querySelector('#savings-list .empty-state, #savings-list .empty');
      if (!e) return null;
      return {
        title: text(e.querySelector('.empty-title, strong, h3')),
        body: text(e.querySelector('.empty-body, p')),
        action: text(e.querySelector('button')),
      };
    };
    const freeCount = () => {
      const el = document.querySelector('#tab-savings [data-free-count=savings]');
      return hidden(el) ? null : text(el);
    };

    const views = {};
    for (const [name, v] of Object.entries(VIEWS)) {
      await load(v);
      views[name] = {
        state: JSON.parse(JSON.stringify(state.savings)),
        cards: cardsNow(),
        empty: emptyNow(),
        emptyText: state.savings.length ? null : text(document.getElementById('savings-list')),
        freeCount: freeCount(),
        totals: savingsTotals(),
      };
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
    const invalidOf = (form) => [...form.querySelectorAll('input, select')].filter((el) => !el.disabled && !el.checkValidity()).map((el) => el.name);

    const form = {
      labels: [...document.querySelectorAll('#form-saving label.field > span:first-child')].map((el) => text(el)),
      placeholder: document.querySelector('#form-saving [name=name]').placeholder,
      submit: text(document.querySelector('#form-saving button[type=submit]')),
    };

    const adds = [];
    const sf = document.getElementById('form-saving');
    for (const c of ADDS) {
      await load(VIEWS[c.base]);
      sf.reset();
      clearToast();
      const from = JSON.stringify(state.savings);
      for (const [k, v] of Object.entries(c.f)) sf.querySelector(`[name="${k}"]`).value = v;
      const valid = sf.checkValidity();
      const invalid = invalidOf(sf);
      noRender(() => sf.requestSubmit());
      adds.push({ ...c, valid, invalid, savings: JSON.stringify(state.savings) === from ? null : JSON.parse(JSON.stringify(state.savings)), toast: toastOf(), paywall: paywall() });
    }

    const edits = [];
    const ef = document.getElementById('edit-form');
    for (const c of EDITS) {
      await load(VIEWS[c.base]);
      clearToast();
      openEditDialog('saving', c.goal);
      const shown = {
        title: text(document.getElementById('edit-title')),
        fields: Object.fromEntries([...ef.querySelectorAll('#edit-fields input')].map((el) => [el.name, el.value])),
        labels: [...ef.querySelectorAll('#edit-fields label.field > span:first-child')].map((el) => text(el)),
      };
      for (const [k, v] of Object.entries(c.f)) ef.querySelector(`[name="${k}"]`).value = v;
      const before = JSON.stringify(state.savings);
      const valid = ef.checkValidity();
      const invalid = invalidOf(ef);
      noRender(() => ef.requestSubmit());
      edits.push({ ...c, shown, valid, invalid, savings: JSON.stringify(state.savings) === before ? null : JSON.parse(JSON.stringify(state.savings)), toast: toastOf(), open: document.getElementById('edit-dialog').open });
      if (document.getElementById('edit-dialog').open) document.getElementById('edit-dialog').close();
    }

    const deletes = [];
    for (const c of DELETES) {
      await load(VIEWS[c.base]);
      clearToast();
      const btn = document.querySelector(`#savings-list button[data-action='save-delete'][data-id='${c.goal}']`);
      noRender(() => btn.click());
      deletes.push({ ...c, savings: JSON.parse(JSON.stringify(state.savings)), toast: toastOf(), actions: actionsOf() });
    }

    // checkGoalsReached needs the vault's key in place, and its toast comes
    // 400ms later.
    const reached = [];
    for (const c of REACHED) {
      await load(VIEWS[c.base]);
      checkGoalsReached();
      clearToast();
      for (const [id, cur] of Object.entries(c.set)) state.savings.find((g) => g.id === id).current = cur;
      checkGoalsReached();
      await new Promise((r) => setTimeout(r, 450));
      reached.push({ ...c, toast: toastOf() });
    }
    return { views, form, adds, edits, deletes, reached };
  }, { VIEWS, ADDS, EDITS, DELETES, REACHED });

  if (errors.length) throw new Error(`page errors: ${errors.join(' | ')}`);
  mkdirSync(out, { recursive: true });
  writeFileSync(path.join(out, 'savings.json'), JSON.stringify(result, null, 1) + '\n');
  console.log(`savings.json: ${Object.keys(result.views).length} vaults, ${result.adds.length} adds, ${result.edits.length} edits, ${result.deletes.length} deletes, ${result.reached.length} reached`);
  await b.close();
} finally {
  server.kill();
}
