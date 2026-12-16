// POST /api/ai?op=live       — Talk with Kira (live voice, 1.132.0): start a call.
// POST /api/ai?op=live-tick  — one more minute of the call in progress.
// `live` gives the phone a short-lived, single-use Gemini Live token for one
// spoken call with Kira. The real GEMINI_API_KEY never leaves the server: the
// phone opens the Live WebSocket with the ephemeral token, and the call's
// model, voice and Kira's instructions (with the phone's redacted summary)
// are locked into the token here.
// - Same tiers as ?op=run; charged by the minute from the `voice` bucket
//   (AI+ 15 a month, trial 5, Pro taste 0): the first minute on `live`, then
//   one per `live-tick` the phone sends each minute. The token runs out after
//   LIVE.maxMinutes or the minutes left, whichever is less. At 0 left: 429
//   { reason: "quota" }, and the app goes on with the phone's own voice.
// - Logs ZERO request bodies, summaries or audio. Audio goes phone <-> Google
//   directly and never passes through this server.

const { MODELS, LIVE } = require("./models");
const { store } = require("./kv");
const { clientIpHash, rateLimit, send, readBody } = require("./auth");
const { resolveRunContext } = require("./run");
const { validateInput } = require("./tasks/helpers");

const TOKENS_URL = "https://generativelanguage.googleapis.com/v1beta/auth_tokens";

const INPUT = {
  lang: { type: "string", max: 12 },
  summary: { type: "string", required: true, max: 2400 },
  history: { type: "string[]", maxItems: 10, maxItemLen: 260 },
};

function langName(lang) {
  if (lang === "ms") return "Bahasa Melayu (natural Malaysian Malay)";
  if (lang === "zh") return "Simplified Chinese (Mandarin)";
  return "plain, friendly English";
}

// Kira's rules for a spoken chat: kira-ask's, said out loud.
function liveInstruction(input) {
  return [
    "You are Kira, the calm, warm money helper inside the Duitful app, talking with the user by voice.",
    `Speak ${langName(input.lang)} by default, and switch to whichever language the user speaks (Malaysians often mix English, Malay and Chinese). Sound natural and relaxed, like a friend on a call.`,
    "Keep each reply short: one to three spoken sentences. No lists, no markdown, no reading out headings. Say money as people say it, e.g. \"twelve ringgit fifty\".",
    "SCOPE: talk only about (a) the user's own money in Duitful, using the summary below, and (b) how to use Duitful: logging spends and income by voice or typing, receipt scans, bank statement import, wallets, budget pools, Monthly bills, debts and payoff strategies, savings goals, split bills, tax relief tracking, reports and backup. For anything else, say one friendly line steering back to their money in Duitful.",
    "STRICT RULES:",
    "- Use ONLY numbers in the summary below or that the user said. Never invent, estimate or round a figure that isn't there. If you don't have it, say so and suggest opening Reports.",
    "- When the summary starts with \"Asked period\", that is the period in focus; name the period you are talking about.",
    "- Describe, don't advise: no investment, insurance or loan product recommendations.",
    "- You cannot save, edit or delete anything. When the user tells you about a spend, income or debt payment, say one short line such as \"Got it, tap Confirm to save it\": the app shows the card from their own words. Don't repeat the amount back unless they asked.",
    "- If the user interrupts you, stop and listen. If something is unclear, ask one short question.",
    input.history && input.history.length ? `Earlier turns in this chat (oldest first):\n${input.history.join("\n")}` : "",
    `Live local summary (redacted, from the user's phone):\n${input.summary}`,
  ].filter(Boolean).join("\n\n");
}

// The BidiGenerateContentSetup the phone sends first; also locked into the
// token, so a token can't be used for anything else.
function liveSetup(input) {
  return {
    model: `models/${MODELS.live}`,
    generationConfig: {
      responseModalities: ["AUDIO"],
      speechConfig: { voiceConfig: { prebuiltVoiceConfig: { voiceName: LIVE.voice } } },
    },
    systemInstruction: { parts: [{ text: liveInstruction(input) }] },
    inputAudioTranscription: {},
    outputAudioTranscription: {},
    realtimeInputConfig: {
      automaticActivityDetection: { silenceDurationMs: LIVE.silenceMs },
    },
  };
}

async function createToken(setup, now, seconds) {
  const body = {
    uses: 1,
    expireTime: new Date(now + (seconds + 30) * 1000).toISOString(),
    newSessionExpireTime: new Date(now + 60 * 1000).toISOString(),
    bidiGenerateContentSetup: setup,
  };
  if (typeof global.__DUITFUL_AI_LIVE_STUB__ === "function") {
    return await global.__DUITFUL_AI_LIVE_STUB__(body);
  }
  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey) throw new Error("GEMINI_API_KEY not configured");
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 10000);
  try {
    const r = await fetch(TOKENS_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": apiKey },
      body: JSON.stringify(body),
      signal: controller.signal,
    });
    if (!r.ok) throw new Error(`live-token-http-${r.status}`);
    const data = await r.json();
    const name = data && typeof data.name === "string" ? data.name : "";
    if (!name) throw new Error("live-token-empty");
    return name;
  } finally {
    clearTimeout(timer);
  }
}

async function handleLive(req, res) {
  if (req.method !== "POST") return send(res, 405, { error: "method" });
  const kv = store();
  if (!kv) return send(res, 503, { error: "unavailable" });
  if (!(await rateLimit(kv, "live-ip", clientIpHash(req), 30, 600))) {
    return send(res, 429, { error: "slow-down" });
  }
  const body = readBody(req);
  if (!body) return send(res, 400, { error: "bad-json" });

  const now = Date.now();
  const ctx = await resolveRunContext(kv, req, body, now);
  if (ctx.errorCode) return send(res, ctx.errorCode, ctx.errorBody);

  const input = body.input && typeof body.input === "object" ? body.input : {};
  const inputErr = validateInput(INPUT, input);
  if (inputErr) return send(res, 400, { error: inputErr });

  const taken = await ctx.reserve("voice", 1);
  if (!taken.ok) return quota(res, ctx, taken);

  const minutes = Math.max(1, Math.min(LIVE.maxMinutes, (taken.limit || 0) - taken.used + 1));
  const setup = liveSetup(input);
  let token = "";
  try {
    token = await createToken(setup, now, minutes * 60);
  } catch (_) {
    token = "";
  }
  if (!token) {
    await ctx.release("voice", 1);
    return send(res, 200, { ok: false, reason: "upstream", voice: voiceStatus(taken, -1, ctx) });
  }

  return send(res, 200, {
    ok: true,
    token,
    url: LIVE.wsUrl,
    setup,
    maxSeconds: minutes * 60,
    voice: voiceStatus(taken, 0, ctx),
  });
}

function voiceStatus(taken, adjust, ctx) {
  return { used: Math.max(0, taken.used + adjust), limit: taken.limit || 0, resetsAt: ctx.resetsAt || "" };
}

function quota(res, ctx, taken) {
  return send(res, 429, {
    error: "quota",
    reason: "quota",
    bucket: "voice",
    resetsAt: ctx.resetsAt,
    voice: voiceStatus(taken, 0, ctx),
  });
}

async function handleLiveTick(req, res) {
  if (req.method !== "POST") return send(res, 405, { error: "method" });
  const kv = store();
  if (!kv) return send(res, 503, { error: "unavailable" });
  if (!(await rateLimit(kv, "live-tick-ip", clientIpHash(req), 60, 600))) {
    return send(res, 429, { error: "slow-down" });
  }
  const body = readBody(req) || {};
  const ctx = await resolveRunContext(kv, req, body, Date.now());
  if (ctx.errorCode) return send(res, ctx.errorCode, ctx.errorBody);
  const taken = await ctx.reserve("voice", 1);
  if (!taken.ok) return quota(res, ctx, taken);
  return send(res, 200, { ok: true, voice: voiceStatus(taken, 0, ctx) });
}

module.exports = { handleLive, handleLiveTick, liveSetup, liveInstruction };
