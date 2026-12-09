// Task: bnpl-read (v1, lite, text bucket) — a pay-later or card instalment
// statement / screenshot (SPayLater, Atome, Grab PayLater, Boost PayFlex, a
// credit-card EPP / instalment plan) → { provider, plan, outstanding, monthly,
// monthsLeft, totalMonths, nextDue }. The phone reads the document (PDF text
// layer or on-device OCR) and sends only that redacted text; nothing is
// returned that the text doesn't print: amounts in the text, whole numbers
// printed on their own, a due date printed in full, a provider from the list
// sent whose name is in the text.
const { finiteAmount, amountInText, inList, wordsInText, intInText, datePrinted, validIsoDate } = require("./helpers");

function cleanPlan(raw) {
  if (typeof raw !== "string") return "";
  return raw
    .replace(/[*x•·]{2,}\s*\d*/gi, " ")
    .replace(/\d{4,}/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 60);
}

module.exports = {
  name: "bnpl-read",
  model: "lite",
  bucket: "text",
  timeoutMs: 15000,
  input: {
    text: { type: "string", required: true, max: 16000 },
    providers: { type: "string[]", maxItems: 40, maxItemLen: 40 },
  },
  prompt(input) {
    const provs = (input.providers || []).join(", ");
    return [
      "Read this Malaysian pay-later (BNPL) or credit-card instalment plan statement as JSON only.",
      "Rules: only figures literally printed in the text; never add, guess or compute.",
      "`outstanding` is the total still owed on the plan(s), `monthly` the instalment due each month,",
      "`monthsLeft` the number of instalments still to pay and `totalMonths` the plan's tenure, only if printed as numbers.",
      "`nextDue` is the next due date as YYYY-MM-DD, only if printed with day, month and year.",
      "`plan` is the plan or item name as printed (e.g. \"EPP 12 months\", \"Atome — phone\"), without account numbers.",
      provs ? `\`provider\`: one of [${provs}] only if its name is printed.` : "",
      `Text:\n${input.text}`,
    ].filter(Boolean).join("\n");
  },
  schema: {
    type: "object",
    properties: {
      provider: { type: "string" },
      plan: { type: "string" },
      outstanding: { type: "number" },
      monthly: { type: "number" },
      monthsLeft: { type: "number" },
      totalMonths: { type: "number" },
      nextDue: { type: "string" },
    },
  },
  check(input, output) {
    if (!output || typeof output !== "object" || Array.isArray(output)) return null;
    const text = String(input.text || "");
    if (!text.trim()) return null;
    const out = {};
    const prov = inList(output.provider, input.providers || []);
    if (prov && wordsInText(prov, text)) out.provider = prov;
    const plan = wordsInText(cleanPlan(output.plan), text);
    if (plan && /[a-z]/i.test(plan)) out.plan = plan;
    for (const k of ["outstanding", "monthly"]) {
      const n = finiteAmount(output[k]);
      if (n !== null && amountInText(n, text)) out[k] = n;
    }
    for (const k of ["monthsLeft", "totalMonths"]) {
      const n = Number(output[k]);
      if (Number.isInteger(n) && n >= 1 && n <= 120 && intInText(n, text)) out[k] = n;
    }
    if (out.monthsLeft && out.totalMonths && out.monthsLeft > out.totalMonths) delete out.monthsLeft;
    const due = validIsoDate(output.nextDue);
    if (due && datePrinted(due, text)) out.nextDue = due;
    // A plan with nothing to owe is no plan: an amount or a count must be printed.
    if (!(out.monthly || out.outstanding || out.monthsLeft)) return null;
    return out;
  },
};
