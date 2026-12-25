// Reads the alert templates, turns each readable pattern into a regular
// expression, and reads an alert with them. The app's own reader is
// app_flutter/lib/capture/alert_templates.dart; tests/readings.json keeps the
// two the same. No packages needed: plain Node.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const here = path.dirname(fileURLToPath(import.meta.url));

export const STATUSES = ['seen', 'near', 'guard', 'unproven'];
export const KINDS = {
  out: ['card', 'pay', 'transfer', 'bill', 'withdraw', 'topup', 'fee', 'other'],
  in: ['received', 'refund', 'reversal', 'cashback', 'interest', 'other'],
  move: ['to_own', 'from_own'],
  none: ['ad', 'security', 'failed', 'pending', 'request', 'reminder', 'points', 'inside', 'statement', 'balance', 'other'],
};
export const LABEL = { refund: 'Refund', reversal: 'Reversal', cashback: 'Cashback' };

// Money words an alert prints, and the currency each one means. "$" and "P"
// depend on the bank's own country.
export const CURRENCY = {
  RM: 'MYR', MYR: 'MYR', '马币': 'MYR', '馬幣': 'MYR', '令吉': 'MYR',
  S$: 'SGD', SGD: 'SGD', '新币': 'SGD', '新幣': 'SGD', '新元': 'SGD',
  RP: 'IDR', IDR: 'IDR', '฿': 'THB', THB: 'THB', 'บาท': 'THB', 'บ.': 'THB', BAHT: 'THB',
  '₱': 'PHP', PHP: 'PHP', P: 'PHP', '₫': 'VND', 'Đ': 'VND', VND: 'VND', 'VNĐ': 'VND',
  US$: 'USD', USD: 'USD', A$: 'AUD', AUD: 'AUD', HK$: 'HKD', HKD: 'HKD', NT$: 'TWD', TWD: 'TWD',
  '€': 'EUR', EUR: 'EUR', '£': 'GBP', GBP: 'GBP', 'JP¥': 'JPY', JPY: 'JPY', 'CN¥': 'CNY', CNY: 'CNY', RMB: 'CNY',
  '¥': 'JPY', '₩': 'KRW', KRW: 'KRW', '₹': 'INR', INR: 'INR', NZD: 'NZD', CAD: 'CAD', CHF: 'CHF',
  SEK: 'SEK', NOK: 'NOK', DKK: 'DKK', PLN: 'PLN', 'ZŁ': 'PLN', CZK: 'CZK', HUF: 'HUF', RON: 'RON', TRY: 'TRY',
  AED: 'AED', SAR: 'SAR', BND: 'BND', KHR: 'KHR', LAK: 'LAK', MMK: 'MMK', LKR: 'LKR', $: '$',
  KR: 'SEK', UAH: 'UAH', '₴': 'UAH', ILS: 'ILS', '₪': 'ILS', QAR: 'QAR', '៛': 'KHR', 'BT': 'THB',
};
const esc = (s) => s.replace(/[.*+?^${}()|[\]\\/]/g, '\\$&');
export const CUR = `(?:${Object.keys(CURRENCY).sort((a, b) => b.length - a.length).map(esc).join('|')})`;
export const NUM = '(?:\\d{1,3}(?:[,.]\\d{3})+(?:[.,]\\d{1,2})?|\\d{1,3}(?: \\d{3})+(?:,\\d{1,2})?(?![.\\d])|\\d+(?:[.,]\\d{1,2})?|\\.\\d{1,2})';
export const MONEY = `[-+]?\\s?(?:${CUR}\\s?[-+]?\\s?${NUM}|${NUM}\\s?${CUR})(?![\\d])`;

// What each {placeholder} stands for.
const OPEN = new Set(['account', 'date', 'words', 'any']);
const HOLES = {
  amount: `(?<amount>${MONEY})`,
  number: `(?<amount>[-+]?${NUM})(?![\\d])`, // an amount printed with no currency
  party: '(?<party>[^\\n]{1,120}?)',
  money: `(?:${MONEY})`, // any other figure: a balance, a fee, a total
  figure: `(?:[-+]?${NUM})`,
  account: '(?:(?! on )[\\w*•·●.…#xX\\/ -]){2,40}?',
  ref: '(?:[\\w./:#-]{1,60})',
  date: '(?=[^\\n]{0,24}\\d)(?:(?! on )[^\\n]){4,40}?',
  time: '(?:\\d{1,2}[:.]\\d{2}(?:[:.]\\d{2})?\\s?(?:[AP]\\.?M\\.?|WIB|WITA|WIT|น\\.?)?)',
  words: '(?:[^\\n]{1,160}?)',
  any: '(?:[\\s\\S]*?)',
  note: '(?:[\\s\\S]*?)', // what the sender typed: never looked at
};

// Letters followed by a separate accent mark, joined (Vietnamese alerts come
// both ways). Every base and mark that makes one letter.
export const JOIN = (() => {
  const out = {};
  const marks = ['\u0300', '\u0301', '\u0302', '\u0303', '\u0306', '\u0309', '\u031b', '\u0323'];
  const bases = new Set('aeiouyAEIOUY');
  for (let round = 0; round < 3; round++) {
    for (const b of [...bases]) for (const m of marks) {
      const j = (b + m).normalize('NFC');
      if (j.length === 1) { out[b + m] = j; bases.add(j); }
    }
  }
  return out;
})();
const JOIN_RE = /[A-Za-z\u00c0-\u024f\u1e00-\u1eff][\u0300-\u0323]/g;

export function tidy(s) {
  let t = String(s ?? '').replace(/[\u00a0\u2000-\u200a\u202f\u205f\u3000]/g, ' ')
    .replace(/[\u200b-\u200f\u2060\ufeff\u00ad]/g, '')
    .replace(/[’‘`´]/g, "'").replace(/[“”]/g, '"').replace(/\r\n?/g, '\n');
  for (let i = 0; i < 3; i++) t = t.replace(JOIN_RE, (x) => JOIN[x] ?? x);
  return t.replace(/[ \t]+/g, ' ').replace(/ ?\n ?/g, '\n').trim();
}

// "You paid {amount} at {party}.[[ Ref {ref}]]" to a regular expression that
// must cover the whole text. End a pattern with {any} to allow more words.
export function compile(pattern) {
  const src = tidy(pattern);
  let out = '', depth = 0, open = 0;
  const seen = new Set();
  for (let i = 0; i < src.length;) {
    if (src.startsWith('[[', i)) { out += '(?:'; depth++; i += 2; continue; }
    if (src.startsWith(']]', i)) { out += ')?'; if (--depth < 0) throw new Error(']] without [['); i += 2; continue; }
    if (src[i] === '{') {
      const end = src.indexOf('}', i);
      const inner = src.slice(i + 1, end);
      if (end < 0) throw new Error('{ without }');
      if (inner.includes('|')) out += `(?:${inner.split('|').map(lit).join('|')})`; // {paid|spent}
      else {
        if (!HOLES[inner]) throw new Error(`unknown {${inner}}`);
        const g = inner === 'number' ? 'amount' : inner;
        if (g === 'amount' || g === 'party') { if (seen.has(g)) throw new Error(`{${g}} twice`); seen.add(g); }
        out += OPEN.has(inner) ? `(?<open${++open}>${HOLES[inner]})` : HOLES[inner];
      }
      i = end + 1; continue;
    }
    let j = i;
    while (j < src.length && src[j] !== '{' && !src.startsWith('[[', j) && !src.startsWith(']]', j)) j++;
    out += lit(src.slice(i, j)); i = j;
  }
  if (depth) throw new Error('[[ without ]]');
  if (out.includes("'''")) throw new Error("''' in a pattern");
  return `^\\s*${out}\\s*$`;
}
function lit(s) { return esc(s).replace(/\s+/g, '\\s+'); }

export const DOLLARS = new Set(['SGD', 'USD', 'AUD', 'HKD', 'TWD', 'CAD', 'NZD', 'BND']);
export function money(raw, home) {
  const m = tidy(raw).match(new RegExp(`(${CUR})?\\s?[-+]?\\s?(${NUM})\\s?(${CUR})?`, 'i'));
  if (!m) return null;
  const tok = (m[1] || m[3] || '').toUpperCase();
  let currency = tok ? CURRENCY[tok] : home;
  if (currency === '$') currency = DOLLARS.has(home) ? home : 'USD';
  let n = m[2].replace(/ /g, '');
  const last = Math.max(n.lastIndexOf('.'), n.lastIndexOf(','));
  const tail = last < 0 ? 0 : n.length - last - 1;
  if (last >= 0 && (tail === 1 || tail === 2)) n = `${n.slice(0, last).replace(/[.,]/g, '')}.${n.slice(last + 1)}`;
  else n = n.replace(/[.,]/g, '');
  const amount = Math.round(Number(n) * 100) / 100;
  return Number.isFinite(amount) && amount > 0 && amount < 1e10 ? { amount, currency } : null;
}
export function party(raw) {
  const s = tidy(raw).split('\n')[0].replace(/^[\s:,\-]+/, '').replace(/[\s.,;:!?…。，\-]+$/, '').trim();
  return !s || (/^[\d\s*•·●.xX#\-/:]+$/.test(s) && !/^\d{1,4}$/.test(s)) ? '' : s.slice(0, 60).trim();
}

export function load(dir = here) {
  const files = [];
  for (const d of fs.readdirSync(dir, { withFileTypes: true })) {
    if (!d.isDirectory() || d.name === 'tests') continue;
    for (const f of fs.readdirSync(path.join(dir, d.name))) {
      if (f.endsWith('.json')) files.push({ file: `${d.name}/${f}`, ...JSON.parse(fs.readFileSync(path.join(dir, d.name, f), 'utf8')) });
    }
  }
  return files.sort((a, b) => (a.file < b.file ? -1 : 1));
}

// What a template leaves open ({party}, {words}, {any}, {account}, {date})
// may hold words that turn the alert into something else: "RM10 to SHOP was
// declined", "voucher expires". Those are never money. {note} is the free
// text a sender typed and is not looked at.
const STOP_WORDS = [
  '\\b(?:declined|rejected|unsuccessful|fail(?:ed|s|ure)?|cancell?ed|reversed|refunded|returned|voided|blocked|insufficient|pending|awaiting|on\\s+hold|scheduled|did\\s+not\\s+go\\s+through|(?:could\\s*n[o\']t|cannot|can\'t)\\s+be|not\\s+(?:yet\\s+)?(?:been\\s+|be\\s+)?(?:successful|completed|approved|processed|accepted))\\b',
  '\\b(?:gagal|ditolak|dibatalkan|batal|tertahan|tertunda|menunggu|(?:tidak|belum|tak|nggak|gak)\\s+(?:berhasil|berjaya|cukup|mencukupi)|hindi\\s+(?:matagumpay|natuloy)|kulang)\\b',
].join('|');
const STOP_PHRASES = '(?:失[败敗]|被拒|未成功|已取消|余额不足|餘額不足|[处處]理中|待[处處]理|[请請]求|优惠[券劵]|優惠券|ไม่สำเร็จ|ล้มเหลว|ปฏิเสธ|ยกเลิก|ไม่(?:เพียง)?พอ|ไม่อนุมัติ|รอยืนยัน|รอดำเนินการ|ถูกระงับ|kh[oô]ng\\s+th[aà]nh\\s+c[oô]ng|kh[oô]ng\\s+đ?d?[uủ]|từ\\s+chối|thất\\s+bại|đã\\s+h[uủ][yỷ]|đang\\s+(?:chờ|xử\\s+lý))';
const AD_WORDS = '\\b(?:vouchers?|coupons?|promo\\s+codes?|expires?|expiring|unlock|redeem|claim\\s+(?:now|it)|(?:with|for)\\s+(?:every|each)|your\\s+next|once\\s+you|when\\s+you|if\\s+you\\s+(?:spend|pay|use)|(?:tap|click|reply|approve)\\s+(?:here\\s+)?(?:to|now|yes)|kupon|baucar|tebus|klaim)\\b';
const NEW_SENTENCE = '[.!?]\\s+(?:This|It|Its|Tap|Add|Spend|Accept|Your|You|You\'ve|Please|Click|Reply|Get|Use|If|Payment|Transaction|Earn|Enjoy|Claim|Unlock|Redeem|Approve|Confirm|Anda|Sila|Klik|Ketik|Jangan|Nikmati|Dapatkan|Pembayaran|Transaksi|Transaksyon)\\b';
export const STOP = new RegExp(`${STOP_WORDS}|${STOP_PHRASES}|${AD_WORDS}`, 'i');
// In a name the plain words are allowed ("FAILED ARTIST CAFE"); they count
// only after a break or a joining word ("SHOP was declined", "SHOP (declined)").
export const STOP_NAME = new RegExp(`(?:[.,;:!?(\\-]\\s*|\\b(?:was|were|is|are|be|been|has|have|had|but|not|yet|did|could|cannot|tapi|namun|tetapi|belum|tidak|telah|sudah|nggak|gak|kerana|karena)\\s+(?:\\w+\\s+)?)(?:${STOP_WORDS})|\\b(?:could\\s*not|cannot)\\s+be\\b|(?:on\\s+hold|did\\s+not\\s+go\\s+through)|${STOP_PHRASES}|${AD_WORDS}|${NEW_SENTENCE}`, 'i');
// The same words in small letters, anywhere in a name: "SHOP insufficient balance".
export const STOP_SMALL = new RegExp(STOP_WORDS);
export const STOP_TITLE = new RegExp(`\\b(?:declined|rejected|unsuccessful|failed|cancell?ed|pending|on\\s+hold|insufficient|gagal|ditolak|dibatalkan|menunggu)\\b|${STOP_PHRASES}`, 'i');
export const IF_CLAUSE = /\b(?:if|jika|kalau|sekiranya|nếu)\b(?:(?! - )[^.!?\n])*|(?:如果|若|หาก)[^。.\n]*/gi;

// The templates the app uses, in the order it tries them: what is not money
// first. Unproven ones never reach the app.
export const live = (book) => {
  const ts = book.templates.filter((t) => t.status !== 'unproven');
  return [...ts.filter((t) => t.direction === 'none'), ...ts.filter((t) => t.direction !== 'none')];
};

const cache = new WeakMap();
export function ready(book) {
  let r = cache.get(book);
  if (!r) {
    r = live(book).map((t) => ({
      t,
      title: t.title ? [].concat(t.title).map((x) => new RegExp(compile(x), 'i')) : null,
      text: new RegExp(compile(t.text), 'i'),
    }));
    cache.set(book, r);
  }
  return r;
}

// { direction, kind, amount, currency, party, label, id } or null when no
// template fits (the app then falls back to its general rules).
export function read(books, { package: pkg, title = '', text = '' }) {
  const book = books.find((b) => b.packages.includes(pkg));
  if (!book) return null;
  const ti = tidy(title).slice(0, 300), tx = tidy(text).slice(0, 1200);
  for (const r of ready(book)) {
    const m = r.text.exec(tx);
    if (!m) continue;
    let mt = null;
    if (r.title && !(mt = r.title.map((x) => x.exec(ti)).find(Boolean))) continue;
    const { direction, kind, id } = r.t;
    if (direction === 'none') return { direction, kind, id };
    const g = { ...mt?.groups };
    for (const [k, v] of Object.entries(m.groups ?? {})) if (v != null) g[k] = v;
    const open = [mt?.groups, m.groups].flatMap((x) => Object.entries(x ?? {})).filter(([k, v]) => v != null && /^open/.test(k))
      .map(([, v]) => v).join('\n').replace(IF_CLAUSE, ' ');
    const who = g.party ?? '';
    if (STOP.test(open) || STOP_NAME.test(who) || STOP_SMALL.test(who) || (!r.title && !['refund', 'reversal'].includes(kind) && STOP_TITLE.test(ti))) return { direction: 'none', kind: 'other', id };
    const got = money(g.amount ?? '', book.currency);
    if (!got) continue;
    return { direction, kind, id, ...got, party: party(g.party ?? r.t.party ?? ''), label: LABEL[kind] ?? '' };
  }
  return null;
}
