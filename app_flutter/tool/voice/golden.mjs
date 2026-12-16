// Makes test/fixtures/voice_golden.json from app/voice.js (run from the repo root):
//   node app_flutter/tool/voice/golden.mjs app/voice.js app_flutter/tool/voice/sentences.json app_flutter/test/fixtures/voice_golden.json
// The slice line numbers follow voice.js; update them when it moves.
import fs from "node:fs";
const src = fs.readFileSync(process.argv[2], "utf8").split("\n");
// Lines 18..606 (the pure parser) plus voiceCombine, from inside the IIFE.
const body = src.slice(17, 606).join("\n");
const combine = src.slice(925, 942).join("\n");
const sentences = JSON.parse(fs.readFileSync(process.argv[3], "utf8"));
const fn = new Function("state", "sentences", `
  function voiceKnownContacts() { return []; }
  ${body}
  ${combine}
  const wallets = state.wallets;
  const contacts = ["Siti", "Ah Kow"];
  return sentences.map((s) => ({
    s,
    corrected: voiceCorrectHeard(s),
    spans: voiceItemSpans(s),
    clauses: voiceClauses(s),
    items: voiceItemsByRules(voiceCorrectHeard(s), { wallets, contacts }),
  }));
`);
const state = {
  wallets: [{ id: "w1", name: "MAE" }, { id: "w2", name: "TNG" }, { id: "w3", name: "Cash" }],
  debts: [{ id: "d1", name: "Car loan", balance: 1000 }, { id: "d2", name: "PTPTN", balance: 0 }],
};
const out = fn(state, sentences);
for (const o of out) for (const it of o.items) if (it.combined) delete it.combined;
fs.writeFileSync(process.argv[4], JSON.stringify({ state, out }, null, 1) + "\n");
