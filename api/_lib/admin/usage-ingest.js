// POST /api/admin/ops/?op=usage-ingest
//
// Where the Android and iOS apps send their usage counts, and only after the
// person has seen the notice and left counting on. Public on purpose (the app
// has no key to send), so everything is checked against the allow-list in
// ../usage/events.js and anything else is dropped.
//
// Body: { id, p, v, t?, e: [{ n, d?, k? }] }  count events
//       { id, forget: true }                   remove this install ID
//   id  random install ID, 16-64 hex characters, made on the phone
//   p   "android" | "ios"
//   v   app version, e.g. "2.0.0"
//   t   "test" (TestFlight, or a phone marked as a tester's) | "store";
//       apps before 2.2 don't send it, and anything else is ignored
//   e   up to 50 events: n = name, d = the phone's day (YYYY-MM-DD, at most
//       30 days back), k = properties from the allow-list
//
// No IP address, amount or typed text is stored. See ../usage/store.js.

const { EVENTS, allKeys } = require("../usage/events.js");
const { store, keys, dayOf, dayShift, USAGE_TTL_S } = require("../usage/store.js");

const ID_RE = /^[a-f0-9]{16,64}$/;
const VER_RE = /^[0-9A-Za-z.+_-]{1,24}$/;
const DAY_RE = /^\d{4}-\d{2}-\d{2}$/;
const MAX_EVENTS = 50;
const MAX_BODY = 16 * 1024;
const PER_ID_PER_DAY = 600;

function send(res, status, body) {
  res.setHeader("Cache-Control", "no-store");
  res.status(status).json(body);
}

function readBody(req) {
  const b = req.body;
  if (b && typeof b === "object") return b;
  if (typeof b === "string" && b) {
    if (b.length > MAX_BODY) return null;
    try { return JSON.parse(b); } catch (_) { return null; }
  }
  return null;
}

// One event in, a clean { day, name, props } out, or null to drop it.
function clean(raw, today) {
  if (!raw || typeof raw !== "object") return null;
  const name = typeof raw.n === "string" ? raw.n : "";
  const allowed = Object.prototype.hasOwnProperty.call(EVENTS, name) ? EVENTS[name] : null;
  if (!allowed) return null;
  let day = today;
  if (typeof raw.d === "string" && DAY_RE.test(raw.d)) {
    if (raw.d <= dayShift(today, 1) && raw.d >= dayShift(today, -30)) day = raw.d;
  }
  const props = {};
  if (raw.k && typeof raw.k === "object") {
    for (const [k, values] of Object.entries(allowed)) {
      const v = raw.k[k];
      if (typeof v === "string" && values.includes(v)) props[k] = v;
    }
  }
  return { day, name, props };
}

async function forget(kv, id, today) {
  const p = kv.pipeline();
  for (const k of allKeys()) p.srem(keys.ever(k), id);
  for (let i = 0; i <= 121; i++) {
    const d = dayShift(today, -i);
    p.srem(keys.active(d), id);
    p.srem(keys.fresh(d), id);
  }
  p.hdel(keys.last, id);
  p.hdel(keys.step, id);
  p.hdel(keys.meta, id);
  await p.exec();
}

async function handler(req, res) {
  if (req.method !== "POST") return send(res, 405, { error: "method" });
  const kv = store();
  if (!kv) return send(res, 503, { error: "unavailable" });

  const body = readBody(req);
  if (!body || JSON.stringify(body).length > MAX_BODY) return send(res, 400, { error: "body" });
  const id = typeof body.id === "string" ? body.id : "";
  if (!ID_RE.test(id)) return send(res, 400, { error: "id" });

  const today = dayOf(Date.now());

  if (body.forget === true) {
    await forget(kv, id, today);
    return send(res, 200, { ok: true, forgotten: true });
  }

  if (body.p !== "android" && body.p !== "ios") return send(res, 400, { error: "platform" });
  const version = typeof body.v === "string" && VER_RE.test(body.v) ? body.v : "unknown";
  const source = body.t === "test" || body.t === "store" ? body.t : "";
  if (!Array.isArray(body.e) || body.e.length > MAX_EVENTS) return send(res, 400, { error: "events" });

  const events = body.e.map((e) => clean(e, today)).filter(Boolean);
  if (!events.length) return send(res, 200, { ok: true, kept: 0 });

  const used = await kv.incrby(keys.rate(today, id), events.length);
  if (used === events.length) await kv.expire(keys.rate(today, id), 2 * 24 * 60 * 60);
  if (used > PER_ID_PER_DAY) return send(res, 429, { error: "rate" });

  // Fold the batch first so each counter is one call.
  const counts = new Map();   // "day\0field" -> n
  const ever = new Set();     // counter keys this ID did
  const days = new Set();
  let lastDay = "";
  let lastStep = "";
  const bump = (day, field) => {
    const k = `${day}\0${field}`;
    counts.set(k, (counts.get(k) || 0) + 1);
  };
  const fresh = new Set();
  for (const { day, name, props } of events) {
    days.add(day);
    if (day > lastDay) lastDay = day;
    bump(day, name);
    ever.add(name);
    for (const [k, v] of Object.entries(props)) {
      bump(day, `${name}|${k}=${v}`);
      ever.add(`${name}|${k}=${v}`);
    }
    if (name === "first_open") fresh.add(day);
    if (name === "setup_step_done" && props.step) lastStep = props.step;
  }
  for (const day of days) {
    bump(day, `platform=${body.p}`);
    bump(day, `version=${version}`);
  }

  // The same counts again for this platform, version and source, so the usage
  // page can filter by them.
  const seg = `${body.p}|${version}${source ? "|" + source : ""}`;
  const p = kv.pipeline();
  for (const [k, n] of counts) {
    const [day, field] = k.split("\0");
    p.hincrby(keys.day(day), field, n);
    p.hincrby(keys.segDay(day, seg), field, n);
  }
  for (const day of days) {
    p.expire(keys.day(day), USAGE_TTL_S);
    p.expire(keys.segDay(day, seg), USAGE_TTL_S);
    p.sadd(keys.segs(day), seg);
    p.expire(keys.segs(day), USAGE_TTL_S);
    p.sadd(keys.active(day), id);
    p.expire(keys.active(day), USAGE_TTL_S);
  }
  for (const day of fresh) {
    p.sadd(keys.fresh(day), id);
    p.expire(keys.fresh(day), USAGE_TTL_S);
  }
  for (const k of ever) {
    p.sadd(keys.ever(k), id);
    p.expire(keys.ever(k), USAGE_TTL_S);
  }
  p.hset(keys.meta, { [id]: seg });
  p.expire(keys.meta, USAGE_TTL_S);
  p.hset(keys.last, { [id]: lastDay });
  p.expire(keys.last, USAGE_TTL_S);
  if (lastStep) {
    p.hset(keys.step, { [id]: lastStep });
    p.expire(keys.step, USAGE_TTL_S);
  }
  await p.exec();

  return send(res, 200, { ok: true, kept: events.length });
}

module.exports = handler;
module.exports.clean = clean;
