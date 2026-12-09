// Task: tax-match (v1, lite, text bucket) — Malaysian tax-relief finder for
// iPhone and the web (Android does the same on the phone, tax.js taxAiMatchRun).
// Up to 8 spends, each only its own words (note + category, never an amount),
// and that year's relief names. Each answer must be exactly one of those names
// or "" (none); an id the app didn't send is dropped.
const { inList } = require("./helpers");

const ITEMS_MAX = 8;

function cleanItems(list) {
  const out = [];
  const seen = new Set();
  for (const it of Array.isArray(list) ? list.slice(0, ITEMS_MAX) : []) {
    if (!it || typeof it.id !== "string" || typeof it.text !== "string") continue;
    const id = it.id.slice(0, 40);
    const text = it.text.replace(/\s+/g, " ").trim().slice(0, 200);
    if (!id || !text || seen.has(id)) continue;
    seen.add(id);
    out.push({ id, text });
  }
  return out;
}

module.exports = {
  name: "tax-match",
  model: "lite",
  bucket: "text",
  timeoutMs: 12000,
  input: {
    items: { type: "object[]", required: true, maxItems: ITEMS_MAX },
    choices: { type: "string[]", required: true, maxItems: 20, maxItemLen: 60 },
  },
  prompt(input) {
    const items = cleanItems(input.items);
    return [
      "For each spending below, pick the Malaysian income-tax relief group it most likely belongs to, as JSON only.",
      `Choices: [${(input.choices || []).join(" | ")}].`,
      "Rules: `relief` must be exactly one of the choices, or \"\" when none fits or you are unsure. Answer every id once.",
      "Spending:",
      ...items.map((it) => `${it.id}: ${it.text}`),
    ].join("\n");
  },
  schema: {
    type: "object",
    properties: {
      matches: {
        type: "array",
        items: {
          type: "object",
          properties: { id: { type: "string" }, relief: { type: "string" } },
          required: ["id", "relief"],
        },
      },
    },
    required: ["matches"],
  },
  cleanItems,
  check(input, output) {
    if (!output || typeof output !== "object" || !Array.isArray(output.matches)) return null;
    const ids = new Set(cleanItems(input.items).map((it) => it.id));
    const done = new Set();
    const matches = [];
    for (const m of output.matches.slice(0, ITEMS_MAX * 2)) {
      if (!m || typeof m.id !== "string" || !ids.has(m.id) || done.has(m.id)) continue;
      done.add(m.id);
      matches.push({ id: m.id, relief: inList(m.relief, input.choices || []) || "" });
    }
    return matches.length ? { matches } : null;
  },
};
