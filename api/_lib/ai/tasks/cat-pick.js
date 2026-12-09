// Task: cat-pick (v1, lite, text bucket) — Kira suggests a category (and,
// optionally, a wallet) for spends still filed under "Others". Each item is
// only its payee / note words (redacted on the phone; never an amount, a
// balance or a date), with the person's own category and wallet names as the
// only choices. An id the app didn't send, a second answer for an id, a name
// not in the lists and "Others" itself are dropped.
const { inList } = require("./helpers");

const ITEMS_MAX = 20;

function cleanItems(list) {
  const out = [];
  const seen = new Set();
  for (const it of Array.isArray(list) ? list.slice(0, ITEMS_MAX) : []) {
    if (!it || typeof it.id !== "string" || typeof it.text !== "string") continue;
    const id = it.id.slice(0, 40);
    const text = it.text.replace(/\s+/g, " ").trim().slice(0, 120);
    if (!id || !text || seen.has(id)) continue;
    seen.add(id);
    out.push({ id, text });
  }
  return out;
}

module.exports = {
  name: "cat-pick",
  model: "lite",
  bucket: "text",
  timeoutMs: 12000,
  input: {
    items: { type: "object[]", required: true, maxItems: ITEMS_MAX },
    categories: { type: "string[]", required: true, maxItems: 60, maxItemLen: 48 },
    wallets: { type: "string[]", maxItems: 30, maxItemLen: 48 },
  },
  prompt(input) {
    const items = cleanItems(input.items);
    const wallets = input.wallets || [];
    return [
      "For each Malaysian shop / payee name below, pick the spending category it most likely belongs to, as JSON only.",
      `Categories: [${(input.categories || []).join(" | ")}].`,
      wallets.length ? `Wallets: [${wallets.join(" | ")}]. Give \`wallet\` only when the name clearly says which one paid (e.g. a Touch 'n Go top-up).` : "",
      "Rules: `category` must be exactly one of the categories, or \"\" when unsure. Answer every id once.",
      "Names:",
      ...items.map((it) => `${it.id}: ${it.text}`),
    ].filter(Boolean).join("\n");
  },
  schema: {
    type: "object",
    properties: {
      picks: {
        type: "array",
        items: {
          type: "object",
          properties: { id: { type: "string" }, category: { type: "string" }, wallet: { type: "string" } },
          required: ["id", "category"],
        },
      },
    },
    required: ["picks"],
  },
  check(input, output) {
    if (!output || typeof output !== "object" || !Array.isArray(output.picks)) return null;
    const ids = new Set(cleanItems(input.items).map((it) => it.id));
    const cats = (input.categories || []).filter((c) => String(c).toLowerCase() !== "others");
    const done = new Set();
    const picks = [];
    for (const p of output.picks.slice(0, ITEMS_MAX * 2)) {
      if (!p || typeof p.id !== "string" || !ids.has(p.id) || done.has(p.id)) continue;
      done.add(p.id);
      const category = inList(p.category, cats);
      if (!category) continue;
      const row = { id: p.id, category };
      const wallet = inList(p.wallet, input.wallets || []);
      if (wallet) row.wallet = wallet;
      picks.push(row);
    }
    return picks.length ? { picks } : null;
  },
};
