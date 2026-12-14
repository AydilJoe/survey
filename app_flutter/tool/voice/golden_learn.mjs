// Makes test/fixtures/voice_learn_golden.json from app/voice.js (run from the repo root):
//   node app_flutter/tool/voice/golden_learn.mjs app/voice.js app_flutter/test/fixtures/voice_learn_golden.json
// Lines 18–772 of voice.js (parser + learning); update when it moves.
import fs from "node:fs";
const src = fs.readFileSync(process.argv[2], "utf8").split("\n");
const body = src.slice(17, 772).join("\n");
const state = {
  wallets: [],
  debts: [],
  income: [
    { name: "Salary ACME", month: "2026-11", day: 25 },
    { name: "Freelance design", month: "2026-12", day: "3" },
    { name: "Tutor fee", month: "2026-12" },
  ],
  dailyExpenses: [
    { kind: "expense", note: "Kuih raya", category: "Snacks", date: "2026-12-01", createdAt: 1 },
    { kind: "expense", note: "Kopi O ais", category: "Food", date: "2026-12-02", createdAt: 2 },
    { kind: "expense", note: "Parking KLCC", category: "Transport", date: "2026-12-03", createdAt: 3 },
    { kind: "expense", note: "Parking hospital", category: "Health", date: "2026-12-04", createdAt: 4 },
    { kind: "expense", note: "Durian stall", category: "groceries", date: "2026-12-05", createdAt: 5 },
    { kind: "debt", note: "Tutor fee", category: "", date: "2026-12-06" },
  ],
  voiceLearn: {
    "petty cash": { kind: "income", category: "Income", at: 1 },
    "angpow": { kind: "income", category: "Income", at: 2 },
    "refund shopee": { kind: "expense", category: "Shopping", at: 3 },
  },
};
const sentences = [
  "RM 5 kuih raya", "kuih RM 3", "kopi o ais 4 ringgit", "parking RM 3", "durian RM 40",
  "RM 200 petty cash", "angpow 50 ringgit", "dapat RM 50 refund shopee", "received RM 30 refund shopee",
  "RM 3000 salary acme", "spent RM 300 freelance design", "freelance design RM 300",
  "tutor fee RM 80", "RM 20 kuih raya split half with Ali", "RM 12 nasi lemak",
  "RM 10 parking, RM 5 kuih raya", "pay debt RM 100",
];
const fn = new Function("state", "sentences", `
  function scanAllCategories() {
    const set = new Set();
    for (const e of state.dailyExpenses) if (e.kind === "expense" && e.category) set.add(e.category);
    for (const c of ["Food", "Groceries", "Transport", "Fuel", "Bills", "Shopping", "Health", "Books", "Entertainment", "Others"]) set.add(c);
    return [...set];
  }
  function voiceKnownContacts() { return []; }
  ${body}
  const out = sentences.map((s) => ({ s, items: parseVoiceItems(s, { contacts: [] }) }));
  const learn = JSON.parse(JSON.stringify(state.voiceLearn));
  const st2 = { voiceLearn: learn };
  const saveState = state;
  state = st2;
  voiceRemember({ userKind: "income", entryKind: "income", note: "Duit raya 2026", category: "Income" });
  voiceRemember({ userCat: true, entryKind: "expense", note: "Petty cash", category: "" });
  voiceRemember({ entryKind: "expense", note: "ignored" });
  for (const k of Object.keys(st2.voiceLearn)) st2.voiceLearn[k].at = typeof st2.voiceLearn[k].at === "number" && st2.voiceLearn[k].at > 100 ? "now" : st2.voiceLearn[k].at;
  state = saveState;
  return { out, remembered: st2.voiceLearn };
`);
const res = fn(state, sentences);
fs.writeFileSync(process.argv[3], JSON.stringify({ state, ...res }, null, 1) + "\n");
