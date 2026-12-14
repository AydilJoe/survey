// Makes test/fixtures/kira_answer_golden.json from app/voice.js (run from the repo root):
//   node app_flutter/tool/voice/golden_answer.mjs app/voice.js app_flutter/test/fixtures/kira_answer_golden.json
// Slices: commands + question (1438–1473), snapshot + summary (1526–1665),
// the answer engine (1666–2265). Update the line numbers when voice.js moves.
import fs from "node:fs";
const src = fs.readFileSync(process.argv[2], "utf8").split("\n");
const lines = (a, b) => src.slice(a - 1, b).join("\n");
const body = [lines(1438, 1473), lines(1526, 1665), lines(1666, 2265)].join("\n");
const state = {
  payoffStrategy: "avalanche",
  debts: [
    { id: "d1", name: "Car loan", balance: 20000, apr: 3.5, minPayment: 600 },
    { id: "d2", name: "Credit card", balance: 4000, apr: 18, minPayment: 200 },
    { id: "d3", name: "Done", balance: 0, apr: 30 },
  ],
  income: [
    { name: "Salary", amount: 5000, month: "2026-12", day: 1 },
    { name: "Salary", amount: 5000, month: "2026-11", day: 1 },
    { name: "Side job", amount: 300, month: "2026-11", day: "20" },
    { name: "Salary", amount: 4800, month: "2026-10", day: 1 },
  ],
  expenses: [
    { name: "Rent", amount: 1200, month: "2026-12" },
    { name: "Rent", amount: 1200, month: "2026-11" },
    { name: "Unifi", amount: 129, month: "2026-11" },
  ],
  dailyExpenses: [
    { kind: "expense", amount: 12.5, category: "Food", note: "Nasi lemak", date: "2026-12-13" },
    { kind: "expense", amount: 40, category: "Transport", note: "Grab to office", date: "2026-12-12" },
    { kind: "expense", amount: 8, category: "Food", note: "Kopi mamak", date: "2026-12-08" },
    { kind: "expense", amount: 150, category: "Groceries", note: "Mydin", date: "2026-12-02" },
    { kind: "expense", amount: 60, category: "Food", note: "Dinner mamak", date: "2026-11-28" },
    { kind: "expense", amount: 35, category: "Transport", note: "Grab", date: "2026-11-10" },
    { kind: "expense", amount: 220, category: "Shopping", note: "Shoes", date: "2026-11-05" },
    { kind: "expense", amount: 90, category: "Fuel", note: "Petrol", date: "2026-10-15" },
    { kind: "debt", amount: 600, note: "Car loan", date: "2026-12-05" },
    { kind: "expense", amount: 5, category: "Food", note: "Teh", date: "2025-12-20" },
  ],
};
const questions = [
  "open tax", "buka hutang", "打开报告", "scan receipt", "import statement", "show my savings", "open monthly", "open tax 2025",
  "how much did I spend this month?", "how much did I spend last month", "spending last week", "what did I spend this week?",
  "how much today", "yesterday spending", "berapa belanja bulan lepas", "上个月花了多少", "10月花了多少",
  "how much in October?", "spending in october 2025", "how much in may?", "last 3 months spending", "this year spending", "last year spending",
  "compare this month", "compare last month with the month before", "how much on food this month", "food last month vs before",
  "how much on grab?", "mamak this month", "income this month", "income last month compared", "balance this month", "balance this week",
  "how many spends this month", "average per day this month", "top categories last month", "where did my money go in november",
  "monthly bills last month", "what's my debt strategy?", "tax relief left?", "what's the weather today?", "nasi lemak", "hello",
  "summary", "and last week?", "what about transport?",
];
const fn = new Function("state", "questions", `
  const selectedMonth = "2026-12";
  function todayISO() { return "2026-12-14"; }
  function currentMonthISO() { return "2026-12"; }
  function dateLocale() { return "en-MY"; }
  const fill = (s, v) => String(s).replace(/\\{(\\w+)\\}/g, (m, k) => (v && k in v ? String(v[k]) : m));
  function tr(s, v) { return fill(s, v); }
  function voiceT(s, v) { return tr(s, v); }
  function trn(n, forms, v) { return fill(n === 1 ? forms.one : forms.other, { ...v, n }); }
  function fmtMoney(n) {
    const neg = n < 0;
    const s = Math.abs(n).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    return (neg ? "-" : "") + "RM\\u00a0" + s;
  }
  function voiceRound2(n) { return Math.round((Number(n) || 0) * 100) / 100; }
  function scanAllCategories() {
    const set = new Set();
    for (const e of state.dailyExpenses) if (e.kind === "expense" && e.category) set.add(e.category);
    for (const c of ["Food", "Groceries", "Transport", "Fuel", "Bills", "Shopping", "Health", "Books", "Entertainment", "Others"]) set.add(c);
    return [...set];
  }
  function debtExtraEffect(d) { return Number(d.apr) > 0 ? "reduces_interest" : "no_savings"; }
  ${body}
  let ctx = null;
  return questions.map((q) => {
    const snap = buildKiraLocalSnapshot();
    const a = kiraLocalAnswer(q, snap, ctx);
    const res = {
      q,
      command: voiceMatchLocalCommand(q),
      question: voiceLooksLikeQuestion(q),
      periodQuestion: voiceIsPeriodQuestion(q),
      period: kiraResolvePeriod(q),
      reply: a.reply,
      actions: a.actions,
      intent: a.intent || null,
      ctxIn: ctx ? { key: ctx.period.key, intent: ctx.intent } : null,
    };
    const asked = kiraResolvePeriod(q) || (ctx && ctx.period) || null;
    res.summary = buildKiraSummaryString(snap, asked ? { period: asked, question: q } : null);
    if (a.period) ctx = { period: a.period, intent: a.intent };
    return res;
  });
`);
fs.writeFileSync(process.argv[3], JSON.stringify({ state, out: fn(state, questions) }, null, 1) + "\n");
