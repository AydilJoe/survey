"use strict";
// GOOGLE_PLAY_SERVICE_ACCOUNT_JSON as pasted into Vercel. Accepts the key
// file's JSON as downloaded, and the usual paste accidents: wrapped in quotes,
// base64 of the file, or the private key's \n turned into real line breaks.
// Returns { sa } or { error: "missing" | "invalid-json" | "incomplete" }.
function readPlayServiceAccount(raw = process.env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON) {
  let s = String(raw || "").trim();
  if (!s) return { error: "missing" };
  if ((s.startsWith("'") && s.endsWith("'")) || (s.startsWith('"') && s.endsWith('"') && !s.startsWith('"{'))) {
    s = s.slice(1, -1).trim();
  }
  if (s.startsWith('"{')) {
    try { const inner = JSON.parse(s); if (typeof inner === "string") s = inner.trim(); } catch (_) {}
  }
  if (!s.startsWith("{")) {
    try {
      const dec = Buffer.from(s, "base64").toString("utf8").trim();
      if (dec.startsWith("{")) s = dec;
    } catch (_) {}
  }
  let sa = null;
  for (const text of [s, s.replace(/\r?\n/g, "\\n")]) {
    try { sa = JSON.parse(text); break; } catch (_) {}
  }
  if (!sa || typeof sa !== "object") return { error: "invalid-json" };
  if (typeof sa.private_key === "string") sa.private_key = sa.private_key.replace(/\\n/g, "\n");
  if (!sa.client_email || !sa.private_key) return { error: "incomplete" };
  return { sa };
}

module.exports = { readPlayServiceAccount };
