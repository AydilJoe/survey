# Who is on what (read before starting, update when you finish)

Updated 29 Nov 2026. Two AIs work in this repo: **Claude Code** (design, review, shipping) and **Antigravity** (long builds from written specs). The owner decides priorities.

## Freeze: beta only until Duitful 2.0 (target live 25 Dec 2026)

- Android goes to **Play beta**, iPhone to **TestFlight**. `release.yml` publishes automatic runs to the beta track and the manual `play_track` defaults to `beta`.
- Nobody runs a Production release or submits to the App Store by hand. On launch day the owner promotes beta to Production and submits the App Store version; then `TRACK` in `release.yml` goes back to `production` (and the e2e check for it changes with it).
- v1.80.0 reached Play Production before the freeze. That is known.

## Areas

| Area | Owner | Notes |
|---|---|---|
| Duitful 2.0 shell: glance Home, Jelly bubble, 4-bubble radial, Money out / Income / Kira hub, ☰ menu | Antigravity | On `main` since v1.84.0. **`main` is the only 2.0 line**: Claude's old 2.0 branch (`claude/gallant-faraday-jv8nue`) is retired, nothing more merges from it. |
| Kira (mascot, festive outfits) and the voice parser (`app/voice.js`: several items, history, on-device AI labels, row fixes) | Claude | Voice look (Stage B stage, waves) is Antigravity's; the parsing and the preview rows are Claude's |
| Sheets, voice hints, split request tidy (1.82.0) | Claude | Merged in PR #478 |
| AI+ server (`api/ai.js`, `api/_lib/ai/*`): quotas, Pro taste, trial attestation | Antigravity | Spec: `kira-tiers.md`; plan: `cloud-ai-subscription.md`, `ai-plus-handoff.md` |
| Store billing and verification (StoreKit 2, Play Billing, webhooks) | Antigravity | StoreKit 2 shipped in 1.81.0 |
| Exchange rates / `api/fx.js` | Antigravity | |
| Repetitive work: bank alert patterns, translation rows, guides | Whoever is free | Claude posts any user-reported sample (e.g. Boost Bank) here |

Shared files (`app/script.js`, `app/styles.css`, `app/index.html`, `scripts/i18n/locales/*`, `tests/e2e.mjs`, `CLAUDE.md`): tell the other side in this file before a big edit, keep PRs small, and merge `origin/main` before every PR. Whoever lands second resolves the conflicts.

## Rules

1. **Own branch each**, squash merge, one PR at a time per area.
2. **Versions:** take the next free minor at merge time (`package.json`, `RELEASE_NOTES`, the Malay line, the changelog, `npm run stamp:assets`). **The 2.0.0 bump is Claude's**, at the end of stage B; do not bump to 2.0.0.
3. **Tests:** CI runs the full `npm run test:e2e` on every PR and is the gate. Locally run the full suite **once**, right before the final commit. There is no per-check filter. If a server already holds port 8899 (the suite's default), pass a free one: `TEST_PORT=8977 npm run test:e2e`, or the run tests the wrong code.
   - Known container-only failure: `ms dashboard: button "Tabung" outside div "Tambah catatan"` (fonts in this container; passes on CI).
4. **Privacy and claims stay true:** no real bank data in the repo; the AI never sets amounts; nothing is uploaded without the tap (see `CLAUDE.md`).
5. **Handoffs in writing** under `docs/plans/`, one file per piece of work.

## Open work

| What | Owner | State |
|---|---|---|
| 2.0 stage A (v1.84.0) + Free Debt Strategy Library (v1.85.0) + Native Haptics (v1.86.0) + Statement Reconciliation (v1.87.0) + Stage B Voice & Kira Assistant (v1.88.0) + Country Tax Packs (v1.90.0) + Floating Kira Animations (v1.91.0) + Statement Wallet Auto-Match (v1.92.0) + AI+ Server Tiers (v1.93.0) + Stage A Follow-ups (v1.95.0) + Option A Model Picker & `voice-entry` v2 Server (v1.96.0) | Antigravity | shipped to TestFlight & Play Beta |
| Phone-side multi-item AI+ `parseVoiceSmart` merge (`app/voice.js`, 400 chars, amount-agreement guard, `it.touched` protection) (v1.98.0) — started by Antigravity, finished and reviewed by Claude (learned / rule-strong kinds kept, no invented amounts or debts, exact splits kept, dropped rows stay dropped, per-row note check) | Claude | ready on `claude/voice-items-client` (`docs/plans/voice-items-ai-plus.md`) |
| Voice: several spends / split / income (v1.89.0), income words + note fix (v1.92.1), smart voice learning + on-device AI labels + row toggles (v1.94.0) | Claude | shipped (PRs #488, #492, #494) |
| Kira chat: Fast / Smart / Deep picker in the chat, Kira's follow-up questions (local "money in or out?" / split name / wallet, AI+ `clarify`, `kira-ask` `ask`), Duitful-only conversation up to 10 turns (v1.99.0) | Claude | ready on `claude/kira-chat` (from `claude/voice-items-client`) |
| "Welcome to Duitful 2.0" sheet for people updating into the 2.0 shell (Kira, your money helper · tap or talk · ☰; replaces the menu hint / hold pill / voice nudge / long What's new that session), "New" chips for Kira chat and To savings, lapsed evening reminder ("Have you given up tracking your spending?"), `APP_VERSION` caught up from 1.93.0 (v1.100.0) | Claude | ready on `claude/welcome-2` |
| Kira's offline money answers: any period (today … last 3 months, a named month in EN / BM / ZH), total + top 3, a category, a word in the notes, income, left, compare, count, average; follow-ups keep the period; Reports chip opens that period; AI+ summary carries last month + 3 months with the asked period first (v1.102.0) | Claude | ready on `claude/kira-answers` |
| First-run setup: full page after the passcode, one question a page (name + language + look, income, bills, debts, goal, wallets, paid-back details, helpers, your plan), no Skip but a one-tap "none" answer on every page, records written per page, resumes after a relock or reload (`state.onboard`); existing / restored vaults get one "Finish setting up" Home card instead (v1.103.0) | Claude | merged (PR #513) |
| "Get more with Kira": setup page before your plan for Free only (benefits, trial only where welcome2 offers it, See Kira AI+, Continue with Free; plan row in the checklist) and a fourth Welcome to 2.0 card with the same list and the offer moved off card 1 (v1.104.0) | Claude | ready on `claude/kira-pro-benefits` |
| Customisable Home cards: Edit Home (button + long press), ↑ / ↓ / remove / drag, nine optional cards (tax, debts, goal, report, wallets, pools, streak, who owes you, net worth), `state.homeLayout` in the vault and CSV; default Home unchanged (v1.101.0) | Claude | ready on `claude/home-cards` (backlog section 5) |
| Voice hold gesture: the bubble stays the mic under the thumb, slide to Save (with Undo) or Cancel, let go to check; fix the empty-stage Save looking active | Claude | shipped in v1.97.0 (beta); a split row never saves by slide · spec: `voice-hold-gesture.md` |
| Rating flow: our own five stars first (1.106.0, `#rate-dialog`, `askForReview` in `script.js`): 4–5 → store review page, 1–3 → in-app note emailed to the owner via `/api/ai?op=feedback` (Resend, rate-limited, nothing stored); Settings → About → Rate Duitful uses the same flow | Antigravity | in review (PR #505) |
| Boost Bank alert wording (user email, 26 Nov) | Claude | asked the user for a screenshot; add the pattern when it arrives |
| Real-device test of "Talk to Kira", Siri-style voice waves, iOS Taptic Engine haptics, and StoreKit 2 sandbox | Owner | |
| Real-device check of Edit Home's long press on a card (iOS text selection / callout may cancel it before 500 ms; the Edit Home button is the fallback) (v1.101.0) | Owner | |

## Calendar (target)

- Now – ~5 Dec: stage A and beta fixes; AI+ tier server & statement reconciliation in parallel.
- ~5 – 12 Dec: stage B (Siri-style voice, Kira meter, Kira assistant tools).
- ~12 – 25 Dec: beta testing and fixes only. No new features.
