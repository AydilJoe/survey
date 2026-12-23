// GET /api/admin/ops/?op=usage-stats&days=30      (x-admin-key)
//
// What the usage page (tools/usage/) shows: per day, how many installs were
// active and new and what they did; the setup funnel; how many new installs
// came back after 1 and 7 days; and how many stopped coming back, by the last
// setup step they finished. Reads ../usage/store.js only.

const crypto = require("crypto");
const { SETUP_STEPS } = require("../usage/events.js");
const { store, keys, dayOf, dayShift } = require("../usage/store.js");

const GONE_AFTER_DAYS = 7;

function requireAdmin(req, res) {
  const adminKey = process.env.ADMIN_KEY;
  if (!adminKey) {
    res.status(500).json({ error: "ADMIN_KEY not configured on the server" });
    return false;
  }
  const given = req.headers["x-admin-key"];
  if (!given || typeof given !== "string") {
    res.status(401).json({ error: "Missing x-admin-key header" });
    return false;
  }
  const a = Buffer.from(given);
  const b = Buffer.from(adminKey);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
    res.status(403).json({ error: "Invalid admin key" });
    return false;
  }
  return true;
}

// The funnel's rows, in the order a new install meets them.
function funnelKeys() {
  const rows = ["first_open", "start_choice|choice=start", "start_choice|choice=restore_cloud",
    "start_choice|choice=restore_csv"];
  for (const s of SETUP_STEPS) rows.push(`setup_step_view|step=${s}`, `setup_step_done|step=${s}`);
  rows.push("setup_done", "day_active", "debt_added", "entry_logged", "paywall_open",
    "trial_start", "purchase_start", "purchase_done");
  return rows;
}

// Things a person can do once that the summary asks "how many ever did":
// installs, not taps, like the funnel.
const REACH_KEYS = ["kira_ask", "scan_done", "backup_made", "statement_import", "split_sent",
  "debt_paid_off", "goal_reached", "purchase_done|product=pro", "purchase_done|product=aiplus",
  "trial_start|product=pro", "trial_start|product=aiplus"];

const DAY_RE = /^\d{4}-\d{2}-\d{2}$/;
const MAX_DAYS = 120;

// Query filters: platform (android | ios), version (as the app sent it),
// source (test | store | unknown, for apps that don't say),
// and either days=N or from=YYYY-MM-DD&to=YYYY-MM-DD (at most 120 days).
function readFilters(q) {
  q = q || {};
  const platform = q.platform === "android" || q.platform === "ios" ? q.platform : "";
  const version = typeof q.version === "string" && /^[0-9A-Za-z.+_-]{1,24}$/.test(q.version) ? q.version : "";
  const source = ["test", "store", "unknown"].includes(q.source) ? q.source : "";
  const from = typeof q.from === "string" && DAY_RE.test(q.from) ? q.from : "";
  const to = typeof q.to === "string" && DAY_RE.test(q.to) ? q.to : "";
  const days = Math.max(1, Math.min(MAX_DAYS, Number(q.days || 30) || 30));
  return { platform, version, source, from, to, days };
}

async function handler(req, res) {
  res.setHeader("Cache-Control", "no-store");
  if (!requireAdmin(req, res)) return;
  if (req.method !== "GET") { res.status(405).json({ error: "method" }); return; }
  const kv = store();
  if (!kv) { res.status(503).json({ error: "KV not configured" }); return; }

  const f = readFilters(req.query);
  res.status(200).json(await computeStats(kv, f.days, f));
}

function dayRange(today, n, from, to) {
  let end = to && to <= today ? to : today;
  let start = from || dayShift(end, -(n - 1));
  if (start > end) [start, end] = [end, start];
  if (start < dayShift(end, -(MAX_DAYS - 1))) start = dayShift(end, -(MAX_DAYS - 1));
  const list = [];
  for (let d = start; d <= end; d = dayShift(d, 1)) list.push(d);
  return list;
}

const splitSeg = (seg) => {
  const [platform, version, source] = String(seg || "unknown|unknown").split("|");
  return { platform: platform || "unknown", version: version || "unknown", source: source || "unknown" };
};

// The stats for a range of days, as the usage page and the weekly email read
// them. opts: { platform, version, source, from, to } narrow it to some phones.
async function computeStats(kv, n, opts = {}) {
  const today = dayOf(Date.now());
  const platform = opts.platform || "";
  const version = opts.version || "";
  const source = opts.source || "";
  const filtered = !!(platform || version || source);
  const dayList = dayRange(today, n, opts.from || "", opts.to || "");
  // A week past the range, for the 7-day comebacks.
  const after = [];
  for (let i = 1; i <= 7; i++) {
    const d = dayShift(dayList[dayList.length - 1], i);
    if (d <= today) after.push(d);
  }

  const fk = funnelKeys();
  const p = kv.pipeline();
  for (const d of dayList) {
    p.hgetall(keys.day(d));
    p.smembers(keys.active(d));
    p.smembers(keys.fresh(d));
    p.smembers(keys.segs(d));
  }
  for (const d of after) p.smembers(keys.active(d));
  for (const k of fk) p.smembers(keys.ever(k));
  for (const k of REACH_KEYS) p.smembers(keys.ever(k));
  p.hgetall(keys.last);
  p.hgetall(keys.step);
  p.hgetall(keys.meta);
  const out = await p.exec();

  let at = 0;
  const raw = dayList.map((d) => {
    const r = { day: d, counts: out[at] || {}, active: out[at + 1] || [], fresh: out[at + 2] || [], segs: out[at + 3] || [] };
    at += 4;
    return r;
  });
  const activeBy = {};
  for (const r of raw) activeBy[r.day] = r.active;
  for (const d of after) activeBy[d] = out[at++] || [];
  const ever = {};
  for (const k of fk) ever[k] = out[at++] || [];
  for (const k of REACH_KEYS) ever[k] = out[at++] || [];
  const last = out[at++] || {};
  const step = out[at++] || {};
  const meta = out[at++] || {};

  const segOf = (id) => splitSeg(meta[id]);
  const matchSeg = (seg) => {
    const s = splitSeg(seg);
    return (!platform || s.platform === platform) && (!version || s.version === version)
      && (!source || s.source === source);
  };
  const keep = (id) => !filtered || matchSeg(meta[id]);
  const only = (ids) => ids.filter(keep);

  // Filtered day counts come from the per-segment hashes.
  const segCounts = {};
  if (filtered) {
    const q = kv.pipeline();
    const asked = [];
    for (const r of raw) for (const seg of r.segs) if (matchSeg(seg)) { q.hgetall(keys.segDay(r.day, seg)); asked.push(r.day); }
    const got = asked.length ? await q.exec() : [];
    asked.forEach((d, i) => {
      const into = segCounts[d] || (segCounts[d] = {});
      for (const [k, v] of Object.entries(got[i] || {})) into[k] = (into[k] || 0) + (Number(v) || 0);
    });
  }

  const days = raw.map((r) => {
    const num = {};
    const src = filtered ? segCounts[r.day] || {} : r.counts;
    for (const [k, v] of Object.entries(src)) num[k] = Number(v) || 0;
    const act = only(r.active);
    const byPlatform = { android: 0, ios: 0, unknown: 0 };
    for (const id of act) byPlatform[segOf(id).platform in byPlatform ? segOf(id).platform : "unknown"]++;
    return { day: r.day, active: act.length, new: only(r.fresh).length, activeBy: byPlatform, counts: num };
  });

  const funnel = fk.map((k) => ({ key: k, installs: only(ever[k]).length }));
  const reach = {};
  for (const k of REACH_KEYS) reach[k] = only(ever[k]).length;

  // Comebacks: of the installs new on day D, how many were seen on D+1 / D+7.
  const cohorts = raw.map((r) => {
    const ids = only(r.fresh);
    const back = (k) => {
      const d = dayShift(r.day, k);
      if (d > today || !activeBy[d]) return null;
      const seen = new Set(activeBy[d]);
      return ids.filter((id) => seen.has(id)).length;
    };
    return { day: r.day, new: ids.length, day1: back(1), day7: back(7) };
  }).filter((c) => c.new > 0);

  // Stopped coming back: last seen GONE_AFTER_DAYS or more ago.
  const cutoff = dayShift(today, -GONE_AFTER_DAYS);
  const gone = { total: 0, installs: 0, byLastStep: {} };
  for (const [id, d] of Object.entries(last)) {
    if (!keep(id)) continue;
    gone.installs++;
    if (String(d) <= cutoff) {
      gone.total++;
      const s = step[id] || "before_setup";
      gone.byLastStep[s] = (gone.byLastStep[s] || 0) + 1;
    }
  }

  // What can be filtered on, and Android beside iPhone for the same range.
  const segments = { platforms: {}, versions: {}, sources: { test: 0, store: 0, unknown: 0 } };
  for (const id of Object.keys(last)) {
    const s = segOf(id);
    segments.platforms[s.platform] = (segments.platforms[s.platform] || 0) + 1;
    segments.versions[s.version] = (segments.versions[s.version] || 0) + 1;
    segments.sources[s.source] = (segments.sources[s.source] || 0) + 1;
  }
  const inRange = new Set(raw.flatMap((r) => r.active));
  const newInRange = new Set(raw.flatMap((r) => r.fresh));
  const splitRow = (plat) => {
    const mine = (id) => segOf(id).platform === plat && (!version || segOf(id).version === version)
      && (!source || segOf(id).source === source);
    const cnt = (ids) => ids.filter(mine).length;
    const counted = Object.keys(last).filter(mine);
    return {
      platform: plat,
      installs: counted.length,
      active: [...inRange].filter(mine).length,
      new: [...newInRange].filter(mine).length,
      setupDone: cnt(ever.setup_done || []),
      debtAdded: cnt(ever.debt_added || []),
      entryLogged: cnt(ever.entry_logged || []),
      kira: cnt(ever.kira_ask || []),
      offers: cnt(ever.paywall_open || []),
      bought: cnt(ever.purchase_done || []),
      gone: counted.filter((id) => String(last[id]) <= cutoff).length,
    };
  };
  const split = [splitRow("android"), splitRow("ios")];

  return {
    today, from: dayList[0], to: dayList[dayList.length - 1],
    filter: { platform, version, source },
    days, funnel, reach, cohorts, gone, goneAfterDays: GONE_AFTER_DAYS,
    segments, split,
  };
}

module.exports = handler;
module.exports.funnelKeys = funnelKeys;
module.exports.computeStats = computeStats;
module.exports.requireAdmin = requireAdmin;
module.exports.readFilters = readFilters;
