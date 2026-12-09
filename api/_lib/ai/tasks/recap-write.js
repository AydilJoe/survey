// Task: recap-write (v1, lite, text bucket) — Kira AI+ writes the monthly
// recap warmly in English, Malay or Simplified Chinese. The app sends only the
// recap's fact lines (month totals, category totals, rises / falls, pool names
// over budget, bills still due — never a transaction, a shop name or an
// account), already formatted. The answer is kept only if every number in it
// is one of the facts', it gives no advice (English, Malay and Chinese word
// lists), has no link or markup and stays within 420 characters — the same
// rules as recapTextOk in app/recap.js; keep the two in step.

const RECAP_MAX = 420;
const ADVICE_EN = /\b(should|must|recommend\w*|suggest\w*|consider|try to|need to|advise\w*|tip)\b/i;
const ADVICE_MS = /\b(sepatutnya|patut(lah)?|harus(lah)?|mesti(lah)?|disyorkan|syorkan|sarankan|disarankan|cadangkan|dicadangkan|cubalah|pertimbangkan|nasihat\w*|tip)\b/i;
const ADVICE_ZH = /应该|应当|建议|必须|最好|不妨|考虑|试着|尝试|推荐|劝你|务必/;

function recapNumbers(s) {
  return (String(s).match(/\d[\d,]*(?:\.\d+)?/g) || [])
    .map((x) => Number(x.replace(/,/g, "")))
    .filter(Number.isFinite);
}

function recapTextOk(text, facts) {
  const t = String(text || "").trim();
  if (!t || t.length > RECAP_MAX || /https?:|www\.|[#*_`<>]/.test(t)) return false;
  if (ADVICE_EN.test(t) || ADVICE_MS.test(t) || ADVICE_ZH.test(t)) return false;
  const allowed = recapNumbers(facts);
  return recapNumbers(t).every((n) => allowed.some((a) => Math.abs(a - n) < 0.005));
}

const LANGS = { en: "English", ms: "Bahasa Melayu (natural Malaysian Malay)", zh: "Simplified Chinese" };

module.exports = {
  name: "recap-write",
  model: "lite",
  bucket: "text",
  timeoutMs: 12000,
  recapTextOk,
  input: {
    facts: { type: "string", required: true, max: 1500 },
    lang: { type: "string", required: true, max: 4 },
  },
  prompt(input) {
    const lang = LANGS[input.lang] || LANGS.en;
    return [
      `Write a warm, friendly two-to-four sentence monthly spending recap in ${lang} from these facts, as JSON only ({"text": "..."}).`,
      "Rules: describe only; give no advice, tips or suggestions. Use only the numbers in the facts, written exactly as given (RM amounts unchanged).",
      "No links, no markdown, no emoji, at most 400 characters.",
      `Facts:\n${input.facts}`,
    ].join("\n");
  },
  schema: {
    type: "object",
    properties: { text: { type: "string" } },
    required: ["text"],
  },
  check(input, output) {
    if (!output || typeof output !== "object" || !LANGS[input.lang]) return null;
    const text = typeof output.text === "string" ? output.text.replace(/\s+/g, " ").trim() : "";
    return recapTextOk(text, input.facts) ? { text } : null;
  },
};
