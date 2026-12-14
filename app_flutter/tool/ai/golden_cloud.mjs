// Makes test/fixtures/ai_cloud_golden.json from app/ai-redact.js and
// app/ai-cloud.js (run from the repo root):
//   node app_flutter/tool/ai/golden_cloud.mjs app_flutter/test/fixtures/ai_cloud_golden.json
// Synthetic text only: no real names, numbers or addresses.
import fs from "node:fs";
const redact = fs.readFileSync("app/ai-redact.js", "utf8");
const cloud = fs.readFileSync("app/ai-cloud.js", "utf8");
const run = new Function(`
  const window = {};
  ${redact}
  ${cloud}
  return { redactPiiText, redactForCloudAi, aiCloudCheck, aiTaskKind, aiBuildRedactedPreview };
`);
const f = run();
const texts = [
  "RM 12.50 nasi lemak",
  "Pay 850101-14-5678 now",
  "card 4111 1111 1111 1111 exp",
  "acct 1234567890123 balance RM 1,200.00",
  "email me at test.user@example.com please",
  "call 012-345 6789 or +6012 3456789 or 03-1234 5678",
  "masked ****1234 and XXXX 5678",
  "No. 12, Jalan Contoh 3, 50000 Kuala Lumpur",
  "Lot 7 Taman Sampel Indah 43000 Kajang",
  "dated 2026-12-01 and 01/12/2026, ref 123456",
  "how much did I spend on food last month?",
  "short 12345 and 123456789",
];
const input = { question: "how much on food?", summary: "Asked period: last month. Spent RM 1,644.00 (3 spends RM 315.00)", history: ["You: hi", "Kira: hello 2 options"] };
const outputs = [
  { reply: "  You spent   RM 1,644.00 last month. " },
  { reply: "" },
  { reply: "x".repeat(700), actions: [{ kind: "open_reports", label: " Open Reports " }, { kind: "hack", label: "x" }, { kind: "prefill_spend", label: "Log it", sentence: " RM 12 nasi " }, { kind: "open_debts", label: "Debts" }] },
  { reply: "ok", ask: { question: "Which month, 1,644.00 or 315?", options: ["Last month", "This month", "last month"] } },
  { reply: "ok", ask: { question: "Which one?", options: ["RM 999", "This month"] } },
  { reply: "ok", ask: { question: "See https://x.y?", options: ["a", "b"] } },
  { reply: "ok", ask: { question: "Pick", options: ["only one"] } },
  { reply: "ok", actions: [{ kind: "open_tax", label: "" }] },
];
const out = {
  redact: texts.map((t) => ({ t, r: f.redactPiiText(t) })),
  forCloud: f.redactForCloudAi({ question: texts[1], history: [texts[4], "plain"], items: [{ text: texts[2], n: 3 }], n: 5, image: "abc 850101-14-5678" }, "kira-ask"),
  kinds: ["receipt-read", "statement-read", "ea-read", "loan-read", "voice-entry", "kira-ask", "split-match", "transfer-read", "tax-match", "bnpl-read", "fund-read", "cat-pick", "recap-write", "payee-clean"].map((t) => [t, f.aiTaskKind(t, null)]),
  previews: [
    ["kira-ask", { question: "how much?", summary: "s", history: [] }],
    ["cat-pick", { items: [{ text: "grab" }, { text: "mydin" }] }],
    ["receipt-read", { image: "x", ocrText: "TOTAL 12.00" }],
    ["payee-clean", {}],
  ].map(([t, i]) => [t, i, f.aiBuildRedactedPreview(t, i)]),
  checks: outputs.map((o) => ({ o, r: f.aiCloudCheck("kira-ask", input, o) })),
  input,
};
fs.writeFileSync(process.argv[2], JSON.stringify(out, null, 1) + "\n");
