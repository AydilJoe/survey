/* Duitful — payment screenshot reader (1.108.0, Kira AI+).
 *
 * A bank or e-wallet transfer / payment screenshot (MAE, DuitNow, Touch 'n Go,
 * GrabPay, SPayLater, Boost, ShopeePay …) read by Kira AI+ (task
 * transfer-read) into one confirm card: amount (editable), money in or out,
 * who, date, wallet and category. Nothing is booked until Save; a spend goes
 * where daily spending goes, money in to Income (one-off), like the add forms.
 *
 * Entry points: the Kira & Docs hub ("Payment screenshot") and a photo shared
 * to Duitful (#shared-in-dialog, third choice). Only with a cloud tier that is
 * switched on (aiRetryAllowed); Free gets the AI+ sheet from the hub row and
 * nothing new elsewhere. The picture is downscaled (<= 1280px), sent once and
 * dropped; the server keeps nothing and returns no transcription, reference
 * or account number. Offline, at the cap or with a refused preview, one line
 * says so and nothing changes.
 *
 * Loaded after ocr.js; every global is read at call time.
 */

const xferUi = { busy: false, res: null, seq: 0, dir: "out" };
const xferEl = (id) => document.getElementById(id);

// Brand names the model may answer with (one list, from TXN_PROVIDERS).
function xferProviders() {
  return typeof walletBrands === "function" ? walletBrands().map((b) => b.name).slice(0, 60) : [];
}
// Provider name -> one of the person's wallets: the wallet linked to that
// brand, else one whose alerts that brand's apps feed, else none.
function xferWalletFor(provider) {
  if (!provider || typeof walletBrands !== "function") return "";
  const brand = walletBrands().find((b) => b.name === provider);
  if (!brand) return "";
  const list = typeof activeWallets === "function" ? activeWallets() : [];
  const linked = list.find((w) => w.provider === brand.id);
  if (linked) return linked.id;
  const byPkg = typeof walletForPkg === "function" && brand.packages.length ? walletForPkg(brand.packages[0]) : null;
  return byPkg ? byPkg.id : "";
}

function xferSay(msg) {
  const el = xferEl("transfer-status");
  if (el) { el.textContent = msg || ""; el.hidden = !msg; }
}

function openTransferRead(file) {
  if (typeof aiRetryAllowed !== "function" || !aiRetryAllowed()) {
    if (typeof openAiPaywall === "function") openAiPaywall();
    return false;
  }
  const dlg = xferEl("transfer-dialog");
  if (!dlg) return false;
  xferUi.res = null; xferUi.seq++; xferUi.busy = false;
  xferEl("transfer-pick").hidden = false;
  xferEl("transfer-review").hidden = true;
  xferEl("transfer-save").hidden = true;
  xferSay("");
  if (!dlg.open && typeof dlg.showModal === "function") dlg.showModal();
  if (file) transferReadFile(file);
  return true;
}

async function transferReadFile(file) {
  if (!file || xferUi.busy) return null;
  const seq = ++xferUi.seq;
  xferUi.busy = true;
  xferEl("transfer-choose").disabled = true;
  xferSay(tr("Reading with Kira AI+…"));
  let res = null;
  try {
    const img = typeof aiCloudImage === "function" ? await aiCloudImage(file) : null;
    if (!img) { xferSay(tr("Couldn't open this picture.")); return null; }
    const cats = typeof scanAllCategories === "function" ? scanAllCategories().slice(0, 60) : [];
    res = await aiCloudReadTransfer({ image: img.image, imageMime: img.imageMime, providers: xferProviders(), categories: cats });
  } catch { res = null; } finally {
    xferUi.busy = false;
    const btn = xferEl("transfer-choose");
    if (btn) btn.disabled = false;
  }
  if (seq !== xferUi.seq || !xferEl("transfer-dialog")?.open) return null;
  if (!res || !(Number(res.amount) > 0)) {
    xferSay(tr("Kira AI+ couldn't read this one. Nothing was saved."));
    return null;
  }
  xferShow(res);
  return res;
}

function xferShow(res) {
  xferUi.res = res;
  xferUi.dir = res.direction === "in" ? "in" : "out";
  xferEl("transfer-amount").value = Number(res.amount).toFixed(2);
  xferEl("transfer-who").value = res.counterparty || "";
  xferEl("transfer-date").value = res.date || todayISO();
  const wsel = xferEl("transfer-wallet");
  const wf = xferEl("transfer-wallet-field");
  const has = typeof activeWallets === "function" && activeWallets().length > 0;
  if (wf) wf.hidden = !has;
  if (wsel && has) {
    const pick = xferWalletFor(res.provider) || (typeof walletById === "function" && walletById(state.walletLast) ? state.walletLast : "");
    wsel.innerHTML = walletOptions(pick);
    wsel.value = pick;
  }
  const csel = xferEl("transfer-cat");
  if (csel) {
    const cats = typeof scanAllCategories === "function" ? scanAllCategories() : [];
    const guess = res.category || (typeof scanGuessCategory === "function" ? scanGuessCategory(res.counterparty || "", "") : "") || "";
    const cat = cats.includes(guess) ? guess : "";
    csel.innerHTML = ["", ...cats].map((c) => `<option value="${escapeHtml(c)}"${c === cat ? " selected" : ""}>${c ? escapeHtml(c) : escapeHtml(tr("Category"))}</option>`).join("");
  }
  xferSyncDir();
  xferEl("transfer-pick").hidden = true;
  xferEl("transfer-review").hidden = false;
  xferEl("transfer-save").hidden = false;
  xferSay("");
  setTimeout(() => xferEl("transfer-amount")?.focus(), 30);
}

function xferSyncDir() {
  document.querySelectorAll("#transfer-dir [data-transfer-dir]").forEach((b) => {
    const on = b.dataset.transferDir === xferUi.dir;
    b.classList.toggle("active", on);
    b.setAttribute("aria-checked", on ? "true" : "false");
  });
  const cf = xferEl("transfer-cat-field");
  if (cf) cf.hidden = xferUi.dir === "in";
}

// Books what the card shows. Resolves "expense" | "income" | "" (nothing).
function transferSave() {
  if (!xferUi.res) return "";
  const amount = Math.round(Number(String(xferEl("transfer-amount").value).replace(/,/g, "")) * 100) / 100;
  if (!(amount > 0)) { xferSay(tr("Type the amount from the screenshot.")); return ""; }
  const date = /^\d{4}-\d{2}-\d{2}$/.test(xferEl("transfer-date").value) ? xferEl("transfer-date").value : todayISO();
  const who = String(xferEl("transfer-who").value || "").replace(/\s+/g, " ").trim().slice(0, 80);
  const walletId = xferEl("transfer-wallet-field")?.hidden ? "" : (xferEl("transfer-wallet").value || "");
  const w = walletId && typeof walletById === "function" && walletById(walletId) ? { walletId } : {};
  let kind;
  if (xferUi.dir === "in") {
    // Stored words stay in English, like statement imports.
    state.income.push({ id: uid(), name: who || "Money in", amount, month: date.slice(0, 7), day: Number(date.slice(8, 10)) || 1,
      repeatNext: false, category: "Money in", note: "Payment screenshot", ...w });
    kind = "income";
  } else {
    const category = xferEl("transfer-cat").value || "Others";
    state.dailyExpenses.push({ id: uid(), createdAt: Date.now(), kind: "expense", date, amount, category, note: who, ...w });
    kind = "expense";
  }
  if (w.walletId) state.walletLast = w.walletId;
  xferUi.res = null;
  save();
  renderAll();
  xferEl("transfer-dialog")?.close();
  toast(kind === "income" ? tr("Income saved") : tr("Spending saved"));
  if (typeof kiraHop === "function") kiraHop();
  return kind;
}

xferEl("transfer-choose")?.addEventListener("click", () => xferEl("transfer-file")?.click());
xferEl("transfer-file")?.addEventListener("change", (e) => {
  const file = e.target.files && e.target.files[0];
  e.target.value = "";
  if (file) transferReadFile(file);
});
xferEl("transfer-dir")?.addEventListener("click", (e) => {
  const b = e.target instanceof Element ? e.target.closest("[data-transfer-dir]") : null;
  if (!b) return;
  xferUi.dir = b.dataset.transferDir === "in" ? "in" : "out";
  xferSyncDir();
});
xferEl("transfer-save")?.addEventListener("click", transferSave);
xferEl("transfer-cancel")?.addEventListener("click", () => { xferUi.res = null; xferUi.seq++; xferEl("transfer-dialog")?.close(); });
// The close event lands a task after close(): only a close that leaves the
// sheet shut is this one's (a new read may already have opened it again).
xferEl("transfer-dialog")?.addEventListener("close", (e) => { if (e.currentTarget.open) return; xferUi.res = null; xferUi.seq++; });

if (typeof window !== "undefined") {
  window.openTransferRead = openTransferRead;
  window.transferReadFile = transferReadFile;
  window.transferSave = transferSave;
}
