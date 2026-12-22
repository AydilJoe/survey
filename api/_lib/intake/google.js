// Google Play, read only: grouped crashes and ANRs from Android vitals (Play
// Developer Reporting API) and written reviews (Android Publisher API).
//
// Uses GOOGLE_PLAY_SERVICE_ACCOUNT_JSON, the account that already checks
// Duitful AI+ purchases. It needs, once each:
//   - "Google Play Developer Reporting API" enabled in its Cloud project
//   - Play Console > Users and permissions: "View app information" for vitals,
//     and "Reply to reviews" for reviews (Google has no read-only one)
//
// Google returns reviews from the last 7 days only, and only those with text.

const crypto = require("crypto");
const { readPlayServiceAccount } = require("../ai/play-sa.js");
const { scrubText } = require("./scrub.js");
const { getJson, SourceError } = require("./http.js");

const PACKAGE = "com.aydiljoe.duitful";
const TOKEN_URL = "https://oauth2.googleapis.com/token";
const SCOPES = "https://www.googleapis.com/auth/playdeveloperreporting https://www.googleapis.com/auth/androidpublisher";
const WINDOW_DAYS = 7;

const hash = (s) => crypto.createHash("sha256").update(String(s)).digest("hex").slice(0, 12);
const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");

async function accessToken(now) {
  const { sa, error } = readPlayServiceAccount();
  if (error) throw new SourceError(error === "missing" ? "not set up" : `service account ${error}`, error === "missing");
  const iat = Math.floor(now / 1000);
  const head = `${b64({ alg: "RS256", typ: "JWT" })}.${b64({ iss: sa.client_email, scope: SCOPES, aud: TOKEN_URL, iat, exp: iat + 3600 })}`;
  const sig = crypto.sign("RSA-SHA256", Buffer.from(head), sa.private_key).toString("base64url");
  const d = await getJson(TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: `grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=${head}.${sig}`,
  });
  if (!d.access_token) throw new SourceError("no access token");
  return d.access_token;
}

// interval.startTime.year=...: a whole UTC hour, which Google requires.
function interval(now) {
  const q = new URLSearchParams();
  const part = (name, ms) => {
    const t = new Date(ms);
    q.set(`interval.${name}.year`, t.getUTCFullYear());
    q.set(`interval.${name}.month`, t.getUTCMonth() + 1);
    q.set(`interval.${name}.day`, t.getUTCDate());
    q.set(`interval.${name}.hours`, t.getUTCHours());
    q.set(`interval.${name}.timeZone.id`, "UTC");
  };
  part("startTime", now - WINDOW_DAYS * 24 * 60 * 60 * 1000);
  part("endTime", now);
  return q;
}

function vitalsItem(i) {
  const hang = /RESPONDING|ANR/.test(String(i.type || ""));
  const version = (v) => (v && v.versionCode ? String(v.versionCode) : "");
  const versions = [...new Set([version(i.firstAppVersion), version(i.lastAppVersion)].filter(Boolean))];
  // The exception's name only: what follows a colon would be its message.
  const cause = scrubText(String(i.cause || "").split(": ")[0], 160) || "Unknown cause";
  const where = scrubText(i.location, 160);
  return {
    id: `play-${hash(i.name)}`,
    day: String(i.lastErrorReportTime || "").slice(0, 10),
    record: {
      source: "play_vitals", kind: hang ? "hang" : "crash",
      title: where ? `${cause} in ${where}` : cause,
      count: Number(i.errorReportCount) || 1,
      users: Number(i.distinctUsers) || 0,
      window: WINDOW_DAYS,
      platforms: ["android"], versions,
      link: /^https:\/\/play\.google\.com\//.test(String(i.issueUri || "")) ? i.issueUri : "",
    },
  };
}

async function playVitals(now) {
  const token = await accessToken(now);
  const q = interval(now);
  q.set("filter", "errorIssueType = CRASH OR errorIssueType = ANR");
  q.set("orderBy", "errorReportCount desc");
  q.set("pageSize", "100");
  const d = await getJson(`https://playdeveloperreporting.googleapis.com/v1beta1/apps/${PACKAGE}/errorIssues:search?${q}`,
    { headers: { Authorization: `Bearer ${token}` } });
  return (d.errorIssues || []).map(vitalsItem);
}

function reviewItem(r) {
  const c = ((r.comments || []).find((x) => x && x.userComment) || {}).userComment;
  if (!c) return null;
  // authorName is left behind on purpose.
  const text = scrubText(String(c.text || "").replace(/\t/g, "\n"), 2000);
  if (!text) return null;
  const at = Number((c.lastModified || {}).seconds) * 1000;
  return {
    id: `pr-${hash(r.reviewId)}`,
    at,
    record: {
      source: "play_review", kind: "review", stars: Number(c.starRating) || 0, text,
      title: scrubText(text.split("\n").find(Boolean), 80),
      platforms: ["android"],
      versions: c.appVersionName ? [String(c.appVersionName).slice(0, 24)] : [],
      osVersions: c.androidOsVersion ? [`android API ${Number(c.androidOsVersion)}`] : [],
    },
  };
}

async function playReviews(now) {
  const token = await accessToken(now);
  const out = [];
  let page = "";
  for (let i = 0; i < 5; i++) {
    const q = new URLSearchParams({ maxResults: "100" });
    if (page) q.set("token", page);
    const d = await getJson(`https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PACKAGE}/reviews?${q}`,
      { headers: { Authorization: `Bearer ${token}` } });
    out.push(...(d.reviews || []).map(reviewItem).filter(Boolean));
    page = (d.tokenPagination || {}).nextPageToken || "";
    if (!page) break;
  }
  return out;
}

module.exports = { playVitals, playReviews, vitalsItem, reviewItem, interval };
