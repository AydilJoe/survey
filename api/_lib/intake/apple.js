// App Store Connect, read only: written reviews, and what TestFlight testers
// send (crashes and screenshots, with their note).
//
// Needs a Team key from App Store Connect > Users and Access > Integrations >
// App Store Connect API, set on Vercel as ASC_KEY_ID, ASC_ISSUER_ID and
// ASC_KEY_P8 (the same names the release workflow uses on GitHub). Role:
// Developer is enough for tester feedback. The In-App Purchase key already on
// Vercel is another kind and does not open this API.
//
// The tester's email address is never asked for (the fields[] list), and
// neither is the screenshot: both stay in App Store Connect.
//
// Not covered: native crashes of the App Store version on iPhone. Apple shows
// those only in Xcode's Organizer.

const crypto = require("crypto");
const { scrubText } = require("./scrub.js");
const { getJson, SourceError } = require("./http.js");

const APP_ID = "6827191645";
const API = "https://api.appstoreconnect.apple.com";
const hash = (s) => crypto.createHash("sha256").update(String(s)).digest("hex").slice(0, 12);
const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");

function token(now) {
  const kid = String(process.env.ASC_KEY_ID || "").trim();
  const iss = String(process.env.ASC_ISSUER_ID || "").trim();
  let pem = String(process.env.ASC_KEY_P8 || "").trim();
  if (!kid || !iss || !pem) throw new SourceError("not set up", true);
  if (!pem.includes("BEGIN")) pem = Buffer.from(pem, "base64").toString("utf8"); // pasted as base64
  const iat = Math.floor(now / 1000);
  const head = `${b64({ alg: "ES256", kid, typ: "JWT" })}.${b64({ iss, iat, exp: iat + 600, aud: "appstoreconnect-v1" })}`;
  let sig;
  try {
    sig = crypto.sign("sha256", Buffer.from(head), { key: crypto.createPrivateKey(pem.replace(/\\n/g, "\n")), dsaEncoding: "ieee-p1363" });
  } catch (_) {
    throw new SourceError("ASC_KEY_P8 is not a readable key");
  }
  return `${head}.${sig.toString("base64url")}`;
}

const get = (path, q, now) => getJson(`${API}${path}?${new URLSearchParams(q)}`, { headers: { Authorization: `Bearer ${token(now)}` } });

function reviewItem(d) {
  const a = d.attributes || {};
  // reviewerNickname is left behind on purpose.
  const text = scrubText([a.title, a.body].filter(Boolean).join("\n"), 2000);
  if (!text) return null;
  return {
    id: `ar-${hash(d.id)}`,
    at: Date.parse(a.createdDate),
    record: {
      source: "appstore_review", kind: "review", stars: Number(a.rating) || 0, text,
      title: scrubText(a.title || a.body, 80), platforms: ["ios"], versions: [],
      territory: /^[A-Z]{3}$/.test(a.territory || "") ? a.territory : "",
    },
  };
}

async function appStoreReviews(now) {
  const d = await get(`/v1/apps/${APP_ID}/customerReviews`, { sort: "-createdDate", limit: "100" }, now);
  return (d.data || []).map(reviewItem).filter(Boolean);
}

function testerItem(d, kind, builds) {
  const a = d.attributes || {};
  const build = (((d.relationships || {}).build || {}).data || {}).id;
  const note = scrubText(a.comment, 2000);
  return {
    id: `tf-${hash(d.id)}`,
    at: Date.parse(a.createdDate),
    appleId: d.id,
    record: {
      source: "testflight", kind, text: note, platforms: ["ios"],
      title: scrubText(note.split("\n")[0], 80) || (kind === "crash" ? "Tester crash, no note" : "Tester screenshot, no note"),
      versions: builds[build] ? [builds[build]] : [],
      osVersions: a.osVersion ? [`ios ${scrubText(a.osVersion, 20)}`] : [],
      device: scrubText(a.deviceModel, 40),
      screenshot: kind !== "crash",
    },
  };
}

// The few lines of an Apple crash log that name the code: the exception, why
// the app ended, and the top of the thread that crashed. The rest of the log
// (device keys, paths, every other thread) is not kept.
function crashLogLines(log) {
  const lines = String(log || "").split(/\r?\n/);
  const out = lines.filter((l) => /^(Exception Type|Exception Codes|Termination Reason|Triggered by Thread):/.test(l)).slice(0, 4);
  const at = lines.findIndex((l) => /^Thread \d+.*Crashed:/.test(l));
  for (let i = at + 1; at >= 0 && i < at + 11 && /^\d+\s/.test(lines[i] || ""); i++) out.push(lines[i]);
  // Memory addresses are noise and would trip the long-number scrub.
  return out.map((l) => scrubText(l.replace(/0x[0-9a-f]+/gi, "").replace(/\s+/g, " "), 200));
}

async function testFlight(now, known = () => false) {
  const out = [];
  for (const [path, kind] of [["betaFeedbackCrashSubmissions", "crash"], ["betaFeedbackScreenshotSubmissions", "feedback"]]) {
    const d = await get(`/v1/apps/${APP_ID}/${path}`, {
      [`fields[${path}]`]: "createdDate,comment,deviceModel,osVersion,build",
      "fields[builds]": "version", include: "build", sort: "-createdDate", limit: "50",
    }, now);
    const builds = {};
    for (const i of d.included || []) if (i.type === "builds") builds[i.id] = String((i.attributes || {}).version || "").slice(0, 24);
    out.push(...(d.data || []).map((x) => testerItem(x, kind, builds)));
  }
  // The crash log for new crashes only, ten a run.
  let left = 10;
  for (const item of out) {
    const { appleId } = item;
    delete item.appleId;
    if (item.record.kind !== "crash" || left <= 0 || known(item.id)) continue;
    left--;
    try {
      const log = await get(`/v1/betaFeedbackCrashSubmissions/${encodeURIComponent(appleId)}/crashLog`, {}, now);
      const frames = crashLogLines(((log.data || {}).attributes || {}).logText);
      if (frames.length) item.record.frames = frames;
    } catch (_) { /* the note alone is still worth keeping */ }
  }
  return out;
}

module.exports = { appStoreReviews, testFlight, reviewItem, testerItem, crashLogLines };
