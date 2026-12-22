// GET  /api/admin/ops/?op=intake-list                    (x-admin-key)
//      the whole inbox, ranked, for tools/intake/.
// POST /api/admin/ops/?op=intake-list  { item, state }   (x-admin-key)
//      marks one item new, spec, done or ignored.

const { store, listItems, setState, dayOf } = require("../intake/store.js");
const { requireAdmin } = require("./usage-stats.js");

module.exports = async function handler(req, res) {
  res.setHeader("Cache-Control", "no-store");
  if (!requireAdmin(req, res)) return;
  const kv = store();
  if (!kv) { res.status(503).json({ error: "KV not configured" }); return; }
  const today = dayOf(Date.now());
  if (req.method === "GET") {
    res.status(200).json({ today, items: await listItems(kv, today) });
    return;
  }
  if (req.method === "POST") {
    let b = req.body;
    if (typeof b === "string") { try { b = JSON.parse(b); } catch (_) { b = null; } }
    const ok = b && typeof b.item === "string" && (await setState(kv, b.item, b.state, today));
    res.status(ok ? 200 : 400).json(ok ? { ok: true } : { error: "item or state" });
    return;
  }
  res.status(405).json({ error: "method" });
};
