// GET /api/admin/ops/?op=usage-weekly
//
// Once a week (vercel.json crons, Monday about 7 AM Malaysia time) this emails
// the owner what the usage page says: the plain-words summary from
// tools/usage/summary.js and the week's main numbers, as plain text. It is how
// a weekly read of the counts can happen without anyone holding the admin key.
//
// Who may call it: Vercel's cron (Authorization: Bearer $CRON_SECRET) or
// anyone with x-admin-key. Where it goes: OWNER_NOTIFY_EMAIL only. With that
// unset it sends nothing and says so. It sends at most once per Malaysia
// week, so a repeated call can't flood the inbox; x-admin-key with &force=1
// sends again (a test).

const crypto = require("crypto");
const { store, dayOf, dayShift } = require("../usage/store.js");
const { computeStats, requireAdmin } = require("./usage-stats.js");
const { summarize } = require("../../../tools/usage/summary.js");
const { sendEmail } = require("../email.js");

const SENT_TTL_S = 8 * 24 * 60 * 60;

function fromCron(req) {
  const secret = process.env.CRON_SECRET;
  const auth = req.headers.authorization;
  if (!secret || typeof auth !== "string") return false;
  const a = Buffer.from(auth);
  const b = Buffer.from(`Bearer ${secret}`);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

const sum = (xs) => xs.reduce((a, b) => a + b, 0);

// The email's text. Plain lines, so a person and a reader script both take it in.
function weeklyText(stats) {
  const week = stats.days.slice(-7);
  const total = (k) => sum(week.map((d) => d.counts[k] || 0));
  const f = {};
  for (const row of stats.funnel) f[row.key] = row.installs;
  const s = summarize(stats);
  const lines = [
    `Duitful 2.0 usage, week to ${stats.today} (Malaysia time)`,
    "",
    "WHAT IT MEANS",
    ...s.lines.map((l) => `- ${l.text}`),
    "",
    "THIS WEEK",
    `New installs: ${sum(week.map((d) => d.new))}`,
    `Average active a day: ${week.length ? Math.round(sum(week.map((d) => d.active)) / week.length) : 0}`,
    `Entries logged: ${total("entry_logged")}`,
    `Debts added: ${total("debt_added")}`,
    `Kira questions: ${total("kira_ask")}`,
    `Receipt scans: ${total("scan_done")}`,
    `Offers seen: ${total("paywall_open")}`,
    `Trials started: ${total("trial_start")}`,
    `Purchases: ${total("purchase_done")}`,
    `Android active days: ${total("platform=android")}, iOS: ${total("platform=ios")}`,
    "",
    "SINCE COUNTING STARTED (installs)",
    `Opened the app: ${f.first_open || 0}`,
    `Tapped Get started: ${f["start_choice|choice=start"] || 0}`,
    `Finished setup: ${f.setup_done || 0}`,
    `Stopped coming back (${stats.goneAfterDays}+ days): ${stats.gone.total} of ${stats.gone.installs}`,
    "",
    s.caveat,
    "Full detail: https://duitful.app/tools/usage/",
  ];
  return { subject: `Duitful weekly usage, week to ${stats.today}`, text: lines.join("\n") };
}

async function handler(req, res) {
  res.setHeader("Cache-Control", "no-store");
  const cron = fromCron(req);
  if (!cron && !requireAdmin(req, res)) return;
  if (req.method !== "GET") { res.status(405).json({ error: "method" }); return; }
  const to = process.env.OWNER_NOTIFY_EMAIL;
  if (!to) { res.status(200).json({ sent: false, reason: "OWNER_NOTIFY_EMAIL not set" }); return; }
  const kv = store();
  if (!kv) { res.status(503).json({ error: "KV not configured" }); return; }

  // One email per Malaysia week, keyed by that week's Monday.
  const today = dayOf(Date.now());
  const dow = (new Date(`${today}T00:00:00Z`).getUTCDay() + 6) % 7; // Monday 0
  const sentKey = `usage:weekly-sent:${dayShift(today, -dow)}`;
  const force = !cron && req.query && req.query.force === "1";
  const n = await kv.incrby(sentKey, 1);
  await kv.expire(sentKey, SENT_TTL_S);
  if (n > 1 && !force) { res.status(200).json({ sent: false, reason: "already sent this week" }); return; }

  const stats = await computeStats(kv, 30);
  const { subject, text } = weeklyText(stats);
  const r = await sendEmail({ to, subject, text });
  res.status(200).json({ sent: !!r.sent, reason: r.reason });
}

module.exports = handler;
module.exports.weeklyText = weeklyText;
module.exports.fromCron = fromCron;
