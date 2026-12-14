// Makes test/fixtures/voice_cloud_golden.json: AI+ voice-entry replies checked
// by app/ai-cloud.js (aiCloudCheck) and merged by app/voice.js (voiceMergeCloud).
// Run from the repo root:
//   node app_flutter/tool/voice/golden_cloud_merge.mjs app_flutter/test/fixtures/voice_cloud_golden.json
// Uses voice.js lines 18–947 and 961–1187; update when they move. Synthetic only.
import fs from "node:fs";
const src = fs.readFileSync("app/voice.js", "utf8").split("\n");
const body = src.slice(17, 947).join("\n") + "\n" + src.slice(960, 1187).join("\n") +
  "\n  function voiceRowTouched(it) { return !!(it && (it.touched || it.userKind || it.userCat || it.ai)); }";
const cloud = fs.readFileSync("app/ai-cloud.js", "utf8");
const state = {
  wallets: [{ id: "w1", name: "Maybank savings" }, { id: "w2", name: "Cash" }],
  debts: [], income: [{ name: "Salary ACME", month: "2026-11", day: 25 }],
  dailyExpenses: [{ kind: "expense", note: "Kopi O ais", category: "Food", date: "2026-12-02", createdAt: 2 }],
  voiceLearn: {},
};
const contacts = ["Ali", "Siti"];
const cats = ["Food", "Groceries", "Transport", "Fuel", "Bills", "Shopping", "Health", "Others"];
const cases = [
  ["RM 15 blah", { items: [{ kind: "income", amount: 15, note: "blah" }] }],
  ["RM 15 blah", { items: [{ kind: "spend", amount: 15, category: "shopping", wallet: "cash" }], clarify: { item: 0, field: "category", question: "What was it?", options: ["Food", "Shopping"] } }],
  ["RM 12 nasi lemak", { items: [{ kind: "income", amount: 12, category: "Bills", note: "nasi lemak pagi" }] }],
  ["RM 40 makan with ali", { items: [{ kind: "spend", amount: 40, category: "Food", split: { mode: "equal", people: [{ name: "Ali" }] } }] }],
  ["RM 40 makan", { items: [{ kind: "spend", amount: 40, split: { mode: "exact", people: [{ name: "Siti", share: 15 }] } }] }],
  ["RM 10 parking, RM 5 kuih", { items: [{ kind: "spend", amount: 5, category: "Food" }, { kind: "spend", amount: 10, category: "Transport", wallet: "Maybank savings" }], clarify: { item: 1, field: "wallet", question: "Which wallet?", options: ["Cash", "Maybank savings"] } }],
  ["RM 10 parking, RM 5 kuih", { items: [{ kind: "spend", amount: 99, category: "Food" }] }],
  ["dua belas ringgit roti", { items: [{ kind: "spend", amount: 12, category: "Food", note: "roti" }] }],
  ["roti canai", { items: [{ kind: "spend", amount: 3, category: "Food" }] }],
  ["dapat RM 50", { kind: "income", amount: 50 }],
  ["RM 15 blah", { items: [{ kind: "spend", amount: 15 }], clarify: { item: 0, field: "kind", question: "In or out for 15?", options: ["in", "spend", "out"] } }],
  ["RM 15 blah", { items: [{ kind: "spend", amount: 15 }], clarify: { item: 0, field: "kind", question: "In or out for 16?", options: ["in", "out"] } }],
  ["RM 15 blah", { items: [{ kind: "debt", amount: 15 }] }],
];
const run = new Function("state", "contacts", "cats", "cases", `
  const window = {};
  ${cloud}
  function scanAllCategories() { return cats; }
  function voiceKnownContacts() { return contacts; }
  ${body}
  return cases.map(([s, raw]) => {
    const input = { sentence: s, categories: cats, wallets: ["Maybank savings", "Cash"], people: contacts };
    const checked = aiCloudCheck("voice-entry", input, raw);
    const local = parseVoiceEntry(s, { contacts });
    const merged = voiceMergeCloud(local, checked, s);
    const items = merged === local ? null : (merged.items && merged.items.length > 1 ? merged.items : [merged]);
    const pick = (it) => ({ entryKind: it.entryKind, amount: it.amount, category: it.category, note: it.note, walletId: it.walletId || "", split: it.split || null, kindFrom: it.kindFrom || "", catFrom: it.catFrom || "", cloud: !!it.cloud });
    return { s, raw, checked, items: items ? items.map(pick) : null, clarify: merged && merged.cloudClarify ? merged.cloudClarify : null };
  });
`);
const out = run(state, contacts, cats, cases);
fs.writeFileSync(process.argv[2], JSON.stringify({ state, contacts, cats, out }, null, 1) + "\n");
