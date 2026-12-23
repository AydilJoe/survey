// Checks the usage-count endpoints with the in-process store.
// Run: node tests/usage.test.mjs   (no packages needed)
import { createRequire } from "node:module";
process.env.USAGE_MEMORY = "1";
process.env.ADMIN_KEY = "test-admin-key";
delete process.env.KV_REST_API_URL;
const require = createRequire(import.meta.url);
const ops = require("../api/admin/ops.js");
const { dayOf, dayShift } = require("../api/_lib/usage/store.js");

let failed = 0;
const check = (name, ok, info = "") => {
  console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `  ${info}`}`);
  if (!ok) failed++;
};

function call(op, { method = "POST", body, headers = {}, query = {} } = {}) {
  return new Promise((resolve) => {
    const res = {
      code: 200, headers: {},
      setHeader(k, v) { this.headers[k] = v; },
      status(c) { this.code = c; return this; },
      json(b) { resolve({ code: this.code, body: b }); },
    };
    ops({ method, body, headers, query: { op, ...query } }, res);
  });
}

const A = "a".repeat(32);
const B = "b".repeat(32);
const today = dayOf(Date.now());

let r = await call("usage-ingest", { body: { id: "nope", p: "android", v: "2.0.0", e: [] } });
check("a bad install ID is refused", r.code === 400, JSON.stringify(r));

r = await call("usage-ingest", { method: "GET" });
check("GET is refused", r.code === 405);

r = await call("usage-ingest", { body: { id: A, p: "android", v: "2.0.0", e: [
  { n: "first_open", d: dayShift(today, -8) },
  { n: "setup_step_view", d: dayShift(today, -8), k: { step: "name" } },
  { n: "setup_step_done", d: dayShift(today, -8), k: { step: "name", a: "set", amount: "999" } },
  { n: "setup_step_view", d: dayShift(today, -8), k: { step: "income" } },
  { n: "made_up_event" },
  { n: "screen_open", d: dayShift(today, -8), k: { screen: "Ali's secret screen" } },
] } });
check("unknown events are dropped and the rest kept", r.code === 200 && r.body.kept === 5, JSON.stringify(r.body));

r = await call("usage-ingest", { body: { id: B, p: "ios", v: "2.0.0", e: [
  { n: "first_open", d: dayShift(today, -1) },
  { n: "setup_step_view", d: dayShift(today, -1), k: { step: "name" } },
  { n: "setup_step_done", d: dayShift(today, -1), k: { step: "name", a: "set" } },
  { n: "setup_done", d: dayShift(today, -1), k: { tier: "free" } },
  { n: "day_active", k: { tier: "free" } },
  { n: "paywall_open", k: { feature: "debts" } },
  { n: "entry_logged", k: { kind: "out" } },
  { n: "entry_logged", k: { kind: "out" } },
] } });
check("a second install is counted", r.code === 200 && r.body.kept === 8);

r = await call("usage-stats", { method: "GET", query: { days: "30" } });
check("stats need the admin key", r.code === 401);

r = await call("usage-stats", { method: "GET", headers: { "x-admin-key": "test-admin-key" }, query: { days: "30" } });
const s = r.body;
const byDay = Object.fromEntries(s.days.map((d) => [d.day, d]));
const funnel = Object.fromEntries(s.funnel.map((f) => [f.key, f.installs]));
check("stats answer", r.code === 200, JSON.stringify(r.body).slice(0, 200));
check("new installs land on the phone's day", byDay[dayShift(today, -8)].new === 1 && byDay[dayShift(today, -1)].new === 1);
check("today's counts add up", byDay[today].counts["entry_logged|kind=out"] === 2 && byDay[today].active === 1);
check("platform and version are counted per day", byDay[today].counts["platform=ios"] === 1 && byDay[today].counts["version=2.0.0"] === 1);
check("no stray property is stored", !JSON.stringify(s).includes("999") && !JSON.stringify(s).includes("secret"));
check("funnel counts installs, not taps", funnel["first_open"] === 2 && funnel["setup_step_view|step=name"] === 2
  && funnel["setup_step_view|step=income"] === 1 && funnel["setup_done"] === 1, JSON.stringify(funnel));
const cA = s.cohorts.find((c) => c.day === dayShift(today, -8));
const cB = s.cohorts.find((c) => c.day === dayShift(today, -1));
check("comebacks: A did not come back, B came back the next day", cA.day1 === 0 && cA.day7 === 0 && cB.day1 === 1, JSON.stringify(s.cohorts));
check("A counts as gone, last at the name step", s.gone.total === 1 && s.gone.byLastStep.name === 1, JSON.stringify(s.gone));

// Filters: A is Android 2.0.0, B is iPhone 2.0.0.
{
  const H = { "x-admin-key": "test-admin-key" };
  let s = await call("usage-stats", { method: "GET", headers: H, query: { days: "30", platform: "ios" } });
  const fi = Object.fromEntries(s.body.funnel.map((x) => [x.key, x.installs]));
  check("platform=ios counts only the iPhone install", s.code === 200 && fi.first_open === 1 && fi.setup_done === 1
    && s.body.filter.platform === "ios", JSON.stringify(fi));
  const yi = s.body.days.find((x) => x.day === dayShift(today, -1));
  check("filtered day counts come from that platform", yi && yi.counts.setup_done === 1 && yi.new === 1, JSON.stringify(yi));
  const ti = s.body.days.find((x) => x.day === today);
  check("filtered entries are the iPhone's", ti && ti.counts.entry_logged === 2, JSON.stringify(ti));
  s = await call("usage-stats", { method: "GET", headers: H, query: { days: "30", platform: "android" } });
  const fa = Object.fromEntries(s.body.funnel.map((x) => [x.key, x.installs]));
  check("platform=android leaves the iPhone out", fa.first_open === 1 && fa.setup_done === 0, JSON.stringify(fa));
  check("android day counts leave iPhone entries out", (s.body.days.find((x) => x.day === today)?.counts.entry_logged || 0) === 0);
  s = await call("usage-stats", { method: "GET", headers: H, query: { days: "30", version: "9.9.9" } });
  check("an unknown version matches nobody", s.body.funnel[0].installs === 0 && s.body.gone.installs === 0);
  s = await call("usage-stats", { method: "GET", headers: H, query: { days: "30" } });
  const sp = Object.fromEntries(s.body.split.map((x) => [x.platform, x]));
  check("the split shows one install on each platform", sp.android.installs === 1 && sp.ios.installs === 1
    && sp.ios.setupDone === 1 && sp.android.setupDone === 0, JSON.stringify(s.body.split));
  check("segments list both platforms and the version", s.body.segments.platforms.android === 1
    && s.body.segments.platforms.ios === 1 && s.body.segments.versions["2.0.0"] === 2, JSON.stringify(s.body.segments));
  const tday = s.body.days.find((x) => x.day === today);
  check("active per day is split by platform", tday.activeBy.ios === 1, JSON.stringify(tday));
  s = await call("usage-stats", { method: "GET", headers: H, query: { from: dayShift(today, -2), to: dayShift(today, -1) } });
  check("from and to pick those days only", s.body.days.length === 2 && s.body.from === dayShift(today, -2)
    && s.body.to === dayShift(today, -1), JSON.stringify([s.body.from, s.body.to, s.body.days.length]));
}

// Testers and store installs: C is TestFlight, D came from Google Play and is
// then marked as a test phone. A and B above send no label, like older apps.
{
  const H = { "x-admin-key": "test-admin-key" };
  const C = "c".repeat(32), D = "d".repeat(32), X = "e".repeat(32);
  const stats = async (query) => (await call("usage-stats", { method: "GET", headers: H, query: { days: "30", ...query } })).body;
  const todayOf = (b) => b.days.find((x) => x.day === today);
  await call("usage-ingest", { body: { id: C, p: "ios", v: "2.2.0", t: "test", e: [{ n: "first_open" }, { n: "kira_ask" }] } });
  await call("usage-ingest", { body: { id: D, p: "android", v: "2.2.0", t: "store", e: [{ n: "first_open" }, { n: "entry_logged", k: { kind: "out" } }] } });
  let b = await stats({ source: "store" });
  check("source=store counts only the Play install", b.gone.installs === 1 && todayOf(b).active === 1
    && todayOf(b).counts.entry_logged === 1 && !todayOf(b).counts.kira_ask, JSON.stringify(todayOf(b)));
  b = await stats({ source: "test" });
  check("source=test counts only TestFlight", b.gone.installs === 1 && todayOf(b).counts.kira_ask === 1
    && b.split.find((x) => x.platform === "ios").installs === 1 && b.split.find((x) => x.platform === "android").installs === 0, JSON.stringify(b.split));
  b = await stats({ source: "unknown" });
  check("installs with no label are kept apart", b.gone.installs === 2 && todayOf(b).counts.entry_logged === 2, JSON.stringify(todayOf(b)));
  b = await stats({ source: "test", platform: "android" });
  check("source and platform filter together", b.gone.installs === 0);
  b = await stats({});
  check("with no filter everybody counts", b.gone.installs === 4 && b.segments.sources.test === 1
    && b.segments.sources.store === 1 && b.segments.sources.unknown === 2 && b.segments.versions["2.2.0"] === 2, JSON.stringify(b.segments));
  await call("usage-ingest", { body: { id: D, p: "android", v: "2.2.0", t: "test", e: [{ n: "kira_ask" }] } });
  b = await stats({ source: "test" });
  check("a phone marked later moves to the testers", b.gone.installs === 2);
  await call("usage-ingest", { body: { id: X, p: "android", v: "2.2.0", t: "Ali|x", e: [{ n: "kira_ask" }] } });
  b = await stats({});
  check("any other label is ignored", b.segments.sources.unknown === 3 && !JSON.stringify(b).includes("Ali"));
  for (const id of [C, D, X]) await call("usage-ingest", { body: { id, forget: true } });
  b = await stats({});
  check("forget removes labelled installs too", b.gone.installs === 2);
}

r = await call("usage-ingest", { body: { id: A, forget: true } });
check("forget answers", r.code === 200 && r.body.forgotten === true);
r = await call("usage-stats", { method: "GET", headers: { "x-admin-key": "test-admin-key" } });
const f2 = Object.fromEntries(r.body.funnel.map((f) => [f.key, f.installs]));
check("after forget, A is gone from every list", f2["first_open"] === 1 && r.body.gone.installs === 1
  && r.body.days.find((d) => d.day === dayShift(today, -8)).new === 0, JSON.stringify(r.body.gone));

r = await call("usage-ingest", { body: { id: B, p: "ios", v: "2.0.0", e: new Array(51).fill({ n: "kira_ask" }) } });
check("more than 50 events in one send is refused", r.code === 400);

// The plain-words summary on the usage page.
const { summarize } = require("../tools/usage/summary.js");
check("stats carry what people ever did", s.reach && typeof s.reach.kira_ask === "number", JSON.stringify(s.reach));
let sum = summarize(s);
check("two installs: the summary waits", sum.ready === false && /Only 2 installs/.test(sum.lines[0].text), JSON.stringify(sum));
sum = summarize({ funnel: [], days: [], cohorts: [], gone: { total: 0, installs: 0, byLastStep: {} } });
check("no installs: the summary says so", sum.ready === false && /No installs/.test(sum.lines[0].text));
const big = {
  goneAfterDays: 7,
  funnel: [
    { key: "first_open", installs: 200 }, { key: "start_choice|choice=start", installs: 180 },
    { key: "setup_step_view|step=name", installs: 180 }, { key: "setup_step_done|step=name", installs: 170 },
    { key: "setup_step_view|step=income", installs: 170 }, { key: "setup_step_done|step=income", installs: 90 },
    { key: "setup_done", installs: 80 }, { key: "debt_added", installs: 30 }, { key: "entry_logged", installs: 60 },
    { key: "paywall_open", installs: 50 }, { key: "purchase_start", installs: 6 }, { key: "purchase_done", installs: 1 },
  ],
  reach: { kira_ask: 8, scan_done: 20, backup_made: 40, "purchase_done|product=pro": 1 },
  cohorts: [{ day: "2026-12-01", new: 100, day1: 20, day7: 5 }],
  gone: { total: 120, installs: 200, byLastStep: { name: 70, before_setup: 20, income: 30 } },
  days: [{ day: "2026-12-01", active: 50, new: 100, counts: { "paywall_open|feature=debts": 30, "paywall_open|feature=ocr": 5, "platform=android": 40, "platform=ios": 10 } }],
};
sum = summarize(big);
const all = sum.lines.map((l) => l.text).join(" | ");
check("enough installs: the summary speaks", sum.ready === true && sum.lines.length >= 5, all);
check("names the step people are lost at", /lost at the income step: 47%/.test(all), all);
check("says where the leavers stopped", /stopped right after the name step, so on the passcode step/.test(all), all);
check("comebacks in words", /20% of new installs open the app again the next day, and 5%/.test(all), all);
check("offers and the one hit most", /2% of those bought \(1 of 50\)/.test(all) && /more debts/.test(all), all);
check("the worst news comes first", sum.lines[0].tone === "bad", JSON.stringify(sum.lines[0]));
check("no number without a person behind it", !/NaN|undefined|Infinity/.test(all), all);
console.log("  summary: " + all);

// The weekly email (Vercel cron). No RESEND_API_KEY here, so nothing is sent.
process.env.CRON_SECRET = "test-cron-secret";
delete process.env.RESEND_API_KEY;
const cronAuth = { authorization: "Bearer test-cron-secret" };
r = await call("usage-weekly", { method: "GET" });
check("weekly: no key, no cron secret, refused", r.code === 401, JSON.stringify(r));
r = await call("usage-weekly", { method: "GET", headers: { authorization: "Bearer wrong" } });
check("weekly: a wrong cron secret is refused", r.code === 401, JSON.stringify(r));
delete process.env.OWNER_NOTIFY_EMAIL;
r = await call("usage-weekly", { method: "GET", headers: cronAuth });
check("weekly: with no owner address it sends nothing", r.code === 200 && r.body.sent === false && /OWNER_NOTIFY_EMAIL/.test(r.body.reason), JSON.stringify(r));
process.env.OWNER_NOTIFY_EMAIL = "owner@example.com";
r = await call("usage-weekly", { method: "GET", headers: cronAuth });
check("weekly: the cron gets as far as sending", r.code === 200 && /RESEND_API_KEY/.test(r.body.reason), JSON.stringify(r));
r = await call("usage-weekly", { method: "GET", headers: cronAuth });
check("weekly: a second call the same week sends nothing", r.body.reason === "already sent this week", JSON.stringify(r));
r = await call("usage-weekly", { method: "GET", headers: { "x-admin-key": "test-admin-key" }, query: { force: "1" } });
check("weekly: the admin key with force sends again", /RESEND_API_KEY/.test(r.body.reason), JSON.stringify(r));
const { weeklyText } = require("../api/_lib/admin/usage-weekly.js");
const wt = weeklyText(s);
check("weekly: the text leads with what it means", /WHAT IT MEANS\n- Only 2 installs/.test(wt.text) && /^Duitful weekly usage/.test(wt.subject), wt.text);
check("weekly: the text has the week's numbers", /New installs: \d+/.test(wt.text) && /Finished setup: \d+/.test(wt.text), wt.text);

if (failed) { console.log(`\n${failed} failed`); process.exit(1); }
console.log("\nall usage checks pass");
