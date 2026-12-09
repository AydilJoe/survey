/* Duitful — Kira suggests a category (1.108.0, Kira AI+, task cat-pick).
 *
 * For spends still filed under "Others" (or with no category) that nothing on
 * the phone could place — no learned word, no on-device AI answer — Kira AI+
 * gets only the payee / note words (redacted on the phone; never an amount, a
 * balance, a date or an account) with the person's own category and wallet
 * names, and answers with one of those names or nothing. It is only ever a
 * suggestion: a chip "Kira suggests: Food · Use" (statement review rows,
 * pending bank-alert cards) or a toast after a manual "Others" spend. A
 * category the person chose is never touched. Using one teaches Talk to
 * Kira's memory (state.voiceLearn) as a spend in that category.
 *
 * One call per screen (up to 20 payees), cached per normalised payee in the
 * vault (state.catPick, never in the CSV), so a payee is asked once. Automatic
 * only after the "category" preview was agreed to; before that the statement
 * review offers one quiet "Ask Kira AI+ for categories". Free, offline, at
 * the cap or with AI+ off: nothing shows and nothing is sent.
 *
 * Loaded after transfer-read.js; every global is read at call time.
 */

const CAT_PICK_MAX = 20;
const CAT_PICK_KEEP = 300;

// The same normalising as Talk to Kira's memory (voice.js voiceNormNote), so
// an accepted suggestion lands under the key the voice sheet looks up.
function catPickKey(s) {
  return String(s || "")
    .toLowerCase()
    .replace(/\d+(?:[.,]\d+)*/g, " ")
    .replace(/(?:^|\s)(?:ringgit|rm|myr|sen|dollars|bucks|cents?)(?=\s|$)/g, " ")
    .replace(/块|元|令吉|马币/g, " ")
    .replace(/[^\p{L}\p{N}\s'&-]/gu, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 60);
}

// state.catPick: { key: { c: category | "" (asked, no answer), w?: wallet name, at } }, ≤ 300 newest.
function coerceCatPick(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return {};
  const rows = Object.entries(raw)
    .filter(([k, v]) => typeof k === "string" && k && k.length <= 60 && v && typeof v === "object" && typeof v.c === "string")
    .map(([k, v]) => [k, {
      c: v.c.slice(0, 48),
      ...(typeof v.w === "string" && v.w ? { w: v.w.slice(0, 48) } : {}),
      at: Number.isFinite(Number(v.at)) ? Number(v.at) : 0,
    }])
    .sort((a, b) => b[1].at - a[1].at)
    .slice(0, CAT_PICK_KEEP);
  return Object.fromEntries(rows);
}

function catPickOn() {
  return typeof aiRetryAllowed === "function" && aiRetryAllowed() && typeof aiCloudPickCategories === "function";
}
function catPickAuto() {
  return catPickOn() && typeof aiKindPreviewed === "function" && aiKindPreviewed("cat-pick");
}
function catPickCats() {
  return typeof scanAllCategories === "function" ? scanAllCategories().filter((c) => c && c !== "Others").slice(0, 60) : [];
}
function catPickWalletNames() {
  return typeof activeWallets === "function" ? activeWallets().map((w) => w.name).filter(Boolean).slice(0, 30) : [];
}

// A cached suggestion still worth showing: a category that still exists.
function catPickFor(text) {
  const key = catPickKey(text);
  const hit = key && state && state.catPick ? state.catPick[key] : null;
  if (!hit || !hit.c || !catPickCats().includes(hit.c)) return null;
  return { category: hit.c, wallet: hit.w || "" };
}

// Ask for every text not asked before (one call, ≤ 20). Resolves to how many
// new suggestions came back. opts.tap: the person asked, so the first-send
// preview may show; otherwise it runs only once that preview was agreed to.
async function catPickAsk(texts, opts) {
  if (!catPickOn()) return 0;
  if (!(opts && opts.tap) && !catPickAuto()) return 0;
  if (typeof navigator !== "undefined" && navigator.onLine === false) return 0;
  const cache = state.catPick || (state.catPick = {});
  const keys = [];
  for (const t of texts) {
    const key = catPickKey(t);
    if (!key || /^\[\w+\]$/.test(key) || !/\p{L}/u.test(key) || cache[key] || keys.includes(key)) continue;
    keys.push(key);
    if (keys.length >= CAT_PICK_MAX) break;
  }
  const cats = catPickCats();
  if (!keys.length || !cats.length) return 0;
  const items = keys.map((k, i) => ({ id: `c${i}`, text: k }));
  let res = null;
  try {
    res = await aiCloudPickCategories({ items, categories: cats, wallets: catPickWalletNames() });
  } catch { res = null; }
  // A refused preview, offline or the cap: nothing is remembered, so it can be asked later.
  if (!res && !catPickAuto()) return 0;
  const now = Date.now();
  let n = 0;
  const picks = new Map(((res && res.picks) || []).map((p) => [p.id, p]));
  items.forEach((it, i) => {
    const p = picks.get(it.id);
    if (p && p.category) n++;
    cache[keys[i]] = { c: p ? p.category : "", ...(p && p.wallet ? { w: p.wallet } : {}), at: now };
  });
  state.catPick = coerceCatPick(cache);
  if (typeof save === "function") save();
  return n;
}

// Using a suggestion: Talk to Kira remembers this payee as that spend.
function catPickLearn(text, category) {
  const key = catPickKey(text);
  if (!key || !category || !state) return;
  const learn = { ...(state.voiceLearn || {}), [key]: { kind: "expense", category, at: Date.now() } };
  state.voiceLearn = typeof coerceVoiceLearn === "function" ? coerceVoiceLearn(learn) : learn;
}

function catPickChip(category, attrs) {
  return `<button type="button" class="cat-pick-chip" ${attrs}><span class="ai-plus-badge" translate="no">AI+</span> <span>${escapeHtml(tr("Kira suggests: {cat}", { cat: category }))}</span> <span class="cat-pick-use">· ${escapeHtml(tr("Use"))}</span></button>`;
}

/* ---------- Statement review ---------- */
function catPickStatementRows(items) {
  return (items || []).filter((it) => it && it.kind === "spend" && !it.category && !it.userCat && it.payee);
}
function catPickStatementSync() {
  const box = document.getElementById("stmt-catpick");
  if (!box) return;
  const rows = typeof stmtUi !== "undefined" ? catPickStatementRows(stmtUi.items) : [];
  const open = rows.filter((it) => !state.catPick || !state.catPick[catPickKey(it.payee)]);
  box.hidden = !(catPickOn() && !catPickAuto() && open.length > 0);
}
async function catPickStatement(items, opts) {
  catPickStatementSync();
  if (!catPickAuto() && !(opts && opts.tap)) return 0;
  const rows = catPickStatementRows(items);
  if (!rows.length) return 0;
  const n = await catPickAsk(rows.map((it) => it.payee), opts);
  if (typeof stmtUi !== "undefined" && stmtUi.items === items && document.getElementById("stmt-dialog")?.open && typeof renderStatementReview === "function") {
    renderStatementReview();
  }
  return n;
}
// The chip for one review row ("" when there is nothing to suggest).
function catPickStatementChip(it, i) {
  if (!it || it.kind !== "spend" || it.category || it.userCat || !catPickOn()) return "";
  const s = catPickFor(it.payee);
  return s ? catPickChip(s.category, `data-stmt-catpick="${i}"`) : "";
}

/* ---------- Pending bank-alert cards ---------- */
function catPickPendingRows() {
  return ((state && state.pendingTxns) || []).filter((p) => p && !p.kind && p.merchant && (!p.category || p.category === "Others"));
}
function catPickPendingChip(p) {
  if (!p || p.kind || !p.merchant || (p.category && p.category !== "Others") || !catPickOn()) return "";
  const s = catPickFor(p.merchant);
  return s ? catPickChip(s.category, `data-pending-catpick="${escapeHtml(p.id)}"`) : "";
}
let catPickPendingBusy = false;
function catPickPendingRun() {
  if (catPickPendingBusy || !catPickAuto()) return;
  const rows = catPickPendingRows().filter((p) => !state.catPick || !state.catPick[catPickKey(p.merchant)]);
  if (!rows.length) return;
  catPickPendingBusy = true;
  catPickAsk(rows.map((p) => p.merchant)).then((n) => { if (n && typeof renderPending === "function") renderPending(); })
    .catch(() => {}).finally(() => { catPickPendingBusy = false; });
}

/* ---------- A manual spend saved as "Others" ---------- */
function catPickAfterSave(entryId) {
  if (!catPickAuto()) return;
  const e = (state.dailyExpenses || []).find((x) => x.id === entryId);
  if (!e || e.kind !== "expense" || (e.category && e.category !== "Others") || !String(e.note || "").trim()) return;
  catPickAsk([e.note]).then(() => {
    const cur = (state.dailyExpenses || []).find((x) => x.id === entryId);
    if (!cur || (cur.category && cur.category !== "Others")) return;
    const s = catPickFor(cur.note);
    if (!s) return;
    toast(tr("Kira suggests {cat} for {name}", { cat: s.category, name: String(cur.note).slice(0, 40) }), { action: { label: tr("Use"), run: () => {
      const now = (state.dailyExpenses || []).find((x) => x.id === entryId);
      if (!now || (now.category && now.category !== "Others")) return;
      now.category = s.category;
      // A wallet only where none was picked, and only one of the person's own.
      if (s.wallet && !now.walletId && typeof activeWallets === "function") {
        const w = activeWallets().find((x) => x.name === s.wallet);
        if (w) now.walletId = w.id;
      }
      catPickLearn(now.note, s.category);
      save();
      renderAll();
      toast(tr("Moved to {cat}", { cat: s.category }));
    } } });
  }).catch(() => {});
}

document.addEventListener("click", (e) => {
  const t = e.target instanceof Element ? e.target.closest("[data-stmt-catpick], [data-pending-catpick], #stmt-catpick-ask") : null;
  if (!t) return;
  if (t.id === "stmt-catpick-ask") {
    t.disabled = true;
    const items = typeof stmtUi !== "undefined" ? stmtUi.items : [];
    catPickStatement(items, { tap: true }).catch(() => 0).then((n) => {
      t.disabled = false;
      catPickStatementSync();
      if (!n && typeof stmtSay === "function" && document.getElementById("stmt-dialog")?.open) stmtSay(tr("Kira AI+ had no suggestions this time."));
    });
    return;
  }
  if (t.dataset.stmtCatpick != null) {
    const it = typeof stmtUi !== "undefined" ? stmtUi.items[Number(t.dataset.stmtCatpick)] : null;
    const s = it ? catPickFor(it.payee) : null;
    if (!it || !s || it.category || it.userCat) return;
    it.category = s.category;
    it.userCat = true;
    it.catPicked = true;
    catPickLearn(it.payee, s.category);
    if (typeof save === "function") save();
    renderStatementReview();
    return;
  }
  const p = ((state && state.pendingTxns) || []).find((x) => x.id === t.dataset.pendingCatpick);
  const s = p ? catPickFor(p.merchant) : null;
  if (!p || !s) return;
  p.category = s.category;
  catPickLearn(p.merchant, s.category);
  save();
  renderPending();
});

if (typeof window !== "undefined") {
  window.coerceCatPick = coerceCatPick;
  window.catPickKey = catPickKey;
  window.catPickAsk = catPickAsk;
  window.catPickFor = catPickFor;
  window.catPickStatement = catPickStatement;
  window.catPickPendingRun = catPickPendingRun;
  window.catPickAfterSave = catPickAfterSave;
}
