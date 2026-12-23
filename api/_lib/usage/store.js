// Storage for the native apps' usage counts (api/_lib/admin/usage-*.js).
//
// What is kept: counts per day, and which random install IDs did a counted
// thing. An install ID is made on the phone at first launch, is not the
// purchase ID, and is not tied to an account, a name, an email or an IP.
// No amounts, no typed text and no IP address reach this module.
//
// Upstash Redis through @vercel/kv when KV_REST_API_URL / KV_REST_API_TOKEN
// are set. Without them the ingest answers 503 and the app keeps its queue.
// USAGE_MEMORY=1 swaps in an in-process store for tests.
//
// Keys, all expiring USAGE_TTL_S after their last write:
//   usage:d:<day>        hash  "name" or "name|k=v" -> count that day
//   usage:a:<day>        set   install IDs seen that day
//   usage:n:<day>        set   install IDs whose first launch was that day
//   usage:e:<key>        set   install IDs that ever did "name" / "name|k=v"
//   usage:last           hash  install ID -> last day seen
//   usage:step           hash  install ID -> last setup step finished
//   usage:rl:<day>:<id>  events accepted from one ID that day (2 days)
//   usage:meta           hash  install ID -> segment it last sent: "platform|version",
//                        then "|test" or "|store" when the app says which
//   usage:s:<day>        set   segments that sent that day
//   usage:ds:<day>:<seg> hash  like usage:d:<day>, for one segment only

let kvModule = null;
try { kvModule = require("@vercel/kv"); } catch (_) { /* not installed */ }
const HAS_KV = !!(kvModule && process.env.KV_REST_API_URL && process.env.KV_REST_API_TOKEN);

const USAGE_TTL_S = 120 * 24 * 60 * 60; // 120 days

const keys = {
  day: (d) => `usage:d:${d}`,
  active: (d) => `usage:a:${d}`,
  fresh: (d) => `usage:n:${d}`,
  ever: (k) => `usage:e:${k}`,
  last: "usage:last",
  step: "usage:step",
  rate: (d, id) => `usage:rl:${d}:${id}`,
  meta: "usage:meta",
  segs: (d) => `usage:s:${d}`,
  segDay: (d, seg) => `usage:ds:${d}:${seg}`,
};

function memoryStore() {
  const m = new Map();
  const live = (k) => {
    const e = m.get(k);
    if (!e) return undefined;
    if (e.exp && e.exp < Date.now()) { m.delete(k); return undefined; }
    return e;
  };
  const hash = (k) => { const e = live(k) || { v: {}, exp: 0 }; m.set(k, e); return e; };
  const set = (k) => { const e = live(k) || { v: new Set(), exp: 0 }; m.set(k, e); return e; };
  const api = {
    async hincrby(k, f, n) { const e = hash(k); e.v[f] = (e.v[f] || 0) + n; return e.v[f]; },
    async hset(k, obj) { const e = hash(k); Object.assign(e.v, obj); return Object.keys(obj).length; },
    async hgetall(k) { const e = live(k); return e && Object.keys(e.v).length ? { ...e.v } : null; },
    async hdel(k, ...fs) { const e = live(k); if (e) fs.forEach((f) => delete e.v[f]); return fs.length; },
    async sadd(k, ...vs) { const e = set(k); vs.forEach((v) => e.v.add(v)); return vs.length; },
    async srem(k, ...vs) { const e = live(k); if (e) vs.forEach((v) => e.v.delete(v)); return vs.length; },
    async scard(k) { const e = live(k); return e ? e.v.size : 0; },
    async smembers(k) { const e = live(k); return e ? [...e.v] : []; },
    async expire(k, s) { const e = live(k); if (e) e.exp = Date.now() + s * 1000; return e ? 1 : 0; },
    async incrby(k, n) { const e = live(k) || { v: 0, exp: 0 }; e.v += n; m.set(k, e); return e.v; },
  };
  // A pipeline that queues calls and runs them in order, like Upstash's.
  api.pipeline = () => {
    const q = [];
    const p = new Proxy({}, {
      get(_, name) {
        if (name === "exec") return async () => { const out = []; for (const [f, a] of q) out.push(await api[f](...a)); return out; };
        return (...a) => { q.push([name, a]); return p; };
      },
    });
    return p;
  };
  return api;
}

let memory = null;
function store() {
  if (HAS_KV) return kvModule.kv;
  if (process.env.USAGE_MEMORY === "1") return memory || (memory = memoryStore());
  return null;
}

// Days are Malaysia time (UTC+8), the app's home market.
function dayOf(ms) {
  return new Date(ms + 8 * 60 * 60 * 1000).toISOString().slice(0, 10);
}

function dayShift(day, n) {
  const t = Date.parse(`${day}T00:00:00Z`) + n * 24 * 60 * 60 * 1000;
  return new Date(t).toISOString().slice(0, 10);
}

module.exports = { store, keys, dayOf, dayShift, HAS_KV, USAGE_TTL_S };
