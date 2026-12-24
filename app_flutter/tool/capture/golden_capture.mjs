// Golden fixture for the Dart port of app/capture.js: every alert-looking
// string literal in tests/e2e.mjs (synthetic, made up), read by each parser
// as a few apps, plus a queue scenario. Run from the repo root:
//   node app_flutter/tool/capture/golden_capture.mjs
import fs from 'node:fs';
import path from 'node:path';
import { loadCapture, root } from './load_capture.mjs';

const c = loadCapture();
const e2e = fs.readFileSync(path.join(root, 'tests/e2e.mjs'), 'utf8');
const cur = /(RM|MYR|S\$|SGD|Rp|IDR|฿|THB|₱|PHP|Php|₫|VND|đ|บาท|令吉|新元|马币)/;
const texts = new Set();
for (const m of e2e.matchAll(/'((?:[^'\\\n]|\\.){8,400})'|"((?:[^"\\\n]|\\.){8,400})"|`((?:[^`\\$\n]|\\.){8,400})`/g)) {
  let s = m[1] ?? m[2] ?? m[3];
  try { s = JSON.parse(`"${s.replace(/\\'/g, "'").replace(/"/g, '\\"').replace(/\\`/g, '`')}"`); } catch { continue; }
  if (cur.test(s) && /[a-zA-Z฀-๿一-鿿]{3}/.test(s) && !/[<>{}]|=>|querySelector/.test(s)) texts.add(s);
}
const extra = [
  'Your OTP is 123456 for RM 50.00 payment. Do not share.',
  'Transaction failed: RM 20.00 at KEDAI MAJU declined.',
  'Get 20% off! Cashback up to RM 10 with promo code.',
  'Refund of RM 15.00 credited to your account.',
  'Cashback RM 2.50 has been credited.',
  'Amount: RM 45.90\nMerchant: KEDAI CONTOH\nPayment successful',
  'Paid RM 8.50. Balance RM 120.00',
  'You have received RM 50.00 from ALI BIN ABU.',
  'ALI BIN ABU has transferred RM 1.00 to you.',
  'Pindahan DuitNow RM 30.00 kepada SITI berjaya.',
  '您已收到来自ALI的RM23.50',
  'Thanh toán 50.000đ tại CỬA HÀNG ABC',
  'Contact 012-345 6789 or ali@example.com, ref no ABC123456, card ****1234, to SITI BINTI ALI RM 12.00',
];
for (const t of extra) texts.add(t);
// Ads that must never be read and payments that always must (also checked by
// name in test/capture_rules_test.dart).
const adsAndPayments = JSON.parse(fs.readFileSync(path.join(root, 'app_flutter/test/fixtures/capture_ads.json'), 'utf8'));
for (const x of [...adsAndPayments.ads, ...adsAndPayments.payments]) texts.add(x.text);
const corpus = [...texts].sort();
const pkgs = ['com.mbb.malaysia.android', 'my.com.tngdigital.ewallet', 'com.maybank2u.life', 'com.cimb.cimbocto',
  'com.globe.gcash.android', 'com.bca', 'com.VCB', 'com.kasikorn.retail.mbanking.wap', 'com.example.unknown'];

const plain = (x) => (x == null ? null : JSON.parse(JSON.stringify(x)));
const cases = corpus.map((text) => ({
  text,
  amounts: c.extractTxnAmounts(text, 'MYR').map(({ amount, currency, index, end, isBalance }) => ({ amount, currency, index, end, isBalance })),
  merchant: c.cleanTxnMerchant(text),
  redacted: c.redactAlertSample(text),
  promo: c.isLikelyPromo(text),
  ruleAmount: c.captureRuleAmount(text, 'MYR'),
  label: c.creditLabel(text),
  byPkg: Object.fromEntries(pkgs.map((p) => [p, {
    spend: plain(c.parseBankText(text, p)),
    transfer: plain(c.parseIncomingTransfer(text, p)),
    credit: plain(c.parseIncomingCredit(text, p)),
  }])),
}));

// A queue scenario: alerts in order, the pending list after each.
const T0 = Date.UTC(2026, 11, 10, 4, 0, 0);
const steps = [
  { package: 'my.com.tngdigital.ewallet', title: '', text: 'You have successfully transferred RM 50.00 to ALI BIN ABU.', postedAt: T0 },
  { package: 'com.maybank2u.life', title: 'Money in', text: 'You have received RM 50.00 from ALI BIN ABU.', postedAt: T0 + 60000 },
  { package: 'com.mbb.malaysia.android', title: '', text: 'RM50.00 charged to card ending 1234 at KEDAI CONTOH on 19-Apr-26', postedAt: T0 + 120000 },
  { package: 'com.mbb.malaysia.android', title: '', text: 'RM50.00 charged to card ending 1234 at KEDAI CONTOH on 19-Apr-26', postedAt: T0 + 130000 },
  { package: 'com.cimb.cimbocto', title: 'Refund', text: 'Refund of RM 15.00 credited to your account.', postedAt: T0 + 200000 },
  { package: 'my.com.tngdigital.ewallet', title: '', text: 'You have successfully transferred RM 20.00 to SITI AMINAH.', postedAt: T0 + 300000 },
  { package: 'com.mbb.malaysia.android', title: '', text: 'Your OTP is 123456. Do not share.', postedAt: T0 + 400000 },
  { package: 'com.example.unknown', title: '', text: 'Paid RM 9.00 at KEDAI', postedAt: T0 + 500000 },
];
c.state.pendingTxns = [];
c.state.ownAccounts = ['SITI AMINAH'];
c.resetIds();
const queue = steps.map((d) => {
  const got = c.captureByRules(d);
  return { data: d, got, pending: plain(c.state.pendingTxns), why: got ? '' : c.captureWhyNot(d) };
});

const out = { pkgs, cases, queue };
fs.writeFileSync(path.join(root, 'app_flutter/test/fixtures/capture_golden.json'), JSON.stringify(out));
console.log('cases', cases.length, 'queue', queue.length);
