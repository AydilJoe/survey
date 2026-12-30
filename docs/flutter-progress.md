# Flutter migration progress

How far `app_flutter/` is from replacing the Capacitor app. Each line has a
weight; done = the weight of the finished lines over the whole. A line counts
only when it is done, matches the web app in `app/` and has tests. Plan:
`docs/flutter-plan.md`.

**Done: 100 %** (115 of 115)

TestFlight builds (internal testers, from the `flutter-release` branch) at
65 %, 80 % and 100 %; 100 % ships as 2.0.

After the 80 % build: a dedicated UI / UX polish pass (spacing, sizes,
motion, screen by screen), before the last parts. Plan:
`docs/flutter-uiux-2.0.md`.

TestFlight 1.112.0 (Split bills core + encrypted relay) went out at 77 %.
TestFlight 1.114.0 (Split bills complete) went out at 81 %.
TestFlight 1.116.0 (everything but the iPhone widget, for the move-over test on real phones) went out at 96 %.
TestFlight 1.118.0 (with the iPhone widget) went out at 97 % (first counted as 100 %; two deferred parts were missed).
TestFlight 1.120.0 (hold to talk: bubbling pop, blurred Kira stage, Slide to Save) went out at 97 %.
TestFlight 1.122.0 (smoother hold to talk at 120 Hz: sounds off the main thread, the mic level no longer rebuilds the stage, time-based waves) went out at 97 %.
TestFlight 1.124.0 (the phone's on-device AI and the Edit Home drag grip) is the 100 % build.
TestFlight 1.126.0 (ready-made category chips in every category box) went out at 100 %.
TestFlight 1.128.0 (Kira's purchase moments: the wait card, the dance, bow and thank you) went out at 100 %.
TestFlight 1.130.0 (hold to talk keeps listening on Android, the real scanner on Android, and on iPhone Scan asks camera or photo) went out at 100 %.
TestFlight 1.132.0 (Talk with Kira: live voice calls on Kira AI+, 15 minutes a month; the phone's own voice otherwise) went out at 100 %.
**2.0.0** is the final Flutter release: the 1.132.0 build plus the last polish items (the `DuitfulSpace` 4px scale for the web's rem gaps, no weight above 600, every sheet on one `DuitfulMotion` curve: 340 ms in, 300 ms out, none under reduced motion), `flutter analyze` clean and every test passing.

**2.1.0** (23 Dec 2026) is the first release after it: everything below marked 2.0.0 that came after Play's live build (2.0.0, versionCode 1030392, commit `996f039e`) ships under this number, so the usage page can tell the two apart. Joined from `claude/kira-video-build` (quick picks and "I lent", Kira in the water, reminders that follow what was paid, the shorter setup, the 3D story with sounds and its shared video, Kira's boat widget, Kira's closet) and checked as a whole on `claude/duitful-solid`: four code reviews, the fixes they called for (a part payment no longer silences a due-day reminder; pages left open close when the app locks; the quick debt form refuses a decimal comma; the story no longer skips a slide after a share; the boat widget checks hourly and shows its resting picture before the first draw), and `test/upgrade_from_live_test.dart`, which opens a vault saved by the live build's own code (`test/fixtures/live`) and requires every saved figure back. **Kira's weather is switched off** (`skyOffered` in `lib/weather/kira_sky.dart`): MET Norway's terms say phone apps should not call them directly, so it waits for a small forecast route on duitful.app; turning it on also needs its paragraph on the privacy page. Crash reports and Send feedback (`claude/intake-app`) are not in this release: they need their server route, the privacy page section and the stores' data forms first.

**2.2.0** (28 Dec 2026) has three changes, and the iPhone review fixes of 2.1.3.

*The setup ends on something of theirs* (`lib/onboarding/setup_next.dart`): after the plan, the first payment due of the bills and debts typed, the notification it would bring at 9am tomorrow, and Remind me / Not now. Someone with neither can add one thing (once, or every month) or tap Nothing right now. A yes asks the phone and keeps `onboard.nudge`, which `buildReminders` turns into that one morning's reminder until the payment is ticked off, gone or past; the reminders box on the helpers page then has nothing left to ask. A one-off made here reminds once, on its day. No new usage events: the answer is the reminders `permission` with `where: setup`. Debts typed in the setup now count as `debt_added`; before, they never did, so older builds read low there.

*Count only my share* (`lib/split/split_mine.dart`): the one exception to "splitting never rewrites what you paid", per bill, off unless switched on, and never on for a bill somebody already has. The spending entry holds your share; the others' part leaves the wallet that paid as a move, and each repayment is a move into the wallet it lands in, with no income row. A cancelled request, or the last sen let go, goes back into spending. `syncMine` rebuilds the entry and the moves from the bill after every change, so an edited or deleted spend, a CSV and a switch back all come out right. Only for a split of a logged spend (not a Monthly bill, which has recurring splits). The web app and builds before 2.2.0 don't know the switch: a vault opened there keeps right balances and books later repayments as income; back in 2.2.0 the moves that are left tell the bill apart and the switch is taken up again (not after a CSV from there, which loses the ids).

*Where a repayment landed*: Mark paid asks when there are two wallets or more; it can be changed later on the spend's edit sheet (a line for each repayment) or on its income row, and both balances follow.

`test/upgrade_from_214_test.dart` opens a vault made by the live 2.1.4 build's own code (`test/fixtures/live214`) and requires every record, balance and CSV byte back.

**2.2.1** (28 Dec 2026) adds the What's new card (`lib/onboarding/whats_new_sheet.dart`): one small sheet, once, the first time the app is opened after an update, with the newest release's two or three changes and a link to duitful.app/changelog. The card seen last is kept on the phone (`duitful.whatsNew`), never in the vault; nothing is counted or sent. A vault made on this version is marked seen as it is made, and so is anyone who gets Welcome to Duitful 2.0. A tapped reminder, link, widget button or shared file goes first, and the card waits for the next open; a lock that closes it brings it back after the unlock. For a later release: change `kWhatsNewId` and `whatsNewNotes()` (with ms and zh rows), or neither for a release without a card. `test/upgrade_from_220_test.dart` opens a vault made by the live 2.2.0 build's own code (`test/fixtures/live220`).

**2.2.2** (30 Dec 2026) fixes the monthly copies: a repeating salary or bill now keeps its wallet in the new-month copy, in Copy from previous month, and when a statement import makes the month's bill (`carriedWallet` in `lib/data/wallets.dart`; not an archived wallet or one that is gone). Copies made by earlier versions are left as they are, without a wallet, so no balance moves on the update; the next month copies them without one too, until a wallet is picked (income: Edit, Landed in). `test/upgrade_from_221_test.dart` opens a vault made by the live 2.2.1 build's own code (`test/fixtures/live221`). No What's new card.

**2.2.3** (30 Dec 2026) asks about the copies that lost their wallet before 2.2.2 (`lib/data/copied_wallets.dart`, `lib/onboarding/copied_wallets_sheet.dart`). The sheet lists each salary and bill with its months and the balance before and after. *Count them in the wallet* puts `walletId` on those rows; *My balance is right, start from now* only on rows still to come, and leaves `walletNext` on this month's row so the next copy goes to the wallet; *Leave them out* changes nothing. Any of the three is the answer, kept as `copiedWalletsAsked` in the vault, so it never comes again; a new vault is never asked. X, a swipe, Back or a tap outside is no answer: it comes back the next time the app opens (not after an unlock the same day), and What's new follows it that once. Months from before the opening balance or up to the wallet's last "Adjust to actual" are never offered, since that balance already holds them, and neither is a month where the same thing was added again by hand. After an answer, What's new waits for the next open. A CSV doesn't carry `walletNext`. The web app doesn't ask, and still drops the wallet on its own copies. `test/upgrade_from_222_test.dart` opens a vault made by the live 2.2.2 build's own code (`test/fixtures/live222`).

**Kira's story** (2.0.0, `lib/story/`): Wrapped-style slides for last month, and for the year in December and January, from a card at the top of Reports and on Home. Each slide is a bold theme colour with its words at the top and a 3D scene of its own below that shows what the figure means: a storybook opens and Kira pops up (intro), a block rises for every day checked in (on its weekday for a month, a second colour every other month for a year), Kira climbs a stair to the flame (streak), a block of a hundred cubes loses one for every percent cleared (debt and Kira's progress), the block bursts (debt-free), a pie whose top slice lifts with Kira on it, a jar that fills with coins to the share kept, a card that spins round (money personality), the road goes on (outro), a medal lands (milestones). The figure counts in step with the scene (`sceneProgress`), and slides turn like the sides of a cube. `story_3d.dart` is the kit (camera, lit solids painted in one `drawVertices` call), `story_scenes.dart` the scenes, `story_scene.dart` the stage and Kira's acting (blinks, arms, a persona's prop; no hat or season's outfit here, whatever Festive Kira wears elsewhere). Everything is a function of the seconds into the slide, so hold freezes it, Share can step through it frame by frame, and reduced motion shows that pose with nothing ticking. `sceneLanding` gives each scene's one big moment and `_landing` in `story_page.dart` is where a haptic or a sound hangs on it. Colours come from the theme, never the danger red; no confetti or food in a quiet season. Tap right / left, hold to pause, auto-advance. Days and whole percentages only, never an amount. **Share** (`story_video.dart`) plays the slide through once and sends it as an mp4, about 6.5 s, 720 wide at 30 frames a second, H.264 and AAC, with the scene's sounds and Kira's (none when the speaker is off) and the duitful.app tag. It is made on the phone by its own encoder (`DuitfulVideo` in `AppDelegate.swift`, `DuitfulVideo.kt`, channel `duitful/video`) and nothing is uploaded. It opens on the finished slide for a sixth of a second, so a chat's preview isn't an empty page. Reduced motion, an encoder that fails, or a phone that would need over 40 s sends the settled slide (`kStoryPose`) as a 1080-wide PNG instead. **Kira's sound** (`Sounds.surface`, `assets/sound/kira_surface.mp3`, made from scratch) opens every story and comes back on the debt-free slide, its hit on the slide's landing; the speaker beside ✕ is Settings → Sounds. **The scenes' sounds** (`story_sounds.dart`, `sceneCues` in `story_scenes.dart`, `assets/sound/story`, also from scratch): coins clink into the jar, cubes crack off, the stair climbs in notes, the medal rings; each slide's are mixed into one track from the numbers that move it, so hold, skip and mute stop it and letting go picks it up. The book and the burst keep only Kira's sound. All of it stays quiet under the silent switch or ringer mode and with reduced motion, and plays over music.

**Milestones** (2.0.0, `lib/data/milestones.dart`, `lib/milestones/`): the web's 13 (`MILESTONES` in `app/script.js`: first payoff, debt-free, RM 1k / 5k / 10k paid down, three months on budget, first goal, 30 days logged, streaks of 7 to 365 days), checked when the vault opens and after every change. The first check records what's already true quietly; each new one gets a sheet (party Kira, confetti, its mark) with Share it, which plays the milestone as a story slide and saves it as a picture, never with an amount. The first goal gets the sheet instead of the toast. Reports lists what's earned and the next two (Show all), each earned one with Share. Tests turn the sheets off (`milestoneSheets`, the web's `DUITFUL_MILESTONE_SHEETS`).

**Kira in the water** (2.0.0, `lib/data/debt_water.dart`, `lib/debts/water_scene.dart`, `lib/debts/debt_water_card.dart`): the debts as one picture, in place of the ring at the top of Debts and across the top of Home's "Left to pay" card. Water depth is the money left each month (income minus bills, usual spending and debt payments), the current is this month's payments against interest or profit, the beach is the share of debt cleared, and the sandcastle is the savings goals. Usual spending is the average of the last three full months, or this month once it has gone past that. A missing number shows as mist or a line that asks for it, never a guess; no payment for 35 days is mist, never higher water. The thresholds are in `WaterRule`. Kira has no legs and rides in a folded paper boat whose stripe fills with the debt cleared; once nothing is owed the boat rests on the sand. The picture has one fixed palette (sunset over a blue-green sea) in light, dark and every theme. Drawn in code, plays about nine seconds and rests, still under reduced motion. Settings → Appearance → Kira in the water turns it off. Balances never gain interest between payments (as in the web app), so a debt that grows shows in the current, not in the beach.

**Kira the debt pet** (2.0.0, `lib/data/debt_pet.dart`, `lib/debts/debt_pet_card.dart`): at the top of Debts, Kira inside a ring that fills with the share of debt cleared, six levels (Just starting → Debt-free legend) and a little bigger each level. Kira reacts to today: a payment logged (proud), a due date within three days and unpaid (the debt's name, no amount), every payment in this month (proud), debt-free (party), else a quiet line that changes daily; never worried for not opening the app. Computed from the vault, nothing stored. Share Kira's progress plays a percent-only slide.

Versions: Flutter test builds use an **even** minor (1.110.0, then 1.112.0 …),
the Capacitor app an odd one (1.109.x, 1.111.x …), so the two never clash
on the stores. Each Flutter build stays above the live app's version. The
final Flutter release is 2.0.0.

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
| ✅ | 4 | CSV import and export, same file as the web app (the Settings buttons that pick and share the file come with Settings) |
| ✅ | 2 | Bubble and the four-bubble radial (Kira / Docs by tier, the AI+ meter; Kira's face on the bubble, the bloop and hold to talk come with Kira and voice; the side layout comes with the rail) |
| ✅ | 4 | Money out sheet: spend, pay debt, to savings (other currencies come with Pro, the pool's usage line with budget pools, the toast's Split with Split bills, the tax tip with Tax) |
| ✅ | 2 | Income sheet: amount, source, month, pay day, wallet, repeat next month (the currency picker comes with Pro, opening on the month on screen with the Monthly tab) |
| ✅ | 4 | Monthly tab: month switcher, spending calendar and day panel, income and recurring expenses (add, edit, delete with Undo), copy last month, the new-month copy at open (Split this bill comes with Split) |
| ✅ | 6 | Debts tab: the list with Pay, add / edit / delete with Undo, the payoff plan and extra payment, Islamic financing, the four strategies, the lump-sum tool, Pay this month's minimums, the paid-off sheet (Read a loan letter: with Kira AI+, a PDF or photos read on the phone, the redacted text to `loan-read`, and only figures the letter prints fill only empty boxes, tagged AI+, kind and contract only on an untouched form and never into a gated kind; Kira & Docs → Loan / financing letter opens it, else the AI+ sheet; the split cards below it with Split; Kira and confetti on the paid-off sheet with Kira) |
| ✅ | 4 | Savings tab: goals (add / edit / delete with Undo, Add money through Money out, reached), budget pools on the Monthly tab (the card, add / edit / delete with Undo, Active, copy last month's limits, the pool line in Money out and bills), investments (the card with return, yield and accounts, add / edit / delete with Undo, Top up, Update value, Dividend), retirement (the card, the plan sheet, Stop planning), zakat (the card, nisab / haul / 2.5 %, the settings sheet, Mark zakat paid, Stop tracking) |
| ✅ | 3 | Wallets: the card, the detail sheet, add / edit with the bank or e-wallet pick, Move money, Adjust to actual, Archive, the pickers in Money out and Income (the All entries filter, Import statement from a wallet and the bank-alert link come with their own parts below) |
| ✅ | 3 | Settings and the rest of the ☰ menu (set / change / turn off passcode, the fingerprint switch, Export CSV through the share sheet, Import CSV, the themes, the display currency (46, each in its own country's format, display only), the Haptics switch (device-only), About, Contact, Legal, Clear all data; language, reminders, backups and the Pro card come with their own parts below) |
| ✅ | 3 | All entries, search, Reports, monthly recap (the ☰ menu with Search / All entries / Reports / Wallets; Reports: the recap card, presets and Custom, kinds, category, the headline and its comparison, the pie, the trend, Top 5 opening the edit sheet, filters kept for the session; the Portfolio value chart comes with the investment history, the tax cards with Tax, the AI recap with AI+) |
| ✅ | 4 | Languages: English, Bahasa Melayu, Chinese |
| ✅ | 3 | Reminders (local notifications): debt due days, bills and pay days at 9am monthly (one per title and day, the newest figure, 60 at most), rescheduled after each change, never asking by itself; Settings → Reminders (days ahead, Allow notifications and its status); the day-3 Home ask with the missing due days (tax check-ins and split reminders included; statement and check-in reminders come with their own parts) |
| ✅ | 3 | Backups: iCloud (CloudKit, the same record as the Capacitor app) and Google Drive (appDataFolder, the same file as the web), Back up now and restore free, automatic backup for Pro 5 s after each change, the newer-backup question after unlock, restore from a backup made with another passcode (the Pro switch opens the paywall once Pro arrives) |
| ✅ | 4 | Pro and AI+ purchases, free limits, paywall: Pro from the store (StoreKit 2 / Play), Restore, refunds relock, the LAUNCH100 launch price on Android, the opt-in 14-day trial, web licence keys, "Unlock Pro" under every free limit; Kira AI+ monthly / yearly (Play base plans and the Pro loyalty offers), the server check (`verify-sub`, `status`), a Play purchase never acknowledged after a passing failure, the AI+ sheet and Settings card. Pairing a web browser comes with the Kira chat part |
| ✅ | 4 | Receipt scan and on-device text reading: the phone's document scanner (VisionKit, ML Kit; a library photo where there is none), Apple Vision on iPhone and ML Kit (Latin + Chinese) on Android, rows rebuilt from word boxes, the total only when the receipt backs it (TOTAL, payment, its own sums), shop / date / category / items vs subtotal, duplicates asked, five free scans a month with a refund for an unreadable photo. Keeping the photo for tax relief, Pay debt from a scan, Split from a scan and Read again with Kira AI+ come with Tax, Split and Kira |
| ✅ | 4 | Split bills, the relay, recurring splits: split / request / lent, by person and by item, sharing, the encrypted relay with "I've paid" and the receipt photo, How to pay me, split links, split from a receipt scan, tick what you had, recurring splits (setup, Home card, who-paid grid), due-date and recurring reminders ("I've paid" in the background comes with the native extras below) |
| ✅ | 3 | Tax relief: the engine golden-tested against `app/tax.js` for Malaysia, Singapore, Hong Kong, the Global receipt vault and custom rules; the Tax page under Home (☰ → Tax, search, Kira's Open Tax) with the year, the refund hero and how it's worked out, To check with Not tax / Undo, the relief tiles, claims (add / edit / delete, filters, Copy for my accountant), the three-step details sheet (Monthly / Yearly), country packs and pasted rules; the review sheet (first look, Review my year, and the automatic check-ins: new spending that matches a relief asked once, then the November check and the last one before e-Filing, each once, when the Tax page opens or a matching spend is saved; someone not tracking gets one "may count as … tax relief · Track it" hint the first time); Home's intro and season card; November and e-Filing reminders. The EA form scanner and the kept receipt photos come with Bank statement import (the same document readers); the AI relief match with Android capture |
| ✅ | 3 | Kira chat and voice: the parser (several items, splits, income, debt payments), Kira learns from corrections and history, offline answers and commands, on-device speech (iPhone and Android, with hints and the sound-alike fixes), the AI+ chat with its redacted summary, history and quick replies, AI+ labels on what was said (`voice-entry` v2, amounts always the phone's), and Kira's one question when a row is unclear — all checked against voice.js / ai-cloud.js. Hold to talk as the web's: the bubbling hold (bloop, blips, escalating taps) and the pop with droplets, the full-screen blurred stage with big Kira (or the orb), the waves and the live words, Slide to Save (let go on Save saves with Undo, on Cancel closes, anywhere else leaves the rows to check), the hold pill, the first-hold slide hint and the once-only voice nudge after a manual save, with the bubble and save sounds (Settings → Sounds; `voice_hold_test.dart`). The phone's own on-device AI is its own line below |
| ✅ | 3 | Android bank-alert capture: the parser and the pending list golden-tested against `app/capture.js` (66 banks and e-wallets, EN / MS / ZH / ID / TH / FIL / VI, OTP and failed-payment drops, refunds, transfers paired into moves, own accounts, split repayments); the Capacitor listener, encrypted store and quick-add classes reused unchanged (same class names, so an update keeps notification access and waiting alerts) on a Flutter channel; Home's To check card (Add / Edit / Dismiss, Add income, Confirm / Not a move, This is my account, Settle), the access card, drains on open, resume and each alert, the quick-add notification and its count; Settings → Bank alerts (access, quick add, Check auto-capture, Share the wording) and Your own accounts. The phone's AI pass for alerts the rules can't place comes with the on-device AI piece |
| ✅ | 2 | Bank statement import: parsing, checking, matching, subscriptions and import golden-tested against `app/statement.js` (the five synthetic PDFs plus three more: account, e-wallet and generic card statements); PDFs read on the phone with pdfium (`pdfrx`, password once, never kept), scanned PDFs, photos and the document scanner through the phone's own text reader; the review sheet (wallet remembered or matched, the check, subscriptions, debt and bill links, kinds and categories, scan figures editable), several PDFs one at a time oldest first, the free monthly import; Settings → Bank statements, All entries, search, Kira, a wallet's Import statement; Home's "should be out" card and its 9am reminder |
| ✅ | 1 | Borang EA scanner on Tax: the reader golden-tested against `app/ea-extract.js` (the Malay and English synthetic forms, as PDFs and as photos); PDF (password once), scanned PDF, photos or the document scanner; each printed figure in a box with Not printed / Not found / Check / Replaces, Use the items, the year it saves to, Not used yet; Save fills income, PCB and EPF and one SOCSO / EIS claim and moves the page to that year. From the details card, step 1 of the details sheet and Kira's hub |
| ✅ | 1 | Receipt photo vault for tax: photos and documents sealed with the vault's key in the same record format as the web's IndexedDB (the old app's photos open after the move); a photo on the claim sheet (Take photo through the document scanner, Choose file, Remove; shrunk to 1600 px JPEG), the review's documents step (receipt, up to 10 documents, Add later), Receipt & documents (pinch to zoom, PDFs and photos to the share sheet); every scanned receipt kept against its spend (250 at most) and copied onto a claim that has none; resealed on a passcode change, swept of orphans after unlock, wiped with the vault |
| ✅ | 2 | Moving data over from the Capacitor app (tested on real phones with 1.116.0: the live app's data, passcode and receipt photos come across) |
| ✅ | 1 | Daily check-in streak: the counting golden-tested against `app/streak.js` (runs, one free freeze a week since 2.0.0 — saved freezes from the old two-a-month rule still hold —, best, the week strip, lapses, every reminder line and the 8:30pm reminders); Today's chip and No spend today, the streak sheet (count, week, longest, freezes, No spend today, the reminder switch), Settings → Show daily check-in streak and Evening check-in reminder (8:30pm). Kira on the sheet comes with Kira; streak milestones with the milestones sheet |
| ✅ | 1 | Kira and Festive Kira: every mood drawn from `app/kira.js`'s own shapes (generated, coloured from each theme's tokens), the sempoa only for the on-device AI; the seasons golden-tested against `app/kira-seasons.js` for every day 2025–2034 (the table, then the Islamic and Chinese calendars); the outfits; the greeting card on Home once per season (✕ puts it away); Settings → Festive Kira; Kira on the bubble for Kira tiers, beside Today's empty line (sleepy on a no-spend day), on the streak sheet and in the empty Debts, Savings and All entries lists — one Kira on Home at a time. Polish: the logging hop on the toast (proud Kira and a coin after a spend, income, a bank-alert card, a voice save or a receipt scan; party when a goal is reached; never for a statement import), party Kira and confetti on the debt paid-off sheet and on the setup plan's debt-free date (no confetti in a calm season, nothing under reduced motion), worried Kira's kind lines on the hero ("A bit over this month. It happens.", Today's Kira steps aside) and under Budget Pools, and a squish when Kira is tapped (the button under her keeps its tap). Eyes that follow a tap are left out: on a phone the finger covers Kira as it lands |
| ✅ | 1 | Customisable Home cards: Top spending on Home, `state.homeLayout` read and written as the web's (`null` = the default glance), the first card where the balance is and the rest before the notices; the tax, debts, goal (one per goal), report, wallets, pools, streak, owed and net worth cards with their own tabs' figures, a tap opens the tab; Edit Home (last on Home, or hold a card) with ↑ / ↓ / remove, the goal picker, Add a card, Reset to default and each change said aloud. The drag grip is its own line below |
| ✅ | 1 | First-run setup: a brand-new vault (Get started / Create passcode) gets the one-question-a-page setup right after the lock screen — name, language and look; a passcode after Get started (the lock screen's rules, then the re-key); income and pay day; bills; debts (two numbers each, the type's typical rate); a goal (Emergency fund suggests three months of the bills); wallets (Cash picked, the free count); how friends pay you back; the helpers (reminders, bank alerts on Android, backup that never writes over an existing one); Get more with Kira for Free (the trial only on tap, AI+ with its price); the plan with the debt-free month, the extra-payment lever and what's set up. Every page writes real records on Continue and Back replaces them; no Skip, Android's back goes a page back, a closed app resumes on the same page; restores never see it. Older vaults get Home's "Finish setting up · {n} left" card instead |
| ✅ | 1 | Welcome to Duitful 2.0: once per device for a vault with data (someone moving over from the old app or restoring), never for a brand-new vault; three swipeable cards — Kira, tap or talk, everything else in ☰ — and on Free a fourth with what Pro and Kira AI+ add, the trial only on tap or AI+ with its price; Skip, the dots and Next → Got it |
| ✅ | 1 | Open with Duitful: a statement PDF or photos shared from a bank app, Mail or Files (Android Share / Open with, iPhone Open in); the phone keeps a copy in the app's cache until the vault is open and the first-run setup is done, then a PDF opens the statement import already reading it and photos ask "What are these?" — receipts (one after another) or statement pages; read on the phone, the copies deleted once handled. The payment-screenshot and pay-later choices come with Kira AI+'s document readers |
| ✅ | 1 | Background "I've paid": the open split bills (mailbox id and key, title, the people still owing) handed to the phone when they change and when Duitful goes to the background; Android checks every ~15 minutes with WorkManager, iPhone when iOS grants a background refresh, and both post "{who} says they paid {a}" in the app's language. The same native classes, storage, Keystore / Keychain items and task names as the Capacitor app, so a check it scheduled carries on after the update. Notifications asked for the first time a bill is worth watching; Settings → "Notify me when someone says they've paid" |
| ✅ | 1 | Android home-screen widget, launcher shortcuts and Quick Settings tile: the Capacitor app's own files from `scripts/patch-android-widget.mjs` and `patch-android-shortcuts.mjs` (same class names, so a widget already on the home screen keeps working after the update); the summary golden-checked against `buildWidgetSummary` (theme, month ring, On track / Careful / Over, review count, next two bills by name, streak; never an amount; cleared on lock), sent when anything it shows changes; the +5 / +10 / +20 / +50 chips land in the quick-add queue and come back as cards to confirm. `duitful://action/…` (widget, shortcuts, tile, Review on the quick-add notification) waits for the vault and the first-run setup, then runs once (Spend, Pay debt, Save, Scan, Split, Review, No spend today, Tell Kira) |
| ✅ | 1 | iPhone Siri / Shortcuts and the Home Screen quick actions: the same App Intents as the Capacitor app (Log a spend with category and wallet for Wallet automations, Scan a receipt, No spend today, Tell Duitful, Draft a split request) and the same phrases; Log a spend queues in `duitful.quickAdd.queue` and becomes a card on the next open; the long-press menu and the intents that open the app come in on their own channel. Swift not built until TestFlight |
| ✅ | 1 | Kira AI+ payment screenshot and pay-later plan (web 1.108.0): Kira & Docs rows and the share-in choices (shown only with Kira AI+ on). A screenshot is downscaled to 1280px, sent once (its own first-send preview), and comes back as one card: money in or out, amount, who (account numbers and references stripped), date, wallet (from the bank or e-wallet named), category; Save books a spend or a one-off income, nothing before. A pay-later plan is read on the phone and only its text is sent; the reply fills the empty boxes of Add debt as a pay-later plan, tagged AI+, with the printed outstanding as a check line; Add (and its Free limit) decides |
| ✅ | 1 | Kira AI+ EPF / ASB / Tabung Haji statement (web 1.108.0): Kira & Docs row and a quiet AI+ button on the Investments card (only with Kira AI+ on). Read on the phone, only the redacted text sent; the fund counts only when the text names it, figures and a whole as-at date only when printed. Save sets a balance holding of the same fund (or a new one, inside the Free limit) to the printed balance with one reinvested dividend row, never added on top and never twice, or sets a savings goal's balance |
| ✅ | 1 | Kira AI+ suggests a category (web 1.108.0): spends left under "Others" send only the payee words (no amounts) with the person's own categories and wallet names, ≤ 20 a call. A chip "Kira suggests: {cat} · Use" on statement review rows (one quiet ask before the first preview) and on bank-alert cards, and a toast with Use after a manual "Others" spend; a chosen category is never touched; Use teaches Talk to Kira; answers and misses cached (≤ 300), a refused preview caches nothing. Forgotten subscriptions on the statement review were already in (only the AI+ name tidy is left) |
| ✅ | 0.5 | Kira AI+ recap on Reports (web 1.108.0): the recap's own fact lines (totals, rises and falls, pool names, bills still due; never an entry, a shop or an account) and the app's language go out; a text with advice (English, Malay or Chinese), a number not in the facts, a link or markup is dropped. Once a day per month and language, shown only while its facts are still true, else the template; one quiet "Write it with Kira AI+" until the first send is agreed to |
| ✅ | 0.5 | Kira AI+ and receipts (web 1.108.0 and before): when the phone isn't sure, the text (never the photo) is checked once and may fill an empty shop name the receipt prints and an empty date within two years, never the total; while the total is missing or unsure, "Read again with Kira AI+" sends a smaller copy of the photo, and the total it reads is offered as one more figure to pick, never filled. SST and service charges in restaurant splits were already in (printed figures only, spread by item share in sen) |
| ✅ | 0.25 | Kira AI+ and bank statements: "Read again with Kira AI+" while the phone's read doesn't add up or the layout is one Duitful doesn't know (also when it found no rows); only the redacted text goes out, every amount must be printed and a real date, and the rows replace the phone's only when they add up (or the phone found none), keeping what the person already changed. Payee names are tidied one row at a time, never a row the person changed, tagged AI+; Import never waits |
| ✅ | 0.25 | Kira AI+ and the EA form: when the phone's read leaves boxes empty or a total doesn't add up, the text is checked once and fills only empty boxes with printed figures (never the Section B total), tagged AI+; for a photo, "Read again with Kira AI+" sends a smaller copy of page 1 once per document, and the privacy line says so |
| ✅ | 0.25 | Kira AI+ tax relief finder (iPhone and Android): spends the keywords miss send only their words (note and category, never an amount) with that year's relief names as the only choices, up to 8 at a time; on its own only after the first send was agreed to, else from "Review my year"; each spend asked once with its words, tagged "Suggested by Kira AI+", nothing claimed without Yes |
| ✅ | 0.25 | Several receipts at once (web 1.108.0): Kira & Docs row, and two or more photos shared in as receipts; up to 5 read one by one on the phone, each counted as a scan (a failed read gives it back, past the Free limit a row says so and isn't read); Ready only for a total the receipt backs and a printed date, else Check; "Save {n} ready" saves only those, a row opens the normal confirm sheet with no second scan counted |
| ✅ | 2 | iPhone home-screen widget: the Capacitor app's actions-only widget (no amount, balance or name; no shared container) as its own Xcode target with the same bundle ID and widget kind, so widgets already on a Home Screen carry over; its taps open the same duitful://action links; signed by storeduo's Fastfile, which now signs every app extension it finds |
| ✅ | 3 | On-device AI as the web's: Gemini Nano through ML Kit's Prompt API (Android, `DuitfulAi.java`) / Apple's on-device model (iPhone 26, `DuitfulDeviceAI` in `AppDelegate.swift`) on `duitful/kit`, behind `state.aiEnabled` (`lib/ai/device_ai.dart`). Receipts: a second look after AI+, a total kept only if printed, plus the entity reader's dates (ML Kit Entity Extraction / `NSDataDetector`). Bank alerts (Android): the AI pass for what the rules can't place (one printed figure, never the amount), gap filling, then the entity reader. Voice rows the rules are unsure of, statement suggestions and tax relief matching (Android, cached without `s:"cloud"`), the English recap (kept only if `recapTextOk`). The AI badge (sempoa, counts while it works), the thinking sheet with batch progress and Hide, "What on-device AI does" per platform, the Settings card below Pro, Home's one-time hello (`device_ai_test.dart`) |
| ✅ | 1 | Edit Home: drag a card by its grip to reorder (beside ↑ / ↓, motion allowed only, the move said aloud) |

## Better than the web app

The web app is the reference, but where it has a bug, a dead end or an odd
flow, the Flutter app does better on purpose. Each one is listed here, with
a test that names it, so it isn't mistaken for a porting slip:

- **Reminders follow what was paid, and keep coming back a little longer.**
  The web reminds on every due day, paid or not, and checks in for two
  evenings. The app skips a debt or bill already paid this month and a debt
  with nothing left (Home's Upcoming too), and checks in on nights 1, 2, 4,
  7 and 14 after the last open, then goes quiet (`reminders_test.dart`,
  `streak_test.dart`, "evenings 1, 2, 4, 7 and 14, then quiet"). A tap on a
  reminder or an Upcoming row opens that payment with its amount filled in;
  a bill gets "Mark bill paid", which only sets its paid date
  (`pay_due_test.dart`).
- **The first-run setup is shorter.** The web asks eleven things and shows
  the plan last. The app shows the debt-free date right after the debts, then
  the helpers and the Pro offer; a goal, wallets and how friends pay you back
  wait on Home's "Finish setting up" card, which now also shows after the
  setup (`setup_test.dart`, `setup_core_test.dart`).
- **More of it moves.** `lib/widgets/motion.dart`: figures roll, bars glide,
  a new row lands under a green wash in every list, a deleted one folds and
  Undo brings it back, months and setup pages slide by direction, a tab pops,
  a wrong passcode shakes, and Kira bounces at a new level. Everything stops
  under Reduce Motion except the wash's colour, and screen readers get only
  the final figure (`motion_test.dart`).
- **Kira's story waits on Home.** The web has it in Reports only. The app
  offers the year's on Home through January, then last month's in a month's
  first week, until it is opened or put away (`pay_due_test.dart`, "Kira's
  story on Home").
- **Kira's boat floats on the home screen.** A second widget beside the
  Duitful one, on Android and iPhone: Kira in the paper boat on the person's
  own water (`lib/data/debt_water.dart`), with its short title and never an
  amount, a name or the picture's line (`boat_widget_test.dart`). On Android
  the app draws three layers and the widget bobs them (`KiraBoatWidget.kt`);
  an iPhone widget can't keep moving, so `KiraBoatScene.swift` draws a still
  one from rounded numbers handed over in a shared Keychain group
  (`KiraBoatShare.swift`; the app's own group stays first in
  `Runner.entitlements`, so the vault's key never lands in the widget's). It
  stays after the app locks (the vault locks ten seconds after closing), is
  sent only while a boat is on the home screen, and turns to mist when Kira in
  the water is off, the vault is reset or the numbers are too old. Change
  `water_scene.dart` and `KiraBoatScene.swift` together, then run
  `flutter test tool/kira/boat_rest_pictures.dart`.
- **A pay-later plan goes straight into Add debt.** The web reads the plan
  into its own sheet of five boxes, then "Continue to Add debt" copies them
  into the debt form, which is the same review twice (`bnplShow` /
  `bnplToDebtForm` in `app/doc-read.js`). The app reads it inside Add debt,
  so the boxes are filled and tagged AI+ where they are saved, and the
  printed outstanding check sits under them (`ai_docs_test.dart`, "the Add
  debt sheet reads a plan into a pay-later debt").
- **Receipts saved from the list keep their photos for tax.** On the web,
  "Save {n} ready" (`batchSaveReady` in `app/batch-capture.js`) pushes the
  spends straight into the list without `taxAfterExpense`, so those photos
  are dropped, while a single scan keeps its photo for tax. The app keeps
  each saved receipt's photo the same way as a single scan
  (`batch_capture_test.dart`, "a receipt saved from the list keeps its photo
  for tax").
- **A receipt checked by Kira AI+ says so.** On the web, when the cloud
  check fills the shop or the date, the scan sheet shows "Some fields were
  read by your phone's built-in AI. Nothing left your phone." (`#scan-ai-note`
  is shown for any filled field in `runReceiptOcr`, `app/ocr.js`), which is
  wrong once the text went to Kira AI+. The app says "Some fields were read
  by Kira AI+. Check them against your receipt." (`receipt_ai_test.dart`,
  "unsure: the text is checked once; the total is never filled").
- **Kira's hop always lands on the toast.** The web measures the toast and
  places a floating Kira where it should come to rest, and skips the hop
  when the toast isn't showing yet (`kiraHop` in `app/kira.js`). The app
  draws the hop inside the toast itself, so it can't land in the wrong
  place or be missed (`kira_moments_test.dart`, "a logged spend: Kira hops
  onto the toast").
- **The streak chip is easy to hit.** The web's `#streak-pill` is a 28px
  target beside the Today title; the app keeps the same 28px look inside a
  44px-tall tap area (`streak_test.dart`, "No spend today checks in from
  the Today card").
- **Talk to Kira uses each phone's best recogniser.** The web kit used
  SFSpeechRecognizer on every iPhone and, on Android, sent a language the
  on-device recogniser lacked to the phone's speech service every time. On
  iOS 26+ the app uses Apple's newer on-device model (SpeechAnalyzer /
  SpeechTranscriber) where its language model is on the phone, downloading a
  missing one in the background (SFSpeechRecognizer otherwise, still on
  device only). On Android 13+ it asks the on-device recogniser which
  languages it has, uses an installed one (another region of the same
  language if needed), downloads a missing one for next time, and asks for
  formatted results ("RM12.50", not "twelve fifty"). Native code: checked on
  the release build and TestFlight, not by `flutter test`.
- **Export CSV saves a real file.** Inside the phone app the web copied the
  CSV to the clipboard ("paste it into Notes…"); the app hands
  `duitful-<date>.csv` to the share sheet (Files, Drive, mail).
  `settings_page_test.dart`: "Export CSV shares a dated file".
- **Clear all data keeps Pro.** The web reset the whole vault, so a bought
  Pro, a used trial and this device's scan counters went with it until a
  restore; the app empties the data and keeps those, as Import CSV does.
  `settings_page_test.dart`: "Clear all data empties it, Pro stays".
- **Copy from previous month keeps what makes a row.** The web copied only
  name, amount, month and day, so a copied rent left its budget pool, a
  one-off became repeating and a USD income lost its currency. The app keeps
  the repeat switch, the pool, the currency and the wallet.
- **A repeating salary or bill keeps its wallet** (2.2.2). The web's
  new-month copy drops it, so a copied salary counted as income but never
  reached the wallet's balance. An archived or missing wallet isn't carried.
- **No dead-end copy button.** The web showed "Copy from previous month"
  even when everything was already there, and only said so after the tap.
  The app shows the button only when it would copy something (otherwise the
  "Nothing to copy" line), and the copy says how many rows came across, with
  Undo.
- **A month away doesn't lose your bills.** The web's new-month copy looked
  only at the calendar month before, so skipping a month in the app (no
  open in November) meant December got nothing. The app fills every missed
  month in turn, up to a year, and says "Copied 4 entries into November 2026
  and December 2026."
- **Edited amounts have the same cap as new ones** (the web's edit sheet had
  none), with a message that says why: "That’s too large. Up to
  100,000,000."
- **A due day that passed says so.** The web's debt row said "due 1st" on
  the 10th, the same words as a day still to come. The app says "was due
  1st" (a debt paid this month still says "paid this month").
- **Snowball and Cash flow name the right figure.** The web read the first
  debt's balance after the plan had already paid it off, so it said "pay
  Card first (RM 0.00)" and "(index 0.0)". The app shows the balance and
  index you start from.
- **A debt with no monthly payment is named, not blamed on you.** A new
  instalment with no payment set made the web say "Payments too low …
  unreachable" in a tooltip, and could even pick it as the debt to pay
  first. The app says "Finish setting up Phone plan to see your debt-free
  date." on the card and won't put an unfinished debt first.
- **A lump sum on an interest-free debt reads straight.** The web said
  "Saves RM 0.00 interest". The app says "No interest saved · clears it and
  frees RM 50.00/mo." or "No interest to save — better used elsewhere."
- **Adding and editing a debt ask the same things.** The web's edit dialog
  had other labels ("Financed (RM)" vs "Financed amount"), took a balance
  of RM 200,000,000 that adding refuses, and turned down a 1.25% early
  settlement penalty because of a step rule. The app uses one sheet for
  both, with the same labels and limits.
- **A form that can't be saved says why.** On the web, Add debt with a
  blank name, no months left or no financed amount did nothing at all, and
  a card with no balance was added owing RM 0.00. The app names the missing
  field ("Enter the months left.") and doesn't add an empty card.
- **The figures that matter aren't hidden.** The due day (it drives the
  "due in 3 days" line and the reminder) and, for Islamic financing,
  "Months already paid" (it sets the balance: leave it out and a loan three
  years in shows the full amount) sat under More on the web; the app asks
  them with the other figures. Only the early-payment rule and penalty stay
  under "Paying early".
- **Plain names for the kinds:** Card / loan · Pay later · Islamic, instead
  of Standard · Installment · Islamic.
- **Debt-free says it once.** The web's sheet read "Debt-free." over
  "Only card is paid off. That was the last one. You're debt-free."
- **Pay this month's minimums tells the truth.** The web called a debt
  with no monthly payment set "✓ already paid this month", listed a debt
  already at zero as a ticked row it then skipped, showed a total of
  RM 9,000.00 when RM 5,000.00 was owed (and booked RM 5,000.00), kept
  "Balance after" fixed while the amount changed, and said nothing after
  Confirm. The app says "No monthly payment set" / "Paid off", counts only
  what is owed, updates the line as you type, uses one date for every
  payment (the web had a date per row), and confirms with "Paid 3 debts ·
  RM 441.00" and Undo.
- **No link back to where you are.** The plans-near-the-finish rows on the
  Debts tab ended in "1 more plan →", which pointed at the Debts tab
  itself and did nothing; every plan is already in the list above it.
- **Adding money to a goal is booked.** The web's goal card had its own
  amount box whose Add raised the goal's figure and nothing else: the money
  stayed in the month's balance and never showed in the entries, while
  Money out's "To savings" booked the same deposit properly. The card's Add
  money now opens that Money out sheet on the goal (date, wallet, Undo);
  Edit still sets the figure outright for money saved before Duitful.
- **A goal just short of its target reads 99 %.** The web rounded 2,990 of
  3,000 up to "100%" beside "RM 10.00 to go".
- **A goal with no target says so.** The web showed "0%", "RM 300.00 of
  RM 0.00" and "reached" for one (an old CSV), while never counting it as
  reached. The app shows "RM 300.00 saved · No target yet".
- **The goal form says why it won't save.** On the web a target of 0, a
  blank target in the edit dialog or a name of spaces did nothing at all.
  The app says "Enter a target above 0." / "Enter a name.", add and edit
  share the RM 100,000,000 cap (the web's edit had none), the free limit
  shows when the sheet opens instead of after it's filled in, and
  "Current" is "Saved so far".
- **A goal below zero can still be edited.** A goal saved at -50 (an old
  CSV) opened in the web's edit dialog as "-50", which its own check then
  refused, so even a rename failed. It opens as 0, what its card shows.
- **Two goals reached at once are both cheered.** The web named only the
  last one.
- **The pool form says why it won't save.** A name of spaces or a name
  already taken was a toast after Save on the web, and a limit of 0 was
  left to the browser's own check. The app names the field ("Enter a
  name.", 'A pool named "Shopping" already exists.', "Enter a limit above
  0."), and Free's one-pool limit shows when the sheet opens.
- **A limit of 0 for one month is refused, not ignored.** The web closed
  the form and quietly kept the old figure; the app says "Enter a limit
  above 0, or leave it empty."
- **A pool with no limit says so.** "RM 40.00 of RM 0.00" reads "RM 40.00
  spent · no limit set", like Money out's line already did.
- **A pool isn't listed in months before it existed** (unless something
  there is tagged to it). The web showed a pool made in November as "RM
  0.00 of RM 0.00" in October.
- **"Copy overrides from last month" only shows when it does something.**
  The web showed it in every month (it always copied into today's month)
  and said "No overrides found" after a tap. The app shows it on today's
  month while last month has a limit to copy, never overwrites a limit
  this month already has (the web did), and offers Undo.
- **The pool line counts the entry's own month.** Money out and the bill
  sheet show where this entry puts the pool in the month of its date (or
  the bill's month); the web always counted today's month, so a spend
  dated last month was measured against this month's pool.
- **The holding form says why it won't save.** The web saved a blank
  value as RM 0.00 and did nothing at all for a name of spaces, a unit
  price of 0 or blank units. The app names the field ("Enter its current
  value, or 0.", "Enter a name.", "Enter the unit price, above 0."), the
  edit form too (a blank cost basis was saved as 0), and Free's three-holding
  limit shows when the sheet opens.
- **A withdrawal can't take out more than the holding has.** The web booked
  a RM 20,000 withdrawal from a RM 12,000 holding, set it to 0 and showed
  "Contributed -RM 8,500.00". The app says "That's more than it holds
  (RM 12,000.00)."
- **A reinvested dividend dated in the past is valued today.** The web
  stamped today's whole value on the dividend's date, so an EPF dividend
  for last December put this year's balance in last year's history (and
  the Reports chart). The app adds the dividend on its date and values the
  holding today.
- **A flat return reads 0.00%.** The web showed "−0.00%" in red for a
  holding that hadn't moved.
- **A return that can't be worked out says so.** A holding that lost
  everything showed "needs 90+ days of history" after two years; the app
  says "can't be worked out from these figures". A missing return on a row
  gives its reason beside it (the web hid it in a hover title phones don't
  have).
- **Unit prices keep their decimals and dates read as dates.** "5,000 units
  × RM 1.23" is "× RM 1.2345", "Valued 2026-12-01" is "Valued 1 Dec 2026",
  and a cost worked out from units × price is kept to the sen (the web kept
  RM 1,823.9999999999998).
- **No "0 of 3 free holdings used" before there's anything.** The count
  shows once a holding is added, as with goals.
- **Delete has Undo** instead of a question first.
- **The retirement plan says what's wrong instead of changing it.** The web
  saved each box as it changed, quietly turned an age of 150 into 100, a
  blank age into 30 and a 50 % return into 20 %, and let you retire before
  your age now. The plan sheet saves on Done and names the box ("Enter a
  whole age from 10 to 100.", "Pick an age after your age now (30).",
  "Enter a return from −10 to 20 (% a year)."); a minus return can be typed
  on a phone keyboard. "Set it up" opens the questions straight away.
- **Zakat is paid once per haul.** The web kept "Mark zakat paid" and the
  same figure after paying, so a second tap paid it twice (two history rows,
  two RM 1,125.00 spends). Once paid, the card says "Paid RM 1,125.00 on
  10 December 2026. The next is due when this haul completes in 354 days."
  and the button comes back when that haul completes. Paying early inside a
  haul is still allowed, and a payment has Undo.
- **No pay button with nothing to pay.** The web's button answered "No zakat
  due yet — you're below nisab." even when no nisab was set at all; the app
  shows "Mark zakat paid" only while something is due.
- **The zakat settings say what's wrong.** The web saved each box as it
  changed and turned −5, "abc" or −100 into 0 without a word, and took a haul
  start in the future (2027-03-01). The sheet saves on Done, names the box
  ("Enter a price, or leave it empty for now.", "Pick a day up to today."),
  its date picker stops at today, and a haul date can be cleared.
- **Zakat dates read as dates.** "Paid 2025-05-01" is "Paid 1 May 2025",
  like the haul line, and the nisab bar tells a screen reader how far along
  it is (the web hid it).
- **A wallet's balance can't be dated in the future.** The web took a move
  dated 2027-02-01 ("Moved RM 5.00" in the toast) and a balance "on"
  2027-01-01, then left both out of every balance until that day came. The
  date pickers stop at today and a typed future day is named ("Pick a day up
  to today.").
- **Adjust to actual asks for a figure.** With the box empty the web's
  Adjust did nothing and said nothing; the app says "Enter what's in it
  now."
- **A wallet's opening the box can't read is named, not saved as 0.**
- **Archive and the ✕ on a move have Undo.** The ✕ in the detail sheet
  deleted a move or adjustment at once; the sheet now shows "Move deleted ·
  Undo". Archiving goes back to the card, where its Undo shows.
- **The detail sheet says when it leaves movements out** (the web stopped
  at 40 without a word), and a day from another year carries the year.
- **No "0 of 3 free wallets used" before there's a wallet**, as with goals
  and holdings.
- **All entries' filter finds what search finds.** Search's "Show all 8 in
  All entries" landed on the list's own simpler filter, which often showed
  nothing; the filter is now search's matcher, so several words, an
  amount, a month ("oct", "24/10"), a pool or a card find their entries.
- **The pills say what they are.** The web kept a legend behind "What do
  the pill colors mean?"; each pill on All entries says "Debt payment",
  "Savings deposit", "Charged to this card" or "Wallet" on a long press and
  to a screen reader. A filter that finds nothing offers Clear search, and
  the empty page's "Add an entry" opens Money out.
- **Editing a card spend moves the card.** The web changed a card's balance
  only on Delete, so a spend edited from RM 89.90 to RM 50 and then deleted
  took RM 50 off the card instead of what was charged.
- **Undo puts back only what the delete did.** The web's Undo restored the
  whole vault, so a spend logged or a debt paid while the toast showed was
  lost. The app puts the entry back and undoes only its own steps.
- **A debt payment in search is named after its debt** ("PTPTN · Debt
  payment"), not "Debt", as All entries and Reports name it.
- **Reports compares like with like.** "This month" (1–10 December) was set
  against the ten days just before (21–30 November) and "Last month" lost
  October's 1st. The app compares with the same days of last month (as the
  recap does), the same days of last week, the month before and the three
  months before.
- **A custom range typed backwards is read forwards** instead of showing
  nothing, and an empty range says so instead of drawing a row of empty
  bars. The note "Pie always shows expenses" shows when Expense is
  unticked (the web checked the wrong thing and never showed it).
- **The recap names a category once** when it both took and rose the most.
- **A restored vault doesn't stay open without saying so.** After a CSV
  restore the web left the data with no passcode and never mentioned it.
  "Welcome back." says "It opens without a passcode for now: anyone
  holding this phone can see it." with a Set a passcode button right
  there; the old-card-spends note sits in the same sheet instead of a
  passing toast.
- **A CSV saved again from Excel restores.** Excel's "CSV UTF-8" starts the
  file with a byte order mark, which the web read as part of the first
  column's name and refused ("CSV missing 'type' column").

- **A reminder needs a whole day.** The web scheduled a bill on day "2.5"
  as given; the phone's calendar can't fire it. Only 1–31 count.
- **A dismissed alert card can come back.** The web removed it at once;
  the Flutter app shows Undo for a few seconds.
- **Edit on an alert card loses nothing.** The web dropped the card as soon
  as Edit opened the form, so closing the form lost the alert; the Flutter
  app keeps the card until the spend is saved, and opens the details it
  filled in (note, category, the alert's wallet).
- **Tax rules follow the vault's money.** The web picked the country pack
  from the phone's time zone, so a ringgit vault opened abroad switched to
  the Global vault; the Flutter app keeps Malaysia's rules for a ringgit
  vault (SGD → Singapore, HKD → Hong Kong), and asks the phone only for
  other currencies.
- **A reminder on the 31st waits for a month that has one**, and the
  first one is worked out from today, so it never fires on the wrong day.
- **The statement check is a coloured chip.** The web ran "Checks out ✓" /
  "Doesn't add up" into the end of the grey summary line; the Flutter sheet
  shows it as its own green or amber chip, so a scan that doesn't add up is
  seen before Import.
- **A scan's figures recheck as you type.** Editing a scanned row's amount
  or balance re-runs the statement check at once, and the flagged rows clear
  as soon as the figures add up; the web rechecked only when the box lost
  focus.
- **Statement rows are cards with chips.** Kind and category are one-tap
  chips on each row instead of two selects.
- **The matched wallet says so.** A statement put into a wallet it matched by
  bank reads "Matched to {bank} — change if needed" under the picker.
- **Receipts can leave the phone.** Inside the phone app the web's
  Receipt & documents sheet hid its Download link, so a photo kept for
  LHDN could be looked at but not sent to an accountant or saved. Each file
  now has Share (the phone's share sheet), and a photo opens full screen
  with pinch to zoom (`test/tax_receipts_test.dart`).

## Moving data over

The Flutter app replaces the Capacitor app under the same app ID, so the
old app's WebView storage is still on the phone when 2.0 installs as an
update. On the first start with no vault, `lib/data/legacy.dart` opens a
hidden WebView at the old app's own address (`https://localhost`, then
`http://localhost` on Android; `capacitor://localhost` on iPhone), where the
WebView sees that app's localStorage and IndexedDB, and
`assets/legacy_move.js` reads them out:

- the vault (`duit-tracker.enc`, still encrypted with the person's
  passcode), whether it opens without one, and the phone's own choices
  (language, theme, sounds, what was already seen). Not the old
  fingerprint unlock, the cloud sign-ins, the pre-encryption store or
  debug. The lock screen then says "Your Duitful data from the previous
  version is here. Unlock it with the same passcode." An open vault opens
  by itself.
- after that, the receipt photos kept for tax (IndexedDB
  `duitful-receipts`), still sealed with the vault's key, one file each in
  the app's support folder.

It only reads; the old storage is never changed or deleted. It runs once:
`duitful.legacyChecked` records what it found, so a vault wiped later
never comes back, and a storage that couldn't be read is tried again on
the next start. The native side is generic (run a script at an address,
pass its messages back): `LegacyMove.kt` and `DuitfulLegacyMove` in
`AppDelegate.swift`, channel `duitful/legacy`, nothing sent to the
network.

`tool/legacy_move_check.mjs` runs the script in Chromium against storage
seeded the way the web app writes it (a 200 KB photo, a damaged record, an
empty profile that must not gain a database); `test/legacy_test.dart`
covers the rules with a fake WebView, `test/lock_test.dart` the line.

When the old storage can't be read, the first screen has "Restore from a
CSV file" (`lib/lock/restore.dart`, `VaultController.restoreCsv`): the
file's data in a new vault without a passcode, as the web's restore makes,
then "Welcome back." with what came back (`test/restore_test.dart`).

"Restore from backup" sits beside it (`VaultController.restoreBackup`,
handleRestoreFromDrive / openLockCloudPick): iCloud or Google Drive (a
choice when both are there), signing in to Drive first; a backup made
without a passcode opens by itself, else it asks for the passcode used on
the other phone, which the new vault keeps; then "Welcome back."
(`test/restore_test.dart`).

**Tested on real phones** with TestFlight / internal testing 1.116.0 installed over the live store app: the lock screen line, the same passcode, the entries and the receipt photos all came across.

## Parity checks

`tool/web_golden.mjs` runs the web app's own functions from `app/script.js`
on the fixtures in `test/golden/*.input.json` and writes `*.web.json`;
`test/parity_test.dart` requires the Dart port to give the same figures.
Re-run it after changing the web maths:

```sh
node app_flutter/tool/web_golden.mjs
```

`tool/web_money_out_golden.mjs` fills in the web app's own Money out sheet
in headless Chromium for 20 cases (spend, card charge, pools, wallets, pay
debt, to savings, refused amounts, an empty vault) and writes what each Save
did to `test/golden/entries/money_out.json`, with what the sheet offers
(recent chips, categories, the pickers). `test/money_out_test.dart` requires
the same records. The same script fills in the Income sheet for 8 cases and
writes `test/golden/entries/income.json`, checked by `test/income_test.dart`.

`tool/web_monthly_golden.mjs` loads a rich vault into the web app's Monthly
tab and records 34 cases: bills added (refused day 0, negative and over-cap
amounts included), rows edited and deleted, Copy from previous month, the
new-month copy (`autoRecurFromLastMonth`), and what the tab shows for five
months (rows, totals, the copy button and hint, the calendar's cells and
day panels). It writes `test/golden/entries/monthly.json`, checked by
`test/monthly_test.dart` (the web's results plus the changes listed above);
`test/monthly_screen_test.dart` drives the tab.

`tool/web_debts_golden.mjs` opens nine vaults in the web app's Debts tab
(cards, Islamic financing with ibra', unfinished instalments, payments that
never catch up, a lock-in, one debt, interest-free, a big mortgage, none)
and records each row, the summary, the payoff card under all four
strategies and 11 lump-sum cases. It writes `test/golden/entries/debts.json`,
checked by `test/debts_test.dart` against `lib/data/debts_view.dart` (the
web's words plus the changes listed above). The same script fills in the
web's Add debt form 19 times (and "Pay this month's minimums" five times,
checked by `test/bulk_pay_test.dart`) (each kind, a picked brand, both APR presets,
what the browser refuses, the free limits), edits 13 debts, deletes two and
records four paid-off sheets; `test/debt_form_test.dart` checks
`lib/data/debt_form.dart` against them, and `test/debts_screen_test.dart`
drives the tab.

`tool/web_savings_golden.mjs` opens five vaults in the web app's Savings
tab (goals at, near, past and without a target, below zero, five and six
goals, none) and records each card and the free count, fills in Add goal 10
times, edits 10 goals, deletes two and records four goals reaching their
target. It writes `test/golden/entries/savings.json`, checked by
`test/goals_test.dart` against `lib/data/goals.dart` (the web's words plus
the changes listed above); `test/savings_screen_test.dart` drives the tab.

`tool/web_pools_golden.mjs` opens five vaults in the web app's Monthly tab
(pools over, near and under their limits, rollover, a month's own limit,
pools made part-way through, the Debt pool, no limit, none) and records the
Budget Pools card for 10 months, fills in the pool form 21 times (templates,
renames, every Pro gate, what the browser refuses), deletes two pools, flips
the Active switch, copies last month's limits three times and records nine
of Money out's pool lines. It writes `test/golden/entries/pools.json`,
checked by `test/pools_test.dart` against `lib/data/pools.dart`;
`test/pools_card_test.dart` drives the card, the sheet and both pool lines.

`tool/web_invest_golden.mjs` opens ten vaults in the web app's Savings tab
(three kinds of holding, zakat on, too young for a return, a loss, a holding
wiped out, a withdrawal, no dividends, three and four holdings, none) and
records the Investments card, fills in Add holding 13 times (both kinds,
blanks, the free limit, Pro), tops up six times, updates the value five
times, records six dividends, edits nine holdings, deletes two, sets up the
retirement plan 11 ways and edits it four times. It writes
`test/golden/entries/invest.json`, checked by `test/invest_test.dart` against
`lib/data/investments.dart` and `lib/data/retirement.dart`;
`test/invest_card_test.dart` drives both cards and their sheets.

`tool/web_zakat_golden.mjs` opens 16 vaults in the web app's Savings tab
(zakat off, no nisab for each basis, below and above nisab, a haul running,
one day left, complete, below nisab mid-haul, silver, custom, savings left
out, debts above the wealth, five past payments, exactly at nisab) and
records the Zakat card, Set it up twice, five runs through the settings
dialog (bad figures, each basis, a haul in the future), Mark zakat paid four
times and Stop tracking. It writes `test/golden/entries/zakat.json`, checked
by `test/zakat_test.dart` against `lib/data/zakat.dart`;
`test/zakat_card_test.dart` drives the card and its sheet.

`tool/web_wallets_golden.mjs` opens five vaults in the web app's Savings tab
(none, one, a busy month with every kind of entry, move and adjustment plus
an archived wallet, three, four) and records the Wallets card and every
wallet's detail sheet, fills in the add / edit sheet 17 times (each kind of
pick, a typed name, blanks, bad and negative openings, dates, the free limit,
Pro, edits), archives three times, moves money nine times, adjusts six times
and deletes two moves. It writes `test/golden/entries/wallets.json`, checked
by `test/wallets_test.dart` against `lib/data/wallets.dart`;
`test/wallets_card_test.dart` drives the card and its sheets.

`lib/data/upkeep.dart` holds what `renderAll()` changes in the vault on every
render (so far the new-month copy, the Debt pool and this month's minimum
payments); the app runs it when the vault opens and after each change, and
says "Copied {n} entries from {month}." when the new-month copy ran.

`tool/web_csv_golden.mjs` opens the web app in headless Chromium (Playwright)
at a fixed time, exports a rich vault with the web's own `toCSV()`, imports
that file and the hand-written `test/golden/csv/*.in.csv` files (an old
17-column export, odd headers and bad rows) with `fromCSV()`, and writes the
results to `test/golden/csv/`. It also generates `lib/data/web_tables.g.dart`
(wallet brands, debt brands, each tax pack's reliefs). `test/csv_test.dart`
requires the Dart export to be the same file byte for byte and the Dart
import to give the same vault, fresh ids aside:

```sh
node app_flutter/tool/web_csv_golden.mjs
```
