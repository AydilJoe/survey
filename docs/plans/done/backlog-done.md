# Done: completed backlog items

Moved out of `../backlog.md` on 20 Nov 2026. Completed plan files are in this folder too (`shorter-forms.md`, `statement-scans.md`).

## Split ↔ wallets — done 9 Dec 2026

1. **Pick "Where to pay you" from your wallets:** active bank / e-wallet wallets offered as rows in `splitRenderPayTo` with brand names filled from `walletBrands()` (only the account number or DuitNow ID is typed once), plus quick-add chips for un-added payable wallets; optional `walletId` stored on `state.split.payTo` and never leaked in share payloads.
2. **Repayments land in a wallet:** `splitRecordRepayment` / `splitSettleFromPayment` default to the linked spend/bill's `walletId` (changeable via `Landed in` in the inline repayment panel and "I've paid" confirm sheet; bank-alert settlements in `acceptSplitMatch` prefer `walletForPkg(p.pkg)`). Normal splits tag `walletId` on the repayment + income row; recurring splits book a `walletMove` in (settlement, never income). Full CSV round-trip for `splitPayTo` and `split-repay` `wallet_id`.
3. **Tidied "How to pay me" sheet:** 1 row + "Add another" instead of four empty rows, name field hidden behind `As {name} · change` when `state.split.me` is set, and a shorter hint.

## Translation clean-up: English built in script — shipped 1.64.2

Audited every UI script (`script.js`, `split.js`, `drive-sync.js`, `icloud-sync.js`, `tax.js`, plus verified `split-recurring.js`, `statement.js`, `wallets.js`, `recap.js`, `investments.js`), routed ~250 remaining JS-built English UI strings (capture cards, install guide, Pro celebration & store errors, FX preview/status, CSV import/export, biometric/lock/restore errors, split errors/QR/panels/progress, Drive & iCloud statuses) through `tr()`/`trn()` with natural Malaysian Bahasa Melayu and Simplified Chinese rows, and closed the regression gap with `scripts/build-i18n.mjs --lint` + runtime Malay/Chinese DOM assertions in `tests/e2e.mjs`.

## Tax: EA form scanner and AI relief matching

1. **EA form scanner — shipped 1.62.0.** Scan or pick the employer's Borang EA
   (PDF, photo or document scanner, read on the phone) on the Tax page; the
   year's salary (Section B total), PCB, EPF and SOCSO / EIS fill in one go,
   each figure shown with its EA line, a total that doesn't match its lines
   tagged Check. `app/ea-extract.js`, `taxOpenEa` in `tax.js`. Not done: no AI
   fallback (DuitfulKit has no generic prompt call to label figures), the EA is
   not kept in the receipt vault (there is no per-year document store), and
   zakat via salary (D3) is shown but not yet used.
2. **Tax AI relief matching — shipped 1.62.0.** Android only (Gemini Nano via
   `aiReadAlert`): spends the keywords miss get a suggested relief from that
   year's schedule only, cached per entry, tagged "Suggested by your phone's
   AI" in To check and the review; nothing is claimed without Yes.

## Recurring splits and scanned statements

1. **Recurring splits** (`recurring-splits.md`). Rent, utilities and
   subscriptions split every month: set up once, a monthly card to send
   requests, a who-paid grid, auto-tick from bank alerts, reminders, and only
   your share counted as spending. Target 1.59.0. Decisions confirmed 19 Nov:
   1 free / Pro unlimited, version 1 only, leftover sen to the organiser.
2. ~~**Scanned statements**~~ — **done in 1.57.15** (`statement-scans.md`):
   scanned PDFs, photos and the phone's document scanner, imported only when
   the balance check passes. Check OCR quality on a real phone.

## Shorter forms

The 8 heavy screens from the 15 Nov form audit, in two batches: see
`shorter-forms.md` (this folder). **Done**: batch A in 1.57.18, batch B in 1.57.19 and
1.58.0.

## Keyboard covering fields (fixed in 1.57.14, check on the Samsung)

Web-side fix, no new plugin: `trackKeyboard` in `script.js` watches
`visualViewport` and, while a text field is focused and the visible height
is well under the tallest seen at that width (touch screens only), sets
`html.kb-open` plus `--kb-top` / `--kb-vh`. `styles.css` ("On-screen
keyboard") then pins open dialogs to the visible area and caps their height
so they scroll, drops the tax step's min-height, and hides the bottom bar
under 440px. e2e simulates the keyboard by shrinking the viewport. Still to
do: confirm on the Android 16 Samsung (Tax → Your details step 1). If the
WebView there shrinks by its bottom margin *and* Chromium shrinks the visual
viewport again, the blank strip would remain; then the native fix is to stop
adding the IME inset to the WebView margin in `patch-android-play-vitals.mjs`
or add `@capacitor/keyboard`.

## Languages: Bahasa Melayu and Chinese (requested)

A user asked for Chinese on 16 Nov ("need to pay also can"). The app UI is
English only today; Malay exists for the landing page, guides and store
release notes, but not inside the app. Plan:

1. Add a small i18n layer (string table per language, `t("key")`, language
   picker in Settings, defaults to the phone's language), then move the UI
   strings out of `app/index.html` and `app/script.js` screen by screen.
2. Bahasa Melayu first (copy and translation habits already exist), then
   Simplified Chinese (Malaysian Chinese users).
3. Keep languages free for everyone, never Pro-gated.
4. Bank-alert parsing is separate and already handles English + Malay
   wording; Chinese bank alerts would need their own patterns if they exist.

Large: many strings; do it in stages (Home, add entry, Settings first).

**Stage 1 done (18 Nov 2026, v1.57.1)**: engine (`app/i18n.js`), picker in
Settings → Preferences, Malay + Chinese for the passcode screen, header, tab
bar, Home, Add entry and Settings, e2e coverage. See CLAUDE.md "Languages".
**Tax done (18 Nov 2026, v1.57.2)**: page, dialogs, Home tax card, reminders, every relief (Malay per LHDN wording). **Monthly done (v1.57.3)**: income, recurring, calendar, budget pools, Home budget summary. **Debts done (v1.57.4)**: list, add form, payoff plan, Home debt card, Islamic terms, free-limit lines. **Savings done (v1.57.5)**: goals, investments, retirement plan, zakat. **All entries done (v1.57.6)**. **Reports done (v1.57.7)**. **Pro / passcode / milestone sheets done (v1.57.8)**. Next stages, in order:
**Setup / tour / edit / search done (v1.57.9)**. **Scan / statement / bank-alert sheets done (v1.57.10)**. **Split done (v1.57.11)**. **Reminders done (v1.57.12)** — every screen,
sheet and reminder is now in all three languages. **Native notifications done
(v1.57.13)**: the app sends the Android quick-add notification, "says they
paid" (Android + iPhone) and the iPhone scan sheet their words. Left in
English: Siri phrases, intent titles and widget labels (compiled into the
app; would need a string catalog and follow the phone's language). Category
suggestions stay English for now: tax-relief matching reads category words.

## Wallets / accounts (user request, 19 Nov 2026) — shipped in 1.60.0

Version 1 built: see `../wallets.md` (plan, data model, open questions).

A Pro-trial user asked for separate balances per place money sits: TNG
eWallet, MAE, bank accounts, cash. (Budget pools are spending envelopes,
not where money sits.)

Idea:
- Wallets with an opening balance (Cash, TNG, MAE, Maybank…); every entry
  can name its wallet; balance = opening + in − out, with "Adjust to actual"
  to fix drift (books a visible adjustment, never silently).
- Auto-capture fills the wallet from the alert's app (TNG alert → TNG
  wallet); "Moved" cards become transfers between two wallets; statement
  import picks the wallet once per statement. `state.ownAccounts` names can
  map to wallets.
- Free: up to 3 wallets; Pro: unlimited (follow the no-bait-and-switch
  rules; wallets made during the trial keep working, only adding stops).
- Privacy: balances only in the vault; never on widgets or notifications.
- All three languages; CSV and backup carry wallets.


---

# Moved out of `../backlog.md` on 9 Dec 2026

Everything below shipped (or was checked) by `1.108.0`. The owner tested the
phone items on real devices on 9 Dec 2026: iPhone `1.64.0` Apple Vision scanning,
the Android 16 Samsung keyboard fix, crooked-photo OCR on scanned statements,
`1.107.0` native feel (swipe to close, scroll memory, haptics, no bounce, no
iPhone field zoom, system pickers, long-press, Android blur) and `1.108.0` AI+
reads against the live model.

## 1. Duitful AI+ — Unified AI & Gemini Subscription

Full plan: [`cloud-ai-subscription.md`](cloud-ai-subscription.md).

One smart AI path for **iPhone/iPad, Android, and Web**: uses **Paid Gemini API**
when subscribed to AI+, and falls back automatically to on-device AI (Apple
Intelligence / Gemini Nano) or offline rules when off, offline, or at cap.
Same privacy rules everywhere: client-side redaction (IC, card/account numbers,
email, phone), zero server prompt logging, zero Google model training, and
nothing saved without the user's tap.

- **Pricing & Pro bundle:** **RM 4.90/mo** or **RM 45/yr** (includes all Pro
  features while active). One-time **Lifetime Pro (RM 19.90)** stays available;
  existing Lifetime Pro owners get a loyalty rate (**RM 3.90/mo** or
  **RM 35/yr**) and keep Lifetime Pro forever if they ever cancel AI+.
- **Monthly quota:** **100** document/receipt Vision scans (`gemini-2.5-flash`)
  + **1,000** smart text/voice actions (`gemini-2.5-flash-lite`) per month
  (worst-case API cost ~RM 1.44/mo; typical ~RM 0.22/mo).
- **3-device pairing (no accounts):** subscribe via App Store / Google Play on
  mobile, unlock Web + up to 3 devices via a 1-tap 6-digit / QR pair code.
- **Launch AI features (v1 — shipped `1.74.0`–`1.81.0`):**
  1. **Universal Vision scanner** (receipts, PDF/scanned & unknown-layout bank
     statements, Borang EA, loan / PTPTN letters)
  2. **Voice & sentence entry** (*"dua belas ringgit nasi lemak"*,
     *"Ali dinner split RM45"*)
  3. **Smart split & cleanup** (match bank-alert sender names like
     *"MUHAMMAD ALI BIN ABU"* → *"Ali"*, tidy messy split-by-item receipt lines
     like *"2X TEH O AIS"*, and clean bank payee names like `PYMT*GRAB 8812 KL`
     → `Grab`)
- **Duitful 2.0 in-scope (shipped: statement ↔ debt / bill matching in `statement.js`, Kira chat `kira-ask` 1.99.0):**
  1. **Statement ↔ Recurring & Debt reconciliation:** match bank statement rows
     to `state.debts` (records real debt payment & lowers balance) and
     `state.expenses` (marks recurring bill paid & updates variable amounts)
     instead of double-counting as daily spend, with optional AI+ matching for
     cryptic bank references.
  2. **Kira real-assistant tools (`kira-ask`):** client-side redacted summaries
     + structured intent router on `/api/ai` so Kira can answer real personal
     questions (LHDN tax relief gaps & how to maximize claims, debt payoff
     strategy, spending Q&A) and run any app action (log spend/income/split/pay
     debt, open scanner or docs) without raw PII leaving the phone.
- **AI+ post-2.0 improvements (backlog — all reuse `/api/ai`, same redaction & confirm-before-save rules):**
  Batch A shipped in **`1.108.0`**: items 1, 2, 4, 8 and the "Retry with
  AI+" half of 9 (details in `CLAUDE.md`, "AI+ batch A (1.108.0)").
  Batch B shipped in the same **`1.108.0`**: items 3, 5, 6, 7 and the batch
  half of 9 (details in `CLAUDE.md`, "AI+ batch B (1.108.0)"). All nine are done.
  1. ✅ **Shipped `1.108.0`** (`transfer-read`, Kira & Docs → Payment
     screenshot, share-in third choice). **Bank & e-wallet screenshot reader:** paste or share a MAE, DuitNow,
     TnG eWallet, GrabPay, or SPayLater transfer screenshot to extract amount,
     payee, date, and wallet.
  2. ✅ **Shipped `1.108.0`** (printed SST / service lines spread by item, in
     sen, leftover to the organiser). **One-tap restaurant receipt → split bill:** extract line items from a
     group receipt and split SST (6–8%) + 10% service charge proportionally
     across friends.
  3. ✅ **Shipped `1.108.0`** (`cat-pick`: a "Kira suggests" chip on statement
     rows and bank-alert cards, a toast after an "Others" spend; cached per payee,
     learns into Talk to Kira). **Smart category & wallet picker:** match messy merchant names to the
     user's own category list and usual wallet (sending only redacted payee +
     category names, never balances).
  4. ✅ **Shipped `1.108.0`** for iPhone and the web (`tax-match`, "Suggested
     by Kira AI+"; Android keeps the on-device matcher). **LHDN tax-relief receipt detector:** flag receipts that qualify for
     Malaysian tax relief (medical, books, sports, lifestyle, childcare,
     broadband) for 1-tap tagging.
  5. ✅ **Shipped `1.108.0`** (`fund-read`, text only: Kira & Docs row and the
     Investments card; updates a holding or sets a goal). **EPF / ASB / Tabung Haji statement reader:** import annual statements or
     dividend PDFs straight into Savings / Investments.
  6. ✅ **Shipped `1.108.0`** (`bnpl-read`, text only: Kira & Docs row and
     share-in; fills the Add Debt pay-later form). **BNPL & installment reader:** read SPayLater, Atome, or credit-card EPP
     statements into **Debts** with remaining months and due dates.
  7. ✅ **Shipped `1.108.0`** (`recap-write` on the Reports recap card, once a
     day, `recapTextOk` on both ends). **Kira monthly spending recap:** warm EN / BM / ZH summary built from
     aggregated category totals only (never raw transactions or account data).
  8. ✅ **Shipped `1.108.0`** (local detection in statement review, AI+ only
     tidies the name). **Forgotten subscription spotter:** detect recurring charges during bank
     statement import and offer to add them to Recurring Bills.
  9. ✅ **Shipped `1.108.0`**: "Retry with AI+" (receipt, statement, EA) in
     batch A; batch capture (2–5 receipts, several statement PDFs) in batch B. **Batch capture & 1-tap "Retry with AI+":** upload 3–5 receipts or
     multiple statement months at once, and surface a quick fallback button
     whenever on-device OCR/parsing has low confidence.

## 2. Assistant Update — Siri, Google Assistant & Gemini (4 Phases)

Full plan: [`assistant-update.md`](assistant-update.md).

- ~~**Phase 1 — Core Voice Actions & Quick Controls (iOS + Android, Offline):**~~
  **Shipped in `1.69.0`** (`Category` `AppEnum`, `Wallet` `AppEntity` names
  only, `NoSpendTodayIntent`, iOS 18+ Control Center `ControlWidget`, EN/BM/ZH
  Siri phrases, Android `shortcuts.xml` `OPEN_APP_FEATURE` App Actions, and
  Android Quick Settings `TileService`).
- ~~**Phase 2 — Natural Voice & Sentence Entry (On-Device + Cloud AI+):**~~
  **Shipped in `1.70.0`** (`app/voice.js`, `duitful://action/voice?text=...`,
  Home **Voice** button, offline EN / BM / Manglish / 中文 + spoken-number
  parser, and `aiCloudRun("voice-compound")` hook ready for AI+).
- ~~**Phase 3 — Multi-Step "Log & Split with Ali" (Cloud AI+):**~~
  **Shipped in `1.70.0`** (local math verification, linked spend + split
  creation, 1-tap **Save & send to Ali** opening WhatsApp / Share, and iOS
  Shortcuts `DuitfulCreateSplitRequestIntent` output chaining).
- **Phase 4 — Deep OS Integration:**
  iOS 18+ **No spend today** Control Center button shipped in `1.70.0`.
  Apple Assistant Schemas (once Apple ships the personal-finance domain) and
  Android Jetpack `@AppFunction` for Gemini wait for OS SDK availability.

## 3. Native Platform Wins (3 Items)

1. ~~**Google Drive backup & sync on Apple (iPhone / iPad):**~~ **Shipped in
   `1.68.0`** (`DRIVE_CONFIG.iosEnabled: true` in `app/drive-config.js`,
   offering Google Drive alongside iCloud for cross-platform sync; verify on
   TestFlight / App Review).
2. ~~**iOS Share Extension:**~~ **Shipped in `1.68.2`** (`DuitfulShare` Share
   Extension target + App Group `group.com.aydiljoe.duitful` in
   `scripts/patch-ios.mjs`, `DuitfulKitPlugin.takeSharedFiles`, and
   `fastlane/Fastfile`).
3. ~~**Android unbundled ML Kit Text Recognition v2 (Play Services):**~~
   **Shipped in `1.68.1`** (`DuitfulKitTextReader.java` via Play Services Latin
   + Chinese models; removed `@pantrist/capacitor-plugin-ml-kit-text-recognition`
   for a smaller APK).

## 3b. Native Feel for 2.0 — the "webby" list (added 8 Dec 2026)

Audit of what still feels like a website inside the Capacitor shell. Plan: fix
these in 1.106–1.107 and keep Capacitor for 2.0 (25 Dec); a Flutter spike
(Home, bubble, Money out) is a separate January question.

**Big — fix first**
*Items 1–2 shipped in `1.106.0` (`app/native-feel.js`). Item 5 already
existed (`animatePanels` in `switchTab`'s click handler). `1.107.0` shipped
6–12, 15–17 and 19–21, kept 3–4 on purpose and deferred 13, 14 and 18
(reasons inline).*

1. ~~**Android Back button:**~~ shipped `1.106.0`. only first-run setup listens (`onboarding.js`
   `setupGoBack`). Back should close the open sheet, then go back a tab, then
   leave the app; add a `history` / `backButton` stack (no `popstate` today).
2. ~~**Browser `confirm()` pop-ups:**~~ shipped `1.106.0` (all 22). Reset ×2 (`script.js`), Drive / iCloud
   restore + disconnect (`cloud.js`), CSV replace (`csv.js`), delete holding
   (`investments.js`), duplicate receipt (`ocr.js`), end recurring split
   (`split-recurring.js`), AI+ (`ai-cloud.js`). Replace with one in-app
   confirm sheet (danger style for Reset / restore).
3. **Web `<select>` dropdowns (39):** kept on purpose `1.107.0`. Inside
   WKWebView and Android WebView a `<select>` already opens the system picker
   (iOS wheel, Android dialog); a custom sheet would be less native and break
   every `selectOption` / `.value` caller. Only the closed field was restyled
   (44px, token chevron).
4. **Date / month inputs (13):** kept on purpose `1.107.0`, same reason: the
   system calendar / wheel is the native picker. Closed field restyled to match.
5. **No tab transition:** `switchTab` just swaps → short slide / fade
   (reduced motion: none).
6. ~~**Sheets can't swipe down to close:**~~ shipped `1.107.0` (`nfSwipe*`,
   through the same cancel step as Back; voice, scan, radial, setup, Kira wait
   excluded). Grab handle not drawn (would crowd 360px sheet heads).

**Medium**
7. ~~**Sticky hover:**~~ shipped `1.107.0`: all 93 `:hover` rules inside
   `@media (hover: hover)` (e2e enforces).
8. ~~**Few haptics:**~~ shipped `1.107.0`: tab switch, checkbox, delete, save,
   swipe-to-close (radial pick already had one), all through `kiraHaptic`.
9. ~~**Scroll position lost per tab:**~~ shipped `1.107.0` (`tabScrollY`).
10. ~~**Edge bounce / glow:**~~ shipped `1.107.0` (`html.is-native`).
11. ~~**No `text-size-adjust`:**~~ shipped `1.107.0` (stops font boosting; Android WebView `textZoom` still follows the system font scale), plus 16px fields on iOS.
12. ~~**Number fields (54):**~~ shipped `1.107.0`: no spinners; signed fields
    lost `inputmode="decimal"` (no minus key on iPhone's decimal pad).
13. **13 `target="_blank"` links** open the browser → deferred: Capacitor
    already hands them to the system browser; an in-app browser needs
    `@capacitor/browser`, a new native plugin that only ships with a store
    build and can't be verified on iOS in CI.
14. **Keyboard shoves layout:** deferred. `html.kb-open` rules already pin
    sheets and hide the bar; further changes need a real phone (the e2e check
    for the bar while typing is flaky).

**Small polish**
15. ~~Card text selectable on long press~~ shipped `1.107.0` (`html.is-native`).
16. ~~Long-press on images~~ shipped `1.107.0`.
17. ~~Focus rings flash on tap~~ checked `1.107.0`: every ring is already
    `:focus-visible` and the tap highlight is off since `1.105.1`; the only
    `:focus` rules left are on fields or turn the outline off.
18. Brief flash before the splash on cold start → deferred: the web side
    already paints the theme's colour on the first frame (inline splash +
    `theme-boot.js`); the rest is the native launch screen → WebView handoff
    (Android `windowBackground` / a SplashScreen plugin), store build only.
19. ~~Toasts look like web banners~~ shipped `1.107.0` (snackbar).
20. ~~Long lists~~ shipped `1.107.0` as `content-visibility: auto` on
    All entries and statement review rows (rows stay in the DOM).
21. ~~Heavy `backdrop-filter` blur~~ shipped `1.107.0` (`html.is-android`).

Status (9 Dec): everything shipped or kept on purpose except 13, 14 and 18,
which wait for a store build / real phone (after 2.0 is fine).

## 5. Customisable Home cards — shipped in v1.101.0

Owner, 29 Nov 2026: "Can we make the home cards customizable? User can add tax relief card, or debt remaining, or goal, or reports, or anything else."

- **What:** Home keeps today's default glance (hero, Today, Upcoming, Top spending), and the person can add, remove and reorder cards from a small set. An "Edit Home" button sits at the bottom of Home, and a long-press on a card does the same.
- **Card ideas, each reusing what the app already computes:**
  - **Tax relief:** claimed vs. this year's limits, plus the next deadline (`tax.js`)
  - **Debts:** total left and the debt-free date (avalanche)
  - **A savings goal:** progress bar; pick which goal
  - **This month's report:** the recap lines (`recap.js`)
  - **Wallets:** balances (`walletBalance`, shown through `amt()` so hidden-amount mode still works)
  - **Budget pools:** what's left in each pool
  - **Streak:** the check-in streak
  - **Split requests:** who still owes you
  - **Net worth:** savings, investments and wallets minus debts
- **Rules:**
  - Cards only show; tapping one opens its tab. No forms on Home (2.0).
  - **Free gets every card** (owner, 29 Nov).
  - **Saved in the vault** (owner, 29 Nov), so the layout comes back after a restore. A missing layout means the default Home.
  - Tokens only. 360px in EN/MS/ZH, dark and Pastel. Reduced motion for drag-to-reorder, with up/down buttons as the accessible path.
  - One Kira per screen still holds.
- **Shipped in v1.101.0** (`app/home-cards.js`), built before the freeze: all nine cards above, Edit Home (button + long press, never on Kira), ↑ / ↓ / remove / Reset, drag only with motion allowed, `state.homeLayout` in the vault and the CSV (`setting,homeLayout`). The default Home is unchanged until someone edits it.
- **Later, if asked:** two small cards side by side on phones, per-card options beyond the goal picker.
