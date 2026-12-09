/* Duitful — bill splitting & payment requests (Phase 1).
 *
 * Loaded BEFORE script.js, exactly like investments.js: every script.js
 * global used here (state, save, uid, fmtMoney, escapeHtml, todayISO,
 * currentMonthISO, toast, renderAll, canOcr, gate, startReceiptScan) is read
 * at CALL time only — nothing in this file touches them while loading.
 *
 * Two hard rules the whole feature is built around:
 *   1. Duitful never moves money. A request is an IOU record; the payer pays
 *      in their own banking app and Duitful records the settlement. Nothing
 *      here may initiate, hold or route a payment (BNM licensing boundary).
 *   2. Splitting never rewrites what you paid. Your RM 100 expense stays
 *      RM 100; what the others owe becomes receivables, and each repayment
 *      is booked as its own income row on the day it landed.
 *
 * Transport is state-passing, not connections: the request is ~300 bytes of
 * JSON that travels inside a QR code or a URL fragment. Fragments are never
 * sent to a server, so a shared link is decoded entirely on the recipient's
 * device. No WebRTC, no signalling, no account.
 *
 * Splitting is free for everyone — there is deliberately no gate() call
 * anywhere in this file. The one exception is the OCR entry point, which
 * hands off to the existing receipt-scan pipeline and inherits ITS Pro
 * gating and monthly quota (see splitStartScan).
 */

/* ---------- payload format ----------

   DFS2.<base64url(packed fields)>          every new link (see splitPack)
   DFS1.<base64url(deflate-raw(JSON))>      older links, still decoded
   DFS1u.<base64url(JSON)>                  older uncompressed fallback

   The version lives in the prefix AND in `v`, so a future DFS2 payload is
   rejected by the prefix check before anything tries to read its fields.
   This encoder must stay byte-compatible with the decoder in /split/index.html
   — that public page is the contract. */

const SPLIT_PREFIX = "DFS";
const SPLIT_VERSION = 1;
const SPLIT_LINK_BASE = "https://duitful.app/split";
// Same-origin hand-off slot written by the /split page. Plain localStorage on
// purpose: it holds request metadata only, never account data, and the app
// consumes + clears it on the next unlock.
const SPLIT_PENDING_KEY = "duitful.pendingSplit";

// "How to pay me" rails. Four rows is enough for DuitNow + two banks + an
// e-wallet, and the caps keep a payload inside a scannable QR.
const SPLIT_PAY_MAX_ROWS = 4;
const SPLIT_PAY_LABEL_MAX = 20;
const SPLIT_PAY_VALUE_MAX = 40;
const SPLIT_NAME_MAX = 40;
const SPLIT_TITLE_MAX = 60;
const SPLIT_NOTE_MAX = 140;
// Remembered names for autocomplete. Local only — Duitful never reads a
// contact book, so this list is built purely from what the user typed.
const SPLIT_NAMES_CAP = 20;

/* ---------- Phase 2 constants ---------- */

// Auto-match tolerance for a captured incoming transfer. An exact hit is the
// normal case; anything inside RM 1 (a rounded transfer, a bank's cent-level
// truncation) is still offered — but ALWAYS behind a confirm tap, never
// applied on its own.
const SPLIT_MATCH_TOLERANCE = 1;
// Money compare epsilon — 2-dp values, so half a cent is "the same number".
const SPLIT_MATCH_EPS = 0.005;
// At most this many people are offered as choices when a captured amount
// matches more than one open request. Beyond that the list stops being a
// decision and starts being a puzzle.
const SPLIT_MATCH_MAX_CHOICES = 4;
// An open request with NO due date starts nagging once it is this old. Two
// weeks is long enough that "I'll get it back at lunch" has clearly failed
// and short enough that the trail is still warm.
const SPLIT_STALE_DAYS = 14;

/* ---------- Phase 2.5 constants (itemized split) ---------- */

const SPLIT_ITEM_NAME_MAX = 40;
// A receipt with more lines than this is either a wholesale run or OCR noise;
// either way the composer stops being usable long before it stops parsing.
const SPLIT_ITEMS_MAX = 40;
// Anything above this on a single line is a phone number, a member id or a
// mis-read — not a dish.
const SPLIT_ITEM_PRICE_MAX = 10000;
// Expand a quantity into separate tickable rows only up to this many. Three
// teh ais should be three rows people can claim individually; a tray of 24
// eggs should stay one.
const SPLIT_QTY_EXPAND_MAX = 4;

/* ---------- shape ---------- */

function emptySplit() {
  return { out: [], in: [], names: [], me: "", payTo: [], payToEnabled: false, relayOff: false, relayNotifyOff: false, meAsked: false, recurring: [] };
}

function splitIsDate(v) {
  return typeof v === "string" && /^\d{4}-\d{2}-\d{2}$/.test(v);
}

function splitNum(v) {
  return Number.isFinite(Number(v)) ? Number(v) : 0;
}

function splitRound2(v) {
  return Math.round((Number(v) || 0) * 100) / 100;
}

function splitText(v, max) {
  return String(v == null ? "" : v).replace(/\s+/g, " ").trim().slice(0, max);
}

// Accepts every shape a `pay` block has ever travelled in: the canonical
// [label, value] pairs, stored {label, value} objects, and the legacy single
// string (rendered as one unlabelled line). Rows without a value are dropped —
// a bank name with no number is not payable information.
function coerceSplitPayRows(raw) {
  const src = Array.isArray(raw) ? raw : raw ? [raw] : [];
  const rows = [];
  for (const r of src) {
    if (rows.length >= SPLIT_PAY_MAX_ROWS) break;
    let label = "";
    let value = "";
    let walletId = "";
    if (Array.isArray(r)) { label = r[0]; value = r[1]; walletId = r[2] || ""; }
    else if (r && typeof r === "object") { label = r.label; value = r.value; walletId = r.walletId || ""; }
    else { value = r; }
    label = splitText(label, SPLIT_PAY_LABEL_MAX);
    value = splitText(value, SPLIT_PAY_VALUE_MAX);
    walletId = typeof walletId === "string" ? walletId.trim().slice(0, 40) : "";
    if (!value) continue;
    const row = { label, value };
    if (walletId) row.walletId = walletId;
    rows.push(row);
  }
  return rows;
}

function coerceSplitPerson(raw) {
  const p = raw && typeof raw === "object" ? raw : {};
  const repayments = (Array.isArray(p.repayments) ? p.repayments : [])
    .filter((r) => r && splitIsDate(r.date) && Number.isFinite(Number(r.amount)))
    .map((r) => {
      const row = { date: r.date, amount: Math.max(0, Number(r.amount)) };
      const wid = typeof r.walletId === "string" ? r.walletId.trim().slice(0, 40) : "";
      if (wid) row.walletId = wid;
      return row;
    })
    .sort((a, b) => (a.date < b.date ? -1 : 1));
  const status = ["open", "settled", "cancelled"].includes(p.status) ? p.status : "open";
  return {
    // The person id IS the payload id — it is what makes ingest idempotent,
    // so it must survive every coercion and every CSV round-trip untouched.
    id: typeof p.id === "string" && p.id ? p.id : uid(),
    name: splitText(p.name, SPLIT_NAME_MAX) || "Someone",
    amount: Math.max(0, splitNum(p.amount)),
    // Per-person note. An itemized split writes each person's own breakdown
    // here ("Ayam goreng 12.00 · ½ Tomyam 9.25 · charges 2.25") because the
    // items themselves are compose-time only — this line IS the durable
    // record, and it is what rides out in the request payload's `n`.
    note: splitText(p.note, SPLIT_NOTE_MAX),
    status,
    settledDate: splitIsDate(p.settledDate) ? p.settledDate : "",
    repayments,
    // Tick-what-you-had: the random key the friend's own page picked with,
    // so their link finds their line once the payer closes the ticking.
    pk: typeof p.pk === "string" && SPLIT_PICK_KEY_RX.test(p.pk) ? p.pk : "",
  };
}

/* ---------- tick what you had (a bill friends split themselves) ----------
   The payer scans the receipt and sends ONE link. Each friend opens it, picks
   their name, ticks what they had, and their picks come back through the
   bill's encrypted mailbox as events (the same append-only rail "I've paid"
   uses, so the server learns nothing new). The payer's app adds them up live;
   "Done" turns the picks into ordinary requests, one per person. Items nobody
   ticks stay with the payer. */
const SPLIT_PICK_KEY_RX = /^[A-Za-z0-9_-]{6,24}$/;
const SPLIT_PICK_ITEMS_MAX = 60;
function coerceSplitPick(raw) {
  const r = raw && typeof raw === "object" ? raw : null;
  if (!r) return null;
  const items = (Array.isArray(r.items) ? r.items : []).slice(0, SPLIT_PICK_ITEMS_MAX)
    .map((it) => ({ n: splitText(it && it.n, SPLIT_ITEM_NAME_MAX) || "Item", p: Math.max(0, splitRound2(splitNum(it && it.p))) }))
    .filter((it) => it.p > 0);
  const idx = (list) => [...new Set((Array.isArray(list) ? list : []).map(Number).filter((i) => Number.isInteger(i) && i >= 0 && i < items.length))];
  const picks = {};
  if (r.picks && typeof r.picks === "object") {
    for (const [k, v] of Object.entries(r.picks)) {
      if (!SPLIT_PICK_KEY_RX.test(k) || !v || typeof v !== "object") continue;
      picks[k] = { n: splitText(v.n, SPLIT_NAME_MAX) || "Someone", it: idx(v.it), at: Math.max(0, Number(v.at) || 0) };
    }
  }
  return {
    items,
    charges: Math.max(0, splitRound2(splitNum(r.charges))),
    cm: r.cm === "proportional" ? "proportional" : "equal",
    mine: idx(r.mine),
    picks,
    done: !!r.done,
  };
}

function coerceSplitOut(raw) {
  const r = raw && typeof raw === "object" ? raw : {};
  const people = [];
  for (const x of Array.isArray(r.people) ? r.people : []) {
    try { people.push(coerceSplitPerson(x)); } catch {}
  }
  const summed = people.reduce((s, p) => s + p.amount, 0);
  const total = splitNum(r.total);
  return {
    id: typeof r.id === "string" && r.id ? r.id : uid(),
    // "loan" = money lent (an IOU that stands on its own); "split" = a share
    // of a bill you paid. One shape, because partial repayment is legal on
    // both and there is no reason to write that maths twice.
    kind: r.kind === "loan" ? "loan" : "split",
    title: splitText(r.title, SPLIT_TITLE_MAX) || "Request",
    date: splitIsDate(r.date) ? r.date : todayISO(),
    note: splitText(r.note, SPLIT_NOTE_MAX),
    // total is the WHOLE bill including your own share (for a loan it is the
    // amount lent). A missing total falls back to the people's sum rather
    // than to 0, so an imported record still renders a sane "your share".
    total: total > 0 ? total : summed,
    dueDate: splitIsDate(r.dueDate) ? r.dueDate : "",
    expenseId: typeof r.expenseId === "string" ? r.expenseId : "",
    people,
    // The bill's encrypted mailbox (see "the encrypted relay" below). Absent
    // on link-only bills and on everything made before the relay existed.
    relay: coerceSplitRelay(r.relay, { own: true }),
    pick: coerceSplitPick(r.pick),
  };
}

function coerceSplitIn(raw) {
  const r = raw && typeof raw === "object" ? raw : {};
  const status = ["open", "settled", "declined"].includes(r.status) ? r.status : "open";
  return {
    id: typeof r.id === "string" && r.id ? r.id : uid(),
    from: splitText(r.from, SPLIT_NAME_MAX) || "Someone",
    title: splitText(r.title, SPLIT_TITLE_MAX) || "Payment request",
    date: splitIsDate(r.date) ? r.date : todayISO(),
    amount: Math.max(0, splitNum(r.amount)),
    note: splitText(r.note, SPLIT_NOTE_MAX),
    dueDate: splitIsDate(r.dueDate) ? r.dueDate : "",
    // The requester's transfer details ride along until the record settles,
    // each row keeping its own copy button so pasting into a banking app is
    // one tap with nothing to trim.
    pay: coerceSplitPayRows(r.pay),
    status,
    settledDate: splitIsDate(r.settledDate) ? r.settledDate : "",
    expenseId: typeof r.expenseId === "string" ? r.expenseId : "",
    // The requester's mailbox, when their link carried one: settling here
    // drops an encrypted "I've paid" into it, so they see it without a chat.
    relay: coerceSplitRelay(r.relay, { own: false }),
  };
}

// Mirrors coerceState()'s contract: one broken record is dropped, one broken
// field falls back to its own default, and nothing in here may throw its way
// into a full state wipe.
function coerceSplit(raw) {
  const s = raw && typeof raw === "object" ? raw : {};
  const safe = (fn, fallback) => { try { return fn(); } catch { return fallback; } };
  const safeMap = (arr, fn) => {
    if (!Array.isArray(arr)) return [];
    const out = [];
    for (const x of arr) { try { out.push(fn(x)); } catch {} }
    return out;
  };
  const names = [];
  for (const n of Array.isArray(s.names) ? s.names : []) {
    const clean = safe(() => splitText(n, SPLIT_NAME_MAX), "");
    if (clean && !names.some((x) => x.toLowerCase() === clean.toLowerCase())) names.push(clean);
    if (names.length >= SPLIT_NAMES_CAP) break;
  }
  return {
    out: safeMap(s.out, coerceSplitOut),
    in: safeMap(s.in, coerceSplitIn),
    names,
    me: safe(() => splitText(s.me, SPLIT_NAME_MAX), ""),
    payTo: safe(() => coerceSplitPayRows(s.payTo), []),
    // Opt-in, always. Transfer details never leave the device until the user
    // turns this on, and the share dialog previews them before they do.
    payToEnabled: !!s.payToEnabled,
    // The relay is on unless the user chose link-only in Settings.
    relayOff: !!s.relayOff,
    // "Siti says they paid" while Duitful is closed: on unless turned off.
    relayNotifyOff: !!s.relayNotifyOff,
    // The once-only "your name / DuitNow" box has been shown (it never comes
    // back; the pay-to sheet edits both after that).
    meAsked: !!s.meAsked,
    // Recurring splits (split-recurring.js): rent, utilities, subscriptions.
    recurring: typeof coerceRecurring === "function"
      ? safeMap(s.recurring, coerceRecurring)
      : (Array.isArray(s.recurring) ? s.recurring : []),
  };
}

/* ---------- accessors ---------- */

function splitState() {
  if (typeof state !== "object" || !state) return emptySplit();
  if (!state.split || typeof state.split !== "object") state.split = emptySplit();
  const s = state.split;
  if (!Array.isArray(s.out)) s.out = [];
  if (!Array.isArray(s.in)) s.in = [];
  if (!Array.isArray(s.names)) s.names = [];
  if (!Array.isArray(s.payTo)) s.payTo = [];
  if (typeof s.me !== "string") s.me = "";
  if (!Array.isArray(s.recurring)) s.recurring = [];
  return s;
}

function splitOutList() { return splitState().out; }
function splitInList() { return splitState().in; }

function splitPersonPaid(p) {
  return (p && Array.isArray(p.repayments) ? p.repayments : []).reduce((s, r) => s + (Number(r.amount) || 0), 0);
}

function splitPersonRemaining(p) {
  return Math.max(0, splitRound2((Number(p && p.amount) || 0) - splitPersonPaid(p)));
}

// Every open person, flattened with their parent record — the owed surfaces
// list people, not bills, because that is the unit you chase and settle.
function splitOpenPeople() {
  const out = [];
  for (const rec of splitOutList()) {
    for (const p of rec.people || []) {
      if (p.status !== "open") continue;
      out.push({ rec, person: p });
    }
  }
  return out;
}

function splitOpenIncoming() {
  return splitInList().filter((r) => r.status === "open");
}

function splitTotals() {
  const owedToYou = splitOpenPeople().reduce((s, x) => s + splitPersonRemaining(x.person), 0);
  const youOwe = splitOpenIncoming().reduce((s, r) => s + (Number(r.amount) || 0), 0);
  return {
    owedToYou: splitRound2(owedToYou),
    youOwe: splitRound2(youOwe),
    openOut: splitOpenPeople().length,
    openIn: splitOpenIncoming().length,
  };
}

function splitFindPerson(personId) {
  for (const rec of splitOutList()) {
    const person = (rec.people || []).find((p) => p.id === personId);
    if (person) return { rec, person };
  }
  return null;
}

function splitRememberName(name) {
  const clean = splitText(name, SPLIT_NAME_MAX);
  if (!clean) return;
  const s = splitState();
  s.names = [clean].concat(s.names.filter((n) => n.toLowerCase() !== clean.toLowerCase())).slice(0, SPLIT_NAMES_CAP);
}

// Local-date day delta. Deliberately not Date.parse() on the bare ISO string:
// that is parsed as UTC midnight and would put "due today" a day out for
// anyone east of UTC — which is everyone this app is built for.
function splitDaysUntil(iso) {
  if (!splitIsDate(iso)) return NaN;
  const now = new Date();
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const parts = iso.split("-").map(Number);
  const target = new Date(parts[0], parts[1] - 1, parts[2]);
  return Math.round((target - today) / 86400000);
}

function splitDayLabel(iso) {
  return typeof formatDayLabel === "function" ? formatDayLabel(iso) : iso;
}

function splitDueLabel(iso) {
  const delta = splitDaysUntil(iso);
  if (!Number.isFinite(delta)) return "";
  if (delta === 0) return tr("due today");
  if (delta === 1) return tr("due tomorrow");
  if (delta < 0) return trn(-delta, "{n} day overdue", "{n} days overdue");
  return tr("due {date}", { date: splitDayLabel(iso) });
}

function splitAgeLabel(iso) {
  const delta = splitDaysUntil(iso);
  if (!Number.isFinite(delta)) return "";
  const days = -delta;
  if (days <= 0) return tr("today");
  if (days === 1) return tr("1 day ago");
  if (days < 30) return tr("{n} days ago", { n: days });
  const months = Math.round(days / 30);
  return trn(months, "{n} month ago", "{n} months ago");
}

/* ---------- encode / decode ---------- */

function splitPayloadError(code, message) {
  const err = new Error(message || code);
  err.code = code;
  return err;
}

function splitBytesToB64Url(bytes) {
  let s = "";
  for (let i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function splitB64UrlToBytes(str) {
  let s = String(str).replace(/-/g, "+").replace(/_/g, "/");
  while (s.length % 4) s += "=";
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

async function splitInflate(bytes) {
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("deflate-raw"));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}

// Only DFS1 links were ever compressed; new links aren't (see splitPack).
/* DFS2 — the packed form every new link uses. JSON's field names, a full
   ISO date and deflate's own overhead were most of a 190-character link; the
   same request packs into well under half of that. Fields are positional,
   separated by U+001F (a character no title or name can contain — splitText
   strips control characters), pay rows by U+001E:

     t ␟ id ␟ title ␟ date ␟ amount ␟ from ␟ due ␟ note ␟ currency ␟ pay… ␟ check

   t is "r" (request) or "p" (paid); dates are days since 2020-01-01 and the
   amount is whole sen, both in base 36. Empty trailing fields are dropped.
   DFS1 links (JSON) still decode forever; an older app that meets a DFS2
   link says "made with a newer Duitful — update", never "damaged". */
const SPLIT_DAY0 = Date.UTC(2020, 0, 1);
function splitDayPack(iso) {
  if (!splitIsDate(iso)) return "";
  const [y, m, d] = iso.split("-").map(Number);
  return Math.round((Date.UTC(y, m - 1, d) - SPLIT_DAY0) / 864e5).toString(36);
}
function splitDayUnpack(v) {
  if (!v) return "";
  const n = parseInt(v, 36);
  if (!Number.isFinite(n)) return "";
  return new Date(SPLIT_DAY0 + n * 864e5).toISOString().slice(0, 10);
}
function splitPack(obj) {
  const clean = (v) => String(v == null ? "" : v).replace(/[\u001e\u001f]/g, " ");
  const f = [
    obj.t === "paid" ? "p" : obj.t === "pick" ? "k" : "r",
    clean(obj.id),
    clean(obj.ti),
    splitDayPack(obj.d),
    Math.round((Number(obj.a) || 0) * 100).toString(36),
    clean(obj.fr),
    splitDayPack(obj.dd),
    clean(obj.n),
    obj.c && obj.c !== "MYR" ? clean(obj.c) : "",
  ];
  for (const row of Array.isArray(obj.pay) ? obj.pay : []) f.push(`${clean(row[0])}\u001e${clean(row[1])}`);
  while (f.length > 6 && f[f.length - 1] === "") f.pop();
  const body = f.join("\u001f");
  return `${body}\u001f${splitCheck(body)}`;
}
// Two base-36 characters of FNV-1a over the packed fields. JSON failed loudly
// when a chat app trimmed or garbled a link; packed fields would instead read
// as a valid request with a wrong amount. This makes damage a refusal again.
function splitCheck(text) {
  let h = 0x811c9dc5;
  const bytes = new TextEncoder().encode(text);
  for (let i = 0; i < bytes.length; i++) { h ^= bytes[i]; h = Math.imul(h, 16777619) >>> 0; }
  return (h % 1296).toString(36).padStart(2, "0");
}
function splitUnpack(text) {
  const all = String(text);
  const cut = all.lastIndexOf("\u001f");
  if (cut < 0 || splitCheck(all.slice(0, cut)) !== all.slice(cut + 1)) return null;
  const f = all.slice(0, cut).split("\u001f");
  if (f.length < 6 || (f[0] !== "r" && f[0] !== "p" && f[0] !== "k")) return null;
  const obj = { v: 2, t: f[0] === "p" ? "paid" : f[0] === "k" ? "pick" : "req", id: f[1], ti: f[2], d: splitDayUnpack(f[3]), a: parseInt(f[4], 36) / 100 };
  if (f[5]) obj.fr = f[5];
  if (f[6]) obj.dd = splitDayUnpack(f[6]);
  if (f[7]) obj.n = f[7];
  if (f[8]) obj.c = f[8];
  const pay = f.slice(9).map((r) => r.split("\u001e")).filter((r) => r[1]);
  if (pay.length) obj.pay = pay.map((r) => [r[0] || "", r[1]]);
  return obj;
}

async function splitEncodePayload(obj) {
  return `${SPLIT_PREFIX}2.${splitBytesToB64Url(new TextEncoder().encode(splitPack(obj)))}`;
}

async function splitDecodePayload(raw) {
  const parts = splitRelayParse(String(raw == null ? "" : raw).trim());
  const obj = await splitDecodeBare(parts.code);
  if (parts.relay && (obj.t === "req" || obj.t === "pick")) obj.relay = parts.relay;
  return obj;
}

async function splitDecodeBare(text) {
  const m = /^DFS(\d+)(u?)\.(.+)$/.exec(text);
  if (!m) throw splitPayloadError("not-duitful");
  // Unknown MAJOR version is refused before any field is read — that is the
  // whole point of putting the version in the prefix.
  const major = Number(m[1]);
  if (major !== 1 && major !== 2) throw splitPayloadError("version");
  let bytes;
  try {
    bytes = splitB64UrlToBytes(m[3]);
    if (major === 1 && !m[2]) bytes = await splitInflate(bytes);
  } catch {
    throw splitPayloadError("damaged");
  }
  let obj;
  try {
    const text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    obj = major === 2 ? splitUnpack(text) : JSON.parse(text);
  } catch {
    throw splitPayloadError("damaged");
  }
  if (!obj || typeof obj !== "object") throw splitPayloadError("damaged");
  // Two payload types travel on this rail: a request ("you owe me") and a
  // settlement receipt ("I've paid"). Both decode here; splitIngestCode
  // routes them, because what they DO on arrival is completely different.
  if (obj.t !== "req" && obj.t !== "paid" && obj.t !== "pick") throw splitPayloadError("damaged");
  if (!Number.isFinite(Number(obj.a))) throw splitPayloadError("damaged");
  if ((obj.c || "MYR") !== "MYR") throw splitPayloadError("currency");
  return obj;
}

function splitErrorMessage(err) {
  switch (err && err.code) {
    case "not-duitful": return tr("That doesn't look like a Duitful request code. Ask the sender to re-share it.");
    case "version": return tr("This request was made with a newer Duitful. Update the app and try again.");
    case "currency": return tr("Only Malaysian Ringgit requests are supported in this version.");
    // A receipt whose request never landed here — most often the payer scanned
    // someone else's code, or the request was already cancelled and deleted.
    case "paid-unknown": return tr("That receipt is for a request this device doesn't have. If you cancelled it, there's nothing left to settle.");
    case "paid-mine": return tr("That's a receipt for a request you received, not one you sent.");
    case "own": return tr("That's your own request — you can't add it as one you owe.");
    case "pick": return tr("That link is a bill to tick what you had. Open it in your browser, tick your items, and your share comes back as a request.");
    default: return tr("That request code looks damaged — messaging apps sometimes trim long links. Ask for it again.");
  }
}

// Builds the outgoing request for one person. `a` is always the CURRENT
// remaining, never the original share — re-sharing after a partial repayment
// must tell the truth about what is still owed.
function splitRequestPayload(rec, person) {
  const s = splitState();
  const payload = {
    v: SPLIT_VERSION,
    t: "req",
    id: person.id,
    ti: rec.title,
    d: rec.date,
    a: splitPersonRemaining(person),
  };
  // Readers default to MYR, so it only travels when it isn't.
  const cur = typeof currentCurrency === "function" ? currentCurrency() : "MYR";
  if (cur !== "MYR") payload.c = cur;
  const me = splitText(s.me, SPLIT_NAME_MAX);
  if (me) payload.fr = me;
  // The person's own breakdown wins over the record-wide note: on an itemized
  // split "what am I actually paying for" is the per-person line, and on
  // every other kind of request that field is empty and this is a no-op.
  const note = splitText(person && person.note, SPLIT_NOTE_MAX) || rec.note;
  if (note) payload.n = note;
  if (rec.dueDate) payload.dd = rec.dueDate;
  // Opt-in only. payTo can be fully populated and still never leave the
  // device while the master toggle is off — that invariant is under test.
  if (s.payToEnabled) {
    const rows = coerceSplitPayRows(s.payTo);
    if (rows.length) payload.pay = rows.map((r) => [r.label, r.value]);
  }
  return payload;
}

// The receipt flowing the other way: "I've paid you." Field-for-field the
// shape the /split page already renders (it shipped that state in Phase 1),
// and `id` is the ORIGINAL request id — that is what lets the requester find
// the right person without any account, server or contact list.
//
// Deliberately never carries `pay`: transfer details belong to whoever is
// asking for money, and a receipt is the opposite direction.
function splitPaidPayload(rec, opts) {
  const o = opts || {};
  const s = splitState();
  const payload = {
    v: SPLIT_VERSION,
    t: "paid",
    id: rec.id,
    ti: rec.title,
    d: splitIsDate(o.date) ? o.date : (splitIsDate(rec.settledDate) ? rec.settledDate : todayISO()),
    a: splitRound2(Number(rec.amount) || 0),
  };
  const cur = typeof currentCurrency === "function" ? currentCurrency() : "MYR";
  if (cur !== "MYR") payload.c = cur;
  const me = splitText(s.me, SPLIT_NAME_MAX);
  if (me) payload.fr = me;
  return payload;
}

function splitShareLink(code) {
  return `${SPLIT_LINK_BASE}#${code}`;
}

// How a request or receipt reads in a chat. The sentence a person reads comes
// first and the link goes last on its own line: a message that OPENS with
// 300 characters of code is what a phishing link looks like.
function splitWhenPhrase(iso) {
  if (!splitIsDate(iso) || iso === todayISO()) return tr("today");
  return tr("on {date}", { date: splitDayLabel(iso) });
}
function splitForPhrase(rec) {
  // The default loan title is the lender's word for it; to the borrower
  // "for Money lent" reads like a form field.
  if (rec.kind === "loan" && (!rec.title || rec.title === "Money lent")) return tr("the money I lent you");
  return rec.title;
}
function splitPayLine() {
  const s = splitState();
  if (!s.payToEnabled) return "";
  const rows = coerceSplitPayRows(s.payTo);
  return rows.length ? tr("Pay to {rows}", { rows: rows.map((r) => (r.label ? `${r.label} ${r.value}` : r.value)).join(" · ") }) : "";
}

function splitPaidShareText(rec, code, date) {
  const s = splitState();
  const who = splitText(s.me, SPLIT_NAME_MAX) || "I";
  const amount = typeof fmtMoney === "function" ? fmtMoney(rec.amount) : String(rec.amount);
  const line = who === "I"
    ? tr("I've paid {a} for {what} {when}.", { a: amount, what: rec.title, when: splitWhenPhrase(date) })
    : tr("{who} paid {a} for {what} {when}.", { who, a: amount, what: rec.title, when: splitWhenPhrase(date) });
  return `${line}\n${tr("Receipt:")} ${splitShareLink(code)}`;
}

function splitShareText(rec, person, code, opts) {
  const s = splitState();
  const who = splitText(s.me, SPLIT_NAME_MAX);
  const amount = typeof fmtMoney === "function"
    ? fmtMoney(splitPersonRemaining(person))
    : String(splitPersonRemaining(person));
  const what = splitForPhrase(rec);
  const due = rec.dueDate ? tr(", due {date}", { date: splitDayLabel(rec.dueDate) }) : "";
  // Remind used to resend the original request word for word. A nudge reads
  // as a nudge — and it is the amount still LEFT, after any part-payments.
  const head = opts && opts.remind
    ? tr("Friendly reminder: {a} still to go for {what}{due}.", { a: amount, what, due })
    : `${who ? `${who}: ` : ""}${tr("{a} for {what}{due}.", { a: amount, what, due })}`;
  const pay = splitPayLine();
  return `${head}${pay ? `\n${pay}` : ""}\n${tr("Details:")} ${splitShareLink(code)}`;
}

/* ---------- ingest ---------- */

// One door for every payload that arrives — pasted, scanned, deep-linked or
// handed off by the /split page — so idempotency and the error messages are
// written once. The payload's own `t` decides what happens next.
async function splitIngestCode(raw) {
  const obj = await splitDecodePayload(raw);
  if (obj.t === "paid") return splitIngestPaid(obj);
  // A tick-what-you-had link is a page to open, not a request to add.
  if (obj.t === "pick") throw splitPayloadError("pick");
  return splitIngestRequest(obj);
}

// Idempotent by payload id: the same request arriving twice (scanned AND
// opened from the link) lands as one record and a quiet "already added".
function splitIngestRequest(obj) {
  const id = typeof obj.id === "string" && obj.id ? obj.id : "";
  if (id && splitFindPerson(id)) throw splitPayloadError("own");
  if (id && splitInList().some((r) => r.id === id)) {
    return { kind: "request", duplicate: true, record: splitInList().find((r) => r.id === id) };
  }
  const record = coerceSplitIn({
    id: id || uid(),
    from: obj.fr,
    title: obj.ti,
    date: obj.d,
    amount: obj.a,
    note: obj.n,
    dueDate: obj.dd,
    pay: obj.pay,
    status: "open",
    relay: obj.relay,
  });
  splitInList().push(record);
  splitRememberName(record.from);
  save();
  if (typeof renderAll === "function") renderAll();
  return { kind: "request", duplicate: false, record };
}

/* A settlement receipt landing back on the requester's device.
 *
 * It NEVER settles anything by itself. A receipt is the payer's word, not a
 * bank confirmation — so it opens a confirm prompt and the repayment is
 * applied only when the person who is owed the money taps it. Everything
 * before that tap is read-only.
 *
 * Idempotence has two layers, because a receipt carries no id of its own
 * (the payload's `id` is the REQUEST's, by contract with the /split page):
 * a person who is no longer open is already done, and a repayment with the
 * same date and amount is the same receipt arriving twice.
 */
function splitIngestPaid(obj) {
  const id = typeof obj.id === "string" && obj.id ? obj.id : "";
  if (!id) throw splitPayloadError("damaged");
  // A receipt for a request YOU received means someone bounced your own
  // payload back — say so rather than hunting for a person who can't exist.
  if (splitInList().some((r) => r.id === id)) throw splitPayloadError("paid-mine");
  const found = splitFindPerson(id);
  if (!found) throw splitPayloadError("paid-unknown");
  const { rec, person } = found;
  const date = splitIsDate(obj.d) ? obj.d : todayISO();
  const claimed = splitRound2(Math.max(0, splitNum(obj.a)));
  const remaining = splitPersonRemaining(person);
  const amount = splitRound2(Math.min(claimed > 0 ? claimed : remaining, remaining));
  const from = splitText(obj.fr, SPLIT_NAME_MAX) || person.name;

  const done = person.status !== "open" || remaining <= 0;
  const alreadyBooked = (person.repayments || []).some(
    (r) => r.date === date && Math.abs(Number(r.amount) - amount) < SPLIT_MATCH_EPS,
  );
  if (done || alreadyBooked) {
    return { kind: "paid", duplicate: true, record: rec, person, amount, date, from };
  }

  splitPaidPrompt = { personId: person.id, amount, date, from, claimed };
  splitRenderPaidPrompt();
  splitShowDialog(splitPaidDialogEl());
  return { kind: "paid", duplicate: false, prompt: true, record: rec, person, amount, date, from };
}

// Same-origin hand-off from the /split page. Read-and-clear before ingesting
// so a payload this build can't parse (a future version, say) can't wedge
// every subsequent unlock behind the same error toast.
async function splitConsumePending() {
  let raw = null;
  try {
    raw = localStorage.getItem(SPLIT_PENDING_KEY);
    if (raw) localStorage.removeItem(SPLIT_PENDING_KEY);
  } catch { return; }
  // Every unlock also collects "I've paid" from the bills' mailboxes.
  if (!raw) { splitRelayPoll({ force: true }).catch(() => {}); return; }
  try {
    splitIngestToast(await splitIngestCode(raw));
  } catch (err) {
    if (typeof toast === "function") toast(splitErrorMessage(err));
  }
}

// One sentence per outcome, in the recipient's language of what just changed.
// A receipt that opened a confirm prompt says nothing — the prompt IS the
// message, and a toast behind a modal is noise.
function splitIngestToast(res) {
  if (!res || typeof toast !== "function") return;
  if (res.kind === "paid") {
    if (res.duplicate) toast(tr("{name} is already settled", { name: res.person.name }));
    return;
  }
  toast(res.duplicate ? tr("Already added") : tr("Request added: {name} · {a}", { name: res.record.from, a: fmtMoney(res.record.amount) }));
}

// Android App Link: a duitful.app/split link tapped in WhatsApp opens the
// native shell straight into this, instead of the browser. The payload still
// travels in the fragment and is still decoded locally — the deep link only
// changes which app catches it.
async function splitHandleDeepLink(url) {
  const raw = String(url == null ? "" : url);
  if (!/\/split(\/|#|\?|$)/i.test(raw)) return false;
  const code = splitCodeFromScanned(raw);
  if (!/^DFS\d/.test(code)) return false;
  try {
    splitIngestToast(await splitIngestCode(code));
  } catch (err) {
    if (typeof toast === "function") toast(splitErrorMessage(err));
  }
  return true;
}

/* ---------- reminders (lender side) ----------
   An open, due-dated receivable joins the SAME upcoming/reminders machinery
   as a debt due day — but on the LENDER's device. The borrower is never the
   channel; sending them a request link is optional and unrelated. */

// Opt-out for the chasing half only (Phase 2). The due-day reminder is the
// same promise a debt due day makes and stays; what you can switch off is
// Duitful reminding you about requests that have simply gone quiet.
function splitOverdueEnabled() {
  if (typeof state !== "object" || !state) return true;
  const prefs = state.reminders || {};
  return prefs.splitOverdue !== false;
}

// Days a request has been outstanding, counted from the day it was made.
function splitRequestAge(rec) {
  const delta = splitDaysUntil(rec && rec.date);
  return Number.isFinite(delta) ? -delta : NaN;
}

/* Three ways a receivable reaches the upcoming surface:
     - due inside the reminder window   → delta 0..cap, the Phase 1 behaviour
     - past its due date                → negative delta, shown until settled
     - no due date, older than 14 days  → the "you've quietly written this
       off" case, which is exactly the one worth surfacing
   The last two are the Phase 2 chasing rail and honour the opt-out. */
function splitUpcomingItems(daysAhead) {
  const cap = Math.max(0, Math.min(31, Number(daysAhead) || 0));
  const chasing = splitOverdueEnabled();
  const items = [];
  for (const rec of splitOutList()) {
    for (const p of rec.people || []) {
      if (p.status !== "open") continue;
      const remaining = splitPersonRemaining(p);
      if (remaining <= 0) continue;
      const base = {
        kind: "split",
        id: p.id,
        name: p.name,
        title: rec.title,
        amount: remaining,
        direction: "in",
      };
      if (rec.dueDate) {
        const delta = splitDaysUntil(rec.dueDate);
        if (!Number.isFinite(delta)) continue;
        const day = Number(rec.dueDate.slice(8, 10));
        if (delta >= 0) {
          if (delta <= cap) items.push({ ...base, delta, day });
        } else if (chasing) {
          items.push({ ...base, delta, day, overdue: true, overdueDays: -delta });
        }
        continue;
      }
      if (!chasing) continue;
      const age = splitRequestAge(rec);
      if (!Number.isFinite(age) || age < SPLIT_STALE_DAYS) continue;
      // No due date was ever set, so "how late" is simply how old it is.
      items.push({
        ...base,
        delta: -age,
        day: Number(rec.date.slice(8, 10)),
        overdue: true,
        stale: true,
        overdueDays: age,
      });
    }
  }
  return items;
}

// One-off native notifications (9am on the due date), unlike the monthly
// repeat used for debt due DAYS — a loan comes due once, not every month.
function splitNativeReminders() {
  const out = [];
  for (const rec of splitOutList()) {
    if (!rec.dueDate) continue;
    const delta = splitDaysUntil(rec.dueDate);
    if (!Number.isFinite(delta) || delta < 0) continue;
    for (const p of rec.people || []) {
      if (p.status !== "open") continue;
      const remaining = splitPersonRemaining(p);
      if (remaining <= 0) continue;
      const parts = rec.dueDate.split("-").map(Number);
      out.push({
        title: tr("{name} — due today", { name: p.name }),
        body: tr("{a} owed to you · {what}", { a: fmtMoney(remaining), what: rec.title }),
        at: new Date(parts[0], parts[1] - 1, parts[2], 9, 0, 0),
      });
    }
  }
  return out;
}

/* ---------- auto-match (Android auto-capture) ----------
   The notification listener parses an INCOMING transfer and asks this: does
   RM 23.50 landing in my account correspond to something someone owes me?
   The answer is only ever a suggestion. Nothing here mutates anything; the
   caller queues a pending action and the user taps, exactly like a captured
   card spend. Native-only in practice — the listener does not exist on the
   web — but the maths is plain and portable so it can be tested directly. */

// The flattened open receivables, in the shape the matcher compares against.
// Passing an explicit list (tests, future callers) short-circuits the state
// read entirely, which is what keeps the matcher a pure function.
function splitMatchCandidates() {
  return splitOpenPeople().map(({ rec, person }) => ({
    personId: person.id,
    name: person.name,
    title: rec.title,
    kind: rec.kind,
    remaining: splitPersonRemaining(person),
    month: typeof rsMonthOfRecord === "function" ? ((rsMonthOfRecord(rec.id) || {}).month || "") : "",
  }));
}

// Narrowing by name is allowed ONLY inside a set that already matched on
// money, and never on its own — it breaks a tie, it does not create one.
function splitMatchByName(list, text) {
  const hay = String(text || "").toLowerCase();
  if (!hay.trim()) return [];
  return list.filter((c) => {
    const name = String(c.name || "").toLowerCase().trim();
    if (name.length < 3) return false;
    if (hay.includes(name)) return true;
    const first = name.split(/\s+/)[0];
    return first.length >= 3 && hay.includes(first);
  });
}

/* parsed: { amount, currency?, sender?, raw? } — whatever the notification
   parser could pull out of the text.
   Returns { status, amount, matches, via }, where status is:
     "exact"     one open person owes precisely this much
     "near"      one open person is within RM 1 of it (still a confirm)
     "ambiguous" several are equally plausible — offer the choice, never pick
     "none"      nothing to suggest; the notification is dropped silently
   No status ever means "settle it". Every one of them ends in a tap. */
function splitMatchIncoming(parsed, candidates) {
  const p = parsed && typeof parsed === "object" ? parsed : {};
  const amount = splitRound2(splitNum(p.amount));
  const empty = { status: "none", amount, matches: [] };
  if (!(amount > 0)) return empty;
  // MYR only in v1, same rule the payloads follow. A foreign-currency credit
  // is not evidence about a ringgit IOU.
  if (p.currency && String(p.currency).toUpperCase() !== "MYR") return empty;

  const list = (Array.isArray(candidates) ? candidates : splitMatchCandidates())
    .filter((c) => c && Number(c.remaining) > 0);
  if (!list.length) return empty;

  let status = "exact";
  let matches = list.filter((c) => Math.abs(Number(c.remaining) - amount) < SPLIT_MATCH_EPS);
  if (!matches.length) {
    status = "near";
    matches = list.filter((c) => Math.abs(Number(c.remaining) - amount) <= SPLIT_MATCH_TOLERANCE + SPLIT_MATCH_EPS);
  }
  if (!matches.length) return empty;
  if (matches.length === 1) return { status, amount, matches, via: "amount" };

  const named = splitMatchByName(matches, `${p.sender || ""} ${p.raw || ""}`);
  if (named.length === 1) return { status, amount, matches: named, via: "name" };
  // The same housemate owing the same rent for two months: their transfer
  // pays the oldest month first. Only when every candidate is that one name
  // on a recurring split — two different people still get asked.
  if (named.length > 1 && named.every((c) => c.month && String(c.name).toLowerCase() === String(named[0].name).toLowerCase())) {
    const oldest = named.slice().sort((a, b) => (a.month < b.month ? -1 : a.month > b.month ? 1 : 0))[0];
    return { status, amount, matches: [oldest], via: "name" };
  }
  // Several people owe the same amount and the text doesn't say who paid.
  // Guessing here would settle the wrong person's debt, so the surface asks.
  return {
    status: "ambiguous",
    amount,
    matches: matches.slice(0, SPLIT_MATCH_MAX_CHOICES),
    via: "amount",
  };
}

/* ---------- wallet links ---------- */

// Active bank / e-wallet wallets offered in "Where to pay you".
function splitPayableWallets() {
  if (typeof activeWallets !== "function") return [];
  return activeWallets().filter((w) => w.type === "bank" || w.type === "ewallet");
}

// Brand name from walletBrands() when linked, else the wallet's own name.
function splitWalletPayLabel(w) {
  if (!w) return "";
  const b = typeof walletBrandById === "function" ? walletBrandById(w.provider) : null;
  return splitText((b && b.name) || w.name, SPLIT_PAY_LABEL_MAX);
}

// Default wallet for a repayment: the wallet the linked spend or bill was paid from.
function splitDefaultRepayWallet(rec) {
  if (!rec || !rec.expenseId || typeof walletById !== "function") return "";
  const spend = (state.dailyExpenses || []).find((e) => e.id === rec.expenseId);
  if (spend && spend.walletId && walletById(spend.walletId)) return spend.walletId;
  const bill = (state.expenses || []).find((e) => e.id === rec.expenseId);
  if (bill && bill.walletId && walletById(bill.walletId)) return bill.walletId;
  return "";
}

/* ---------- mutations ---------- */

// A repayment is money that actually landed, so it books an income row dated
// to the month it landed in — not a reduction of the original expense. The
// expense stays whatever you really paid; that is the "truthful cash flow"
// rule the whole feature hangs on. When a wallet is linked (defaulting to the
// bill's own wallet), the money lands in that wallet too; for a recurring
// split (where no income row is booked) it lands as a wallet move in, still a
// settlement and never income.
function splitRecordRepayment(personId, amount, dateISO, opts) {
  const found = splitFindPerson(personId);
  if (!found) return null;
  const { rec, person } = found;
  const remaining = splitPersonRemaining(person);
  const date = splitIsDate(dateISO) ? dateISO : todayISO();
  const paid = splitRound2(Math.min(Math.max(0, Number(amount) || 0), remaining));
  if (paid <= 0) return null;

  // A month of a recurring split booked only your share, so their payment
  // settles what they owe and is neither income nor a wallet credit (the
  // friends' share never left the wallet in Duitful).
  const recurring = typeof rsMonthOfRecord === "function" ? rsMonthOfRecord(rec.id) : null;
  const rawWid = recurring ? ""
    : (opts && Object.prototype.hasOwnProperty.call(opts, "walletId")
      ? String(opts.walletId || "")
      : splitDefaultRepayWallet(rec));
  const wallet = rawWid && typeof walletById === "function" ? walletById(rawWid) : null;
  const walletId = wallet ? wallet.id : "";

  const repRow = { date, amount: paid };
  if (walletId) repRow.walletId = walletId;
  person.repayments.push(repRow);
  person.repayments.sort((a, b) => (a.date < b.date ? -1 : 1));

  const month = date.slice(0, 7);
  const entry = recurring ? null : {
    id: uid(),
    name: `Split repayment — ${person.name} · ${rec.title}`,
    amount: paid,
    month,
    day: Number(date.slice(8, 10)),
    // A reimbursement is a one-off. Recurring it into next month would
    // invent income that never arrives.
    repeatNext: false,
    category: "Split repayment",
    note: `${person.name} · ${rec.title}`,
    splitPersonId: person.id,
  };
  if (entry) {
    if (walletId) entry.walletId = walletId;
    state.income.push(entry);
  }

  if (splitPersonRemaining(person) <= 0) {
    person.status = "settled";
    person.settledDate = date;
  }
  if (typeof kiraBumpStat === "function") kiraBumpStat("splitsMatched");
  save();
  return { record: rec, person, amount: paid, income: entry, walletId, recurring: !!recurring, settled: person.status === "settled" };
}

/* Settling from a payment that actually landed — a matched bank notification
   or a confirmed receipt. Always reached from a tap.

   The income row is the money that REALLY arrived, never the amount that was
   owed: that is the truthful-cash-flow rule. What this adds on top is the
   sub-RM 1 remainder a rounded transfer leaves behind (RM 23 sent against
   RM 23.50 owed) — the IOU closes, but no phantom 50 sen is booked as income.
   Anything larger stays open and visibly part-paid. */
function splitSettleFromPayment(personId, amount, dateISO, opts) {
  const found = splitFindPerson(personId);
  if (!found) return null;
  const { person } = found;
  const when = splitIsDate(dateISO) ? dateISO : todayISO();
  const remaining = splitPersonRemaining(person);
  const paid = splitRound2(Math.min(Math.max(0, Number(amount) || 0), remaining));
  const res = splitRecordRepayment(personId, paid, when, opts);
  if (!res) return null;
  const left = splitPersonRemaining(person);
  let writtenOff = 0;
  if (person.status === "open" && left > 0 && left <= SPLIT_MATCH_TOLERANCE) {
    writtenOff = left;
    person.status = "settled";
    person.settledDate = when;
    save();
  }
  return { ...res, settled: person.status === "settled", remaining: left, writtenOff };
}

function splitCancelPerson(personId) {
  const found = splitFindPerson(personId);
  if (!found) return false;
  found.person.status = "cancelled";
  save();
  return true;
}

// Settling an incoming request mirrors the lender side: the money left your
// pocket, so it is offered as a real dated expense rather than silently
// vanishing from the ledger.
function splitSettleIncoming(recordId, { logExpense, category, date } = {}) {
  const rec = splitInList().find((r) => r.id === recordId);
  if (!rec || rec.status !== "open") return null;
  const when = splitIsDate(date) ? date : todayISO();
  rec.status = "settled";
  rec.settledDate = when;
  let expense = null;
  if (logExpense) {
    expense = {
      id: uid(),
      createdAt: Date.now(),
      kind: "expense",
      date: when,
      amount: Number(rec.amount) || 0,
      category: splitText(category, 40) || "Split",
      note: `Paid ${rec.from} · ${rec.title}`,
    };
    state.dailyExpenses.push(expense);
    rec.expenseId = expense.id;
  }
  save();
  // Their link carried a mailbox: tell them in it. Fire and forget — the
  // "I've paid — tell them" share still works if this never arrives.
  if (rec.relay) splitRelayPostPaid(rec.relay, { id: rec.id, a: rec.amount, d: when, fr: splitState().me }).catch(() => {});
  return { record: rec, expense };
}

function splitDeclineIncoming(recordId) {
  const rec = splitInList().find((r) => r.id === recordId);
  if (!rec) return false;
  rec.status = "declined";
  save();
  return true;
}

/* ---------- shared bits of UI ---------- */

function splitPayRowsHtml(rows, { compact } = {}) {
  const list = coerceSplitPayRows(rows);
  if (!list.length) return "";
  return `<div class="split-pay-rows${compact ? " compact" : ""}">${list.map((r, i) => `
    <div class="split-pay-row">
      <span class="split-pay-label">${escapeHtml(r.label || tr("Pay to"))}</span>
      <span class="split-pay-value">${escapeHtml(r.value)}</span>
      <button type="button" class="ghost split-pay-copy" data-action="split-copy-value" data-value="${escapeHtml(r.value)}" data-index="${i}" aria-label="${escapeHtml(tr("Copy {label}", { label: r.label || tr("details") }))}">Copy</button>
    </div>`).join("")}</div>`;
}

function splitNameDatalist() {
  const names = splitState().names;
  if (!names.length) return "";
  return `<datalist id="split-name-options">${names.map((n) => `<option value="${escapeHtml(n)}"></option>`).join("")}</datalist>`;
}

async function splitCopyText(text) {
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    // Clipboard API is blocked in plenty of embedded webviews; the textarea
    // trick still works there and costs nothing when it isn't needed.
    try {
      const ta = document.createElement("textarea");
      ta.value = text;
      ta.setAttribute("readonly", "");
      ta.style.position = "fixed";
      ta.style.opacity = "0";
      document.body.appendChild(ta);
      ta.select();
      const ok = document.execCommand("copy");
      document.body.removeChild(ta);
      return ok;
    } catch { return false; }
  }
}

/* ---------- itemized split: receipt parsing (Phase 2.5) ----------

   OCR is PREFILL, never oracle. Everything this parser pulls out lands in an
   editable row and is shown to the user before a single sen is computed, so
   the worst a mis-read can do is waste a correction — never quietly bill the
   wrong person. Kept a PURE function over raw text (no DOM, no state) so the
   heuristics can be tested directly against real receipt shapes.

   Three buckets, decided per line:
     - summary lines (TOTAL, CASH, CHANGE, TUNAI, BAKI…) are DROPPED. They
       restate money that is already on the receipt; counting them again is
       the one mistake that silently doubles a bill.
     - charge lines (SERVICE, SST, GST, TAX, ROUNDING…) go to the charges
       bucket. That money belongs to the bill but to no dish.
     - everything else with a name and a price is an item candidate. */

/* Word-anchored, not substring. The substring versions booked "Cashew Nut"
   as a CASH summary line and "Taxi" as a TAX charge — and on a real NZ Curry
   House bill, "NET VALUE (EXCLD TAX) 85.00" landed in the charges bucket, so
   RM 85 of net value was added on top of RM 90.10 of items and the split came
   out at double. \b alone is not enough there (it is a genuine word), which
   is why NET VALUE / EXCL lines are excluded outright below. */
// "[A-Z]?OUNDING": the reader turns "Bill rounding" into "Eill Tounding" on a
// real photo, and the rounding then showed up as a dish to tick.
const SPLIT_CHARGE_RX = /\b(SERVICE\s*CHARGE|SERVICE|SST|GST|TAX|CUKAI|ROUNDING|[A-Z]?OUNDING|ROUNDNG|PEMBUNDARAN|SRV|SVC)\b/i;
// A unit price printed with the line: "(18.90/ea)", "(18.90/" or "@18.90".
const SPLIT_UNIT_RX = /(?:\(\s*|@\s*)(\d{1,5}[.,]\d{2})\s*\/?\s*(?:e\s*a\b|ea\)|unit|pc)?/i;
const SPLIT_UNIT_LINE_RX = /^\(?\s*(\d{1,5}[.,]\d{2})\s*\/\s*[a-z]{0,3}\s*\)?\s*$/i;
/* Tender lines ("VISA 104.90", "TNG eWallet 12.00") restate the total as the
   way it was paid. Without them a card-paid receipt grew a phantom item the
   size of the whole bill, and the scan flagged a correct total as wrong. */
const SPLIT_SUMMARY_RX = /\b(TOTAL|SUB[-\s]?TOTAL|CASH|CHANGE|TUNAI|JUMLAH|DISCOUNT|DISKAUN|BAKI|NETT?\s*VALUE|AMOUNT\s*DUE|BALANCE|VISA|MASTER\s?CARD|AMEX|UNIONPAY|MYDEBIT|DEBIT\s*CARD|CREDIT\s*CARD|TNG|TOUCH\s*['’]?\s*N\s*GO|E-?WALLET|GRAB\s?PAY|SHOPEE\s?PAY|DUITNOW|QR\s*PAY|APPROVAL\s*CODE|APPR\s*CODE|TENDERED)\b/i;
/* A restatement of the bill, not a charge on it. "NET VALUE (EXCLD TAX)" and
   "TOTAL BEFORE TAX" both name TAX while describing money that is already
   accounted for; adding either double-counts the whole receipt. */
const SPLIT_NOT_A_CHARGE_RX = /\b(NETT?\s*VALUE|EXCL(UD(ING|E|ED))?|BEFORE\s*TAX|SUBJECT\s*TO|INCLUS(IVE)?|INCLUDE[DS]?)\b/i;
/* Column headers on a tabulated guest check. They carry no money of their own
   but do echo the words we key on, so name them explicitly. */
const SPLIT_HEADER_RX = /^\s*(DESCRIPTION|ITEM|QTY|QUANTITY|PRICE|AMOUNT|U\/?PRICE|UNIT)\b[\s\S]*$/i;
// A bare barcode / PLU / SKU: a long digit run that opens a line.
const SPLIT_BARCODE_RX = /^\s*\d{5,}\s*/;
/* A trailing token that is column furniture rather than part of a dish name:
   a bare number (unit price, quantity) or a one-or-two-letter uppercase flag
   (the "D" and "SR" columns on a guest check). Stripped from the right until
   a real word is reached, which is safer than one big tail regex — "Coke
   1.5L" and "Satay Ayam 5Pcs" keep their trailing tokens because those carry
   letters. */
const SPLIT_NAME_NUMERIC_TOKEN_RX = /^(?:(?:RM|MYR)?[-(]?\d{1,4}(?:[.,]\d{1,3})?\)?|[xX*@|:;.-]+)$/;
const SPLIT_NAME_FLAG_TOKEN_RX = /^[A-Z]{1,2}$/;
// A dd/mm/yyyy-style run anywhere on the line. Without this "01.07.2026"
// reads as a RM 1.07 item — the most common false positive there is.
const SPLIT_DATEISH_RX = /\b\d{1,2}\s*[/.-]\s*\d{1,2}\s*[/.-]\s*\d{2,4}\b/;
// Money as receipts actually print it, with the leading minus / bracket that
// marks a rounding credit. Global: callers reset lastIndex before use.
const SPLIT_MONEY_RX = /(-|\()?\s*(?:RM|MYR)?\s*(\d{1,3}(?:[,\s]\d{3})*|\d+)[.,]\s?(\d{2})(?!\d)/gi;

function splitMoneyOnLine(line) {
  const out = [];
  SPLIT_MONEY_RX.lastIndex = 0;
  let m;
  while ((m = SPLIT_MONEY_RX.exec(line))) {
    const whole = m[2].replace(/[^\d]/g, "");
    let value = Number(`${whole}.${m[3]}`);
    if (!Number.isFinite(value)) continue;
    if (m[1]) value = -value; // "-0.02" and "(0.02)" are both a credit
    out.push({ value, start: m.index, end: m.index + m[0].length });
  }
  return out;
}

// "2 x Nasi Lemak ......" → "Nasi Lemak". Leading quantity markers and the
// dot leaders that reach the price column carry no meaning once the price is
// already captured; a name with fewer than two letters is OCR debris.
function splitItemName(raw) {
  let s = String(raw == null ? "" : raw).replace(/[.•·]{2,}/g, " ").replace(/\s+/g, " ").trim();
  // A leading barcode / PLU. Supermarkets print it in its own column, and it
  // is the first thing a shopper's eye skips — "0885954430039 LOTUSS CEN" is
  // not a name anyone can tick.
  s = s.replace(SPLIT_BARCODE_RX, "").trim();
  s = s.replace(/^\d{1,3}\s*[xX*@]?\s+/, "").trim();
  // Column furniture left over on a tabulated guest check, right to left:
  // "Naan Cheese + Garlic D 8.10 1" → "Naan Cheese + Garlic".
  //
  // A short uppercase token is only furniture when it sits BEHIND a numeric
  // column we just removed. Standing alone it is almost always name: a
  // supermarket truncates "GG PROMO VEG" to "GG PROMO V" and "BROKOLI CHINA"
  // to "BROKOLI CH", and stripping those loses the only word that told the
  // shopper what they bought.
  const parts = s.split(" ").filter(Boolean);
  let numericStripped = false;
  while (parts.length > 1) {
    const last = parts[parts.length - 1];
    if (SPLIT_NAME_NUMERIC_TOKEN_RX.test(last)) { parts.pop(); numericStripped = true; continue; }
    if (numericStripped && SPLIT_NAME_FLAG_TOKEN_RX.test(last)) { parts.pop(); continue; }
    break;
  }
  s = parts.join(" ");
  s = s.replace(/[-:,;|]+$/, "").trim();
  if ((s.match(/[A-Za-z]/g) || []).length < 2) return "";
  return splitText(s, SPLIT_ITEM_NAME_MAX);
}

/* Quantity on a tabulated line: "5.80*2 11.60" and "D 0.30 3 0.90" both say
   "n units". Returns n only when it is a small whole number AND the arithmetic
   agrees with the line total — a coincidence like "Satay Ayam 5Pcs … 11.90"
   must never be read as five units. Pure. */
function splitLineQuantity(line, total) {
  const t = Number(total);
  if (!(t > 0)) return 1;
  const str = String(line == null ? "" : line);
  const money = splitMoneyOnLine(str);
  // A leading count ("2 TEH TARIK 7.00") states the quantity outright. Trust
  // it when the total divides into whole sen — no unit price needed.
  const lead = /^\s*(\d{1,2})\s*[xX*@]?\s+\D/.exec(str);
  if (lead) {
    const n = Number(lead[1]);
    const cents = Math.round(t * 100);
    if (n >= 2 && n <= SPLIT_QTY_EXPAND_MAX && cents % n === 0) return n;
  }
  // Every whole number 2..SPLIT_QTY_EXPAND_MAX on the line is a candidate.
  const cands = (String(line).match(/\b\d{1,2}\b/g) || [])
    .map(Number)
    .filter((n) => n >= 2 && n <= SPLIT_QTY_EXPAND_MAX);
  for (const n of cands) {
    // Confirm against a unit price actually printed on the same line.
    for (const m of money) {
      if (m.value > 0 && Math.abs(splitRound2(m.value * n) - t) < 0.005) return n;
    }
  }
  return 1;
}

/* ---------- physical-row reconstruction from OCR word boxes ----------

   Tesseract hands the parser a flat text blob whose newlines follow ITS
   reading order, not the receipt's two-column layout. A dish printed on the
   left and its price printed on the right of the SAME physical row routinely
   arrive as two separate lines — and then the parser sees a name with no
   price and a price with no name, and drops both.

   The word boxes carry the geometry the blob throws away. Rebuilding rows
   from them costs nothing (no engine change, no network) and is the single
   biggest win available on the existing OCR output.

   PURE: an array of {text, x0, y0, x1, y1} (or Tesseract's {text, bbox}) in,
   an array of row strings out. No DOM, no state, no engine. */

// Two words belong to the same physical row when their vertical CENTRES sit
// within this fraction of a median word height. Receipts are photographed at
// an angle and thermal print wobbles, so exact y-equality never groups a real
// row; 0.6 of a line's height is wide enough for that jitter and still
// narrower than the gap to the next line.
const SPLIT_ROW_TOL_RATIO = 0.6;
// A lone tax/flag letter printed to the RIGHT of the price column ("12.00 T",
// "3.50 SR"). Dropping it keeps the row in the "name … price" shape the item
// parser expects; it carries no money and no name.
const SPLIT_ROW_FLAG_RX = /^[A-Za-z*#]{1,2}$/;

function splitNormalizeWordBoxes(words) {
  const list = Array.isArray(words) ? words : [];
  const out = [];
  for (const w of list) {
    if (!w || typeof w !== "object") continue;
    const box = w.bbox && typeof w.bbox === "object" ? w.bbox : w;
    const x0 = Number(box.x0), y0 = Number(box.y0);
    const x1 = Number(box.x1), y1 = Number(box.y1);
    if (![x0, y0, x1, y1].every((n) => Number.isFinite(n))) continue;
    const text = String(w.text == null ? "" : w.text).replace(/\s+/g, " ").trim();
    if (!text) continue;
    out.push({
      text,
      x0: Math.min(x0, x1), x1: Math.max(x0, x1),
      y0: Math.min(y0, y1), y1: Math.max(y0, y1),
    });
  }
  return out;
}

// One row's words (already left-to-right) → "name … price". The price is the
// RIGHTMOST money token on the row; anything the scanner picked up to the
// right of it is a flag, not part of the name.
function splitRowText(rowWords) {
  const texts = rowWords.map((w) => w.text);
  let priceIdx = -1;
  for (let i = texts.length - 1; i >= 0; i--) {
    SPLIT_MONEY_RX.lastIndex = 0;
    if (SPLIT_MONEY_RX.test(texts[i])) { priceIdx = i; break; }
  }
  SPLIT_MONEY_RX.lastIndex = 0;
  if (priceIdx < 0 || priceIdx === texts.length - 1) return texts.join(" ").trim();
  const head = texts.slice(0, priceIdx);
  const tail = texts.slice(priceIdx + 1).filter((t) => !SPLIT_ROW_FLAG_RX.test(t));
  return head.concat(tail, texts[priceIdx]).join(" ").trim();
}

function splitReconstructRows(words, withBoxes) {
  const list = splitNormalizeWordBoxes(words);
  if (!list.length) return [];
  const heights = list.map((w) => w.y1 - w.y0).filter((h) => h > 0).sort((a, b) => a - b);
  const median = heights.length ? heights[Math.floor(heights.length / 2)] : 0;
  const tol = (median > 0 ? median : 10) * SPLIT_ROW_TOL_RATIO;
  const centre = (w) => (w.y0 + w.y1) / 2;
  const sorted = list.slice().sort((a, b) => centre(a) - centre(b) || a.x0 - b.x0);
  const rows = [];
  let cur = null;
  for (const w of sorted) {
    const c = centre(w);
    // Compare against the row's running mean, not its first word: a row that
    // drifts downward across the page (a tilted photo) still holds together.
    if (cur && Math.abs(c - cur.centre) <= tol) {
      cur.words.push(w);
      cur.sum += c;
      cur.centre = cur.sum / cur.words.length;
    } else {
      cur = { words: [w], sum: c, centre: c };
      rows.push(cur);
    }
  }
  return rows
    .map((r) => {
      const ws = r.words.slice().sort((a, b) => a.x0 - b.x0 || a.y0 - b.y0);
      const text = splitRowText(ws);
      if (!text) return null;
      const box = {
        x0: Math.min(...ws.map((w) => w.x0)), y0: Math.min(...ws.map((w) => w.y0)),
        x1: Math.max(...ws.map((w) => w.x1)), y1: Math.max(...ws.map((w) => w.y1)),
      };
      return withBoxes ? { text, box } : text;
    })
    .filter(Boolean);
}

// The same rows with where each sits on the image, so the scan sheet can
// point at the line a total, shop or date was read from.
function splitReconstructRowBoxes(words) {
  return splitReconstructRows(words, true);
}

// Convenience for the OCR pipeline: rows as one text blob, ready to hand to
// splitParseReceiptItems / parseReceiptText exactly like Tesseract's own text.
function splitReconstructText(words) {
  return splitReconstructRows(words).join("\n");
}

/* Returns { items:[{name, price}], charges, chargeLines, dropped:[line],
   dropReasons:[{line, why}], itemSum, statedTotal, reconciled }.
   `dropped` exists so the behaviour is inspectable (and testable) rather than
   a black box — nothing in the UI depends on it. */
function splitParseReceiptItems(rawText) {
  // Same OCR glitch fix the receipt parser uses: a letter O in front of a
  // decimal is a zero, every time.
  const text = String(rawText == null ? "" : rawText).replace(/[oO](?=[.,]\d{2})/g, "0");
  const lines = text.split(/\r?\n/).map((l) => l.replace(/\s+/g, " ").trim()).filter(Boolean);
  const items = [];
  const dropped = [];
  const dropReasons = [];
  const drop = (line, why) => { dropped.push(line); dropReasons.push({ line, why }); };
  let charges = 0;
  let chargeLines = 0;
  let sst = 0;
  let service = 0;
  // Biggest figure on a line naming the grand total, used to reconcile below.
  let statedTotal = 0;
  // A name line waiting for the price line beneath it (supermarket layout).
  let pendingName = null;
  let afterTotal = false;
  // The last item row, so a unit-price line under it can confirm or split it.
  let lastGroup = null;
  // Rows whose unit price disagrees with their line price by more than one
  // digit; the printed subtotal settles them below.
  const disputes = [];
  let statedSub = 0;

  for (const line of lines) {
    if (SPLIT_HEADER_RX.test(line) && !splitMoneyOnLine(line).length) {
      pendingName = null; drop(line, "column header"); continue;
    }
    const money = splitMoneyOnLine(line);

    if (SPLIT_SUMMARY_RX.test(line)) {
      // Remember the grand total so charges can be sanity-checked against it.
      if (/\bSUB[-\s]?TOTAL\b/i.test(line) && money.length) statedSub = money[money.length - 1].value;
      if (/\bTOTAL\b/i.test(line) && !/\bSUB[-\s]?TOTAL\b/i.test(line)) {
        for (const m of money) if (m.value > statedTotal) statedTotal = m.value;
        if (money.length) afterTotal = true;
      }
      pendingName = null; drop(line, "summary line"); continue;
    }

    if (SPLIT_CHARGE_RX.test(line) && !SPLIT_NOT_A_CHARGE_RX.test(line)) {
      // The charge itself is the LAST figure on the line — "SST 8% 3.64"
      // leads with a rate, not an amount.
      if (money.length) {
        const fig = money[money.length - 1].value;
        charges = splitRound2(charges + fig);
        chargeLines += 1;
        // 1.108.0: which kind of charge, so each person can see the SST and
        // the service charge inside their share. Only printed lines count.
        const part = splitChargeKind(line);
        if (part === "sst") sst = splitRound2(sst + fig);
        else if (part === "service") service = splitRound2(service + fig);
      } else {
        drop(line, "charge keyword, no amount");
      }
      pendingName = null; continue;
    }

    // "(26.90/ea)" under an item: its unit price, read a second time. It
    // confirms (or repairs) the line above and splits a "2 ×" row into two.
    const unitLine = SPLIT_UNIT_LINE_RX.exec(line);
    if (unitLine) {
      if (lastGroup) splitApplyUnit(items, lastGroup, Number(unitLine[1].replace(",", ".")), drop, disputes);
      pendingName = null; continue;
    }

    // A unit price ("(18.90/ 37.80") is not a date, whatever 18.90/37 looks like.
    if (SPLIT_DATEISH_RX.test(line.replace(/\(\s*\d{1,5}[.,]\d{2}\s*\/?/g, " "))) { pendingName = null; drop(line, "looks like a date"); continue; }

    // Below the grand total is how it was paid and what came back, never
    // something that was eaten: a priced line there is not an item.
    if (afterTotal && money.length) { pendingName = null; drop(line, "after the total"); continue; }

    if (!money.length) {
      // No price here. On a two-line supermarket receipt this is the item's
      // name, and its price is on the next line — hold it rather than bin it.
      const asName = splitItemName(line);
      if (asName) {
        // Only the line immediately above a price can be its name. Anything
        // displaced here (a shop name, a ticket number) is reported rather
        // than silently swallowed — a panel that hides what it discarded is
        // no better than no panel.
        if (pendingName) drop(pendingName.line, "text with no price on the line below");
        pendingName = { name: asName, line };
      } else drop(line, "no amount and no usable name");
      continue;
    }

    const price = money[money.length - 1];
    if (!(price.value > 0) || price.value > SPLIT_ITEM_PRICE_MAX) {
      if (pendingName) { drop(pendingName.line, "text with no price on the line below"); pendingName = null; }
      drop(line, price.value > 0 ? "amount above the item ceiling" : "not a positive amount");
      continue;
    }

    // The unit price and the till's menu code ("LS02") aren't part of the
    // dish's name: "2 LS02 NYONYA ASAM LAKSA (18.90/" is Nyonya Asam Laksa.
    let name = splitItemName(line.slice(0, price.start)
      .replace(/\(\s*\d{1,5}[.,]\d{2}\s*\/?\s*(?:ea\)?)?/gi, " ")
      .replace(/^(\s*\d{1,2}\s*[xX*@]?\s+)?[A-Z]{1,3}\d{2,4}\s+(?=\S)/i, "$1"));
    // Nothing name-like on the price line (it is a barcode + figures row):
    // take the name held from the line above. This is the whole fix for the
    // supermarket layout, where every item spans two lines and BOTH halves
    // used to be discarded.
    if (!name && pendingName) name = pendingName.name;
    pendingName = null;
    if (!name) { drop(line, "price with no name"); continue; }
    if (items.length >= SPLIT_ITEMS_MAX) { drop(line, "over the item limit"); continue; }

    // Quantity: "Ais Kosong D 0.30 3 0.90" is three drinks, and three people
    // may each want to claim one. Only expand when the arithmetic confirms it
    // and the count is small — nobody wants 24 rows for a tray of eggs.
    const qty = splitLineQuantity(line, price.value);
    const startAt = items.length;
    if (qty > 1 && items.length + qty <= SPLIT_ITEMS_MAX) {
      const each = splitApportion(Math.round(price.value * 100), new Array(qty).fill(1));
      for (const cents of each) items.push({ name, price: splitRound2(cents / 100) });
    } else {
      items.push({ name, price: splitRound2(price.value) });
    }
    const lead = /^\s*(\d{1,2})\s*[xX*@]?\s+\D/.exec(line);
    lastGroup = { start: startAt, count: items.length - startAt, name, price: splitRound2(price.value), qty: lead ? Math.max(1, Number(lead[1])) : 1, line };
    const inlineUnit = SPLIT_UNIT_RX.exec(line.slice(0, price.start));
    if (inlineUnit) splitApplyUnit(items, lastGroup, Number(inlineUnit[1].replace(",", ".")), drop, disputes);
  }
  if (pendingName) drop(pendingName.line, "text with no price on the line below");

  // Unit prices against line prices, settled by the subtotal: when using the
  // unit prices makes the items add up to the printed subtotal and the line
  // prices don't, the line prices were misread (26.23 for 26.90).
  if (disputes.length && statedSub > 0) {
    const now = splitRound2(items.reduce((s2, i) => s2 + i.price, 0));
    const fixed = splitRound2(now + disputes.reduce((s2, d) => s2 + (d.alt - d.group.price), 0));
    if (Math.abs(now - statedSub) >= 0.005 && Math.abs(fixed - statedSub) < 0.005) {
      for (const d of disputes.slice().reverse()) {
        drop(d.group.line, `price read as ${d.group.price.toFixed(2)}; the unit price and the subtotal make it ${d.alt.toFixed(2)}`);
        splitApplyUnit(items, d.group, d.unit, null, null, { force: true });
      }
    }
  }

  /* Reconcile. When the items already add up to the printed total, the
     "charges" found are a restatement of money that is inside those prices,
     not money on top of them — the NZ Curry House bill prints its line totals
     tax-inclusive, so adding its RM 5.10 tax line doubled nothing less than
     the whole receipt. Trust the arithmetic over the keywords. */
  const itemSum = splitRound2(items.reduce((s, i) => s + i.price, 0));
  let chargesOut = splitRound2(charges);
  let reconciled = false;
  if (statedTotal > 0 && chargesOut > 0) {
    const withCharges = Math.abs(splitRound2(itemSum + chargesOut) - statedTotal);
    const without = Math.abs(itemSum - statedTotal);
    if (without <= 0.05 && without < withCharges) { chargesOut = 0; chargeLines = 0; reconciled = true; }
  }
  // The SST and service figures are slices of the charges bucket, never more.
  if (reconciled || !(chargesOut > 0) || splitRound2(sst + service) > chargesOut + 0.005) { sst = 0; service = 0; }
  return { items, charges: chargesOut, chargeLines, dropped, dropReasons, itemSum, statedTotal, reconciled, sst: splitRound2(sst), service: splitRound2(service) };
}

/* A charge line's kind: "sst" (SST / GST / service tax / cukai — Malaysia's
   Service Tax is the S in SST), "service" (service charge, SVC, S/C, caj
   perkhidmatan) or "" (rounding and anything else). */
function splitChargeKind(line) {
  const t = String(line || "");
  if (/\b(SST|GST|SERVICE\s*TAX|TAX|CUKAI)\b/i.test(t)) return "sst";
  if (/\b(SERVICE(\s*CHARGE)?|SVC|SRV|S\/C|CAJ\s*PERKHIDMATAN)\b/i.test(t)) return "service";
  return "";
}

// Like splitApportion, but every leftover sen goes to the organiser (index 0),
// the same rule as recurring splits (rsShares). Used only for the SST /
// service breakdown, so the existing charge maths stay exactly as they were.
function splitApportionOrganiser(cents, weights) {
  const list = Array.isArray(weights) ? weights : [];
  const n = list.length;
  const out = new Array(n).fill(0);
  const target = Math.round(Number(cents) || 0);
  if (!n || !target) return out;
  if (target < 0) return splitApportionOrganiser(-target, list).map((v) => -v);
  const clean = list.map((w) => (Number(w) > 0 ? Number(w) : 0));
  const total = clean.reduce((s, w) => s + w, 0);
  if (!(total > 0)) return splitApportionOrganiser(target, clean.map(() => 1));
  let used = 0;
  for (let i = 0; i < n; i++) { out[i] = Math.floor((target * clean[i]) / total); used += out[i]; }
  out[0] += target - used;
  return out;
}

/* A row's unit price, read a second time ("(18.90/ea)"). With the row's
   leading count it says what the row costs and how many plates it is:
   - qty × unit agrees with the price: split a "2 ×" row into two plates, so
     two people can each tick one laksa;
   - they differ by one misread digit (37.89 for 2 × 18.90): the two readings
     agree on 37.80, so that is the row;
   - anything else: the row is left as read. */
function splitApplyUnit(items, group, unit, drop, disputes, opts) {
  const force = !!(opts && opts.force);
  if (!group || (group.applied && !force) || !(unit > 0)) return;
  const qty = Math.max(1, Math.min(SPLIT_QTY_EXPAND_MAX, group.qty || 1));
  const product = splitRound2(unit * qty);
  let price = group.price;
  if (Math.abs(product - price) >= 0.005) {
    const near = typeof receiptDigitsNear === "function" ? receiptDigitsNear(product, price) : false;
    if (!near && !force) {
      if (disputes) disputes.push({ group, unit, alt: product });
      return;
    }
    if (drop) drop(group.line, `price read as ${price.toFixed(2)}, ${qty} × ${unit.toFixed(2)} on the receipt makes it ${product.toFixed(2)}`);
    price = product;
  }
  const n = qty > 1 && items.length - group.count + qty <= SPLIT_ITEMS_MAX ? qty : 1;
  const each = splitApportion(Math.round(price * 100), new Array(n).fill(1));
  items.splice(group.start, group.count, ...each.map((c) => ({ name: group.name, price: splitRound2(c / 100) })));
  group.count = n;
  group.price = price;
  group.applied = true;
}

/* ---------- itemized split: the maths ----------

   Everything below works in SEN as integers. Ringgit floats cannot represent
   a third of RM 10, and "the shares add up to the bill" is the one promise
   this feature cannot break — so the division happens where it is exact and
   only the final answer comes back as ringgit. */

// Largest-remainder apportionment: hand out floor(share) to everyone, then
// give the leftover sen to the largest fractional remainders. Ties break by
// position, which makes the result deterministic — the same bill always
// splits the same way, and a test can hand-compute every sen.
function splitApportion(cents, weights) {
  const list = Array.isArray(weights) ? weights : [];
  const n = list.length;
  const out = new Array(n).fill(0);
  if (!n) return out;
  const target = Math.round(Number(cents) || 0);
  if (!target) return out;
  // A negative bucket (a rounding credit that outweighs the tax) splits by
  // exactly the same rule, just mirrored.
  if (target < 0) return splitApportion(-target, list).map((v) => -v);
  const clean = list.map((w) => (Number(w) > 0 ? Number(w) : 0));
  const total = clean.reduce((s, w) => s + w, 0);
  // Nothing to weigh by (a zero-priced item, or proportional charges on a
  // bill with no priced items yet) — an even split still lands every sen.
  if (!(total > 0)) return splitApportion(target, clean.map(() => 1));
  const fracs = [];
  let used = 0;
  for (let i = 0; i < n; i++) {
    const exact = (target * clean[i]) / total;
    const base = Math.floor(exact);
    out[i] = base;
    used += base;
    fracs.push({ i, frac: exact - base });
  }
  let left = target - used;
  fracs.sort((a, b) => b.frac - a.frac || a.i - b.i);
  for (let k = 0; k < fracs.length && left > 0; k++) { out[fracs[k].i] += 1; left -= 1; }
  return out;
}

// "shared by two" reads faster as ½ than as "1/2 of". Beyond a sixth nobody
// is picturing the fraction anyway, so it falls back to plain text.
const SPLIT_FRACTION_GLYPHS = { 2: "½", 3: "⅓", 4: "¼", 5: "⅕", 6: "⅙" };
function splitShareGlyph(n) {
  const k = Number(n) || 0;
  if (k <= 1) return "";
  return SPLIT_FRACTION_GLYPHS[k] || `1/${k}`;
}

/* The whole itemized calculation as a PURE function over plain data, so every
   sen in the tests is hand-computable.

   input: { people: [{key, name}]  — the payer ("You") FIRST; they are the
                                     tie-break for a spare sen and the fallback
                                     owner of anything nobody ticked,
           items: [{name, price, who:[key]}],
           charges: number,
           chargesMode: "equal" | "proportional" }

   Returns per-person items/charges/total in ringgit plus the breakdown note.
   Σ(amount) === itemsTotal + charges, exactly, by construction. */
function splitComputeItems(input) {
  const o = input && typeof input === "object" ? input : {};
  const people = (Array.isArray(o.people) ? o.people : []).map((p, i) => ({
    key: p && p.key != null ? String(p.key) : String(i),
    name: (p && p.name) || "",
  }));
  const index = new Map();
  people.forEach((p, i) => { if (!index.has(p.key)) index.set(p.key, i); });

  const itemCents = people.map(() => 0);
  const noteLines = people.map(() => []);
  let itemsCents = 0;

  for (const raw of Array.isArray(o.items) ? o.items : []) {
    const cents = Math.round(splitRound2(raw && raw.price) * 100);
    if (!cents) continue;
    let who = (Array.isArray(raw.who) ? raw.who : []).map(String).filter((k) => index.has(k));
    // Nobody ticked: it lands on the payer. Leaving it unassigned would break
    // "the shares add up to the bill", which is the invariant everything else
    // here exists to protect.
    if (!who.length && people.length) who = [people[0].key];
    if (!who.length) continue;
    // De-duplicated, and kept in people order so the spare sen always goes to
    // the same person for the same bill.
    const seats = people.map((p, i) => i).filter((i) => who.includes(people[i].key));
    if (!seats.length) continue;
    const shares = splitApportion(cents, seats.map(() => 1));
    const glyph = splitShareGlyph(seats.length);
    seats.forEach((i, j) => {
      itemCents[i] += shares[j];
      const label = splitText(raw && raw.name, SPLIT_ITEM_NAME_MAX) || "Item";
      noteLines[i].push(`${glyph ? `${glyph} ` : ""}${label} ${(shares[j] / 100).toFixed(2)}`);
    });
    itemsCents += cents;
  }

  const chargeCents = Math.round(splitRound2(o.charges) * 100);
  const proportional = o.chargesMode === "proportional";
  // Equal: everyone at the table paid for the same service. Proportional: the
  // person who ordered the lobster pays the service charge on the lobster.
  const weights = proportional ? itemCents.slice() : people.map(() => 1);
  let chargeShares = splitApportion(chargeCents, weights);
  // 1.108.0: the receipt printed its SST and service charge. Each is spread
  // on its own (leftover sen to the organiser), what's left of the charges
  // (rounding) the same way, so every share says what it includes.
  // Σ amount is still exactly items + charges.
  const sstCents = Math.round(splitRound2(o.sst) * 100);
  const svcCents = Math.round(splitRound2(o.service) * 100);
  let sstShares = null, svcShares = null;
  if (chargeCents > 0 && (sstCents > 0 || svcCents > 0) && sstCents >= 0 && svcCents >= 0 && sstCents + svcCents <= chargeCents && people.length) {
    sstShares = splitApportionOrganiser(sstCents, weights);
    svcShares = splitApportionOrganiser(svcCents, weights);
    const rest = splitApportionOrganiser(chargeCents - sstCents - svcCents, weights);
    chargeShares = people.map((_, i) => sstShares[i] + svcShares[i] + rest[i]);
  }

  const rows = people.map((p, i) => {
    const parts = noteLines[i].slice();
    if (sstShares) {
      if (sstShares[i]) parts.push(`SST ${(sstShares[i] / 100).toFixed(2)}`);
      if (svcShares[i]) parts.push(`service ${(svcShares[i] / 100).toFixed(2)}`);
      const other = chargeShares[i] - sstShares[i] - svcShares[i];
      if (other) parts.push(`charges ${(other / 100).toFixed(2)}`);
    } else if (chargeShares[i]) parts.push(`charges ${(chargeShares[i] / 100).toFixed(2)}`);
    const row = {
      key: p.key,
      name: p.name,
      you: i === 0,
      items: splitRound2(itemCents[i] / 100),
      charges: splitRound2(chargeShares[i] / 100),
      amount: splitRound2((itemCents[i] + chargeShares[i]) / 100),
      note: splitText(parts.join(" · "), SPLIT_NOTE_MAX),
    };
    if (sstShares) { row.sst = splitRound2(sstShares[i] / 100); row.service = splitRound2(svcShares[i] / 100); }
    return row;
  });

  return {
    people: rows,
    itemsTotal: splitRound2(itemsCents / 100),
    charges: splitRound2(chargeCents / 100),
    total: splitRound2((itemsCents + chargeCents) / 100),
  };
}

/* ---------- compose dialog ---------- */

// Transient composer state. Never persisted: it is a half-typed form, and
// syncing it across devices would be worse than losing it.
let splitCompose = null;
// Held across a scan round-trip (the composer closes while the camera /
// file picker is up), never persisted.
let splitComposeStash = null;

function splitComposeDialogEl() { return document.getElementById("split-compose-dialog"); }
function splitShareDialogEl() { return document.getElementById("split-share-dialog"); }
function splitIngestDialogEl() { return document.getElementById("split-ingest-dialog"); }
function splitPayToDialogEl() { return document.getElementById("split-payto-dialog"); }
function splitPaidDialogEl() { return document.getElementById("split-paid-dialog"); }

// Translate a block split.js just built, leaving every name, title and item
// the user typed alone (they are data, not interface).
function splitKeepWords() {
  const keep = new Set();
  const seen = new Set();
  // Plain data only: the composer can hold a photo Blob or a DOM node, and
  // walking those (or a cycle) ran away and took the page down.
  const walk = (v, depth) => {
    if (typeof v === "string") { const t = v.replace(/\s+/g, " ").trim(); if (t && t.length < 200) keep.add(t); return; }
    if (!v || typeof v !== "object" || depth > 6 || seen.has(v)) return;
    const plain = Array.isArray(v) || Object.getPrototypeOf(v) === Object.prototype;
    if (!plain) return;
    seen.add(v);
    (Array.isArray(v) ? v : Object.values(v)).forEach((x) => walk(x, depth + 1));
  };
  walk(state && state.split, 0);
  walk(typeof splitCompose !== "undefined" ? splitCompose : null, 0);
  return keep;
}
function splitTr(el) {
  if (!el || !window.I18N || I18N.lang === "en") return;
  I18N.translate(el, splitKeepWords());
}

function splitShowDialog(dlg) {
  if (!dlg) return;
  if (typeof dlg.showModal === "function") { if (!dlg.open) dlg.showModal(); }
  else dlg.setAttribute("open", "");
}

function splitCloseDialog(dlg) {
  if (!dlg) return;
  if (typeof dlg.close === "function") { if (dlg.open) dlg.close(); }
  else dlg.removeAttribute("open");
}

// Row keys for the composer only. Item assignments point at people by key, so
// adding or removing a row can never silently re-target someone else's food
// the way a plain array index would.
let splitKeySeq = 0;
// A person's id travels inside every link, so new ones are 8 characters
// instead of a 36-character UUID (56^8 ≈ 10^14 — plenty on one device). Only
// unique on this device is required: it matches a receipt to its request.
function splitShortId() {
  const abc = "abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  const bytes = new Uint8Array(8);
  crypto.getRandomValues(bytes);
  let out = "";
  for (const b of bytes) out += abc[b % abc.length];
  return out;
}

function splitNewKey(prefix) { splitKeySeq += 1; return `${prefix}${splitKeySeq}`; }
function splitNewPerson() { return { key: splitNewKey("p"), name: "", amount: 0 }; }
// "You" is implicit and always first: the payer assigns their own food too,
// and that chip never becomes a request.
const SPLIT_YOU_KEY = "you";
function splitComposeKeys() {
  const c = splitCompose;
  return [SPLIT_YOU_KEY].concat(c ? c.people.map((p) => p.key) : []);
}

function splitOpenCompose(opts) {
  const o = opts || {};
  const formWallet = o.fromForm
    ? (document.querySelector("#form-daily select[data-wallet-picker]")?.value || "")
    : "";
  splitCompose = {
    mode: o.mode === "loan" ? "loan" : o.mode === "request" ? "request" : "split",
    // "equal" is the whole of Phase 1 and stays the default; "item" is the
    // Phase 2.5 tick-who-ate-what flow.
    method: o.method === "item" ? "item" : "equal",
    expenseId: o.expenseId || "",
    walletId: typeof o.walletId === "string" ? o.walletId : formWallet,
    title: splitText(o.title, SPLIT_TITLE_MAX),
    date: splitIsDate(o.date) ? o.date : todayISO(),
    total: Number(o.total) > 0 ? splitRound2(o.total) : 0,
    note: "",
    dueDate: "",
    people: [splitNewPerson()],
    items: [],
    charges: 0,
    chargesMode: "equal",
    // A bill you paid is spending — all of it. Unless the split came from an
    // expense already logged, saving adds the WHOLE bill to your spending;
    // what the others owe comes back later as income, when they pay.
    logPaid: true,
    category: splitText(o.category, 40),
    // Opened from the Home add form: that form's amount becomes this bill,
    // so it is cleared on save rather than logged a second time.
    fromForm: !!o.fromForm,
    // A split is two steps: the bill, then who owes. Requests and loans are one.
    step: 1,
  };
  splitRenderCompose();
  splitShowDialog(splitComposeDialogEl());
  const first = document.querySelector("#split-compose-body input:not([type=hidden])");
  if (first) setTimeout(() => first.focus(), 30);
}

function splitComposeShare() {
  const c = splitCompose;
  if (!c) return { others: 0, yours: 0 };
  const others = splitRound2(c.people.reduce((s, p) => s + (Number(p.amount) || 0), 0));
  return { others, yours: splitRound2((Number(c.total) || 0) - others) };
}

function splitSetMode(mode) {
  if (!splitCompose) return;
  splitComposeSync();
  const c = splitCompose;
  const from = c.mode;
  if (from === mode) return;
  // A request/loan is one person by definition. The split's crowd and bill
  // total are parked rather than dropped, so Split → Request → Split comes
  // back exactly as it was (it used to keep one person, and RM 150 came back
  // as that person's RM 60).
  if (from === "split") c.splitKeep = { people: c.people.map((p) => ({ ...p })), total: c.total, items: c.items };
  c.mode = mode;
  if (mode === "split" && c.splitKeep) {
    c.people = c.splitKeep.people;
    c.total = c.splitKeep.total;
    c.items = c.splitKeep.items || c.items;
    c.splitKeep = null;
  } else if (mode !== "split" && c.people.length > 1) {
    c.people = [c.people[0]];
  }
  splitRenderCompose();
}

// Reads whatever is currently typed back into splitCompose so a re-render
// (add person, split equally, mode switch) never eats the user's input.
function splitComposeSync() {
  const c = splitCompose;
  const body = document.getElementById("split-compose-body");
  if (!c || !body) return;
  const val = (sel) => {
    const el = body.querySelector(sel);
    return el ? el.value : "";
  };
  // Lent mode has no "What for" box; reading a missing field as "" wiped the
  // title on Request → Lent → Request. Only fields on screen write back.
  if (body.querySelector("[name=title]")) c.title = splitText(val("[name=title]"), SPLIT_TITLE_MAX);
  if (body.querySelector("[name=note]")) c.note = splitText(val("[name=note]"), SPLIT_NOTE_MAX);
  const date = val("[name=date]");
  if (splitIsDate(date)) c.date = date;
  const due = val("[name=dueDate]");
  c.dueDate = splitIsDate(due) ? due : "";
  const logEl = body.querySelector("[name=logExpense]");
  if (logEl) c.logExpense = logEl.checked;
  const paidEl = body.querySelector("[name=logPaid]");
  if (paidEl) c.logPaid = paidEl.checked;
  if (body.querySelector("[name=category]")) c.category = splitText(val("[name=category]"), 40);
  if (body.querySelector("[name=me]")) c.me = splitText(val("[name=me]"), SPLIT_NAME_MAX);
  if (body.querySelector("[name=duitnow]")) c.duitnow = splitText(val("[name=duitnow]"), SPLIT_PAY_VALUE_MAX);
  // By item the total is DERIVED (items + charges) and the box on screen is
  // read-only, so it must never write back: a bill total prefilled from an
  // expense has to survive a look at the by-item tab and come back intact.
  if (!(c.mode === "split" && c.method === "item") && body.querySelector("[name=total]")) {
    const total = Number(val("[name=total]"));
    if (Number.isFinite(total)) c.total = splitRound2(total);
  }
  if (c.mode === "split") {
    const rows = [...body.querySelectorAll("[data-split-person]")];
    if (rows.length) {
      c.people = rows.map((row, i) => {
        const prev = c.people[i] || {};
        const amountEl = row.querySelector("[data-person-amount]");
        return {
          key: row.dataset.pkey || prev.key || splitNewKey("p"),
          name: splitText(row.querySelector("[data-person-name]")?.value, SPLIT_NAME_MAX),
          // By item there is no amount to type — it is computed from the
          // ticks, and the last computed value is what stays in the row.
          amount: amountEl
            ? splitRound2(Number(amountEl.value) || 0)
            : splitRound2(Number(prev.amount) || 0),
        };
      });
    }
    if (c.method === "item") splitComposeSyncItems(body);
  } else {
    const amount = Number(val("[name=amount]"));
    const name = splitText(val("[name=person]"), SPLIT_NAME_MAX);
    c.people = [{ name, amount: Number.isFinite(amount) ? splitRound2(amount) : 0 }];
    if (Number.isFinite(amount)) c.total = splitRound2(amount);
  }
}

// Items and the charges bucket, read back the same way the people rows are:
// whatever is on screen wins, and the tick-lists follow their row by key so a
// re-render never re-targets someone's food.
function splitComposeSyncItems(body) {
  const c = splitCompose;
  if (!c || !body) return;
  const rows = [...body.querySelectorAll("[data-split-item]")];
  if (rows.length) {
    const keys = splitComposeKeys();
    c.items = rows.map((row) => {
      const key = row.dataset.key || splitNewKey("i");
      const prev = c.items.find((it) => it.key === key);
      return {
        key,
        name: splitText(row.querySelector("[data-item-name]")?.value, SPLIT_ITEM_NAME_MAX),
        price: splitRound2(Number(row.querySelector("[data-item-price]")?.value) || 0),
        who: (prev && Array.isArray(prev.who) ? prev.who : keys).filter((k) => keys.includes(k)),
      };
    });
  }
  const chargeEl = body.querySelector("[name=charges]");
  if (chargeEl) {
    const ch = Number(chargeEl.value);
    if (Number.isFinite(ch)) c.charges = splitRound2(ch);
  }
}

// The composer's data in the shape splitComputeItems() wants: "You" first,
// then every people row (named or not — an unnamed row still eats).
function splitComposeItemsInput() {
  const c = splitCompose;
  if (!c) return { people: [], items: [], charges: 0, chargesMode: "equal" };
  return {
    people: [{ key: SPLIT_YOU_KEY, name: "You" }].concat(c.people.map((p) => ({ key: p.key, name: p.name }))),
    items: c.items,
    charges: c.charges,
    chargesMode: c.chargesMode,
    // The printed SST / service figures, only while the charges box still
    // holds what the scan read (an edited box has no breakdown to show).
    ...(c.chargeScan > 0 && Math.abs(Number(c.charges) - c.chargeScan) < 0.005 ? { sst: c.chargeSst || 0, service: c.chargeService || 0 } : {}),
  };
}

// Names are optional while you are still typing, so the chips and the totals
// need something to say in the meantime.
function splitPersonLabel(name, i) {
  return splitText(name, SPLIT_NAME_MAX) || tr("Person {n}", { n: i + 1 });
}

// "I paid the bill": only when the split isn't already tied to a logged
// expense. Off is for a bill someone else's card paid, or one already logged.
function splitPaidBlockHtml(c) {
  if (c.expenseId) {
    return `<p class="hint split-paid-linked">Linked to the spending you already logged. It stays at the full amount you paid.</p>`;
  }
  return `
      <label class="field toggle-field">
        <input type="checkbox" name="logPaid" ${c.logPaid !== false ? "checked" : ""} />
        <span>I paid the whole bill — add it to my spending</span>
      </label>
      <label class="field split-paid-cat"${c.logPaid === false ? " hidden" : ""}>
        <span>Category</span>
        <input type="text" name="category" list="category-options" value="${escapeHtml(c.category || "")}" placeholder="Food" />
      </label>`;
}

/* An equal split stays equal by itself: a changed total or one more person
   re-divides the bill among everyone plus you, until a share is typed by
   hand (then the shares are the user's). "Split equally" turns it back on.
   It used to be a one-off button, so a bill saved with names and no tap
   failed with "Every person needs an amount above zero". */
function splitAutoEqualApply() {
  const c = splitCompose;
  if (!c || c.mode !== "split" || c.method === "item" || c.autoEqual === false) return;
  const total = Number(c.total) || 0;
  const n = c.people.length;
  const each = total > 0 && n ? splitRound2(total / (n + 1)) : 0;
  for (const p of c.people) p.amount = each;
  document.querySelectorAll("#split-compose-body [data-person-amount]").forEach((el) => {
    el.value = each ? each.toFixed(2) : "";
  });
}

function splitRenderCompose() {
  const c = splitCompose;
  const body = document.getElementById("split-compose-body");
  if (!c || !body) return;
  splitAutoEqualApply();

  document.querySelectorAll("#split-compose-dialog .split-mode-pills .pill").forEach((btn) => {
    const on = btn.dataset.splitMode === c.mode;
    btn.classList.toggle("active", on);
    btn.setAttribute("aria-checked", on ? "true" : "false");
  });

  const cur = typeof currentCurrency === "function" ? currentCurrency() : "MYR";
  const listAttr = splitState().names.length ? ` list="split-name-options"` : "";

  if (c.mode === "split" && c.method === "item") {
    body.innerHTML = splitComposeItemBodyHtml(cur, listAttr);
    splitTr(body);
  } else if (c.mode === "split") {
    const peopleRows = c.people.map((p, i) => `
      <div class="split-person-row" data-split-person data-index="${i}" data-pkey="${escapeHtml(p.key || "")}">
        <input type="text" data-person-name value="${escapeHtml(p.name)}" aria-label="${tr("Person {n} name", { n: i + 1 })}" placeholder="Name"${listAttr} />
        <input type="number" data-person-amount step="0.01" min="0" max="100000000" inputmode="decimal" value="${p.amount ? p.amount.toFixed(2) : ""}" aria-label="${tr("Person {n} amount", { n: i + 1 })}" placeholder="0.00" />
        <button type="button" class="ghost icon-btn" data-action="split-person-remove" data-index="${i}" aria-label="Remove person">✕</button>
      </div>`).join("");
    body.innerHTML = `
      ${splitNameDatalist()}
      <div class="split-step" data-split-step="1"${c.step === 2 ? " hidden" : ""}>
        ${splitStepDotsHtml(1)}
        <div class="button-row split-scan-row">
          <button type="button" class="ghost" data-action="split-scan">Scan receipt to prefill</button>
        </div>
        ${splitMethodPillsHtml(c.method)}
        <label class="field">
          <span>What for</span>
          <input type="text" name="title" value="${escapeHtml(c.title)}" placeholder="e.g. Dinner at Naz Kitchen" />
        </label>
        <label class="field">
          <span>${tr("Bill total ({cur})", { cur: escapeHtml(cur) })}</span>
          <input type="number" name="total" step="0.01" min="0" max="100000000" inputmode="decimal" value="${c.total ? c.total.toFixed(2) : ""}" />
        </label>
        <label class="field">
          <span>Date</span>
          <input type="date" name="date" value="${escapeHtml(c.date)}" />
        </label>
        ${splitPaidBlockHtml(c)}
        <div class="form-actions">
          <button type="button" class="ghost" data-action="split-compose-cancel">Cancel</button>
          <button type="button" class="primary" data-action="split-next">Next: who owes</button>
        </div>
      </div>
      <div class="split-step" data-split-step="2"${c.step === 2 ? "" : " hidden"}>
        ${splitStepDotsHtml(2)}
        ${splitRecapHtml(c, Number(c.total) || 0)}
        <span class="split-people-label">People</span>
        <div class="split-people">${peopleRows}</div>
        <div class="button-row split-people-actions">
          <button type="button" class="ghost" data-action="split-person-add">+ Add person</button>
          <button type="button" class="ghost" data-action="split-equally">Split equally</button>
        </div>
        <p class="hint split-share-hint" id="split-compose-hint">${splitComposeHintHtml()}</p>
        <div class="form-actions">
          <button type="button" class="ghost" data-action="split-back">Back</button>
          <button type="button" class="primary" data-action="split-compose-save">${escapeHtml(splitComposeCtaLabel())}</button>
        </div>
      </div>`;
    splitTr(body);
  } else if (c.mode === "request") {
    const p = c.people[0] || { name: "", amount: 0 };
    body.innerHTML = `
      ${splitNameDatalist()}
      <label class="field">
        <span>Who</span>
        <input type="text" name="person" value="${escapeHtml(p.name)}" placeholder="Name"${listAttr} />
      </label>
      <label class="field">
        <span>What for</span>
        <input type="text" name="title" value="${escapeHtml(c.title)}" placeholder="Concert ticket" />
      </label>
      <div class="grid-2">
        <label class="field">
          <span>${tr("Amount ({cur})", { cur: escapeHtml(cur) })}</span>
          <input type="number" name="amount" step="0.01" min="0" max="100000000" inputmode="decimal" value="${p.amount ? Number(p.amount).toFixed(2) : ""}" placeholder="0.00" />
        </label>
        <label class="field">
          <span>Date</span>
          <input type="date" name="date" value="${escapeHtml(c.date)}" />
        </label>
      </div>
      <p class="hint split-share-hint" id="split-compose-hint">${splitComposeHintHtml()}</p>
      <div class="form-actions">
        <button type="button" class="ghost" data-action="split-compose-cancel">Cancel</button>
        <button type="button" class="primary" data-action="split-compose-save">${escapeHtml(splitComposeCtaLabel())}</button>
      </div>`;
    splitTr(body);
  } else {
    const p = c.people[0] || { name: "", amount: 0 };
    body.innerHTML = `
      ${splitNameDatalist()}
      <label class="field">
        <span>Who</span>
        <input type="text" name="person" value="${escapeHtml(p.name)}" placeholder="Name"${listAttr} />
      </label>
      <div class="grid-2">
        <label class="field">
          <span>${tr("Amount ({cur})", { cur: escapeHtml(cur) })}</span>
          <input type="number" name="amount" step="0.01" min="0" max="100000000" inputmode="decimal" value="${p.amount ? Number(p.amount).toFixed(2) : ""}" placeholder="0.00" />
        </label>
        <label class="field">
          <span>Date lent</span>
          <input type="date" name="date" value="${escapeHtml(c.date)}" />
        </label>
      </div>
      <label class="field">
        <span>Due date (optional — reminds you, not them)</span>
        <input type="date" name="dueDate" value="${escapeHtml(c.dueDate)}" />
      </label>
      <label class="field">
        <span>Note (optional)</span>
        <input type="text" name="note" value="${escapeHtml(c.note)}" placeholder="Until gaji day" />
      </label>
      ${c.mode === "loan" ? `<label class="field toggle-field">
        <input type="checkbox" name="logExpense" ${c.logExpense !== false ? "checked" : ""} />
        <span>Log as an expense — the money left me today</span>
      </label>` : ""}
      <p class="hint split-share-hint" id="split-compose-hint">${splitComposeHintHtml()}</p>
      <div class="form-actions">
        <button type="button" class="ghost" data-action="split-compose-cancel">Cancel</button>
        <button type="button" class="primary" data-action="split-compose-save">${escapeHtml(splitComposeCtaLabel())}</button>
      </div>`;
    splitTr(body);
  }
  // Asked once, on the first bill: who's asking and where to pay. Every link
  // after that carries both, so a friend never has to ask "pay to where?".
  // A split asks on its people step; a request or loan at the top.
  const me = splitMeBlockHtml(c);
  if (me) {
    const recap = body.querySelector('[data-split-step="2"] .split-recap');
    if (recap) recap.insertAdjacentHTML("afterend", me);
    else body.insertAdjacentHTML("afterbegin", me);
    splitTr(body);
  }
}

// Two dots over each step of a split, like the tax details.
function splitStepDotsHtml(n) {
  return `<ol class="tax-wiz-dots split-step-dots" aria-hidden="true"><li class="${n === 1 ? "is-on" : "is-done"}"></li><li class="${n === 2 ? "is-on" : ""}"></li></ol>`;
}
// Step 2 opens with what step 1 said, and a way back to change it.
function splitRecapHtml(c, total) {
  const title = splitText(c.title, SPLIT_TITLE_MAX) || tr("This bill");
  const money = total > 0 ? ` · ${escapeHtml(fmtMoney(total))}` : "";
  return `<p class="split-recap"><span translate="no">${escapeHtml(title)}</span>${money} <button type="button" class="tax-quiet" data-action="split-back">Change</button></p>`;
}
function splitGoStep(n) {
  const c = splitCompose;
  if (!c) return;
  splitComposeSync();
  if (n === 2 && c.mode === "split" && c.method !== "item" && !(Number(c.total) > 0)) {
    const t = document.querySelector("#split-compose-body [name=total]");
    if (t) { t.focus(); t.reportValidity?.(); }
    return;
  }
  c.step = n;
  splitRenderCompose();
  const dlg = splitComposeDialogEl();
  if (dlg) dlg.scrollTop = 0;
  const first = document.querySelector(`#split-compose-body [data-split-step="${n}"] input:not([type=hidden]):not([readonly])`);
  if (first) setTimeout(() => first.focus({ preventScroll: true }), 30);
}

function splitMeBlockHtml(c) {
  const s = splitState();
  if (splitText(s.me, SPLIT_NAME_MAX)) return "";
  // Once: the composer that first showed it keeps it until it closes.
  if (s.meAsked && !c.meShown) return "";
  if (!c.meShown) { c.meShown = true; s.meAsked = true; if (typeof save === "function") save(); }
  return `<div class="split-me-once">
      <p class="hint">Once only: your name and where to pay you go on every link you send.</p>
      <label class="field">
        <span>Your name</span>
        <input type="text" name="me" value="${escapeHtml(c.me || "")}" maxlength="${SPLIT_NAME_MAX}" placeholder="e.g. Aydil" autocomplete="given-name" />
      </label>
      <label class="field">
        <span>DuitNow (optional)</span>
        <input type="text" name="duitnow" value="${escapeHtml(c.duitnow || "")}" maxlength="${SPLIT_PAY_VALUE_MAX}" inputmode="tel" />
        <span class="hint">Phone number or ID. Change it later under How to pay me.</span>
      </label>
    </div>`;
}

// Keeps what the once-only block collected. A DuitNow number typed there
// switches transfer details on: typing it is the opt-in.
function splitSaveMeOnce(c) {
  if (!c) return;
  const s = splitState();
  const me = splitText(c.me, SPLIT_NAME_MAX);
  if (!me || splitText(s.me, SPLIT_NAME_MAX)) return;
  s.me = me;
  const duit = splitText(c.duitnow, SPLIT_PAY_VALUE_MAX);
  if (duit && !coerceSplitPayRows(s.payTo).some((r) => r.value === duit)) {
    s.payTo = coerceSplitPayRows([{ label: "DuitNow", value: duit }, ...coerceSplitPayRows(s.payTo)]);
    s.payToEnabled = true;
  }
  if (typeof save === "function") save();
}

/* ---------- by-item composer UI ---------- */

// Equally (everything Phase 1 does) vs By item (tick who ate what). Rendered
// inside the body rather than the dialog shell so it re-renders with the rest
// of the form; the delegated click handler wires it.
function splitMethodPillsHtml(method) {
  const on = method === "item" ? "item" : "equal";
  const pill = (value, label) => `<button type="button" class="pill${on === value ? " active" : ""}" data-action="split-method" data-split-method="${value}" role="radio" aria-checked="${on === value ? "true" : "false"}">${label}</button>`;
  return `<div class="type-pills split-method-pills" role="radiogroup" aria-label="How to split this bill">
        ${pill("equal", "By person")}${pill("item", "By item")}
      </div>`;
}

// "includes SST RM 1.20 · service RM 2.00" under a share, only from printed lines.
function splitIncludesText(p) {
  const sst = Number(p && p.sst) || 0, svc = Number(p && p.service) || 0;
  if (sst > 0 && svc > 0) return tr("includes SST {a} · service {b}", { a: fmtMoney(sst), b: fmtMoney(svc) });
  if (sst > 0) return tr("includes SST {a}", { a: fmtMoney(sst) });
  if (svc > 0) return tr("includes service {a}", { a: fmtMoney(svc) });
  return "";
}
function splitItemTotalsHtml(calc) {
  const rows = calc.people.map((p, i) => {
    const inc = splitIncludesText(p);
    return `
        <div class="split-total-row">
          <span class="split-total-name">${escapeHtml(p.you ? "You" : splitPersonLabel(p.name, i))}${inc ? `<span class="split-total-inc">${escapeHtml(inc)}</span>` : ""}</span>
          <span class="split-total-amount">${fmtMoney(p.amount)}</span>
        </div>`;
  }).join("");
  return `${rows}
        <div class="split-total-row is-sum">
          <span class="split-total-name">Bill total</span>
          <span class="split-total-amount">${fmtMoney(calc.total)}</span>
        </div>`;
}

/* "What did it read?" — the scan, shown its working.

   Every failure in this feature used to be invisible from both ends: the user
   saw rows that were wrong or missing, and nobody could say which step lost
   them. The parser already recorded every discarded line and why; this just
   puts it on screen. Collapsed by default — it is a diagnostic, not part of
   the flow — and it never leaves the device: `scanReport` lives on the draft
   and is not part of any payload. */
function splitScanReportHtml(report) {
  const r = report;
  if (!r) return "";
  const money = (v) => `RM ${Number(v || 0).toFixed(2)}`;
  const mismatch = r.statedTotal > 0 && Math.abs(splitRound2(r.itemSum + r.charges) - r.statedTotal) > 0.05;
  const lines = [
    tr("Items read: {n} — {a}", { n: r.itemCount, a: money(r.itemSum) }),
    r.charges ? tr("Charges added: {a}", { a: money(r.charges) }) : tr("Charges added: none"),
    r.statedTotal > 0 ? tr("Total printed on the receipt: {a}", { a: money(r.statedTotal) }) : tr("No total found on the receipt"),
  ];
  if (r.reconciled) {
    lines.push(`The items already add up to the printed total, so no tax or service charge was added on top.`);
  }
  const warn = mismatch
    ? `<p class="hint warn">These don't add up to the printed total — a line was probably missed or misread. Check the rows before you send this.</p>`
    : "";
  const droppedRows = r.dropped.length
    ? r.dropped.map((d) => {
        const line = d && d.line, why = d && d.why;
        return `<li><span class="scan-report-line">${escapeHtml(line)}</span>${why ? `<span class="scan-report-why">${escapeHtml(why)}</span>` : ""}</li>`;
      }).join("")
    : `<li><span class="scan-report-line">Nothing was skipped.</span></li>`;
  return `
    <details class="scan-report">
      <summary>What did it read?</summary>
      <div class="scan-report-body">
        ${lines.map((l) => `<p class="hint">${escapeHtml(l)}</p>`).join("")}
        ${warn}
        <span class="split-people-label">Lines it skipped</span>
        <ul class="scan-report-dropped">${droppedRows}</ul>
        <span class="split-people-label">Raw text from the scan</span>
        <pre class="scan-report-raw">${escapeHtml(r.raw)}</pre>
      </div>
    </details>`;
}

function splitComposeItemBodyHtml(cur, listAttr) {
  const c = splitCompose;
  const calc = splitComputeItems(splitComposeItemsInput());
  const chips = [{ key: SPLIT_YOU_KEY, label: "You" }]
    .concat(c.people.map((p, i) => ({ key: p.key, label: splitPersonLabel(p.name, i + 1) })));

  const peopleRows = c.people.map((p, i) => `
        <div class="split-person-row" data-split-person data-index="${i}" data-pkey="${escapeHtml(p.key || "")}">
          <input type="text" data-person-name value="${escapeHtml(p.name)}" aria-label="${tr("Person {n} name", { n: i + 1 })}" placeholder="Name"${listAttr} />
          <button type="button" class="ghost icon-btn" data-action="split-person-remove" data-index="${i}" aria-label="Remove person">✕</button>
        </div>`).join("");

  const itemRows = c.items.map((it) => {
    const who = Array.isArray(it.who) ? it.who : [];
    const label = it.name || tr("this item");
    return `
        <div class="split-item" data-split-item data-key="${escapeHtml(it.key)}">
          <div class="split-item-row">
            <input type="text" data-item-name value="${escapeHtml(it.name)}" placeholder="Item" />
            <input type="number" data-item-price step="0.01" min="0" max="100000000" inputmode="decimal" value="${it.price ? Number(it.price).toFixed(2) : ""}" placeholder="0.00" />
            <button type="button" class="ghost icon-btn" data-action="split-item-remove" data-key="${escapeHtml(it.key)}" aria-label="${escapeHtml(tr("Remove {name}", { name: label }))}">✕</button>
          </div>
          <div class="split-item-eaters" role="group" aria-label="${escapeHtml(tr("Who shared {name}", { name: label }))}">
            ${chips.map((ch) => {
              const on = who.includes(ch.key);
              return `<button type="button" class="chip split-eater${on ? " active" : ""}" data-action="split-item-who" data-key="${escapeHtml(it.key)}" data-who="${escapeHtml(ch.key)}" aria-pressed="${on ? "true" : "false"}">${escapeHtml(ch.label)}</button>`;
            }).join("")}
          </div>
        </div>`;
  }).join("");

  const chargeChip = (value, label) => `<button type="button" class="chip${c.chargesMode === value ? " active" : ""}" data-action="split-charge-mode" data-charge-mode="${value}" aria-pressed="${c.chargesMode === value ? "true" : "false"}">${label}</button>`;

  return `
      ${splitNameDatalist()}
      <div class="split-step" data-split-step="1"${c.step === 2 ? " hidden" : ""}>
        ${splitStepDotsHtml(1)}
        <div class="button-row split-scan-row">
          <button type="button" class="ghost" data-action="split-scan">Scan receipt to prefill</button>
        </div>
        ${splitMethodPillsHtml(c.method)}
        <label class="field">
          <span>What for</span>
          <input type="text" name="title" value="${escapeHtml(c.title)}" placeholder="e.g. Dinner at Naz Kitchen" />
        </label>
        <label class="field">
          <span>Date</span>
          <input type="date" name="date" value="${escapeHtml(c.date)}" />
        </label>
        ${splitPaidBlockHtml(c)}
        <div class="form-actions">
          <button type="button" class="ghost" data-action="split-compose-cancel">Cancel</button>
          <button type="button" class="primary" data-action="split-next">Next: items and people</button>
        </div>
      </div>
      <div class="split-step" data-split-step="2"${c.step === 2 ? "" : " hidden"}>
      ${splitStepDotsHtml(2)}
      ${splitRecapHtml(c, 0)}
      <span class="split-people-label">People</span>
      <div class="split-people">${peopleRows}</div>
      <div class="button-row split-people-actions">
        <button type="button" class="ghost" data-action="split-person-add">+ Add person</button>
      </div>
      <span class="split-people-label">Items</span>
      <div class="split-items">${itemRows}</div>
      ${c.items.length ? "" : `<p class="hint">Scan the receipt above, or add the items by hand. Everything stays editable — the scan only fills the rows in.</p>`}
      ${splitScanReportHtml(c.scanReport)}
      ${splitTidyOfferHtml(c)}
      <div class="button-row split-people-actions">
        <button type="button" class="ghost" data-action="split-item-add">+ Add item</button>
      </div>
      <span class="split-people-label">Service charge, tax &amp; rounding</span>
      <div class="split-charges">
        <label class="field">
          <span>${tr("Charges ({cur})", { cur: escapeHtml(cur) })}</span>
          <input type="number" name="charges" step="0.01" inputmode="decimal" value="${c.charges ? Number(c.charges).toFixed(2) : ""}" placeholder="0.00" />
        </label>
        <div class="split-charge-modes" role="group" aria-label="How to split the charges">
          ${chargeChip("equal", "Split equally")}${chargeChip("proportional", "In proportion to items")}
        </div>
      </div>
      <div class="split-totals" id="split-item-totals">${splitItemTotalsHtml(calc)}</div>
      <label class="field">
        <span>${tr("Bill total ({cur})", { cur: escapeHtml(cur) })}</span>
        <input type="number" name="total" step="0.01" readonly value="${calc.total ? calc.total.toFixed(2) : ""}" aria-describedby="split-total-note" />
        <span class="hint split-total-note" id="split-total-note">Items plus charges — it adds itself up.</span>
      </label>
      <p class="hint split-share-hint" id="split-compose-hint">${splitComposeHintHtml()}</p>
      ${splitPickAvailable() && c.items.length ? `<div class="split-pick-offer">
        <button type="button" class="primary" data-action="split-pick-start">Let everyone tick their own</button>
        <p class="hint">${tr("One link for the group chat. Each person ticks what they had; their share comes back to you, and you send the requests when everyone's in.")}</p>
      </div>` : ""}
      <div class="form-actions">
        <button type="button" class="ghost" data-action="split-back">Back</button>
        <button type="button" class="${splitPickAvailable() && c.items.length ? "ghost" : "primary"}" data-action="split-compose-save">${escapeHtml(splitComposeCtaLabel())}</button>
      </div>
      </div>`;
}

function splitComposeCtaLabel() {
  const c = splitCompose;
  if (!c) return tr("Save");
  if (c.mode === "loan") return tr("Record loan");
  if (c.mode === "request") return tr("Create request");
  if (c.method === "item") {
    const owing = splitComputeItems(splitComposeItemsInput()).people.slice(1).filter((p) => p.amount > 0).length;
    return owing ? trn(owing, "Create {n} request", "Create {n} requests") : tr("Create requests");
  }
  const n = c.people.filter((p) => p.name || p.amount > 0).length || c.people.length;
  return trn(n, "Create {n} request", "Create {n} requests");
}

function splitComposeHintHtml() {
  const c = splitCompose;
  if (!c) return "";
  if (c.mode === "loan") {
    return tr("This records the loan and reminds <strong>you</strong> near the due date. Sending them a request link is optional — the record works either way.");
  }
  if (c.mode === "request") {
    return tr("Creates a request you can send as a link or QR. Nothing is charged and no money moves — Duitful just records the IOU.");
  }
  if (c.method === "item") {
    const calc = splitComputeItems(splitComposeItemsInput());
    if (!(calc.total > 0)) {
      return tr("Add the items and their prices, then tick who shared each one. Anything nobody ticks stays on you.");
    }
    const yourShare = calc.people[0] ? calc.people[0].amount : 0;
    const requested = splitRound2(calc.total - yourShare);
    return `${splitPaidHint(c, calc.total, requested, yourShare)} ${tr(c.chargesMode === "proportional" ? "Charges are split in proportion to what each person ate." : "Charges are split equally.")}`;
  }
  const { others, yours } = splitComposeShare();
  if (!(Number(c.total) > 0)) {
    return tr("Enter the bill total, then add who owes you. Your own share is whatever is left over.");
  }
  if (yours < -0.005) {
    return tr("The shares add up to <strong>{a}</strong> — that is {b} more than the bill total.", { a: fmtMoney(others), b: fmtMoney(-yours) });
  }
  return splitPaidHint(c, Number(c.total) || 0, others, yours);
}

// Says what happens to the money, in the order it happens: you paid all of
// it, the others owe their part, and it comes back as income when they pay.
function splitPaidHint(c, total, owed, yours) {
  const paid = c.expenseId || c.logPaid !== false
    ? tr(c.expenseId ? "You paid <strong>{a}</strong> — your logged spending stays at that." : "You paid <strong>{a}</strong> — all of it goes into your spending.", { a: fmtMoney(total) })
    : tr("Nothing is added to your spending.");
  return `${paid} ${tr("{a} becomes requests; when they pay, it comes back as income. Your own share: {b}.", { a: fmtMoney(owed), b: fmtMoney(yours) })}`;
}

function splitUpdateComposeHint() {
  const el = document.getElementById("split-compose-hint");
  if (el) el.innerHTML = splitComposeHintHtml();
  splitTr(el);
  splitUpdateItemTotals();
  const cta = document.querySelector("#split-compose-dialog [data-action='split-compose-save']");
  if (cta) cta.textContent = splitComposeCtaLabel();
}

// Per-person totals and the running bill total, patched in place on every
// keystroke. A full re-render here would steal focus mid-price.
function splitUpdateItemTotals() {
  const c = splitCompose;
  const box = document.getElementById("split-item-totals");
  if (!c || !box || c.mode !== "split" || c.method !== "item") return;
  const calc = splitComputeItems(splitComposeItemsInput());
  box.innerHTML = splitItemTotalsHtml(calc);
  splitTr(box);
  // The bill total shown here is derived, never typed: items + charges. It is
  // not written back into the composer — see splitComposeSync().
  const totalInput = document.querySelector("#split-compose-body [name=total]");
  if (totalInput) totalInput.value = calc.total ? calc.total.toFixed(2) : "";
}

function splitEqually() {
  const c = splitCompose;
  if (!c) return;
  splitComposeSync();
  const total = Number(c.total) || 0;
  const n = c.people.length;
  if (!(total > 0) || n === 0) { splitRenderCompose(); return; }
  // Divided among the people PLUS you — "split equally" on a RM 94 dinner
  // with three friends is RM 23.50 each, not RM 31.33.
  c.autoEqual = true;
  const each = splitRound2(total / (n + 1));
  for (const p of c.people) p.amount = each;
  splitRenderCompose();
}

/* An itemized split reaches the SAME out record as an equal one — the only
   difference is where the per-person amounts came from and that each person
   carries their own breakdown note. The items and the ticks are compose-time
   only: nothing about who ate the tomyam is persisted, because the note is
   the durable record and a settled bill has no use for the seating plan. */
function splitComposeSaveItems() {
  const c = splitCompose;
  const calc = splitComputeItems(splitComposeItemsInput());
  // calc.people[0] is You — your own share never becomes a request.
  const owing = calc.people.slice(1).filter((p) => p.amount > 0);
  if (!owing.length) {
    toast(tr("Nobody owes anything yet — add items and tick who shared them."));
    return;
  }
  if (owing.some((p) => !splitText(p.name, SPLIT_NAME_MAX))) {
    toast(tr("Add a name for everyone you're requesting from."));
    return;
  }
  const record = coerceSplitOut({
    id: uid(),
    kind: "split",
    title: c.title || "Split bill",
    date: c.date,
    note: c.note,
    // Items + charges, computed — never whatever was last in the total box.
    total: calc.total,
    dueDate: c.dueDate,
    expenseId: c.expenseId,
    people: owing.map((p) => ({
      id: uid(),
      name: splitText(p.name, SPLIT_NAME_MAX),
      amount: p.amount,
      status: "open",
      repayments: [],
      note: p.note,
    })),
  });
  splitOutList().push(record);
  splitLogPaidBill(c, record);
  for (const p of record.people) splitRememberName(p.name);
  if (c.photo) splitRelayPendingPhoto.set(record.id, c.photo);
  save();
  if (typeof renderAll === "function") renderAll();
  splitCloseDialog(splitComposeDialogEl());
  splitCompose = null;
  toast(splitSavedToast(record, c));
  splitOpenShare(record.id, 0);
}

function splitSavedToast(record, c) {
  const n = trn(record.people.length, "{n} request created", "{n} requests created");
  return record.kind === "split" && record.expenseId && !c.expenseId
    ? tr("{a} added to your spending · {n}", { a: fmtMoney(record.total), n })
    : n;
}

// The bill you paid, logged at its full amount and linked to the split.
// Never your share: the others' part is a receivable, settled as income.
function splitLogPaidBill(c, record) {
  if (c.expenseId || c.logPaid === false || !(record.total > 0)) return null;
  const expense = {
    id: uid(),
    createdAt: Date.now(),
    kind: "expense",
    date: record.date,
    amount: record.total,
    category: splitText(c.category, 40) || "Food",
    note: record.title,
  };
  if (c.walletId && typeof walletById === "function" && walletById(c.walletId)) expense.walletId = c.walletId;
  state.dailyExpenses.push(expense);
  record.expenseId = expense.id;
  // A scanned bill keeps its photo for tax, like any other scanned spend.
  if (c.photo && typeof taxKeepScanReceipt === "function") taxKeepScanReceipt(expense, c.photo);
  // Opened from the Home form: its amount is this bill now, so it must not
  // be submitted again as a second expense.
  if (c.fromForm) {
    const form = document.getElementById("form-daily");
    if (form) ["amount", "note"].forEach((n) => { const el = form.querySelector(`input[name='${n}']`); if (el) el.value = ""; });
  }
  return expense;
}

function splitComposeSave() {
  const c = splitCompose;
  if (!c) return;
  splitComposeSync();
  splitSaveMeOnce(c);
  if (c.mode === "split" && c.method === "item") { splitComposeSaveItems(); return; }
  const people = c.people
    .map((p) => ({ name: splitText(p.name, SPLIT_NAME_MAX), amount: splitRound2(p.amount) }))
    .filter((p) => p.amount > 0 || p.name);
  if (!people.length || people.some((p) => !p.name)) {
    toast(tr("Add a name for everyone you're requesting from."));
    return;
  }
  if (people.some((p) => !(p.amount > 0))) {
    toast(tr("Every person needs an amount above zero."));
    return;
  }
  const othersTotal = splitRound2(people.reduce((s, p) => s + p.amount, 0));
  const title = c.title || (c.mode === "loan" ? "Money lent" : "Request");
  const record = coerceSplitOut({
    id: uid(),
    kind: c.mode === "loan" ? "loan" : "split",
    title,
    date: c.date,
    note: c.note,
    // For a loan / single request the "bill total" IS the amount; for a split
    // it is whatever the user typed, and the expense it came from is only
    // ever LINKED — never rewritten.
    total: c.mode === "split" ? Math.max(Number(c.total) || 0, othersTotal) : othersTotal,
    dueDate: c.dueDate,
    expenseId: c.expenseId,
    people: people.map((p) => ({ id: splitShortId(), name: p.name, amount: p.amount, status: "open", repayments: [] })),
  });
  splitOutList().push(record);
  if (c.mode === "split") splitLogPaidBill(c, record);
  for (const p of record.people) splitRememberName(p.name);
  if (c.photo) splitRelayPendingPhoto.set(record.id, c.photo);
  // Lending is money genuinely leaving you today — without this the monthly
  // balance never dips and the eventual repayment books as phantom income.
  // Opt-out kept for people lending from savings rather than the budget.
  let lentExpense = null;
  if (record.kind === "loan" && c.logExpense !== false) {
    const p = record.people[0];
    lentExpense = {
      id: uid(),
      createdAt: Date.now(),
      kind: "expense",
      date: record.date,
      amount: Number(p.amount) || 0,
      category: "Money lent",
      note: `Lent ${p.name}${record.title && record.title !== "Money lent" ? " · " + record.title : ""}`,
    };
    state.dailyExpenses.push(lentExpense);
    record.expenseId = lentExpense.id;
  }
  save();
  if (typeof renderAll === "function") renderAll();
  splitCloseDialog(splitComposeDialogEl());
  splitCompose = null;
  if (record.kind === "loan") {
    toast(lentExpense
      ? tr("Loan recorded: {name} · {a} — logged as an expense", { name: record.people[0].name, a: fmtMoney(record.people[0].amount) })
      : tr("Loan recorded: {name} · {a}", { name: record.people[0].name, a: fmtMoney(record.people[0].amount) }));
    return;
  }
  toast(splitSavedToast(record, c));
  splitOpenShare(record.id, 0);
}

/* ---------- scan-to-prefill (reuses the receipt OCR pipeline) ---------- */

// Splitting itself is free. This entry point is the ONE place the Pro gate
// applies, and only because it consumes the existing monthly OCR quota —
// exactly the same cost as scanning a receipt from the Home tab.
function splitStartScan() {
  if (typeof canOcr === "function" && !canOcr()) {
    if (typeof gate === "function") gate("ocr");
    return;
  }
  if (typeof startReceiptScan !== "function") return;
  // The composer stays open under the scan. Closing it first meant a
  // cancelled camera, a closed result or a failed read left nothing behind:
  // the draft sat stashed with no way back to it. The stash stays as a
  // backstop in case something closes the composer meanwhile.
  splitComposeSync();
  splitComposeStash = splitCompose;
  window.scanApplyTarget = "split";
  startReceiptScan();
}

// Receipt dates come in a dozen shapes; only the unambiguous ones are used.
// A wrong date is worse than no date, so anything ambiguous is skipped and
// the composer keeps the date the user already had.
function splitDateFromReceipt(text) {
  const raw = String(text || "");
  const iso = raw.match(/\b(20\d{2})[-/](\d{1,2})[-/](\d{1,2})\b/);
  if (iso) {
    const d = `${iso[1]}-${String(iso[2]).padStart(2, "0")}-${String(iso[3]).padStart(2, "0")}`;
    if (splitIsDate(d) && Number(iso[2]) <= 12 && Number(iso[3]) <= 31) return d;
  }
  const dmy = raw.match(/\b(\d{1,2})[-/.](\d{1,2})[-/.](20\d{2})\b/);
  if (dmy && Number(dmy[1]) <= 31 && Number(dmy[2]) <= 12) {
    return `${dmy[3]}-${String(dmy[2]).padStart(2, "0")}-${String(dmy[1]).padStart(2, "0")}`;
  }
  return "";
}

// Called by script.js's scan-apply handler when the scan was started from
// the composer. Total, merchant → title, date. People and shares stay manual:
// line-item OCR is unreliable and equal-split + edit covers the real case.
function splitApplyScan(parsed) {
  const p = parsed || {};
  if (!splitCompose && splitComposeStash) splitCompose = splitComposeStash;
  splitComposeStash = null;
  if (!splitCompose) {
    splitOpenCompose({ mode: "split" });
  }
  const c = splitCompose;
  if (!c) return;
  if (Number.isFinite(Number(p.amount)) && Number(p.amount) > 0) c.total = splitRound2(p.amount);
  if (p.vendor) c.title = splitText(p.vendor, SPLIT_TITLE_MAX);
  // The scanned photo rides along to the bill's mailbox when it's shared.
  if (p.photo) c.photo = p.photo;
  if (p.category && !c.category) c.category = splitText(p.category, 40);
  // The date as the user left it on the scan screen; the raw text only when
  // none was passed (older callers).
  const date = splitIsDate(p.date) ? p.date : splitDateFromReceipt(p.raw);
  if (date) c.date = date;
  if (c.mode !== "split") c.mode = "split";
  // Read the lines either way: an equal split that switches to By item (to
  // let everyone tick) gets the receipt's items without a second scan.
  c.scanRaw = String(p.raw == null ? "" : p.raw).slice(0, 8000);
  // By item, the same scan fills the item rows instead of the total. Every
  // line lands editable and nothing is computed until the user has looked at
  // it — an OCR mis-read costs a correction, never a wrong request.
  if (c.method === "item") {
    const read = splitParseReceiptItems(p.raw);
    if (read.items.length) {
      const keys = splitComposeKeys();
      c.items = read.items.map((it) => ({
        key: splitNewKey("i"),
        name: it.name,
        price: it.price,
        // Shared-dishes reality: everyone is ticked until someone says no.
        who: keys.slice(),
      }));
      c.charges = read.charges;
      // Printed SST / service charge: spread in proportion to what each
      // person had, and each share says what it includes.
      c.chargeScan = read.charges;
      c.chargeSst = read.sst || 0;
      c.chargeService = read.service || 0;
      if (c.chargeSst > 0 || c.chargeService > 0) c.chargesMode = "proportional";
      toast(trn(read.items.length, "{n} item read — check them before you split", "{n} items read — check them before you split"));
    } else {
      toast(tr("Couldn't read the item lines — type them in, or split equally instead."));
    }
    // Kept for the "What did it read?" panel. Held on the compose object so
    // it dies with the draft and never reaches a payload — the receipt text
    // is the user's, and nothing about it belongs in a shared link.
    c.scanReport = {
      itemCount: read.items.length,
      itemSum: read.itemSum,
      statedTotal: read.statedTotal,
      charges: read.charges,
      reconciled: !!read.reconciled,
      dropped: read.dropReasons.slice(0, 60),
      raw: String(p.raw == null ? "" : p.raw).slice(0, 4000),
    };
  }
  splitRenderCompose();
  splitShowDialog(splitComposeDialogEl());
}

/* ---------- AI+ tidy for scanned items (task split-items) ----------
   The receipt's lines are read by splitParseReceiptItems exactly as before.
   When they look messy and the person has Duitful AI+, a quiet button offers
   to tidy names and quantities. The answer is only used when every price is
   one the receipt prints and the rows still add up to the items total the
   scan found; otherwise it is thrown away and the rows stay as they were. */
function splitItemsLookMessy(read) {
  if (!read || !Array.isArray(read.items) || !read.items.length || !(read.itemSum > 0)) return false;
  if (read.dropped && read.dropped.length) return true;
  if (read.statedTotal > 0 && Math.abs(splitRound2(read.itemSum + read.charges) - read.statedTotal) > 0.05) return true;
  return read.items.some((it) => {
    const n = String(it.name || "");
    return n.length < 3 || /\d{4,}|[*#]/.test(n) || (/[A-Z]/.test(n) && n === n.toUpperCase());
  });
}

function splitTidyAvailable() {
  return typeof aiCloudAllowed === "function" && aiCloudAllowed() && typeof aiCloudTidySplitItems === "function";
}

function splitTidyOfferHtml(c) {
  if (!c || c.method !== "item" || !c.scanRaw || !c.items.length || !splitTidyAvailable()) return "";
  if (c.aiTidy) return `<p class="hint split-tidy-note"><span class="ai-plus-badge">AI+</span> ${escapeHtml(tr("Item names tidied. Check the rows before you split."))}</p>`;
  let read = null;
  try { read = splitParseReceiptItems(c.scanRaw); } catch { read = null; }
  if (!splitItemsLookMessy(read)) return "";
  return `<div class="button-row split-people-actions"><button type="button" class="ghost" data-action="split-items-tidy"${c.aiTidyBusy ? " disabled" : ""}><span class="ai-plus-badge">AI+</span> ${escapeHtml(tr("Tidy items"))}</button></div>`;
}

// Is this amount printed on the receipt as a standalone figure?
function splitAmountPrinted(amount, raw) {
  const a = Number(amount);
  if (!Number.isFinite(a) || a <= 0) return false;
  const text = String(raw || "").replace(/(\d),(\d{3})(?!\d)/g, "$1$2");
  return new RegExp("(?<![\\d.])" + a.toFixed(2).replace(".", "\\.") + "(?!\\d)").test(text);
}

/* Pure: the AI+ answer -> [{name, price}] rows, or null when anything is off.
   `read` is today's splitParseReceiptItems result for the same text. */
function splitTidyRows(read, res, raw) {
  if (!read || !res || !Array.isArray(res.items) || res.status === "Check") return null;
  const rows = [];
  let cents = 0;
  for (const it of res.items) {
    const name = splitText(it && it.name, SPLIT_ITEM_NAME_MAX);
    const qty = Math.max(1, Math.min(SPLIT_QTY_EXPAND_MAX, Math.round(Number(it && it.qty) || 1)));
    const amt = Number(it && it.amount);
    if (!name || !(amt > 0)) return null;
    let line = 0;
    if (splitAmountPrinted(amt, raw)) line = amt;
    else if (qty > 1 && splitAmountPrinted(splitRound2(amt * qty), raw)) line = splitRound2(amt * qty);
    else return null;
    const lineCents = Math.round(line * 100);
    cents += lineCents;
    const each = qty > 1 ? splitApportion(lineCents, new Array(qty).fill(1)) : [lineCents];
    for (const c of each) rows.push({ name, price: splitRound2(c / 100) });
    if (rows.length > SPLIT_ITEMS_MAX) return null;
  }
  if (!rows.length || cents !== Math.round(read.itemSum * 100)) return null;
  return rows;
}

// Unchanged = the scan's own rows, and every item still shared by everyone.
// Who had what is the person's choice: a tidy would reset it, so any item with
// people unticked counts as changed and the rows are left alone.
function splitItemsUnchanged(c, read) {
  const keys = splitComposeKeys();
  const everyone = (who) => Array.isArray(who) && who.length === keys.length && keys.every((k) => who.includes(k));
  return c.items.length === read.items.length
    && read.items.every((it, i) => c.items[i].name === it.name && Math.abs(Number(c.items[i].price) - it.price) < 0.005 && everyone(c.items[i].who));
}

async function splitTidyItems() {
  const c = splitCompose;
  if (!c || c.aiTidyBusy || !c.scanRaw || !splitTidyAvailable()) return;
  splitComposeSync();
  let read = null;
  try { read = splitParseReceiptItems(c.scanRaw); } catch { read = null; }
  if (!read || !read.items.length) return;
  // Rows the person changed are theirs: leave them alone.
  if (!splitItemsUnchanged(c, read)) { toast(tr("You've changed these rows, so AI+ left them alone.")); return; }
  c.aiTidyBusy = true;
  splitRenderCompose();
  let rows = null;
  try {
    const res = await aiCloudTidySplitItems({ lines: String(c.scanRaw).slice(0, 6000), subtotal: read.itemSum });
    rows = splitTidyRows(read, res, c.scanRaw);
  } catch { rows = null; }
  c.aiTidyBusy = false;
  // The draft may have been closed or edited while the answer was on its way.
  if (splitCompose !== c) return;
  splitComposeSync();
  if (rows && splitItemsUnchanged(c, read)) {
    const keys = splitComposeKeys();
    c.items = rows.map((r) => ({ key: splitNewKey("i"), name: r.name, price: r.price, who: keys.slice() }));
    c.aiTidy = true;
    toast(tr("Items tidied by AI+. Check them before you split."));
  } else if (!rows) {
    toast(tr("AI+ couldn't tidy these, so your items are unchanged."));
  }
  splitRenderCompose();
}

/* ---------- share dialog ---------- */

let splitShare = null; // { mode: "req"|"paid", recordId, index, code, date }

async function splitOpenShare(recordId, index, opts) {
  const rec = splitOutList().find((r) => r.id === recordId);
  if (!rec || !rec.people.length) return;
  const people = rec.people.filter((p) => p.status !== "cancelled");
  if (!people.length) return;
  const i = Math.max(0, Math.min(people.length - 1, Number(index) || 0));
  // askMe: the name is asked only while it isn't saved yet, and the field
  // stays for the rest of this sheet so typing it never moves the buttons.
  // showQr: the QR waits behind "Show QR" (1.82.0).
  splitShare = {
    mode: "req", recordId, index: i, code: "", remind: !!(opts && opts.remind),
    askMe: !splitText(splitState().me, SPLIT_NAME_MAX), showQr: false,
  };
  splitShowDialog(splitShareDialogEl());
  await splitRenderShare();
}

// The receipt direction: an `in` record (money YOU owe) turned into an "I've
// paid" payload for the person who asked. Same dialog, same QR, opposite way
// down the wire.
async function splitOpenPaidShare(recordId, date) {
  const rec = splitInList().find((r) => r.id === recordId);
  if (!rec) return;
  splitShare = {
    mode: "paid",
    recordId,
    index: 0,
    code: "",
    date: splitIsDate(date) ? date : (splitIsDate(rec.settledDate) ? rec.settledDate : todayISO()),
  };
  splitShowDialog(splitShareDialogEl());
  await splitRenderShare();
}

// The QR always carries the LINK, never the bare code: any camera app then
// opens the public page, while Duitful's own scanner pulls the payload out of
// the fragment.
function splitQrHtml(link) {
  try {
    if (typeof qrcode !== "function") return "";
    for (const ec of ["M", "L"]) {
      try {
        const candidate = qrcode(0, ec);
        candidate.addData(link);
        candidate.make();
        return candidate.createSvgTag({ cellSize: 4, margin: 2, scalable: true })
          .replace("<svg ", '<svg class="split-qr-svg" ');
      } catch {}
    }
  } catch {}
  return "";
}

async function splitRenderShare() {
  if (splitShare && splitShare.mode === "paid") return splitRenderPaidShare();
  return splitRenderRequestShare();
}

// "I've paid you" — name, amount, title, date. Never transfer details: a
// receipt is not a request, and nothing about it needs an account number.
async function splitRenderPaidShare() {
  const body = document.getElementById("split-share-body");
  const titleEl = document.getElementById("split-share-title");
  if (!body || !splitShare) return;
  const rec = splitInList().find((r) => r.id === splitShare.recordId);
  if (!rec) return;

  const s = splitState();
  const payload = splitPaidPayload(rec, { date: splitShare.date });
  const code = await splitEncodePayload(payload);
  splitShare.code = code;
  const qrHtml = splitQrHtml(splitShareLink(code));

  if (titleEl) titleEl.textContent = tr("Confirm you paid {name}", { name: rec.from });

  const previewParts = [
    splitText(s.me, SPLIT_NAME_MAX) || tr("your name (not set)"),
    fmtMoney(rec.amount),
    `"${rec.title}"`,
    tr("paid {date}", { date: splitDayLabel(payload.d) }),
    tr("no transfer details"),
  ];

  const nameField = splitText(s.me, SPLIT_NAME_MAX)
    ? ""
    : `<label class="field">
         <span>Your name (so they know who paid)</span>
         <input type="text" id="split-share-me" placeholder="e.g. Aydil" maxlength="${SPLIT_NAME_MAX}" />
       </label>`;

  body.innerHTML = `
    <p class="hint split-share-sub">${escapeHtml([fmtMoney(rec.amount), rec.title, tr("paid {date}", { date: splitDayLabel(payload.d) })].join(" · "))}</p>
    ${qrHtml
      ? `<div class="split-qr-panel">${qrHtml}</div>
         <p class="hint split-qr-note">${tr("{name} scans this — Duitful asks them to confirm before anything is settled.", { name: escapeHtml(rec.from) })}</p>`
      : `<p class="hint">This receipt is too long for a QR code — use the link or the code below.</p>`}
    ${nameField}
    <div class="split-preview">
      <p class="split-preview-label">What leaves your phone</p>
      <p class="split-preview-body">${escapeHtml(previewParts.join(" · "))}</p>
    </div>
    <p class="hint">${tr("Duitful didn't move this money and can't prove it arrived — you paid {name} in your own banking app. This just tells them so.", { name: escapeHtml(rec.from) })}</p>
    <div class="form-actions split-share-actions">
      <button type="button" class="primary" data-action="split-share-link">Send confirmation</button>
      <div class="button-row split-share-secondary">
        <button type="button" class="ghost" data-action="split-copy-code">Copy code</button>
        <button type="button" class="ghost" data-action="split-share-close">Done</button>
      </div>
    </div>`;
  splitTr(body);
}

async function splitRenderRequestShare() {
  const body = document.getElementById("split-share-body");
  const wasMore = body && body.querySelector(".split-share-more");
  if (wasMore && splitShare) splitShare.moreOpen = wasMore.open;
  const titleEl = document.getElementById("split-share-title");
  if (!body || !splitShare) return;
  const rec = splitOutList().find((r) => r.id === splitShare.recordId);
  if (!rec) return;
  const people = rec.people.filter((p) => p.status !== "cancelled");
  const person = people[splitShare.index];
  if (!person) return;

  const s = splitState();
  const payload = splitRequestPayload(rec, person);
  // A reminder is also posted to the bill's mailbox, so the friend sees it
  // the next time they open the link, not only in the chat.
  if (splitShare.remind) splitRelayNoteReminder(rec);
  const code = await splitRequestCode(rec, person);
  splitShare.code = code;
  const link = splitShareLink(code);

  // "1 of 3": sharing one by one used to give no sense of how many were left.
  if (titleEl) titleEl.textContent = splitShare.remind
    ? tr("Remind {name}", { name: person.name })
    : people.length > 1
      ? tr("{name}'s share · {i} of {n}", { name: person.name, i: splitShare.index + 1, n: people.length })
      : tr("Request {name}'s share", { name: person.name });

  const subParts = [fmtMoney(splitPersonRemaining(person)), rec.title];
  if (rec.dueDate) subParts.push(splitDueLabel(rec.dueDate));

  const qrHtml = splitQrHtml(link);

  const payRows = s.payToEnabled ? coerceSplitPayRows(s.payTo) : [];
  const previewParts = [
    splitText(s.me, SPLIT_NAME_MAX) || tr("your name (not set)"),
    fmtMoney(splitPersonRemaining(person)),
    `"${rec.title}"`,
  ];
  if (rec.dueDate) previewParts.push(tr("due {date}", { date: splitDayLabel(rec.dueDate) }));
  previewParts.push(payRows.length
    ? tr("your transfer details ({rows})", { rows: payRows.map((r) => r.label || r.value).join(", ") })
    : tr("no transfer details"));
  if (rec.relay) previewParts.push(tr("a key to this bill's encrypted mailbox"));

  splitRelayFlushPhoto(rec);
  const photoRow = rec.relay
    ? `<div class="split-relay-row">
         <p class="hint">${rec.relay.photo || splitRelayPendingPhoto.has(rec.id)
           ? "Receipt photo attached. Everyone with a link can see it; Duitful can't."
           : "Everyone with a link sees who has paid. Duitful can't read any of it."}</p>
         <button type="button" class="hint-link" data-action="split-relay-photo">${rec.relay.photo ? "Replace receipt photo" : "Attach receipt photo"}</button>
         <input type="file" id="split-relay-photo-input" accept="image/*" hidden data-id="${rec.id}" />
       </div>`
    : "";

  const myName = splitText(s.me, SPLIT_NAME_MAX);
  // Asked once: the field while the name isn't saved (and for the rest of
  // that sheet), then one quiet "As {name} · change" line.
  const nameField = splitShare.askMe || !myName
    ? `<label class="field">
         <span>Your name (so they know who's asking)</span>
         <input type="text" id="split-share-me" placeholder="e.g. Aydil" maxlength="${SPLIT_NAME_MAX}" value="${escapeHtml(myName)}" />
       </label>`
    : `<p class="hint split-share-as">${tr("As {name}", { name: escapeHtml(myName) })} · <button type="button" class="hint-link" data-action="split-share-me-edit">${tr("change")}</button></p>`;

  // One send button first. The QR waits behind "Show QR"; transfer details,
  // the receipt photo, what leaves the phone and the code fold into one
  // "More options" (1.82.0).
  const payLabel = s.payTo.length
    ? trn(s.payTo.length, "How to pay me — edit ({n} row)", "How to pay me — edit ({n} rows)")
    // Without this the link tells them what they owe but not where to send it.
    : "Add your DuitNow or bank, so they can pay from the link";
  const showQr = !!splitShare.showQr;
  body.innerHTML = `
    <p class="hint split-share-sub">${escapeHtml(subParts.join(" · "))}</p>
    ${nameField}
    <div class="form-actions split-share-actions">
      ${splitShare.remind
        ? `<button type="button" class="primary" data-action="split-share-link">Send reminder</button>`
        : people.length > 1
        // A bill split at the mamak table goes to the group chat: one
        // message, everyone's line and link, instead of N trips out and back.
        ? `<button type="button" class="primary" data-action="split-share-all">${tr("Send all {n} in one message", { n: people.length })}</button>
           <button type="button" class="ghost" data-action="split-share-link">${tr("Send {name}'s only", { name: escapeHtml(person.name) })}</button>`
        : `<button type="button" class="primary" data-action="split-share-link">Share link (WhatsApp, anything)</button>`}
    </div>
    <div class="button-row split-share-quick">
      <button type="button" class="ghost" data-action="split-share-qr" aria-expanded="${showQr ? "true" : "false"}" aria-controls="split-share-qr">${showQr ? tr("Hide QR") : tr("Show QR")}</button>
      <button type="button" class="ghost" data-action="split-copy-link">${tr("Copy link")}</button>
    </div>
    <div id="split-share-qr" class="split-share-qr"${showQr ? "" : " hidden"}>
      ${qrHtml
        ? `<div class="split-qr-panel">${qrHtml}</div>
           <p class="hint split-qr-note">${tr("{name} scans this with Duitful — or any camera, it opens the request page.", { name: escapeHtml(person.name) })}</p>`
        : `<p class="hint">This request is too long for a QR code — use the link or the code below.</p>`}
    </div>
    <details class="split-share-more">
      <summary>${tr("More options")}</summary>
      <label class="field toggle-field">
        <input type="checkbox" id="split-share-payto"${s.payToEnabled ? " checked" : ""} />
        <span>Include my transfer details</span>
      </label>
      <button type="button" class="hint-link split-payto-link" data-action="split-payto-open">${payLabel}</button>
      ${photoRow}
      <div class="split-preview">
        <p class="split-preview-label">What leaves your phone</p>
        <p class="split-preview-body">${escapeHtml(previewParts.join(" · "))}</p>
      </div>
      <button type="button" class="ghost" data-action="split-copy-code">Copy code</button>
    </details>
    <div class="form-actions">
      <div class="button-row split-share-secondary">
        ${people.length > 1 && !splitShare.remind ? `<button type="button" class="ghost" data-action="split-share-next">Next person →</button>` : ""}
        <button type="button" class="ghost" data-action="split-share-close">Done</button>
      </div>
    </div>`;
  if (splitShare.moreOpen) { const more = body.querySelector(".split-share-more"); if (more) more.open = true; }
  splitTr(body);
}

// Everyone's request in one message for a group chat. Each person keeps their
// own link (their own id), so whoever pays still settles only their line.
async function splitGroupShareText(rec) {
  const s = splitState();
  const who = splitText(s.me, SPLIT_NAME_MAX) || "I";
  const people = rec.people.filter((p) => p.status !== "cancelled" && splitPersonRemaining(p) > 0);
  const lines = [];
  for (const person of people) {
    const code = await splitRequestCode(rec, person);
    lines.push({ name: person.name, amount: fmtMoney(splitPersonRemaining(person)), link: splitShareLink(code) });
  }
  // Everyone's line first (the part people read), then the links underneath.
  const pay = splitPayLine();
  return `${who === "I" ? "I" : who} split ${rec.title}:\n`
    + lines.map((l) => `• ${l.name} — ${l.amount}`).join("\n")
    + (pay ? `\n${pay}` : "")
    + `\n\nYour own link:\n`
    + lines.map((l) => `${l.name}: ${l.link}`).join("\n");
}

async function splitDoShareAll() {
  if (!splitShare) return;
  const rec = splitOutList().find((r) => r.id === splitShare.recordId);
  if (!rec) return;
  const text = await splitGroupShareText(rec);
  if (navigator.share) {
    try {
      await navigator.share({ title: tr("Split: {what}", { what: rec.title }), text });
      return;
    } catch (err) {
      if (err && err.name === "AbortError") return;
    }
  }
  const ok = await splitCopyText(text);
  toast(ok ? tr("Copied — paste it in the group chat") : tr("Couldn't copy — send them one by one instead"));
}

async function splitDoShare() {
  if (!splitShare) return;
  const paid = splitShare.mode === "paid";
  let text = "";
  let title = "";
  if (paid) {
    const rec = splitInList().find((r) => r.id === splitShare.recordId);
    if (!rec) return;
    text = splitPaidShareText(rec, splitShare.code, splitShare.date);
    title = tr("Payment for {name}", { name: rec.title });
  } else {
    const rec = splitOutList().find((r) => r.id === splitShare.recordId);
    if (!rec) return;
    const person = rec.people.filter((p) => p.status !== "cancelled")[splitShare.index];
    if (!person) return;
    text = splitShareText(rec, person, splitShare.code, { remind: splitShare.remind });
    title = tr("Request for {what}", { what: rec.title });
  }
  if (navigator.share) {
    try {
      await navigator.share({ title, text });
      return;
    } catch (err) {
      // AbortError = the user closed the sheet; anything else falls through
      // to the clipboard so the request is never simply lost.
      if (err && err.name === "AbortError") return;
    }
  }
  const ok = await splitCopyText(text);
  if (ok) toast(paid ? tr("Confirmation copied — paste it to them") : tr("Request copied — paste it to them"));
  else toast(tr("Couldn't copy — use “Copy code” instead"));
}

/* ---------- settlement receipt: the confirm prompt ---------- */

// Set only by splitIngestPaid, cleared the moment the prompt closes. A
// half-answered "did Ali really pay?" is not state worth persisting.
let splitPaidPrompt = null; // { personId, amount, date, from, claimed }

function splitRenderPaidPrompt() {
  const body = document.getElementById("split-paid-body");
  if (!body || !splitPaidPrompt) return;
  const found = splitFindPerson(splitPaidPrompt.personId);
  if (!found) return;
  const { rec, person } = found;
  const remaining = splitPersonRemaining(person);
  const amount = splitPaidPrompt.amount;
  const short = splitRound2(remaining - amount);

  const meta = [rec.title, tr("paid {date}", { date: splitDayLabel(splitPaidPrompt.date) })];
  if (short > 0) meta.push(tr("{a} of {b} would still be owed", { a: fmtMoney(short), b: fmtMoney(remaining) }));
  const isRecurring = typeof rsMonthOfRecord === "function" && !!rsMonthOfRecord(rec.id);
  const hasWallets = !isRecurring && typeof activeWallets === "function" && activeWallets().length > 0;
  const defWallet = hasWallets ? splitDefaultRepayWallet(rec) : "";
  const walletField = hasWallets && typeof walletOptions === "function"
    ? `<label class="field">
         <span>${tr("Landed in")}</span>
         <select data-split-paid-wallet>${walletOptions(defWallet)}</select>
       </label>`
    : "";

  body.innerHTML = `
    <div class="split-paid-summary">
      <span class="split-paid-name">${escapeHtml(splitPaidPrompt.from)}</span>
      <span class="split-paid-amount">${fmtMoney(amount)}</span>
    </div>
    <p class="split-paid-meta">${escapeHtml(meta.join(" · "))}</p>
    ${walletField}
    <p class="hint">${tr("This is {name}'s word, not a bank confirmation. Check the money actually landed before you settle — nothing is recorded until you do.", { name: escapeHtml(splitPaidPrompt.from) })}</p>
    <div class="form-actions">
      <button type="button" class="ghost" data-action="split-paid-dismiss">Not yet</button>
      <button type="button" class="primary" data-action="split-paid-confirm">${escapeHtml(tr("Confirm & settle"))}</button>
    </div>`;
  splitTr(body);
}

// The tap that ends the receipt flow. Books the repayment exactly like a
// hand-recorded one — same income row, same maths, same audit trail.
function splitConfirmPaid() {
  if (!splitPaidPrompt) return;
  const { personId, amount, date } = splitPaidPrompt;
  const walletEl = document.querySelector("#split-paid-body [data-split-paid-wallet]");
  const claimed = splitFindPerson(personId);
  if (claimed && claimed.rec.relay) delete claimed.rec.relay.claims[personId];
  const res = splitSettleFromPayment(personId, amount, date, walletEl ? { walletId: walletEl.value } : undefined);
  splitPaidPrompt = null;
  splitCloseDialog(splitPaidDialogEl());
  if (typeof renderAll === "function") renderAll();
  if (!res) { toast(tr("That request is no longer open.")); return; }
  toast(res.settled
    ? res.recurring
      ? tr("{name} paid {a} · settled", { name: res.person.name, a: fmtMoney(res.amount) })
      : tr("{name} settled — {a} logged as income", { name: res.person.name, a: fmtMoney(res.amount) })
    : tr("{a} recorded · {b} still owed", { a: fmtMoney(res.amount), b: fmtMoney(res.remaining) }));
}

/* ---------- "How to pay me" ---------- */

// Transient draft while the "How to pay me" sheet is open.
let splitPayToDraft = null;

function splitSyncPayToDraft() {
  const body = document.getElementById("split-payto-body");
  if (!body || !splitPayToDraft) return;
  splitPayToDraft.rows = [...body.querySelectorAll(".split-payto-row")].map((row) => ({
    label: row.querySelector("[data-payto-label]")?.value || "",
    value: row.querySelector("[data-payto-value]")?.value || "",
    walletId: row.dataset.walletId || "",
  }));
  const meEl = body.querySelector("[data-payto-me]");
  if (meEl) splitPayToDraft.me = meEl.value;
  const enEl = body.querySelector("[data-payto-enabled]");
  if (enEl) splitPayToDraft.enabled = !!enEl.checked;
}

function splitRenderPayTo() {
  const s = splitState();
  const saved = coerceSplitPayRows(s.payTo);
  const payable = splitPayableWallets();
  let rows;
  if (saved.length) {
    rows = saved.map((r) => ({ label: r.label, value: r.value, walletId: r.walletId || "" }));
  } else if (payable.length) {
    rows = payable.slice(0, SPLIT_PAY_MAX_ROWS).map((w) => ({
      label: splitWalletPayLabel(w),
      value: "",
      walletId: w.id,
    }));
  } else {
    rows = [{ label: "", value: "", walletId: "" }];
  }
  const myName = splitText(s.me, SPLIT_NAME_MAX);
  splitPayToDraft = {
    rows,
    me: myName,
    askMe: !myName,
    enabled: !!s.payToEnabled,
  };
  splitPaintPayTo();
}

function splitPaintPayTo() {
  const body = document.getElementById("split-payto-body");
  if (!body || !splitPayToDraft) return;
  const s = splitState();
  const d = splitPayToDraft;
  const rows = d.rows.slice(0, SPLIT_PAY_MAX_ROWS);
  if (!rows.length) rows.push({ label: "", value: "", walletId: "" });
  const myName = splitText(d.me, SPLIT_NAME_MAX);
  const nameField = d.askMe || !myName
    ? `<label class="field">
         <span>${tr("Your name (shown on the request)")}</span>
         <input type="text" data-payto-me value="${escapeHtml(d.me)}" maxlength="${SPLIT_NAME_MAX}" placeholder="e.g. Aydil" />
       </label>`
    : `<p class="hint split-share-as">${tr("As {name}", { name: escapeHtml(myName) })} · <button type="button" class="hint-link" data-action="split-payto-me-edit">${tr("change")}</button></p>`;

  const usedWalletIds = new Set(rows.map((r) => r.walletId).filter(Boolean));
  const usedLabels = new Set(rows.map((r) => r.label.trim().toLowerCase()).filter(Boolean));
  const singleBlank = rows.length === 1 && !rows[0].label.trim() && !rows[0].value.trim();
  const canAddMore = rows.length < SPLIT_PAY_MAX_ROWS || singleBlank;
  const walletChips = canAddMore
    ? splitPayableWallets().filter((w) => !usedWalletIds.has(w.id) && !usedLabels.has(splitWalletPayLabel(w).toLowerCase()))
    : [];

  body.innerHTML = `
    <p class="hint">Shown on requests you send so friends can pay you in their own banking app. Text only — Duitful never moves money.</p>
    ${nameField}
    <span class="split-people-label">Where to pay you</span>
    <div class="split-payto-rows">
      ${rows.map((r, i) => `
        <div class="split-payto-row" data-index="${i}"${r.walletId ? ` data-wallet-id="${escapeHtml(r.walletId)}"` : ""}>
          <input type="text" data-payto-label value="${escapeHtml(r.label)}" maxlength="${SPLIT_PAY_LABEL_MAX}" placeholder="DuitNow" aria-label="${escapeHtml(tr("Bank or DuitNow ({n})", { n: i + 1 }))}" />
          <input type="text" data-payto-value value="${escapeHtml(r.value)}" maxlength="${SPLIT_PAY_VALUE_MAX}" placeholder="${escapeHtml(r.walletId ? tr("Account number or DuitNow ID") : "012-3456789")}" inputmode="text" aria-label="${escapeHtml(tr("Account number or ID ({n})", { n: i + 1 }))}" />
          ${rows.length > 1 ? `<button type="button" class="ghost icon-btn split-payto-remove" data-action="split-payto-remove" data-index="${i}" aria-label="${escapeHtml(tr("Remove row"))}">✕</button>` : ""}
        </div>`).join("")}
    </div>
    ${walletChips.length ? `
      <div class="split-payto-wallets" aria-label="${escapeHtml(tr("From your wallets"))}">
        ${walletChips.map((w) => `<button type="button" class="ghost split-payto-wallet-chip" data-action="split-payto-pick-wallet" data-wallet-id="${escapeHtml(w.id)}">+ ${escapeHtml(splitWalletPayLabel(w))}</button>`).join("")}
      </div>` : ""}
    ${rows.length < SPLIT_PAY_MAX_ROWS ? `<div class="split-payto-add-row"><button type="button" class="hint-link" data-action="split-payto-add">+ ${tr("Add another")}</button></div>` : ""}
    <label class="field toggle-field">
      <input type="checkbox" data-payto-enabled${d.enabled ? " checked" : ""} />
      <span>Include these in the requests I send</span>
    </label>
    ${s.payTo.length ? `<div class="split-payto-preview">${splitPayRowsHtml(s.payTo, { compact: true })}</div>` : ""}
    <div class="form-actions">
      <button type="button" class="ghost" data-action="split-payto-cancel">Cancel</button>
      <button type="button" class="primary" data-action="split-payto-save">Save</button>
    </div>`;
  splitTr(body);
}

function splitSavePayTo() {
  const body = document.getElementById("split-payto-body");
  if (!body) return;
  const s = splitState();
  const rows = [...body.querySelectorAll(".split-payto-row")].map((row) => ({
    label: row.querySelector("[data-payto-label]")?.value || "",
    value: row.querySelector("[data-payto-value]")?.value || "",
    walletId: row.dataset.walletId || "",
  }));
  s.payTo = coerceSplitPayRows(rows);
  s.payToEnabled = !!body.querySelector("[data-payto-enabled]")?.checked;
  const meEl = body.querySelector("[data-payto-me]");
  if (meEl) s.me = splitText(meEl.value, SPLIT_NAME_MAX);
  splitPayToDraft = null;
  save();
  splitCloseDialog(splitPayToDialogEl());
  if (typeof renderAll === "function") renderAll();
  // Coming back from the editor must re-encode: the payload that was on
  // screen a moment ago no longer matches what would leave the device.
  if (splitShare && splitShareDialogEl()?.open) splitRenderShare();
  toast(tr("Transfer details saved"));
}

/* ---------- ingest dialog ---------- */

let splitCameraStream = null;
let splitCameraRaf = 0;
let splitJsQrPromise = null;

// jsQR is ~250 KB and only ever needed when a camera or an image is
// involved, so it is injected on demand instead of blocking every cold
// start. The service worker precaches it, so this still works offline.
function splitEnsureJsQR() {
  if (typeof window.jsQR === "function") return Promise.resolve(window.jsQR);
  if (splitJsQrPromise) return splitJsQrPromise;
  splitJsQrPromise = new Promise((resolve, reject) => {
    const el = document.createElement("script");
    el.src = "vendor/qr/jsQR.js?v=aa04ddc2";
    el.onload = () => (typeof window.jsQR === "function" ? resolve(window.jsQR) : reject(new Error("jsQR missing")));
    el.onerror = () => reject(new Error("jsQR failed to load"));
    document.head.appendChild(el);
  }).catch((err) => { splitJsQrPromise = null; throw err; });
  return splitJsQrPromise;
}

function splitIngestStatus(msg, isError) {
  const el = document.getElementById("split-ingest-status");
  if (!el) return;
  el.textContent = msg || "";
  el.hidden = !msg;
  el.classList.toggle("warn", !!isError);
}

function splitOpenIngest() {
  const dlg = splitIngestDialogEl();
  if (!dlg) return;
  const input = document.getElementById("split-ingest-code");
  if (input) input.value = "";
  splitIngestStatus("");
  splitStopCamera();
  splitShowDialog(dlg);
  if (input) setTimeout(() => input.focus(), 30);
}

function splitStopCamera() {
  if (splitCameraRaf) { cancelAnimationFrame(splitCameraRaf); splitCameraRaf = 0; }
  if (splitCameraStream) {
    for (const track of splitCameraStream.getTracks()) { try { track.stop(); } catch {} }
    splitCameraStream = null;
  }
  const wrap = document.getElementById("split-camera-wrap");
  if (wrap) wrap.hidden = true;
  const video = document.getElementById("split-camera");
  if (video) { try { video.srcObject = null; } catch {} }
}

async function splitHandleScanned(text) {
  splitStopCamera();
  try {
    const res = await splitIngestCode(text);
    // Closed before the toast: a receipt opens its own confirm dialog, and
    // two stacked modals is one modal too many.
    splitCloseDialog(splitIngestDialogEl());
    splitIngestToast(res);
  } catch (err) {
    splitIngestStatus(splitErrorMessage(err), true);
  }
}

async function splitStartCamera() {
  // Native shell: the Camera plugin's single photo is more reliable than a
  // live getUserMedia loop inside a WebView, and it reuses the same decoder.
  if (typeof isNative === "function" && isNative() && window.Capacitor?.Plugins?.Camera) {
    try {
      const jsQRfn = await splitEnsureJsQR();
      const photo = await window.Capacitor.Plugins.Camera.getPhoto({
        source: "CAMERA", resultType: "dataUrl", quality: 80, correctOrientation: true,
        promptLabelHeader: tr("Scan request QR"),
      });
      if (!photo || !photo.dataUrl) return;
      const code = await splitDecodeImageSource(photo.dataUrl, jsQRfn);
      if (code) await splitHandleScanned(code);
      else splitIngestStatus(tr("No QR code found in that photo. Try again, or paste the request code."), true);
    } catch {
      splitIngestStatus(tr("Couldn't open the camera. Paste the request code instead."), true);
    }
    return;
  }

  let jsQRfn;
  try { jsQRfn = await splitEnsureJsQR(); }
  catch { splitIngestStatus(tr("Scanner couldn't load. Paste the request code instead."), true); return; }

  const video = document.getElementById("split-camera");
  const wrap = document.getElementById("split-camera-wrap");
  if (!video || !wrap || !navigator.mediaDevices?.getUserMedia) {
    document.getElementById("split-image-input")?.click();
    return;
  }
  try {
    splitCameraStream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: "environment" } });
  } catch {
    // No camera, or permission refused — the file picker still works and
    // covers "someone WhatsApped me a screenshot of the QR".
    splitIngestStatus(tr("Camera unavailable — pick a photo of the QR instead."), true);
    document.getElementById("split-image-input")?.click();
    return;
  }
  wrap.hidden = false;
  video.srcObject = splitCameraStream;
  video.setAttribute("playsinline", "");
  try { await video.play(); } catch {}
  splitIngestStatus(tr("Point the camera at the request QR…"));

  const canvas = document.createElement("canvas");
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  const tick = () => {
    if (!splitCameraStream) return;
    if (video.readyState === video.HAVE_ENOUGH_DATA) {
      canvas.width = video.videoWidth;
      canvas.height = video.videoHeight;
      if (canvas.width && canvas.height) {
        ctx.drawImage(video, 0, 0, canvas.width, canvas.height);
        const img = ctx.getImageData(0, 0, canvas.width, canvas.height);
        const found = jsQRfn(img.data, img.width, img.height, { inversionAttempts: "dontInvert" });
        if (found && found.data) {
          splitHandleScanned(splitCodeFromScanned(found.data));
          return;
        }
      }
    }
    splitCameraRaf = requestAnimationFrame(tick);
  };
  splitCameraRaf = requestAnimationFrame(tick);
}

// A scanned QR usually carries the /split LINK; the payload is the fragment.
// Accept both so a raw code pasted into a QR generator still works.
function splitCodeFromScanned(text) {
  const raw = String(text || "").trim();
  const hash = raw.indexOf("#");
  if (/^https?:\/\//i.test(raw) && hash >= 0) return raw.slice(hash + 1);
  return raw;
}

async function splitDecodeImageSource(src, jsQRfn) {
  const img = new Image();
  img.crossOrigin = "anonymous";
  await new Promise((resolve, reject) => {
    img.onload = resolve;
    img.onerror = reject;
    img.src = src;
  });
  const canvas = document.createElement("canvas");
  canvas.width = img.naturalWidth || img.width;
  canvas.height = img.naturalHeight || img.height;
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  ctx.drawImage(img, 0, 0);
  const data = ctx.getImageData(0, 0, canvas.width, canvas.height);
  const found = jsQRfn(data.data, data.width, data.height);
  return found && found.data ? splitCodeFromScanned(found.data) : "";
}

/* ---------- owed surfaces ---------- */

// Which row has an inline panel open, and which one. Transient UI, kept out
// of state for the same reason as the investments panels.
let splitOpenPanel = null; // { id, panel }

function splitPanelHtml(kind, id, person, rec) {
  if (!splitOpenPanel || splitOpenPanel.id !== id) return "";
  const panel = splitOpenPanel.panel;
  if (kind === "out" && panel === "repay") {
    const remaining = splitPersonRemaining(person);
    const isRecurring = typeof rsMonthOfRecord === "function" && !!rsMonthOfRecord(rec.id);
    const hasWallets = !isRecurring && typeof activeWallets === "function" && activeWallets().length > 0;
    const defWallet = hasWallets ? splitDefaultRepayWallet(rec) : "";
    const walletField = hasWallets && typeof walletOptions === "function"
      ? `<label class="field">
           <span>${tr("Landed in")}</span>
           <select data-split-input="repay-wallet" data-id="${id}">${walletOptions(defWallet)}</select>
         </label>`
      : "";
    return `
      <div class="split-panel">
        <div class="grid-2">
          <label class="field">
            <span>${tr("Repaid ({cur})", { cur: escapeHtml(currentCurrency()) })}</span>
            <input type="number" step="0.01" min="0" max="${remaining}" inputmode="decimal" data-split-input="repay" data-id="${id}" value="${remaining.toFixed(2)}" />
          </label>
          <label class="field">
            <span>Date</span>
            <input type="date" data-split-input="repay-date" data-id="${id}" value="${todayISO()}" />
          </label>
        </div>
        ${walletField}
        <div class="button-row">
          <button type="button" class="primary" data-action="split-repay-save" data-id="${id}">Record</button>
          <button type="button" class="ghost" data-action="split-panel-close" data-id="${id}">Cancel</button>
        </div>
        <p class="hint">${typeof rsMonthOfRecord === "function" && rsMonthOfRecord(rec.id)
          ? tr("Settles their share of a recurring split. Not counted as income.")
          : tr("Logs an income row (“Split repayment”) on that date. Your original expense is left exactly as you paid it.")}</p>
      </div>`;
  }
  if (kind === "in" && panel === "settle") {
    const guess = splitText(rec.title, 40) || "Split";
    return `
      <div class="split-panel">
        <div class="grid-2">
          <label class="field">
            <span>Category</span>
            <input type="text" data-split-input="settle-category" data-id="${id}" value="${escapeHtml(guess)}" />
          </label>
          <label class="field">
            <span>Date paid</span>
            <input type="date" data-split-input="settle-date" data-id="${id}" value="${todayISO()}" />
          </label>
        </div>
        <div class="button-row">
          <button type="button" class="primary" data-action="split-settle-log" data-id="${id}">${escapeHtml(tr("Settle & log expense"))}</button>
          <button type="button" class="ghost" data-action="split-settle-plain" data-id="${id}">Settle only</button>
          <button type="button" class="ghost" data-action="split-settle-receipt" data-id="${id}">${escapeHtml(tr("Settle & send receipt"))}</button>
        </div>
        <p class="hint">${tr("Duitful never moved this money — you paid {name} in your own banking app. This just records it.", { name: escapeHtml(rec.from) })}</p>
      </div>`;
  }
  return "";
}

function splitOutRowHtml(rec, person) {
  const remaining = splitPersonRemaining(person);
  const paid = splitPersonPaid(person);
  const meta = [];
  meta.push(escapeHtml(rec.title));
  if (rec.dueDate) meta.push(escapeHtml(splitDueLabel(rec.dueDate)));
  else meta.push(escapeHtml(splitAgeLabel(rec.date)));
  if (paid > 0) meta.push(tr("{a} of {b} left", { a: escapeHtml(fmtMoney(remaining)), b: escapeHtml(fmtMoney(person.amount)) }));
  const tag = rec.kind === "loan" ? ` <span class="split-tag">Loan</span>` : "";
  const overdue = rec.dueDate && splitDaysUntil(rec.dueDate) < 0 ? " overdue" : "";
  // "I've paid" that arrived through the mailbox and hasn't been confirmed.
  const claim = rec.relay && rec.relay.claims[person.id];
  const claimHtml = claim
    ? `<button type="button" class="split-claim" data-action="split-relay-claim" data-id="${person.id}">${tr("{name} says they paid {a} · Review", { name: escapeHtml(claim.fr || person.name), a: escapeHtml(fmtMoney(claim.a)) })}</button>`
    : "";
  return `
    <div class="split-row" data-id="${person.id}">
      <div class="top-row">
        <span class="split-name">${escapeHtml(person.name)}${tag}</span>
        <span class="split-amount${overdue}">${fmtMoney(remaining)}</span>
      </div>
      <div class="split-meta">${meta.map((m) => `<span>${m}</span>`).join("")}</div>
      ${claimHtml}
      <div class="split-actions">
        <button type="button" class="ghost" data-action="split-mark-paid" data-id="${person.id}" aria-label="${tr("Mark {name} as paid in full", { name: escapeHtml(person.name) })}">${tr("Mark paid")}</button>
        <button type="button" class="ghost" data-action="split-panel" data-panel="repay" data-id="${person.id}">Part</button>
        <button type="button" class="ghost" data-action="split-remind" data-id="${person.id}">Remind</button>
        <button type="button" class="ghost icon-btn split-cancel" data-action="split-cancel" data-id="${person.id}" aria-label="${tr("Cancel request from {name}", { name: escapeHtml(person.name) })}" title="${tr("Cancel this request")}">✕</button>
      </div>
      ${splitPanelHtml("out", person.id, person, rec)}
    </div>`;
}

function splitInRowHtml(rec) {
  const meta = [escapeHtml(rec.title)];
  if (rec.dueDate) meta.push(escapeHtml(splitDueLabel(rec.dueDate)));
  else meta.push(escapeHtml(splitAgeLabel(rec.date)));
  if (rec.note) meta.push(escapeHtml(rec.note));
  return `
    <div class="split-row" data-id="${rec.id}">
      <div class="top-row">
        <span class="split-name">${escapeHtml(rec.from)}</span>
        <span class="split-amount">${fmtMoney(rec.amount)}</span>
      </div>
      <div class="split-meta">${meta.map((m) => `<span>${m}</span>`).join("")}</div>
      ${splitPayRowsHtml(rec.pay)}
      <div class="split-actions">
        <button type="button" class="ghost" data-action="split-panel" data-panel="settle" data-id="${rec.id}">Settle</button>
        <button type="button" class="ghost" data-action="split-paid-share" data-id="${rec.id}">I've paid — tell them</button>
        <button type="button" class="ghost icon-btn split-cancel" data-action="split-decline" data-id="${rec.id}" aria-label="${escapeHtml(tr("Decline request from {name}", { name: rec.from }))}" title="Decline this request">✕</button>
      </div>
      ${splitPanelHtml("in", rec.id, null, rec)}
    </div>`;
}

// People a bill is counted over: everyone but the cancelled.
function splitBillPeople(rec) {
  return (rec.people || []).filter((p) => p.status !== "cancelled");
}

function splitBillHtml(rec, rowsHtml) {
  const people = splitBillPeople(rec);
  const paid = people.filter((p) => p.status !== "open");
  const all = paid.length === people.length;
  const pct = people.length ? Math.round((paid.length / people.length) * 100) : 0;
  const back = splitRound2(people.reduce((sum, p) => sum + splitPersonPaid(p), 0));
  const paidNames = paid.map((p) => `<span class="split-bill-paid-name">${escapeHtml(p.name)}</span>`).join("");
  const paidLabel = tr("{paid} of {total} paid", { paid: paid.length, total: people.length });
  return `
    <section class="split-bill${all ? " is-done" : ""}" data-bill="${escapeHtml(rec.id)}" aria-label="${escapeHtml(rec.title)}">
      <div class="split-bill-head">
        <span class="split-bill-title">${escapeHtml(rec.title)}</span>
        <span class="split-bill-count">${all ? tr("Everyone's paid") : paidLabel}</span>
      </div>
      <div class="split-bill-bar" role="progressbar" aria-valuemin="0" aria-valuemax="${people.length}" aria-valuenow="${paid.length}" aria-label="${escapeHtml(paidLabel)}"><i style="width:${pct}%"></i></div>
      ${paid.length ? `<p class="split-bill-paid"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M20 6L9 17l-5-5"/></svg>${paidNames}</p>` : ""}
      ${all ? `<p class="split-bill-done-line">${trn(people.length, "{a} back from {n} person.", "{a} back from {n} people.", { a: escapeHtml(fmtMoney(back)) })}
        <button type="button" class="link-btn" data-action="split-bill-dismiss" data-id="${escapeHtml(rec.id)}">Done</button></p>` : rowsHtml}
    </section>`;
}

// Bills that became fully paid while the app was open get one moment: they
// stay on the card as "Everyone's paid" until dismissed (or the next launch),
// with a toast, instead of the card quietly emptying itself.
const splitJustSettled = new Set();
let splitBillOpenSnapshot = null; // rec id -> open count, from the last render
function splitNoticeSettledBills() {
  const now = new Map();
  for (const rec of splitOutList()) {
    const people = splitBillPeople(rec);
    if (people.length < 2) continue;
    now.set(rec.id, people.filter((p) => p.status === "open").length);
  }
  if (splitBillOpenSnapshot) {
    for (const [id, openNow] of now) {
      const before = splitBillOpenSnapshot.get(id);
      if (before > 0 && openNow === 0) {
        splitJustSettled.add(id);
        const rec = splitOutList().find((r) => r.id === id);
        if (rec && typeof toast === "function") toast(tr("Everyone's paid for {what}", { what: rec.title }));
      }
    }
  }
  splitBillOpenSnapshot = now;
}

// Zero clutter is a hard guarantee, not a nicety: a user who never splits a
// bill must see no card, no line and no empty state anywhere.
function renderSplit() {
  const t = splitTotals();

  const dashLine = document.getElementById("split-dash-line");
  if (dashLine) {
    const show = t.openOut > 0 || t.openIn > 0;
    dashLine.hidden = !show;
    if (show) {
      const parts = [];
      if (t.openOut > 0) parts.push(tr("Owed to you {a}", { a: fmtMoney(t.owedToYou) }));
      if (t.openIn > 0) parts.push(tr("you owe {a}", { a: fmtMoney(t.youOwe) }));
      dashLine.textContent = parts.join(" · ");
    }
  }

  const owedCard = document.getElementById("split-owed-card");
  const owedList = document.getElementById("split-owed-list");
  const owedSub = document.getElementById("split-owed-sub");
  if (owedCard && owedList) {
    const open = splitOpenPeople();
    splitNoticeSettledBills();
    const done = splitOutList().filter((r) => splitJustSettled.has(r.id));
    const picking = splitOutList().filter((r) => r.pick && !r.pick.done);
    owedCard.hidden = open.length === 0 && done.length === 0 && picking.length === 0;
    if (open.length || done.length || picking.length) {
      if (owedSub) owedSub.textContent = open.length ? fmtMoney(t.owedToYou) : tr("All paid");
      const sorted = open.slice().sort((a, b) => {
        const da = a.rec.dueDate ? splitDaysUntil(a.rec.dueDate) : 9999;
        const db = b.rec.dueDate ? splitDaysUntil(b.rec.dueDate) : 9999;
        return da - db || (a.rec.date < b.rec.date ? -1 : 1);
      });
      // A split of 2+ people is one bill: its rows sit together under a
      // "1 of 3 paid" bar, so settled people count instead of vanishing.
      // Requests and loans (one person) stay plain rows.
      const html = picking.map(splitPickCardHtml);
      const seen = new Set();
      for (const x of sorted) {
        const rec = x.rec;
        const counted = splitBillPeople(rec);
        if (counted.length < 2) { html.push(splitOutRowHtml(rec, x.person)); continue; }
        if (seen.has(rec.id)) continue;
        seen.add(rec.id);
        html.push(splitBillHtml(rec, sorted.filter((y) => y.rec.id === rec.id).map((y) => splitOutRowHtml(rec, y.person)).join("")));
      }
      for (const rec of done) html.push(splitBillHtml(rec, ""));
      owedList.innerHTML = html.join("");
      splitTr(owedList);
    } else {
      owedList.innerHTML = "";
      splitTr(owedList);
    }
  }

  const oweCard = document.getElementById("split-owe-card");
  const oweList = document.getElementById("split-owe-list");
  const oweSub = document.getElementById("split-owe-sub");
  if (oweCard && oweList) {
    const open = splitOpenIncoming();
    oweCard.hidden = open.length === 0;
    if (open.length) {
      if (oweSub) oweSub.textContent = fmtMoney(t.youOwe);
      oweList.innerHTML = open
        .slice()
        .sort((a, b) => (a.date < b.date ? 1 : -1))
        .map((r) => splitInRowHtml(r))
        .join("");
      splitTr(oweList);
    } else {
      oweList.innerHTML = "";
      splitTr(oweList);
    }
  }
  const relayPref = document.getElementById("pref-split-relay");
  if (relayPref) relayPref.checked = !splitState().relayOff;
  const notifyPref = document.getElementById("pref-split-notify");
  if (notifyPref) {
    notifyPref.checked = !splitState().relayNotifyOff;
    notifyPref.disabled = !!splitState().relayOff;
  }
  if (typeof renderSplitRecurring === "function") renderSplitRecurring();
  // Every change to a bill — a repayment, a cancel, a reminder — ends in a
  // render, so this is the one place the mailbox copy is kept current.
  splitRelaySyncSoon();
}

/* ---------- action wiring ---------- */

function splitPanelInput(id, which) {
  return document.querySelector(`[data-split-input="${which}"][data-id="${id}"]`);
}

document.addEventListener("click", (e) => {
  const btn = e.target instanceof HTMLElement ? e.target.closest("button[data-action]") : null;
  if (!btn) return;
  const action = btn.dataset.action || "";
  if (!action.startsWith("split-")) return;
  const id = btn.dataset.id;

  if (action === "split-compose") {
    // From the Home add-entry form, carry across whatever is already typed —
    // "I just logged this lunch, now split it" is the common case.
    if (btn.dataset.splitPrefill === "daily-form") {
      const form = document.getElementById("form-daily");
      const val = (sel) => (form && form.querySelector(sel) ? form.querySelector(sel).value : "");
      splitOpenCompose({
        mode: "split",
        title: splitText(val("input[name='note']"), SPLIT_TITLE_MAX) || splitText(val("input[name='category']"), SPLIT_TITLE_MAX),
        total: Number(val("input[name='amount']")) || 0,
        date: val("input[name='date']"),
        category: val("input[name='category']"),
        fromForm: true,
      });
    } else {
      splitOpenCompose({ mode: btn.dataset.splitMode || "split" });
    }
  } else if (action === "split-compose-cancel") {
    splitCloseDialog(splitComposeDialogEl());
    splitCompose = null;
  } else if (action === "split-compose-save") {
    splitComposeSave();
  } else if (action === "split-mode") {
    splitSetMode(btn.dataset.splitMode || "split");
  } else if (action === "split-person-add") {
    splitComposeSync();
    if (splitCompose) {
      const before = splitComposeKeys();
      const added = splitNewPerson();
      splitCompose.people.push(added);
      // Someone who joins the table shares what the whole table shares. A
      // dish already narrowed to one person stays theirs; adding the new
      // name there used to halve it without a word.
      for (const it of splitCompose.items) {
        if (!Array.isArray(it.who) || it.who.includes(added.key)) continue;
        if (before.every((k) => it.who.includes(k))) it.who.push(added.key);
      }
    }
    splitRenderCompose();
    const rows = document.querySelectorAll("#split-compose-body [data-split-person] [data-person-name]");
    if (rows.length) rows[rows.length - 1].focus();
  } else if (action === "split-person-remove") {
    splitComposeSync();
    const index = Number(btn.dataset.index);
    if (splitCompose) {
      const gone = splitCompose.people[index];
      if (splitCompose.people.length > 1) splitCompose.people.splice(index, 1);
      else splitCompose.people = [splitNewPerson()];
      const keys = splitComposeKeys();
      // A removed person leaves every item they were on; anything that ends
      // up ticked by nobody falls back to you at compute time.
      for (const it of splitCompose.items) {
        if (Array.isArray(it.who)) it.who = it.who.filter((k) => keys.includes(k) && (!gone || k !== gone.key));
      }
    }
    splitRenderCompose();
  } else if (action === "split-method") {
    if (splitCompose) {
      splitComposeSync();
      splitCompose.method = btn.dataset.splitMethod === "item" ? "item" : "equal";
      // Scanned while splitting equally: the receipt's lines become the items.
      if (splitCompose.method === "item" && !splitCompose.items.length && splitCompose.scanRaw) {
        const read = splitParseReceiptItems(splitCompose.scanRaw);
        const keys = splitComposeKeys();
        splitCompose.items = read.items.map((it) => ({ key: splitNewKey("i"), name: it.name, price: it.price, who: keys.slice() }));
        if (read.items.length) splitCompose.charges = read.charges;
      }
      splitRenderCompose();
    }
  } else if (action === "split-items-tidy") {
    splitTidyItems();
  } else if (action === "split-item-add") {
    splitComposeSync();
    if (splitCompose) {
      splitCompose.aiTidy = false;
      splitCompose.items.push({ key: splitNewKey("i"), name: "", price: 0, who: splitComposeKeys() });
    }
    splitRenderCompose();
    const rows = document.querySelectorAll("#split-compose-body [data-split-item] [data-item-name]");
    if (rows.length) rows[rows.length - 1].focus();
  } else if (action === "split-item-remove") {
    splitComposeSync();
    if (splitCompose) { splitCompose.items = splitCompose.items.filter((it) => it.key !== btn.dataset.key); splitCompose.aiTidy = false; }
    splitRenderCompose();
  } else if (action === "split-item-who") {
    splitComposeSync();
    const item = splitCompose ? splitCompose.items.find((it) => it.key === btn.dataset.key) : null;
    if (item) {
      const who = Array.isArray(item.who) ? item.who : [];
      const key = btn.dataset.who || "";
      item.who = who.includes(key) ? who.filter((k) => k !== key) : who.concat([key]);
    }
    splitRenderCompose();
  } else if (action === "split-charge-mode") {
    splitComposeSync();
    if (splitCompose) splitCompose.chargesMode = btn.dataset.chargeMode === "proportional" ? "proportional" : "equal";
    splitRenderCompose();
  } else if (action === "split-equally") {
    splitEqually();
  } else if (action === "split-next") {
    splitGoStep(2);
  } else if (action === "split-back") {
    splitGoStep(1);
  } else if (action === "split-scan") {
    splitStartScan();
  } else if (action === "split-expense") {
    splitFromExpense(btn.dataset.splitSource || "expense", id);
  } else if (action === "split-share-link") {
    splitDoShare();
  } else if (action === "split-bill-dismiss") {
    splitJustSettled.delete(id);
    renderSplit();
  } else if (action === "split-share-all") {
    splitDoShareAll();
  } else if (action === "split-share-qr") {
    if (splitShare) { splitShare.showQr = !splitShare.showQr; splitRenderShare(); }
  } else if (action === "split-copy-link") {
    if (splitShare && splitShare.code) {
      splitCopyText(splitShareLink(splitShare.code)).then((ok) => toast(ok ? tr("Link copied") : tr("Couldn't copy the link")));
    }
  } else if (action === "split-share-me-edit") {
    if (splitShare) {
      splitShare.askMe = true;
      splitRenderShare().then(() => { try { document.getElementById("split-share-me")?.focus(); } catch {} });
    }
  } else if (action === "split-copy-code") {
    if (splitShare && splitShare.code) {
      splitCopyText(splitShare.code).then((ok) => toast(ok ? tr("Request code copied") : tr("Couldn't copy the code")));
    }
  } else if (action === "split-share-next") {
    if (splitShare) {
      const rec = splitOutList().find((r) => r.id === splitShare.recordId);
      const people = rec ? rec.people.filter((p) => p.status !== "cancelled") : [];
      if (people.length) {
        splitShare.index = (splitShare.index + 1) % people.length;
        splitRenderShare();
      }
    }
  } else if (action === "split-share-close") {
    splitCloseDialog(splitShareDialogEl());
    splitShare = null;
  } else if (action === "split-paid-share") {
    splitOpenPaidShare(id);
  } else if (action === "split-paid-confirm") {
    splitConfirmPaid();
  } else if (action === "split-paid-dismiss") {
    splitPaidPrompt = null;
    splitCloseDialog(splitPaidDialogEl());
  } else if (action === "split-payto-open") {
    splitRenderPayTo();
    splitShowDialog(splitPayToDialogEl());
  } else if (action === "split-payto-cancel") {
    splitPayToDraft = null;
    splitCloseDialog(splitPayToDialogEl());
  } else if (action === "split-payto-save") {
    splitSavePayTo();
  } else if (action === "split-payto-me-edit") {
    splitSyncPayToDraft();
    if (splitPayToDraft) {
      splitPayToDraft.askMe = true;
      splitPaintPayTo();
      document.querySelector("#split-payto-body [data-payto-me]")?.focus();
    }
  } else if (action === "split-payto-add") {
    splitSyncPayToDraft();
    if (splitPayToDraft && splitPayToDraft.rows.length < SPLIT_PAY_MAX_ROWS) {
      splitPayToDraft.rows.push({ label: "", value: "", walletId: "" });
      splitPaintPayTo();
      const labels = document.querySelectorAll("#split-payto-body [data-payto-label]");
      labels[labels.length - 1]?.focus();
    }
  } else if (action === "split-payto-pick-wallet") {
    splitSyncPayToDraft();
    const wid = btn.dataset.walletId || "";
    const w = typeof walletById === "function" ? walletById(wid) : null;
    if (splitPayToDraft && w) {
      const r0 = splitPayToDraft.rows[0];
      let focusIdx;
      if (splitPayToDraft.rows.length === 1 && r0 && !r0.label.trim() && !r0.value.trim()) {
        splitPayToDraft.rows[0] = { label: splitWalletPayLabel(w), value: "", walletId: w.id };
        focusIdx = 0;
      } else if (splitPayToDraft.rows.length < SPLIT_PAY_MAX_ROWS) {
        splitPayToDraft.rows.push({ label: splitWalletPayLabel(w), value: "", walletId: w.id });
        focusIdx = splitPayToDraft.rows.length - 1;
      }
      if (focusIdx != null) {
        splitPaintPayTo();
        document.querySelectorAll("#split-payto-body [data-payto-value]")[focusIdx]?.focus();
      }
    }
  } else if (action === "split-payto-remove") {
    splitSyncPayToDraft();
    const idx = Number(btn.dataset.index);
    if (splitPayToDraft && Number.isInteger(idx) && idx >= 0 && idx < splitPayToDraft.rows.length) {
      splitPayToDraft.rows.splice(idx, 1);
      if (!splitPayToDraft.rows.length) splitPayToDraft.rows.push({ label: "", value: "", walletId: "" });
      splitPaintPayTo();
    }
  } else if (action === "split-copy-value") {
    // Copies the VALUE only — the account number, never the bank name — so
    // pasting into a banking app needs no trimming.
    const value = btn.dataset.value || "";
    splitCopyText(value).then((ok) => {
      if (!ok) { toast(tr("Couldn't copy")); return; }
      const original = btn.textContent;
      btn.textContent = tr("Copied ✓");
      btn.classList.add("copied");
      setTimeout(() => { btn.textContent = original; btn.classList.remove("copied"); }, 1600);
    });
  } else if (action === "split-ingest") {
    // Reachable from the receipt-scan dialog too ("that QR isn't a receipt") —
    // stand that one down rather than stack two modals.
    if (typeof closeScanDialog === "function") closeScanDialog();
    splitOpenIngest();
  } else if (action === "split-ingest-paste") {
    const input = document.getElementById("split-ingest-code");
    const raw = (input && input.value) || "";
    if (!raw.trim()) { splitIngestStatus(tr("Paste the request code first."), true); return; }
    splitHandleScanned(splitCodeFromScanned(raw));
  } else if (action === "split-ingest-camera") {
    splitStartCamera();
  } else if (action === "split-ingest-image") {
    document.getElementById("split-image-input")?.click();
  } else if (action === "split-ingest-close") {
    splitStopCamera();
    splitCloseDialog(splitIngestDialogEl());
  } else if (action === "split-panel") {
    const panel = btn.dataset.panel;
    splitOpenPanel = splitOpenPanel && splitOpenPanel.id === id && splitOpenPanel.panel === panel
      ? null
      : { id, panel };
    renderSplit();
    const first = document.querySelector(`.split-row[data-id="${id}"] .split-panel input`);
    if (first) first.focus();
  } else if (action === "split-panel-close") {
    splitOpenPanel = null;
    renderSplit();
  } else if (action === "split-pick-start") {
    splitPickStart();
  } else if (action === "split-pick-share") {
    splitPickShare(id);
  } else if (action === "split-pick-refresh") {
    splitRelayPoll({ force: true }).then((n) => { if (typeof renderAll === "function") renderAll(); if (!n) toast(tr("Up to date")); }).catch(() => toast(tr("Couldn't reach the bill — check your connection")));
  } else if (action === "split-pick-done") {
    splitPickDone(id);
  } else if (action === "split-mark-paid") {
    // The common case in one tap: they paid what they owed, today.
    const found = splitFindPerson(id);
    const res = found ? splitRecordRepayment(id, splitPersonRemaining(found.person), todayISO()) : null;
    if (typeof renderAll === "function") renderAll();
    if (res) {
      toast(res.recurring
        ? tr("{name} paid {a} · settled", { name: res.person.name, a: fmtMoney(res.amount) })
        : tr("{name} settled — {a} logged as income", { name: res.person.name, a: fmtMoney(res.amount) }));
    }
  } else if (action === "split-repay-save") {
    const input = splitPanelInput(id, "repay");
    const dateEl = splitPanelInput(id, "repay-date");
    const walletEl = splitPanelInput(id, "repay-wallet");
    const amount = Number(input && input.value);
    if (!input || !Number.isFinite(amount) || amount <= 0) {
      if (input) { input.value = ""; input.placeholder = tr("Enter a positive amount"); input.focus(); }
      return;
    }
    const res = splitRecordRepayment(id, amount, dateEl && dateEl.value, walletEl ? { walletId: walletEl.value } : undefined);
    splitOpenPanel = null;
    if (typeof renderAll === "function") renderAll();
    if (res) {
      toast(res.settled
        ? res.recurring
          ? tr("{name} paid {a} · settled", { name: res.person.name, a: fmtMoney(res.amount) })
          : tr("{name} settled — {a} logged as income", { name: res.person.name, a: fmtMoney(res.amount) })
        : tr("{a} recorded · {b} still owed", { a: fmtMoney(res.amount), b: fmtMoney(splitPersonRemaining(res.person)) }));
    }
  } else if (action === "split-relay-claim") {
    splitRelayReviewClaim(id);
  } else if (action === "split-relay-photo") {
    document.getElementById("split-relay-photo-input")?.click();
  } else if (action === "split-remind") {
    const found = splitFindPerson(id);
    if (found) {
      const people = found.rec.people.filter((p) => p.status !== "cancelled");
      splitOpenShare(found.rec.id, people.indexOf(found.person), { remind: true });
    }
  } else if (action === "split-cancel") {
    const found = splitFindPerson(id);
    if (!found) return;
    duitfulConfirm(tr("Cancel the request to {name} for {a}? Repayments already recorded stay in your income.", { name: found.person.name, a: fmtMoney(splitPersonRemaining(found.person)) }), { ok: tr("Cancel request"), cancel: tr("Keep it"), danger: true })
      .then((ok) => {
        if (!ok) return;
        splitCancelPerson(id);
        splitOpenPanel = null;
        if (typeof renderAll === "function") renderAll();
      });
  } else if (action === "split-settle-log" || action === "split-settle-plain" || action === "split-settle-receipt") {
    const catEl = splitPanelInput(id, "settle-category");
    const dateEl = splitPanelInput(id, "settle-date");
    const when = dateEl && dateEl.value;
    const res = splitSettleIncoming(id, {
      // The receipt path logs the expense too — you paid the money either
      // way; the only difference is that they get told.
      logExpense: action !== "split-settle-plain",
      category: catEl && catEl.value,
      date: when,
    });
    splitOpenPanel = null;
    if (typeof renderAll === "function") renderAll();
    if (res && action === "split-settle-receipt") {
      // Settled records leave the you-owe list, so the receipt has to be
      // offered now — this is the last moment the record is on screen.
      splitOpenPaidShare(id, res.record.settledDate);
      return;
    }
    if (res) toast(res.expense ? tr("Settled and logged as spending") : tr("Settled"));
  } else if (action === "split-decline") {
    const rec = splitInList().find((r) => r.id === id);
    if (!rec) return;
    duitfulConfirm(tr("Decline {name}'s request for {a}?", { name: rec.from, a: fmtMoney(rec.amount) }), { ok: tr("Decline") })
      .then((ok) => {
        if (!ok) return;
        splitDeclineIncoming(id);
        splitOpenPanel = null;
        if (typeof renderAll === "function") renderAll();
      });
  }
});

// Mode pills live in the dialog shell (static markup), so they are wired
// once rather than re-bound on every body re-render.
document.querySelectorAll("#split-compose-dialog .split-mode-pills .pill").forEach((btn) => {
  btn.addEventListener("click", () => splitSetMode(btn.dataset.splitMode));
});

// Live hint only — a full re-render on every keystroke would steal focus.
document.getElementById("split-compose-dialog")?.addEventListener("input", (e) => {
  splitComposeSync();
  // A share typed by hand ends the automatic equal split for this bill.
  if (splitCompose && e.target instanceof Element && e.target.matches("[data-person-amount]")) splitCompose.autoEqual = false;
  else splitAutoEqualApply();
  splitUpdateComposeHint();
});

document.getElementById("split-share-dialog")?.addEventListener("change", (e) => {
  const el = e.target;
  if (!(el instanceof HTMLElement)) return;
  if (el.id === "split-share-payto") {
    splitState().payToEnabled = !!el.checked;
    save();
    splitRenderShare();
  }
});
document.getElementById("split-share-dialog")?.addEventListener("input", (e) => {
  const el = e.target;
  if (el && el.id === "split-share-me") {
    splitState().me = splitText(el.value, SPLIT_NAME_MAX);
  }
});
document.getElementById("split-share-dialog")?.addEventListener("focusout", (e) => {
  const el = e.target;
  if (el && el.id === "split-share-me") { save(); splitRenderShare(); }
});

document.getElementById("split-image-input")?.addEventListener("change", async (e) => {
  const file = e.target.files && e.target.files[0];
  e.target.value = "";
  if (!file) return;
  let jsQRfn;
  try { jsQRfn = await splitEnsureJsQR(); }
  catch { splitIngestStatus(tr("Scanner couldn't load. Paste the request code instead."), true); return; }
  const url = URL.createObjectURL(file);
  try {
    const code = await splitDecodeImageSource(url, jsQRfn);
    if (code) await splitHandleScanned(code);
    else splitIngestStatus(tr("No QR code found in that image."), true);
  } catch {
    splitIngestStatus(tr("Couldn't read that image."), true);
  } finally {
    setTimeout(() => URL.revokeObjectURL(url), 2000);
  }
});

for (const dlgId of ["split-compose-dialog", "split-share-dialog", "split-ingest-dialog", "split-payto-dialog", "split-paid-dialog"]) {
  const dlg = document.getElementById(dlgId);
  if (!dlg) continue;
  dlg.addEventListener("close", () => {
    if (dlgId === "split-ingest-dialog") splitStopCamera();
    if (dlgId === "split-compose-dialog") splitCompose = null;
    // Escape out of the receipt prompt is a "no" like any other: the
    // repayment is never applied unless the confirm button was pressed.
    if (dlgId === "split-paid-dialog") splitPaidPrompt = null;
  });
}

/* ---------- entry points from expense rows ---------- */

// A split NEVER edits the expense it came from — it only links to it. The
// RM 100 you paid stays RM 100; what the others owe lives beside it.
function splitFromExpense(source, id) {
  if (source === "daily") {
    const entry = (state.dailyExpenses || []).find((x) => x.id === id);
    if (!entry) return;
    splitOpenCompose({
      mode: "split",
      expenseId: entry.id,
      title: entry.note || entry.category || "Split bill",
      total: Number(entry.amount) || 0,
      date: entry.date,
    });
    return;
  }
  const entry = (state.expenses || []).find((x) => x.id === id);
  if (!entry) return;
  const day = Number.isFinite(Number(entry.day)) && Number(entry.day) > 0 ? Number(entry.day) : 1;
  const month = /^\d{4}-\d{2}$/.test(entry.month || "") ? entry.month : currentMonthISO();
  splitOpenCompose({
    mode: "split",
    expenseId: entry.id,
    title: entry.name || "Split bill",
    total: Number(entry.amount) || 0,
    date: `${month}-${String(day).padStart(2, "0")}`,
  });
}

/* ---------- the encrypted relay ----------

   Each bill gets a mailbox on Duitful's server (api/relay.js) that Duitful
   cannot read. The app makes a random mailbox id and a random AES-GCM key and
   adds them to the end of every link for that bill:

     https://duitful.app/split#DFS2.<payload>~<mailbox id><key>

   Everything after "#" stays in the browser — it is never sent to a server —
   so the key only ever reaches the people the link was shared with. What
   goes in the mailbox is sealed with it on the phone first:

     box     the bill as everyone in it sees it: who owes what, who has paid,
             the last reminder, whether a receipt photo is attached. Only the
             bill's creator can write it (a random write token, kept here).
     events  "I've paid", dropped in by the friend's /split page or by their
             own Duitful when they settle. The app asks before booking one,
             exactly like a receipt link.
     photo   the receipt photo, if attached.

   The payload before "~" is still the whole request, so a link works with
   the relay down, offline, or switched off; old links (no "~") are untouched.
   Settings → "Link only" stops new bills from getting a mailbox. */

const SPLIT_RELAY_SEP = "~";
const SPLIT_RELAY_PATH = "/api/relay/";
const SPLIT_RELAY_ORIGIN = "https://duitful.app";
const SPLIT_RELAY_TAIL = /^([A-Za-z0-9_-]{16})([A-Za-z0-9_-]{22})$/;
const SPLIT_RELAY_POLL_MS = 60 * 1000;
const SPLIT_RELAY_SEEN_CAP = 120;
const SPLIT_RELAY_PHOTO_PX = 1400;

function coerceSplitRelay(raw, { own }) {
  const r = raw && typeof raw === "object" ? raw : null;
  if (!r || typeof r.id !== "string" || typeof r.key !== "string") return null;
  if (!SPLIT_RELAY_TAIL.test(r.id + r.key)) return null;
  if (!own) return { id: r.id, key: r.key };
  const claims = {};
  if (r.claims && typeof r.claims === "object") {
    for (const [pid, c] of Object.entries(r.claims)) {
      if (!c || typeof c !== "object") continue;
      claims[pid] = {
        a: Math.max(0, splitNum(c.a)),
        d: splitIsDate(c.d) ? c.d : todayISO(),
        fr: splitText(c.fr, SPLIT_NAME_MAX),
      };
    }
  }
  return {
    id: r.id,
    key: r.key,
    token: typeof r.token === "string" && /^[A-Za-z0-9_-]{22}$/.test(r.token) ? r.token : "",
    // Fingerprint of the last box the server accepted; "" means "send it".
    h: typeof r.h === "string" ? r.h : "",
    seen: (Array.isArray(r.seen) ? r.seen : []).filter((x) => typeof x === "string").slice(-SPLIT_RELAY_SEEN_CAP),
    claims,
    rem: splitIsDate(r.rem) ? r.rem : "",
    photo: !!r.photo,
  };
}

function splitRelayParse(text) {
  const at = text.lastIndexOf(SPLIT_RELAY_SEP);
  if (at < 0) return { code: text, relay: null };
  const m = SPLIT_RELAY_TAIL.exec(text.slice(at + 1));
  return { code: text.slice(0, at), relay: m ? { id: m[1], key: m[2] } : null };
}

function splitRelayRandom(bytes) {
  return splitBytesToB64Url(crypto.getRandomValues(new Uint8Array(bytes)));
}

// The mailbox for a bill, created the first time one of its links is built.
// Link-only (Settings) or no WebCrypto means none, and links stay as before.
function splitRelayEnsure(rec) {
  if (rec.relay) return rec.relay;
  if (splitState().relayOff || !(globalThis.crypto && crypto.subtle)) return null;
  rec.relay = coerceSplitRelay({
    id: splitRelayRandom(12),
    key: splitRelayRandom(16),
    token: splitRelayRandom(16),
  }, { own: true });
  save();
  return rec.relay;
}

// The request code for one person, with the bill's mailbox on the end.
async function splitRequestCode(rec, person) {
  const code = await splitEncodePayload(splitRequestPayload(rec, person));
  const relay = splitRelayEnsure(rec);
  if (relay) splitRelaySyncSoon(0);
  return relay ? `${code}${SPLIT_RELAY_SEP}${relay.id}${relay.key}` : code;
}

/* sealing: AES-GCM, a fresh 12-byte IV per message, and the mailbox id and
   message kind as associated data, so a sealed box can't be replayed as an
   event or moved to another mailbox. Output: base64url(iv ‖ ciphertext). */
async function splitRelayCryptoKey(relay) {
  return crypto.subtle.importKey("raw", splitB64UrlToBytes(relay.key), "AES-GCM", false, ["encrypt", "decrypt"]);
}
function splitRelayAad(relay, kind) {
  return new TextEncoder().encode(`duitful-relay/1/${kind}/${relay.id}`);
}
async function splitRelaySealBytes(relay, kind, bytes) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = new Uint8Array(await crypto.subtle.encrypt(
    { name: "AES-GCM", iv, additionalData: splitRelayAad(relay, kind) },
    await splitRelayCryptoKey(relay), bytes,
  ));
  const out = new Uint8Array(12 + ct.length);
  out.set(iv);
  out.set(ct, 12);
  return splitBytesToB64Url(out);
}
async function splitRelayOpenBytes(relay, kind, text) {
  try {
    const all = splitB64UrlToBytes(text);
    if (all.length < 13) return null;
    return new Uint8Array(await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: all.slice(0, 12), additionalData: splitRelayAad(relay, kind) },
      await splitRelayCryptoKey(relay), all.slice(12),
    ));
  } catch {
    return null; // not sealed with this bill's key: noise, ignored
  }
}
async function splitRelaySeal(relay, kind, obj) {
  return splitRelaySealBytes(relay, kind, new TextEncoder().encode(JSON.stringify(obj)));
}
async function splitRelayOpen(relay, kind, text) {
  const bytes = await splitRelayOpenBytes(relay, kind, text);
  if (!bytes) return null;
  try { return JSON.parse(new TextDecoder().decode(bytes)); } catch { return null; }
}

// Same origin on the web; the native shells (origin localhost) call
// duitful.app directly, like /api/fx — the CSP allows both.
async function splitRelayFetch(op, { id, body } = {}) {
  const native = typeof isNative === "function" && isNative();
  const url = `${native ? SPLIT_RELAY_ORIGIN : ""}${SPLIT_RELAY_PATH}?op=${op}${id ? `&id=${encodeURIComponent(id)}` : ""}`;
  const res = await fetch(url, body
    ? { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) }
    : { cache: "no-store" });
  let json = null;
  try { json = await res.json(); } catch {}
  return { ok: res.ok, status: res.status, json };
}

// What everyone holding the link sees. Names and shares are already in the
// group message; nothing here is more than the chat already said, plus who
// has paid.
function splitRelayBox(rec) {
  const r = rec.relay;
  return {
    v: 1,
    k: rec.kind,
    ti: rec.title,
    d: rec.date,
    dd: rec.dueDate || "",
    fr: splitText(splitState().me, SPLIT_NAME_MAX),
    tot: rec.total,
    rem: r.rem || "",
    ph: !!r.photo,
    p: rec.people.filter((p) => p.status !== "cancelled").map((p) => ({
      id: p.id,
      n: p.name,
      a: p.amount,
      pd: splitPersonPaid(p),
      st: p.status,
      nt: p.note || "",
      ...(p.pk ? { pk: p.pk } : {}),
    })),
    // The receipt to tick, and who has ticked what so far, so every friend's
    // page shows the shared dishes and its running share.
    ...(rec.pick ? {
      pk: {
        it: rec.pick.items,
        ch: rec.pick.charges,
        cm: rec.pick.cm,
        me: rec.pick.mine,
        by: Object.entries(rec.pick.picks).map(([k, v]) => ({ k, n: v.n, it: v.it })),
        dn: rec.pick.done,
      },
    } : {}),
  };
}

function splitRelayHash(text) {
  let h = 0x811c9dc5;
  const bytes = new TextEncoder().encode(text);
  for (let i = 0; i < bytes.length; i++) { h ^= bytes[i]; h = Math.imul(h, 16777619) >>> 0; }
  return `${h.toString(36)}.${bytes.length.toString(36)}`;
}

function splitRelayOwned() {
  return splitOutList().filter((r) => r.relay && r.relay.token);
}

// Claims are for open people only; anyone confirmed, settled or cancelled
// since drops theirs.
function splitRelayPrune(rec) {
  for (const pid of Object.keys(rec.relay.claims)) {
    const p = rec.people.find((x) => x.id === pid);
    if (!p || p.status !== "open" || splitPersonRemaining(p) <= 0) delete rec.relay.claims[pid];
  }
}

let splitRelaySyncTimer = null;
let splitRelaySyncing = false;
function splitRelaySyncSoon(delay = 800) {
  if (!splitRelayOwned().length) return;
  clearTimeout(splitRelaySyncTimer);
  splitRelaySyncTimer = setTimeout(() => { splitRelaySync().catch(() => {}); }, delay);
}

async function splitRelaySync() {
  if (splitRelaySyncing) { splitRelaySyncSoon(); return; }
  splitRelaySyncing = true;
  let changed = false;
  try {
    for (const rec of splitRelayOwned()) {
      splitRelayPrune(rec);
      const box = splitRelayBox(rec);
      const h = splitRelayHash(JSON.stringify(box));
      if (rec.relay.h === h) continue;
      const res = await splitRelayFetch("put", {
        body: { id: rec.relay.id, token: rec.relay.token, box: await splitRelaySeal(rec.relay, "box", box) },
      });
      if (res.ok) { rec.relay.h = h; changed = true; }
      else if (res.status === 503 || res.status === 404 || res.status === 0) break; // no relay here: try next time
    }
  } catch {
    // Offline, or no relay on this host: the links still carry everything.
  } finally {
    splitRelaySyncing = false;
  }
  if (changed) save();
  splitRelayWatchSync().catch(() => {});
}

let splitRelayLastPoll = 0;
// Collects "I've paid" from the mailboxes of bills with someone still open.
// Each one becomes a claim on that person's row, and the first new one opens
// the same confirm prompt a receipt link does.
async function splitRelayPoll({ force = false } = {}) {
  if (!force && Date.now() - splitRelayLastPoll < SPLIT_RELAY_POLL_MS) return 0;
  splitRelayLastPoll = Date.now();
  const recs = splitRelayOwned().filter((r) => r.people.some((p) => p.status === "open") || (r.pick && !r.pick.done));
  let fresh = null;
  let changed = false;
  let picked = false;
  for (const rec of recs) {
    let res;
    try { res = await splitRelayFetch("get", { id: rec.relay.id }); } catch { return 0; }
    if (res.status === 404 && rec.relay.h) { rec.relay.h = ""; changed = true; continue; } // expired: send it again
    if (!res.ok || !res.json) { if (res.status === 503) return 0; continue; }
    for (const ev of Array.isArray(res.json.events) ? res.json.events : []) {
      const o = await splitRelayOpen(rec.relay, "event", ev);
      if (o && o.t === "pick" && rec.pick && !rec.pick.done && typeof o.e === "string" && !rec.relay.seen.includes(o.e)) {
        rec.relay.seen.push(o.e);
        rec.relay.seen = rec.relay.seen.slice(-SPLIT_RELAY_SEEN_CAP);
        if (splitPickApply(rec, o)) { changed = true; picked = true; }
        continue;
      }
      if (!o || o.t !== "paid" || typeof o.e !== "string" || rec.relay.seen.includes(o.e)) continue;
      rec.relay.seen.push(o.e);
      rec.relay.seen = rec.relay.seen.slice(-SPLIT_RELAY_SEEN_CAP);
      changed = true;
      const person = rec.people.find((p) => p.id === o.id);
      if (!person || person.status !== "open") continue;
      rec.relay.claims[person.id] = {
        a: splitRound2(Math.max(0, splitNum(o.a))) || splitPersonRemaining(person),
        d: splitIsDate(o.d) ? o.d : todayISO(),
        fr: splitText(o.fr, SPLIT_NAME_MAX),
      };
      if (!fresh) fresh = person.id;
    }
  }
  if (changed) {
    save();
    if (typeof renderAll === "function") renderAll();
  }
  // New ticks go back out in the box, so the next friend sees them.
  if (picked) splitRelaySyncSoon(0);
  if (fresh && !document.querySelector("dialog[open]")) splitRelayReviewClaim(fresh);
  return fresh ? 1 : 0;
}

function splitRelayReviewClaim(personId) {
  const found = splitFindPerson(personId);
  const claim = found && found.rec.relay && found.rec.relay.claims[personId];
  if (!claim) return;
  try {
    const res = splitIngestPaid({ t: "paid", id: personId, a: claim.a, d: claim.d, fr: claim.fr });
    if (res && res.duplicate) {
      delete found.rec.relay.claims[personId];
      save();
      if (typeof renderAll === "function") renderAll();
    }
  } catch (err) {
    toast(splitErrorMessage(err));
  }
}

// The friend side: settling a request that came with a mailbox.
async function splitRelayPostPaid(relay, { id, a, d, fr }) {
  const event = await splitRelaySeal(relay, "event", {
    t: "paid", e: splitRelayRandom(9), id, a: splitRound2(a), d, fr: splitText(fr, SPLIT_NAME_MAX),
  });
  const res = await splitRelayFetch("event", { body: { id: relay.id, event } });
  return res.ok;
}

function splitRelayNoteReminder(rec) {
  if (!rec.relay) return;
  const today = todayISO();
  if (rec.relay.rem === today) return;
  rec.relay.rem = today;
  save();
  splitRelaySyncSoon(0);
}

/* the receipt photo: downscaled to SPLIT_RELAY_PHOTO_PX on the long side,
   JPEG, sealed like everything else. A bill made from a scan carries its
   photo automatically; any bill can add one from the share sheet. */
const splitRelayPendingPhoto = new Map(); // bill id → File | data URL, this session only

async function splitRelayJpeg(source) {
  const url = typeof source === "string" ? source : URL.createObjectURL(source);
  try {
    const img = new Image();
    await new Promise((ok, fail) => { img.onload = ok; img.onerror = fail; img.src = url; });
    const scale = Math.min(1, SPLIT_RELAY_PHOTO_PX / Math.max(img.naturalWidth, img.naturalHeight));
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(img.naturalWidth * scale));
    canvas.height = Math.max(1, Math.round(img.naturalHeight * scale));
    canvas.getContext("2d").drawImage(img, 0, 0, canvas.width, canvas.height);
    const blob = await new Promise((ok) => canvas.toBlob(ok, "image/jpeg", 0.72));
    return new Uint8Array(await blob.arrayBuffer());
  } finally {
    if (typeof source !== "string") URL.revokeObjectURL(url);
  }
}

async function splitRelayAttachPhoto(rec, source) {
  const relay = splitRelayEnsure(rec);
  if (!relay || !source) return false;
  const photo = await splitRelaySealBytes(relay, "photo", await splitRelayJpeg(source));
  // The box has to exist before a photo can hang off it.
  if (!relay.h) await splitRelaySync();
  const res = await splitRelayFetch("photo", { body: { id: relay.id, token: relay.token, photo } });
  if (!res.ok) return false;
  relay.photo = true;
  save();
  splitRelaySyncSoon(0);
  return true;
}

// Called by the share sheet: a photo stashed by a scan-to-split goes up once.
function splitRelayFlushPhoto(rec) {
  const source = splitRelayPendingPhoto.get(rec.id);
  if (!source || !rec.relay) return;
  splitRelayPendingPhoto.delete(rec.id);
  splitRelayAttachPhoto(rec, source).catch(() => {});
}

document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible" && typeof aesKey !== "undefined" && aesKey) splitRelayPoll().catch(() => {});
});

document.addEventListener("change", (e) => {
  const input = e.target;
  if (!(input instanceof HTMLInputElement) || input.id !== "split-relay-photo-input") return;
  const file = input.files && input.files[0];
  const rec = splitOutList().find((r) => r.id === input.dataset.id);
  if (!file || !rec) return;
  toast(tr("Attaching the receipt photo…"));
  splitRelayAttachPhoto(rec, file)
    .then((ok) => {
      toast(ok ? tr("Receipt photo attached") : tr("Couldn't attach the photo — check your connection"));
      if (ok && document.getElementById("split-share-body") && splitShare) splitRenderShare();
    })
    .catch(() => toast(tr("Couldn't attach the photo")));
});

// Settings → Preferences. Off stops NEW bills from getting a mailbox; bills
// already shared keep theirs, because their links already carry the key.
document.addEventListener("change", (e) => {
  if (!(e.target instanceof HTMLInputElement) || e.target.id !== "pref-split-relay") return;
  splitState().relayOff = !e.target.checked;
  save();
  toast(e.target.checked ? tr("Split payments will be tracked") : tr("New splits use links only"));
});

/* ---------- "they've paid" while Duitful is closed ----------
   The phone's own background check (DuitfulKit.relayWatch: WorkManager on
   Android, BGAppRefreshTask on iPhone) needs the open bills' mailbox ids and
   keys, their titles and the names, because it runs without the passcode.
   That list, and nothing else, leaves the vault: kept encrypted by the
   Android Keystore or in the iPhone's Keychain, only for bills where someone
   still owes, and wiped when the switch is off. Duitful's server learns
   nothing new: it still only sees mailbox ids and ciphertext. */

let splitRelayWatchSent = "";
let splitRelayAskedPermission = false;

function splitRelayWatchList() {
  const s = splitState();
  if (s.relayOff || s.relayNotifyOff) return [];
  return splitRelayOwned()
    .map((rec) => ({ rec, open: rec.people.filter((p) => p.status === "open" && splitPersonRemaining(p) > 0) }))
    .filter((x) => x.open.length)
    .map(({ rec, open }) => ({
      id: rec.relay.id,
      key: rec.relay.key,
      ti: rec.title,
      p: Object.fromEntries(open.map((p) => [p.id, p.name])),
    }));
}

async function splitRelayWatchSync() {
  const plugin = typeof duitfulKit === "function" ? duitfulKit("relayWatch") : null;
  if (!plugin) return false;
  const boxes = splitRelayWatchList();
  const seen = splitRelayOwned().flatMap((r) => r.relay.seen).slice(-400);
  const lang = window.I18N ? I18N.lang : "en";
  const sig = splitRelayHash(JSON.stringify({ boxes, n: seen.length, lang }));
  if (sig === splitRelayWatchSent) return false;
  // The first bill worth watching is the moment "allow notifications?" makes
  // sense — never on first launch, before anyone has split anything.
  if (boxes.length && !splitRelayAskedPermission) {
    splitRelayAskedPermission = true;
    const LN = window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.LocalNotifications;
    try {
      if (LN && (await LN.checkPermissions()).display !== "granted") await LN.requestPermissions();
    } catch {}
  }
  // The background check posts "says they paid" without the app, so it
  // carries the words in the app's language.
  const strings = {
    paid: tr("{who} says they paid {a}"),
    someone: tr("Someone"),
    bill: tr("Split bill"),
    confirm: tr("{title} · Open Duitful to confirm"),
    channel: tr("Split payments"),
    channelText: tr("When someone says they've paid a bill you split."),
  };
  await plugin.relayWatch({ boxes, seen, on: boxes.length > 0, strings });
  splitRelayWatchSent = sig;
  return true;
}

// Settings → Preferences.
document.addEventListener("change", (e) => {
  if (!(e.target instanceof HTMLInputElement) || e.target.id !== "pref-split-notify") return;
  splitState().relayNotifyOff = !e.target.checked;
  save();
  splitRelayWatchSync().catch(() => {});
  toast(e.target.checked ? tr("You'll be told when someone says they've paid") : tr("No payment notifications"));
});

// Leaving the app is when the background check takes over.
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "hidden") splitRelayWatchSync().catch(() => {});
});

// "I paid the whole bill": the category only matters when it's on.
document.addEventListener("change", (e) => {
  if (!(e.target instanceof HTMLInputElement) || e.target.name !== "logPaid") return;
  if (!e.target.closest("#split-compose-body") || !splitCompose) return;
  splitCompose.logPaid = e.target.checked;
  const cat = document.querySelector("#split-compose-body .split-paid-cat");
  if (cat) cat.hidden = !e.target.checked;
  if (typeof splitUpdateComposeHint === "function") splitUpdateComposeHint();
});

/* ---------- tick what you had: the payer's side ---------- */

// One friend's ticks, from their event. Their latest submission wins; an
// empty list takes them back out (they opened the wrong bill).
function splitPickApply(rec, o) {
  const pick = rec.pick;
  if (!pick || pick.done) return false;
  const k = typeof o.k === "string" && SPLIT_PICK_KEY_RX.test(o.k) ? o.k : "";
  if (!k) return false;
  const at = Math.max(0, Number(o.at) || Date.now());
  const prev = pick.picks[k];
  if (prev && prev.at > at) return false;
  const it = [...new Set((Array.isArray(o.it) ? o.it : []).map(Number)
    .filter((i) => Number.isInteger(i) && i >= 0 && i < pick.items.length))];
  if (!it.length) { delete pick.picks[k]; return true; }
  pick.picks[k] = { n: splitText(o.fr, SPLIT_NAME_MAX) || "Someone", it, at };
  return true;
}

// The live split: everyone who has ticked, plus you. Unclaimed items fall
// to you (splitComputeItems gives an untouched item to the first person),
// or, with `shareUnclaimed`, are shared by everyone at the table.
function splitPickCompute(rec, { shareUnclaimed = false } = {}) {
  const pick = rec.pick;
  const entries = Object.entries(pick ? pick.picks : {});
  const people = [{ key: SPLIT_YOU_KEY, name: "You" }, ...entries.map(([k, v]) => ({ key: k, name: v.n }))];
  const all = people.map((p) => p.key);
  const unclaimed = [];
  const items = (pick ? pick.items : []).map((it, i) => {
    let who = entries.filter(([, v]) => v.it.includes(i)).map(([k]) => k);
    if (pick.mine.includes(i)) who.unshift(SPLIT_YOU_KEY);
    if (!who.length) { unclaimed.push(i); if (shareUnclaimed) who = all.slice(); }
    return { name: it.n, price: it.p, who };
  });
  const calc = splitComputeItems({ people, items, charges: pick ? pick.charges : 0, chargesMode: pick ? pick.cm : "equal" });
  return { calc, unclaimed, ticked: entries.length };
}

function splitPickAvailable() {
  return !splitState().relayOff && !!(globalThis.crypto && crypto.subtle);
}

// From the by-item composer: the items become the bill, one link goes out.
function splitPickStart() {
  const c = splitCompose;
  if (!c) return;
  splitComposeSync();
  splitSaveMeOnce(c);
  const items = (c.items || []).filter((it) => Number(it.price) > 0)
    .map((it) => ({ n: splitText(it.name, SPLIT_ITEM_NAME_MAX) || "Item", p: splitRound2(it.price) }));
  if (!items.length) { toast(tr("Add the items first (or scan the receipt), then send it for ticking.")); return; }
  if (!splitPickAvailable()) { toast(tr("Ticking needs split tracking on (Settings → Preferences).")); return; }
  // What you ticked only for yourself stays yours; the rest is up for grabs.
  const mine = (c.items || []).map((it, i) => (Array.isArray(it.who) && it.who.length === 1 && it.who[0] === SPLIT_YOU_KEY ? i : -1)).filter((i) => i >= 0);
  const total = splitRound2(items.reduce((sum, it) => sum + it.p, 0) + (Number(c.charges) || 0));
  const record = coerceSplitOut({
    id: uid(),
    kind: "split",
    title: c.title || "Bill",
    date: c.date,
    note: c.note,
    total,
    expenseId: c.expenseId,
    people: [],
    pick: { items, charges: c.charges || 0, cm: c.chargesMode, mine, picks: {}, done: false },
  });
  splitOutList().push(record);
  splitLogPaidBill(c, record);
  if (c.photo) splitRelayPendingPhoto.set(record.id, c.photo);
  splitRelayEnsure(record);
  save();
  splitCloseDialog(splitComposeDialogEl());
  splitCompose = null;
  if (typeof renderAll === "function") renderAll();
  splitRelaySyncSoon(0);
  splitPickShare(record.id);
}

async function splitPickCode(rec) {
  const s = splitState();
  const payload = { v: SPLIT_VERSION, t: "pick", id: rec.id, ti: rec.title, d: rec.date, a: rec.total };
  const me = splitText(s.me, SPLIT_NAME_MAX);
  if (me) payload.fr = me;
  if (s.payToEnabled) {
    const rows = coerceSplitPayRows(s.payTo);
    if (rows.length) payload.pay = rows.map((r) => [r.label, r.value]);
  }
  const code = await splitEncodePayload(payload);
  const relay = splitRelayEnsure(rec);
  return relay ? `${code}${SPLIT_RELAY_SEP}${relay.id}${relay.key}` : code;
}

async function splitPickShare(recId) {
  const rec = splitOutList().find((r) => r.id === recId);
  if (!rec || !rec.pick) return;
  splitRelayFlushPhoto(rec);
  const link = splitShareLink(await splitPickCode(rec));
  const me = splitText(splitState().me, SPLIT_NAME_MAX);
  const text = `${me ? tr("{who} paid for {what} ({a}).", { who: me, what: rec.title, a: fmtMoney(rec.total) }) : `${rec.title} (${fmtMoney(rec.total)}).`} ${tr("Tick what you had and your share works itself out:")}\n${link}`;
  if (navigator.share) {
    try { await navigator.share({ title: tr("Tick what you had: {what}", { what: rec.title }), text }); return; }
    catch (err) { if (err && err.name === "AbortError") return; }
  }
  const ok = await splitCopyText(text);
  toast(ok ? tr("Link copied — paste it in the group chat") : tr("Couldn't copy the link"));
}

// "Done": every ticker becomes an ordinary request for exactly their share.
function splitPickFinish(recId, { shareUnclaimed = false } = {}) {
  const rec = splitOutList().find((r) => r.id === recId);
  if (!rec || !rec.pick || rec.pick.done) return null;
  const { calc } = splitPickCompute(rec, { shareUnclaimed });
  const owing = calc.people.slice(1).filter((p) => p.amount > 0);
  if (!owing.length) { toast(tr("Nobody has ticked anything yet.")); return null; }
  rec.people = owing.map((p) => coerceSplitPerson({
    id: splitShortId(),
    name: p.name,
    amount: p.amount,
    note: p.note,
    status: "open",
    repayments: [],
    pk: p.key,
  }));
  rec.pick.done = true;
  for (const p of rec.people) splitRememberName(p.name);
  save();
  if (typeof renderAll === "function") renderAll();
  // The box now carries everyone's line; each friend's page finds theirs by
  // the key it ticked with and turns into a normal "pay me" page.
  splitRelaySyncSoon(0);
  toast(`${trn(owing.length, "{n} request ready", "{n} requests ready")} · ${tr("your share {a}", { a: fmtMoney(calc.people[0].amount) })}`);
  return rec;
}

function splitPickCardHtml(rec) {
  const { calc, unclaimed, ticked } = splitPickCompute(rec);
  const claimed = splitRound2(calc.people.slice(1).reduce((sum, p) => sum + p.amount, 0));
  const unclaimedSum = splitRound2(unclaimed.reduce((sum, i) => sum + rec.pick.items[i].p, 0));
  const rows = calc.people.slice(1).map((p) =>
    `<li><span>${escapeHtml(p.name)}</span><span>${escapeHtml(fmtMoney(p.amount))}</span></li>`).join("");
  return `
    <div class="split-bill split-pick" data-id="${rec.id}">
      <div class="top-row">
        <span class="split-name">${escapeHtml(rec.title)}</span>
        <span class="split-amount">${escapeHtml(fmtMoney(rec.total))}</span>
      </div>
      <p class="hint">${ticked
        ? `${trn(ticked, "{n} person has ticked", "{n} people have ticked")} · ${tr("{a} claimed", { a: escapeHtml(fmtMoney(claimed)) })}`
        : tr("Waiting for ticks — send the link to the group")}${unclaimed.length ? ` · ${trn(unclaimed.length, "{n} item unclaimed ({a})", "{n} items unclaimed ({a})", { a: escapeHtml(fmtMoney(unclaimedSum)) })}` : ""}</p>
      ${rows ? `<ul class="split-pick-list">${rows}</ul>` : ""}
      <div class="split-actions">
        <button type="button" class="ghost" data-action="split-pick-share" data-id="${rec.id}">Send link</button>
        <button type="button" class="ghost" data-action="split-pick-refresh" data-id="${rec.id}">Refresh</button>
        ${ticked ? `<button type="button" class="primary" data-action="split-pick-done" data-id="${rec.id}">Done — send requests</button>` : ""}
      </div>
    </div>`;
}

// Unclaimed items are the one real choice at the end: they are yours, or
// everyone shares them.
async function splitPickDone(recId) {
  const rec = splitOutList().find((r) => r.id === recId);
  if (!rec || !rec.pick) return;
  await splitRelayPoll({ force: true }).catch(() => 0);
  const { unclaimed } = splitPickCompute(rec);
  let shareUnclaimed = false;
  if (unclaimed.length) {
    const sum = splitRound2(unclaimed.reduce((s2, i) => s2 + rec.pick.items[i].p, 0));
    // Not choosing "I'll pay" (Everyone shares, Back, a tap outside) shares
    // them, as Cancel did in the old pop-up.
    shareUnclaimed = !(await duitfulConfirm(
      `${trn(unclaimed.length, "{n} item ({a}) nobody ticked.", "{n} items ({a}) nobody ticked.", { a: fmtMoney(sum) })}\n\n${tr("Who pays for them?")}`,
      { ok: tr("I'll pay"), cancel: tr("Everyone shares") },
    ));
  }
  const done = splitPickFinish(recId, { shareUnclaimed });
  if (done) splitOpenShare(done.id, 0);
}

// "Says they paid" is posted in the words last sent: send them again in the new language.
window.addEventListener("duitful:lang", () => { splitRelayWatchSync().catch(() => {}); });
