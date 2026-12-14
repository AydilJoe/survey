// Makes test/fixtures/tax_golden.json from the web's tax engine (run from the repo root):
//   TZ=Asia/Kuala_Lumpur node app_flutter/tool/tax/golden_tax.mjs
// Evaluates app/tax-data.js + app/tax-packs.js + app/tax.js lines 1–1311 (rules,
// limits, estimate, matching, check-ins; stops at the receipt vault).
import fs from "node:fs";
import vm from "node:vm";
const taxSrc = fs.readFileSync("app/tax.js", "utf8").split("\n");
const cut = taxSrc.findIndex((l) => l.startsWith("/* ---------- receipt vault"));
const src = [
  fs.readFileSync("app/tax-data.js", "utf8"),
  fs.readFileSync("app/tax-packs.js", "utf8"),
  taxSrc.slice(0, cut).join("\n"),
  fs.readFileSync("app_flutter/tool/tax/golden_tax_cases.js", "utf8"),
].join("\n;\n");
let n = 0;
const ctx = vm.createContext({
  console, Intl, JSON, Math, Date, RegExp, Number, String, Object, Array, Set, Map, Infinity,
  window: { addEventListener() {} },
  tr: (s, v) => String(s).replace(/\{(\w+)\}/g, (m, k) => (v && k in v ? String(v[k]) : m)),
  uid: () => `id${++n}`,
  todayISO: () => "2026-12-10",
  save: () => {},
  regionCountry: () => "MY",
  currentCurrency: () => "MYR",
});
vm.runInContext(src, ctx);
fs.writeFileSync("app_flutter/test/fixtures/tax_golden.json", JSON.stringify(ctx.__out, null, 1) + "\n");
console.log("ok", Object.keys(ctx.__out).join(", "));
