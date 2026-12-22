// What the server refuses to keep, whatever a phone or a store sends.
//
// The app already strips these before anything leaves the phone
// (app_flutter/lib/intake/scrub.dart). This is the second pass, for an old or
// altered app and for store reviews and TestFlight notes, which never went
// through the app at all.

const EMAIL = /[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi;
const LINK = /\b(?:https?:\/\/|www\.)\S+/gi;
const MONEY = /(?:\bRM|\bMYR|S\$|\bSGD|\bUSD|\$|\bRp|\bIDR|฿|\bTHB|₱|\bPHP)\s?\d(?:[\d,.]*\d)?(?:\s?(?:k|m|ribu|juta)\b)?|\b\d(?:[\d,.]*\d)?\s?(?:ringgit|sen|myr|rm)\b/gi;
// Any run of five or more digits, spaced or not: phone, account, card, NRIC,
// postcode, order number. Version and build numbers are sent in fields of
// their own, so nothing useful is lost.
const LONG_NUMBER = /\+?\d(?:[\s-]?\d){4,}/g;
// 1,234 or 12.50: a figure with a thousands comma or two decimals is money
// even with no currency beside it.
const BARE_MONEY = /\b\d{1,3}(?:,\d{3})+(?:\.\d+)?\b|\b\d+\.\d{2}\b(?!\.\d)/g;

function scrubText(value, max) {
  let t = typeof value === "string" ? value : "";
  t = t.replace(/\r\n?/g, "\n").replace(/[\u0000-\u0009\u000b-\u001f\u007f\u200b-\u200f\u202a-\u202e\u2066-\u2069]/g, " ");
  t = t.replace(EMAIL, "[email]").replace(LINK, "[link]").replace(MONEY, "[amount]")
    .replace(BARE_MONEY, "[amount]").replace(LONG_NUMBER, "[number]");
  t = t.replace(/[ ]{2,}/g, " ").replace(/\n{3,}/g, "\n\n").trim();
  return max && t.length > max ? `${t.slice(0, max - 1)}…` : t;
}

module.exports = { scrubText };
