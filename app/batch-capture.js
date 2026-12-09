/* Duitful — several receipts at once (1.108.0).
 *
 * Two to five receipt photos (picked together, or shared to Duitful) are read
 * one at a time on the phone through the same reader as a single scan
 * (receiptRecognize + receipt-extract.js), into one compact list:
 * "3 receipts · 1 needs a check". A row is "Ready" only when the receipt
 * backs its total (high confidence), in the app's currency; anything else
 * says "Check". Each row opens the normal confirm sheet (with its own "Read
 * again with Kira AI+" for a cloud tier, like any scan); "Save {n} ready"
 * saves only the Ready rows, as plain spends (shop as the note, the receipt's
 * date and category). Nothing is saved before that.
 *
 * Free: each photo counts as one of the 5 free scans a month (the count shows
 * before reading); photos past the limit aren't read and say so — the limit
 * only stops adding, what was read stays. A failed read gives its scan back.
 * Pictures stay in memory for the list only and are dropped when it closes.
 *
 * Loaded after doc-read.js; every global is read at call time.
 */

const BATCH_MAX = 5;
const batchUi = { rows: [], busy: false, seq: 0, current: -1, trimmed: false };
const batchEl = (id) => document.getElementById(id);

function batchSay(msg) {
  const el = batchEl("batch-status");
  if (el) { el.textContent = msg || ""; el.hidden = !msg; }
}
function batchRevoke() { batchUi.rows = []; }

function openBatchReceipts() {
  const dlg = batchEl("batch-dialog");
  if (!dlg) return false;
  batchUi.seq++; batchUi.busy = false; batchUi.current = -1; batchUi.trimmed = false;
  batchRevoke();
  batchEl("batch-pick").hidden = false;
  batchRender();
  batchSay("");
  const fc = batchEl("batch-free");
  if (fc) { const q = typeof ocrScansLeftText === "function" ? ocrScansLeftText() : ""; fc.textContent = q; fc.hidden = !q; }
  if (!dlg.open && typeof dlg.showModal === "function") dlg.showModal();
  return true;
}

// The picker: the phone's own multi-select where there is one (Capacitor
// Camera.pickImages), else a file input that allows several.
async function batchChoose() {
  const Camera = window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.Camera;
  if (typeof isNative === "function" && isNative() && Camera && typeof Camera.pickImages === "function") {
    try {
      const res = await Camera.pickImages({ limit: BATCH_MAX, quality: 85 });
      const files = [];
      for (const ph of (res && res.photos) || []) {
        try {
          const blob = await (await fetch(ph.webPath)).blob();
          files.push(new File([blob], `receipt.${ph.format || "jpg"}`, { type: blob.type || "image/jpeg" }));
        } catch {}
      }
      if (files.length) startBatchReceipts(files);
      return;
    } catch (err) {
      if (/cancel/i.test(String((err && err.message) || err || ""))) return;
    }
  }
  batchEl("batch-file")?.click();
}

// Read up to five photos, one at a time. Resolves the rows.
async function startBatchReceipts(files) {
  const photos = (files || []).filter((f) => f && /^image\//.test(f.type || "") ).slice(0, 50);
  if (!photos.length) return [];
  if (!batchEl("batch-dialog")?.open) openBatchReceipts();
  const seq = ++batchUi.seq;
  batchRevoke();
  batchUi.trimmed = photos.length > BATCH_MAX;
  batchUi.rows = photos.slice(0, BATCH_MAX).map((file) => ({ file, status: "wait", amount: 0, conf: "low", vendor: "", date: "", category: "", currency: "", entryId: "" }));
  batchEl("batch-pick").hidden = true;
  batchUi.busy = true;
  batchRender();
  try {
    for (let i = 0; i < batchUi.rows.length; i++) {
      if (seq !== batchUi.seq) return [];
      const r = batchUi.rows[i];
      if (typeof canOcr === "function" && !canOcr()) { r.status = "limit"; batchRender(); continue; }
      if (typeof trackOcrUsage === "function") trackOcrUsage();
      batchSay(tr("Reading {n} of {m} on your phone…", { n: i + 1, m: batchUi.rows.length }));
      r.status = "reading";
      batchRender();
      let ok = false;
      try {
        const read = await receiptRecognize(r.file, () => {});
        ok = batchFill(r, read.text || "", read.lineBoxes);
      } catch { ok = false; }
      if (seq !== batchUi.seq) return [];
      if (!ok) { r.status = "fail"; if (typeof refundOcrUsage === "function") refundOcrUsage(); }
      batchRender();
    }
  } finally {
    if (seq === batchUi.seq) { batchUi.busy = false; batchSay(""); batchRender(); }
  }
  const fc = batchEl("batch-free");
  if (fc) { const q = typeof ocrScansLeftText === "function" ? ocrScansLeftText() : ""; fc.textContent = q; fc.hidden = !q; }
  return batchUi.rows;
}

// What the receipt says, the same way the scan sheet decides it.
function batchFill(r, text, boxes) {
  const parsed = parseReceiptText(text);
  const ex = scanExtractFrom(text || parsed.raw || "", boxes);
  let amount = ex.total.value;
  let conf = ex.total.confidence;
  if (amount == null && !ex.total.candidates.length && Number(parsed.amount) > 0 && parsed.amountConfidence === "high") {
    amount = Number(parsed.amount); conf = "medium";
  }
  const vendor = ex.vendor.value || (parsed.amount == null && parsed.vendorConfidence !== "high" ? "" : (parsed.vendor || ""));
  const date = ex.date.confidence === "high" ? ex.date.value : (parsed.date || ex.date.value || "");
  r.amount = Number(amount) > 0 ? Math.round(Number(amount) * 100) / 100 : 0;
  r.conf = r.amount ? conf : "low";
  r.vendor = String(vendor || "").slice(0, 80);
  r.date = /^\d{4}-\d{2}-\d{2}$/.test(date || "") ? date : "";
  r.category = (typeof scanCategoryFor === "function" && scanCategoryFor(r.vendor)) || ex.category.value || (typeof scanGuessCategory === "function" ? scanGuessCategory(r.vendor, parsed.raw) : "") || "";
  r.currency = parsed.currency || currentCurrency();
  const sameCur = r.currency === currentCurrency();
  r.status = r.amount && r.conf === "high" && sameCur && r.date ? "ready" : (r.amount || ex.total.candidates.length ? "check" : "fail");
  return r.status !== "fail";
}

function batchStatusText(r) {
  return {
    wait: tr("Waiting"), reading: tr("Reading…"), ready: tr("Ready"), check: tr("Check"),
    fail: tr("Couldn't read"), limit: tr("Over the free limit"), saved: tr("Saved"),
  }[r.status] || "";
}
function batchRender() {
  const list = batchEl("batch-list");
  if (!list) return;
  list.innerHTML = batchUi.rows.map((r, i) => {
    const what = r.vendor || (r.status === "limit" ? tr("Not read") : tr("Receipt {n}", { n: i + 1 }));
    const when = r.date ? (typeof stmtFmtDate === "function" ? stmtFmtDate(r.date) : r.date) : "";
    const amt = r.amount ? fmtMoney(r.amount) : "—";
    const tappable = ["ready", "check", "fail", "limit"].includes(r.status) && !batchUi.busy;
    return `<li class="batch-row is-${r.status}">
      <button type="button" class="batch-open" data-batch-open="${i}"${tappable ? "" : " disabled"}>
        <span class="batch-main"><span class="batch-what">${escapeHtml(what)}</span>${when ? `<span class="batch-when">${escapeHtml(when)}</span>` : ""}</span>
        <span class="batch-amt">${escapeHtml(amt)}</span>
        <span class="batch-tag is-${r.status}">${escapeHtml(batchStatusText(r))}</span>
      </button>
    </li>`;
  }).join("");
  const n = batchUi.rows.length;
  const check = batchUi.rows.filter((r) => r.status === "check" || r.status === "fail").length;
  const ready = batchUi.rows.filter((r) => r.status === "ready").length;
  const limit = batchUi.rows.filter((r) => r.status === "limit").length;
  const sum = batchEl("batch-summary");
  if (sum) {
    const parts = n ? [trn(n, "{n} receipt", "{n} receipts")] : [];
    if (check) parts.push(trn(check, "{n} needs a check", "{n} need a check"));
    if (limit) parts.push(trn(limit, "{n} over the free limit", "{n} over the free limit"));
    sum.textContent = parts.join(" · ");
    sum.hidden = !n;
  }
  const trim = batchEl("batch-trim");
  if (trim) trim.hidden = !batchUi.trimmed;
  const save = batchEl("batch-save");
  if (save) {
    save.hidden = !n;
    save.disabled = !ready || batchUi.busy;
    save.textContent = ready ? trn(ready, "Save {n} ready", "Save {n} ready") : tr("Save");
  }
}

// Saves the Ready rows only. Returns how many were saved.
function batchSaveReady() {
  if (batchUi.busy) return 0;
  let n = 0;
  for (const r of batchUi.rows) {
    if (r.status !== "ready" || !(r.amount > 0)) continue;
    const entry = { id: uid(), createdAt: Date.now(), kind: "expense", date: r.date || todayISO(), amount: r.amount,
      category: r.category || "Others", note: r.vendor };
    state.dailyExpenses.push(entry);
    r.status = "saved"; r.entryId = entry.id;
    n++;
  }
  if (!n) return 0;
  save();
  renderAll();
  batchRender();
  if (typeof kiraPlaySaveFeedback === "function") kiraPlaySaveFeedback();
  const left = batchUi.rows.filter((r) => r.status === "check" || r.status === "fail").length;
  if (!left) batchEl("batch-dialog")?.close();
  toast(trn(n, "{n} receipt saved", "{n} receipts saved"));
  if (typeof kiraHop === "function") kiraHop();
  return n;
}

// One row → the normal confirm sheet (no second scan counted). Whatever it
// saves marks the row Saved; closing it comes back to the list.
async function batchOpenRow(i) {
  const r = batchUi.rows[i];
  if (!r || batchUi.busy) return;
  if (r.status === "limit") { if (typeof gate === "function") gate("ocr"); return; }
  batchUi.current = i;
  const before = new Set((state.dailyExpenses || []).map((e) => e.id));
  batchEl("batch-dialog")?.close();
  window.scanApplyTarget = null;
  const url = URL.createObjectURL(r.file);
  await runReceiptOcr(r.file, url, url);
  const scan = document.getElementById("scan-dialog");
  const back = () => {
    const added = (state.dailyExpenses || []).find((e) => !before.has(e.id));
    if (added && batchUi.rows[i] === r) { r.status = "saved"; r.entryId = added.id; r.amount = Number(added.amount) || r.amount; r.vendor = added.note || r.vendor; }
    batchUi.current = -1;
    // "Edit first" opened the Money out sheet: come back when that closes.
    const add = document.getElementById("add-dialog");
    if (add && add.open) { add.addEventListener("close", back, { once: true }); return; }
    if (batchUi.rows.length && batchUi.rows.some((x) => x.status !== "saved")) {
      const dlg = batchEl("batch-dialog");
      if (dlg && !dlg.open && typeof dlg.showModal === "function") dlg.showModal();
      batchRender();
    }
  };
  if (scan && scan.open) scan.addEventListener("close", () => setTimeout(back, 0), { once: true });
  else back();
}

batchEl("batch-choose")?.addEventListener("click", () => { batchChoose().catch(() => batchEl("batch-file")?.click()); });
batchEl("batch-file")?.addEventListener("change", (e) => {
  const files = Array.from(e.target.files || []);
  e.target.value = "";
  if (files.length) startBatchReceipts(files).catch(() => batchSay(tr("Couldn't read these photos.")));
});
batchEl("batch-list")?.addEventListener("click", (e) => {
  const b = e.target instanceof Element ? e.target.closest("[data-batch-open]") : null;
  if (b && !b.disabled) batchOpenRow(Number(b.dataset.batchOpen));
});
batchEl("batch-save")?.addEventListener("click", batchSaveReady);
batchEl("batch-cancel")?.addEventListener("click", () => { batchUi.seq++; batchRevoke(); batchEl("batch-dialog")?.close(); });
// Closed for good (not on the way to one row's sheet): drop the pictures.
batchEl("batch-dialog")?.addEventListener("close", (e) => {
  if (e.currentTarget.open || batchUi.current >= 0) return;
  batchUi.seq++;
  batchUi.busy = false;
  batchRevoke();
});

if (typeof window !== "undefined") {
  window.openBatchReceipts = openBatchReceipts;
  window.startBatchReceipts = startBatchReceipts;
  window.batchSaveReady = batchSaveReady;
  window.batchOpenRow = batchOpenRow;
}
