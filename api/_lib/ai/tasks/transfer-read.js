// Task: transfer-read (v1, vision, scan bucket) — a bank / e-wallet transfer or
// payment screenshot (MAE, DuitNow, Touch 'n Go, GrabPay, SPayLater, Boost,
// ShopeePay …) → { amount, direction, counterparty, date, provider, category }.
// The model transcribes the screenshot first (`text`); every figure and name it
// returns must appear in that transcription, the provider and category must
// come from the lists the app sent, and account numbers / references never
// leave this check. The transcription itself is never returned.
const { IMAGE_MAX_B64, finiteAmount, amountInText, inList, wordsInText, validIsoDate } = require("./helpers");

const TEXT_MAX = 6000;

// Digit runs of 4+ (account / phone / reference numbers), masked runs
// ("****1234", "xxxx 5678") and reference labels go; the name stays.
function cleanCounterparty(raw) {
  if (typeof raw !== "string") return "";
  return raw
    .replace(/\b(ref(erence)?|rujukan|txn|transaction|id|no\.?)\b\s*[:#]?\s*\S*/gi, " ")
    .replace(/[*x•·]{2,}\s*\d*/gi, " ")
    .replace(/\d[\d\s-]{3,}\d/g, " ")
    .replace(/\d{4,}/g, " ")
    .replace(/[|:#]+/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 60);
}

module.exports = {
  name: "transfer-read",
  model: "vision",
  bucket: "scan",
  timeoutMs: 35000,
  input: {
    image: { type: "string", required: true, max: IMAGE_MAX_B64 },
    imageMime: { type: "string", max: 40 },
    providers: { type: "string[]", maxItems: 60, maxItemLen: 40 },
    categories: { type: "string[]", maxItems: 60, maxItemLen: 48 },
  },
  prompt(input) {
    const provs = (input.providers || []).join(", ");
    const cats = (input.categories || []).join(", ");
    return [
      "Read this Malaysian bank or e-wallet transfer / payment screenshot as JSON only.",
      "First put in `text` what the screenshot prints, line by line, exactly as shown.",
      "Rules: `amount` is the money sent, paid or received, exactly as printed; never add, guess or convert.",
      "`direction` is \"out\" when this person paid or sent money, \"in\" when they received it.",
      "`counterparty` is the other person's or shop's name as printed, without account numbers, phone numbers or references.",
      "`date` is the transaction date as YYYY-MM-DD, only if printed.",
      provs ? `\`provider\`: the app or bank, only if it is clearly one of [${provs}].` : "",
      cats ? `\`category\`: one of [${cats}] only if clearly applicable, otherwise omit.` : "",
    ].filter(Boolean).join("\n");
  },
  schema: {
    type: "object",
    properties: {
      text: { type: "string" },
      amount: { type: "number" },
      direction: { type: "string", enum: ["in", "out"] },
      counterparty: { type: "string" },
      date: { type: "string" },
      provider: { type: "string" },
      category: { type: "string" },
    },
    required: ["text"],
  },
  cleanCounterparty,
  check(input, output) {
    if (!output || typeof output !== "object" || Array.isArray(output)) return null;
    const text = typeof output.text === "string" ? output.text.slice(0, TEXT_MAX) : "";
    if (!text.trim()) return null;
    // The amount is the whole point: printed, or no answer at all.
    const amount = finiteAmount(output.amount);
    if (amount === null || !amountInText(amount, text)) return null;
    const out = { amount };
    if (output.direction === "in" || output.direction === "out") out.direction = output.direction;
    const who = wordsInText(cleanCounterparty(output.counterparty), text);
    if (who && /[a-z]/i.test(who)) out.counterparty = who;
    const date = validIsoDate(output.date);
    // A date counts only when its year is printed (2026, or 26 as in 09/12/26).
    if (date && (text.includes(date.slice(0, 4)) || new RegExp(`\\b${date.slice(2, 4)}\\b`).test(text))) out.date = date;
    const prov = inList(output.provider, input.providers || []);
    if (prov) out.provider = prov;
    const cat = inList(output.category, input.categories || []);
    if (cat) out.category = cat;
    return out;
  },
};
