# Duitful in Flutter: plan

The web app in `app/` stays the reference. Each Flutter screen should match what
it does there, and `DESIGN.md` still decides how it looks. The Flutter app lives
in `app_flutter/` and keeps the live store App ID `com.aydiljoe.duitful`.

## Screens, in build order

1. **Home glance**: balance hero (balance, spend bar, per-day figure, debt total
   and debt-free date), Today, Upcoming. Bottom bar: Home · Monthly · bubble ·
   Debts · Savings. *Static with fake data in this PR.*
2. **Middle bubble + 4-bubble radial**: tap fans out Scan · Money out · Income ·
   Kira/Docs. Hold opens voice (later).
3. **Money out sheet**: Spend / Split / Pay debt tabs, the same fields as
   `#add-dialog`.
4. **Income**: the `#income-dialog` form (amount, source, month, day, repeats).
5. **Debts**: list, avalanche order, payoff date (`simulateAvalanche`), Islamic
   financing rules from the web app.
6. **Savings**: goals, wallets card, investments.
7. **Settings**: theme, language, passcode, backup, CSV import/export, Pro.

## Reused as-is

- **The `/api` server** on Vercel: Billplz, licence signing, `/api/fx`,
  `/api/ai`. The Flutter app calls the same endpoints.
- **Split relay `/api/relay`**: same mailbox, same sealed payloads. Flutter must
  seal and open them exactly like `app/split.js` and `split/index.html`
  (AES-GCM, key after `~` in the link fragment).
- **`app/tax-data.js` figures**: the LHDN schedule JSON is read as data, not
  rewritten. It is still updated every Budget in one place.
- **CSV format** (`app/csv.js`): same header, same row types and `setting`
  rows, so people can move data from the web or Capacitor app to Flutter and
  back. The e2e round-trip rules still apply.

## What changes

- **Local encrypted storage**: the vault moves from WebView `localStorage` to
  an encrypted file or database on the device, with the key in Keychain /
  Android Keystore and the passcode still required.
- **In-app purchases**: a Flutter IAP plugin replaces
  `capacitor-plugin-cdv-purchase`. Same product IDs (`duitful_pro`, the AI+
  subscription) and the same `appAccountToken` / `obfuscatedAccountId` binding,
  so restore keeps working.
- **On-device OCR and AI**: Flutter plugins or platform channels replace
  DuitfulKit's Capacitor bridge. The Swift and Java in `native/` are the
  starting point: Vision, ML Kit, Gemini Nano, Foundation Models, speech.
- **Releases**: storeduo workflows. Until the switch they run only on a push
  to the `flutter-release` branch or by hand (Play internal testing,
  TestFlight internal testers), so they never clash with the Capacitor
  `release.yml` / `ios.yml`, which keep shipping. On switch day one PR removes
  those two and moves storeduo to tag or cadence releases.

## Open questions for you

1. ~~**Upgrading live users.**~~ Decided: both. Flutter reads the old
   WebView storage itself on first start (see "Moving data over" in
   `docs/flutter-progress.md`), and restore from iCloud, Drive or a CSV
   stays as the way in when that fails. A bridge update in the Capacitor
   app is still open: it isn't needed for the move, only extra safety.
2. **Build numbers.** Play needs a `versionCode` above the live one (time-based
   today), and TestFlight a higher build. What version do we start at (2.0.0?),
   and do we keep the time-based scheme?
3. **Backups.** Should Flutter read and write the same iCloud record
   (`Backup` / `duitful-backup`) and Drive file as the current app?
4. **Web licences.** Should Billplz (web) Pro licences unlock Pro in the
   Flutter app, as they do in the Capacitor app?
5. **Languages.** Should we turn `scripts/i18n/locales/*` into Flutter ARB
   files, so EN / MS / ZH come over with the first release?
6. **Themes.** Should the first release ship Light and Dark only, with Pastel
   and Ocean later?
7. **Kira.** Should the mascot be redrawn as Flutter painters, or should we
   ship the SVGs with a renderer package?

Progress, with a percentage: `docs/flutter-progress.md`.
