// GET /api/admin/ops/?op=intake-collect
//
// Once a day (vercel.json crons, about 6 AM Malaysia time): reads Play's crash
// groups and reviews, App Store reviews and TestFlight notes into the inbox,
// then emails the owner what is new. A source with no key set is skipped; one
// that fails is named in the email and does not stop the others.
//
// Who may call it: Vercel's cron (Authorization: Bearer $CRON_SECRET) or
// x-admin-key. &mail=0 with the admin key collects without emailing. Email
// goes to OWNER_NOTIFY_EMAIL only, and only when there is something new or a
// source starts to fail, at most one a day from the cron.

const { store, keys, putItem, listItems, dayOf, dayShift, INTAKE_TTL_S } = require("../intake/store.js");
const google = require("../intake/google.js");
const apple = require("../intake/apple.js");
const { digest } = require("../intake/digest.js");
const { sendEmail } = require("../email.js");
const { requireAdmin } = require("./usage-stats.js");
const { fromCron } = require("./usage-weekly.js");

// The first run would otherwise mail every review ever written.
const REVIEW_DAYS = 30;

async function collect(kv, now) {
  const today = dayOf(now);
  const index = (await kv.hgetall(keys.index)) || {};
  const known = (id) => Object.prototype.hasOwnProperty.call(index, id);
  const jobs = {
    play_vitals: () => google.playVitals(now),
    play_review: () => google.playReviews(now),
    appstore_review: () => apple.appStoreReviews(now),
    testflight: () => apple.testFlight(now, known),
  };
  const report = {};
  for (const [source, job] of Object.entries(jobs)) {
    try {
      const got = await job();
      let kept = 0;
      for (const { id, at, day: given, record } of got) {
        const day = given || (Number.isFinite(at) ? dayOf(at) : today);
        if (day < dayShift(today, -REVIEW_DAYS)) continue;
        // A review or a tester note never changes unless its author edits it.
        // Keep the crash log already read for a known tester crash.
        if (source === "testflight" && known(id)) continue;
        await putItem(kv, id, record, { day });
        kept++;
      }
      report[source] = { ok: true, read: got.length, kept };
    } catch (e) {
      report[source] = { ok: false, notSetUp: !!e.notSetUp, error: String(e.message || "failed").slice(0, 120) };
      if (!e.notSetUp) console.warn(`intake ${source}: ${report[source].error}`);
    }
  }
  return report;
}

// New since the last email: never mailed, or a crash that has at least doubled
// since, or one that came back after it was marked done.
function isNew(x, mailed) {
  if (x.state === "ignored" || (x.state === "done" && !x.back)) return false;
  const before = Number(mailed[x.id] || 0);
  return !before || (x.kind !== "review" && x.kind !== "feedback" && x.count >= before * 2);
}

module.exports = async function handler(req, res) {
  res.setHeader("Cache-Control", "no-store");
  const cron = fromCron(req);
  if (!cron && !requireAdmin(req, res)) return;
  if (req.method !== "GET") { res.status(405).json({ error: "method" }); return; }
  const kv = store();
  if (!kv) { res.status(503).json({ error: "KV not configured" }); return; }

  const now = Date.now();
  const today = dayOf(now);
  const sources = await collect(kv, now);
  const answer = (mail) => res.status(200).json({ today, sources, mail });
  if (!cron && req.query && req.query.mail === "0") return answer({ sent: false, reason: "mail=0" });

  const to = process.env.OWNER_NOTIFY_EMAIL;
  if (!to) return answer({ sent: false, reason: "OWNER_NOTIFY_EMAIL not set" });
  const all = await listItems(kv, today);
  const mailed = (await kv.hgetall(keys.mailed)) || {};
  const items = all.filter((x) => isNew(x, mailed));
  const problems = Object.entries(sources).filter(([, r]) => !r.ok && !r.notSetUp).map(([source, r]) => ({ source, error: r.error }));
  // A source that keeps failing is named once, then only beside real news.
  const failing = problems.map((p) => `${p.source}: ${p.error}`).join("; ");
  const failedBefore = String(mailed["!failing"] || "");
  if (!items.length && (!failing || failing === failedBefore)) {
    if (failedBefore && !failing) await kv.hdel(keys.mailed, "!failing");
    return answer({ sent: false, reason: "nothing new" });
  }
  if (cron) {
    const n = await kv.incrby(`intake:sent:${today}`, 1);
    await kv.expire(`intake:sent:${today}`, 2 * 24 * 60 * 60);
    if (n > 1) return answer({ sent: false, reason: "already sent today" });
  }
  const open = all.filter((x) => x.state === "new" || x.state === "spec" || x.back).length;
  const r = await sendEmail({ to, ...digest({ today, items, problems, open }) });
  if (r.sent) {
    const seen = { "!failing": failing };
    for (const x of items) seen[x.id] = x.count;
    await kv.hset(keys.mailed, seen);
    await kv.expire(keys.mailed, INTAKE_TTL_S);
  }
  return answer({ sent: !!r.sent, reason: r.reason, items: items.length });
};
module.exports.collect = collect;
module.exports.isNew = isNew;
