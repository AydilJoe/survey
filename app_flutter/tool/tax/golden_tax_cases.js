// The cases golden_tax.mjs runs inside the web's tax.js scope.
var state = { tax: null, income: [], dailyExpenses: [], shariah: { history: [] } };
const iso = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}T${String(d.getHours()).padStart(2, "0")}:00`;
const fin = (v) => (v === Infinity ? null : v);
const YEARS = [2024, 2025, 2026, 2027, 2028];
const DATES = ["2026-01-15", "2026-03-31", "2026-04-01", "2026-05-01", "2026-11-20", "2026-12-31", "2027-02-01"];
const ESTIMATES = [
  { income: 0 },
  { income: 30000 },
  { income: 60000, epfPaid: 6600, pcb: 2400 },
  { income: 96000, epfPaid: 10560, pcb: 6000, spouse: true, children: 2, childrenTertiary: 1, zakat: 500 },
  { income: 150000, epfPaid: 16500, pcb: 18000, disabledSelf: true, disabledChildren: 1, childrenPre: 1, disabledSpouse: true },
  { income: 250000, pcb: 40000, zakat: 99999 },
];
function claimsFor(code) {
  const live = taxReliefsFor(2026);
  const out = [];
  for (const r of live) {
    out.push({ relief: r.id, sub: "", amount: Math.round(r.cap * 0.4 * 100) / 100 });
    for (const s of r.subs) out.push({ relief: r.id, sub: s.id, amount: s.cap * 1.5 });
  }
  return out;
}
const est = (e) => {
  const r = taxEstimate(e);
  return { ...r, marginal: r.marginal };
};
function packDump(code) {
  const b = taxResolveBuiltIn(code);
  taxLoadRules(b.data, false, b.code);
  return packState();
}
function packState() {
  const out = {
    code: TAX_PACK_CODE, ok: TAX_OK, problems: TAX_PROBLEMS, mode: TAX_MODE, currency: TAX_CURRENCY, terms: TAX_TERMS,
    country: TAX_COUNTRY, overallCap: TAX_OVERALL_CAP, withholding: TAX_WITHHOLDING_MODE, zakat: TAX_ZAKAT_MODE, fiscal: TAX_FISCAL,
    yearMin: TAX_YEAR_MIN, yearMax: TAX_YEAR_MAX, tableLabel: TAX_TABLE_LABEL,
    catalog: TAX_CATALOG.map((c) => ({ id: c.id, code: c.code, label: c.label, hint: c.hint, common: c.common, auto: c.auto,
      employeeEpf: c.employeeEpf, pct: c.pctOfIncomeCap, mult: c.deductionMultiplier, counts: c.countsTowardOverallCap,
      perUnit: c.perUnit, keywords: c.keywords ? c.keywords.source : null,
      subs: c.subs.map((s) => ({ id: s.id, label: s.label, keywords: s.keywords ? s.keywords.source : null })) })),
    years: {},
    dates: DATES.map((d) => ({ d, toYear: taxDateToYear(d), defaultYear: taxDefaultYear(new Date(`${d}T10:00:00`)), maxYear: taxMaxYear(new Date(`${d}T10:00:00`)),
      inYear: YEARS.filter((y) => taxDateInYear(d, y)), monthInYear: YEARS.filter((y) => taxMonthInYear(d.slice(0, 7), y)) })),
  };
  if (!TAX_OK) return out;
  for (const y of YEARS) {
    const t = taxIncomeTaxFor(y);
    const f = taxFilingFor(y);
    out.years[y] = {
      label: taxYearLabel(y), basis: taxBasisPeriodNote(y),
      reliefs: taxReliefsFor(y).map((r) => ({ id: r.id, cap: r.cap, subs: r.subs.map((s) => [s.id, s.cap]) })),
      auto: taxAutoAmounts(y),
      tax: { bands: t.bands.map(([u, r]) => [fin(u), r]), standardBands: t.standardBands && t.standardBands.map(([u, r]) => [fin(u), r]), rebate: t.rebate, rebateLimit: t.rebateLimit, reduction: t.reduction },
      filing: { novCheck: iso(f.novCheck), finalCheck: iso(f.finalCheck), efilingOpens: iso(f.efilingOpens), deadline: iso(f.deadline), deadlineNote: f.deadlineNote, keepYears: f.keepYears },
    };
  }
  const claims = claimsFor();
  out.estimates = ESTIMATES.flatMap((e) => [
    { in: { ...e, year: 2026 }, out: est({ ...e, year: 2026 }) },
    { in: { ...e, year: 2026, claims }, out: est({ ...e, year: 2026, claims }) },
    { in: { ...e, year: 2027, claims }, out: est({ ...e, year: 2027, claims }) },
  ]);
  out.payable = [0, 5000, 20000, 34999, 35000, 35001, 50000, 100000, 400000, 3000000].map((c) => ({ c, r: taxPayableFor(c, 300, 2026, c + 10000) }));
  return out;
}
const PHRASES = [
  ["Health", "Klinik Dr Tan"], ["Health", "mother's clinic visit"], ["", "dental scaling"], ["", "breast pump"],
  ["Shopping", "MPH books"], ["", "iPhone 17"], ["", "gym membership"], ["", "running shoes Decathlon"],
  ["", "taska fees"], ["", "SSPN deposit"], ["", "PRS top up"], ["", "AIA life insurance"], ["", "medical card"],
  ["", "EV charging Gentari"], ["", "zoo negara"], ["", "museum ticket"], ["Food", "nasi lemak"], ["", "ChatGPT plus"],
  ["", "vet for cat"], ["", "university yuran"], ["", "udemy course"], ["", "vaccine flu"], ["", "fertility IVF"],
  ["", "Lindung Kendiri"], ["", "housing loan interest"], ["", "wheelchair"], ["", "speech therapy"], ["", "unifi bill"],
  ["", "check-up"], ["", "postnatal confinement"],
];
const __out = { packs: {}, suggest: [], rules: [], state: null };
for (const code of ["MYS", "SGP", "HKG", "GLOBAL"]) __out.packs[code] = packDump(code);
{
  const b = taxResolveBuiltIn("MYS"); taxLoadRules(b.data, false, b.code);
  for (const y of [2026, 2027]) for (const [c, nte] of PHRASES) {
    const r = taxSuggestRelief(c, nte, y);
    __out.suggest.push({ c, n: nte, y, r, sub: r ? taxSuggestSub(r, c, nte, y) : "" });
  }
}
// Custom rules: problems, then one that loads.
const good = {
  currency: "gbp", country: "Testland", country_code: "gbr", terms: { withholding: "PAYE", year: "" },
  tax_by_year: { "2026": { bands: [{ up_to: 12570, rate: 0 }, { up_to: 50270, rate: 0.2 }, { up_to: null, rate: 0.4 }], rebate: { amount: 0, chargeable_income_up_to: 0 } } },
  filing_by_year: { "2026": { deadline: "01-31" } },
  tax_relief_categories: [{ items: [
    { code: "P1", name: "Pension (workplace)", limit_2026: 60000, app: { common: true, keywords: "pension|nest" } },
    { code: "G1", name: "Gift Aid", limit_2026: 20000, sub_limits: [{ sub_category: "Church (New in YA 2027)", limit: 500, keywords: "church" }] },
    { code: "A1", name: "Personal allowance", limit_2026: 12570, app: { auto: "individual" } },
  ] }],
};
const RULES = [
  "", "{", "[]", JSON.stringify({ tax_relief_categories: [] }),
  JSON.stringify({ currency: "XYZ1", tax_relief_categories: [{ items: [{ code: "A" }, { code: "A", name: "x", limit_2026: -1, app: { auto: "boss", keywords: "(" } }] }], income_tax_by_ya: { "20x6": {} } }),
  JSON.stringify({ currency: "SGD", country_code: "ZZZ", terms: 5, tax_relief_categories: [{ items: [{ code: "A", name: "a", limit_2026: 5, sub_limits: [{ id: "s" }, { id: "s", limit: 2 }] }] }], income_tax_by_ya: { "2026": { bands: [{ up_to: 10, rate: 2 }, { up_to: 5, rate: 0.1 }], rebate: {} } }, filing_by_ya: { "2026": { deadline: "5-1" } } }),
  "const TAX_DATA = " + JSON.stringify(good) + ";",
  JSON.stringify(good),
];
for (const text of RULES) {
  const r = taxCheckRules(text);
  __out.rules.push({ text, ok: r.ok, problems: r.problems.map((p) => p.replace(/: .*JSON.*$/, ": <json>").replace(/isn't valid JSON: .*/, "isn't valid JSON")) });
}
{
  const r = taxCheckRules(JSON.stringify(good));
  taxLoadRules(r.data, true, "CUSTOM");
  __out.custom = packState();
  __out.custom.suggest = [["", "NEST pension"], ["", "church gift"], ["", "gift aid"]].map(([c, nte]) => { const id = taxSuggestRelief(c, nte, 2026); return { n: nte, r: id, sub: id ? taxSuggestSub(id, c, nte, 2026) : "" }; });
}
// A vault: pending, review, delta, seasons, reminders, inputs, summary.
{
  const b = taxResolveBuiltIn("MYS"); taxLoadRules(b.data, false, b.code);
  const ex = (id, date, note, category, amount, createdAt, kind) => ({ id, date, note, category, amount, createdAt, kind: kind || "expense" });
  state = {
    income: [
      { month: "2026-01", amount: 6000 }, { month: "2026-02", amount: 6000 }, { month: "2026-03", amount: 6500 },
      { month: "2025-11", amount: 5000 }, { month: "2025-12", amount: 5000 },
      ...Array.from({ length: 12 }, (_, i) => ({ month: `2024-${String(i + 1).padStart(2, "0")}`, amount: 4000 })),
    ],
    dailyExpenses: [
      ex("e1", "2026-03-02", "Klinik Dr Tan", "Health", 80, 100), ex("e2", "2026-05-09", "MPH books", "Shopping", 120, 200),
      ex("e3", "2026-06-01", "gym", "Sports", 150, 5000), ex("e4", "2026-06-02", "nasi lemak", "Food", 12, 5001),
      ex("e5", "2026-07-02", "iPhone", "Shopping", 5000, 6000), ex("e6", "2026-07-03", "dental", "Health", 300, 6001, "debt"),
      ex("e7", "2025-12-20", "taska", "Kids", 800, 50), ex("e8", "2025-06-01", "udemy course", "", 60, 40),
      ex("e9", "2026-08-08", "Kedai Rakyat", "Shopping", 90, 7000), ex("e10", "2026-08-09", "skipme gym", "Sports", 99, 7001),
    ],
    shariah: { history: [{ date: "2026-04-01", amount: 300 }, { date: "2025-04-01", amount: 200 }] },
    tax: coerceTax({
      enabled: true, spouse: true, children: 2,
      figures: { "2026": { pcb: 3000, epf: 7000, income: 0 }, "2025": { income: 72000, pcb: 2000 } },
      claims: [
        { id: "c1", entryId: "e1", relief: "medical", sub: "", amount: 80, date: "2026-03-02", receiptId: "r1" },
        { id: "c2", relief: "lifestyle", sub: "", amount: 2000, date: "2026-02-01" },
        { id: "c3", relief: "nope", amount: 5, date: "2026-02-01" },
        { id: "c4", relief: "education", sub: "upskill", amount: 900, date: "2025-09-01" },
      ],
      skipped: ["e10"], prompted: ["e3"], deltaSince: 5000, reviews: { "2026-nov": 1 },
      aiMatch: { e9: { r: "lifestyle", k: "kedai rakyat|shopping", s: "cloud" } },
    }),
  };
  const nows = ["2026-01-10T10:00:00", "2026-02-25T10:00:00", "2026-05-20T10:00:00", "2026-11-16T10:00:00", "2027-02-21T10:00:00", "2027-06-01T10:00:00"];
  const s = {
    coerced: JSON.parse(JSON.stringify(state.tax)),
    pending: [2025, 2026].map((y) => taxPendingExpenses(y).map((p) => ({ id: p.entry.id, relief: p.relief, ai: !!p.ai }))),
    review: [2025, 2026].map((y) => taxReviewItems(y)),
    income: [2024, 2025, 2026, 2027].map((y) => taxIncomeFromEntries(y)),
    inputs: [2025, 2026].map((y) => taxInputs(y)),
    summary: [2025, 2026].map((y) => taxSummary(y)),
    zakat: [2025, 2026].map((y) => taxZakatPaid(y)),
    nows: nows.map((d) => {
      const now = new Date(d);
      return { now: d, open: taxOpenYears(now), delta: taxDeltaItems(now), season: taxSeasonDue(now),
        reminders: taxNativeReminders(now).map((r) => ({ at: iso(r.at), title: r.title, body: r.body })) };
    }),
  };
  state.tax.enabled = false;
  s.remindersOff = nows.map((d) => taxNativeReminders(new Date(d)).map((r) => ({ at: iso(r.at), title: r.title, body: r.body })));
  // With the AI+ finder on, the cached cloud match counts.
  globalThis.aiRetryAllowed = () => true; globalThis.aiCloudTaxMatch = () => null;
  s.pendingAi = taxPendingExpenses(2026).map((p) => ({ id: p.entry.id, relief: p.relief, ai: !!p.ai }));
  __out.state = s;
}
globalThis.__out = __out;
