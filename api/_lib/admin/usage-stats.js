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

async function handler(req, res) {
  res.setHeader("Cache-Control", "no-store");
  if (!requireAdmin(req, res)) return;
  if (req.method !== "GET") { res.status(405).json({ error: "method" }); return; }
  const kv = store();
  if (!kv) { res.status(503).json({ error: "KV not configured" }); return; }

  const n = Math.max(1, Math.min(120, Number((req.query && req.query.days) || 30) || 30));
  res.status(200).json(await computeStats(kv, n));
}

// The stats for the last n days, as the usage page and the weekly email read them.
async function computeStats(kv, n) {
  const today = dayOf(Date.now());
  const dayList = [];
  for (let i = n - 1; i >= 0; i--) dayList.push(dayShift(today, -i));

  // Days, plus a week past the window for the 7-day comebacks.
  const p = kv.pipeline();
  for (const d of dayList) {
    p.hgetall(keys.day(d));
    p.smembers(keys.active(d));
    p.smembers(keys.fresh(d));
  }
  const fk = funnelKeys();
  for (const k of fk) p.scard(keys.ever(k));
  for (const k of REACH_KEYS) p.scard(keys.ever(k));
  p.hgetall(keys.last);
  p.hgetall(keys.step);
  const out = await p.exec();

  const activeBy = {};
  const freshBy = {};
  const days = dayList.map((d, i) => {
    const counts = out[i * 3] || {};
    const active = out[i * 3 + 1] || [];
    const fresh = out[i * 3 + 2] || [];
    activeBy[d] = new Set(active);
    freshBy[d] = fresh;
    const num = {};
    for (const [k, v] of Object.entries(counts)) num[k] = Number(v) || 0;
    return { day: d, active: active.length, new: fresh.length, counts: num };
  });
  let at = dayList.length * 3;
  const funnel = fk.map((k) => ({ key: k, installs: Number(out[at++]) || 0 }));
  const reach = {};
  for (const k of REACH_KEYS) reach[k] = Number(out[at++]) || 0;
  const last = out[at++] || {};
  const step = out[at++] || {};

  // Comebacks: of the installs new on day D, how many were seen on D+1 / D+7.
  const cohorts = days.map(({ day }) => {
    const ids = freshBy[day];
    const back = (k) => {
      const d = dayShift(day, k);
      if (d > today) return null;
      const seen = activeBy[d];
      if (!seen) return null;
      return ids.filter((id) => seen.has(id)).length;
    };
    return { day, new: ids.length, day1: back(1), day7: back(7) };
  }).filter((c) => c.new > 0);

  // Stopped coming back: last seen GONE_AFTER_DAYS or more ago.
  const cutoff = dayShift(today, -GONE_AFTER_DAYS);
  const gone = { total: 0, installs: 0, byLastStep: {} };
  for (const [id, d] of Object.entries(last)) {
    gone.installs++;
    if (String(d) <= cutoff) {
      gone.total++;
      const s = step[id] || "before_setup";
      gone.byLastStep[s] = (gone.byLastStep[s] || 0) + 1;
    }
  }

  return { today, days, funnel, reach, cohorts, gone, goneAfterDays: GONE_AFTER_DAYS };
}

module.exports = handler;
module.exports.funnelKeys = funnelKeys;
module.exports.computeStats = computeStats;
module.exports.requireAdmin = requireAdmin;
