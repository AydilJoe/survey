// Makes test/fixtures/voice_clarify_golden.json from app/voice.js (run from the repo root):
//   node app_flutter/tool/voice/golden_clarify.mjs app/voice.js app_flutter/test/fixtures/voice_clarify_golden.json
// Lines 18–772 (parser + learning) and 1211–1336 (clarify); update when they move.
import fs from "node:fs";
const src = fs.readFileSync(process.argv[2], "utf8").split("\n");
const body = src.slice(17, 772).join("\n") + "\n" + src.slice(1210, 1336).join("\n") +
  "\n  function voiceRowTouched(it) { return !!(it && (it.touched || it.userKind || it.userCat || it.ai)); }";
const state = {
  wallets: [
    { id: "w1", name: "Maybank savings", type: "bank" },
    { id: "w2", name: "Maybank card", type: "card" },
    { id: "w3", name: "Cash", type: "cash" },
    { id: "w4", name: "Maybank old", type: "bank", archived: true },
  ],
  debts: [],
  income: [{ name: "Salary ACME", month: "2026-11", day: 25 }],
  dailyExpenses: [{ kind: "expense", note: "Kopi O ais", category: "Food", date: "2026-12-02", createdAt: 2 }],
  voiceLearn: { "petty cash": { kind: "income", category: "Income", at: 1 } },
};
const contacts = ["Ali", "Siti", "Mei Ling"];
const sentences = [
  "RM 50 dapat", "found RM 20", "RM 15 blah", "RM 12 nasi lemak", "RM 200 petty cash",
  "RM 20 kuih split half with Aly", "RM 30 makan split with Sitti", "RM 30 makan split with Ali",
  "RM 40 maybank petrol", "RM 9 cash kopi", "RM 15 blah, RM 30 maybank groceries",
  "RM 20 dinner split half with Zed", "pay debt RM 100", "terima RM 80",
];
const near = [["Ali", "Aly"], ["Ali", "ali"], ["Siti", "Sitti"], ["Mei", "Meiling"], ["Ali", "Bob"], ["Jo", "Joe"], ["Abdullah", "Abdulah"], ["Tan", "Tanaka"]];
const fn = new Function("state", "sentences", "contacts", "near", `
  function scanAllCategories() { return ["Food", "Groceries", "Transport", "Fuel", "Bills", "Shopping", "Health", "Others"]; }
  function voiceKnownContacts() { return contacts; }
  function voiceT(s, v) { return String(s).replace(/\\{(\\w+)\\}/g, (m, k) => (v && k in v ? String(v[k]) : m)); }
  function voiceMoney(n) { return fmtMoney(n); }
  function fmtMoney(n) { return "RM " + Number(n).toLocaleString("en-MY", { minimumFractionDigits: 2, maximumFractionDigits: 2 }); }
  ${body}
  const out = sentences.map((s) => {
    const items = parseVoiceItems(s, { contacts });
    const q = voiceLocalClarify(items.length > 1 ? { items } : items[0]);
    return { s, q: q ? { row: items.indexOf(q.it), field: q.field, question: q.question, options: q.options.map((o) => o.value), person: q.person || "" } : null };
  });
  return { out, near: near.map(([a, b]) => ({ a, b, near: voiceNameNear(a, b) })) };
`);
fs.writeFileSync(process.argv[3], JSON.stringify({ state, contacts, ...fn(state, sentences, contacts, near) }, null, 1) + "\n");
