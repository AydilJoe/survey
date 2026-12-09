/* Duitful — tax relief & refund estimate (Malaysia, LHDN resident individual).
 *
 * Loaded BEFORE script.js, so every script.js global it uses (state, save,
 * uid, fmtMoney, escapeHtml, todayISO, toast, renderAll, aesKey, isNative)
 * is read at call time only — nothing here runs against them at load time.
 *
 * Three jobs:
 *   1. Estimate the year's income tax, reliefs and the refund (or balance due)
 *      against the monthly PCB the employer already deducted.
 *   2. Notice spending that looks like a tax relief and offer to claim it.
 *   3. Keep the receipt for each claim — encrypted with the vault key, in
 *      IndexedDB on this device. A photo never goes in `state`: it would
 *      bloat the one localStorage blob that every save rewrites.
 *
 * Everything is an ESTIMATE. Relief limits, sub-limits, rate bands and the
 * rebate are data, not code: they live in tax-data.js and are replaced there
 * each Budget.
 */

/* ---------- LHDN tables ---------- */

/* ---------- LHDN schedule: read from tax-data.js ----------
 * All limits, sub-limits, rate bands and the rebate live in TAX_DATA
 * (app/tax-data.js) — update that file each Budget; nothing here changes.
 * See the header of tax-data.js for the format and the year-resolution rules. */

const TAX_AUTO_KEYS = ["individual", "spouse", "disabledSelf", "disabledSpouse", "child", "childPre", "childTertiary", "disabledChild"];

function taxLimitYears(obj) {
  return Object.keys(obj || {}).map((k) => { const m = /^limit_ya_(\d{4})_myr$/.exec(k); return m ? Number(m[1]) : 0; })
    .filter(Boolean).sort((a, b) => a - b);
}

function taxStructureProblems(data) {
  const out = [];
  if (!data || !Array.isArray(data.tax_relief_categories)) return ["tax_relief_categories is missing"];
  const codes = new Set(), ids = new Set();
  for (const cat of data.tax_relief_categories) {
    for (const item of (cat && cat.items) || []) {
      const code = item && item.code;
      if (!code || codes.has(code)) out.push(`item code "${code}" is missing or duplicated`);
      codes.add(code);
      const app = item.app || {};
      const id = app.id || String(code).toLowerCase();
      if (ids.has(id)) out.push(`item ${code}: id "${id}" is used twice`);
      ids.add(id);
      if (!item.name) out.push(`item ${code}: name is missing`);
      const years = taxLimitYears(item);
      if (!years.length) out.push(`item ${code}: no limit_ya_<year>_myr key`);
      for (const y of years) {
        const v = item[`limit_ya_${y}_myr`];
        if (v !== null && !(typeof v === "number" && v >= 0)) out.push(`item ${code}: limit_ya_${y}_myr must be a number or null`);
      }
      if (app.auto && !TAX_AUTO_KEYS.includes(app.auto)) out.push(`item ${code}: unknown app.auto "${app.auto}"`);
      if (app.keywords) { try { new RegExp(app.keywords, "i"); } catch { out.push(`item ${code}: app.keywords is not a valid regex`); } }
      const subIds = new Set();
      for (const sub of item.sub_limits || []) {
        const sid = sub.id || String(sub.sub_category || "").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
        if (!sid || subIds.has(sid)) out.push(`item ${code}: sub-limit id "${sid}" is missing or duplicated`);
        subIds.add(sid);
        const hasYears = taxLimitYears(sub).length > 0;
        if (!hasYears && !(typeof sub.limit_myr === "number" && sub.limit_myr >= 0)) out.push(`item ${code}: sub-limit "${sid}" needs limit_myr`);
      }
    }
  }
  const tax = data.income_tax_by_ya;
  if (!tax || !Object.keys(tax).length) out.push("income_tax_by_ya is missing");
  else for (const [y, t] of Object.entries(tax)) {
    const bands = (t && t.bands) || [];
    if (!/^\d{4}$/.test(y) || !bands.length) { out.push(`income_tax_by_ya.${y}: needs a year and bands`); continue; }
    bands.forEach((b, i) => {
      const last = i === bands.length - 1;
      if (last ? b.up_to !== null : !(typeof b.up_to === "number" && (i === 0 || b.up_to > bands[i - 1].up_to))) out.push(`income_tax_by_ya.${y}: band ${i + 1} out of order (last band's up_to must be null)`);
      if (!(typeof b.rate === "number" && b.rate >= 0 && b.rate <= 1)) out.push(`income_tax_by_ya.${y}: band ${i + 1} rate must be 0–1`);
    });
    if (!t.rebate || typeof t.rebate.amount !== "number" || typeof t.rebate.chargeable_income_up_to !== "number") out.push(`income_tax_by_ya.${y}: rebate needs amount and chargeable_income_up_to`);
  }
  for (const [y, f] of Object.entries(data.filing_by_ya || {})) {
    if (!/^\d{4}$/.test(y)) out.push(`filing_by_ya.${y}: key must be a year`);
    for (const k of ["november_check", "final_check", "efiling_opens", "deadline"]) {
      if (f && f[k] !== undefined && !/^(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$/.test(f[k])) out.push(`filing_by_ya.${y}.${k} must be "MM-DD"`);
    }
  }
  return out;
}

/* ---------- which rules are in force ----------
 * The built-in schedule is Malaysia's (tax-data.js). Someone elsewhere can
 * paste or upload their own country's rules in the same format; those live in
 * state.tax.rules — inside the encrypted vault, never sent anywhere — and
 * replace the built-in ones while present. Everything below reads the active
 * set through these variables, which taxLoadRules swaps. */
const TAX_BUILTIN = typeof TAX_DATA === "undefined" ? null : TAX_DATA;
const TAX_PACK_SET = new Set(typeof TAX_PACK_CODES !== "undefined" ? TAX_PACK_CODES : ["MYS", "SGP", "HKG", "GLOBAL"]);

// Words that differ by country. A built-in pack or custom rules file can
// override any of them in its `terms` block; Malaysia's are the defaults.
const TAX_TERMS_MY = {
  authority: "LHDN",
  year: "YA",                 // "YA 2026"
  withholding: "PCB",         // tax the employer deducts from pay
  pension: "EPF",             // the employee's own retirement contribution
  filing: "e-Filing",         // where and how the return is filed
  rebate: "rebate",
};

const TAX_FISCAL_DEFAULT = {
  start_mm_dd: "01-01",
  end_mm_dd: "12-31",
  assessment_basis: "current", // "current" | "preceding"
  label_format: "single",      // "single" | "split"
};

let TAX_SCHEDULE = TAX_BUILTIN;
let TAX_CUSTOM = false;
let TAX_PACK_CODE = "MYS";
let TAX_MODE = "pack";        // "pack" | "vault_only"
let TAX_OVERALL_CAP = null;
let TAX_WITHHOLDING_MODE = "paye"; // "paye" | "provisional" | "giro_assessment" | "none"
let TAX_ZAKAT_MODE = "rebate";     // "rebate" | "none"
let TAX_FISCAL = { ...TAX_FISCAL_DEFAULT };
let TAX_PROBLEMS = [];
let TAX_OK = false;
let TAX_CATALOG = [];
let TAX_YEAR_MIN = 9999;
let TAX_YEAR_MAX = 0;
let TAX_TABLE_LABEL = "";
let TAX_CURRENCY = "MYR";
let TAX_TERMS = TAX_TERMS_MY;
let TAX_COUNTRY = "Malaysia";
let taxYearCache = {};

// One normalised list of everything in the schedule, whatever the year.
function taxBuildCatalog(data) {
  return data.tax_relief_categories.flatMap((cat) => cat.items.map((item) => {
    const app = item.app || {};
    return {
      id: app.id || String(item.code).toLowerCase(),
      code: item.code,
      label: tr(app.label || item.name),
      hint: tr(app.hint || (item.claimable_items || [])[0] || ""),
      common: !!app.common,
      auto: app.auto || "",
      employeeEpf: !!app.employeeEpf,
      pctOfIncomeCap: Number(item.pct_of_income_cap) > 0 ? Number(item.pct_of_income_cap) : 0,
      deductionMultiplier: Number(item.deduction_multiplier) > 0 ? Number(item.deduction_multiplier) : 1,
      countsTowardOverallCap: item.counts_toward_overall_cap !== false,
      perUnit: typeof item.per_unit === "string" ? item.per_unit : "",
      keywords: app.keywords ? new RegExp(app.keywords, "i") : null,
      item,
      subs: (item.sub_limits || []).map((sub) => ({
        id: sub.id || String(sub.sub_category).toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, ""),
        // "(New in YA 2027)" is a note for maintainers, not a label.
        label: tr(sub.label || String(sub.sub_category).replace(/\s*\((new in|integrated in|ya \d{4})[^)]*\)\s*$/i, "")),
        keywords: sub.keywords ? new RegExp(sub.keywords, "i") : null,
        sub,
      })),
    };
  }));
}

function taxLoadRules(data, custom, packCode) {
  const isBuiltInNonMys = !custom && data && packCode && packCode !== "MYS";
  const effective = isBuiltInNonMys ? taxNormaliseRules(data) : data;
  TAX_SCHEDULE = effective;
  TAX_CUSTOM = !!custom;
  TAX_PACK_CODE = custom ? "CUSTOM" : (packCode || (effective && effective.country_code) || "MYS");
  TAX_MODE = (effective && effective.mode === "vault_only") ? "vault_only" : "pack";
  TAX_OVERALL_CAP = (effective && typeof effective.overall_relief_cap === "number" && effective.overall_relief_cap > 0)
    ? effective.overall_relief_cap : null;
  TAX_WITHHOLDING_MODE = (effective && effective.withholding_mode) || (TAX_MODE === "vault_only" ? "none" : "paye");
  TAX_ZAKAT_MODE = (effective && effective.zakat_mode)
    || ((!custom && TAX_PACK_CODE === "MYS") || (effective && effective.zakat_rebate === true) ? "rebate" : "none");
  TAX_FISCAL = { ...TAX_FISCAL_DEFAULT, ...((effective && effective.fiscal_year && typeof effective.fiscal_year === "object") ? effective.fiscal_year : {}) };
  TAX_PROBLEMS = !effective ? ["tax-data.js did not load"] : taxStructureProblems(effective);
  TAX_OK = TAX_PROBLEMS.length === 0;
  if (!TAX_OK) console.error("Tax data is invalid — the tax card is switched off:", TAX_PROBLEMS);
  TAX_CATALOG = TAX_OK ? taxBuildCatalog(effective) : [];
  TAX_CURRENCY = TAX_MODE === "vault_only" ? "" : ((effective && effective.currency) || "MYR");
  const isMyDefault = !custom && TAX_PACK_CODE === "MYS";
  TAX_TERMS = isMyDefault
    ? { ...TAX_TERMS_MY, ...taxTermsLocal() }
    : { ...TAX_TERMS_MY, ...taxCustomTerms(effective || {}) };
  TAX_COUNTRY = (effective && effective.country) || "";
  const years = TAX_CATALOG.flatMap((c) => taxLimitYears(c.item));
  TAX_YEAR_MIN = Math.min(...years, 9999);
  TAX_YEAR_MAX = Math.max(...years, 0);
  TAX_TABLE_LABEL = TAX_OK
    ? (TAX_YEAR_MIN === TAX_YEAR_MAX
        ? taxYearLabel(TAX_YEAR_MIN)
        : (TAX_FISCAL.label_format === "split"
            ? `${taxYearLabel(TAX_YEAR_MIN)}–${taxYearLabel(TAX_YEAR_MAX)}`
            : `${TAX_TERMS.year} ${TAX_YEAR_MIN}–${TAX_YEAR_MAX}`.trim()))
    : "";
  taxYearCache = {};
}

// Someone else's rules get no Malaysian words they didn't ask for: a term
// they leave out falls back to a plain one, not to "PCB" or "LHDN".
function taxCustomTerms(data) {
  const t = (data && data.terms && typeof data.terms === "object") ? data.terms : {};
  const pick = (k, d) => (typeof t[k] === "string" ? (t[k].trim() || (k === "year" ? "" : d)).slice(0, 40) : d);
  return {
    authority: pick("authority", (typeof data.tax_authority === "string" && data.tax_authority.trim()) ? data.tax_authority.trim().slice(0, 60) : tr("the tax office")),
    year: pick("year", tr("Tax year")),
    withholding: pick("withholding", tr("Tax withheld")),
    pension: pick("pension", tr("Pension")),
    filing: pick("filing", tr("filing")),
    rebate: pick("rebate", tr("rebate")),
  };
}

function taxYearLabel(year) {
  if (TAX_FISCAL.label_format === "split") {
    return `${year}/${String(year + 1).slice(-2)}`;
  }
  return `${TAX_TERMS.year} ${year}`.trim();
}

function taxBasisPeriodNote(year) {
  if (TAX_FISCAL.assessment_basis === "preceding") {
    return tr("{y} income", { y: year - 1 });
  }
  if (TAX_FISCAL.label_format === "split") {
    return tr("Apr {y1} – Mar {y2}", { y1: year, y2: year + 1 });
  }
  return "";
}

function taxDefaultYear(now) {
  const d = now || new Date();
  const y = d.getFullYear();
  if (TAX_FISCAL.assessment_basis === "preceding") {
    // Jan–Apr: filing season for preceding year's income (YA = y); May–Dec: tracking this year for YA = y + 1.
    return d.getMonth() <= 3 ? y : y + 1;
  }
  if (TAX_FISCAL.label_format === "split") {
    const startMonth = Number((TAX_FISCAL.start_mm_dd || "04-01").slice(0, 2)) || 4;
    return (d.getMonth() + 1) < startMonth ? y - 1 : y;
  }
  return y;
}

function taxMaxYear(now) {
  const d = now || new Date();
  const y = d.getFullYear();
  if (TAX_FISCAL.assessment_basis === "preceding") return y + 1;
  if (TAX_FISCAL.label_format === "split") {
    const startMonth = Number((TAX_FISCAL.start_mm_dd || "04-01").slice(0, 2)) || 4;
    return (d.getMonth() + 1) < startMonth ? y - 1 : y;
  }
  return y;
}

function taxDateInYear(isoDate, year) {
  const s = String(isoDate || "");
  if (TAX_FISCAL.assessment_basis === "preceding") return s.startsWith(`${year - 1}-`);
  if (TAX_FISCAL.label_format === "split") {
    const start = `${year}-${TAX_FISCAL.start_mm_dd || "04-01"}`;
    const end = `${year + 1}-${TAX_FISCAL.end_mm_dd || "03-31"}`;
    return s >= start && s <= end;
  }
  return s.startsWith(`${year}-`);
}

function taxMonthInYear(isoMonth, year) {
  const s = String(isoMonth || "");
  if (TAX_FISCAL.assessment_basis === "preceding") return s.startsWith(`${year - 1}-`);
  if (TAX_FISCAL.label_format === "split") {
    const startM = `${year}-${(TAX_FISCAL.start_mm_dd || "04-01").slice(0, 2)}`;
    const endM = `${year + 1}-${(TAX_FISCAL.end_mm_dd || "03-31").slice(0, 2)}`;
    return s >= startM && s <= endM;
  }
  return s.startsWith(`${year}-`);
}

function taxDateToYear(isoDate) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(isoDate || ""));
  if (!m) return taxYear();
  const y = Number(m[1]);
  const md = `${m[2]}-${m[3]}`;
  if (TAX_FISCAL.assessment_basis === "preceding") return y + 1;
  if (TAX_FISCAL.label_format === "split" && md < (TAX_FISCAL.start_mm_dd || "04-01")) return y - 1;
  return y;
}

// Malaysia's words in the app's language ("YA" is "TT" in Malay). A custom
// rules file's own `terms` still win.
function taxTermsLocal() {
  return { year: tr("YA"), pension: tr("EPF"), rebate: tr("rebate"), authority: "LHDN", withholding: "PCB", filing: "e-Filing" };
}

function taxInitialPackCode() {
  return typeof taxDefaultPackCode === "function" ? taxDefaultPackCode() : "MYS";
}

function taxResolveBuiltIn(packCode) {
  const c = (packCode && TAX_PACK_SET.has(String(packCode).toUpperCase()))
    ? String(packCode).toUpperCase()
    : taxInitialPackCode();
  const raw = typeof taxPackRaw === "function" ? taxPackRaw(c) : TAX_BUILTIN;
  return { code: c, data: raw || TAX_BUILTIN };
}

const _bootPack = taxResolveBuiltIn("");
taxLoadRules(_bootPack.data, false, _bootPack.code);

// A new language: rebuild the names and words, then the page.
window.addEventListener("duitful:lang", () => { taxLoadRules(TAX_SCHEDULE, TAX_CUSTOM, TAX_PACK_CODE); });

/* ---------- country words and money ---------- */

// "e-Filing opens", capitalised for the start of a title when asked.
function taxFilingName(capital) {
  const f = TAX_TERMS.filing;
  return capital ? f.charAt(0).toUpperCase() + f.slice(1) : f;
}

// Limits are public whole amounts: "RM 10,000", "S$80,000", "HK$145,000", "£12,570".
// Not hidden in privacy mode, and in the rules' currency.
function taxWhole(n) {
  const v = Math.round(Number(n) || 0);
  const cur = TAX_CURRENCY || (typeof currentCurrency === "function" ? currentCurrency() : "MYR");
  if (cur === "MYR") return `RM ${v.toLocaleString("en-MY")}`;
  try {
    return new Intl.NumberFormat(typeof currencyLocale === "function" ? currencyLocale() : undefined,
      { style: "currency", currency: cur, maximumFractionDigits: 0 }).format(v);
  } catch { return `${v.toLocaleString()} ${cur}`; }
}

/* ---------- custom rules: check, store, apply ---------- */

const TAX_RULES_MAX_BYTES = 400 * 1024;
// Scanned receipts kept for tax (see taxKeepScanReceipt): ~150 KB each, so
// about 40 MB at most.
const TAX_SCAN_KEEP_MAX = 250;

// ISO 3166-1 alpha-3 country codes, for a rules file's optional
// "country_code" (MYS, SGP, GBR).
const TAX_ISO3 = new Set("ABW AFG AGO AIA ALA ALB AND ARE ARG ARM ASM ATA ATF ATG AUS AUT AZE BDI BEL BEN BES BFA BGD BGR BHR BHS BIH BLM BLR BLZ BMU BOL BRA BRB BRN BTN BVT BWA CAF CAN CCK CHE CHL CHN CIV CMR COD COG COK COL COM CPV CRI CUB CUW CXR CYM CYP CZE DEU DJI DMA DNK DOM DZA ECU EGY ERI ESH ESP EST ETH FIN FJI FLK FRA FRO FSM GAB GBR GEO GGY GHA GIB GIN GLP GMB GNB GNQ GRC GRD GRL GTM GUF GUM GUY HKG HMD HND HRV HTI HUN IDN IMN IND IOT IRL IRN IRQ ISL ISR ITA JAM JEY JOR JPN KAZ KEN KGZ KHM KIR KNA KOR KWT LAO LBN LBR LBY LCA LIE LKA LSO LTU LUX LVA MAC MAF MAR MCO MDA MDG MDV MEX MHL MKD MLI MLT MMR MNE MNG MNP MOZ MRT MSR MTQ MUS MWI MYS MYT NAM NCL NER NFK NGA NIC NIU NLD NOR NPL NRU NZL OMN PAK PAN PCN PER PHL PLW PNG POL PRI PRK PRT PRY PSE PYF QAT REU ROU RUS RWA SAU SDN SEN SGP SGS SHN SJM SLB SLE SLV SMR SOM SPM SRB SSD STP SUR SVK SVN SWE SWZ SXM SYC SYR TCA TCD TGO THA TJK TKL TKM TLS TON TTO TUN TUR TUV TWN TZA UGA UKR UMI URY USA UZB VAT VCT VEN VGB VIR VNM VUT WLF WSM YEM ZAF ZMB ZWE".split(" "));

// The format is Duitful's own schedule (tax-data.js). For other countries
// the ringgit-flavoured key names have plain twins, so a file can say
// `limit_2026` instead of `limit_ya_2026_myr`, `limit` instead of
// `limit_myr`, `tax_by_year` and `filing_by_year`. This rewrites them to the
// built-in names so one engine reads both.
function taxNormaliseRules(raw) {
  const data = JSON.parse(JSON.stringify(raw));
  const fixLimits = (o) => {
    if (!o || typeof o !== "object") return;
    for (const k of Object.keys(o)) {
      const m = /^limit_(?:ya_)?(\d{4})(?:_[a-z]{3})?$/i.exec(k);
      if (m && k !== `limit_ya_${m[1]}_myr`) { o[`limit_ya_${m[1]}_myr`] = o[k]; delete o[k]; }
    }
    if (o.limit !== undefined && o.limit_myr === undefined) { o.limit_myr = o.limit; delete o.limit; }
  };
  if (data.tax_by_year && !data.income_tax_by_ya) { data.income_tax_by_ya = data.tax_by_year; delete data.tax_by_year; }
  if (data.filing_by_year && !data.filing_by_ya) { data.filing_by_ya = data.filing_by_year; delete data.filing_by_year; }
  for (const cat of Array.isArray(data.tax_relief_categories) ? data.tax_relief_categories : []) {
    for (const item of (cat && Array.isArray(cat.items)) ? cat.items : []) {
      fixLimits(item);
      for (const sub of Array.isArray(item && item.sub_limits) ? item.sub_limits : []) fixLimits(sub);
    }
  }
  if (typeof data.currency === "string") data.currency = data.currency.trim().toUpperCase();
  if (typeof data.country_code === "string") data.country_code = data.country_code.trim().toUpperCase();
  return data;
}

// Parse and check a rules file. { ok, data, problems } — problems are
// sentences a person (or their AI) can fix.
function taxCheckRules(text) {
  if (typeof text !== "string" || !text.trim()) return { ok: false, problems: ["The file is empty."] };
  if (text.length > TAX_RULES_MAX_BYTES) return { ok: false, problems: [`The file is over ${Math.round(TAX_RULES_MAX_BYTES / 1024)} KB. Tax rules are usually under 60 KB.`] };
  let raw;
  // Accept a pasted tax-data.js too: take the object after `=`.
  const body = text.trim().replace(/^[\s\S]*const\s+TAX_DATA\s*=\s*/, "").replace(/;\s*$/, "");
  try { raw = JSON.parse(body); } catch (e) { return { ok: false, problems: [`It isn't valid JSON: ${e.message}`] }; }
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return { ok: false, problems: ["The top level must be an object { … }."] };
  const data = taxNormaliseRules(raw);
  const problems = [];
  if (!/^[A-Z]{3}$/.test(data.currency || "")) problems.push('Add "currency": the 3-letter code the amounts are in, e.g. "SGD" or "GBP".');
  else { try { new Intl.NumberFormat("en", { style: "currency", currency: data.currency }); } catch { problems.push(`"${data.currency}" isn't a currency code.`); } }
  if (data.country_code !== undefined && !TAX_ISO3.has(data.country_code)) problems.push(`"country_code" must be the ISO 3166-1 three-letter code, e.g. "MYS" or "SGP".`);
  if (data.terms !== undefined && (typeof data.terms !== "object" || Array.isArray(data.terms))) problems.push('"terms" must be an object of words, e.g. { "withholding": "PAYE" }.');
  problems.push(...taxStructureProblems(data));
  return problems.length ? { ok: false, problems } : { ok: true, data, problems: [] };
}

// Make the active rules match the vault: the person's own custom JSON if saved,
// else explicit state.tax.pack, else auto-detected from regionCountry() → GLOBAL.
let _taxRulesFrom = undefined;
let _taxPackFrom = undefined;
let _taxAutoPackFrom = undefined;
function taxSyncRules() {
  const own = (typeof state !== "undefined" && state && state.tax && state.tax.rules) || null;
  const pack = (typeof state !== "undefined" && state && state.tax && typeof state.tax.pack === "string" && TAX_PACK_SET.has(state.tax.pack.toUpperCase()))
    ? state.tax.pack.toUpperCase() : "";
  const autoPack = taxInitialPackCode();
  if (own === _taxRulesFrom && pack === _taxPackFrom && (own || pack || autoPack === _taxAutoPackFrom)) return;
  _taxRulesFrom = own;
  _taxPackFrom = pack;
  _taxAutoPackFrom = autoPack;
  if (own) {
    const checked = taxCheckRules(JSON.stringify(own));
    if (checked.ok) { taxLoadRules(checked.data, true, "CUSTOM"); return; }
    console.error("Saved tax rules no longer check out; falling back to built-in pack:", checked.problems);
  }
  const resolved = taxResolveBuiltIn(pack);
  taxLoadRules(resolved.data, false, resolved.code);
}

function taxVaultMode() {
  taxSyncRules();
  return TAX_OK && TAX_MODE === "vault_only";
}

// Tax estimator runs when a country pack (or custom rules) is loaded and the
// vault keeps its books in the rules' currency. Global Receipt Vault has no bands.
function taxReady() {
  taxSyncRules();
  return TAX_OK && TAX_MODE !== "vault_only" && (typeof currentCurrency !== "function" || currentCurrency() === TAX_CURRENCY);
}

// The value a `limit_ya_<year>_myr` set gives for `year`: that year's key, else
// the nearest EARLIER year's, else (a year before the whole schedule) the
// first. null = no relief that year.
function taxResolveLimit(obj, year) {
  const ys = taxLimitYears(obj);
  if (!ys.length) return undefined;
  const earlier = ys.filter((y) => y <= year);
  const y = earlier.length ? earlier[earlier.length - 1] : (year < TAX_YEAR_MIN ? ys[0] : null);
  if (y == null) return null;
  const v = obj[`limit_ya_${y}_myr`];
  return typeof v === "number" ? v : null;
}

function taxSubCap(sub, year) {
  const resolved = taxResolveLimit(sub, year);
  if (resolved !== undefined) return resolved;
  if (sub.since_ya && year < sub.since_ya) return null;
  if (sub.until_ya && year > sub.until_ya) return null;
  return typeof sub.limit_myr === "number" ? sub.limit_myr : null;
}

// The claimable reliefs in force for a year, with that year's caps resolved.
// Automatic reliefs (individual, spouse, children …) are not claims and are
// not in this list — see taxAutoAmounts.
function taxReliefsFor(year) {
  const y = year || taxDefaultYear();
  if (taxYearCache[y]) return taxYearCache[y];
  const out = [];
  for (const c of TAX_CATALOG) {
    if (c.auto) continue;
    const cap = taxResolveLimit(c.item, y);
    if (!(cap > 0)) continue;
    const subs = c.subs.map((x) => ({ id: x.id, label: x.label, keywords: x.keywords, cap: taxSubCap(x.sub, y) })).filter((x) => x.cap > 0);
    out.push({
      id: c.id, code: c.code, label: c.label, hint: c.hint, common: c.common, employeeEpf: c.employeeEpf,
      pctOfIncomeCap: c.pctOfIncomeCap, deductionMultiplier: c.deductionMultiplier,
      countsTowardOverallCap: c.countsTowardOverallCap, perUnit: c.perUnit,
      keywords: c.keywords, cap, subs, info: c.item,
    });
  }
  return (taxYearCache[y] = out);
}

// Any year, for labels and for validating a stored claim.
function taxRelief(id) {
  const c = TAX_CATALOG.find((x) => x.id === id && !x.auto);
  return c ? { id: c.id, label: c.label, subs: c.subs } : null;
}
function taxReliefFor(year, id) { return taxReliefsFor(year).find((r) => r.id === id) || null; }

// Reliefs given without a receipt, in pack currency each, for a year.
function taxAutoAmounts(year) {
  const out = {};
  for (const c of TAX_CATALOG) if (c.auto) out[c.auto] = Math.max(0, taxResolveLimit(c.item, year) || 0);
  return out;
}

// Rate bands + optional two-tier standard rate + rebate + tax reduction for a year.
function taxIncomeTaxFor(year) {
  const tax = TAX_SCHEDULE.income_tax_by_ya;
  const ys = Object.keys(tax).map(Number).sort((a, b) => a - b);
  const earlier = ys.filter((y) => y <= year);
  const t = tax[String(earlier.length ? earlier[earlier.length - 1] : ys[0])];
  return {
    bands: t.bands.map((b) => [b.up_to === null ? Infinity : b.up_to, b.rate]),
    standardBands: Array.isArray(t.standard_rate_bands)
      ? t.standard_rate_bands.map((b) => [b.up_to === null ? Infinity : b.up_to, b.rate])
      : null,
    rebate: t.rebate ? t.rebate.amount : 0,
    rebateLimit: t.rebate ? t.rebate.chargeable_income_up_to : 0,
    reduction: t.tax_reduction && typeof t.tax_reduction === "object"
      ? { pct: Number(t.tax_reduction.pct) || 0, cap: Number(t.tax_reduction.cap) || 0 }
      : null,
  };
}

// The dates the app works to for tax year `year` (see filing_by_ya in pack data).
function taxFilingFor(year) {
  const all = (TAX_OK && TAX_SCHEDULE.filing_by_ya) || {};
  const ys = Object.keys(all).map(Number).sort((a, b) => a - b);
  const earlier = ys.filter((y) => y <= year);
  const f = { november_check: "11-15", final_check: "02-20", efiling_opens: "03-01", deadline: "05-15",
    deadline_note: "", keep_records_years: 7,
    ...(ys.length ? all[String(earlier.length ? earlier[earlier.length - 1] : ys[0])] : {}) };
  const at = (y, md, h = 9) => new Date(y, Number(md.slice(0, 2)) - 1, Number(md.slice(3, 5)), h, 0, 0);
  const basisYear = TAX_FISCAL.assessment_basis === "preceding" ? year - 1 : year;
  const filingYear = basisYear + 1;
  return {
    novCheck: at(TAX_FISCAL.label_format === "split" ? filingYear : basisYear, f.november_check),
    finalCheck: at(filingYear, f.final_check),
    efilingOpens: at(filingYear, f.efiling_opens),
    deadline: at(filingYear, f.deadline, 23),
    deadlineNote: f.deadline_note || "",
    keepYears: Number(f.keep_records_years) || 7,
  };
}

function taxDateLabel(d) {
  return d.toLocaleDateString((window.I18N && window.I18N.locale()) || "en-MY", { day: "numeric", month: "short", year: "numeric" });
}

// Most specific first: "parents' clinic" must reach `medparents` before the
// plain `medical` rule sees the word "clinic". Matched against
// "category note", lowercased. A suggestion only — the person confirms it.
const TAX_RULES = [
  ["breastfeeding", /breast\s?pump|breastfeed|pam susu/],
  ["ev", /\bev\s?(charg|wallbox)|chargev|jomcharge|gentari|food waste|composter|\bcctv\b/],
  ["childcare", /\b(taska|tadika|kindergarten|childcare|child care|nursery|daycare)\b/],
  ["sspn", /\bsspn\b/],
  ["prs", /\bprs\b|private retirement|deferred annuity/],
  ["epf", /\bkwsp\b|\bepf\b|i-?saraan/],
  ["socso", /\b(socso|perkeso|eis|lindung (24|kendiri))\b/],
  ["housing", /(housing|home|mortgage) (loan )?interest|faedah (pinjaman )?(rumah|perumahan)/],
  ["supporting", /wheelchair|hearing aid|prosthe|orthop[a]?edic|dialysis machine|kerusi roda/],
  ["learning", /\b(autism|adhd|dyslexia|down syndrome|speech therapy|occupational therapy|early intervention)\b/],
  ["insurance", /medical (card|insurance|plan)|education (plan|insurance)|kad perubatan|insurans perubatan/],
  ["lifeins", /life (insurance|takaful)|insurans hayat|takaful (keluarga|family|hayat)|\b(aia|prudential|great eastern)\b/],
  ["medparents", /\b(parents?|mother|father|mum|mom|dad|mak|ayah|ibu|bapa)\b.*\b(clinic|klinik|hospital|medical|doctor|doktor|dental|treatment|nursing|carer)\b|\b(clinic|klinik|hospital|medical|doctor|doktor|dental|treatment|nursing|carer)\b.*\b(parents?|mother|father|mum|mom|dad|mak|ayah|ibu|bapa)\b/],
  ["medical", /\b(hospital|clinic|klinik|medical|doctor|doktor|dental|dentist|check-?up|vaccin\w*|fertility|ivf|specialist|surgery|postnatal|confinement|pantang|psychiatrist|psychologist|counsell?ing)\b/],
  ["education", /\b(university|universiti|college|diploma|degree|masters?|mba|tvet|tuition fee|course fee|yuran)\b/],
  ["sports", /\b(gym|fitness|badminton|futsal|yoga|pilates|swimming|decathlon|marathon|sports?|racket|racquet|treadmill|golf|running shoes|kasut sukan)\b/],
  ["tourism", /\b(museum|muzium|theme park|national park|taman negara|heritage site|tourist attraction|cultural (show|performance))\b/],
  ["lifestyle", /\b(lifestyle|books?|buku|popular|mph|kinokuniya|laptop|macbook|ipad|tablet|smartphone|iphone|handphone|unifi|time fibre|maxis fibre|internet|broadband|wifi|udemy|coursera|course|kursus|magazine|newspaper|chatgpt|claude|midjourney|copilot|pet adoption|pet shelter|vets?|veterinary)\b/],
];

// `year` matters because the schedule changes: a relief can end, merge or arrive.
function taxSuggestRelief(category, note, year) {
  const text = `${category || ""} ${note || ""}`.toLowerCase();
  if (!text.trim() || TAX_MODE === "vault_only") return null;
  const live = taxReliefsFor(year || taxDefaultYear());
  const has = (id) => live.some((r) => r.id === id);
  // The word lists above are Malaysian; other packs and custom rules bring their own `app.keywords`.
  for (const [id, re] of (!TAX_CUSTOM && TAX_PACK_CODE === "MYS") ? TAX_RULES : []) {
    if (!re.test(text)) continue;
    // A relief a Budget folded into another one (breastfeeding → Medical).
    if (id === "breastfeeding" && !has(id)) return has("medical") ? "medical" : null;
    if (has(id)) return id;
  }
  // Reliefs with their own `app.keywords` (SGP, HKG, custom rules, or new MY Budget items).
  for (const r of live) if (r.keywords && r.keywords.test(text)) return r.id;
  return null;
}

/* ---------- on-device AI for relief matching ----------
   The keyword rules above miss shop names ("MPH", "Klinik Dr Tan", Malay and
   Chinese names). For a spend they miss, the phone's own model (Android:
   Gemini Nano through DuitfulKit.aiReadAlert, the same call statement
   suggestions use; iPhone's kit has no such method, the web none at all) may
   pick one relief from the list sent with it. The answer counts only if it
   is exactly one of those names, which are reliefs tax-data.js has for that
   year; anything else is dropped. The amount is always the entry's own, and
   nothing is claimed without a yes in the review. Results are kept per entry
   (state.tax.aiMatch, with the words they were asked about) so the same
   spend is never asked twice. Behind aiAllowed(); Malaysian rules only. */
const TAX_AI_NAMES = {
  medical: "Medical, clinic, pharmacy, dental",
  medparents: "Parents' medical care",
  lifestyle: "Books, gadgets, internet",
  sports: "Sports and gym",
  education: "Own education fees",
  childcare: "Childcare, kindergarten",
  ev: "EV charging",
  tourism: "Tourist attractions",
  insurance: "Medical insurance",
  lifeins: "Life insurance, takaful",
  supporting: "Disability equipment",
  breastfeeding: "Breastfeeding equipment",
};
const TAX_AI_BATCH = 8;
const TAX_AI_KEEP = 600;
const TAX_AI_TIMEOUT_MS = 5000;
let taxAiBusy = false;
const taxAiTried = new Set();

const taxAiWords = (e) => `${String(e.note || "").trim()}|${String(e.category || "").trim()}`.toLowerCase().slice(0, 200);
// The phone's own model (Android's Gemini Nano through aiReadAlert).
function taxAiDeviceOn() {
  return !TAX_CUSTOM && TAX_PACK_CODE === "MYS" && typeof aiAllowed === "function" && aiAllowed() && typeof isNative === "function" && isNative();
}
/* Kira AI+ (1.108.0): the same finder on iPhone and the web, and on an
   Android phone without the on-device model — task tax-match, one call for
   up to 8 spends, only their words (note + category, no amounts). Malaysian
   rules only, a cloud tier that is switched on. */
function taxAiCloudOn() {
  return !TAX_CUSTOM && TAX_PACK_CODE === "MYS" && typeof aiRetryAllowed === "function" && aiRetryAllowed() && typeof aiCloudTaxMatch === "function";
}
function taxAiOn() { return taxAiDeviceOn() || taxAiCloudOn(); }
// The reliefs the model may choose from in `year`, as name → id.
function taxAiChoices(year) {
  const live = new Set(taxReliefsFor(year).map((r) => r.id));
  return Object.fromEntries(Object.entries(TAX_AI_NAMES).filter(([id]) => live.has(id)).map(([id, n]) => [n, id]));
}
// A kept AI match for this spend, if it still stands: same words, a relief
// that exists that year, AI still allowed.
function taxAiRelief(e, year) {
  if (!taxAiOn()) return null;
  const hit = (taxState().aiMatch || {})[e.id];
  if (!hit || !hit.r || hit.k !== taxAiWords(e)) return null;
  return taxReliefsFor(year).some((r) => r.id === hit.r) ? hit.r : null;
}
function taxAiSuggested(e, relief, year) {
  return !!e && !taxSuggestRelief(e.category, e.note, year) && taxAiRelief(e, year) === relief;
}
// Who suggested it: "cloud" (Kira AI+) or "" (the phone's own AI).
function taxAiSource(e) {
  const hit = e && (taxState().aiMatch || {})[e.id];
  return hit && hit.s === "cloud" ? "cloud" : "";
}
function taxAiTagText(e) {
  return taxAiSource(e) === "cloud" ? tr("Suggested by Kira AI+") : tr("Suggested by your phone's AI");
}

// Spends the keywords miss and nobody has decided about or asked the model
// about. New spending (since deltaSince) first, so an import never floods.
function taxAiCandidates(now) {
  const t = taxState();
  const years = new Set([...taxOpenYears(now), taxYear()]);
  const decided = new Set(t.claims.map((c) => c.entryId).filter(Boolean).concat(t.skipped));
  const asked = t.aiMatch || {};
  const since = t.deltaSince || 0;
  const out = [];
  for (const e of state.dailyExpenses || []) {
    const year = taxDateToYear(e.date);
    if ((e.kind || "expense") !== "expense" || !years.has(year) || decided.has(e.id) || taxAiTried.has(e.id)) continue;
    if (!String(e.note || "").trim() && !String(e.category || "").trim()) continue;
    if (asked[e.id] && asked[e.id].k === taxAiWords(e)) continue;
    if (taxSuggestRelief(e.category, e.note, year)) continue;
    out.push(e);
  }
  const fresh = (e) => (Number(e.createdAt) >= since ? 1 : 0);
  return out.sort((a, b) => fresh(b) - fresh(a) || (a.date < b.date ? 1 : -1)).slice(0, TAX_AI_BATCH);
}

// One batch; resolves how many new matches it found. Failures change nothing.
async function taxAiMatchRun(now, opts) {
  if (taxAiBusy || !taxAiOn() || !taxReady()) return 0;
  const list = taxAiCandidates(now || new Date());
  if (!list.length) return 0;
  taxAiBusy = true;
  let found = 0;
  let batch = null;
  try {
    const kit = taxAiDeviceOn() && typeof captureAiKit === "function" ? await captureAiKit() : null;
    if (!kit) return await taxAiCloudRun(list, opts);
    const t = taxState();
    if (!t.aiMatch) t.aiMatch = {};
    // More than one spend is a batch: the badge fills as answers land (and,
    // for "Review my year", the sheet shows the bar). In the background it
    // waits for the app to come back; spends already answered are cached.
    batch = list.length > 1 && typeof aiBatchStart === "function"
      ? aiBatchStart({ label: "Checking tax relief", say: "AI is checking tax relief", total: list.length, overlay: !!(opts && opts.overlay), minimise: false }) : null;
    let k = 0;
    for (const e of list) {
      if (batch) aiBatchStep(batch, k);
      k++;
      if (typeof aiUntilForeground === "function") await aiUntilForeground();
      taxAiTried.add(e.id);
      const year = taxDateToYear(e.date);
      const choices = taxAiChoices(year);
      const names = Object.keys(choices);
      if (!names.length) continue;
      const text = `Spending: ${String(e.note || "").slice(0, 120)}${e.category ? ` (category: ${String(e.category).slice(0, 40)})` : ""}. Which Malaysian tax relief group is this shop or spend most likely in? Use "" if none.`;
      let reply = null;
      // Automatic runs only move the header badge; "Review my year" (opts.overlay) shows the sheet.
      const ask = () => withTimeout(kit.aiReadAlert({ text, categories: names }), TAX_AI_TIMEOUT_MS);
      const think = typeof withAiThinking === "function"
        ? (fn) => withAiThinking(fn, opts && opts.overlay && !batch ? { overlay: true, label: "Checking tax relief" } : undefined) : (fn) => fn();
      try { reply = parseAiAlertReply(await think(ask)); } catch { reply = null; }
      if (!reply) continue;                       // not cached: may be asked again another day
      const name = aiCategoryIn(reply.category, names);
      const r = name && !reply.promo ? choices[name] : "";
      t.aiMatch[e.id] = { r, k: taxAiWords(e) };
      if (r) found++;
    }
    const ids = Object.keys(t.aiMatch);
    if (ids.length > TAX_AI_KEEP) for (const id of ids.slice(0, ids.length - TAX_AI_KEEP)) delete t.aiMatch[id];
    save();
  } finally {
    taxAiBusy = false;
    if (batch) { aiBatchStep(batch, batch.total); aiBatchEnd(batch); }
  }
  return found;
}

/* The Kira AI+ path: one call for the batch. Automatic checks use it only
   once the "tax" preview has been accepted (so no sheet ever pops up on its
   own); "Review my year" (opts.overlay) may ask. A failed call (offline, at
   the cap, preview declined) caches nothing and changes nothing. */
async function taxAiCloudRun(list, opts) {
  if (!taxAiCloudOn()) return 0;
  const overlay = !!(opts && opts.overlay);
  if (!overlay && !(state.aiPlusPreviewedKinds && state.aiPlusPreviewedKinds.tax)) return 0;
  const t = taxState();
  if (!t.aiMatch) t.aiMatch = {};
  // Each year's own relief names; a batch spanning two years asks per year.
  const byYear = new Map();
  for (const e of list) {
    const y = taxDateToYear(e.date);
    if (!byYear.has(y)) byYear.set(y, []);
    byYear.get(y).push(e);
  }
  let found = 0;
  for (const [year, spends] of byYear) {
    const choices = taxAiChoices(year);
    const names = Object.keys(choices);
    if (!names.length) continue;
    const items = spends.map((e) => ({
      id: String(e.id),
      text: `${String(e.note || "").slice(0, 120)}${e.category ? ` (category: ${String(e.category).slice(0, 40)})` : ""}`.trim(),
    }));
    for (const e of spends) taxAiTried.add(e.id);
    let res = null;
    try { res = await aiCloudTaxMatch({ items, choices: names }, { overlay }); } catch { res = null; }
    if (!res || !Array.isArray(res.matches)) continue;
    for (const m of res.matches) {
      const e = spends.find((x) => String(x.id) === m.id);
      if (!e) continue;
      const r = m.relief && choices[m.relief] ? choices[m.relief] : "";
      t.aiMatch[e.id] = { r, k: taxAiWords(e), s: "cloud" };
      if (r) found++;
    }
  }
  const ids = Object.keys(t.aiMatch);
  if (ids.length > TAX_AI_KEEP) for (const id of ids.slice(0, ids.length - TAX_AI_KEEP)) delete t.aiMatch[id];
  save();
  return found;
}

// Within a relief, which sub-limit does the wording point at? "" = none / unsure.
const TAX_SUB_RULES = {
  medical: [
    ["postnatal", /postnatal|confinement|pantang/], ["breastfeeding", /breast/],
    ["fertility", /fertility|\bivf\b|\biui\b|\bicsi\b/], ["dental", /dental|dentist|\bgigi\b/],
    ["vaccine", /vaccin/], ["checkup", /check-?up|screening|mental|psych|counsel|test kit/],
  ],
  medparents: [["checkup", /check-?up|screening|vaccin/]],
  lifestyle: [["ai", /chatgpt|claude|midjourney|copilot|\bai\b/], ["pet", /\bpet\b|\bvets?\b|veterinar/]],
  sports: [["shoes", /shoes|kasut/]],
  education: [["tvet", /tvet/], ["upskill", /course|kursus|upskill/]],
  socso: [["voluntary", /lindung/]],
};
function taxSuggestSub(relief, category, note, year) {
  const text = `${category || ""} ${note || ""}`.toLowerCase();
  const y = year || taxDefaultYear();
  const valid = (taxReliefFor(y, relief) || { subs: [] }).subs.map((x) => x.id);
  for (const [id, re] of ((!TAX_CUSTOM && TAX_PACK_CODE === "MYS") ? TAX_SUB_RULES[relief] : null) || []) if (re.test(text) && valid.includes(id)) return id;
  const r = taxReliefFor(y, relief);
  for (const x of (r && r.subs) || []) if (x.keywords && x.keywords.test(text)) return x.id;
  return "";
}

/* ---------- shape ---------- */

const emptyTax = () => ({
  enabled: false,
  pack: "",              // "" = auto by region, or "MYS" | "SGP" | "HKG" | "GLOBAL"
  year: 0,               // tracked tax year; 0 = follow the calendar
  spouse: false,         // spouse with no income
  children: 0,           // children under 18
  childrenPre: 0,        // 18+, full-time pre-university or diploma (or HK newborn extra)
  childrenTertiary: 0,   // 18+, full-time degree or higher
  disabledChildren: 0,   // registered disabled children
  disabledSelf: false,
  disabledSpouse: false,
  figures: {},           // { "2026": { pcb, epf, income } } — typed per year
  claims: [],            // see coerceTaxClaim
  skipped: [],           // expense ids the person said "not tax" to
  hintSeen: false,       // one-time "this looks deductible" nudge while off
  introSeen: false,      // Home's one-off "tax is here" card was dismissed or acted on
  introDays: [],         // days that card was on screen (it retires itself after a few)
  nudges: {},            // { "2026-nov": ms, "2026-final": ms } — season cards done, for people not tracking
  deltaSince: 0,         // ms: spending created after this is "new" (0 = set on first check)
  prompted: [],          // expense ids already asked about as new spending
  aiMatch: {},           // AI relief matches per expense id (taxAiMatchRun; s:"cloud" = Kira AI+)
  reviews: {},           // { "2026-nov": ms, "2026-final": ms } — seasonal checks done
  rules: null,           // the person's own country's rules (tax-data.js format), or null = built-in
});

function coerceTaxClaim(raw) {
  const c = raw && typeof raw === "object" ? raw : {};
  const amount = Number(c.amount);
  if (!taxRelief(c.relief) || !Number.isFinite(amount) || amount <= 0) return null;
  return {
    id: typeof c.id === "string" && c.id ? c.id : uid(),
    entryId: typeof c.entryId === "string" ? c.entryId : "",
    relief: c.relief,
    sub: typeof c.sub === "string" && (taxRelief(c.relief).subs || []).some((x) => x.id === c.sub) ? c.sub : "",
    amount: Math.round(amount * 100) / 100,
    date: typeof c.date === "string" && /^\d{4}-\d{2}-\d{2}$/.test(c.date) ? c.date : todayISO(),
    note: typeof c.note === "string" ? c.note.slice(0, 120) : "",
    receiptId: typeof c.receiptId === "string" ? c.receiptId : "",
    // Supporting documents beyond the receipt (doctor's letter, statement…).
    docIds: (Array.isArray(c.docIds) ? c.docIds : []).filter((x) => typeof x === "string" && x).slice(0, 10),
  };
}

function coerceTax(raw) {
  const t = raw && typeof raw === "object" ? raw : {};
  // Claims are checked against the reliefs they were made under, so the
  // vault's own rules (or selected country pack) go in force before claims are read.
  let rules = null;
  if (t.rules && typeof t.rules === "object") {
    const checked = taxCheckRules(JSON.stringify(t.rules));
    if (checked.ok) rules = checked.data;
  }
  const pack = (typeof t.pack === "string" && TAX_PACK_SET.has(t.pack.toUpperCase())) ? t.pack.toUpperCase() : "";
  if (rules) {
    taxLoadRules(rules, true, "CUSTOM");
  } else {
    const resolved = taxResolveBuiltIn(pack);
    taxLoadRules(resolved.data, false, resolved.code);
  }
  _taxRulesFrom = rules;
  _taxPackFrom = pack;
  _taxAutoPackFrom = taxInitialPackCode();
  const num = (v) => (Number.isFinite(Number(v)) && Number(v) >= 0 ? Number(v) : 0);
  const figures = {};
  if (t.figures && typeof t.figures === "object") {
    for (const [y, f] of Object.entries(t.figures)) {
      if (!/^\d{4}$/.test(y) || !f || typeof f !== "object") continue;
      figures[y] = { pcb: num(f.pcb), epf: num(f.epf), income: num(f.income) };
    }
  }
  return {
    enabled: !!t.enabled,
    pack,
    year: /^\d{4}$/.test(String(t.year)) ? Number(t.year) : 0,
    spouse: !!t.spouse,
    children: Math.min(20, Math.round(num(t.children))),
    childrenPre: Math.min(20, Math.round(num(t.childrenPre))),
    childrenTertiary: Math.min(20, Math.round(num(t.childrenTertiary))),
    disabledChildren: Math.min(20, Math.round(num(t.disabledChildren))),
    disabledSelf: !!t.disabledSelf,
    disabledSpouse: !!t.disabledSpouse,
    figures,
    claims: (Array.isArray(t.claims) ? t.claims : []).map(coerceTaxClaim).filter(Boolean),
    skipped: (Array.isArray(t.skipped) ? t.skipped : []).filter((x) => typeof x === "string").slice(-500),
    hintSeen: !!t.hintSeen,
    introSeen: !!t.introSeen,
    introDays: (Array.isArray(t.introDays) ? t.introDays : []).filter((x) => /^\d{4}-\d{2}-\d{2}$/.test(String(x))).slice(-10),
    nudges: t.nudges && typeof t.nudges === "object"
      ? Object.fromEntries(Object.entries(t.nudges).filter(([k, v]) => /^\d{4}-(nov|final)$/.test(k) && Number.isFinite(Number(v))))
      : {},
    deltaSince: Number.isFinite(Number(t.deltaSince)) ? Number(t.deltaSince) : 0,
    prompted: (Array.isArray(t.prompted) ? t.prompted : []).filter((x) => typeof x === "string").slice(-500),
    reviews: t.reviews && typeof t.reviews === "object"
      ? Object.fromEntries(Object.entries(t.reviews).filter(([k, v]) => /^\d{4}-(nov|final)$/.test(k) && Number.isFinite(Number(v))))
      : {},
    // Every scanned receipt, kept encrypted on this phone (the receipt
    // vault) with the spend it became: {id: vault id, e: expense id, at}.
    scans: (Array.isArray(t.scans) ? t.scans : [])
      .filter((x) => x && typeof x.id === "string" && typeof x.e === "string")
      .map((x) => ({ id: x.id, e: x.e, at: Number(x.at) || 0 }))
      .slice(-TAX_SCAN_KEEP_MAX),
    // On-device AI relief matches: { entryId: { r: relief id or "", k: the words asked about } }.
    aiMatch: t.aiMatch && typeof t.aiMatch === "object"
      ? Object.fromEntries(Object.entries(t.aiMatch).filter(([k, v]) => typeof k === "string" && v && typeof v.r === "string" && typeof v.k === "string").slice(-TAX_AI_KEEP).map(([k, v]) => [k, v.s === "cloud" ? { r: v.r, k: v.k, s: "cloud" } : { r: v.r, k: v.k }]))
      : {},
    rules,
  };
}

function taxState() {
  if (!state.tax) state.tax = emptyTax();
  return state.tax;
}

function taxYear() {
  const y = taxState().year;
  return y || taxDefaultYear();
}

function taxFigures(year) {
  const t = taxState();
  return t.figures[String(year)] || { pcb: 0, epf: 0, income: 0 };
}

/* ---------- the maths (pure) ---------- */

function taxBandsCalc(amount, bands) {
  const c = Math.max(0, Number(amount) || 0);
  let tax = 0, lower = 0;
  for (const [upper, rate] of bands || []) {
    if (c > lower) tax += (Math.min(c, upper) - lower) * rate;
    lower = upper;
    if (c <= upper) break;
  }
  return Math.round(tax * 100) / 100;
}

function taxBandTax(chargeable, year) {
  return taxBandsCalc(chargeable, taxIncomeTaxFor(year || taxDefaultYear()).bands);
}

function taxMarginalRate(chargeable, year) {
  const c = Math.max(0, Number(chargeable) || 0);
  const bands = taxIncomeTaxFor(year || taxDefaultYear()).bands;
  for (const [upper, rate] of bands) if (c <= upper) return rate;
  return bands[bands.length - 1][1];
}

// Tax actually owed on chargeable income:
// - Progressive bands, optionally capped by two-tier standard rate (HKG) on netIncomeForStd
// - Minus rebate (e.g. MY RM400 <= RM35k)
// - Minus one-off Budget tax_reduction (e.g. HK 2025/26 100% capped at HK$3,000)
// - Minus zakat paid (MYS / packs with zakat_mode === "rebate" only)
function taxPayableFor(chargeable, zakat, year, netIncomeForStd) {
  const y = year || taxDefaultYear();
  const t = taxIncomeTaxFor(y);
  const progGross = taxBandsCalc(chargeable, t.bands);
  let gross = progGross;
  let usedStandardRate = false;
  if (t.standardBands && t.standardBands.length) {
    const stdBase = netIncomeForStd != null ? Math.max(0, Number(netIncomeForStd) || 0) : Math.max(0, Number(chargeable) || 0);
    const stdGross = taxBandsCalc(stdBase, t.standardBands);
    if (stdGross < progGross) {
      gross = stdGross;
      usedStandardRate = true;
    }
  }
  const rebate = (t.rebate > 0 && chargeable <= t.rebateLimit) ? Math.min(gross, t.rebate) : 0;
  const afterRebate = Math.max(0, gross - rebate);
  const reduction = (t.reduction && t.reduction.pct > 0 && t.reduction.cap > 0)
    ? Math.min(Math.round(afterRebate * t.reduction.pct * 100) / 100, t.reduction.cap)
    : 0;
  const afterReduction = Math.max(0, afterRebate - reduction);
  const zakatUsed = TAX_ZAKAT_MODE === "rebate"
    ? Math.min(Math.max(0, Number(zakat) || 0), afterReduction)
    : 0;
  return {
    gross,
    progressiveGross: progGross,
    usedStandardRate,
    rebate,
    reduction,
    zakat: zakatUsed,
    payable: Math.max(0, Math.round((afterReduction - zakatUsed) * 100) / 100),
  };
}

/* inp: { year, income, spouse, children, childrenPre, childrenTertiary,
          disabledSelf, disabledSpouse, disabledChildren, epfPaid, pcb, zakat,
          claims: [{ relief, sub, amount }] }
   (claimsByRelief: { id: amount } is accepted in place of `claims`.) */
function taxEstimate(inp) {
  const year = inp.year || taxDefaultYear();
  const reliefs = taxReliefsFor(year);
  const list = Array.isArray(inp.claims)
    ? inp.claims
    : Object.entries(inp.claimsByRelief || {}).map(([relief, amount]) => ({ relief, sub: "", amount }));
  const n = (v) => Math.max(0, Math.round(Number(v) || 0));
  const income = Math.max(0, Number(inp.income) || 0);
  const A = taxAutoAmounts(year);
  const auto = (A.individual || 0)
    + (inp.spouse ? (A.spouse || 0) : 0)
    + (inp.disabledSelf ? (A.disabledSelf || 0) : 0)
    + (inp.disabledSpouse ? (A.disabledSpouse || 0) : 0)
    + n(inp.children) * (A.child || 0)
    + n(inp.childrenPre) * (A.childPre || 0)
    + n(inp.childrenTertiary) * (A.childTertiary || 0)
    + n(inp.disabledChildren) * (A.disabledChild || 0);

  const used = {};
  const deductible = {};
  const usedSub = {};
  const rawByRelief = {};
  let nonPctDeductions = 0;

  // Pass 1: standard reliefs (not percentage-of-income capped).
  for (const r of reliefs) {
    let general = 0;
    const subSum = {};
    for (const c of list) {
      if (c.relief !== r.id) continue;
      const amt = Math.max(0, Number(c.amount) || 0);
      if (c.sub && r.subs.some((x) => x.id === c.sub)) subSum[c.sub] = (subSum[c.sub] || 0) + amt;
      else general += amt;
    }
    let amt = general;
    for (const x of r.subs) {
      usedSub[`${r.id}:${x.id}`] = Math.min(x.cap, subSum[x.id] || 0);
      amt += usedSub[`${r.id}:${x.id}`];
    }
    if (r.employeeEpf) amt += Number(inp.epfPaid) || 0;
    rawByRelief[r.id] = Math.max(0, amt);
    if (!r.pctOfIncomeCap) {
      const mult = r.deductionMultiplier || 1;
      used[r.id] = mult > 1 ? Math.min(r.cap / mult, rawByRelief[r.id]) : Math.min(r.cap, rawByRelief[r.id]);
      deductible[r.id] = Math.round(Math.min(r.cap, rawByRelief[r.id] * mult) * 100) / 100;
      nonPctDeductions += deductible[r.id];
    }
  }

  // Pass 2: percentage-of-income capped reliefs (e.g. HKG 35% Approved Charity on Net Income).
  const netBeforePct = Math.max(0, income - nonPctDeductions);
  const effectiveCaps = {};
  for (const r of reliefs) {
    if (r.pctOfIncomeCap > 0) {
      const effCap = Math.round(Math.min(r.cap, netBeforePct * r.pctOfIncomeCap) * 100) / 100;
      effectiveCaps[r.id] = effCap;
      used[r.id] = Math.min(effCap, rawByRelief[r.id]);
      deductible[r.id] = Math.round(used[r.id] * (r.deductionMultiplier || 1) * 100) / 100;
    } else {
      effectiveCaps[r.id] = r.cap;
    }
  }

  // Overall personal relief cap (e.g. SGP S$80,000), while respecting items outside the cap (IPC 250% donations).
  let cappedClaimed = 0;
  let uncappedClaimed = 0;
  for (const r of reliefs) {
    if (r.countsTowardOverallCap === false) uncappedClaimed += deductible[r.id] || 0;
    else cappedClaimed += deductible[r.id] || 0;
  }

  const overallCap = TAX_OVERALL_CAP;
  let claimedTotal = Math.round((cappedClaimed + uncappedClaimed) * 100) / 100;
  let effectiveReliefs = auto + claimedTotal;
  let overallCapRoom = null;
  let overallCapHit = false;
  if (overallCap > 0) {
    const cappedUsed = auto + cappedClaimed;
    const cappedEffective = Math.min(overallCap, cappedUsed);
    overallCapRoom = Math.max(0, Math.round((overallCap - cappedUsed) * 100) / 100);
    overallCapHit = cappedUsed >= overallCap;
    effectiveReliefs = cappedEffective + uncappedClaimed;
    claimedTotal = Math.round((Math.max(0, cappedEffective - auto) + uncappedClaimed) * 100) / 100;
  }

  // What the employer-side reliefs alone would give — so "your claims saved
  // you X" is a real difference, not a guess.
  const epfRelief = reliefs.find((r) => r.employeeEpf);
  const epfOnly = epfRelief ? Math.min(epfRelief.cap, Math.max(0, Number(inp.epfPaid) || 0)) : 0;
  const baseEffective = overallCap > 0 ? Math.min(overallCap, auto + epfOnly) : (auto + epfOnly);
  const chargeableNoClaims = Math.max(0, income - baseEffective);
  const netIncomeNoClaims = Math.max(0, income - epfOnly);

  const netIncome = Math.max(0, Math.round((income - claimedTotal) * 100) / 100);
  const chargeable = Math.max(0, Math.round((income - effectiveReliefs) * 100) / 100);
  const zakat = TAX_ZAKAT_MODE === "rebate" ? (Number(inp.zakat) || 0) : 0;
  const t = taxPayableFor(chargeable, zakat, year, netIncome);
  const base = taxPayableFor(chargeableNoClaims, zakat, year, netIncomeNoClaims);
  const pcb = Math.max(0, Number(inp.pcb) || 0);

  const opportunities = [];
  for (const r of reliefs) {
    const effCap = effectiveCaps[r.id];
    const mult = r.deductionMultiplier || 1;
    let roomDed = Math.max(0, effCap - (deductible[r.id] || 0));
    if (overallCap > 0 && r.countsTowardOverallCap !== false) {
      roomDed = Math.min(roomDed, overallCapRoom);
    }
    if (roomDed <= 0) continue;
    const eligible = r.common || (used[r.id] || 0) > 0;
    if (!eligible) continue;
    const roomSpend = mult > 1 ? Math.round((roomDed / mult) * 100) / 100 : Math.round(roomDed * 100) / 100;
    const nextPayable = taxPayableFor(Math.max(0, chargeable - roomDed), zakat, year, Math.max(0, netIncome - roomDed)).payable;
    const saving = t.payable - nextPayable;
    opportunities.push({ id: r.id, label: r.label, room: roomSpend, saving: Math.round(saving * 100) / 100 });
  }
  opportunities.sort((a, b) => b.saving - a.saving);

  return {
    year, income, autoRelief: auto, used, deductible, usedSub, claimedTotal, chargeable, netIncome,
    gross: t.gross, usedStandardRate: t.usedStandardRate, rebate: t.rebate, reduction: t.reduction, zakat: t.zakat, payable: t.payable,
    overallCap, overallCapRoom, overallCapHit,
    pcb,
    balance: Math.round((pcb - t.payable) * 100) / 100,   // > 0 refund, < 0 still owe
    savedByClaims: Math.max(0, Math.round((base.payable - t.payable) * 100) / 100),
    marginal: taxMarginalRate(chargeable, year),
    opportunities,
  };
}

/* ---------- gathering the inputs from the vault ---------- */

function taxClaimLabel(c) {
  const r = taxRelief(c.relief);
  const sub = c.sub && r ? (r.subs || []).find((x) => x.id === c.sub) : null;
  return r ? r.label + (sub ? ` · ${sub.label}` : "") : c.relief;
}

function taxYearClaims(year) {
  return taxState().claims.filter((c) => taxDateInYear(c.date, year));
}

function taxZakatPaid(year) {
  const hist = (state.shariah && state.shariah.history) || [];
  return hist.filter((h) => taxDateInYear(h.date, year)).reduce((s, h) => s + (Number(h.amount) || 0), 0);
}

// Income from the Monthly tab. A full twelve months is summed as-is. Anything
// less (a year still running, or an app that was only started in October) is
// the average of the months that ARE logged, times twelve — extrapolating from
// year-to-date would make someone who joined late look like they earn nothing.
function taxIncomeFromEntries(year) {
  const byMonth = {};
  for (const i of state.income || []) {
    if (!i.month || !taxMonthInYear(i.month, year)) continue;
    byMonth[i.month] = (byMonth[i.month] || 0) + (Number(i.amount) || 0);
  }
  const months = Object.keys(byMonth);
  const total = months.reduce((s, m) => s + byMonth[m], 0);
  if (!months.length) return { annual: 0, months: 0, projected: false };
  if (months.length >= 12) return { annual: total, months: 12, projected: false };
  return { annual: (total / months.length) * 12, months: months.length, projected: true };
}

function taxInputs(year) {
  const t = taxState();
  const f = taxFigures(year);
  const fromEntries = taxIncomeFromEntries(year);
  return {
    income: f.income > 0 ? f.income : fromEntries.annual,
    incomeSource: f.income > 0 ? "typed" : "entries",
    projected: f.income > 0 ? false : fromEntries.projected,
    months: fromEntries.months,
    year,
    spouse: t.spouse,
    children: t.children,
    childrenPre: t.childrenPre,
    childrenTertiary: t.childrenTertiary,
    disabledChildren: t.disabledChildren,
    disabledSelf: t.disabledSelf,
    disabledSpouse: t.disabledSpouse,
    epfPaid: f.epf,
    pcb: f.pcb,
    zakat: TAX_ZAKAT_MODE === "rebate" ? taxZakatPaid(year) : 0,
    claims: taxYearClaims(year).map((c) => ({ relief: c.relief, sub: c.sub, amount: c.amount })),
  };
}

function taxSummary(year) {
  return { inputs: taxInputs(year), ...taxEstimate(taxInputs(year)) };
}

// Compact, zero-PII tax context snapshot for Kira (both local fallback & cloud kira-ask).
function taxKiraContext() {
  taxSyncRules();
  const year = taxYear();
  const yearLabel = taxYearLabel(year);
  const claims = taxYearClaims(year);
  const currency = TAX_CURRENCY || (typeof currentCurrency === "function" ? currentCurrency() : "MYR");
  const vault = TAX_MODE === "vault_only";
  const ready = taxReady();
  const fd = taxFilingFor(year);
  const base = {
    countryCode: TAX_PACK_CODE,
    mode: TAX_MODE,
    country: TAX_COUNTRY || (vault ? "Global" : "Malaysia"),
    authority: TAX_TERMS.authority,
    currency,
    year,
    yearLabel,
    withholdingMode: TAX_WITHHOLDING_MODE,
    ready,
    receiptCount: claims.length,
    claimedTotal: Math.round(claims.reduce((s, c) => s + (Number(c.amount) || 0), 0) * 100) / 100,
    marginalRate: 0,
    usedStandardRate: false,
    overallCap: TAX_OVERALL_CAP,
    overallCapRoom: null,
    filingDeadline: fd && fd.deadline ? taxDateLabel(fd.deadline) : "",
    topOpportunities: [],
  };
  if (vault || !TAX_OK) return base;
  const s = taxSummary(year);
  base.claimedTotal = s.claimedTotal;
  base.marginalRate = s.marginal;
  base.usedStandardRate = !!s.usedStandardRate;
  base.overallCapRoom = s.overallCapRoom;
  base.topOpportunities = (s.opportunities || []).slice(0, 4).map((o) => ({
    id: o.id,
    label: taxShort(o.label),
    room: o.room,
    saving: o.saving,
  }));
  return base;
}

// Expenses that look deductible and nobody has decided about yet.
function taxPendingExpenses(year) {
  if (TAX_MODE === "vault_only") return [];
  const t = taxState();
  const claimed = new Set(t.claims.map((c) => c.entryId).filter(Boolean));
  const skipped = new Set(t.skipped);
  const out = [];
  for (const e of state.dailyExpenses || []) {
    if ((e.kind || "expense") !== "expense" || !taxDateInYear(e.date, year)) continue;
    if (claimed.has(e.id) || skipped.has(e.id)) continue;
    const kw = taxSuggestRelief(e.category, e.note, year);
    const relief = kw || taxAiRelief(e, year);
    if (relief) out.push(kw ? { entry: e, relief } : { entry: e, relief, ai: true });
  }
  return out.sort((a, b) => Number(b.entry.amount) - Number(a.entry.amount));
}

function taxHasFiles(c) { return !!c.receiptId || (c.docIds || []).length > 0; }

// What a review of YA `year` walks through: undecided spending first (oldest
// first, the order it happened), then claims that still have no receipt.
function taxReviewItems(year) {
  const entries = taxPendingExpenses(year)
    .sort((a, b) => (a.entry.date < b.entry.date ? -1 : 1))
    .map(({ entry, relief }) => ({ kind: "entry", entryId: entry.id, relief, year }));
  const claims = taxYearClaims(year).filter((c) => !c.receiptId)
    .map((c) => ({ kind: "claim", claimId: c.id, year }));
  return entries.concat(claims);
}

// YAs whose claims can still change: this year, and last year until its deadline.
function taxOpenYears(now) {
  const y = now.getFullYear();
  return now <= taxFilingFor(y - 1).deadline ? [y - 1, y] : [y];
}

// "Delta": spending added since the last look that matches a relief rule and
// hasn't been asked about. Imports and restores move `deltaSince` forward, so
// only things the person just did count — old entries are what the full-year
// review is for.
function taxDeltaItems(now) {
  const t = taxState();
  const since = t.deltaSince || 0;
  const asked = new Set(t.prompted);
  const out = [];
  for (const year of taxOpenYears(now)) {
    for (const { entry, relief } of taxPendingExpenses(year)) {
      if (asked.has(entry.id) || !(Number(entry.createdAt) >= since)) continue;
      out.push({ kind: "entry", entryId: entry.id, relief, year });
    }
  }
  return out.slice(0, 10);
}

// Which seasonal check is due, if any: November for this year, then the final
// one before e-Filing for last year. Each runs once.
function taxSeasonDue(now) {
  const t = taxState();
  const y = now.getFullYear();
  const nov = taxFilingFor(y);
  // From the November date to 31 Dec of the same year.
  if (now >= nov.novCheck && !t.reviews[`${y}-nov`]) return { kind: "nov", year: y, key: `${y}-nov` };
  const fin = taxFilingFor(y - 1);
  if (now >= fin.finalCheck && now <= fin.deadline && !t.reviews[`${y - 1}-final`]) {
    return { kind: "final", year: y - 1, key: `${y - 1}-final` };
  }
  return null;
}

// One-off native notifications, scheduled by script.js's reminder builder.
function taxNativeReminders(now) {
  const t = state.tax;
  if (!t || !taxReady()) return [];
  const n = now || new Date();
  const out = [];
  if (!t.enabled) {
    // Someone who never opted in gets the same two dates, but only when there
    // is something to say — spending that looks claimable — and in plain words
    // that don't promise a count the app can't know when it fires.
    for (const year of [n.getFullYear() - 1, n.getFullYear()]) {
      if (!taxPendingExpenses(year).length) continue;
      const f = taxFilingFor(year);
      if (f.novCheck > n && !t.nudges[`${year}-nov`]) {
        out.push({ at: f.novCheck, title: tr("November tax check"),
          body: tr("Some of your {year} spending may count as tax relief. See what you can claim before 31 Dec.", { year }) });
      }
      if (f.finalCheck > n && !t.nudges[`${year}-final`]) {
        out.push({ at: f.finalCheck, title: tr("{ya}: {filing} opens {date}", { ya: taxYearLabel(year), filing: taxFilingName(), date: taxDateLabel(f.efilingOpens) }),
          body: tr("Some of your {year} spending may count as tax relief. See what you can claim before {date}.", { year, date: taxDateLabel(f.deadline) }) });
      }
    }
    return out.sort((a, b) => a.at - b.at).slice(0, 2);
  }
  for (const year of [n.getFullYear() - 1, n.getFullYear(), n.getFullYear() + 1]) {
    const f = taxFilingFor(year);
    if (f.novCheck > n && !t.reviews[`${year}-nov`]) {
      out.push({ at: f.novCheck, title: tr("November tax check"),
        body: tr("Anything you bought in {year} that counts as tax relief? Claim it and add receipts before 31 Dec.", { year }) });
    }
    if (f.finalCheck > n && !t.reviews[`${year}-final`]) {
      out.push({ at: f.finalCheck, title: tr("{ya}: {filing} opens {date}", { ya: taxYearLabel(year), filing: taxFilingName(), date: taxDateLabel(f.efilingOpens) }),
        body: tr("Review your tax claims and add missing receipts — you have until {date}.", { date: taxDateLabel(f.deadline) }) });
    }
  }
  return out.sort((a, b) => a.at - b.at).slice(0, 3);
}

/* ---------- receipt vault: encrypted blobs in IndexedDB ---------- */

const TAX_DB_NAME = "duitful-receipts";

function taxDb() {
  return new Promise((resolve, reject) => {
    if (typeof indexedDB === "undefined") { reject(new Error("IndexedDB unavailable")); return; }
    const req = indexedDB.open(TAX_DB_NAME, 1);
    req.onupgradeneeded = () => req.result.createObjectStore("r", { keyPath: "id" });
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

async function taxIdb(mode, run) {
  const db = await taxDb();
  try {
    return await new Promise((resolve, reject) => {
      const tx = db.transaction("r", mode);
      const store = tx.objectStore("r");
      let result;
      const req = run(store);
      if (req) req.onsuccess = () => { result = req.result; };
      tx.oncomplete = () => resolve(result);
      tx.onerror = () => reject(tx.error);
      tx.onabort = () => reject(tx.error);
    });
  } finally { db.close(); }
}

async function taxSeal(key, buf) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, buf);
  return { iv, ct };
}

async function taxReceiptPut(blob) {
  if (!aesKey) throw new Error("locked");
  const id = uid();
  const { iv, ct } = await taxSeal(aesKey, await blob.arrayBuffer());
  await taxIdb("readwrite", (s) => s.put({ id, iv, ct, type: blob.type || "image/jpeg", at: Date.now() }));
  return id;
}

async function taxReceiptGet(id) {
  if (!aesKey || !id) return null;
  const rec = await taxIdb("readonly", (s) => s.get(id));
  if (!rec) return null;
  const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: rec.iv }, aesKey, rec.ct);
  return new Blob([plain], { type: rec.type });
}

async function taxReceiptDelete(id) {
  if (!id) return;
  try { await taxIdb("readwrite", (s) => s.delete(id)); } catch (err) { console.warn("receipt delete failed", err); }
}

// A passcode change swaps the AES key. A receipt sealed with the old one
// would be unreadable forever, so every record is opened and resealed first.
async function taxReceiptsRekey(oldKey, newKey) {
  if (typeof indexedDB === "undefined") return;
  let all;
  try { all = await taxIdb("readonly", (s) => s.getAll()); } catch { return; }
  if (!all || !all.length) return;
  const next = [];
  for (const rec of all) {
    try {
      const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: rec.iv }, oldKey, rec.ct);
      const { iv, ct } = await taxSeal(newKey, plain);
      next.push({ ...rec, iv, ct });
    } catch { /* an unreadable record stays unreadable; do not block the change */ }
  }
  await taxIdb("readwrite", (s) => { next.forEach((r) => s.put(r)); return null; });
}

function taxReceiptsWipe() {
  return new Promise((resolve) => {
    if (typeof indexedDB === "undefined") { resolve(); return; }
    const req = indexedDB.deleteDatabase(TAX_DB_NAME);
    req.onsuccess = req.onerror = req.onblocked = () => resolve();
  });
}

// Phone photos are 3–8 MB. A receipt only has to be legible, so scale to 1600px
// on the long edge and re-encode: ~150 KB each.
async function taxCompressImage(source) {
  let blob = source;
  if (typeof source === "string") blob = await (await fetch(source)).blob();
  if (blob.type === "application/pdf") return blob;   // documents are kept as-is
  try {
    const bmp = await createImageBitmap(blob);
    const scale = Math.min(1, 1600 / Math.max(bmp.width, bmp.height));
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(bmp.width * scale));
    canvas.height = Math.max(1, Math.round(bmp.height * scale));
    canvas.getContext("2d").drawImage(bmp, 0, 0, canvas.width, canvas.height);
    if (bmp.close) bmp.close();
    const out = await new Promise((res) => canvas.toBlob(res, "image/jpeg", 0.8));
    if (out && out.size) return out;
  } catch (err) { console.warn("receipt compress failed, keeping original", err); }
  return blob;
}

/* ---------- claim dialog ---------- */

let taxCtx = null;           // the claim being edited in the dialog
let taxPendingReceipt = null; // a just-scanned receipt waiting for its expense
let taxPreviewUrl = "";

function taxEl(id) { return document.getElementById(id); }

function taxOpenClaim(opts) {
  const dlg = taxEl("tax-claim-dialog");
  if (!dlg) return;
  const o = opts || {};
  const existing = o.claimId ? taxState().claims.find((c) => c.id === o.claimId) : null;
  const entry = o.entryId ? (state.dailyExpenses || []).find((e) => e.id === o.entryId) : null;
  taxCtx = {
    claimId: existing ? existing.id : "",
    entryId: existing ? existing.entryId : (entry ? entry.id : ""),
    receiptId: existing ? existing.receiptId : "",
    newReceipt: o.receipt || null,   // Blob/File/dataURL staged for saving
    dropReceipt: false,
  };
  taxEl("tax-claim-amount").value = existing ? existing.amount : (entry ? Number(entry.amount).toFixed(2) : (o.amount || ""));
  taxEl("tax-claim-date").value = existing ? existing.date : (entry ? entry.date : todayISO());
  taxEl("tax-claim-note").value = existing ? existing.note : (entry ? (entry.note || entry.category || "") : (o.note || ""));
  const year = taxClaimYear();
  const vault = TAX_MODE === "vault_only";
  const relief = (existing && existing.relief) || o.relief || (entry && taxSuggestRelief(entry.category, entry.note, year)) || (vault ? "vault_other" : "lifestyle");
  const sub = existing ? existing.sub : (o.sub || (entry ? taxSuggestSub(relief, entry.category, entry.note, year) : ""));
  taxFillReliefOptions(relief, sub);
  taxEl("tax-claim-title").textContent = vault
    ? tr(existing ? "Edit tax receipt" : "Add tax receipt")
    : tr(existing ? "Edit claim" : (entry ? "Claim as tax relief" : "Add a tax claim"));
  taxEl("tax-claim-save").textContent = tr(existing || vault ? "Save" : "Claim");
  taxEl("tax-claim-delete").hidden = !existing;
  const infoWrap = dlg.querySelector(".tax-claim-info");
  if (infoWrap) infoWrap.hidden = vault;
  taxRefreshClaimHint();
  taxRefreshReceiptArea();
  if (typeof dlg.showModal === "function") dlg.showModal(); else dlg.setAttribute("open", "");
}

function taxCloseClaim() {
  const dlg = taxEl("tax-claim-dialog");
  if (dlg) { if (typeof dlg.close === "function") dlg.close(); else dlg.removeAttribute("open"); }
  if (taxPreviewUrl) { URL.revokeObjectURL(taxPreviewUrl); taxPreviewUrl = ""; }
  taxCtx = null;
}

function taxClaimYear() {
  const date = taxEl("tax-claim-date").value;
  return /^\d{4}-\d{2}-\d{2}$/.test(date) ? taxDateToYear(date) : taxYear();
}

// The relief and sub-limit lists depend on the claim's year (limits and some
// reliefs change from YA 2027), so they are rebuilt whenever the date moves.
function taxFillReliefOptions(relief, sub) {
  const year = taxClaimYear();
  const list = taxReliefsFor(year);
  const sel = taxEl("tax-claim-relief");
  sel.innerHTML = list.map((r) => `<option value="${r.id}">${escapeHtml(r.label)}</option>`).join("");
  sel.value = list.some((r) => r.id === relief) ? relief : list[0].id;
  const r = list.find((x) => x.id === sel.value);
  const subSel = taxEl("tax-claim-sub");
  taxEl("tax-claim-sub-field").hidden = !r.subs.length;
  subSel.innerHTML = `<option value="">${tr("General / other")}</option>`
    + r.subs.map((x) => `<option value="${x.id}">${escapeHtml(x.label)} (${tr("up to {a}", { a: escapeHtml(fmtMoney(x.cap)) })})</option>`).join("");
  subSel.value = r.subs.some((x) => x.id === sub) ? sub : "";
  taxRefreshClaimHint();
}

function taxRefreshClaimHint() {
  const year = taxClaimYear();
  const r = taxReliefFor(year, taxEl("tax-claim-relief").value);
  if (!r) return;
  if (TAX_MODE === "vault_only") {
    taxEl("tax-claim-hint").textContent = r.hint || tr("Stored encrypted on this device for {ya}.", { ya: taxYearLabel(year) });
    return;
  }
  const others = taxYearClaims(year).filter((c) => c.relief === r.id && c.id !== (taxCtx && taxCtx.claimId));
  const sub = r.subs.find((x) => x.id === taxEl("tax-claim-sub").value);
  const usedElsewhere = others.reduce((s, c) => s + c.amount, 0) + (r.employeeEpf ? taxFigures(year).epf : 0);
  let text;
  if (r.pctOfIncomeCap > 0) {
    text = `${r.hint}. ${tr("Capped at {pct}% of net income for {ya}.", { pct: Math.round(r.pctOfIncomeCap * 100), ya: taxYearLabel(year) })}`;
  } else {
    const left = Math.max(0, r.cap - usedElsewhere);
    text = `${r.hint}. ${tr("Limit {cap} a year · {left} left for {year}.", { cap: fmtMoney(r.cap), left: fmtMoney(left), year: taxYearLabel(year) })}`;
  }
  if (sub) {
    const subLeft = Math.max(0, sub.cap - others.filter((c) => c.sub === sub.id).reduce((s, c) => s + c.amount, 0));
    text += ` ${sub.label}: ${tr("{cap} limit, {left} left.", { cap: fmtMoney(sub.cap), left: fmtMoney(subLeft) })}`;
  }
  taxEl("tax-claim-hint").textContent = text;
  // What counts and what to keep, straight from the schedule.
  const info = r.info || {};
  taxEl("tax-claim-info-list").innerHTML = (info.claimable_items || []).map((x) => `<li>${escapeHtml(tr(x))}</li>`).join("");
  taxEl("tax-claim-info-who").textContent = info.eligibility_criteria ? tr(info.eligibility_criteria) : "";
  taxEl("tax-claim-info-docs").textContent = info.required_documentation ? tr("Keep: {docs}", { docs: tr(info.required_documentation) }) : "";
}

async function taxRefreshReceiptArea() {
  if (!taxCtx) return;
  const img = taxEl("tax-claim-receipt-img");
  const none = taxEl("tax-claim-receipt-none");
  const has = !!(taxCtx.newReceipt || (taxCtx.receiptId && !taxCtx.dropReceipt));
  taxEl("tax-claim-receipt-remove").hidden = !has;
  img.hidden = !has;
  none.hidden = has;
  if (taxPreviewUrl) { URL.revokeObjectURL(taxPreviewUrl); taxPreviewUrl = ""; }
  if (!has) { img.removeAttribute("src"); return; }
  try {
    let blob = taxCtx.newReceipt;
    if (typeof blob === "string") blob = await (await fetch(blob)).blob();
    if (!blob) blob = await taxReceiptGet(taxCtx.receiptId);
    if (!blob || !taxCtx) { img.hidden = true; none.hidden = false; return; }
    taxPreviewUrl = URL.createObjectURL(blob);
    img.src = taxPreviewUrl;
  } catch { img.hidden = true; none.hidden = false; }
}

async function taxSaveClaim() {
  if (!taxCtx) return;
  const ctx = taxCtx;
  const amount = Number(taxEl("tax-claim-amount").value);
  const date = taxEl("tax-claim-date").value;
  if (!Number.isFinite(amount) || amount <= 0 || amount > MAX_AMOUNT) { taxEl("tax-claim-amount").focus(); return; }
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) { taxEl("tax-claim-date").focus(); return; }
  const relief = taxEl("tax-claim-relief").value;
  const sub = taxEl("tax-claim-sub").value;
  const year = taxDateToYear(date);
  const vault = TAX_MODE === "vault_only";
  const before = vault ? null : taxSummary(year);

  let receiptId = ctx.receiptId;
  try {
    if (ctx.newReceipt) {
      const blob = await taxCompressImage(ctx.newReceipt);
      const fresh = await taxReceiptPut(blob);
      if (receiptId) await taxReceiptDelete(receiptId);
      receiptId = fresh;
    } else if (ctx.dropReceipt && receiptId) {
      await taxReceiptDelete(receiptId);
      receiptId = "";
    }
  } catch (err) {
    console.warn("receipt not saved", err);
    toast(tr("Couldn't save the receipt photo — the claim was saved without it"));
    receiptId = ctx.dropReceipt ? "" : ctx.receiptId;
  }

  const t = taxState();
  // The expense may have been undone while this dialog was open.
  const entryId = ctx.entryId && (state.dailyExpenses || []).some((e) => e.id === ctx.entryId) ? ctx.entryId : "";
  const claim = coerceTaxClaim({
    id: ctx.claimId || uid(), entryId, relief, sub, amount, date,
    note: taxEl("tax-claim-note").value.trim(), receiptId,
  });
  const at = t.claims.findIndex((c) => c.id === claim.id);
  if (at >= 0) t.claims[at] = claim; else t.claims.push(claim);
  if (entryId) t.skipped = t.skipped.filter((x) => x !== entryId);
  save();
  taxCloseClaim();
  renderAll();

  if (vault) {
    toast(`${tr("Saved {a}", { a: fmtMoney(claim.amount) })} · ${taxRelief(relief).label}`);
    return;
  }
  const after = taxSummary(year);
  const gained = Math.round((after.savedByClaims - before.savedByClaims) * 100) / 100;
  const cap = (taxReliefFor(year, relief) || { cap: Infinity }).cap;
  const capped = after.used[relief] >= cap && before.used[relief] < cap;
  let msg = `${tr("Claimed {a}", { a: fmtMoney(claim.amount) })} · ${taxRelief(relief).label}`;
  if (gained > 0 && after.inputs.income > 0) msg += ` · ${tr("saves about {a} tax", { a: fmtMoney(gained) })}`;
  if (capped) msg += ` (${tr("limit reached")})`;
  toast(msg);
}

async function taxDeleteClaim(claimId) {
  const t = taxState();
  const c = t.claims.find((x) => x.id === claimId);
  if (!c) return;
  t.claims = t.claims.filter((x) => x.id !== claimId);
  for (const id of [c.receiptId, ...(c.docIds || [])]) if (id) await taxReceiptDelete(id);
  save();
  renderAll();
}

// Called by removeDailyEntry: deleting the spending removes the claim and the
// receipt that hung off it, so no photo is left behind with nothing pointing at it.
function taxOnEntryRemoved(entryId) {
  const t = state.tax;
  if (!t || !t.claims.length) return;
  const gone = t.claims.filter((c) => c.entryId === entryId);
  if (!gone.length) return;
  t.claims = t.claims.filter((c) => c.entryId !== entryId);
  gone.forEach((c) => { for (const id of [c.receiptId, ...(c.docIds || [])]) if (id) taxReceiptDelete(id); });
}

let taxViewerUrls = [];

async function taxViewReceipt(claimId) {
  const c = taxState().claims.find((x) => x.id === claimId);
  const dlg = taxEl("tax-receipt-dialog");
  if (!c || !taxHasFiles(c) || !dlg) return;
  taxViewerUrls.forEach((u) => URL.revokeObjectURL(u));
  taxViewerUrls = [];
  const native = typeof isNative === "function" && isNative();
  const parts = [];
  const ids = [c.receiptId, ...(c.docIds || [])].filter(Boolean);
  for (let i = 0; i < ids.length; i++) {
    let blob = null;
    try { blob = await taxReceiptGet(ids[i]); } catch (err) { console.warn(err); }
    const label = i === 0 && c.receiptId ? tr("Receipt") : tr("Document {n}", { n: c.receiptId ? i : i + 1 });
    // The file name stays English: it is saved outside the app.
    const name = i === 0 && c.receiptId ? "Receipt" : `Document ${c.receiptId ? i : i + 1}`;
    if (!blob) { parts.push(`<p class="hint">${tr("{name}: can't be opened on this device.", { name: label })}</p>`); continue; }
    const url = URL.createObjectURL(blob);
    taxViewerUrls.push(url);
    const ext = blob.type === "application/pdf" ? "pdf" : "jpg";
    const file = `${c.date}-${c.relief}-${name.toLowerCase().replace(/\s+/g, "-")}.${ext}`;
    parts.push(`<figure>
      ${blob.type === "application/pdf"
        ? `<a href="${url}" target="_blank" rel="noopener">${tr("Open {name} (PDF)", { name: escapeHtml(label) })}</a>`
        : `<img src="${url}" alt="${escapeHtml(label)}" />`}
      <figcaption>${escapeHtml(label)}${native ? "" : ` · <a href="${url}" download="${escapeHtml(file)}">${tr("Download")}</a>`}</figcaption>
    </figure>`);
  }
  taxEl("tax-receipt-files").innerHTML = parts.join("");
  taxEl("tax-receipt-caption").innerHTML = `${escapeHtml(c.note || taxClaimShortLabel(c))} · ${amt(c.amount)} · ${escapeHtml(taxDay(c.date))}`;
  taxEl("tax-receipt-add").dataset.claim = c.id;
  if (typeof dlg.showModal === "function") dlg.showModal(); else dlg.setAttribute("open", "");
}

/* ---------- every scanned receipt, kept for tax ----------
   A receipt scanned today might be claimed in November, or asked for at
   e-Filing. So each scanned photo is stored (compressed, sealed with the
   vault key, in the same IndexedDB as claim receipts) against its spend, and
   any claim on that spend picks it up by itself. Capped: past the cap the
   oldest goes first; deleting the spend deletes its photo. */

async function taxKeepScanReceipt(entry, source) {
  if (!entry || !source || typeof indexedDB === "undefined" || !aesKey) return "";
  const t = taxState();
  if ((t.scans || []).some((x) => x.e === entry.id)) return "";
  try {
    const id = await taxReceiptPut(await taxCompressImage(source));
    t.scans = (t.scans || []).concat([{ id, e: entry.id, at: Date.now() }]);
    while (t.scans.length > TAX_SCAN_KEEP_MAX) { const old = t.scans.shift(); taxReceiptDelete(old.id); }
    save();
    taxAttachScannedReceipts().catch(() => {});
    return id;
  } catch (err) {
    console.warn("scanned receipt not kept", err);
    return "";
  }
}

function taxScanFor(entryId) {
  return (taxState().scans || []).find((x) => x.e === entryId) || null;
}

// The spend is gone, so is its photo (a claim keeps its own copy).
function taxForgetScan(entryId) {
  const t = taxState();
  const gone = (t.scans || []).filter((x) => x.e === entryId);
  if (!gone.length) return;
  t.scans = t.scans.filter((x) => x.e !== entryId);
  gone.forEach((x) => taxReceiptDelete(x.id));
}

// Claims without a receipt whose spend was scanned get a copy of the photo,
// so "needs a receipt" shrinks on its own.
let taxAttaching = false;
async function taxAttachScannedReceipts() {
  if (taxAttaching || !aesKey) return 0;
  taxAttaching = true;
  let n = 0;
  try {
    for (const c of taxState().claims) {
      if (c.receiptId || !c.entryId) continue;
      const scan = taxScanFor(c.entryId);
      if (!scan) continue;
      const blob = await taxReceiptGet(scan.id);
      if (!blob) continue;
      c.receiptId = await taxReceiptPut(blob);
      n++;
    }
    if (n) { save(); if (typeof renderAll === "function") renderAll(); }
  } catch (err) {
    console.warn("couldn't attach scanned receipts", err);
  } finally { taxAttaching = false; }
  return n;
}

/* ---------- prompts raised by script.js ---------- */

// Photos from the scanner, keyed by the expense they became, waiting for the
// review modal to offer them as that claim's receipt.
const taxScanReceipts = new Map();

// Called by the Add-entry submit (typed or scanned) for a just-saved expense.
// While tax tracking is on, the delta check picks the expense up and opens the
// review modal; this only parks the scanned photo for it. Returns true only
// when it used the toast slot itself (the one-time introduction).
function taxAfterExpense(entry, receipt) {
  if (!TAX_OK || !entry || (entry.kind || "expense") !== "expense") return false;
  // Kept whether or not it looks like a relief today: the rules change every
  // Budget, and a receipt you still have beats one you threw away.
  if (receipt) taxKeepScanReceipt(entry, receipt);
  const relief = taxSuggestRelief(entry.category, entry.note, Number(String(entry.date).slice(0, 4)) || undefined);
  if (!relief) return false;
  if (receipt) taxScanReceipts.set(entry.id, receipt);
  const t = taxState();
  if (t.enabled) { taxScheduleChecks(900); return false; }
  // One quiet introduction for people who haven't opted in — never a repeat.
  if (t.hintSeen || !taxReady()) return false;
  t.hintSeen = true;
  save();
  toast(`${tr("Spending added")} · ${tr("may count as {relief} tax relief", { relief: taxRelief(relief).label })}`, { action: { label: tr("Track it"), run: () => {
    taxEnable({ since: (Number(entry.createdAt) || Date.now()) - 1 });
  } } });
  return true;
}

function taxEnable(opts) {
  const t = taxState();
  t.enabled = true;
  t.introSeen = true;
  t.deltaSince = (opts && opts.since) || Date.now();
  save();
  renderAll();
  document.getElementById("tabbtn-tax")?.click();
  // First switch-on: walk through this year's spending once, if any matches.
  if (!(opts && opts.since)) {
    const items = taxReviewItems(taxYear());
    if (items.length) setTimeout(() => taxOpenReview(items, "first", taxYear()), 300);
  }
}

/* ---------- review modal: delta, full year, November, before e-Filing ---------- */

let taxReview = null;
let taxCheckTimer = null;

const TAX_REVIEW_SOURCES = {
  delta: () => tr("New spending"),
  first: (y) => tr("Your {ya} so far", { ya: taxYearLabel(y) }),
  year: (y) => tr("Review {ya}", { ya: taxYearLabel(y) }),
  nov: (y) => tr("November check · {ya}", { ya: taxYearLabel(y) }),
  final: (y) => tr("Before {filing} · {ya}", { filing: taxFilingName(), ya: taxYearLabel(y) }),
};

function taxScheduleChecks(delay) {
  if (taxCheckTimer) clearTimeout(taxCheckTimer);
  taxCheckTimer = setTimeout(() => { taxCheckTimer = null; taxRunChecks(); }, delay == null ? 800 : delay);
}

// The automatic checks: new spending first, then a seasonal review that is due.
// Never over another dialog, never while locked.
function taxRunChecks(now) {
  if (!TAX_OK || typeof aesKey === "undefined" || !aesKey || !state.tax || !state.tax.enabled) return;
  if (!taxReady()) return;
  if (taxReview) return;
  if (document.querySelector("dialog[open]")) { taxScheduleChecks(2000); return; }
  const t = taxState();
  const when = now || new Date();
  if (!t.deltaSince) { t.deltaSince = Date.now(); save(); }
  // Spends the keywords missed: ask the phone's AI in the background, then look again.
  taxAiMatchRun(when).then((n) => { if (n) { renderTax(); taxScheduleChecks(); } }).catch(() => {});
  const fresh = taxDeltaItems(when);
  if (fresh.length) {
    // Asked once: "Later" leaves them for the full-year review, not another pop-up.
    for (const it of fresh) if (!t.prompted.includes(it.entryId)) t.prompted.push(it.entryId);
    save();
    taxOpenReview(fresh, "delta", fresh[0].year);
    return;
  }
  const season = taxSeasonDue(when);
  if (season) {
    t.reviews[season.key] = Date.now();
    save();
    const items = taxReviewItems(season.year);
    if (items.length) taxOpenReview(items, season.kind, season.year);
  }
}

function taxOpenReview(items, source, year) {
  const dlg = taxEl("tax-review-dialog");
  if (!dlg || !items.length) return false;
  if (taxReview) {
    const have = new Set(taxReview.items.map((x) => x.entryId || x.claimId));
    for (const it of items) if (!have.has(it.entryId || it.claimId)) taxReview.items.push(it);
    taxReviewRender();
    return true;
  }
  taxReview = { items, i: 0, source, year: year || items[0].year, step: "", staged: { receipt: null, docs: [] },
    claimed: 0, savedBefore: taxSummary(year || items[0].year).savedByClaims };
  taxReviewGo(0);
  if (typeof dlg.showModal === "function") dlg.showModal(); else dlg.setAttribute("open", "");
  return true;
}

function taxReviewGo(i) {
  const r = taxReview;
  r.i = i;
  r.staged = { receipt: null, docs: [] };
  // Items can disappear underneath us (an Undo, a delete); step past them.
  while (r.i < r.items.length) {
    const it = r.items[r.i];
    if (it.kind === "entry") {
      const e = (state.dailyExpenses || []).find((x) => x.id === it.entryId);
      const decided = taxState().claims.some((c) => c.entryId === it.entryId) || taxState().skipped.includes(it.entryId);
      if (e && !decided) { r.step = "ask"; break; }
    } else if (taxState().claims.some((c) => c.id === it.claimId)) {
      r.step = "docs"; it.claimIdLive = it.claimId; break;
    }
    r.i++;
  }
  if (r.i >= r.items.length) { taxFinishReview(); return; }
  taxReviewRender();
  const first = r.step === "ask" ? taxEl("tax-review-yes") : taxEl("tax-review-receipt-row").hidden ? taxEl("tax-review-skipdocs") : taxEl("tax-review-receipt-row").querySelector("button");
  if (first && taxEl("tax-review-dialog").open) first.focus();
}

function taxFinishReview() {
  const r = taxReview;
  const dlg = taxEl("tax-review-dialog");
  taxReview = null;
  if (dlg) { if (typeof dlg.close === "function") dlg.close(); else dlg.removeAttribute("open"); }
  taxReviewClearPreviews();
  renderAll();
  if (r && r.claimed) {
    const gained = Math.round((taxSummary(r.year).savedByClaims - r.savedBefore) * 100) / 100;
    toast(`${trn(r.claimed, "{n} claim added", "{n} claims added")}${gained > 0 ? ` · ${tr("saves about {a} tax", { a: fmtMoney(gained) })}` : ""}`);
  }
}

// Auto-lock: nothing decrypted may stay on screen above the lock.
function taxCloseAll() {
  taxReview = null;
  taxCtx = null;
  for (const id of ["tax-review-dialog", "tax-claim-dialog", "tax-receipt-dialog", "tax-numbers-dialog", "ea-dialog"]) {
    const d = taxEl(id);
    if (d && d.open) { if (typeof d.close === "function") d.close(); else d.removeAttribute("open"); }
  }
  taxReviewClearPreviews();
  taxScanReceipts.clear();
}

let taxReviewUrls = [];
function taxReviewClearPreviews() { taxReviewUrls.forEach((u) => URL.revokeObjectURL(u)); taxReviewUrls = []; }

function taxReviewCurrentClaim() {
  const r = taxReview;
  const it = r && r.items[r.i];
  const id = it && (it.claimIdLive || it.claimId);
  return id ? taxState().claims.find((c) => c.id === id) : null;
}

function taxReviewRender() {
  const r = taxReview;
  if (!r) return;
  const it = r.items[r.i];
  const n = r.items.length;
  const label = (TAX_REVIEW_SOURCES[r.source] || TAX_REVIEW_SOURCES.year)(it.year || r.year);
  taxEl("tax-review-eyebrow").textContent = n > 1 ? `${tr("{i} of {n}", { i: r.i + 1, n })} · ${label}` : label;
  taxEl("tax-review-ask").hidden = r.step !== "ask";
  taxEl("tax-review-docs").hidden = r.step !== "docs";
  const claimedEl = taxEl("tax-review-claimed");

  if (r.step === "ask") {
    const e = state.dailyExpenses.find((x) => x.id === it.entryId);
    const year = Number(String(e.date).slice(0, 4));
    taxEl("tax-review-title").textContent = tr("Claim this for {ya}?", { ya: taxYearLabel(year) });
    taxEl("tax-review-what").textContent = e.note || e.category || tr("Spending");
    taxEl("tax-review-meta").textContent = `${taxDay(e.date)}${e.note && e.category ? " · " + e.category : ""}`;
    taxEl("tax-review-amt").innerHTML = amt(e.amount);
    claimedEl.hidden = true;
    const list = taxReliefsFor(year);
    const sel = taxEl("tax-review-relief");
    sel.innerHTML = list.map((x) => `<option value="${x.id}">${escapeHtml(x.label)}</option>`).join("");
    sel.value = list.some((x) => x.id === it.relief) ? it.relief : list[0].id;
    taxEl("tax-review-ai").hidden = !taxAiSuggested(e, sel.value, year);
    taxEl("tax-review-ai").textContent = taxAiTagText(e);
    taxReviewFillSubs(year, taxSuggestSub(sel.value, e.category, e.note, year));
    return;
  }

  // docs step — same entry block, now confirmed as a claim
  taxEl("tax-review-ai").hidden = true;
  const c = taxReviewCurrentClaim();
  const year = Number(c.date.slice(0, 4));
  const f = taxFilingFor(year);
  const rel = taxReliefFor(year, c.relief);
  const info = (rel && rel.info) || {};
  taxEl("tax-review-title").textContent = tr(c.receiptId ? "Add supporting documents?" : "Add the receipt?");
  taxEl("tax-review-what").textContent = c.note || taxClaimShortLabel(c);
  taxEl("tax-review-meta").textContent = `${taxDay(c.date)} · ${taxClaimShortLabel(c)}`;
  taxEl("tax-review-amt").innerHTML = amt(c.amount);
  if (it.justClaimed) {
    claimedEl.hidden = false;
    claimedEl.innerHTML = `${TAX_ICON.check}<span>${it.gained > 0 ? tr("Claimed — saves about {a} tax", { a: amt(it.gained) }) : tr("Claimed")}</span>`;
  } else claimedEl.hidden = true;
  taxEl("tax-review-deadline").innerHTML =
    tr(c.receiptId
      ? "Optional. You can add them any time before <strong>{date}</strong>, the {filing} deadline for {ya}."
      : "Optional. You can add it any time before <strong>{date}</strong>, the {filing} deadline for {ya}.",
    { date: escapeHtml(taxDateLabel(f.deadline)), filing: TAX_TERMS.filing, ya: taxYearLabel(year) });
  taxEl("tax-review-required").textContent = info.required_documentation
    ? tr("{who} may ask for: {docs}. Keep them for {n} years.", { who: TAX_TERMS.authority, docs: tr(info.required_documentation), n: f.keepYears })
    : tr("Keep records for {n} years — {who} can ask for them.", { n: f.keepYears, who: TAX_TERMS.authority });
  taxEl("tax-review-receipt-row").hidden = !!c.receiptId;
  taxReviewClearPreviews();
  const rows = [];
  if (c.receiptId) rows.push(`<li class="is-saved">${TAX_ICON.check}<span>${tr("Receipt saved")}</span></li>`);
  if ((c.docIds || []).length) rows.push(`<li class="is-saved">${TAX_ICON.check}<span>${trn(c.docIds.length, "{n} document saved", "{n} documents saved")}</span></li>`);
  const stagedRow = (blob, name, key) => {
    let thumb = `<span class="tax-file-thumb" aria-hidden="true">${TAX_ICON.receipt}</span>`;
    if (blob instanceof Blob && /^image\//.test(blob.type)) {
      const u = URL.createObjectURL(blob); taxReviewUrls.push(u);
      thumb = `<img src="${u}" alt="" />`;
    } else if (typeof blob === "string" && blob.startsWith("data:image/")) {
      thumb = `<img src="${escapeHtml(blob)}" alt="" />`;
    }
    return `<li class="is-new">${thumb}<span>${escapeHtml(name)}</span><button type="button" class="ghost" data-tax-unstage="${key}" aria-label="${tr("Remove {name}", { name: escapeHtml(name) })}">${tr("Remove")}</button></li>`;
  };
  if (r.staged.receipt) rows.push(stagedRow(r.staged.receipt, tr(r.staged.fromScan ? "Receipt from your scan" : "Receipt"), "receipt"));
  r.staged.docs.forEach((d, i) => rows.push(stagedRow(d, d.name || tr("Document {n}", { n: i + 1 }), `doc:${i}`)));
  taxEl("tax-review-files").innerHTML = rows.join("");
  taxEl("tax-review-files").hidden = !rows.length;
  const staged = !!r.staged.receipt || r.staged.docs.length > 0;
  taxEl("tax-review-save").hidden = !staged;
  taxEl("tax-review-skipdocs").hidden = staged;
  // Keep focus inside the dialog when a step swaps its buttons out.
  const focusTo = staged ? taxEl("tax-review-save") : null;
  if (focusTo && document.activeElement && document.activeElement.closest && document.activeElement.closest("#tax-review-files")) focusTo.focus();
}

function taxReviewFillSubs(year, sub) {
  const r = taxReliefFor(year, taxEl("tax-review-relief").value);
  const field = taxEl("tax-review-sub-field");
  const sel = taxEl("tax-review-sub");
  field.hidden = !r || !r.subs.length;
  sel.innerHTML = `<option value="">${tr("General / other")}</option>`
    + ((r && r.subs) || []).map((x) => `<option value="${x.id}">${escapeHtml(x.label)} (${tr("up to {a}", { a: escapeHtml(fmtMoney(x.cap)) })})</option>`).join("");
  sel.value = r && r.subs.some((x) => x.id === sub) ? sub : "";
  taxReviewHint(year);
}

function taxReviewHint(year) {
  const r = taxReliefFor(year, taxEl("tax-review-relief").value);
  if (!r) return;
  const s = taxSummary(year);
  const left = Math.max(0, r.cap - (s.used[r.id] || 0));
  const sub = r.subs.find((x) => x.id === taxEl("tax-review-sub").value);
  taxEl("tax-review-why").textContent = sub
    ? `${sub.label}: ${tr("{left} of {cap} left, inside {relief} ({rleft} of {rcap} left) for {ya}.", { left: fmtMoney(Math.min(left, Math.max(0, sub.cap - (s.usedSub[`${r.id}:${sub.id}`] || 0)))), cap: fmtMoney(sub.cap), relief: r.label, rleft: fmtMoney(left), rcap: fmtMoney(r.cap), ya: taxYearLabel(year) })}`
    : `${r.hint}. ${tr("{left} of {cap} left for {ya}.", { left: fmtMoney(left), cap: fmtMoney(r.cap), ya: taxYearLabel(year) })}`;
}

function taxReviewYes() {
  const r = taxReview;
  const it = r.items[r.i];
  const e = state.dailyExpenses.find((x) => x.id === it.entryId);
  if (!e) { taxReviewGo(r.i + 1); return; }
  const t = taxState();
  const claim = coerceTaxClaim({
    entryId: e.id, relief: taxEl("tax-review-relief").value, sub: taxEl("tax-review-sub").value,
    amount: e.amount, date: e.date, note: e.note || e.category || "",
  });
  if (!claim) { taxReviewGo(r.i + 1); return; }
  const before = taxSummary(Number(claim.date.slice(0, 4))).savedByClaims;
  t.claims.push(claim);
  t.skipped = t.skipped.filter((x) => x !== e.id);
  save();
  r.claimed++;
  it.claimIdLive = claim.id;
  it.justClaimed = true;
  it.gained = Math.round((taxSummary(Number(claim.date.slice(0, 4))).savedByClaims - before) * 100) / 100;
  r.step = "docs";
  r.staged = { receipt: null, docs: [] };
  // The photo from the scan that created this expense is the receipt.
  const scanned = taxScanReceipts.get(e.id);
  if (scanned) { r.staged.receipt = scanned; r.staged.fromScan = true; taxScanReceipts.delete(e.id); }
  else if (taxScanFor(e.id)) {
    // Scanned some other day: the kept photo is this claim's receipt.
    taxReceiptGet(taxScanFor(e.id).id).then((blob) => {
      if (!blob || taxReview !== r || r.staged.receipt) return;
      r.staged.receipt = blob; r.staged.fromScan = true;
      taxReviewRender();
    }).catch(() => {});
  }
  taxReviewRender();
  // The Yes button just vanished; land focus on the step's first action.
  const next = r.staged.receipt ? taxEl("tax-review-save") : taxEl("tax-review-receipt-row").querySelector("button");
  if (next) next.focus();
}

function taxReviewNo() {
  const r = taxReview;
  const id = r.items[r.i].entryId;
  const t = taxState();
  if (!t.skipped.includes(id)) t.skipped.push(id);
  taxScanReceipts.delete(id);
  save();
  taxReviewGo(r.i + 1);
}

async function taxReviewSaveDocs() {
  const r = taxReview;
  const c = taxReviewCurrentClaim();
  if (!c) { taxReviewGo(r.i + 1); return; }
  const btn = taxEl("tax-review-save");
  btn.disabled = true;
  try {
    if (r.staged.receipt && !c.receiptId) c.receiptId = await taxReceiptPut(await taxCompressImage(r.staged.receipt));
    for (const d of r.staged.docs) {
      if ((c.docIds || []).length >= 10) break;
      c.docIds = [...(c.docIds || []), await taxReceiptPut(await taxCompressImage(d))];
    }
    save();
  } catch (err) {
    console.warn("documents not saved", err);
    toast(tr("Couldn't save that file — the claim is kept, add it again later"));
  } finally { btn.disabled = false; }
  taxReviewGo(r.i + 1);
}

function taxReviewStage(file, kind) {
  const r = taxReview;
  if (!r || !file) return;
  if (file.size > 15 * 1024 * 1024) { toast(tr("That file is over 15 MB — try a photo instead")); return; }
  if (kind === "receipt") { r.staged.receipt = file; r.staged.fromScan = false; }
  else r.staged.docs.push(file);
  taxReviewRender();
}

// scanner → expense hand-off. script.js stashes the photo before it submits
// the Add form, then the submit handler asks for it exactly once.
// "Edit first" can leave a photo waiting while the person fixes the form, so
// it expires rather than riding along on some later expense.
function taxStashScanReceipt(source) { taxPendingReceipt = source ? { source, at: Date.now() } : null; }
function taxTakeScanReceipt() {
  const r = taxPendingReceipt;
  taxPendingReceipt = null;
  return r && Date.now() - r.at < 10 * 60 * 1000 ? r.source : null;
}

/* ---------- discovery: how people who never open Tax find out ----------
   Tax lives one page down, so nothing here assumes anyone goes looking. For
   anyone not tracking yet, Home shows ONE quiet card (never a modal): once
   when tax first arrives, then again in November and before e-Filing opens.
   The hook is computed on this phone from spending they already logged —
   "7 of your spends may count" — so it says something true about them.
   Tracking people get the review modal instead (taxRunChecks). */

const TAX_INTRO_MAX_DAYS = 3;   // the intro card retires itself after this many days on screen

// Spending that looks claimable for a year, with what it adds up to.
function taxFound(year) {
  const items = taxPendingExpenses(year);
  const total = items.reduce((a, x) => a + (Number(x.entry.amount) || 0), 0);
  const reliefs = [...new Set(items.map((x) => taxShort(taxRelief(x.relief).label)))];
  return { n: items.length, total: Math.round(total * 100) / 100, items, reliefs };
}

// A season card is owed once per season: November for this YA, and the weeks
// before e-Filing for last year's. Shown until it is acted on or dismissed.
function taxNudgeDue(now) {
  const t = taxState();
  const y = now.getFullYear();
  if (now >= taxFilingFor(y).novCheck && !t.nudges[`${y}-nov`]) return { kind: "nov", year: y, key: `${y}-nov` };
  const fin = taxFilingFor(y - 1);
  if (now >= fin.finalCheck && now <= fin.deadline && !t.nudges[`${y - 1}-final`]) {
    return { kind: "final", year: y - 1, key: `${y - 1}-final` };
  }
  return null;
}

// Which card, if any, Home should show a person who isn't tracking tax.
function taxHomeCard(now) {
  if (!state || typeof currentCurrency !== "function" || !taxReady()) return null;
  const t = taxState();
  if (t.enabled) return null;
  const hasData = (state.income || []).length + (state.dailyExpenses || []).length + (state.expenses || []).length > 0;
  if (!hasData) return null;
  const season = taxNudgeDue(now);
  // A season card without anything to claim is noise: say nothing.
  if (season) return taxFound(season.year).n > 0 ? season : null;
  if (t.introSeen) return null;
  // Not in the first days: setup, the tour and the reminders ask come first.
  if (state.firstRunAt && calendarDaysSince(state.firstRunAt) < 3) return null;
  const today = todayISO();
  if (t.introDays.length >= TAX_INTRO_MAX_DAYS && !t.introDays.includes(today)) return null;
  return { kind: "intro", year: now.getFullYear(), key: "intro" };
}

function taxHomeCopy(card) {
  const f = taxFound(card.year);
  const money = f.n ? fmtMoney(f.total) : "";
  const what = f.reliefs.slice(0, 3).join(", ");
  if (card.kind === "nov") {
    const days = taxDaysLeftInYear(card.year);
    return {
      title: trn(f.n, "{n} spend may still count for your {year} tax", "{n} spends may still count for your {year} tax", { year: card.year }),
      body: `${days != null ? trn(days, "It's the last stretch of {year} — {n} day left.", "It's the last stretch of {year} — {n} days left.", { year: card.year }) : tr("It's the last stretch of {year}.", { year: card.year })} ${tr("{a} of your spending looks like tax relief ({what}). Claim it and keep the receipts.", { a: amt(money), what: escapeHtml(what) })}`,
      go: tr("See what I can claim"),
    };
  }
  if (card.kind === "final") {
    const f2 = taxFilingFor(card.year);
    return {
      title: tr("{filing} for {ya} opens {date}", { filing: taxFilingName(true), ya: taxYearLabel(card.year), date: taxDateLabel(f2.efilingOpens) }),
      body: trn(f.n, "{n} spend ({a}) from {year} may count as tax relief. Decide now, and add receipts any time before {date}.", "{n} spends ({a}) from {year} may count as tax relief. Decide now, and add receipts any time before {date}.", { a: amt(money), year: card.year, date: taxDateLabel(f2.deadline) }),
      go: tr("See what I can claim"),
    };
  }
  return f.n
    ? {
        title: trn(f.n, "{n} of your spends may count as tax relief", "{n} of your spends may count as tax relief"),
        body: tr("{a} so far this year ({what}).", { a: amt(money), what: escapeHtml(what) }),
        go: tr("See what I can claim"),
      }
    : {
        title: tr("Find out your likely tax refund"),
        body: tr("Spot {who} tax relief in your spending and keep the receipts.", { who: escapeHtml(TAX_TERMS.authority) }),
        go: tr("Take a look"),
      };
}

function renderTaxHome() {
  const el = taxEl("tax-intro");
  if (!el) return;
  const card = taxHomeCard(new Date());
  // One ask at a time: while Home is asking about reminders, tax waits.
  if (!card || document.getElementById("reminder-ask")?.hidden === false) { el.hidden = true; delete el.dataset.kind; return; }
  const copy = taxHomeCopy(card);
  taxEl("tax-intro-title").textContent = copy.title;
  taxEl("tax-intro-body").innerHTML = copy.body;
  taxEl("tax-intro-go").textContent = copy.go;
  el.dataset.kind = card.kind;
  el.dataset.key = card.key;
  el.hidden = false;
  // Count a day on screen once; after a few days an unanswered intro retires.
  if (card.kind === "intro") {
    const t = taxState();
    const today = todayISO();
    if (!t.introDays.includes(today)) { t.introDays.push(today); save(); }
  }
}

// Whatever happened to the card — acted on or waved away — it is done.
function taxHomeDone() {
  const el = taxEl("tax-intro");
  const t = taxState();
  if (el && el.dataset.kind === "intro") t.introSeen = true;
  else if (el && el.dataset.key) t.nudges[el.dataset.key] = Date.now();
  save();
  renderTaxHome();
}

/* ---------- card ---------- */

function taxPct(v, cap) { return cap > 0 ? Math.min(100, Math.round((v / cap) * 100)) : 0; }

function taxDaysLeftInYear(year) {
  const now = new Date();
  if (now.getFullYear() !== year) return null;
  return Math.max(0, Math.ceil((new Date(year, 11, 31, 23, 59, 59) - now) / 86400000));
}

const TAX_ICON = {
  check: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>',
  clock: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/></svg>',
  receipt: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 3.5h12v17l-3-2-3 2-3-2-3 2z"/><path d="M9 8.5h6M9 12h6"/></svg>',
  calendar: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3.5" y="5" width="17" height="15" rx="2"/><path d="M3.5 10h17M8 3v4M16 3v4"/></svg>',
};

// "12 May" — the year is the YA the card already shows.
function taxDay(iso) {
  const [y, m, d] = String(iso).split("-").map(Number);
  if (!y || !m || !d) return String(iso || "");
  return new Date(y, m - 1, d).toLocaleDateString((window.I18N && window.I18N.locale()) || "en-MY", { day: "numeric", month: "short" });
}

// LHDN limits are whole ringgit and public: "RM 10,000", not hidden in privacy mode.
function taxCap(n) { return taxWhole(n); }

// "Medical (self, spouse, child)" → "Medical": the short name for tight rows.
function taxShort(label) { return String(label).replace(/\s*\([^)]*\)\s*$/, ""); }

function taxClaimShortLabel(c) {
  const r = taxRelief(c.relief);
  if (!r) return c.relief;
  const sub = c.sub ? (r.subs || []).find((x) => x.id === c.sub) : null;
  return taxShort(r.label) + (sub ? ` · ${sub.label}` : "");
}

// View state for the tax page. Not persisted: it resets on reload like the
/* ---------- custom rules: the card and the editor ---------- */

function taxRenderRules() {
  const box = taxEl("tax-rules-summary");
  if (!box) return;
  const t = taxState();
  const cur = typeof currentCurrency === "function" ? currentCurrency() : "MYR";
  const own = !!t.rules && TAX_CUSTOM;
  let text;
  if (own) {
    const where = TAX_COUNTRY ? `${TAX_COUNTRY}` : tr("Your own rules");
    text = `${where} · ${TAX_TABLE_LABEL} · ${tr("amounts in {cur}. Added by you, kept on this device.", { cur: TAX_CURRENCY })}`;
    if (cur !== TAX_CURRENCY) text += ` ${tr("Your money is in {cur}, so tax is off until the two match: change the currency in Settings, or add rules in {cur}.", { cur })}`;
  } else if (TAX_MODE === "vault_only") {
    text = tr("Global Tax Receipt Vault is active — tag and store deductible receipts on this device, or add your country's rules for bands and relief caps.");
  } else if (cur === TAX_CURRENCY && TAX_PACK_CODE === "MYS") {
    text = tr("Malaysia (LHDN), {table}, built in and updated each Budget. Somewhere else? Pick another pack or add your country's rules.", { table: TAX_TABLE_LABEL });
  } else if (cur === TAX_CURRENCY) {
    text = tr("{country} ({who}), {table}, built in. Somewhere else? Pick another pack or add your country's rules.", { country: TAX_COUNTRY, who: TAX_TERMS.authority, table: TAX_TABLE_LABEL });
  } else {
    text = tr("Built-in packs include Malaysia's (MYR), Singapore's (SGD), and Hong Kong's (HKD). Switch to Global Receipt Vault or add your country's rules for {cur}.", { cur });
  }
  box.textContent = text;
  taxEl("btn-tax-rules").textContent = tr(own ? "Edit rules" : "Use my country's rules");
  taxEl("btn-tax-rules-reset").hidden = !own;
}

function taxSetPack(packCode) {
  const t = taxState();
  const next = (typeof packCode === "string" && TAX_PACK_SET.has(packCode.toUpperCase())) ? packCode.toUpperCase() : "";
  if (t.rules) {
    // Asked in the app's own sheet; the pack switches once the answer is yes.
    duitfulConfirm(tr("Switch to this built-in tax pack and clear your custom rules?"), { ok: tr("Switch"), danger: true }).then((ok) => {
      if (!ok) { if (taxEl("tax-pack-select")) taxEl("tax-pack-select").value = t.pack || ""; return; }
      t.rules = null;
      taxSetPack(next);
    });
    return false;
  }
  t.pack = next;
  t.year = 0;
  taxUi.reliefOpen = "";
  taxSyncRules();
  save();
  renderAll();
  return true;
}

function taxOpenRules() {
  const t = taxState();
  taxEl("tax-rules-text").value = t.rules ? JSON.stringify(t.rules, null, 1) : "";
  taxShowRuleProblems([]);
  const dlg = taxEl("tax-rules-dialog");
  if (typeof dlg.showModal === "function") dlg.showModal(); else dlg.setAttribute("open", "");
}

function taxShowRuleProblems(problems) {
  const wrap = taxEl("tax-rules-problems");
  wrap.hidden = !problems.length;
  taxEl("tax-rules-problem-list").innerHTML = problems.slice(0, 12).map((p) => `<li>${escapeHtml(p)}</li>`).join("")
    + (problems.length > 12 ? `<li>${tr("…and {n} more.", { n: problems.length - 12 })}</li>` : "");
}

// Claims made under one set of rules point at its relief ids. Ones the new
// rules don't have would be dropped on the next load anyway; say so first.
function taxClaimsLost(data) {
  const ids = new Set(taxBuildCatalog(data).filter((c) => !c.auto).map((c) => c.id));
  return taxState().claims.filter((c) => !ids.has(c.relief));
}

// Losing claims is asked first, in the app's own sheet: the answer comes
// back as a promise of true / false. Nothing to lose: applied at once, true.
function taxApplyRules(data) {
  const fallback = taxResolveBuiltIn(taxState().pack).data || TAX_BUILTIN;
  const lost = taxClaimsLost(data || fallback);
  if (!lost.length) return taxApplyRulesNow(data, lost);
  return duitfulConfirm(trn(lost.length, "{n} claim you made under the current rules has no match in the new ones and will be removed. Continue?", "{n} claims you made under the current rules have no match in the new ones and will be removed. Continue?"), { ok: tr("Remove and apply"), danger: true })
    .then((ok) => ok && taxApplyRulesNow(data, lost));
}

function taxApplyRulesNow(data, lost) {
  const t = taxState();
  const drop = new Set(lost.map((c) => c.id));
  t.claims = t.claims.filter((c) => !drop.has(c.id));
  t.rules = data || null;
  taxSyncRules();
  save();
  renderAll();
  return true;
}

function taxSaveRulesFromEditor() {
  const checked = taxCheckRules(taxEl("tax-rules-text").value);
  if (!checked.ok) { taxShowRuleProblems(checked.problems); return; }
  const applied = taxApplyRules(checked.data);
  if (applied && typeof applied.then === "function") { applied.then((ok) => { if (ok) taxRulesSaved(checked); }); return; }
  if (applied) taxRulesSaved(checked);
}

function taxRulesSaved(checked) {
  taxEl("tax-rules-dialog").close();
  const cur = typeof currentCurrency === "function" ? currentCurrency() : "";
  toast(cur && cur !== checked.data.currency
    ? tr("Rules saved. They're in {theirs}, your money is in {cur} — change the currency in Settings to use them.", { theirs: checked.data.currency, cur })
    : checked.data.country ? tr("Tax rules saved for {country}", { country: checked.data.country }) : tr("Tax rules saved"));
}

function taxResetRules() {
  duitfulConfirm(tr("Remove your rules and go back to the built-in pack?"), { ok: tr("Remove rules") }).then((ok) => {
    if (!ok) return;
    const applied = taxApplyRules(null);
    Promise.resolve(applied).then((done) => { if (done) toast(tr("Back to built-in tax rules")); });
  });
}

// Reports filters do.
const taxUi = { reliefOpen: "", showAll: false, filter: "all", inbox: 0, rulesOpen: false };

function taxRenderVault(year, claims) {
  const total = Math.round(claims.reduce((s, c) => s + (Number(c.amount) || 0), 0) * 100) / 100;
  const withPhoto = claims.filter((c) => c.receiptId).length;
  taxEl("tax-vault-total").textContent = fmtMoney(total);
  taxEl("tax-vault-count").textContent = claims.length
    ? tr("{n} saved for {ya} · {p} with receipt photo", { n: claims.length, ya: taxYearLabel(year), p: withPhoto })
    : tr("No tax receipts saved for {ya} yet.", { ya: taxYearLabel(year) });
}

function renderTax() {
  const t = taxState();
  const vault = taxVaultMode();
  const ready = taxReady();
  const on = t.enabled && ready;
  const show = (id, v) => { const el = taxEl(id); if (el) el.hidden = !v; };

  // Sync pack selector & badge
  const packSel = taxEl("tax-pack-select");
  if (packSel) packSel.value = t.rules ? "" : (t.pack || "");
  const badge = taxEl("tax-pack-badge");
  if (badge) {
    badge.hidden = false;
    badge.textContent = t.rules && TAX_CUSTOM
      ? tr("Custom")
      : vault
        ? tr("Vault only")
        : `${TAX_TERMS.authority} · ${TAX_CURRENCY}`;
  }

  // Ways in: Reports (opt-in or a summary), Home's Today links, the page itself.
  show("tax-optin", !vault && !t.enabled && ready);
  show("tax-page-optin", !vault && !t.enabled && ready);
  show("tax-entry", on);
  show("tax-vault-card", vault);
  // Always findable, tracking or not — and for someone outside supported countries
  // it opens the Global Tax Receipt Vault + custom rules editor.
  show("today-tax-link", true);
  document.querySelectorAll("[data-tax-term]").forEach((el) => { el.textContent = TAX_TERMS[el.dataset.taxTerm] || el.textContent; });
  taxRenderRules();

  const cur = typeof currentCurrency === "function" ? currentCurrency() : "MYR";
  const builtInMatched = !t.rules && !vault && cur === TAX_CURRENCY;
  show("tax-rules-card", !builtInMatched || taxUi.rulesOpen);
  show("btn-tax-rules-show", builtInMatched && !taxUi.rulesOpen);
  show("btn-tax-disable", on);
  renderTaxHome();

  if (vault) {
    for (const id of ["tax-card", "tax-reliefs-card", "tax-details-card", "tax-pending-wrap"]) show(id, false);
    show("tax-claims-card", true);
    document.querySelector("#tab-tax .tax-year")?.toggleAttribute("hidden", false);
    const year = taxYear();
    taxEl("tax-year-label").textContent = taxYearLabel(year);
    taxEl("tax-year-next").disabled = year >= taxMaxYear();
    const claims = taxYearClaims(year).sort((a, b) => (a.date < b.date ? 1 : -1));
    if (taxEl("tax-claims-title")) taxEl("tax-claims-title").textContent = tr("Saved tax receipts");
    taxRenderVault(year, claims);
    taxRenderClaims(claims);
    return;
  }

  if (taxEl("tax-claims-title")) taxEl("tax-claims-title").textContent = tr("Claims & receipts");
  if (!t.enabled && ready) taxRenderWelcome();
  for (const id of ["tax-card", "tax-reliefs-card", "tax-claims-card", "tax-details-card"]) show(id, on);
  document.querySelector("#tab-tax .tax-year")?.toggleAttribute("hidden", !on);
  if (!on) { show("tax-pending-wrap", false); return; }

  const year = taxYear();
  const s = taxSummary(year);
  taxEl("tax-year-label").textContent = taxYearLabel(year);
  taxEl("tax-year-next").disabled = year >= taxMaxYear();
  const pending = taxPendingExpenses(year);
  const claims = taxYearClaims(year).sort((a, b) => (a.date < b.date ? 1 : -1));

  taxRenderHero(year, s, pending, claims);
  taxRenderInbox(year, s, pending);
  taxRenderReliefs(year, s);
  taxRenderClaims(claims);
  taxRenderDetails(year, s);
  taxRenderEntry(year, s, pending, claims);
  taxScheduleChecks();
}

/* The page for someone not tracking yet: what it does, what it already found. */
function taxRenderWelcome() {
  const year = taxDefaultYear();
  const f = taxFound(year);
  const box = taxEl("tax-found");
  box.hidden = !f.n;
  // Lead with this person's own number when their spending has one.
  taxEl("tax-welcome-title").innerHTML = f.n
    ? tr("{a} of your spending looks claimable", { a: amt(taxWhole(f.total)) })
    : tr("See your likely tax refund");
  if (!f.n) { taxEl("tax-found-list").innerHTML = ""; return; }
  taxEl("tax-found-title").textContent = trn(f.n, "From {n} spend in {year}", "From {n} spends in {year}", { year: taxYearLabel(year) });
  taxEl("tax-found-list").innerHTML = f.items.slice(0, 3).map(({ entry, relief }) => `
    <li>
      <div class="tax-row-main">
        <strong>${escapeHtml(entry.note || entry.category || tr("Spending"))}</strong>
        <span class="hint">${escapeHtml(taxDay(entry.date))} · ${escapeHtml(taxShort(taxRelief(relief).label))}</span>
      </div>
      <span class="tax-row-amt">${amt(entry.amount)}</span>
    </li>`).join("");
  taxEl("tax-found-more").textContent = f.n > 3 ? tr("and {n} more", { n: f.n - 3 }) : "";
}

/* 1. The refund / tax bill: figure, tax due against withholding/provisional paid, and working. */
function taxRenderHero(year, s, pending, claims) {
  const fd = taxFilingFor(year);
  const now = new Date();
  const hasIncome = s.inputs.income > 0;
  const owe = hasIncome && s.balance < 0;
  const basisNote = taxBasisPeriodNote(year);
  const heroTitle = owe
    ? (TAX_WITHHOLDING_MODE === "giro_assessment" ? tr("Estimated tax payable") : tr("Tax still to pay"))
    : tr("Estimated refund");
  taxEl("tax-hero-label").textContent = `${heroTitle} · ${taxYearLabel(year)}${basisNote ? ` (${basisNote})` : ""}`;
  const fig = taxEl("tax-hero");
  fig.textContent = fmtMoney(Math.abs(s.balance));
  fig.classList.toggle("is-owe", owe);
  fig.classList.toggle("is-empty", !hasIncome);

  // Two bars on one scale: the gap between them is the refund (or the bill).
  const split = taxEl("tax-split");
  split.hidden = !hasIncome;
  const paidLbl = taxEl("tax-split-paid-label");
  if (paidLbl) {
    paidLbl.textContent = TAX_WITHHOLDING_MODE === "provisional"
      ? tr("Provisional paid")
      : TAX_WITHHOLDING_MODE === "giro_assessment"
        ? tr("Tax paid")
        : tr("{wh} paid", { wh: TAX_TERMS.withholding });
  }
  if (hasIncome) {
    const max = Math.max(s.payable, s.pcb, 1);
    taxEl("tax-split-due").style.width = `${(s.payable / max) * 100}%`;
    taxEl("tax-split-paid").style.width = `${(s.pcb / max) * 100}%`;
    taxEl("tax-split-due-val").innerHTML = amt(s.payable);
    taxEl("tax-split-paid-val").innerHTML = s.pcb ? amt(s.pcb) : "—";
  }

  let note;
  if (!hasIncome) {
    note = tr("Add your salary in the Monthly tab, or {link}, to see your refund.", { link: `<button type="button" class="tax-inline-btn" data-tax-numbers="tax-in-income">${tr("type your yearly income")}</button>` });
  } else if (!s.pcb && TAX_WITHHOLDING_MODE === "paye") {
    const wh = escapeHtml(TAX_TERMS.withholding);
    note = `${tr("Without your {wh} this is your tax bill, not your refund.", { wh })} <button type="button" class="tax-inline-btn" data-tax-numbers="tax-in-pcb">${tr("Add the {wh} from your payslips", { wh })}</button>.`;
  } else if (!s.pcb && TAX_WITHHOLDING_MODE === "provisional") {
    note = `${tr("Estimated Salaries Tax before provisional tax paid.")} <button type="button" class="tax-inline-btn" data-tax-numbers="tax-in-pcb">${tr("Add provisional tax paid")}</button>.`;
  } else if (!s.pcb && TAX_WITHHOLDING_MODE === "giro_assessment") {
    note = s.savedByClaims > 0
      ? tr("Your claims are saving you about {a} on your {who} assessment.", { a: amt(s.savedByClaims), who: escapeHtml(TAX_TERMS.authority) })
      : tr("Estimated {who} tax assessment (GIRO / Notice of Assessment).", { who: escapeHtml(TAX_TERMS.authority) });
  } else if (s.savedByClaims > 0) {
    note = tr("Your claims are saving you about {a}.", { a: amt(s.savedByClaims) });
  } else {
    note = tr("Claim what you've spent on reliefs and this grows.");
  }
  taxEl("tax-hero-note").innerHTML = note;

  // The working, one line per step.
  const step = (sign, label, v, cls) => `<li class="${cls || ""}"><span class="tax-step-sign">${sign}</span><span>${label}</span><span class="tax-step-val">${amt(v)}</span></li>`;
  const rows = [
    step("", tr("Gross income"), s.income),
    step("−", tr("Automatic reliefs (you, family)"), s.autoRelief),
    step("−", tr("Reliefs you've claimed, with {pen}", { pen: TAX_TERMS.pension }), s.claimedTotal),
    step("=", tr("Taxable income"), s.chargeable, "is-sum"),
    step("", s.usedStandardRate ? tr("Tax at two-tier standard rate (15% / 16%)") : tr("Tax on that, at resident rates"), s.gross),
  ];
  if (s.rebate > 0) rows.push(step("−", `${taxWhole(s.rebate)} ${TAX_TERMS.rebate}`, s.rebate));
  if (s.reduction > 0) rows.push(step("−", tr("One-off tax reduction"), s.reduction));
  if (s.zakat > 0) rows.push(step("−", tr("Zakat paid"), s.zakat));
  rows.push(step("=", tr("Tax due"), s.payable, "is-sum"));
  rows.push(step("−", tr("{wh} already paid", { wh: TAX_TERMS.withholding }), s.pcb));
  rows.push(step("=", tr(owe ? "Still to pay" : "Refund"), Math.abs(s.balance), "is-total"));
  taxEl("tax-steps").innerHTML = rows.join("");
  taxEl("tax-how").hidden = !hasIncome;

  const missing = claims.filter((c) => !c.receiptId).length;
  const days = taxDaysLeftInYear(year);
  const room = s.opportunities.reduce((a, o) => a + o.saving, 0);
  const nextCheck = [fd.novCheck, fd.finalCheck].find((d) => d > now);
  const status = [];
  if (days != null && now.getMonth() >= 9 && hasIncome && room > 0) {
    status.push(`<li class="is-warn">${TAX_ICON.clock}<span>${trn(days, "{n} day left in {year} — unused relief could still save you up to {a}.", "{n} days left in {year} — unused relief could still save you up to {a}.", { year: taxYearLabel(year), a: amt(room) })}</span></li>`);
  }
  if (missing) {
    status.push(`<li>${TAX_ICON.receipt}<span>${trn(missing, "{n} claim still needs a receipt — add by {date}.", "{n} claims still need a receipt — add by {date}.", { date: escapeHtml(taxDateLabel(fd.deadline)) })}</span></li>`);
  }
  if (nextCheck) {
    status.push(`<li>${TAX_ICON.calendar}<span>${nextCheck === fd.finalCheck
      ? tr("Next check-in {date}, before {filing} opens {opens}.", { date: escapeHtml(taxDateLabel(nextCheck)), filing: escapeHtml(taxFilingName()), opens: escapeHtml(taxDateLabel(fd.efilingOpens)) })
      : tr("Next check-in {date}.", { date: escapeHtml(taxDateLabel(nextCheck)) })}</span></li>`);
  }
  taxEl("tax-checks").innerHTML = status.join("");
  taxEl("tax-checks").hidden = !status.length;
  const toReview = pending.length + missing;
  const countEl = taxEl("tax-review-count");
  countEl.hidden = !toReview;
  countEl.textContent = toReview ? tr("{n} to check", { n: toReview }) : "";
}

/* 2. To check: one undecided spend at a time, decided in place. */
function taxRenderInbox(year, s, pending) {
  const wrap = taxEl("tax-pending-wrap");
  wrap.hidden = !pending.length;
  if (!pending.length) { taxUi.inbox = 0; taxEl("tax-pending").innerHTML = ""; return; }
  const i = Math.min(Math.max(0, taxUi.inbox), pending.length - 1);
  taxUi.inbox = i;
  const { entry, relief, ai } = pending[i];
  const r = taxReliefFor(year, relief);
  const left = r ? Math.max(0, r.cap - (s.used[r.id] || 0)) : 0;
  // What claiming this one spend would be worth, at today's figures.
  let gain = 0;
  if (r && left > 0 && s.inputs.income > 0) {
    const extra = Math.min(Number(entry.amount) || 0, left);
    const claimsNow = taxYearClaims(year).map((c) => ({ relief: c.relief, sub: c.sub, amount: c.amount }));
    const after = taxEstimate({ ...s.inputs, claims: claimsNow.concat([{ relief, sub: "", amount: extra }]) });
    gain = Math.round((s.payable - after.payable) * 100) / 100;
  }
  taxEl("tax-inbox-pager").hidden = pending.length < 2;
  taxEl("tax-inbox-pos").textContent = tr("{i} of {n}", { i: i + 1, n: pending.length });
  taxEl("tax-inbox-prev").disabled = i === 0;
  taxEl("tax-inbox-next").disabled = i >= pending.length - 1;
  taxEl("tax-pending").innerHTML = `
    <div class="tax-review-entry">
      <div class="tax-row-main">
        <strong>${escapeHtml(entry.note || entry.category || tr("Spending"))}</strong>
        <span class="hint">${escapeHtml(taxDay(entry.date))}${entry.note && entry.category ? ` · ${escapeHtml(entry.category)}` : ""}</span>
      </div>
      <span class="tax-row-amt">${amt(entry.amount)}</span>
    </div>
    <p class="tax-inbox-why">
      <span class="tax-pill">${escapeHtml(r ? taxShort(r.label) : relief)}</span>
      <span class="hint">${r ? tr("{left} of {cap} left", { left: amt(left), cap: escapeHtml(taxCap(r.cap)) }) : ""}${gain > 0 ? ` · ${tr("saves about {a}", { a: amt(gain) })}` : ""}</span>
    </p>${ai ? `
    <p class="pending-ai tax-ai-tag">${escapeHtml(taxAiTagText(entry))}</p>` : ""}
    <div class="tax-inbox-actions">
      <button type="button" class="ghost" data-tax-skip="${escapeHtml(entry.id)}">${tr("Not tax")}</button>
      <button type="button" class="primary" data-tax-claim="${escapeHtml(entry.id)}" data-tax-relief="${relief}">${tr("Claim it")}</button>
    </div>`;
}

/* 3. Reliefs as tiles; one opens into its detail. */
function taxRenderReliefs(year, s) {
  const capBanner = taxEl("tax-cap-banner");
  if (capBanner) {
    if (s.overallCap > 0) {
      const capUsed = Math.min(s.overallCap, Math.round((s.overallCap - (s.overallCapRoom || 0)) * 100) / 100);
      capBanner.hidden = false;
      capBanner.classList.toggle("is-hit", !!s.overallCapHit);
      capBanner.textContent = s.overallCapHit
        ? tr("Overall personal relief cap of {cap} reached. Qualifying IPC donations (250%) sit outside this cap.", { cap: taxWhole(s.overallCap) })
        : tr("Overall personal relief cap: {used} of {cap} used · {room} left (IPC 250% donations sit outside this cap).", { used: taxWhole(capUsed), cap: taxWhole(s.overallCap), room: taxWhole(s.overallCapRoom || 0) });
    } else {
      capBanner.hidden = true;
      capBanner.textContent = "";
    }
  }

  const live = taxReliefsFor(year);
  const hasIncome = s.inputs.income > 0;
  const top = s.opportunities.filter((o) => o.saving > 0).slice(0, 3).map((o) => o.id);
  const claimed = live.filter((r) => s.used[r.id] > 0).sort((a, b) => s.used[b.id] - s.used[a.id]);
  const open = live.filter((r) => !(s.used[r.id] > 0) && top.includes(r.id));
  let shown = taxUi.showAll ? live : [...claimed, ...open];
  // Keep the grid even on a phone: top up with the common reliefs.
  if (!taxUi.showAll && shown.length % 2) {
    const extra = live.find((r) => r.common && !shown.includes(r));
    if (extra) shown = [...shown, extra];
  }
  if (!shown.length) shown = live.filter((r) => r.common).slice(0, 4);
  const toggle = taxEl("tax-reliefs-toggle");
  toggle.hidden = live.length <= shown.length && !taxUi.showAll;
  toggle.textContent = taxUi.showAll ? tr("Show fewer") : tr("Show all {n}", { n: live.length });
  toggle.setAttribute("aria-expanded", taxUi.showAll ? "true" : "false");
  if (taxUi.reliefOpen && !live.some((r) => r.id === taxUi.reliefOpen)) taxUi.reliefOpen = "";

  taxEl("tax-reliefs").innerHTML = shown.map((r) => {
    const used = s.used[r.id] || 0;
    const isPctCap = r.pctOfIncomeCap > 0;
    const full = !isPctCap && used >= r.cap;
    const opp = hasIncome && top.includes(r.id) && s.opportunities.find((o) => o.id === r.id);
    const isOpen = taxUi.reliefOpen === r.id;
    const capText = isPctCap
      ? tr("up to {pct}% net income", { pct: Math.round(r.pctOfIncomeCap * 100) })
      : r.deductionMultiplier > 1
        ? tr("{mult}% deduction", { mult: Math.round(r.deductionMultiplier * 100) })
        : tr("of {cap}", { cap: escapeHtml(taxCap(r.cap)) });
    const note = full ? `${TAX_ICON.check}<span>${tr("Limit reached")}</span>`
      : opp ? `<span>${tr("saves about {a}", { a: amt(opp.saving) })}</span>`
      : isPctCap ? `<span>${tr("Up to {pct}% of net income", { pct: Math.round(r.pctOfIncomeCap * 100) })}</span>`
      : r.deductionMultiplier > 1 ? `<span>${tr("{mult}% tax deduction", { mult: Math.round(r.deductionMultiplier * 100) })}</span>`
      : `<span>${tr("{a} left", { a: amt(r.cap - used) })}</span>`;
    return `<li><button type="button" class="tax-tile${full ? " is-full" : ""}${opp ? " is-room" : ""}${isOpen ? " is-open" : ""}"
        data-tax-relief-open="${r.id}" aria-expanded="${isOpen ? "true" : "false"}" aria-controls="tax-relief-detail">
      <span class="tax-tile-name">${escapeHtml(taxShort(r.label))}</span>
      <span class="tax-tile-val">${used > 0 ? amt(used) : escapeHtml(taxWhole(0))} <span class="tax-tile-cap">${capText}</span></span>
      <span class="tax-tile-bar"><span style="width:${isPctCap ? (used > 0 ? 50 : 0) : taxPct(used, r.cap)}%"></span></span>
      <span class="tax-tile-note">${note}</span>
    </button></li>`;
  }).join("");

  const detail = taxEl("tax-relief-detail");
  const r = live.find((x) => x.id === taxUi.reliefOpen);
  detail.hidden = !r;
  if (!r) { detail.innerHTML = ""; return; }
  const used = s.used[r.id] || 0;
  const opp = s.opportunities.find((o) => o.id === r.id);
  const inRelief = taxYearClaims(year).filter((c) => c.relief === r.id).sort((a, b) => (a.date < b.date ? 1 : -1));
  const subs = r.subs.map((x) => {
    const u = s.usedSub[`${r.id}:${x.id}`] || 0;
    return `<li><span>${escapeHtml(x.label)}</span><span class="tax-detail-sub-val">${u > 0 ? amt(u) : escapeHtml(taxWhole(0))} <span class="tax-tile-cap">${tr("of {cap}", { cap: escapeHtml(taxCap(x.cap)) })}</span></span>
      <span class="tax-tile-bar"><span style="width:${taxPct(u, x.cap)}%"></span></span></li>`;
  }).join("");
  detail.innerHTML = `
    <div class="tax-detail-head">
      <h3>${escapeHtml(r.label)}</h3>
      <button type="button" class="ghost icon-btn" data-tax-relief-open="${r.id}" aria-label="${tr("Close {name}", { name: escapeHtml(taxShort(r.label)) })}">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg>
      </button>
    </div>
    <p class="hint">${escapeHtml(r.hint)}</p>
    <p class="tax-detail-figure">${amt(used)} <span class="tax-tile-cap">${r.pctOfIncomeCap > 0 ? tr("up to {pct}% of net income", { pct: Math.round(r.pctOfIncomeCap * 100) }) : tr("of {cap} used", { cap: escapeHtml(taxCap(r.cap)) })}</span>${opp && opp.saving > 0 && s.inputs.income > 0 ? ` · ${tr("filling it saves about {a}", { a: amt(opp.saving) })}` : ""}</p>
    ${subs ? `<h4>${tr("Limits inside this relief")}</h4><ul class="tax-detail-subs">${subs}</ul>` : ""}
    <h4>${inRelief.length ? tr("Your claims ({n})", { n: inRelief.length }) : tr("No claims yet")}</h4>
    ${inRelief.length ? `<ul class="tax-detail-claims">${inRelief.slice(0, 6).map((c) => `<li><span>${escapeHtml(c.note || taxClaimShortLabel(c))}</span><span class="hint">${escapeHtml(taxDay(c.date))}</span><span>${amt(c.amount)}</span></li>`).join("")}</ul>` : ""}
    <button type="button" class="ghost tax-add" data-tax-relief-add="${r.id}">
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg>
      <span>${tr("Claim under {name}", { name: escapeHtml(taxShort(r.label)) })}</span>
    </button>`;
}

/* 4. Claims & receipts, filterable to the ones still missing a receipt. */
function taxRenderClaims(claims) {
  const missing = claims.filter((c) => !c.receiptId);
  const filterMissing = taxEl("tax-claims-filter").querySelector('[data-tax-filter="missing"]');
  filterMissing.textContent = missing.length ? tr("Needs receipt ({n})", { n: missing.length }) : tr("Needs receipt");
  taxEl("tax-claims-filter").hidden = !claims.length;
  for (const b of taxEl("tax-claims-filter").querySelectorAll("[data-tax-filter]")) {
    const on = b.dataset.taxFilter === taxUi.filter;
    b.classList.toggle("active", on);
    b.setAttribute("aria-pressed", on ? "true" : "false");
  }
  const list = taxUi.filter === "missing" ? missing : claims;
  const empty = taxEl("tax-claims-empty");
  empty.hidden = list.length > 0;
  if (!list.length) empty.innerHTML = claims.length
    ? tr("Every claim has its receipt.")
    : TAX_MODE === "vault_only"
      ? tr("No tax receipts saved yet. Tap Add to tag a receipt and keep an encrypted copy on this device.")
      : tr("Nothing claimed yet. Claim a spend from <em>To check</em>, or add one yourself.");
  taxEl("tax-claims").innerHTML = list.map((c) => {
    const docs = (c.docIds || []).length;
    const files = c.receiptId
      ? `<button type="button" class="ghost tax-chip is-ok" data-tax-view="${escapeHtml(c.id)}">${TAX_ICON.check}<span>${tr("Receipt")}${docs ? ` + ${docs}` : ""}</span></button>`
      : docs
        ? `<button type="button" class="ghost tax-chip" data-tax-view="${escapeHtml(c.id)}">${trn(docs, "{n} document", "{n} documents")}</button>
           <button type="button" class="ghost tax-chip is-warn" data-tax-docs="${escapeHtml(c.id)}">${tr("Add receipt")}</button>`
        : `<button type="button" class="ghost tax-chip is-warn" data-tax-docs="${escapeHtml(c.id)}">${tr("Add receipt")}</button>`;
    return `
    <li>
      <div class="tax-row-main">
        <strong>${escapeHtml(c.note || taxClaimShortLabel(c))}</strong>
        <span class="hint">${escapeHtml(taxDay(c.date))} · ${escapeHtml(taxClaimShortLabel(c))}</span>
      </div>
      <span class="tax-row-amt">${amt(c.amount)}</span>
      <div class="tax-row-actions">
        ${files}
        <button type="button" class="ghost" data-tax-edit="${escapeHtml(c.id)}" aria-label="${tr("Edit {name}", { name: escapeHtml(c.note || taxClaimShortLabel(c)) })}">${tr("Edit")}</button>
      </div>
    </li>`;
  }).join("");
}

/* 5. Your details: a summary that opens the form at the right field. */
function taxFamilyText() {
  const t = taxState();
  const fam = [];
  if (t.spouse) fam.push(tr("spouse with no income"));
  const kids = t.children + t.childrenPre + t.childrenTertiary;
  if (kids) fam.push(trn(kids, "{n} child", "{n} children"));
  if (t.disabledSelf || t.disabledSpouse || t.disabledChildren) fam.push(tr("disability relief"));
  return fam.length ? fam.join(", ").replace(/^./, (c) => c.toUpperCase()) : tr("Just me");
}

/* 5. Your details: one line when the salary is in, one prompt when it isn't. */
function taxRenderDetails(year, s) {
  const f = taxFigures(year);
  const hasIncome = s.inputs.income > 0;
  const wh = escapeHtml(TAX_TERMS.withholding), pen = escapeHtml(TAX_TERMS.pension);
  const bit = (html, cls) => `<span class="tax-facts-bit${cls ? " " + cls : ""}">${html}</span>`;
  taxEl("tax-facts").innerHTML = hasIncome ? [
    bit(amt(taxWhole(s.inputs.income))),
    f.pcb ? bit(`${wh} ${amt(taxWhole(f.pcb))}`) : bit(tr("{x} not added", { x: wh }), "tax-facts-none"),
    f.epf ? bit(`${pen} ${amt(taxWhole(f.epf))}`) : bit(tr("{x} not added", { x: pen }), "tax-facts-none"),
    escapeHtml(taxFamilyText()),
  ].join(" · ") : "";
  // One thing to do next, instead of a tile per missing figure.
  const prompt = taxEl("tax-details-prompt");
  const need = !hasIncome ? "income" : (!f.pcb && TAX_WITHHOLDING_MODE === "paye") ? "pcb" : "";
  prompt.hidden = !need;
  taxEl("btn-tax-numbers").hidden = !hasIncome;
  // Borang EA is Malaysia-specific; hide it for SGP, HKG, and custom rules.
  const isMy = !TAX_CUSTOM && TAX_PACK_CODE === "MYS";
  if (taxEl("btn-tax-ea")) taxEl("btn-tax-ea").hidden = !isMy || !!need;
  if (taxEl("tax-details-ea")) taxEl("tax-details-ea").hidden = !isMy;
  if (need) {
    const add = taxEl("tax-details-add");
    taxEl("tax-details-prompt-text").textContent = need === "income"
      ? tr("Add your salary to see your refund.")
      : tr("Add your {wh} to see your refund, not just your tax bill.", { wh: TAX_TERMS.withholding });
    add.textContent = need === "income" ? tr("Add salary") : tr("Add {wh}", { wh: TAX_TERMS.withholding });
    add.dataset.taxNumbers = need === "income" ? "tax-in-income" : "tax-in-pcb";
  }
  taxEl("tax-income-source").innerHTML = s.inputs.incomeSource === "typed" ? ""
    : hasIncome
      ? `${tr("Using {a} a year from your Monthly tab", { a: amt(s.inputs.income) })}${s.inputs.projected ? ` (${trn(s.inputs.months, "{n} month", "{n} months")} × 12)` : ""}. ${tr("If that is take-home pay, type your gross salary here.")}`
      : "";
  taxWizFill();
  taxEl("tax-footnote").textContent = TAX_CUSTOM
    ? tr("An estimate from the {table} rules you added. Check {who}'s figures before you file.", { table: TAX_COUNTRY ? `${TAX_TABLE_LABEL} (${TAX_COUNTRY})` : TAX_TABLE_LABEL, who: TAX_TERMS.authority })
    : tr("An estimate from the {who} {table} schedule. Check {who}'s figures before you file.", { who: TAX_TERMS.authority, table: TAX_TABLE_LABEL });
}

/* Reports: the way in, with the number. */
function taxRenderEntry(year, s, pending, claims) {
  const owe = s.inputs.income > 0 && s.balance < 0;
  taxEl("tax-entry-year").textContent = `${taxYearLabel(year)}`;
  const fig = taxEl("tax-entry-figure");
  fig.textContent = s.inputs.income > 0 ? (owe ? tr("To pay {a}", { a: fmtMoney(Math.abs(s.balance)) }) : fmtMoney(Math.abs(s.balance))) : tr("Add your income");
  fig.classList.toggle("is-owe", owe);
  const missing = claims.filter((c) => !c.receiptId).length;
  const bits = [];
  if (pending.length) bits.push(tr("{n} to check", { n: pending.length }));
  if (missing) bits.push(trn(missing, "{n} receipt to add", "{n} receipts to add"));
  if (!bits.length && s.savedByClaims > 0) bits.push(tr("claims saving you about {a}", { a: fmtMoney(s.savedByClaims) }));
  taxEl("tax-entry-sub").textContent = bits.join(" · ") || tr("Claims, receipts and your refund");
}

/* ---------- Your details: three steps (Salary, PCB and EPF, Family) ----------
   Presentation only. What is stored never changes shape: income, PCB and EPF
   are yearly figures in state.tax.figures[year]; a Monthly amount is saved
   as 12 times itself. */
const TAX_WIZ_STEPS = 3;
// Money inputs: element id → figure key and which Monthly / Yearly switch it follows.
const TAX_MONEY_FIELDS = { "tax-in-income": ["income", "pay"], "tax-in-pcb": ["pcb", "ded"], "tax-in-epf": ["epf", "ded"] };
const taxWiz = { step: 0, back: false, mode: { pay: "m", ded: "m" }, famOpen: false };

const taxCents = (n) => Math.round((Number(n) || 0) * 100);
// A yearly figure that is a whole number of sen a month can be shown as Monthly.
const taxDividesByTwelve = (yearly) => taxCents(yearly) % 12 === 0;
function taxWizShown(yearly, mode) {
  return mode === "m" ? Math.round(taxCents(yearly) / 12) / 100 : Math.round(taxCents(yearly)) / 100;
}

function taxWizStepOf(id) {
  const el = id && taxEl(id);
  const step = el && el.closest("[data-tax-step]");
  return step ? Number(step.dataset.taxStep) : 0;
}

// The yearly total a Monthly amount comes to, under its field.
function taxWizTotal(id) {
  const [, group] = TAX_MONEY_FIELDS[id];
  const out = taxEl(`tax-total-${id.slice(7)}`);
  const v = taxNumber(taxEl(id));
  out.innerHTML = taxWiz.mode[group] === "m" && v > 0 ? `= ${tr("{a} a year", { a: amt(Math.round(v * 1200) / 100) })}` : "";
}

// Paints the dialog from what is stored. Safe to call any time; a field
// being typed in is left alone.
function taxWizFill() {
  const dlg = taxEl("tax-numbers-dialog");
  if (!dlg) return;
  const t = taxState();
  const f = taxFigures(taxYear());
  for (const [id, [key, group]] of Object.entries(TAX_MONEY_FIELDS)) {
    const el = taxEl(id);
    if (document.activeElement !== el) {
      const v = taxWizShown(f[key], taxWiz.mode[group]);
      el.value = v ? v : "";
    }
    taxWizTotal(id);
  }
  dlg.querySelectorAll("[data-tax-period]").forEach((b) => {
    const [group, mode] = b.dataset.taxPeriod.split(":");
    const on = taxWiz.mode[group] === mode;
    b.classList.toggle("active", on);
    b.setAttribute("aria-pressed", on ? "true" : "false");
  });
  dlg.querySelectorAll("[data-tax-per]").forEach((el) => { el.textContent = tr(taxWiz.mode[el.dataset.taxPer] === "m" ? "a month" : "a year"); });
  for (const [id, key] of TAX_NUM_FIELDS) {
    const n = t[key] || 0;
    taxEl(id).value = n;
    dlg.querySelector(`[data-tax-dec="${id}"]`).disabled = n <= 0;
    dlg.querySelector(`[data-tax-inc="${id}"]`).disabled = n >= 20;
  }
  for (const [id, key] of TAX_FLAG_FIELDS) taxEl(id).checked = !!t[key];
  const kids = TAX_NUM_FIELDS.some(([, key]) => t[key] > 0);
  const flags = TAX_FLAG_FIELDS.some(([, key]) => t[key]);
  const famOpen = taxWiz.famOpen || kids;
  taxEl("tax-fam-fields").hidden = !famOpen;
  taxEl("tax-fam-just").hidden = famOpen;
  taxEl("tax-fam-add").setAttribute("aria-expanded", famOpen ? "true" : "false");
  taxEl("tax-fam-just-text").textContent = tr(flags ? "No children" : "Just me");
  if (flags) taxEl("tax-more").open = true;
  // Steps, dots and buttons.
  const last = taxWiz.step === TAX_WIZ_STEPS - 1;
  dlg.querySelectorAll("[data-tax-step]").forEach((sec) => { sec.hidden = Number(sec.dataset.taxStep) !== taxWiz.step; });
  [...taxEl("tax-wiz-dots").children].forEach((dot, i) => {
    dot.classList.toggle("is-on", i === taxWiz.step);
    dot.classList.toggle("is-done", i < taxWiz.step);
  });
  taxEl("tax-wiz-back").hidden = taxWiz.step === 0;
  taxEl("tax-numbers-done").textContent = tr(last ? "Done" : "Next");
}

// Saves a money field as its yearly figure. Only a real edit writes: a
// yearly amount merely looked at in Monthly keeps its exact stored value.
function taxWizCommit(id) {
  const [key, group] = TAX_MONEY_FIELDS[id];
  const mode = taxWiz.mode[group];
  const typed = Math.round(taxCents(taxNumber(taxEl(id)))) / 100;
  const stored = taxFigures(taxYear())[key] || 0;
  if (typed === taxWizShown(stored, mode)) return;
  taxSetFigure(key, mode === "m" ? Math.round(typed * 1200) / 100 : typed);
}

function taxWizGo(step) {
  const dlg = taxEl("tax-numbers-dialog");
  for (const id of Object.keys(TAX_MONEY_FIELDS)) taxWizCommit(id);
  if (step >= TAX_WIZ_STEPS) { dlg.close(); return; }
  taxWiz.back = step < taxWiz.step;
  taxWiz.step = Math.max(0, step);
  taxWizFill();
  const sec = dlg.querySelector(`[data-tax-step="${taxWiz.step}"]`);
  // Replay the entrance (CSS skips it under reduced motion).
  sec.classList.remove("is-in", "is-back");
  void sec.offsetWidth;
  sec.classList.add("is-in");
  sec.classList.toggle("is-back", taxWiz.back);
  sec.querySelector("h3")?.focus();
}

// Opens at step 1 with what is stored filled in; a caller that names a field
// (a "type your yearly income" link, the Add PCB prompt) lands on its step.
function taxOpenNumbers(focusId) {
  const dlg = taxEl("tax-numbers-dialog");
  if (!dlg) return;
  const t = taxState();
  const f = taxFigures(taxYear());
  // Monthly by default; a yearly figure that isn't a clean monthly amount
  // opens as Yearly so it reads exactly as it was saved.
  taxWiz.mode.pay = taxDividesByTwelve(f.income) ? "m" : "y";
  taxWiz.mode.ded = taxDividesByTwelve(f.pcb) && taxDividesByTwelve(f.epf) ? "m" : "y";
  taxWiz.famOpen = false;
  taxEl("tax-more").open = TAX_FLAG_FIELDS.some(([, key]) => t[key]);
  taxWiz.step = taxWizStepOf(focusId);
  dlg.querySelectorAll(".tax-wiz-step").forEach((sec) => sec.classList.remove("is-in", "is-back"));
  taxWizFill();
  if (typeof dlg.showModal === "function") dlg.showModal(); else dlg.setAttribute("open", "");
  const el = focusId && taxEl(focusId);
  if (el && typeof el.focus === "function" && el.tagName === "INPUT") setTimeout(() => { el.focus(); if (el.select) el.select(); }, 30);
}

/* ---------- Borang EA (C.P.8A) scanner ----------
   The employer's yearly EA form, read on the phone (a PDF's text layer with
   pdf.js, or OCR of a scanned PDF / photo, the same readers as statements in
   statement.js), labelled by ea-extract.js, confirmed here, then saved as
   that year's details through taxSetFigure — the same yearly figures the
   details dialog writes. Only figures the form prints are filled; a total
   that doesn't match its items is flagged "Check", never adjusted. Free, no
   scan quota. The file and pictures are dropped after reading. */
const EA_TO_FIGURE = { bTotal: "income", d1: "pcb", e1: "epf" };
const EA_UNUSED = ["d2", "d3", "d4", "d5"];
const eaUi = { file: null, res: null, values: {}, printedYear: 0, ai: new Set(), seq: 0, photo: null, text: "", assisting: false, retried: false };
const eaEl = (id) => document.getElementById(id);
function eaSay(msg) { const el = eaEl("ea-status"); if (el) { el.textContent = msg || ""; el.hidden = !msg; } }
const eaField = (id) => (typeof EA_FIELDS !== "undefined" ? EA_FIELDS : []).find((f) => f.id === id);
const eaLabel = (id) => { const f = eaField(id); return f ? `${f.code} ${tr(f.label)}`.trim() : id; };

// Years an EA can be saved to: the ones tax-data.js has figures for, from
// the year before its first (last year's EA arrives in the new year, and the
// schedule's nearest-year rule covers it) to this year, plus the year on screen.
function taxEaYears() {
  const ys = new Set(Object.keys(TAX_SCHEDULE.income_tax_by_ya || {}).map(Number).filter(Boolean));
  for (const cat of TAX_SCHEDULE.tax_relief_categories || []) for (const it of cat.items || []) taxLimitYears(it).forEach((y) => ys.add(y));
  const now = new Date().getFullYear();
  const known = [...ys].sort((a, b) => a - b);
  const out = new Set([taxYear()]);
  if (known.length) for (let y = known[0] - 1; y <= Math.min(now, known[known.length - 1]); y++) out.add(y);
  return [...out].sort((a, b) => b - a);
}

function taxOpenEa() {
  const dlg = eaEl("ea-dialog");
  if (!dlg) return;
  eaUi.file = null; eaUi.res = null; eaUi.values = {}; eaUi.printedYear = 0; eaUi.ai = new Set(); eaUi.seq++;
  eaUi.photo = null; eaUi.text = ""; eaUi.assisting = false; eaUi.retried = false;
  eaRetrySync();
  eaEl("ea-pick").hidden = false;
  eaEl("ea-scan").hidden = !(typeof duitfulKit === "function" && duitfulKit("scanDocument"));
  eaEl("ea-password").hidden = true;
  eaEl("ea-review").hidden = true;
  eaEl("ea-save").hidden = true;
  eaSay("");
  if (typeof dlg.showModal === "function") dlg.showModal(); else dlg.setAttribute("open", "");
}

const eaPageSay = (n, of) => eaSay(tr("Reading page {n} of {m} on your phone…", { n, m: of }));
// The password lives only in this call and is never kept.
async function eaFromFile(file, password) {
  eaUi.file = file;
  eaSay(tr("Reading on your phone…"));
  let read, data = null;
  try {
    data = await file.arrayBuffer();
    read = await readStatementPdf(data, password);
  } catch (e) {
    const code = e && e.code;
    if (code === "password" || code === "wrong-password") {
      eaEl("ea-pick").hidden = true;
      eaEl("ea-password").hidden = false;
      eaSay(code === "wrong-password" ? tr("That password didn't open it.") : "");
      setTimeout(() => eaEl("ea-pw")?.focus(), 30);
      return null;
    }
    if (code !== "scanned" || !data) { eaSay(tr("Couldn't read this PDF.")); return null; }
    eaUi.photo = null;
    try { read = await readStatementScanPdf(data, password, eaPageSay, eaKeepOpts()); }
    catch { eaSay(tr("Couldn't read any text on this. Try a sharper photo.")); eaUi.seq++; eaUi.text = ""; eaUi.retried = false; eaRetrySync(); return null; }
  }
  eaUi.file = null;
  return eaShow(read);
}

async function eaFromPhotos(sources) {
  eaUi.file = null;
  let read;
  eaUi.photo = null;
  try { read = await readStatementPhotos(sources, eaPageSay, eaKeepOpts()); }
  catch { eaSay(tr("Couldn't read any text on this. Try a sharper photo.")); eaUi.seq++; eaUi.text = ""; eaUi.retried = false; eaRetrySync(); return null; }
  return eaShow(read);
}

function eaShow(read) {
  const res = eaExtract(read.lines);
  // Each read gets its own number, so a late AI+ answer for an earlier file
  // can never land on the one now on screen.
  const seq = ++eaUi.seq;
  eaUi.text = eaReadText(read);
  eaUi.retried = false;
  eaUi.assisting = true;
  const shown = eaShowRes(res);
  eaCloudAssist(read, res, seq).catch(() => {}).finally(() => {
    if (eaUi.seq !== seq) return;
    eaUi.assisting = false;
    eaRetrySync();
  });
  return shown;
}

/* "Read again with Kira AI+" (1.108.0). Only for a scanned form or photos
   (a PDF with a text layer is already read exactly), only with a cloud tier
   switched on, and only while figures are still missing. The first page is
   kept downscaled in memory (never in the vault) and dropped when the sheet
   closes or a new file is picked. The answer fills EMPTY boxes only, tagged
   AI+; every figure is one the form prints (checked on the server against
   the phone's text and the model's own reading of the photo); the Section B
   total is never filled or adjusted. One read per form. */
function eaKeepOpts() {
  if (!(typeof aiRetryAllowed === "function" && aiRetryAllowed() && typeof aiCloudImage === "function")) return undefined;
  return { keepFirst: async (canvas) => { eaUi.photo = await aiCloudImage(canvas); } };
}
function eaReadText(read) {
  return ((read && read.lines) || []).map((l) => (typeof l === "string" ? l : String((l && l.text) || ""))).join("\n").slice(0, 16000);
}
function eaRetrySync() {
  const btn = eaEl("ea-ai-retry");
  if (!btn) return;
  const dlg = eaEl("ea-dialog");
  // No figures, or nothing the phone could read at all: still worth a try.
  const missing = eaUi.res ? eaWantsCloud(eaUi.res) : true;
  btn.hidden = !(dlg && dlg.open && eaUi.photo && !eaUi.assisting && !eaUi.retried && missing
    && typeof aiRetryAllowed === "function" && aiRetryAllowed() && typeof aiCloudReadEa === "function");
  // The sheet's privacy line says what the button sends while it is there.
  const priv = eaEl("ea-privacy");
  if (priv) priv.textContent = btn.hidden ? tr("Read on your phone. Nothing is uploaded.")
    : tr("Read on your phone. Read again sends a smaller copy of page 1 to Kira AI+.");
}
async function eaRetryRead() {
  if (!eaUi.photo || eaUi.retried || eaUi.assisting) return;
  const seq = eaUi.seq;
  const res = eaUi.res || { fields: {}, year: 0 };
  const wasEmpty = !Object.keys(res.fields).length;
  const btn = eaEl("ea-ai-retry");
  eaUi.retried = true;
  eaUi.assisting = true;
  if (btn) btn.disabled = true;
  const input = { image: eaUi.photo.image, imageMime: eaUi.photo.imageMime };
  if (eaUi.text.trim()) input.text = eaUi.text;
  let ai = null;
  try { ai = await aiCloudReadEa(input); } catch { ai = null; }
  if (btn) btn.disabled = false;
  const dlg = eaEl("ea-dialog");
  if (!dlg || !dlg.open || eaUi.seq !== seq) return;
  eaUi.assisting = false;
  const added = ai && typeof ai === "object" ? eaMergeAi(res, ai, "", { image: true }) : null;
  if (!added || (!added.ids.size && !added.year)) {
    eaRetrySync();
    eaSay(tr("Kira AI+ couldn't read this one. Nothing was changed."));
    return;
  }
  if (wasEmpty) eaShowRes(res);
  else {
    for (const id of added.ids) eaUi.values[id] = res.fields[id].value;
    if (added.year) { eaUi.printedYear = added.year; eaFillYears(res); }
  }
  added.ids.forEach((id) => eaUi.ai.add(id));
  eaRenderKeepFocus();
  eaRetrySync();
  eaSay(tr("Kira AI+ filled what the form prints. Check each figure before you save."));
}

function eaShowRes(res) {
  eaEl("ea-password").hidden = true;
  eaUi.ai = new Set();
  if (!Object.keys(res.fields).length) {
    eaEl("ea-pick").hidden = false;
    eaSay(tr("No EA figures found. Is this a Borang EA?"));
    return res;
  }
  eaUi.res = res;
  eaUi.printedYear = res.year;
  eaUi.values = Object.fromEntries(Object.entries(res.fields).map(([id, f]) => [id, f.value]));
  eaEl("ea-pick").hidden = true;
  eaSay("");
  eaFillYears(res);
  eaEl("ea-review").hidden = false;
  eaEl("ea-save").hidden = false;
  eaRender();
  return res;
}

function eaFillYears(res) {
  const years = taxEaYears();
  const sel = eaEl("ea-year");
  const has = years.includes(res.year);
  sel.innerHTML = (has ? "" : `<option value="">${escapeHtml(tr("Pick a year"))}</option>`)
    + years.map((y) => `<option value="${y}">${escapeHtml(taxYearLabel(y))}</option>`).join("");
  sel.value = has ? String(res.year) : "";
}

/* Duitful AI+ (optional cloud subscription): a second reader for what the
   on-device labelling left empty. Only when aiCloudAllowed(); a failure or an
   answer the form doesn't print leaves everything as it was. It fills EMPTY
   boxes only (never one the labelling found or the user typed in), every
   figure must appear in the text, the Section B total is never adjusted (a
   total that doesn't equal its lines stays tagged Check) and never filled by
   AI+ either (a total the form doesn't print stays "Not printed", offered as
   "Use the items"), and Save still goes through taxSetFigure. */
const EA_AI_MAP = { b1a: "b1a", b1b: "b1b", b1c: "b1c", b1d: "b1d", b1e: "b1e", b2: "b2", b3: "b3", b4: "b4", b5: "b5", d1: "d1", d2: "d2", d3: "d3", d4: "d4", d5: "d5", e1: "e1", e2: "e2" };
function eaWantsCloud(res) {
  const f = res.fields;
  return !res.year || !Object.keys(f).length || !f.bTotal || !f.d1 || !f.e1 || !f.e2 || !EA_INCOME_PARTS.some((id) => f[id]);
}
/* Puts an AI+ answer into EMPTY boxes. With the phone's text (the text-only
   pass) every figure must be in it; a photo read (opts.image) was already
   checked by the server against the phone's text plus the model's reading
   of the photo. The Section B total is never filled. */
function eaMergeAi(res, ai, text, opts) {
  const image = !!(opts && opts.image);
  const printed = (n) => image || aiAmountInText(n, text);
  const ids = new Set();
  for (const [k, id] of Object.entries(EA_AI_MAP)) {
    const n = Number(ai[k]);
    if (ai[k] == null || !Number.isFinite(n) || n < 0 || res.fields[id]) continue;
    if (!printed(n)) continue;                                       // printed on the form, or not at all
    if (eaUi.res === res && eaUi.values[id] != null) continue;      // the user typed there
    res.fields[id] = { value: Math.round(n * 100) / 100, line: "", ai: true };
    ids.add(id);
  }
  // Pension total (C) only when the form's own C lines weren't found.
  const c = Number(ai.c);
  if (ai.c != null && Number.isFinite(c) && c > 0 && !res.fields.c1 && !res.fields.c2 && printed(c)) {
    res.fields.c1 = { value: Math.round(c * 100) / 100, line: "", ai: true };
    ids.add("c1");
  }
  let year = 0;
  if (!res.year && Number.isInteger(ai.year) && ai.year >= 2015 && ai.year <= 2035 && (image || text.includes(String(ai.year)))) { year = ai.year; res.year = year; }
  if (ids.size || year) {
    // The check is recomputed from what is there; a printed total is never changed.
    const parts = EA_INCOME_PARTS.filter((id) => res.fields[id]);
    res.parts = parts;
    res.sumB = Math.round(parts.reduce((s, id) => s + res.fields[id].value * 100, 0)) / 100;
    res.totalCheck = !res.fields.bTotal || !parts.length ? "none" : Math.abs(res.fields.bTotal.value - res.sumB) < 0.005 ? "ok" : "mismatch";
  }
  return { ids, year };
}
async function eaCloudAssist(read, res, seq) {
  if (!(typeof aiCloudAllowed === "function" && aiCloudAllowed() && typeof aiCloudReadEa === "function")) return;
  if (!eaWantsCloud(res)) return;
  const text = (read.lines || []).map((l) => (typeof l === "string" ? l : String((l && l.text) || ""))).join("\n").slice(0, 16000);
  if (!text.trim()) return;
  const dlg = eaEl("ea-dialog");
  const wasEmpty = !Object.keys(res.fields).length;
  eaSay(tr("Double-checking with Duitful AI+ (cloud)…"));
  let ai = null;
  try { ai = await aiCloudReadEa({ text }); } catch { ai = null; }
  const stale = !dlg || !dlg.open || (seq != null && eaUi.seq !== seq) || (!wasEmpty && eaUi.res !== res);
  if (stale) return;
  const nothing = () => eaSay(wasEmpty ? tr("No EA figures found. Is this a Borang EA?") : "");
  if (!ai || typeof ai !== "object") { nothing(); return; }
  const merged = eaMergeAi(res, ai, text, {});
  const added = merged.ids;
  const year = merged.year;
  if (!added.size && !year) { nothing(); return; }
  if (wasEmpty) {
    eaShowRes(res);
  } else {
    for (const id of added) eaUi.values[id] = res.fields[id].value;
    if (year) { eaUi.printedYear = year; eaFillYears(res); }
    eaSay("");
  }
  added.forEach((id) => eaUi.ai.add(id));
  eaRenderKeepFocus();
}

// The answer can land while someone types in a box: re-render, then put the
// box they were in back with exactly what they had typed.
function eaRenderKeepFocus() {
  const a = document.activeElement;
  const id = a && a.dataset && a.dataset.eaIn ? a.id : "";
  const raw = id ? a.value : "";
  eaRender();
  if (!id) return;
  const el = eaEl(id);
  if (!el) return;
  el.value = raw;
  el.focus();
}

const eaYear = () => Number(eaEl("ea-year").value) || 0;
const eaNum = (v) => (v == null || v === "" ? "" : String(v));

function eaRow(id, { tagId } = {}) {
  const v = eaUi.values[id];
  return `<li class="ea-row" data-ea-row="${id}">
      <label class="ea-label" for="ea-in-${id}">${escapeHtml(eaLabel(id))}</label>
      <input type="number" class="ea-in" id="ea-in-${id}" data-ea-in="${id}" step="0.01" min="0" inputmode="decimal" value="${eaNum(v)}" placeholder="—" />
      <span class="ea-tags" id="ea-tags-${tagId || id}"></span>
    </li>`;
}

function eaRender() {
  const res = eaUi.res;
  if (!res) return;
  // Lines printed as 0.00 still count in the check, but take no room.
  const parts = EA_INCOME_PARTS.filter((id) => res.fields[id] && res.fields[id].value > 0);
  eaEl("ea-income").innerHTML = parts.map((id) => eaRow(id)).join("") + eaRow("bTotal").replace('class="ea-row"', 'class="ea-row is-total"');
  eaEl("ea-deduct").innerHTML = ["d1", "e1", "e2"].concat(res.fields.eis ? ["eis"] : []).map((id) => eaRow(id)).join("");
  const unused = EA_UNUSED.filter((id) => res.fields[id] && res.fields[id].value > 0);
  eaEl("ea-unused-wrap").hidden = !unused.length;
  eaEl("ea-unused").innerHTML = unused.map((id) => `<li class="ea-row">
      <span class="ea-label">${escapeHtml(eaLabel(id))}${eaUi.ai.has(id) ? ' <span class="ai-plus-badge" translate="no">AI+</span>' : ""}</span><span class="ea-fixed">${amt(res.fields[id].value)}</span>
    </li>`).join("");
  eaPaint();
}

// Small "AI+" tag on every figure Duitful AI+ supplied (after eaPaint's tags).
function eaAiTags() {
  for (const id of eaUi.ai) {
    const el = eaEl(`ea-tags-${id}`);
    if (el && !el.querySelector(".ai-plus-badge")) el.insertAdjacentHTML("beforeend", `<span class="ai-plus-badge" translate="no">AI+</span>`);
  }
}

// Tags and the year note, from what is in the boxes now.
function eaPaint() {
  const res = eaUi.res;
  if (!res) return;
  const y = eaYear();
  const v = eaUi.values;
  const before = y ? taxFigures(y) : { income: 0, pcb: 0, epf: 0 };
  const tag = (cls, html) => `<span class="ea-tag${cls ? " " + cls : ""}">${html}</span>`;
  const set = (id, html) => { const el = eaEl(`ea-tags-${id}`); if (el) el.innerHTML = html; };
  const parts = EA_INCOME_PARTS.filter((id) => res.fields[id]);
  const sum = Math.round(parts.reduce((s, id) => s + (Number(v[id]) || 0) * 100, 0)) / 100;
  for (const id of parts) set(id, "");  // (rows only exist for figures above 0)
  // Total income: printed, or offered as the items added up — never filled unasked.
  const tot = [];
  if (v.bTotal == null) {
    tot.push(tag("is-missing", escapeHtml(tr("Not printed"))));
    if (sum > 0) tot.push(`<button type="button" class="ea-use-sum" data-ea-sum>${tr("Use the items: {a}", { a: amt(sum) })}</button>`);
  } else if (parts.length && Math.abs(v.bTotal - sum) >= 0.005) {
    tot.push(tag("is-check", escapeHtml(tr("Check"))), tag("", tr("items add up to {a}", { a: amt(sum) })));
  }
  for (const [id, key] of Object.entries(EA_TO_FIGURE)) {
    const out = id === "bTotal" ? tot : [];
    if (id !== "bTotal" && v[id] == null) out.push(tag("is-missing", escapeHtml(tr("Not found"))));
    if (v[id] != null && before[key] > 0 && Math.abs(before[key] - v[id]) >= 0.005) out.push(tag("", tr("Replaces {a}", { a: amt(before[key]) })));
    set(id, out.join(""));
  }
  // SOCSO and EIS become one SOCSO / EIS claim.
  const socso = Math.round(((Number(v.e2) || 0) + (Number(v.eis) || 0)) * 100) / 100;
  const old = y ? taxEaSocsoClaim(y) : null;
  const so = [];
  if (v.e2 == null) so.push(tag("is-missing", escapeHtml(tr("Not found"))));
  if (socso > 0 && y && taxReliefFor(y, "socso")) {
    so.push(old && Math.abs(old.amount - socso) >= 0.005 ? tag("", tr("Replaces {a}", { a: amt(old.amount) })) : old ? "" : tag("", escapeHtml(tr("Adds a SOCSO / EIS claim"))));
  }
  set("e2", so.join(""));
  // Which year it saves to.
  const note = eaEl("ea-year-note");
  const msg = !y ? tr("The form says {year}. Pick the year it is for.", { year: eaUi.printedYear || "—" })
    : y !== taxYear() ? tr("Saves to {ya}, not {now} on screen.", { ya: taxYearLabel(y), now: taxYearLabel(taxYear()) })
    : eaUi.printedYear && y !== eaUi.printedYear ? tr("The form says {year}.", { year: eaUi.printedYear }) : "";
  note.textContent = msg;
  note.hidden = !msg;
  eaEl("ea-save").disabled = !y;
  eaAiTags();
}

// The SOCSO / EIS claim an earlier EA made for that year.
function taxEaSocsoClaim(year) {
  return taxState().claims.find((c) => c.relief === "socso" && !c.entryId && c.note === "Borang EA" && c.date.startsWith(`${year}-`)) || null;
}

function eaSave() {
  const y = eaYear();
  if (!y || !eaUi.res) return;
  const v = eaUi.values;
  for (const [id, key] of Object.entries(EA_TO_FIGURE)) if (v[id] != null) taxSetFigure(key, v[id], y);
  const socso = Math.round(((Number(v.e2) || 0) + (Number(v.eis) || 0)) * 100) / 100;
  if (socso > 0 && taxReliefFor(y, "socso")) {
    const old = taxEaSocsoClaim(y);
    if (old) old.amount = socso;
    else { const c = coerceTaxClaim({ relief: "socso", amount: socso, date: `${y}-12-31`, note: "Borang EA" }); if (c) taxState().claims.push(c); }
  }
  const moved = y !== taxYear();
  if (moved) taxState().year = y;
  save();
  eaUi.res = null; eaUi.values = {};
  eaEl("ea-dialog").close();
  renderTax();
  toast(moved ? tr("EA form saved to {ya}", { ya: taxYearLabel(y) }) : tr("EA form saved"));
}

document.addEventListener("click", (e) => {
  const el = e.target instanceof Element ? e.target : null;
  if (!el) return;
  if (el.closest("[data-tax-ea]")) {
    // From the details dialog: keep what was typed, then open on top of it.
    if (taxEl("tax-numbers-dialog")?.open) for (const id of Object.keys(TAX_MONEY_FIELDS)) taxWizCommit(id);
    taxOpenEa();
  } else if (el.closest("[data-ea-sum]") && eaUi.res) {
    const parts = EA_INCOME_PARTS.filter((id) => eaUi.res.fields[id]);
    eaUi.values.bTotal = Math.round(parts.reduce((s, id) => s + (Number(eaUi.values[id]) || 0) * 100, 0)) / 100;
    eaEl("ea-in-bTotal").value = eaUi.values.bTotal;
    eaPaint();
  }
});
eaEl("ea-choose")?.addEventListener("click", () => eaEl("ea-file")?.click());
eaEl("ea-file")?.addEventListener("change", (e) => {
  const files = Array.from(e.target.files || []);
  e.target.value = "";
  const photos = files.filter((f) => /^image\//.test(f.type || ""));
  const pdf = files.find((f) => !/^image\//.test(f.type || ""));
  if (pdf) eaFromFile(pdf).catch(() => eaSay(tr("Couldn't read this PDF.")));
  else if (photos.length) eaFromPhotos(photos).catch(() => eaSay(tr("Couldn't read any text on this. Try a sharper photo.")));
});
eaEl("ea-scan")?.addEventListener("click", async () => {
  const kit = typeof duitfulKit === "function" ? duitfulKit("scanDocument") : null;
  if (!kit) { eaEl("ea-file")?.click(); return; }
  try {
    const res = await kit.scanDocument({
      allowGallery: true, pageLimit: 2,
      labels: { title: tr("Scan pages"), camera: tr("Scan with camera"), photo: tr("Choose photo"), cancel: tr("Cancel") },
    });
    const pages = res && Array.isArray(res.images) ? res.images.filter((s) => typeof s === "string" && s.startsWith("data:image/")) : [];
    if (pages.length) await eaFromPhotos(pages);
  } catch (err) {
    if (!(err && err.code === "CANCELLED")) eaSay(tr("Couldn't read any text on this. Try a sharper photo."));
  }
});
eaEl("ea-pw-open")?.addEventListener("click", () => {
  const pw = eaEl("ea-pw");
  const value = pw ? pw.value : "";
  if (pw) pw.value = "";                       // never kept
  if (eaUi.file && value) eaFromFile(eaUi.file, value).catch(() => eaSay(tr("Couldn't read this PDF.")));
});
eaEl("ea-pw")?.addEventListener("keydown", (e) => { if (e.key === "Enter") { e.preventDefault(); eaEl("ea-pw-open")?.click(); } });
eaEl("ea-cancel")?.addEventListener("click", () => { eaUi.file = null; eaUi.res = null; eaUi.photo = null; eaEl("ea-dialog")?.close(); });
eaEl("ea-ai-retry")?.addEventListener("click", () => { eaRetryRead().catch(() => {}); });
eaEl("ea-save")?.addEventListener("click", eaSave);
eaEl("ea-year")?.addEventListener("change", eaPaint);
eaEl("ea-review")?.addEventListener("input", (e) => {
  const t = e.target;
  if (!(t instanceof HTMLInputElement) || !t.dataset.eaIn) return;
  const n = t.value.trim() === "" ? null : Number(t.value);
  eaUi.values[t.dataset.eaIn] = n != null && Number.isFinite(n) && n >= 0 ? Math.round(n * 100) / 100 : null;
  eaPaint();
});
// Nothing read stays around once the sheet closes (also on auto-lock).
eaEl("ea-dialog")?.addEventListener("close", () => {
  if (eaEl("ea-dialog")?.open) return;
  eaUi.file = null; eaUi.res = null; eaUi.values = {}; eaUi.photo = null; eaUi.text = "";
  eaRetrySync();
  if (eaEl("ea-income")) { eaEl("ea-income").innerHTML = ""; eaEl("ea-deduct").innerHTML = ""; eaEl("ea-unused").innerHTML = ""; }
});

/* ---------- export ---------- */

function taxClaimsCSV(year) {
  const esc = (v) => csvEscape(v);
  const vault = TAX_MODE === "vault_only";
  const lines = [[
    "Date",
    vault ? "Category" : "Relief",
    "Amount",
    "Note",
    "Receipt saved",
    "Other documents",
  ].join(",")];
  for (const c of taxYearClaims(year).sort((a, b) => (a.date < b.date ? -1 : 1))) {
    lines.push([c.date, taxClaimLabel(c), c.amount.toFixed(2), c.note, c.receiptId ? "Yes" : "No", (c.docIds || []).length].map(esc).join(","));
  }
  if (!vault) {
    const s = taxSummary(year);
    lines.push("");
    lines.push(["Relief", "Claimed", "Limit"].join(","));
    for (const r of taxReliefsFor(year)) {
      if (s.used[r.id] > 0) {
        const capLabel = r.pctOfIncomeCap > 0 ? `${Math.round(r.pctOfIncomeCap * 100)}% net income` : r.cap;
        lines.push([r.label, s.used[r.id].toFixed(2), capLabel].map(esc).join(","));
      }
    }
  }
  return lines.join("\n");
}

async function taxExportClaims() {
  const year = taxYear();
  const csv = taxClaimsCSV(year);
  if (typeof isNative === "function" && isNative()) {
    try {
      await navigator.clipboard.writeText(csv);
      notify(tr("Tax claims for {year} copied to the clipboard. Paste them into Notes or an email.", { year: taxYearLabel(year) }));
    } catch { notify(tr("Couldn't copy to the clipboard.")); }
    return;
  }
  const url = URL.createObjectURL(new Blob([csv], { type: "text/csv;charset=utf-8" }));
  const a = document.createElement("a");
  a.href = url;
  a.download = `duitful-tax-claims-${year}.csv`;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

/* ---------- wiring ---------- */

// Family and status inputs: element id → tax-state key.
const TAX_NUM_FIELDS = [
  ["tax-in-children", "children"], ["tax-in-children-pre", "childrenPre"],
  ["tax-in-children-tertiary", "childrenTertiary"], ["tax-in-disabled-children", "disabledChildren"],
];
const TAX_FLAG_FIELDS = [
  ["tax-in-spouse", "spouse"], ["tax-in-disabled-self", "disabledSelf"], ["tax-in-disabled-spouse", "disabledSpouse"],
];

function taxNumber(el) { const n = Number(el.value); return Number.isFinite(n) && n >= 0 ? n : 0; }

// `year` defaults to the one on screen; the EA scanner names the form's own.
function taxSetFigure(key, value, year) {
  const t = taxState();
  const yr = year || taxYear();
  t.figures[String(yr)] = { ...taxFigures(yr), [key]: value };
  save();
  renderTax();
}

document.addEventListener("click", (e) => {
  const el = e.target instanceof Element ? e.target : null;
  if (!el) return;
  const hit = (sel) => el.closest(sel);
  let b;
  if ((b = hit("[data-tax-claim]"))) {
    taxOpenReview([{ kind: "entry", entryId: b.dataset.taxClaim, relief: b.dataset.taxRelief, year: taxYear() }], "year", taxYear());
  } else if ((b = hit("[data-tax-docs]"))) {
    taxOpenReview([{ kind: "claim", claimId: b.dataset.taxDocs, year: taxYear() }], "year", taxYear());
  } else if (hit("#btn-tax-review")) {
    // Spends the keywords miss get one look from the phone's AI first (you
    // see it think), then the review opens with whatever it found.
    const open = () => {
      const items = taxReviewItems(taxYear());
      if (items.length) taxOpenReview(items, "year", taxYear());
      else toast(tr("All sorted — nothing left to review for {ya}", { ya: taxYearLabel(taxYear()) }));
    };
    if (taxAiOn() && !taxAiBusy && taxAiCandidates(new Date()).length) {
      taxAiMatchRun(new Date(), { overlay: true }).catch(() => 0).then(() => { renderTax(); open(); });
    } else open();
  } else if (hit("#tax-review-yes")) taxReviewYes();
  else if (hit("#tax-review-no")) taxReviewNo();
  else if (hit("#tax-review-later")) { if (taxReview) taxReviewGo(taxReview.i + 1); }
  else if (hit("#tax-review-save")) taxReviewSaveDocs();
  else if (hit("#tax-review-skipdocs")) { if (taxReview) taxReviewGo(taxReview.i + 1); }
  else if (hit("#tax-review-stop")) taxFinishReview();
  else if ((b = hit("[data-tax-unstage]"))) {
    if (taxReview) {
      const k = b.dataset.taxUnstage;
      if (k === "receipt") taxReview.staged.receipt = null;
      else taxReview.staged.docs.splice(Number(k.slice(4)), 1);
      taxReviewRender();
    }
  }
  else if ((b = hit("[data-tax-skip]"))) {
    const t = taxState();
    if (!t.skipped.includes(b.dataset.taxSkip)) t.skipped.push(b.dataset.taxSkip);
    save(); renderTax();
    taxEl("tax-pending").querySelector("[data-tax-claim]")?.focus();
  } else if ((b = hit("[data-tax-edit]"))) taxOpenClaim({ claimId: b.dataset.taxEdit });
  else if ((b = hit("[data-tax-view]"))) taxViewReceipt(b.dataset.taxView);
  else if (hit("[data-tax-enable]")) taxEnable();
  else if (hit("#tax-intro-go")) { taxHomeDone(); document.getElementById("tabbtn-tax")?.click(); }
  else if (hit("#tax-intro-no")) taxHomeDone();
  else if ((b = hit("[data-tax-relief-open]"))) {
    const id = b.dataset.taxReliefOpen;
    taxUi.reliefOpen = taxUi.reliefOpen === id ? "" : id;
    renderTax();
    if (taxUi.reliefOpen) {
      taxEl("tax-relief-detail").scrollIntoView({ block: "nearest", behavior: typeof prefersReducedMotion === "function" && prefersReducedMotion() ? "auto" : "smooth" });
    } else document.querySelector(`.tax-tile[data-tax-relief-open="${id}"]`)?.focus();
  }
  else if ((b = hit("[data-tax-relief-add]"))) taxOpenClaim({ relief: b.dataset.taxReliefAdd });
  else if (hit("#tax-reliefs-toggle")) { taxUi.showAll = !taxUi.showAll; renderTax(); }
  else if ((b = hit("[data-tax-filter]"))) { taxUi.filter = b.dataset.taxFilter; renderTax(); }
  else if (hit("#tax-inbox-prev")) { taxUi.inbox--; renderTax(); }
  else if (hit("#tax-inbox-next")) { taxUi.inbox++; renderTax(); }
  else if ((b = hit("[data-tax-numbers]"))) taxOpenNumbers(b.dataset.taxNumbers);
  else if (hit("#btn-tax-numbers")) taxOpenNumbers();
  else if (hit("#tax-wiz-back")) taxWizGo(taxWiz.step - 1);
  else if (hit("#tax-wiz-skip")) taxWizGo(taxWiz.step + 1);
  else if ((b = hit("[data-tax-period]"))) {
    const [group, mode] = b.dataset.taxPeriod.split(":");
    // Keep what was typed before the switch, then show it the other way.
    for (const [id, [, g]] of Object.entries(TAX_MONEY_FIELDS)) if (g === group) taxWizCommit(id);
    taxWiz.mode[group] = mode;
    taxWizFill();
  }
  else if ((b = hit("[data-tax-dec], [data-tax-inc]"))) {
    const id = b.dataset.taxDec || b.dataset.taxInc;
    const key = (TAX_NUM_FIELDS.find(([fid]) => fid === id) || [])[1];
    if (key) {
      const t = taxState();
      t[key] = Math.max(0, Math.min(20, (t[key] || 0) + (b.dataset.taxInc ? 1 : -1)));
      save(); renderTax();
      // A button that just reached its limit is disabled: keep focus in the stepper.
      if (b.disabled) b.parentElement.querySelector("button:not(:disabled)")?.focus();
    }
  }
  else if (hit("#tax-fam-add")) {
    taxWiz.famOpen = true;
    taxWizFill();
    taxEl("tax-fam-fields").querySelector("[data-tax-inc]")?.focus();
  }
  else if (hit("#btn-tax-rules-show")) {
    taxUi.rulesOpen = true;
    renderTax();
    taxEl("tax-rules-card").scrollIntoView({ block: "nearest" });
    taxEl("btn-tax-rules").focus();
  }
  else if (hit("#btn-tax-disable")) {
    duitfulConfirm(tr("Stop tracking tax relief? Your claims and receipts are kept; the tax page just hides."), { ok: tr("Stop tracking") }).then((ok) => {
      if (ok) { taxState().enabled = false; save(); renderAll(); }
    });
  }
  else if (hit("#btn-tax-add") || hit("#btn-tax-vault-add")) taxOpenClaim({});
  else if (hit("#btn-tax-export") || hit("#btn-tax-vault-export")) taxExportClaims();
  else if (hit("#tax-year-prev")) { taxState().year = taxYear() - 1; save(); renderTax(); }
  else if (hit("#tax-year-next")) { taxState().year = taxYear() + 1; save(); renderTax(); }
  else if (hit("#tax-claim-cancel")) taxCloseClaim();
  else if (hit("#tax-claim-save")) taxSaveClaim();
  else if (hit("#tax-claim-delete")) {
    const id = taxCtx && taxCtx.claimId;
    if (id) {
      duitfulConfirm(tr("Delete this claim and its receipt?"), { ok: tr("Delete"), danger: true }).then((ok) => {
        if (ok && taxCtx && taxCtx.claimId === id) { taxCloseClaim(); taxDeleteClaim(id); }
      });
    }
  }
  else if (hit("#tax-claim-receipt-remove")) {
    if (taxCtx) { taxCtx.newReceipt = null; taxCtx.dropReceipt = true; taxRefreshReceiptArea(); }
  }
  else if (hit("#tax-receipt-close")) taxEl("tax-receipt-dialog").close();
  else if (hit("#tax-receipt-add")) {
    const id = taxEl("tax-receipt-add").dataset.claim;
    taxEl("tax-receipt-dialog").close();
    if (id) taxOpenReview([{ kind: "claim", claimId: id, year: taxYear() }], "year", taxYear());
  }
  else if (hit("#btn-tax-rules")) taxOpenRules();
  else if (hit("#btn-tax-rules-reset")) taxResetRules();
  else if (hit("#tax-rules-cancel")) taxEl("tax-rules-dialog").close();
  else if (hit("#tax-rules-save")) taxSaveRulesFromEditor();
  else if (hit("#tax-rules-sample")) {
    const box = taxEl("tax-rules-text");
    const fill = () => { box.value = JSON.stringify({ currency: "MYR", ...TAX_BUILTIN }, null, 1); taxShowRuleProblems([]); };
    if (!box.value.trim()) fill();
    else duitfulConfirm(tr("Replace what's in the box with Malaysia's rules?"), { ok: tr("Replace") }).then((ok) => { if (ok) fill(); });
  }
  // File pickers are real buttons (keyboard-reachable) driving hidden inputs.
  else if ((b = hit("[data-tax-pick]"))) taxEl(b.dataset.taxPick)?.click();
});

taxEl("tax-pack-select")?.addEventListener("change", (e) => {
  taxSetPack(e.target.value);
});

taxEl("tax-rules-file")?.addEventListener("change", async (e) => {
  const file = e.target.files && e.target.files[0];
  e.target.value = "";
  if (!file) return;
  if (file.size > TAX_RULES_MAX_BYTES) { taxShowRuleProblems([tr("The file is over {n} KB.", { n: Math.round(TAX_RULES_MAX_BYTES / 1024) })]); return; }
  const text = await file.text();
  taxEl("tax-rules-text").value = text;
  const checked = taxCheckRules(text);
  taxShowRuleProblems(checked.problems);
});
taxEl("tax-rules-form")?.addEventListener("submit", (e) => e.preventDefault());

Object.keys(TAX_MONEY_FIELDS).forEach((id) => {
  taxEl(id)?.addEventListener("change", () => taxWizCommit(id));
  taxEl(id)?.addEventListener("input", () => taxWizTotal(id));
});
for (const [id, key] of TAX_FLAG_FIELDS) {
  taxEl(id)?.addEventListener("change", (e) => { taxState()[key] = e.target.checked; save(); renderTax(); });
}
// Enter in a field saves the claim; without this the dialog form would close
// itself as a native <dialog> form and drop the claim.
taxEl("tax-claim-form")?.addEventListener("submit", (e) => { e.preventDefault(); taxSaveClaim(); });
taxEl("tax-claim-relief")?.addEventListener("change", () => taxFillReliefOptions(taxEl("tax-claim-relief").value, ""));
taxEl("tax-claim-sub")?.addEventListener("change", taxRefreshClaimHint);
taxEl("tax-claim-date")?.addEventListener("change", () => taxFillReliefOptions(taxEl("tax-claim-relief").value, taxEl("tax-claim-sub").value));
["tax-claim-photo", "tax-claim-file"].forEach((id) => {
  taxEl(id)?.addEventListener("change", (e) => {
    const file = e.target.files && e.target.files[0];
    e.target.value = "";
    if (!file || !taxCtx) return;
    taxCtx.newReceipt = file;
    taxCtx.dropReceipt = false;
    taxRefreshReceiptArea();
  });
});
taxEl("tax-receipt-dialog")?.addEventListener("close", () => {
  taxViewerUrls.forEach((u) => URL.revokeObjectURL(u));
  taxViewerUrls = [];
  taxEl("tax-receipt-files").innerHTML = "";
});
// Review modal: Esc / back closes it like "Stop for now".
taxEl("tax-review-dialog")?.addEventListener("close", () => { if (taxReview) taxFinishReview(); });
taxEl("tax-review-form")?.addEventListener("submit", (e) => e.preventDefault());
// Next, Done and Enter in a field all come through here.
taxEl("tax-numbers-form")?.addEventListener("submit", (e) => { e.preventDefault(); taxWizGo(taxWiz.step + 1); });
taxEl("tax-review-relief")?.addEventListener("change", () => {
  const it = taxReview && taxReview.items[taxReview.i];
  const e = it && state.dailyExpenses.find((x) => x.id === it.entryId);
  if (e) {
    const year = Number(e.date.slice(0, 4));
    taxEl("tax-review-ai").hidden = !taxAiSuggested(e, taxEl("tax-review-relief").value, year);
    taxEl("tax-review-ai").textContent = taxAiTagText(e);
    taxReviewFillSubs(year, "");
  }
});
taxEl("tax-review-sub")?.addEventListener("change", () => {
  const it = taxReview && taxReview.items[taxReview.i];
  const e = it && state.dailyExpenses.find((x) => x.id === it.entryId);
  if (e) taxReviewHint(Number(e.date.slice(0, 4)));
});
[["tax-review-receipt-photo", "receipt"], ["tax-review-receipt-file", "receipt"], ["tax-review-doc-file", "doc"]].forEach(([id, kind]) => {
  taxEl(id)?.addEventListener("change", (e) => {
    const file = e.target.files && e.target.files[0];
    e.target.value = "";
    taxReviewStage(file, kind);
  });
});
