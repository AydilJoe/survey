/* Duitful — pay-later plans and fund statements read with Kira AI+ (1.108.0).
 *
 * Two readers, one pattern (like the loan letter): the document is read ON THE
 * PHONE first (a PDF's text layer, else the same OCR as statements), the text
 * is redacted (NRIC, account / member numbers, phone numbers, emails,
 * addresses) and only that text goes to Kira AI+; every figure that comes back
 * must be printed in it, and nothing is saved until the person confirms.
 *
 *  - Pay-later / instalment plan (bnpl-read): SPayLater, Atome, Grab PayLater,
 *    Boost PayFlex, a card's EPP / instalment plan. The confirm sheet fills the
 *    Add Debt form as a pay-later plan (name, monthly, months left, total
 *    months, due day), tagged AI+; that form's own Add button (and its Free
 *    pay-later limit) decides the rest.
 *  - EPF / ASB / Tabung Haji statement (fund-read): balance as at a date,
 *    dividend (amount, rate, year), contributions. The confirm sheet updates
 *    or creates an investment holding (value + a dividend row, without adding
 *    the dividend on top of a printed balance that already includes it) or
 *    sets a savings goal's balance — the person picks.
 *
 * Only with a cloud tier switched on (aiRetryAllowed); Free gets the AI+ sheet
 * from the hub rows and sees nothing new elsewhere. Offline, at the cap or
 * with a refused preview: one line, nothing changes.
 *
 * Loaded after cat-pick.js; every global is read at call time.
 */

const docEl = (id) => document.getElementById(id);
const BNPL_PROVIDERS = ["SPayLater", "Atome", "Grab PayLater", "Boost PayFlex", "Shopee", "Lazada", "Maybank", "CIMB", "Public Bank",
  "RHB", "Hong Leong", "AmBank", "UOB", "HSBC", "Standard Chartered", "OCBC", "Alliance Bank", "Bank Islam", "Affin", "Citibank"];
const FUND_LABEL = { EPF: "EPF", ASB: "ASB", TH: "Tabung Haji", other: "" };
const FUND_ACCOUNT = { EPF: "EPF", ASB: "ASB", TH: "Tabung Haji", other: "Other" };

function docSay(prefix, msg) {
  const el = docEl(`${prefix}-status`);
  if (el) { el.textContent = msg || ""; el.hidden = !msg; }
}
function docRound(v) {
  const n = Number(String(v == null ? "" : v).replace(/,/g, ""));
  return Number.isFinite(n) ? Math.round(n * 100) / 100 : NaN;
}

// PDF (text layer, else OCR of its pages) or photos → the text, on the phone.
async function docReadText(files, say) {
  const photos = files.filter((f) => /^image\//.test(f.type || ""));
  const pdf = files.find((f) => !/^image\//.test(f.type || ""));
  const pageSay = (a, b) => say(tr("Reading page {n} of {m} on your phone…", { n: a, m: b }));
  say(tr("Reading on your phone…"));
  let read;
  if (pdf) {
    const data = await pdf.arrayBuffer();
    try { read = await readStatementPdf(data); }
    catch (e) {
      if (!(e && e.code === "scanned")) throw e;
      read = await readStatementScanPdf(data, undefined, pageSay);
    }
  } else if (photos.length) {
    read = await readStatementPhotos(photos, pageSay);
  } else return "";
  return (read.lines || []).map((l) => (typeof l === "string" ? l : String((l && l.text) || ""))).join("\n").slice(0, 16000);
}
function docReadFailText(e) {
  const pw = e && (e.code === "password" || e.code === "wrong-password");
  return pw ? tr("This PDF has a password. Open it first, or use a photo.") : tr("Couldn't read any text on this. Try a sharper photo.");
}
function docAllowed() {
  if (typeof aiRetryAllowed === "function" && aiRetryAllowed()) return true;
  if (typeof openAiPaywall === "function") openAiPaywall();
  return false;
}
function docOpenSheet(prefix) {
  const dlg = docEl(`${prefix}-dialog`);
  if (!dlg) return null;
  docEl(`${prefix}-pick`).hidden = false;
  docEl(`${prefix}-review`).hidden = true;
  docEl(`${prefix}-save`).hidden = true;
  docSay(prefix, "");
  if (!dlg.open && typeof dlg.showModal === "function") dlg.showModal();
  return dlg;
}

/* ---------- Pay-later / instalment plan ---------- */
const bnplUi = { busy: false, res: null, seq: 0, text: "" };

function openBnplRead(files) {
  if (!docAllowed()) return false;
  bnplUi.res = null; bnplUi.seq++; bnplUi.busy = false;
  if (!docOpenSheet("bnpl")) return false;
  if (files && files.length) bnplReadFiles(files);
  return true;
}

async function bnplReadFiles(files) {
  if (bnplUi.busy) return null;
  const seq = ++bnplUi.seq;
  bnplUi.busy = true;
  docEl("bnpl-choose").disabled = true;
  let res = null;
  try {
    let text = "";
    try { text = await docReadText(files, (m) => docSay("bnpl", m)); }
    catch (e) { docSay("bnpl", docReadFailText(e)); return null; }
    if (!text.trim()) { docSay("bnpl", tr("Couldn't read any text on this. Try a sharper photo.")); return null; }
    bnplUi.text = text;
    docSay("bnpl", tr("Reading with Kira AI+…"));
    try { res = await aiCloudReadBnpl({ text, providers: BNPL_PROVIDERS }); } catch { res = null; }
  } finally {
    bnplUi.busy = false;
    const btn = docEl("bnpl-choose");
    if (btn) btn.disabled = false;
  }
  if (seq !== bnplUi.seq || !docEl("bnpl-dialog")?.open) return null;
  if (!res) { docSay("bnpl", tr("Kira AI+ couldn't read this one. Nothing was saved.")); return null; }
  bnplShow(res);
  return res;
}

function bnplShow(res) {
  bnplUi.res = res;
  const name = [res.provider, res.plan && res.plan !== res.provider ? res.plan : ""].filter(Boolean).join(" — ");
  docEl("bnpl-name").value = name.slice(0, 60);
  docEl("bnpl-monthly").value = res.monthly ? Number(res.monthly).toFixed(2) : "";
  docEl("bnpl-left").value = res.monthsLeft || "";
  docEl("bnpl-total").value = res.totalMonths || "";
  docEl("bnpl-due").value = res.nextDue || "";
  const out = docEl("bnpl-outstanding");
  if (out) {
    // The printed outstanding is only a check: the plan's balance is monthly × months left.
    const left = Number(res.monthsLeft) || 0;
    const mismatch = res.outstanding && res.monthly && left && Math.abs(res.monthly * left - res.outstanding) > Math.max(1, res.outstanding * 0.02);
    out.textContent = res.outstanding
      ? (mismatch
        ? tr("Outstanding on the statement: {a}. Check: monthly × months left doesn't match it.", { a: fmtMoney(res.outstanding) })
        : tr("Outstanding on the statement: {a}.", { a: fmtMoney(res.outstanding) }))
      : "";
    out.hidden = !res.outstanding;
    out.classList.toggle("is-warn", !!mismatch);
  }
  docEl("bnpl-pick").hidden = true;
  docEl("bnpl-review").hidden = false;
  docEl("bnpl-save").hidden = false;
  docSay("bnpl", "");
  const fc = docEl("bnpl-free");
  if (fc) {
    const over = typeof installmentCount === "function" && typeof isPro === "function" && !isPro() && installmentCount() >= FREE_INSTALLMENT_LIMIT;
    fc.textContent = over ? tr("Free tracks {n} pay-later plan. Adding another needs Pro.", { n: FREE_INSTALLMENT_LIMIT }) : (typeof freeCountText === "function" ? freeCountText("debts") : "");
    fc.hidden = !fc.textContent;
  }
}

// Fills the Add Debt form as a pay-later plan and opens it; returns how many
// boxes were filled. The form's own Add button gates and saves.
function bnplToDebtForm() {
  if (!bnplUi.res) return 0;
  const vals = {
    name: String(docEl("bnpl-name").value || "").replace(/\s+/g, " ").trim().slice(0, 60),
    installment: docRound(docEl("bnpl-monthly").value),
    monthsLeft: Math.round(Number(docEl("bnpl-left").value)),
    termMonths: Math.round(Number(docEl("bnpl-total").value)),
    due: /^\d{4}-\d{2}-\d{2}$/.test(docEl("bnpl-due").value) ? Number(docEl("bnpl-due").value.slice(8, 10)) : 0,
  };
  if (!(vals.installment > 0)) { docSay("bnpl", tr("Type the monthly amount from the statement.")); return 0; }
  bnplUi.res = null;
  docEl("bnpl-dialog")?.close();
  if (typeof switchTab === "function") switchTab("debts");
  const form = docEl("form-debt");
  if (!form) return 0;
  if (form.hidden) document.querySelector('[data-add-toggle="form-debt"]')?.click();
  form.reset();
  setDebtKind("installment");
  let n = 0;
  const put = (sel, v) => {
    const input = form.querySelector(sel);
    if (!input || v === "" || v == null || (typeof v === "number" && !(v > 0))) return;
    input.value = String(v);
    input.dispatchEvent(new Event("input", { bubbles: true }));
    if (typeof debtLetterTag === "function") debtLetterTag(input);
    n++;
  };
  put('input[name="name"]', vals.name);
  put('#debt-fields-installment [name="installment"]', vals.installment);
  if (vals.monthsLeft >= 1 && vals.monthsLeft <= 120) put('#debt-fields-installment [name="monthsLeft"]', vals.monthsLeft);
  if (vals.termMonths >= 1 && vals.termMonths <= 120) put('#debt-fields-installment [name="termMonths"]', vals.termMonths);
  if (vals.due >= 1 && vals.due <= 31) {
    const more = docEl("debt-more");
    if (more) more.open = true;
    put('input[name="dueDay"]', vals.due);
  }
  if (typeof debtLetterSay === "function") debtLetterSay(tr("Filled in from your plan. Check each figure before you add it."));
  setTimeout(() => form.querySelector('input[name="name"]')?.focus(), 60);
  return n;
}

/* ---------- EPF / ASB / Tabung Haji statement ---------- */
const fundUi = { busy: false, res: null, seq: 0, dest: "holding" };

function openFundRead(files) {
  if (!docAllowed()) return false;
  fundUi.res = null; fundUi.seq++; fundUi.busy = false;
  if (!docOpenSheet("fund")) return false;
  if (files && files.length) fundReadFiles(files);
  return true;
}

async function fundReadFiles(files) {
  if (fundUi.busy) return null;
  const seq = ++fundUi.seq;
  fundUi.busy = true;
  docEl("fund-choose").disabled = true;
  let res = null;
  try {
    let text = "";
    try { text = await docReadText(files, (m) => docSay("fund", m)); }
    catch (e) { docSay("fund", docReadFailText(e)); return null; }
    if (!text.trim()) { docSay("fund", tr("Couldn't read any text on this. Try a sharper photo.")); return null; }
    docSay("fund", tr("Reading with Kira AI+…"));
    try { res = await aiCloudReadFund({ text }); } catch { res = null; }
  } finally {
    fundUi.busy = false;
    const btn = docEl("fund-choose");
    if (btn) btn.disabled = false;
  }
  if (seq !== fundUi.seq || !docEl("fund-dialog")?.open) return null;
  if (!res) { docSay("fund", tr("Kira AI+ couldn't read this one. Nothing was saved.")); return null; }
  fundShow(res);
  return res;
}

function fundHoldings() {
  return (typeof investmentsList === "function" ? investmentsList() : []).filter((h) => h.kind !== "units");
}
function fundShow(res) {
  fundUi.res = res;
  docEl("fund-kind").value = FUND_ACCOUNT[res.fund] ? res.fund : "other";
  docEl("fund-balance").value = res.balance ? Number(res.balance).toFixed(2) : "";
  docEl("fund-date").value = res.asOf || "";
  docEl("fund-dividend").value = res.dividend ? Number(res.dividend).toFixed(2) : "";
  const extra = [];
  if (res.rate) extra.push(tr("Dividend rate {r}%", { r: res.rate }));
  if (res.year) extra.push(tr("for {y}", { y: res.year }));
  if (res.contributions) extra.push(tr("Contributions {a}", { a: fmtMoney(res.contributions) }));
  const ex = docEl("fund-extra");
  if (ex) { ex.textContent = extra.join(" · "); ex.hidden = !extra.length; }
  // Where it goes: a holding of the same fund first, else a new one.
  const account = FUND_ACCOUNT[res.fund] || "Other";
  const list = fundHoldings();
  const match = list.find((h) => h.account === account && account !== "Other");
  const hsel = docEl("fund-holding");
  hsel.innerHTML = list.map((h) => `<option value="${escapeHtml(h.id)}">${escapeHtml(h.name)} · ${escapeHtml(fmtMoney(investmentValue(h)))}</option>`).join("")
    + `<option value="">${escapeHtml(tr("New holding"))}</option>`;
  hsel.value = match ? match.id : "";
  const gsel = docEl("fund-goal");
  const goals = (state && state.savings) || [];
  gsel.innerHTML = goals.map((g) => `<option value="${escapeHtml(g.id)}">${escapeHtml(g.name)} · ${escapeHtml(fmtMoney(g.current || 0))}</option>`).join("");
  docEl("fund-dest-goal").disabled = !goals.length;
  fundUi.dest = "holding";
  fundSyncDest();
  docEl("fund-pick").hidden = true;
  docEl("fund-review").hidden = false;
  docEl("fund-save").hidden = false;
  docSay("fund", "");
}
function fundSyncDest() {
  document.querySelectorAll("#fund-dest [data-fund-dest]").forEach((b) => {
    const on = b.dataset.fundDest === fundUi.dest;
    b.classList.toggle("active", on);
    b.setAttribute("aria-checked", on ? "true" : "false");
  });
  docEl("fund-holding-field").hidden = fundUi.dest !== "holding";
  docEl("fund-goal-field").hidden = fundUi.dest !== "goal";
  docEl("fund-dividend-field").hidden = fundUi.dest !== "holding";
  const fc = docEl("fund-free");
  if (fc) {
    const isNew = fundUi.dest === "holding" && !docEl("fund-holding").value;
    fc.textContent = isNew && typeof freeCountText === "function" ? freeCountText("investments") : "";
    fc.hidden = !fc.textContent;
  }
}

// Saves what the sheet shows. Returns "holding" | "goal" | "".
function fundSave() {
  if (!fundUi.res) return "";
  const balance = docRound(docEl("fund-balance").value);
  if (!(balance >= 0) || !String(docEl("fund-balance").value).trim()) { docSay("fund", tr("Type the balance from the statement.")); return ""; }
  const today = todayISO();
  const rawDate = docEl("fund-date").value;
  const date = /^\d{4}-\d{2}-\d{2}$/.test(rawDate) && rawDate <= today ? rawDate : today;
  const fund = docEl("fund-kind").value;
  if (fundUi.dest === "goal") {
    const g = ((state && state.savings) || []).find((x) => x.id === docEl("fund-goal").value);
    if (!g) return "";
    g.current = balance;
    fundUi.res = null;
    save(); renderAll();
    docEl("fund-dialog")?.close();
    toast(tr("{name} set to {a}", { name: g.name, a: fmtMoney(balance) }));
    return "goal";
  }
  const dividend = docRound(docEl("fund-dividend").value);
  let h = investmentsList().find((x) => x.id === docEl("fund-holding").value && x.kind !== "units");
  if (!h) {
    if (investmentsList().length >= FREE_INVESTMENT_LIMIT && !gate("investments")) return "";
    const account = FUND_ACCOUNT[fund] || "Other";
    h = coerceInvestment({ name: FUND_LABEL[fund] || tr("Fund"), kind: "balance", account, balance });
    // The first balance is the opening position, like a holding added by hand.
    h.flows = [{ date, amount: balance }];
    h.valuations = [];
    if (!Array.isArray(state.investments)) state.investments = [];
    state.investments.push(h);
  }
  // The printed balance already includes the dividend: record the dividend as
  // a row (reinvested) WITHOUT adding it again, then set the balance.
  if (dividend > 0) {
    if (!Array.isArray(h.dividends)) h.dividends = [];
    if (!h.dividends.some((d) => d.date === date && Math.abs(d.amount - dividend) < 0.005)) {
      h.dividends.push({ date, amount: dividend, reinvested: true });
      h.dividends.sort((a, b) => (a.date < b.date ? -1 : 1));
    }
  }
  h.balance = balance;
  snapshotInvestmentValuation(h, date);
  fundUi.res = null;
  save(); renderAll();
  docEl("fund-dialog")?.close();
  toast(tr("{name} updated: {a}", { name: h.name, a: fmtMoney(balance) }));
  return "holding";
}

/* ---------- wiring ---------- */
docEl("bnpl-choose")?.addEventListener("click", () => docEl("bnpl-file")?.click());
docEl("bnpl-file")?.addEventListener("change", (e) => {
  const files = Array.from(e.target.files || []);
  e.target.value = "";
  if (files.length) bnplReadFiles(files).catch(() => docSay("bnpl", ""));
});
docEl("bnpl-save")?.addEventListener("click", bnplToDebtForm);
docEl("bnpl-cancel")?.addEventListener("click", () => { bnplUi.res = null; bnplUi.seq++; docEl("bnpl-dialog")?.close(); });
docEl("bnpl-dialog")?.addEventListener("close", (e) => { if (e.currentTarget.open) return; bnplUi.res = null; bnplUi.seq++; bnplUi.text = ""; });

docEl("fund-choose")?.addEventListener("click", () => docEl("fund-file")?.click());
docEl("fund-file")?.addEventListener("change", (e) => {
  const files = Array.from(e.target.files || []);
  e.target.value = "";
  if (files.length) fundReadFiles(files).catch(() => docSay("fund", ""));
});
docEl("fund-dest")?.addEventListener("click", (e) => {
  const b = e.target instanceof Element ? e.target.closest("[data-fund-dest]") : null;
  if (!b || b.disabled) return;
  fundUi.dest = b.dataset.fundDest === "goal" ? "goal" : "holding";
  fundSyncDest();
});
docEl("fund-holding")?.addEventListener("change", fundSyncDest);
docEl("fund-save")?.addEventListener("click", fundSave);
docEl("fund-cancel")?.addEventListener("click", () => { fundUi.res = null; fundUi.seq++; docEl("fund-dialog")?.close(); });
docEl("fund-dialog")?.addEventListener("close", (e) => { if (e.currentTarget.open) return; fundUi.res = null; fundUi.seq++; });
docEl("btn-fund-read")?.addEventListener("click", () => openFundRead());

// The Investments card's quiet "Read a fund statement" (AI+ only).
function renderFundReadBtn() {
  const b = docEl("btn-fund-read");
  if (b) b.hidden = !(typeof aiRetryAllowed === "function" && aiRetryAllowed());
}

if (typeof window !== "undefined") {
  window.openBnplRead = openBnplRead;
  window.bnplReadFiles = bnplReadFiles;
  window.bnplShow = bnplShow;
  window.bnplToDebtForm = bnplToDebtForm;
  window.openFundRead = openFundRead;
  window.fundReadFiles = fundReadFiles;
  window.fundShow = fundShow;
  window.fundSave = fundSave;
  window.renderFundReadBtn = renderFundReadBtn;
}
