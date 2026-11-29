// POST /api/ai?op=feedback — the in-app "tell me what went wrong" form.
//
// Shown when someone rates Duitful 3 stars or lower. The words they type are
// emailed to the owner (Resend) and nothing else is kept: no database row, no
// log line, no device id. The email carries only what the person chose to
// write, their star rating, the app version, the platform and the language.
// The reply address is added only if the person typed one.
//
// Not part of the AI quota or entitlement, so it never touches ai_* usage keys.

const { store } = require("./kv");
const { clientIpHash, rateLimit, send, readBody } = require("./auth");
const { sendEmail, ownerNotifyAddress, escapeHtml } = require("../email");

const MESSAGE_MAX = 2000;
const CONTACT_MAX = 120;
const EMAIL_RE = /^[^\s@<>"']+@[^\s@<>"']+\.[^\s@<>"']{2,}$/;
const PLATFORMS = new Set(["ios", "android", "web"]);

function clean(v, max) {
  return typeof v === "string" ? v.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, "").trim().slice(0, max) : "";
}

async function handleFeedback(req, res) {
  if (req.method !== "POST") return send(res, 405, { error: "method" });
  const body = readBody(req);
  if (!body || typeof body !== "object") return send(res, 400, { error: "bad-request" });

  const rating = Number(body.rating);
  const message = clean(body.message, MESSAGE_MAX);
  const contact = clean(body.contact, CONTACT_MAX);
  if (!Number.isInteger(rating) || rating < 1 || rating > 3) return send(res, 400, { error: "rating" });
  if (message.length < 3) return send(res, 400, { error: "message" });
  if (contact && !EMAIL_RE.test(contact)) return send(res, 400, { error: "contact" });

  // A few messages per hour per network is plenty for a person and stops a
  // script from filling the owner's inbox.
  const kv = store();
  if (kv && !(await rateLimit(kv, "feedback", clientIpHash(req), 5, 3600))) {
    return send(res, 429, { error: "slow-down" });
  }

  const platform = PLATFORMS.has(body.platform) ? body.platform : "web";
  const version = clean(body.version, 20).replace(/[^0-9A-Za-z.\-]/g, "");
  const lang = clean(body.lang, 8).replace(/[^A-Za-z\-]/g, "");
  const stars = "★".repeat(rating) + "☆".repeat(5 - rating);

  const result = await sendEmail({
    to: ownerNotifyAddress(),
    replyTo: contact || undefined,
    subject: `Duitful feedback — ${rating}/5 (${platform} ${version || "?"})`,
    text: `${stars}  ${rating}/5\nPlatform: ${platform}  Version: ${version || "?"}  Language: ${lang || "?"}\nReply to: ${contact || "(none given)"}\n\n${message}\n`,
    html: `<div style="font-family:system-ui,sans-serif;max-width:520px;">
  <h2 style="font:500 18px/1.2 Georgia,serif;margin:0 0 8px;">Duitful feedback · ${rating}/5</h2>
  <p style="font-size:13px;color:#6b5e52;margin:0 0 12px;">${escapeHtml(stars)} · ${escapeHtml(platform)} · v${escapeHtml(version || "?")} · ${escapeHtml(lang || "?")} · reply to: ${escapeHtml(contact || "none given")}</p>
  <p style="font-size:15px;line-height:1.5;white-space:pre-wrap;margin:0;">${escapeHtml(message)}</p>
</div>`,
  });

  if (!result || !result.sent) return send(res, 503, { error: "not-sent" });
  return send(res, 200, { ok: true });
}

module.exports = { handleFeedback };
