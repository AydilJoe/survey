// Runs the web app's own Wallets card (#wallets-card in app/index.html,
// app/wallets.js: walletFlows, walletBalance, renderWallets, the add / edit
// sheet, the detail sheet, Move money, Adjust to actual, Archive) in headless
// Chromium and writes test/golden/entries/wallets.json:
//
//   views[]    per vault: the card (rows, total, archived toggle, free count)
//              and each wallet's balance and detail sheet
//   saves      the add / edit sheet filled in and saved
//   archives   Archive and Bring back
//   moves      Move money filled in and saved
//   adjusts    Adjust to actual: the preview, then saved
//   deletes    a move or adjustment deleted from the detail sheet
//
// test/wallets_test.dart requires the Dart port to show the same. Re-run after
// changing the wallets code:
//
//   node app_flutter/tool/web_wallets_golden.mjs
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
const PORT = 8739;
const AT = Date.UTC(2026, 0, 1);

const wallet = (id, name, type, opening, openingDate, x = {}) => ({
  id, name, type, provider: '', apps: [], alertDefault: false, opening, openingDate, archived: false, createdAt: AT, ...x,
});
const spend = (id, date, amount, walletId, x = {}) => ({ id, createdAt: AT, kind: 'expense', date, amount, category: 'Food', note: '', walletId, ...x });

const cash = wallet('w-cash', 'Cash', 'cash', 200, '2026-12-01', { provider: 'cash' });
const may = wallet('w-may', 'Maybank', 'bank', 3500.5, '2026-11-15', { provider: 'maybank', apps: ['com.maybank2u.life', 'my.com.maybank2u.m2u'] });
const tng = wallet('w-tng', 'TNG eWallet', 'ewallet', 80, '2026-12-01', { provider: 'tng' });
const card = wallet('w-card', 'Visa', 'card', -1200, '2026-12-01');
const old = wallet('w-old', 'Old account', 'bank', 50, '2026-01-01', { archived: true });

const VAULTS = {
  none: {},
  one: { wallets: [cash], dailyExpenses: [spend('d1', '2026-12-03', 12.5, 'w-cash', { note: 'Nasi lemak' })] },
  busy: {
    wallets: [cash, may, tng, card, old],
    dailyExpenses: [
      spend('d1', '2026-12-03', 12.5, 'w-cash', { note: 'Nasi lemak' }),
      spend('d2', '2026-12-04', 30, 'w-cash', { note: '', category: 'Transport' }),
      spend('d3', '2026-11-30', 99, 'w-cash'), // before Cash opened
      spend('d4', '2026-12-12', 45, 'w-cash'), // after today
      spend('d5', '2026-12-05', 250, 'w-may', { kind: 'debt', debtName: 'PTPTN', category: 'Debt' }),
      spend('d6', '2026-12-06', 100, 'w-may', { kind: 'saving', savingName: 'Umrah', category: 'Savings' }),
      spend('d7', '2026-12-07', 18.9, 'w-tng', { note: 'Toll' }),
      spend('d8', '2026-12-08', 300, 'w-card', { note: 'Groceries' }),
      spend('d9', '2026-12-08', 5, '', { note: 'No wallet' }),
      { ...spend('d10', '2026-12-09', 20, 'w-cash'), category: '', note: '' },
    ],
    income: [
      { id: 'i1', name: 'Salary', amount: 5200, month: '2026-12', day: 1, repeatNext: true, walletId: 'w-may' },
      { id: 'i2', name: 'Freelance', amount: 800, month: '2026-11', day: 31, repeatNext: false, walletId: 'w-may' },
      { id: 'i3', name: 'Bonus', amount: 1000, month: '2026-12', day: 20, repeatNext: false, walletId: 'w-may' },
    ],
    expenses: [
      { id: 'b1', name: 'Rent', amount: 1500, month: '2026-12', day: 5, repeatNext: true, walletId: 'w-may' },
      { id: 'b2', name: 'Phone', amount: 58, month: '2026-12', day: 0, repeatNext: true, walletId: 'w-tng' },
    ],
    walletMoves: [
      { id: 'm1', kind: 'move', date: '2026-12-02', amount: 300, from: 'w-may', to: 'w-cash', note: '', createdAt: AT + 1 },
      { id: 'm2', kind: 'move', date: '2026-12-02', amount: 50, from: 'w-may', to: 'w-tng', note: '', createdAt: AT + 2 },
      { id: 'm3', kind: 'move', date: '2026-12-06', amount: 20, from: '', to: 'w-tng', note: 'From Ali', createdAt: AT + 3 },
      { id: 'm4', kind: 'move', date: '2026-12-06', amount: 15, from: 'w-tng', to: '', note: '', createdAt: AT + 4 },
      { id: 'a1', kind: 'adjust', date: '2026-12-09', amount: -3.4, from: '', to: 'w-cash', note: '', createdAt: AT + 5 },
      { id: 'm5', kind: 'move', date: '2026-12-02', amount: 10, from: 'w-old', to: 'w-cash', note: '', createdAt: AT + 6 },
    ],
  },
  three: { wallets: [cash, tng, may] },
  overLimit: { wallets: [cash, tng, may, card] },
};

// The add / edit sheet: provider, then name / opening / date / type as typed.
const SAVES = [
  { base: 'none', f: { provider: 'cash' } },
  { base: 'none', f: { provider: 'maybank', opening: '1520.75' } },
  { base: 'none', f: { provider: 'tng', name: 'TNG', opening: '42' } },
  { base: 'none', f: { provider: 'other', name: '  Koperasi   kampung ' } },
  { base: 'none', f: { provider: 'other', name: '' } },
  { base: 'none', f: { provider: '', name: 'Tabung' } },
  { base: 'none', f: { provider: 'cash', opening: 'abc' } },
  { base: 'none', f: { provider: 'cash', opening: '-250.50', type: 'card' } },
  { base: 'none', f: { provider: 'cash', date: '2026-11-01' } },
  { base: 'none', f: { provider: 'cash', date: '2027-01-01', opening: '100' } },
  { base: 'none', f: { provider: 'maybank', name: 'Maybank savings' } },
  { base: 'three', f: { provider: 'cash', name: 'Wallet four' } },
  { base: 'three', pro: true, f: { provider: 'cash', name: 'Wallet four' } },
  { base: 'busy', edit: 'w-cash', f: { name: 'Pocket cash', opening: '150' } },
  { base: 'busy', edit: 'w-may', f: { provider: 'cimb' } },
  { base: 'busy', edit: 'w-card', f: { name: '' } },
  { base: 'busy', edit: 'w-tng', f: { opening: '', date: '2026-12-08' } },
];
const ARCHIVES = [
  { base: 'busy', id: 'w-tng' },
  { base: 'busy', id: 'w-old' },
  { base: 'overLimit', id: 'w-cash', then: 'bring-back-at-limit' },
];
const MOVES = [
  { base: 'busy', from: 'w-cash', to: 'w-tng', amount: '25', note: '' },
  { base: 'busy', from: 'w-may', to: '', amount: '500.255', note: 'To Mum' },
  { base: 'busy', from: '', to: 'w-cash', amount: '40', date: '2026-12-01' },
  { base: 'busy', from: 'w-cash', to: 'w-cash', amount: '10' },
  { base: 'busy', from: '', to: '', amount: '10' },
  { base: 'busy', from: 'w-cash', to: 'w-tng', amount: '0' },
  { base: 'busy', from: 'w-cash', to: 'w-tng', amount: '' },
  { base: 'busy', from: 'w-cash', to: 'w-tng', amount: '-5' },
  { base: 'busy', from: 'w-cash', to: 'w-tng', amount: '5', date: '2027-02-01' },
];
const ADJUSTS = [
  { base: 'busy', id: 'w-cash', amount: '400' },
  { base: 'busy', id: 'w-cash', amount: '0' },
  { base: 'busy', id: 'w-tng', amount: '' },
  { base: 'busy', id: 'w-card', amount: '-1500' },
  { base: 'busy', id: 'w-cash', amount: 'same' },
  { base: 'busy', id: 'w-may', amount: '7000.004' },
];
const DELETES = [{ base: 'busy', wallet: 'w-cash', move: 'a1' }, { base: 'busy', wallet: 'w-tng', move: 'm2' }];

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

  const result = await p.evaluate(async ({ VAULTS, SAVES, ARCHIVES, MOVES, ADJUSTS, DELETES }) => {
    document.querySelectorAll('dialog[open]').forEach((dl) => dl.close());
    const tick = () => new Promise((r) => setTimeout(r, 0));
    const text = (el) => (el ? el.textContent.replace(/\s+/g, ' ').trim() : null);
    const hidden = (el) => !el || el.hidden;
    const $ = (id) => document.getElementById(id);
    const closeAll = () => document.querySelectorAll('dialog[open]').forEach((dl) => dl.close());
    async function load(name, opts = {}) {
      const v = JSON.parse(JSON.stringify(VAULTS[name]));
      closeAll();
      walletShowArchived = false;
      state = coerceState({ ...emptyState(), lastOpenedMonth: '2026-12', ...v, pro: !!opts.pro });
      selectedMonth = '2026-12';
      renderAll();
      await tick();
    }
    const toastEl = () => $('toast');
    const clearToast = () => { const t = toastEl(); if (t) t._toast = null; };
    const toastOf = () => { const t = toastEl(); return t && t._toast ? t._toast.message : null; };
    const paywall = () => {
      const dl = $('paywall-dialog');
      const open = !!(dl && dl.open);
      const reason = open ? text($('paywall-reason')) : null;
      if (open) dl.close();
      return open ? reason : null;
    };
    const snap = (x) => JSON.parse(JSON.stringify(x));
    const cardNow = () => ({
      rows: [...$('wallets-list').querySelectorAll('li')].map((li) => li.classList.contains('wallet-empty')
        ? { empty: text(li) }
        : { id: li.dataset.walletId, name: text(li.querySelector('.wallet-name')), sub: text(li.querySelector('.wallet-sub')), bal: text(li.querySelector('.wallet-bal')), neg: li.querySelector('.wallet-bal').classList.contains('is-neg') }),
      total: hidden($('wallets-total')) ? null : text($('wallets-total')),
      archivedToggle: hidden($('wallets-archived-toggle')) ? null : text($('wallets-archived-toggle')),
      tools: !hidden($('wallets-tools')),
      freeCount: (() => { const el = document.querySelector('#wallets-card [data-free-count]'); return hidden(el) ? null : text(el); })(),
    });
    const detailNow = () => ({
      title: text($('wallet-detail-title')),
      sub: text($('wallet-detail-sub')),
      bal: text($('wallet-detail-bal')),
      actions: !hidden($('wallet-detail-actions')),
      list: [...$('wallet-detail-list').querySelectorAll('li')].map((li) => {
        const main = li.querySelectorAll('.wallet-flow-main > span');
        return {
          label: text(main[0]), date: text(main[1]), amount: text(li.querySelector('.wallet-flow-amt')),
          in: li.querySelector('.wallet-flow-amt').classList.contains('is-in'),
          del: li.querySelector('[data-action="wallet-move-delete"]')?.dataset.id || null,
        };
      }),
    });
    const detailOf = (id) => { openWalletDetail(id); const d = detailNow(); closeAll(); return d; };

    const views = {};
    for (const name of Object.keys(VAULTS)) {
      await load(name);
      const card = cardNow();
      let archived = null;
      if (!hidden($('wallets-archived-toggle'))) {
        $('wallets-archived-toggle').click();
        await tick();
        archived = cardNow();
      }
      const wallets = {};
      for (const w of walletsList()) {
        wallets[w.id] = { balance: walletBalance(w), flows: snap(walletFlows(w)), detail: detailOf(w.id) };
      }
      views[name] = { card, archived, wallets };
    }

    const saves = [];
    for (const c of SAVES) {
      await load(c.base, { pro: c.pro });
      clearToast();
      openWalletEdit(c.edit || '');
      const opened = $('wallet-dialog').open;
      const f = $('wallet-form');
      const form = opened ? {
        title: text($('wallet-dialog-title')),
        provider: $('wallet-provider').value,
        name: f.elements['wallet-name'].value,
        opening: f.elements['wallet-opening'].value,
        date: f.elements['wallet-date'].value,
        type: f.elements['wallet-type'].value,
        moreOpen: $('wallet-more').open,
        archive: hidden($('wallet-archive')) ? null : text($('wallet-archive')),
        freeCount: (() => { const el = $('wallet-dialog').querySelector('[data-free-count]'); return hidden(el) ? null : text(el); })(),
      } : null;
      let picked = null;
      if (opened) {
        if ('provider' in c.f) {
          $('wallet-provider').value = c.f.provider;
          walletProviderChanged(true);
          picked = { name: f.elements['wallet-name'].value, type: f.elements['wallet-type'].value, ask: !hidden($('wallet-ask-wrap')) };
        }
        if ('name' in c.f) f.elements['wallet-name'].value = c.f.name;
        if ('opening' in c.f) f.elements['wallet-opening'].value = c.f.opening;
        if ('date' in c.f) f.elements['wallet-date'].value = c.f.date;
        if ('type' in c.f) f.elements['wallet-type'].value = c.f.type;
        walletFormSubmit();
        await tick();
      }
      saves.push({
        ...c, opened, form, picked,
        error: hidden($('wallet-error')) || !$('wallet-dialog').open ? null : text($('wallet-error')),
        stillOpen: $('wallet-dialog').open,
        toast: toastOf(), paywall: paywall(), wallets: snap(state.wallets),
      });
      closeAll();
    }

    const archives = [];
    for (const c of ARCHIVES) {
      await load(c.base);
      clearToast();
      openWalletEdit(c.id);
      $('wallet-archive').click();
      await tick();
      const first = { toast: toastOf(), wallets: snap(state.wallets), card: cardNow(), paywall: paywall() };
      let then = null;
      if (c.then) {
        // Archived one frees a slot; fill it, then try to bring it back.
        state.wallets.push({ ...state.wallets[0], id: 'w-new', name: 'New', archived: false });
        renderAll();
        clearToast();
        openWalletEdit(c.id);
        $('wallet-archive').click();
        await tick();
        then = { toast: toastOf(), wallets: snap(state.wallets), paywall: paywall() };
      }
      archives.push({ ...c, ...first, then });
      closeAll();
    }

    const moves = [];
    for (const c of MOVES) {
      await load(c.base);
      clearToast();
      openWalletMove(c.from);
      const f = $('wallet-move-form');
      const opened = { from: $('wallet-move-from').value, to: $('wallet-move-to').value, date: f.elements['wallet-move-date'].value };
      $('wallet-move-from').value = c.from;
      $('wallet-move-to').value = c.to;
      f.elements['wallet-move-amount'].value = c.amount;
      if (c.date) f.elements['wallet-move-date'].value = c.date;
      if (c.note) f.elements['wallet-move-note'].value = c.note;
      walletMoveSubmit();
      await tick();
      moves.push({
        ...c, opened,
        error: hidden($('wallet-move-error')) || !$('wallet-move-dialog').open ? null : text($('wallet-move-error')),
        toast: toastOf(), moves: snap(state.walletMoves),
        balances: Object.fromEntries(walletsList().map((w) => [w.id, walletBalance(w)])),
      });
      closeAll();
    }

    const adjusts = [];
    for (const c of ADJUSTS) {
      await load(c.base);
      clearToast();
      openWalletAdjust(c.id);
      const w = walletById(c.id);
      const value = c.amount === 'same' ? String(walletBalance(w)) : c.amount;
      const head = { title: text($('wallet-adjust-title')), now: text($('wallet-adjust-now')) };
      $('wallet-adjust-amount').value = value;
      walletAdjustPreview();
      const preview = hidden($('wallet-adjust-preview')) ? null : text($('wallet-adjust-preview'));
      $('wallet-adjust-save').click();
      await tick();
      adjusts.push({
        ...c, value, head, preview,
        stillOpen: $('wallet-adjust-dialog').open,
        toast: toastOf(), moves: snap(state.walletMoves), balance: walletBalance(w),
      });
      closeAll();
    }

    const deletes = [];
    for (const c of DELETES) {
      await load(c.base);
      openWalletDetail(c.wallet);
      $('wallet-detail-list').querySelector(`[data-action="wallet-move-delete"][data-id="${c.move}"]`).click();
      await tick();
      deletes.push({ ...c, moves: snap(state.walletMoves), detail: detailNow(), balances: Object.fromEntries(walletsList().map((w) => [w.id, walletBalance(w)])) });
      closeAll();
    }

    return { views, saves, archives, moves, adjusts, deletes };
  }, { VAULTS, SAVES, ARCHIVES, MOVES, ADJUSTS, DELETES });

  if (errors.length) throw new Error(`page errors: ${errors.join(' | ')}`);
  mkdirSync(out, { recursive: true });
  writeFileSync(path.join(out, 'wallets.json'), JSON.stringify({ vaults: VAULTS, ...result }, null, 1) + '\n');
  console.log(`wallets.json: ${Object.keys(result.views).length} views, ${result.saves.length} saves, ${result.archives.length} archives, ${result.moves.length} moves, ${result.adjusts.length} adjusts, ${result.deletes.length} deletes`);
  await b.close();
} finally {
  server.kill();
}
