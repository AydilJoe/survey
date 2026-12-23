# Store listing & landing copy

The Play Store section is current as of v1.46 (tax relief, Islamic finance,
split bills). The landing copy below is an older draft. Neither is published
until pasted into Play Console / the site by hand.

The change in one line: the current copy is a feature list written in nobody's
voice. Every sentence is true, balanced and complete, which is exactly what
makes it read as generated. These drafts have an author and a grievance.

---

## Pick an identity level first

Everything below is written at **Level 2**. Swapping down is a two-word edit.

| | What appears publicly | Trust signal |
|---|---|---|
| **1 — Anonymous** | "Built in KL by one person" | Weak. Still better than nothing. |
| **2 — First name** | "I'm Aydil" | Strong, low exposure. |
| **3 — Name + face** ← shipped | Name + photo in the hero | Strongest. Chosen. |

For a finance app the author *is* the trust story, so this is the one decision
that matters more than any wording below. Level 2 gets most of the benefit
without putting your face on a debt tracker forever.

---

## Landing page

### Hero (replaces `.hero-sub` in `index.html`)

Keep the `<h1>` — *"Be duitful with your duit"* is the best line on the site.

> Every budgeting app I tried wanted my bank login. So I built one that can't
> have it. There's no server for your money to sit on — it's encrypted on your
> phone and it stays there. The code is on GitHub if you'd rather check than
> trust me.

Why this and not the old version:

- **Opens with a grievance, not a feature.** "Wanted my bank login" is a thing
  a real person got annoyed by. Nobody generates a complaint.
- **Turns privacy into a consequence, not a bullet.** "There's no server for
  your money to sit on" is a stronger claim than "encrypted on-device" because
  it says what *can't* happen.
- **"Check than trust me"** invites the suspicion instead of arguing with it.
  Open source is your best asset and it's currently the fourth sentence.

### Optional footer line

> Duitful is one person in Kuala Lumpur, not a company. No investors, no data
> deals, no growth team. If it breaks, you're emailing me.

---

## Play Store

Paste-ready. Plain text, one line per paragraph (Play re-wraps it; hard line
breaks mid-sentence were what made the old listing ragged).

### Title (30 char limit)

```
Duitful: Budget & Debt Tracker
```
30 characters. Alternative: `Duitful: Money & Debt Tracker` (29).

### Short description (80 char limit)

No "free", "no subscription", "lifetime" or RM figure here — an earlier one was
rejected for *"keywords that indicate price or promotion"*.

EN (75 chars — recommended for 2.0):
```
Meet Kira: track daily spend, debts, tax & split bills. Encrypted on phone.
```

BM (78 chars):
```
Kenali Kira: catat belanja, hutang, cukai & bahagi bil. Disulitkan di telefon.
```

Previous picks:
```
Your daily spend, debts and tax claims. Encrypted on your phone, no account.
```
76 chars.

### Full description

Do not hard-code the Pro price: the store shows it per region (RM 15.99–19.90).

```
How much can I actually spend today?

Duitful answers that. Tell it what comes in and what's already spoken for — rent, bills, a car loan — and it shows what's left, and roughly what that is per day. Log a lunch, watch the number move.

I built it because every budgeting app I tried wanted my bank login. Duitful has no server and no account. Your income, debts, spending and receipts are encrypted on your phone with a passcode only you know, so there is nowhere for them to go. I couldn't read your data if you asked me to. The code is public at github.com/AydilJoe/survey. Don't trust me — check.


Day to day
• Add a spend in a couple of taps, or from the notification shade without opening the app
• See what's left this month and what that is per day
• Budget pools, a spending calendar, and reports by category and trend
• A home-screen widget for quick adds
• Privacy mode hides every amount before you hand someone your phone

Get out of debt
• Cards, car loans, PTPTN and pay-later plans in one list
• Avalanche payoff: highest rate first, minimums rolled forward, and the month you'll be debt-free
• Atome, SPayLater and other pay-later plans show how many payments are left and when each is due

Tax time, sorted
• Spots spending that counts as LHDN tax relief — books, gym, medical, insurance, SSPN, PRS and more — and asks if you want to claim it
• Keeps the receipt with the claim, encrypted on your phone
• Estimates your refund from your income and the PCB already deducted
• Checks in every November and before e-Filing opens, so nothing slips
An estimate for planning, not tax advice. Check LHDN's figures before you file.

Split a bill, no sign-ups
Send a link. The whole request travels inside the link itself — no accounts, no server, and your friends don't need the app. They tap "I've paid" and you confirm.

Scan a receipt
The total, date and shop are read on your phone, then checked against the receipt's own numbers. Nothing is uploaded. Split it by item if you ate different things.

On-device AI, private by design
On supported phones (Gemini Nano through Google's on-device AI), Duitful asks the phone's own model about a receipt that is hard to read, a bank alert in a new format, or a voice entry Kira isn't sure of, and spots money moved between your own accounts. It never invents an amount: the figure must be printed on the receipt or alert. It runs on your phone, nothing is uploaded, and you can switch it off in Settings. On other phones everything works the same, with Duitful's own rules.

Islamic finance and zakat
• Murabahah, tawarruq, BBA and AITAB facilities as a real debt type, with ibra' on early settlement worked out properly instead of a conventional rate pretending to fit
• Zakat on wealth: nisab, haul and the 2.5%, using the gold price you enter
These are free for everyone and never behind the paywall.

Also
Savings goals, investments (ASB, EPF, Tabung Haji, unit trusts, shares — values you type in, no price lookups), fingerprint unlock, and it all works offline.

Optional, and off until you switch it on
• Bank and e-wallet notifications: Duitful reads notifications from a short list of bank and e-wallet apps on your phone and drafts entries for you to approve. Nothing leaves the phone.
• An encrypted backup to your own Google Drive.


Free and Pro
Free: 3 debts (one can be a pay-later plan) and your debt-free date, reminders, 5 savings goals, 3 investments, 5 receipt scans and 1 bank statement import a month, 3 wallets (cash, TNG, MAE, bank). Pro is a one-time in-app purchase — no subscription — that adds every debt, pay-later plans, automatic backup, unlimited scans, statement imports, goals and investments, wallets, budget pools and other currencies.

I'm Aydil, in Kuala Lumpur. Duitful isn't a company: no investors, no ad network, no data partners. If something's broken or wrong, tell me and I'll fix it.
```

~3,700 of 4,000 characters (the on-device AI paragraph added in 1.56.1; paste by hand in Play Console). Facts checked against the code: free limits are
5 savings goals, 3 investments and 5 receipt scans a month, with debts
never limited
(`FREE_*` constants in `app/script.js`); zakat uses a gold price the user
types; notification capture and Google Drive backup are both opt-in.

### What's new (500 char limit)

For 1.46.1 (version code 44). Covers everything since the last Play
release, v1.40.x: tax (1.45–1.46), split bills and shorter links
(1.42–1.44), one-tap receipt scans (1.41).

English (en-US), 436 chars:

```
What's new in 1.46
• Tax relief, caught as you spend: Duitful spots LHDN reliefs, keeps receipts encrypted on your phone and estimates your refund
• Tax has its own page, with a check-in in November and before e-Filing
• Split a bill with the group in one message; friends tap "I've paid"
• Split links are half the length and look like a person sent them
• Scan a receipt and save it in one tap
• Privacy mode now hides tax amounts too
```

Bahasa Melayu (ms-MY), 431 chars:

```
Apa baru dalam 1.46
• Pelepasan cukai dikesan semasa berbelanja: Duitful cari pelepasan LHDN, simpan resit tersulit di telefon dan anggar bayaran balik
• Cukai ada halaman sendiri, dengan peringatan November dan sebelum e-Filing
• Bahagi bil dengan kumpulan dalam satu mesej; kawan tekan "Saya dah bayar"
• Pautan bahagi bil separuh lebih pendek
• Imbas resit dan simpan dengan satu tekan
• Mod privasi kini sorok jumlah cukai juga
```

---

## Play Data safety (update when Duitful AI+ launches)

- **Default (Free & Lifetime Pro):** No financial vault data is collected or shared. On-device OCR, statement parsing, and Gemini Nano run locally on the phone.
- **Microphone / Talk to Kira (1.80.0 / 1.88.0, `RECORD_AUDIO`, asked at first use):** Android's `SpeechRecognizer` turns a spoken spend into text; on-device recogniser first (Android 12+), else the phone's speech service with "prefer offline". Only a numeric RMS level (`0..1` from `onRmsChanged`) is read on the device to draw the voice waves. Duitful never records, stores or uploads the audio, and nothing reaches Duitful's servers, so **Audio → Voice or sound recordings: not collected** by the developer. The speech service's own processing (when the phone has no offline model) is the system provider's, described in the privacy policy.
- **Optional Duitful AI+ (`duitful_ai` subscription, off by default):** Only when the user subscribes and explicitly enables Duitful AI+ in Settings, Duitful sends a single redacted receipt/document/payment-screenshot image or short text snippet (including the text of pay-later / instalment and EPF / ASB / Tabung Haji statements) (including optional Kira Q&A with redacted summary figures, cleared when the voice sheet closes) over HTTPS to `/api/ai?op=run` (Google Paid Gemini API, no model training).
  - **Processed ephemerally:** Yes (Duitful stores zero request bodies, images, or outputs; only numeric monthly quota counters and 10-minute single-use pair codes).
  - **Encrypted in transit:** Yes (TLS / HTTPS).
  - **Shared with third parties for ads/tracking:** No.
  - **Optional / user-controlled:** Yes — off by default, previewed before first send of each kind, and can be switched off anytime in Settings.
- **Purchase verification and the anonymous purchase id (1.80.0):** every Play purchase carries an `obfuscatedAccountId`, the UUID form of a random id the app makes and keeps in the encrypted vault (`state.purchaseId`; never derived from a name, email, device id or anything personal). For a Duitful AI+ subscription the app sends the Play purchase token and that id to `/api/ai?op=verify-sub`, which checks the token with Google and stores the plan, expiry, the id and up to three device slots. Declare **Financial info → Purchase history** and **Personal info → User IDs** as *collected*, *not shared*, purpose **App functionality**, *processed ephemerally: No* (kept with the subscription record), *required for AI+ only*, *encrypted in transit*.

## Play Data safety: usage counts (2.0 Flutter app, before it ships)

- **What:** only after the person taps *Keep on* on the Home notice (or turns on Settings → Share usage counts), the app sends event names from a fixed list (`api/_lib/usage/events.js`) with the day, platform, app version, whether it is a tester's install or one from the store (needs the matching words in privacy section 4.10 live first) and a random install ID made on the phone (not the purchase id) to `/api/admin/ops/?op=usage-ingest`. No amounts, names or typed text; no IP stored; expires after 120 days.
- **Declare:** **App activity → App interactions** and **Device or other IDs**, each *collected*, *not shared*, purpose **Analytics**, *processed ephemerally: No*, *optional* (the user can turn it off), *encrypted in transit*.

## Play Data safety: crash reports and Send feedback (2.x, before it ships)

- **What:** only when the person presses send, or has turned on Settings → Always send crash reports. A crash report is the error's type, one reason from a fixed list, stack lines (code names), the screen, the app version and a random ID made for this (not the usage-count ID, not the purchase id); never the error's own message. Feedback is what the person writes, after amounts, numbers, contacts, names and entry text are taken out on the phone. Both go to `/api/admin/ops/?op=intake-ingest`; no IP stored; expires after 120 days.
- **Declare:** **App info and performance → Crash logs**, purposes **App functionality** and **Analytics**; **App activity → Other user-generated content**, purpose **App functionality**; add **App functionality** to **Device or other IDs**. Each *collected*, *not shared*, *processed ephemerally: No*, *optional*, *encrypted in transit*.
- Crash data Google collects itself for Android vitals is not declared by the developer.

## What this does NOT fix

The look. A person who reads the words will trust it more; a person who only
glances at the screenshots still sees the same generic cream-and-terracotta
card grid.

Copy is the cheap half. The visual identity is the slow half, and it's worth
doing before the screenshots get shot.
