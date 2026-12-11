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

  const result = await p.evaluate(async ({ VIEWS, STRATEGIES, WINDFALL }) => {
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
    return { views, windfall };
  }, { VIEWS, STRATEGIES, WINDFALL });

  if (errors.length) throw new Error(`page errors:\n${errors.join('\n')}`);
  mkdirSync(out, { recursive: true });
  writeFileSync(path.join(out, 'debts.json'), `${JSON.stringify(result, null, 1)}\n`);
  const n = Object.keys(result.views).length;
  console.log(`debts.json: ${n} vaults × ${STRATEGIES.length} strategies, ${result.windfall.length} windfall cases`);
  await b.close();
} finally {
  server.kill();
}
