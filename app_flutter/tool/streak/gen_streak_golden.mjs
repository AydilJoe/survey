// Runs app/streak.js in a vm on made-up vaults and writes
// test/fixtures/streak_golden.json: computeStreak for each vault on several
// days, streakLapseIndex, streakReminderForDate per tier and the evening
// reminders. test/streak_test.dart requires the Dart port to agree.
//
//   TZ=Asia/Kuala_Lumpur node app_flutter/tool/streak/gen_streak_golden.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const repo = path.resolve(here, '..', '..', '..');
const ctx = {
  tr: (s, v = {}) => s.replace(/\{(\w+)\}/g, (_, k) => (k in v ? String(v[k]) : `{${k}}`)),
  trn: (n, one, many, v = {}) => (n === 1 ? one : many).replace(/\{n\}/g, String(n)),
  document: { getElementById: () => null },
  console,
};
vm.createContext(ctx);
vm.runInContext(readFileSync(path.join(repo, 'app/streak.js'), 'utf8') + '\nthis.__s = { computeStreak, streakLapseIndex, streakReminderForDate, streakNativeReminders };', ctx);
const S = ctx.__s;

const spend = (date) => ({ id: `e-${date}`, date, amount: 5, kind: 'expense' });
const days = (from, n, step = 1) => Array.from({ length: n }, (_, i) => {
  const d = new Date(Date.UTC(...from.split('-').map((x, j) => j === 1 ? x - 1 : +x)) + i * step * 86400000);
  return d.toISOString().slice(0, 10);
});

const VAULTS = {
  empty: {},
  today: { dailyExpenses: [spend('2026-12-10')] },
  run: { dailyExpenses: days('2026-11-20', 20).map(spend) },
  gap1: { dailyExpenses: [...days('2026-11-25', 10), ...days('2026-12-06', 4)].map(spend) },
  gap3: { dailyExpenses: [...days('2026-11-25', 8), ...days('2026-12-06', 4)].map(spend) },
  // One freeze a week: two missed days in a row end the streak; one missed
  // day in each of two weeks is bridged; a second miss in the same week isn't.
  gap2: { dailyExpenses: [...days('2026-11-25', 8), ...days('2026-12-05', 6)].map(spend) },
  twoWeeks: { dailyExpenses: ['2026-11-27', '2026-11-28', '2026-11-30', '2026-12-01', '2026-12-02', '2026-12-03', '2026-12-04', '2026-12-06', '2026-12-07', '2026-12-08', '2026-12-09', '2026-12-10'].map(spend) },
  sameWeek: { dailyExpenses: ['2026-11-30', '2026-12-02', '2026-12-04', '2026-12-05', '2026-12-06', '2026-12-07', '2026-12-08', '2026-12-09', '2026-12-10'].map(spend) },
  // Two freezes saved under the old two-a-month rule still hold.
  oldSaved: { dailyExpenses: [...days('2026-11-25', 9), ...days('2026-12-06', 5)].map(spend), streak: { freezes: ['2026-12-04', '2026-12-05'] } },
  mixed: {
    dailyExpenses: days('2026-12-01', 3).map(spend),
    streak: { noSpendDates: ['2026-12-04', '2026-12-05', '2026-12-10'], activityDates: ['2026-12-06', '2026-12-08'], best: 40, freezes: ['2026-12-07', '2026-11-01'] },
  },
  manyGaps: { dailyExpenses: days('2026-11-01', 20, 2).map(spend) },
  lapsed: { dailyExpenses: days('2026-11-20', 8).map(spend) },
  long: { dailyExpenses: days('2026-10-01', 70).map(spend), streak: { reminder: true } },
  off: { dailyExpenses: days('2026-12-01', 9).map(spend), streak: { enabled: false } },
  quiet: { dailyExpenses: days('2026-12-01', 9).map(spend), streak: { reminder: false } },
  future: { dailyExpenses: [spend('2026-12-12'), spend('2026-12-09')], streak: { noSpendDates: ['2026-12-20', 'bad', '2026-12-08'] } },
};
const TODAYS = ['2026-12-10', '2026-12-11', '2026-12-14', '2026-12-31', '2027-01-02'];

const compute = [];
const lapse = [];
for (const [name, v] of Object.entries(VAULTS)) {
  for (const t of TODAYS) {
    compute.push({ vault: name, today: t, info: JSON.parse(JSON.stringify(S.computeStreak(v, t))) });
    lapse.push({ vault: name, day: t, index: S.streakLapseIndex(v, t) });
  }
  for (const t of days('2026-11-28', 12)) lapse.push({ vault: name, day: t, index: S.streakLapseIndex(v, t) });
}
const lines = [];
for (const n of [0, 3, 7, 12, 29, 30, 120]) {
  for (const d of days('2026-12-01', 11)) {
    const [y, m, dd] = d.split('-').map(Number);
    lines.push({ n, day: d, lapse: -1, ...S.streakReminderForDate(new Date(y, m - 1, dd, 20, 30), n, -1) });
  }
}
for (const l of [0, 1, 5, 6, 13]) lines.push({ n: 0, day: '2026-12-10', lapse: l, ...S.streakReminderForDate(new Date(2026, 11, 10, 20, 30), 0, l) });

// streakNativeReminders reads today from the clock: pin it.
const RealDate = Date;
const evenings = [];
for (const [name, v] of Object.entries(VAULTS)) {
  for (const now of ['2026-12-10T09:00:00', '2026-12-10T20:29:30', '2026-12-10T21:00:00', '2026-12-14T08:00:00']) {
    const fixed = new RealDate(now);
    ctx.Date = class extends RealDate {
      constructor(...a) { super(...(a.length ? a : [fixed.getTime()])); }
      static now() { return fixed.getTime(); }
    };
    vm.runInContext('Date = this.Date;', ctx);
    const out = S.streakNativeReminders(v, fixed).map((r) => ({ title: r.title, body: r.body, at: `${r.at.getFullYear()}-${r.at.getMonth() + 1}-${r.at.getDate()} ${r.at.getHours()}:${r.at.getMinutes()}` }));
    evenings.push({ vault: name, now, out });
  }
}
vm.runInContext('Date = this.RealDate || Date;', ctx);

writeFileSync(path.resolve(here, '..', '..', 'test', 'fixtures', 'streak_golden.json'),
  JSON.stringify({ vaults: VAULTS, compute, lapse, lines, evenings }, null, 1) + '\n');
console.log('compute', compute.length, 'lapse', lapse.length, 'lines', lines.length, 'evenings', evenings.length);
