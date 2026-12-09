// Task: fund-read (v1, lite, text bucket) — an EPF (KWSP), ASB / ASNB or
// Tabung Haji annual statement or dividend notice → { fund, asOf, balance,
// dividend, rate, year, contributions }. The phone reads the document and
// sends only its redacted text (NRIC, account and member numbers already
// masked); the schema has no name or member field at all, so the holder never
// comes back. Figures must be printed in the text; the fund must be named in
// it; a date counts only when printed in full.
const { finiteAmount, amountInText, intInText, datePrinted, validIsoDate } = require("./helpers");

// What the text has to say for each fund.
const FUND_WORDS = {
  EPF: /\b(epf|kwsp|kumpulan wang simpanan pekerja|employees provident fund)\b/i,
  ASB: /\b(asb|asnb|amanah saham|permodalan nasional)\b/i,
  TH: /\b(tabung haji|lembaga tabung haji|lth)\b/i,
};

module.exports = {
  name: "fund-read",
  model: "lite",
  bucket: "text",
  timeoutMs: 15000,
  FUND_WORDS,
  input: {
    text: { type: "string", required: true, max: 16000 },
  },
  prompt(input) {
    return [
      "Read this Malaysian savings-fund statement (EPF / KWSP, ASB / ASNB, or Tabung Haji) as JSON only.",
      "Rules: only figures literally printed in the text; never add, guess or compute. Never return names, NRIC or member numbers.",
      "`fund`: \"EPF\", \"ASB\" or \"TH\" (Tabung Haji), or \"other\".",
      "`balance`: the total balance / savings / units value as printed; `asOf`: the date that balance is at, YYYY-MM-DD, only if printed in full.",
      "`dividend`: the dividend / hibah amount credited, `rate`: the dividend rate in percent, `year`: the year it is for.",
      "`contributions`: the total contributions or deposits in the statement year, only if printed as one figure.",
      `Text:\n${input.text}`,
    ].join("\n");
  },
  schema: {
    type: "object",
    properties: {
      fund: { type: "string", enum: ["EPF", "ASB", "TH", "other"] },
      asOf: { type: "string" },
      balance: { type: "number" },
      dividend: { type: "number" },
      rate: { type: "number" },
      year: { type: "number" },
      contributions: { type: "number" },
    },
  },
  check(input, output) {
    if (!output || typeof output !== "object" || Array.isArray(output)) return null;
    const text = String(input.text || "");
    if (!text.trim()) return null;
    const out = {};
    const fund = typeof output.fund === "string" ? output.fund.trim().toUpperCase() : "";
    out.fund = FUND_WORDS[fund] && FUND_WORDS[fund].test(text) ? fund : "other";
    for (const k of ["balance", "dividend", "contributions"]) {
      const n = finiteAmount(output[k]);
      if (n !== null && amountInText(n, text)) out[k] = n;
    }
    const rate = Number(output.rate);
    if (Number.isFinite(rate) && rate > 0 && rate <= 20 && amountInText(rate, text)) out.rate = Math.round(rate * 100) / 100;
    const year = Number(output.year);
    if (Number.isInteger(year) && year >= 2000 && year <= 2100 && intInText(year, text)) out.year = year;
    const asOf = validIsoDate(output.asOf);
    if (asOf && datePrinted(asOf, text)) out.asOf = asOf;
    if (!(out.balance || out.dividend)) return null;
    return out;
  },
};
