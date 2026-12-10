// Runs the web app's own money functions (app/script.js, app/onboarding.js)
// on the vaults in test/golden/*.input.json and writes what they return to
// test/golden/*.web.json. The Flutter tests compare against those files, so
// the two apps can't drift apart silently. Re-run after changing either side:
//
//   node app_flutter/tool/web_golden.mjs
import { readFileSync, writeFileSync, readdirSync } from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const repo = path.resolve(here, '..', '..');
const goldenDir = path.resolve(here, '..', 'test', 'golden');
const src = readFileSync(path.join(repo, 'app/script.js'), 'utf8')
  + '\n' + readFileSync(path.join(repo, 'app/onboarding.js'), 'utf8');

// Pull one top-level function (or const) out of the source by name.
function grab(name) {
  const re = new RegExp(`^(?:async )?function ${name}\\(`, 'm');
  const m = re.exec(src);
  if (!m) throw new Error(`missing function ${name}`);
  let i = src.indexOf('{', m.index), depth = 0;
  for (; i < src.length; i++) {
    if (src[i] === '{') depth++;
    else if (src[i] === '}' && --depth === 0) break;
  }
  return src.slice(m.index, i + 1);
}
function grabConst(name) {
  const m = new RegExp(`^const ${name} = [^;]*;`, 'm').exec(src);
  if (!m) throw new Error(`missing const ${name}`);
  return m[0];
}

const FNS = [
  'normalizePayoffStrategy', 'debtExtraEffect', 'debtLockInPenaltyPct',
  'isIslamic', 'islamicMonthlyProfit', 'islamicInstalment', 'effectiveProfitRate',
  'costRate', 'payoffCfiScore', 'payoffRankForExtra', 'simulatePayoff',
  'totalOf', 'debtTotals', 'monthOf', 'currentMonthISO', 'shiftMonth', 'todayISO',
  'isSameMonth', 'daysAgo', 'dailySpendSum', 'dailyStats', 'getEarliestDataMonth',
  'resetEndingBalanceCache', 'endingBalanceFor', 'upcomingReminders',
  'daysRemainingInMonth', 'portfolioVoice',
];
const code = [
  grabConst('MAX_MONTHS'), grabConst('PAYOFF_STRATEGIES'), grabConst('DEBT_EXTRA_EFFECTS'),
  'let _endingBalanceCache = new Map(); let _earliestDataMonth = null;',
  ...FNS.map(grab),
].join('\n');

for (const file of readdirSync(goldenDir).filter((f) => f.endsWith('.input.json')).sort()) {
  const input = JSON.parse(readFileSync(path.join(goldenDir, file), 'utf8'));
  const [y, mo, d, h = 12] = input.now;
  const RealDate = Date;
  class FixedDate extends RealDate {
    constructor(...a) { if (a.length) super(...a); else super(y, mo - 1, d, h); }
    static now() { return new RealDate(y, mo - 1, d, h).getTime(); }
  }
  const ctx = { state: input.state, Date: FixedDate, Math, Number, String, Object, Array, Map, Set, JSON, Infinity, NaN, isFinite };
  vm.createContext(ctx);
  vm.runInContext(code, ctx);
  const out = vm.runInContext(`(() => {
    const thisMonth = currentMonthISO();
    const incomeTotal = totalOf(state.income.filter((x) => x.month === thisMonth));
    const expenseTotal = totalOf(state.expenses.filter((x) => x.month === thisMonth));
    const { total, weighted, minSum } = debtTotals(state.debts);
    // renderDashboard's hero lines, copied as they are.
    const dailyMonth = dailyStats().month;
    const cardChargedThisMonth = state.dailyExpenses.filter((e) => e.kind === "expense" && e.cardDebtId && isSameMonth(e.date)).reduce((s, e) => s + (Number(e.amount) || 0), 0);
    const actualDebtPaidThisMonth = state.dailyExpenses.filter((e) => e.kind === "debt" && isSameMonth(e.date)).reduce((s, e) => s + (Number(e.amount) || 0), 0);
    const cashDailySavings = state.dailyExpenses.filter((e) => e.kind === "saving" && isSameMonth(e.date)).reduce((s, e) => s + (Number(e.amount) || 0), 0);
    const cashDailyExpenses = Math.max(0, dailyMonth - cardChargedThisMonth - actualDebtPaidThisMonth - cashDailySavings);
    const extra = Number(state.extraMonthly) || 0;
    const debtCharge = Math.max(minSum + extra, actualDebtPaidThisMonth);
    const totalOut = expenseTotal + debtCharge + cashDailyExpenses + cashDailySavings;
    const carryOver = endingBalanceFor(shiftMonth(thisMonth, -1));
    const net = carryOver + incomeTotal - totalOut;
    const sims = {};
    for (const s of PAYOFF_STRATEGIES) {
      const r = simulatePayoff(state.debts, state.extraMonthly, s);
      sims[s] = { months: r.months, totalInterest: r.totalInterest, infeasible: r.infeasible,
        order: r.order.map((o) => o.id), target: r.target ? r.target.id : null };
    }
    return {
      hero: { income: incomeTotal, bills: expenseTotal, minSum, debtCharge, cashSpend: cashDailyExpenses,
        cashSavings: cashDailySavings, cardCharged: cardChargedThisMonth, carryOver, totalOut, net,
        daysLeft: daysRemainingInMonth() },
      debts: { total, weighted, minSum, voice: portfolioVoice() },
      upcoming: upcomingReminders((state.reminders && state.reminders.daysAhead) || 3)
        .map((i) => ({ kind: i.kind, id: i.id, delta: i.delta, amount: i.amount })),
      upcoming31: upcomingReminders(31).map((i) => ({ kind: i.kind, id: i.id, delta: i.delta })),
      payoff: sims,
    };
  })()`, ctx);
  const outFile = file.replace('.input.json', '.web.json');
  writeFileSync(path.join(goldenDir, outFile), JSON.stringify(out, null, 2) + '\n');
  console.log(`${outFile}: net ${out.hero.net.toFixed(2)}, ${out.upcoming.length} upcoming`);
}
