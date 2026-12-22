// POST /api/admin/ops/?op=intake-ingest
//
// Where the Android and iOS apps send a crash report the person agreed to, and
// what they wrote under Send feedback. Public on purpose (the app has no key),
// so the shapes are fixed, the text is scrubbed again, and a day's total is
// capped.
//
// Body: { id, p, v, os?, k: "crash", type, reason, frames, screen? }
//       { id, p, v, os?, k: "feedback", topic, text }
//       { id, forget: true }        take this ID off every crash it sent
//   id  random intake ID made on the phone, 32 hex. Not the usage-count ID and
//       not the purchase ID. It is only used to count how many people a crash
//       hits. Feedback comes with a one-time ID, which is not kept with it.
//
// No IP address is stored.

const crypto = require("crypto");
const { store, keys, putItem, dayOf } = require("../intake/store.js");
const { REASONS, SCREENS, TYPE_RE, cleanFrames, fingerprint } = require("../intake/crash-shape.js");
const { scrubText } = require("../intake/scrub.js");

const ID_RE = /^[a-f0-9]{32}$/;
const VER_RE = /^[0-9A-Za-z.+_-]{1,24}$/;
const OS_RE = /^\d{1,3}(?:\.\d{1,3}){0,2}$/;
const TOPICS = ["bug", "idea", "question"];
const MAX_BODY = 16 * 1024;
const MAX_TEXT = 2000;
const PER_ID_PER_DAY = 20;
const PER_DAY = 1000;

function send(res, status, body) {
  res.setHeader("Cache-Control", "no-store");
  res.status(status).json(body);
}

function readBody(req) {
  let b = req.body;
  if (typeof b === "string") {
    if (b.length > MAX_BODY) return null;
    try { b = JSON.parse(b); } catch (_) { return null; }
  }
  if (!b || typeof b !== "object" || Array.isArray(b)) return null;
  return JSON.stringify(b).length > MAX_BODY ? null : b;
}

async function count(kv, key) {
  const n = await kv.incrby(key, 1);
  if (n === 1) await kv.expire(key, 2 * 24 * 60 * 60);
  return n;
}

module.exports = async function handler(req, res) {
  if (req.method !== "POST") return send(res, 405, { error: "method" });
  const kv = store();
  if (!kv) return send(res, 503, { error: "unavailable" });
  const body = readBody(req);
  if (!body) return send(res, 400, { error: "body" });
  const id = typeof body.id === "string" ? body.id : "";
  if (!ID_RE.test(id)) return send(res, 400, { error: "id" });

  const day = dayOf(Date.now());
  if (body.forget === true) {
    const items = Object.keys((await kv.hgetall(keys.index)) || {}).filter((i) => i.startsWith("crash-"));
    if (items.length) {
      const p = kv.pipeline();
      for (const i of items) p.srem(keys.users(i), id);
      await p.exec();
    }
    return send(res, 200, { ok: true, forgotten: true });
  }

  if (body.p !== "android" && body.p !== "ios") return send(res, 400, { error: "platform" });
  const version = typeof body.v === "string" && VER_RE.test(body.v) ? body.v : "unknown";
  const os = typeof body.os === "string" && OS_RE.test(body.os) ? body.os : "";
  const add = [`p=${body.p}`, `v=${version}`];
  if (os) add.push(`os=${body.p} ${os}`);

  let item;
  if (body.k === "crash") {
    if (typeof body.type !== "string" || !TYPE_RE.test(body.type)) return send(res, 400, { error: "type" });
    const reason = REASONS.includes(body.reason) ? body.reason : "other";
    const frames = cleanFrames(body.frames);
    if (!frames.length) return send(res, 400, { error: "frames" });
    const screen = SCREENS.includes(body.screen) ? body.screen : "unknown";
    add.push(`s=${screen}`);
    const own = frames.find((f) => f.includes("(package:duitful/")) || frames[0];
    item = {
      id: `crash-${fingerprint({ type: body.type, reason, frames })}`,
      record: {
        source: "app", kind: "crash", type: body.type, reason, frames,
        title: `${body.type} (${reason}) in ${own.split(" (")[0]}`, first: day,
      },
      user: id,
    };
  } else if (body.k === "feedback") {
    const topic = TOPICS.includes(body.topic) ? body.topic : "question";
    const text = scrubText(body.text, MAX_TEXT);
    if (text.length < 3) return send(res, 400, { error: "text" });
    item = {
      // The same text from a double tap or a retry lands on the same item. The
      // app sends feedback under a one-time ID, so the ID can't tell.
      id: `fb-${crypto.createHash("sha256").update(`${day}\n${text}`).digest("hex").slice(0, 12)}`,
      record: { source: "app", kind: "feedback", topic, text, title: scrubText(text.split("\n")[0], 80), first: day },
      user: "",
    };
  } else {
    return send(res, 400, { error: "kind" });
  }

  if ((await count(kv, keys.rate(day, id))) > PER_ID_PER_DAY) return send(res, 429, { error: "rate" });
  if ((await count(kv, keys.rate(day))) > PER_DAY) return send(res, 429, { error: "rate" });

  await putItem(kv, item.id, item.record, { day, add, user: item.user });
  return send(res, 200, { ok: true });
};
