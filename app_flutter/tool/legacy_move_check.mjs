// Runs assets/legacy_move.js in Chromium against a page seeded the way the
// Capacitor app leaves it (localStorage, and receipt photos in IndexedDB as
// app/tax.js writes them), and checks what it sends. Also checks that a
// phone with no receipts gets none, and no empty database made for it.
//
//   node tool/legacy_move_check.mjs
import { createServer } from "node:http";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");

const here = dirname(fileURLToPath(import.meta.url));
const script = readFileSync(join(here, "..", "assets", "legacy_move.js"), "utf8");

const server = createServer((_, res) => {
  res.writeHead(200, { "content-type": "text/html" });
  res.end("<!doctype html><title>.</title>");
});
await new Promise((r) => server.listen(8741, "127.0.0.1", r));
const origin = "http://localhost:8741/";

function fail(msg) {
  console.error("FAIL:", msg);
  process.exitCode = 1;
}

async function run(page, mode) {
  return page.evaluate(
    ({ script, mode }) =>
      new Promise((resolve) => {
        const got = [];
        window.DuitfulMove = {
          post(s) {
            const m = JSON.parse(s);
            got.push(m);
            if (m.kind === "done" || m.kind === "failed") resolve(got);
          },
        };
        window.__duitfulMoveMode = mode;
        // As the native side runs it: the whole file, its value unused.
        (0, eval)(script);
      }),
    { script, mode },
  );
}

const browser = await chromium.launch();
try {
  // A phone the old app used.
  const ctx = await browser.newContext();
  const page = await ctx.newPage();
  await page.goto(origin);
  await page.evaluate(async () => {
    localStorage.setItem("duit-tracker.enc", '{"v":1,"salt":"AA==","iv":"AA==","cipher":"AA=="}');
    localStorage.setItem("duitful.lang", "ms");
    localStorage.setItem("duitful.biometricUnlock", "1");
    const db = await new Promise((res, rej) => {
      const req = indexedDB.open("duitful-receipts", 1);
      req.onupgradeneeded = () => req.result.createObjectStore("r", { keyPath: "id" });
      req.onsuccess = () => res(req.result);
      req.onerror = () => rej(req.error);
    });
    const big = new Uint8Array(200000);
    for (let i = 0; i < big.length; i++) big[i] = i % 251;
    await new Promise((res, rej) => {
      const tx = db.transaction("r", "readwrite");
      const s = tx.objectStore("r");
      s.put({ id: "r1", iv: new Uint8Array([1, 2, 3]), ct: new Uint8Array([9, 8, 7]).buffer, type: "image/jpeg", at: 1796864400000 });
      s.put({ id: "r2", iv: new Uint8Array(12).fill(5), ct: big.buffer, type: "application/pdf", at: 1 });
      s.put({ id: "bad", iv: null, ct: null });
      tx.oncomplete = res;
      tx.onerror = () => rej(tx.error);
    });
    db.close();
  });

  const st = await run(page, "storage");
  if (st.length !== 2 || st[0].kind !== "storage" || st[1].kind !== "done") fail("storage messages " + JSON.stringify(st));
  const data = st[0].data || {};
  if (data["duit-tracker.enc"] !== '{"v":1,"salt":"AA==","iv":"AA==","cipher":"AA=="}') fail("vault not read");
  if (data["duitful.lang"] !== "ms") fail("lang not read");
  if (Object.keys(data).length !== 3) fail("keys " + Object.keys(data));

  const rc = await run(page, "receipts");
  const receipts = rc.filter((m) => m.kind === "receipt");
  const done = rc[rc.length - 1];
  if (done.kind !== "done" || done.count !== 2) fail("receipts done " + JSON.stringify(done));
  const r1 = receipts.find((r) => r.id === "r1");
  if (!r1 || r1.iv !== "AQID" || r1.ct !== "CQgH" || r1.type !== "image/jpeg" || r1.at !== 1796864400000) fail("r1 " + JSON.stringify(r1));
  const r2 = receipts.find((r) => r.id === "r2");
  const back = Buffer.from(r2 ? r2.ct : "", "base64");
  if (!r2 || back.length !== 200000 || back[250] !== 250 || back[251] !== 0 || r2.type !== "application/pdf") fail("r2 did not round-trip");
  if (receipts.some((r) => r.id === "bad")) fail("a broken record was sent");

  // Read twice, same answer: nothing was changed.
  const again = await run(page, "receipts");
  if (again[again.length - 1].count !== 2) fail("second read differs");
  await ctx.close();

  // A phone without receipts.
  const ctx2 = await browser.newContext();
  const page2 = await ctx2.newPage();
  await page2.goto(origin);
  const none = await run(page2, "receipts");
  if (none.length !== 1 || none[0].kind !== "done" || none[0].count !== 0) fail("no receipts " + JSON.stringify(none));
  const dbs = await page2.evaluate(async () => (await indexedDB.databases()).map((d) => d.name));
  if (dbs.includes("duitful-receipts")) fail("an empty receipts database was made");
  const empty = await run(page2, "storage");
  if (Object.keys(empty[0].data).length !== 0) fail("fresh storage not empty");
  await ctx2.close();
} finally {
  await browser.close();
  server.close();
}
if (!process.exitCode) console.log("legacy_move.js: storage and receipts read as expected");
