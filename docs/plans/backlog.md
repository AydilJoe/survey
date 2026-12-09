# Duitful Roadmap & Backlog

Updated 9 Dec 2026. Only open work lives here; everything shipped is in
[`done/backlog-done.md`](done/backlog-done.md) (AI+ post-2.0 list, native
feel, assistant phases 1–3, native platform wins and Home cards moved there
on 9 Dec). Launch: **25 Dec 2026**.

---

## 1. Before launch (25 Dec)

### Store refresh for 2.0 + AI+

- **Screenshots.** Re-capture App Store iPhone + iPad (`marketing/app-store/`,
  `capture-ipad.mjs`) and Google Play (`marketing/google-play/`) in EN and BM:
  - 2.0: glance Home, the bubble + radial, Edit Home, first-run setup,
    Welcome to 2.0, Ocean theme
  - Kira (empty states, celebrations), voice entry and "Log & Split" in one
    sentence, streaks
  - AI+: Kira chat, Read again, payment screenshot, statement subscription
    spotter, restaurant split with SST / service
  - home-screen and lock-screen widgets, Siri / Control Center / Quick
    Settings, the iOS Share Extension, the redesigned split page

  Keep amounts synthetic. No real bank names, merchants or people.
- **Descriptions.** Update `APP_STORE_LISTING.md` and `PLAY_LISTING.md`
  (EN + BM: short description, full description, keywords, What's New), plus
  `llms.txt` and the landing page features list. Every claim must stay true:
  - on-device AI: Android = Gemini Nano; iPhone = receipts, voice and recap
  - Kira AI+ is cloud (opt-in, redacted, first-send preview per kind, photos
    sent as a smaller copy)
  - bank alerts = Android only

  Drop anything outdated (for example "Drive off on iPhone").
- **AI+ store details.** App Store privacy labels and Play Data safety
  re-checked against `1.108.0` (payment screenshots, BNPL and fund statement
  text, category words, recap facts); subscription screenshots per App Store
  rules.
- **Promo text and feature graphic.** Refresh the Play feature graphic and
  the App Store promotional text, with Kira and the festive look.
- **Owner, in the consoles:** paste the updated Play description into Play
  Console and the App Store description on the next App Store submission.

### Split ↔ wallets (owner, 9 Dec, from a "How to pay me" screenshot)

Today "How to pay me" (`state.split.payTo`, `splitRenderPayTo` in `split.js`)
is free text with no link to `state.wallets`, and a repayment
(`splitRecordRepayment`, `splitMatchIncoming`) lands in no wallet — so a bill
paid from Maybank leaves that wallet short by whatever friends paid back.

1. **Pick "Where to pay you" from your wallets:** bank / e-wallet wallets
   offered as rows (brand name filled from `walletBrands()`); only the account
   number or DuitNow ID is typed, once.
2. **Repayments land in a wallet:** default the wallet the bill was paid from
   (the linked spend's `walletId`), changeable; a wallet move in, still a
   settlement, never income; CSV round-trip.
3. **Tidy the sheet:** one row + "Add another" instead of four empty rows,
   the name field only while `state.split.me` is empty, translate the hint /
   "Where to pay you" / "Include these…" lines (currently English in MS/ZH).

### Owner decisions

- Send `1.108.0` to Android Production?
- TestFlight / App Review AI+ test limit (`SANDBOX_QUOTA_LIMITS`, 10 scans /
  50 actions): raise to 100 / 1,000 or keep? Paying subscribers already get
  100 / 1,000 (`QUOTA_LIMITS`); Smart replies stay at 2 actions each.

---

## 2. Native feel — deferred items (after 2.0 is fine)

From the 3b "webby" list (the rest shipped in `1.106.0`–`1.107.0`):

1. **13 `target="_blank"` links** open the system browser. An in-app browser
   needs `@capacitor/browser`, a new native plugin that only ships with a
   store build.
2. **Keyboard shoves layout.** `html.kb-open` rules already pin sheets and
   hide the bar; further tuning needs a real phone (the e2e check for the bar
   while typing is flaky).
3. **Brief flash before the splash on cold start.** The web side already
   paints the theme's colour on the first frame; the rest is the native
   launch screen → WebView handoff (Android `windowBackground` / a
   SplashScreen plugin), store build only.

A Flutter spike (Home, bubble, Money out) is a separate January question.

---

## 3. Waiting on the platforms

- **Assistant phase 4 — deep OS integration** ([`assistant-update.md`](assistant-update.md)):
  Apple Assistant Schemas (once Apple ships the personal-finance domain) and
  Android Jetpack `@AppFunction` for Gemini.

---

## 4. Later

- **Wallets v2 ideas** ([`wallets.md`](wallets.md)).
- **Home cards, if asked:** two small cards side by side on phones, per-card
  options beyond the goal picker.

---

## Someday / Parked

- **Natural-language search** (the next AI idea now that AI+ is out).
- **Self-improving community rules server** ([`self-improving-rules.md`](self-improving-rules.md))
  — deferred since Cloud AI+ already handles unknown layouts cleanly.
- **Bank alerts by SMS** — parked due to strict Google Play SMS permission
  review risk; Android notification capture + PDF import cover most users.
- **Jetpack Glance widgets** (Android) & **FinanceKit** (iOS, US/UK-only) — not
  needed right now.
