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

r = await call("usage-ingest", { body: { id: A, forget: true } });
check("forget answers", r.code === 200 && r.body.forgotten === true);
r = await call("usage-stats", { method: "GET", headers: { "x-admin-key": "test-admin-key" } });
const f2 = Object.fromEntries(r.body.funnel.map((f) => [f.key, f.installs]));
check("after forget, A is gone from every list", f2["first_open"] === 1 && r.body.gone.installs === 1
  && r.body.days.find((d) => d.day === dayShift(today, -8)).new === 0, JSON.stringify(r.body.gone));

r = await call("usage-ingest", { body: { id: B, p: "ios", v: "2.0.0", e: new Array(51).fill({ n: "kira_ask" }) } });
check("more than 50 events in one send is refused", r.code === 400);

if (failed) { console.log(`\n${failed} failed`); process.exit(1); }
console.log("\nall usage checks pass");
