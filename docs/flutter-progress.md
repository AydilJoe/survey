# Flutter migration progress

How far `app_flutter/` is from replacing the Capacitor app. Each line has a
weight (they add up to 100); a line counts only when it is done, matches the
web app in `app/` and has tests. Plan: `docs/flutter-plan.md`.

**Done: 23 %**

| Done | Weight | Part |
| :--: | -----: | ---- |
| ✅ | 2 | Theme and design tokens (light, dark) |
| ✅ | 2 | App shell and bottom bar (Home · Monthly · bubble · Debts · Savings) |
| ✅ | 3 | Home layout: hero, Today, Upcoming |
| ✅ | 3 | Release setup: storeduo workflows, Fastfile, PR check |
| ✅ | 4 | Data model and core maths (state coercion, payoff plans incl. Islamic, hero, Upcoming), checked against the web code |
| ✅ | 2 | Vault encryption in the web app's format (PBKDF2 250k, AES-GCM) |
| ✅ | 2 | Home drawn from real data |
| ✅ | 5 | Storage on the phone, lock screen, passcode, open mode, fingerprint / face, auto-lock, reset |
|    | 4 | CSV import and export, same file as the web app |
|    | 2 | Bubble and the four-bubble radial |
|    | 4 | Money out sheet: spend, pay debt, to savings |
|    | 2 | Income sheet |
|    | 4 | Monthly tab: income, bills, copy last month |
|    | 6 | Debts tab: list, add / edit, payoff plan, Islamic financing, paid off |
|    | 4 | Savings tab: goals, investments, budget pools |
|    | 3 | Wallets |
|    | 3 | Settings and the ☰ menu (incl. change / turn off passcode and the fingerprint switch; the vault already supports them) |
|    | 3 | All entries, search, Reports, monthly recap |
|    | 4 | Languages: English, Bahasa Melayu, Chinese |
|    | 3 | Reminders (local notifications) |
|    | 3 | Backups: iCloud, Google Drive |
|    | 4 | Pro and AI+ purchases, free limits, paywall |
|    | 4 | Receipt scan and on-device text reading |
|    | 4 | Split bills, the relay, recurring splits |
|    | 3 | Tax relief |
|    | 3 | Kira chat and voice |
|    | 3 | Android bank-alert capture |
|    | 3 | Bank statement import |
|    | 3 | Moving data over from the Capacitor app |
|    | 3 | First-run setup, Kira, streak, Home cards |
|    | 2 | Widgets, Siri / Shortcuts, Open with Duitful |

## Parity checks

`tool/web_golden.mjs` runs the web app's own functions from `app/script.js`
on the fixtures in `test/golden/*.input.json` and writes `*.web.json`;
`test/parity_test.dart` requires the Dart port to give the same figures.
Re-run it after changing the web maths:

```sh
node app_flutter/tool/web_golden.mjs
```
