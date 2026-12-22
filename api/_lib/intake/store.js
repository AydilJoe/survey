// The intake inbox: crashes, feedback, store reviews and tester notes for the
// phone apps, in one place. Same Upstash store as the usage counts
// (../usage/store.js); USAGE_MEMORY=1 swaps in the in-process one for tests.
//
// This repository is public, so nothing here ever becomes a GitHub issue by
// itself. The inbox is read on tools/intake/ (admin key) and in the owner's
// daily email.
//
// Keys, all expiring INTAKE_TTL_S after their last write:
//   intake:index        hash  item ID -> last day it was seen
//   intake:r:<item>     hash  r -> the record (see ITEM below)
//   intake:c:<item>     hash  n, p=<platform>, v=<version>, os=<os>, s=<screen> -> count
//   intake:u:<item>     set   random intake IDs that sent this crash
//   intake:state        hash  item ID -> { s: new|spec|done|ignored, at }
//   intake:mailed       hash  item ID -> the count already emailed
//   intake:rl:<day>[:<id>]  reports accepted that day (2 days)
//
// ITEM: { source, kind, title, text?, frames?, type?, reason?, topic?, stars?,
//         first, count?, users?, versions?, os?, device?, link? }
//   source  app | play_vitals | play_review | appstore_review | testflight
//   kind    crash | hang | feedback | review

const { store, dayOf, dayShift } = require("../usage/store.js");

const INTAKE_DAYS = 120;
const INTAKE_TTL_S = INTAKE_DAYS * 24 * 60 * 60;
const STATES = ["new", "spec", "done", "ignored"];

const keys = {
  index: "intake:index",
  rec: (i) => `intake:r:${i}`,
  counts: (i) => `intake:c:${i}`,
  users: (i) => `intake:u:${i}`,
  state: "intake:state",
  mailed: "intake:mailed",
  rate: (d, id) => (id ? `intake:rl:${d}:${id}` : `intake:rl:${d}`),
};

const obj = (v) => {
  if (v && typeof v === "object") return v;
  try { const p = JSON.parse(v); return p && typeof p === "object" ? p : null; } catch (_) { return null; }
};

// Writes one item. `add` bumps counters by one report; without it the record's
// own count and users stand (the stores report totals, not single events).
async function putItem(kv, id, record, { day, add = null, user = "" } = {}) {
  const old = obj(((await kv.hgetall(keys.rec(id))) || {}).r);
  const p = kv.pipeline();
  p.hset(keys.rec(id), { r: { ...record, first: (old && old.first) || record.first || day } });
  p.expire(keys.rec(id), INTAKE_TTL_S);
  p.hset(keys.index, { [id]: day });
  p.expire(keys.index, INTAKE_TTL_S);
  if (add) {
    p.hincrby(keys.counts(id), "n", 1);
    for (const f of add) p.hincrby(keys.counts(id), f, 1);
    p.expire(keys.counts(id), INTAKE_TTL_S);
  }
  if (user) {
    p.sadd(keys.users(id), user);
    p.expire(keys.users(id), INTAKE_TTL_S);
  }
  await p.exec();
  return { fresh: !old };
}

// Worst first: crashes and hangs by people hit, then reports; then low-star
// reviews and bug reports; then the rest by newest.
function rank(a, b) {
  const tier = (x) => (x.kind === "crash" || x.kind === "hang" ? 0
    : (x.kind === "review" && x.stars <= 2) || x.topic === "bug" || x.source === "testflight" ? 1 : 2);
  return tier(a) - tier(b)
    || (tier(a) === 0 ? b.users - a.users || b.count - a.count : 0)
    || (a.last < b.last ? 1 : a.last > b.last ? -1 : 0)
    || (a.id < b.id ? -1 : 1);
}

// Every item kept, newest state included, ranked. Items not seen for
// INTAKE_DAYS leave the index here.
async function listItems(kv, today = dayOf(Date.now())) {
  const index = (await kv.hgetall(keys.index)) || {};
  const state = (await kv.hgetall(keys.state)) || {};
  const oldest = dayShift(today, -INTAKE_DAYS);
  const gone = Object.keys(index).filter((id) => String(index[id]) < oldest);
  if (gone.length) {
    await kv.hdel(keys.index, ...gone);
    await kv.hdel(keys.state, ...gone);
    await kv.hdel(keys.mailed, ...gone);
  }
  const ids = Object.keys(index).filter((id) => !gone.includes(id));
  if (!ids.length) return [];
  const p = kv.pipeline();
  for (const id of ids) { p.hgetall(keys.rec(id)); p.hgetall(keys.counts(id)); p.scard(keys.users(id)); }
  const got = await p.exec();
  const items = [];
  ids.forEach((id, i) => {
    const r = obj((got[i * 3] || {}).r);
    if (!r) return;
    const c = got[i * 3 + 1] || {};
    const under = (prefix) => Object.keys(c).filter((k) => k.startsWith(prefix))
      .sort((x, y) => c[y] - c[x]).map((k) => k.slice(prefix.length));
    const st = obj(state[id]) || { s: "new", at: "" };
    const last = String(index[id]);
    items.push({
      ...r,
      id,
      last,
      count: Number(c.n || r.count || 1),
      users: Number(got[i * 3 + 2] || r.users || 0),
      platforms: r.platforms || under("p="),
      versions: r.versions || under("v="),
      osVersions: r.osVersions || under("os="),
      screens: under("s="),
      state: st.s,
      // Marked done, then seen again on a later day.
      back: st.s === "done" && !!st.at && last > st.at,
    });
  });
  return items.sort(rank);
}

async function setState(kv, id, s, day) {
  const index = (await kv.hgetall(keys.index)) || {};
  if (!Object.prototype.hasOwnProperty.call(index, id) || !STATES.includes(s)) return false;
  await kv.hset(keys.state, { [id]: { s, at: day } });
  await kv.expire(keys.state, INTAKE_TTL_S);
  return true;
}

module.exports = { store, keys, dayOf, dayShift, putItem, listItems, setState, STATES, INTAKE_DAYS, INTAKE_TTL_S };
