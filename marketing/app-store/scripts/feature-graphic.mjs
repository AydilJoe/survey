// Google Play feature graphic: 1024x500, 24-bit RGB (no alpha). Same world as
// the App Store shots: cream, Fraunces headline with a terracotta italic,
// festive Kira from the app's own SVG, and the real 2.0 glance Home screen
// (synthetic data only — no real bank names, merchants or people) on the right.
// Play guidance: key content away from the edges, no price or "#1"-style
// claims, text large enough to read at small sizes.
import { chromium } from 'playwright';
import http from 'node:http';
import { readFileSync, existsSync, mkdirSync, createReadStream } from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const ROOT = new URL('../../../', import.meta.url).pathname;
const S = process.env.WORK || '/tmp/duitful-shots';
const OUT = new URL('../../google-play/', import.meta.url).pathname;
mkdirSync(S + '/as', { recursive: true });
mkdirSync(OUT, { recursive: true });
const F = S + '/fonts/node_modules/';
const b64 = (f) => readFileSync(f).toString('base64');

const fontFiles = {
  'fraunces-n.woff2': F + '@fontsource-variable/fraunces/files/fraunces-latin-full-normal.woff2',
  'fraunces-i.woff2': F + '@fontsource-variable/fraunces/files/fraunces-latin-full-italic.woff2',
  'inter-n.woff2': F + '@fontsource-variable/inter/files/inter-latin-wght-normal.woff2',
  'jbm-400.woff2': F + '@fontsource/jetbrains-mono/files/jetbrains-mono-latin-400-normal.woff2',
  'jbm-500.woff2': F + '@fontsource/jetbrains-mono/files/jetbrains-mono-latin-500-normal.woff2',
};
const fontCss = `
@font-face{font-family:"Fraunces";font-style:normal;font-weight:100 900;src:url(https://fonts.gstatic.com/x/fraunces-n.woff2) format("woff2")}
@font-face{font-family:"Fraunces";font-style:italic;font-weight:100 900;src:url(https://fonts.gstatic.com/x/fraunces-i.woff2) format("woff2")}
@font-face{font-family:"Inter";font-style:normal;font-weight:100 900;src:url(https://fonts.gstatic.com/x/inter-n.woff2) format("woff2")}
@font-face{font-family:"JetBrains Mono";font-style:normal;font-weight:400;src:url(https://fonts.gstatic.com/x/jbm-400.woff2) format("woff2")}
@font-face{font-family:"JetBrains Mono";font-style:normal;font-weight:500;src:url(https://fonts.gstatic.com/x/jbm-500.woff2) format("woff2")}`;

const mime = {
  '.html': 'text/html; charset=utf-8', '.js': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8', '.json': 'application/json',
  '.svg': 'image/svg+xml', '.png': 'image/png', '.webp': 'image/webp',
  '.webmanifest': 'application/manifest+json', '.wasm': 'application/wasm',
};
const srv = http.createServer((req, res) => {
  let u = req.url.split('?')[0];
  if (u.endsWith('/')) u += 'index.html';
  const fp = path.join(ROOT, u);
  if (!existsSync(fp)) { res.statusCode = 404; return res.end('404'); }
  res.setHeader('Content-Type', mime[path.extname(fp)] || 'application/octet-stream');
  createReadStream(fp).pipe(res);
});
await new Promise((r) => srv.listen(0, '127.0.0.1', r));
const BASE = 'http://127.0.0.1:' + srv.address().port;

const b = await chromium.launch(process.env.CHROMIUM_PATH ? { executablePath: process.env.CHROMIUM_PATH } : {});

// 1. Capture fresh 2.0 glance Home (synthetic data, festive December date) and
//    extract the real festive Kira SVG directly from the app.
const appCtx = await b.newContext({ viewport: { width: 412, height: 860 }, deviceScaleFactor: 2, colorScheme: 'light', locale: 'en-MY', timezoneId: 'Asia/Kuala_Lumpur' });
await appCtx.route('https://fonts.googleapis.com/**', (r) => r.fulfill({ contentType: 'text/css', body: fontCss, headers: { 'access-control-allow-origin': '*' } }));
await appCtx.route('https://fonts.gstatic.com/x/*', (r) => {
  const name = r.request().url().split('/').pop();
  r.fulfill({ contentType: 'font/woff2', body: readFileSync(fontFiles[name]), headers: { 'access-control-allow-origin': '*' } });
});
const ap = await appCtx.newPage();
await ap.addInitScript(() => {
  window.DUITFUL_SETUP = false;
  try { localStorage.setItem('duitful.welcome2', 'x'); localStorage.setItem('duitful.menuHint', 'x'); localStorage.setItem('duitful.holdTalkDone', '1'); } catch {}
});
await ap.goto(BASE + '/app/index.html');
await ap.waitForTimeout(500);
await ap.click('#btn-start-open');
await ap.waitForTimeout(1000);
await ap.addStyleTag({ content: `#trial-banner,#update-banner,#reminder-ask,.save-error,#toast,.install-banner,.guide-spotlight,#setup-finish,#bubble-hold-hint,#ai-intro,#tax-intro{display:none!important} *{caret-color:transparent!important}` });

const kiraMarkup = await ap.evaluate(() => {
  const m = currentMonthISO();
  const t = todayISO();
  const dd = Number(t.slice(8, 10));
  const d = (n) => `${m}-${String(Math.max(1, Math.min(dd, n))).padStart(2, '0')}`;
  state.pro = true;
  state.aiSub = { active: true, expiresAt: Date.now() + 864e5 * 30, periodKey: m, textUsed: 12, textLimit: 1000, scansUsed: 2, scansLimit: 100 };
  state.income = [
    { id: 'i1', name: 'Monthly pay', amount: 4800, month: m, day: 25 },
    { id: 'i2', name: 'Side project', amount: 650, month: m, day: 10 },
  ];
  state.expenses = [
    { id: 'x1', name: 'Home rent', amount: 1200, month: m, day: 1 },
    { id: 'x2', name: 'Internet', amount: 120, month: m, day: 15 },
    { id: 'x3', name: 'Phone plan', amount: 55, month: m, day: 18 },
  ];
  state.debts = [
    { id: 'd1', name: 'Blue Card', balance: 3240, apr: 18, minPayment: 180, dueDay: 14, kind: 'standard' },
    { id: 'd2', name: 'Study Loan', balance: 14500, apr: 1, minPayment: 190, dueDay: 28, kind: 'standard' },
  ];
  state.savings = [
    { id: 's1', name: 'Rainy day', target: 12000, current: 5400 },
  ];
  state.dailyExpenses = [
    { id: 'e1', createdAt: Date.now() - 1e6, kind: 'expense', date: t, amount: 18.5, note: 'Lunch bowl', category: 'Food' },
    { id: 'e2', createdAt: Date.now() - 2e6, kind: 'expense', date: d(dd - 1), amount: 64.0, note: 'Weekly groceries', category: 'Groceries' },
    { id: 'e3', createdAt: Date.now() - 3e6, kind: 'expense', date: d(dd - 2), amount: 42.0, note: 'Fuel', category: 'Transport' },
  ];
  const sp = splitState();
  sp.me = 'Sam';
  sp.out = [{
    id: 'r1', kind: 'split', title: 'Team dinner', date: t, total: 120,
    people: [
      { id: 'p1', name: 'Alex', amount: 40, status: 'open', repayments: [] },
      { id: 'p2', name: 'Jamie', amount: 40, status: 'open', repayments: [] },
    ],
  }];
  state.streak = { count: 7, last: t, best: 12 };
  save();
  renderAll();
  // Force festive Christmas/December Kira SVG for the banner artwork.
  const season = typeof KiraSeasons !== 'undefined' ? KiraSeasons.seasonFor('2026-12-25') : null;
  return typeof kiraSvg === 'function' ? kiraSvg('happy', { wave: true, season }) : '';
});

await ap.evaluate(() => document.fonts.ready);
await ap.waitForTimeout(400);
const rawHomePath = `${S}/as/raw-1-home-2.png`;
await ap.screenshot({ path: rawHomePath });
await appCtx.close();

// 2. Compose the 1024x500 Google Play feature graphic with festive Kira + 2.0 Home.
const shot = 'data:image/png;base64,' + b64(rawHomePath);
const html = `<!doctype html><html><head><style>
@font-face{font-family:F;font-style:normal;font-weight:100 900;src:url(data:font/woff2;base64,${b64(fontFiles['fraunces-n.woff2'])}) format("woff2")}
@font-face{font-family:F;font-style:italic;font-weight:100 900;src:url(data:font/woff2;base64,${b64(fontFiles['fraunces-i.woff2'])}) format("woff2")}
@font-face{font-family:I;font-weight:100 900;src:url(data:font/woff2;base64,${b64(fontFiles['inter-n.woff2'])}) format("woff2")}
:root{
  --bg-elev:#fffaf2; --primary:#c8704b; --ink:#2a2420;
  --text-dim:#6b5e52; --brand:#c8704b; --brand-ink:#8f4326;
  --paid:#5e8a6e; --amber:#c88a3b; --danger:#c4493c;
}
html,body{margin:0;padding:0;width:1024px;height:500px;overflow:hidden}
body{
  position:relative;
  font-family:I,sans-serif;
  background:
    radial-gradient(56% 90% at 88% 12%, rgba(200,112,75,.16) 0%, rgba(200,112,75,0) 68%),
    radial-gradient(45% 75% at 14% 92%, rgba(90,130,98,.13) 0%, rgba(90,130,98,0) 65%),
    radial-gradient(120% 140% at 0% 0%, #faf3e8 0%, #eee0ca 58%, #e2d1b6 100%);
}
/* Kira SVG styles (matching app/styles.css tokens) */
.kira-body{fill:var(--bg-elev);stroke:var(--primary);stroke-width:2.5;stroke-linejoin:round;stroke-linecap:round}
.kira-line{fill:none;stroke:var(--primary);stroke-width:2.4;stroke-linecap:round;opacity:.38}
.kira-cheek{fill:var(--primary);opacity:.26}
.kira-eyes{fill:var(--ink)}
.kira-stroke{fill:none;stroke:var(--ink);stroke-width:2.6;stroke-linecap:round;stroke-linejoin:round}
.kira-arm{fill:none;stroke:var(--primary);stroke-width:2.6;stroke-linecap:round;stroke-linejoin:round}
.kira .kf-red,.kira .kf-santa{fill:#c43c35}
.kira .kf-fur{fill:#fffaf2;stroke:#d8cfc3;stroke-width:.7}
.kira .kf-white{fill:#fff}
.kira .kf-gold{fill:#d8a243}
.kira .kf-green{fill:#4f7a5a}

/* Subtle festive sparkle accents */
.sparkle{position:absolute;color:#c88a3b;opacity:.55;pointer-events:none}
.sparkle.s1{left:546px;top:60px;width:22px;height:22px}
.sparkle.s2{left:498px;top:110px;width:14px;height:14px;color:#b35a39;opacity:.5}
.sparkle.s3{left:574px;top:406px;width:18px;height:18px;color:#4f7a5a;opacity:.5}
.sparkle.s4{left:58px;top:424px;width:14px;height:14px;color:#c88a3b;opacity:.42}

.brand{position:absolute;left:68px;top:54px;display:flex;align-items:center;gap:14px}
.mark{width:50px;height:50px;border-radius:13px;background:#fffaf2;border:1px solid #e3d6bf;display:flex;align-items:center;justify-content:center;box-shadow:0 6px 16px rgba(42,36,32,.07)}
.mark svg{width:28px;height:28px;color:#b35a39}
.name{font-family:F,serif;font-weight:600;font-size:29px;letter-spacing:-.02em;color:#2a2420}
.pill{
  margin-left:6px;
  padding:5px 12px;
  border-radius:999px;
  background:rgba(179,90,57,.12);
  border:1px solid rgba(179,90,57,.24);
  color:#8f4326;
  font-size:13px;
  font-weight:600;
  letter-spacing:.02em;
}
h1{position:absolute;left:64px;top:128px;margin:0;font-family:F,serif;font-weight:520;font-size:60px;line-height:1.04;letter-spacing:-.025em;color:#2a2420;font-variation-settings:"opsz" 144,"SOFT" 30}
h1 em{font-style:italic;font-weight:480;color:#a45434}
p.sub{position:absolute;left:68px;top:292px;margin:0;font-size:21px;line-height:1.45;color:#5c524a;width:392px}

/* Real festive Kira perched beside the phone */
.kira-stage{
  position:absolute;
  left:486px;
  top:258px;
  width:144px;
  height:180px;
  display:flex;
  align-items:center;
  justify-content:center;
  z-index:4;
  filter:drop-shadow(0 16px 24px rgba(42,30,20,.18));
  transform:rotate(-5deg);
}
.kira-stage svg{width:134px;height:auto;overflow:visible}
.kira-stage *{animation:none!important}

.phone{position:absolute;left:644px;top:46px;width:316px;height:686px;border-radius:52px;padding:9px;box-sizing:border-box;
  background:linear-gradient(145deg,#3b3631,#151210);transform:rotate(-3.5deg);transform-origin:50% 0;
  box-shadow:0 40px 80px -30px rgba(42,30,20,.55),0 18px 36px -18px rgba(42,30,20,.4);z-index:2}
.screen{width:298px;height:668px;border-radius:44px;overflow:hidden;background:#e9e1d3;position:relative}
.screen img{position:absolute;left:0;top:24px;width:298px}
.island{position:absolute;left:50%;top:9px;width:86px;height:24px;border-radius:12px;background:#000;transform:translateX(-50%);z-index:2}
</style></head><body>
<svg class="sparkle s1" viewBox="0 0 24 24" fill="currentColor"><path d="M12 1l2.4 7.6L22 11l-7.6 2.4L12 21l-2.4-7.6L2 11l7.6-2.4z"/></svg>
<svg class="sparkle s2" viewBox="0 0 24 24" fill="currentColor"><path d="M12 1l2.4 7.6L22 11l-7.6 2.4L12 21l-2.4-7.6L2 11l7.6-2.4z"/></svg>
<svg class="sparkle s3" viewBox="0 0 24 24" fill="currentColor"><path d="M12 1l2.4 7.6L22 11l-7.6 2.4L12 21l-2.4-7.6L2 11l7.6-2.4z"/></svg>
<svg class="sparkle s4" viewBox="0 0 24 24" fill="currentColor"><path d="M12 1l2.4 7.6L22 11l-7.6 2.4L12 21l-2.4-7.6L2 11l7.6-2.4z"/></svg>

<div class="brand">
  <div class="mark"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M3 7a2 2 0 012-2h13v4H5a2 2 0 00-2 2v6a2 2 0 002 2h14V9"/><circle cx="17" cy="13" r="1.5" fill="currentColor" stroke="none"/></svg></div>
  <span class="name">Duitful</span>
  <span class="pill">2.0 · Meet Kira</span>
</div>
<h1>Be <em>duitful</em><br>with your duit.</h1>
<p class="sub">Meet Kira: money, debts and split bills, encrypted on your phone. No account, no bank login.</p>
<div class="kira-stage">${kiraMarkup}</div>
<div class="phone"><div class="screen"><span class="island"></span><img src="${shot}"></div></div>
</body></html>`;

const p = await (await b.newContext({ viewport: { width: 1024, height: 500 }, deviceScaleFactor: 1 })).newPage();
await p.setContent(html);
await p.evaluate(() => document.fonts.ready);
await p.waitForTimeout(300);
const outPng = OUT + 'feature-graphic.png';
await p.screenshot({ path: outPng });
await b.close();
srv.close();

// Strip alpha channel → 24-bit RGB PNG (Google Play requirement).
execFileSync('python3', ['-c', `from PIL import Image; im = Image.open(${JSON.stringify(outPng)}).convert('RGB'); im.save(${JSON.stringify(outPng)}, optimize=True)`]);
console.log(outPng);
