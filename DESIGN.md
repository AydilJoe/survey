---
name: Duitful
description: A warm paper ledger for Malaysian money, where colour states the size of a number and nothing else.
colors:
  stage: "#e9e1d3"
  bg: "#efe9dd"
  card: "#f9f5ed"
  card-strong: "#fbf8f2"
  card-soft: "#f2ece0"
  text: "#241f1a"
  ink2: "#574e45"
  muted: "#6e6458"
  primary: "#1c2b38"
  primary-hover: "#101c27"
  brand: "#c8704b"
  brand-ink: "#a65533"
  gain: "#3d6f45"
  loss: "#bd3a42"
  danger-hover: "#a82e35"
  over-neon: "#ff2740"
  warn: "#a8631a"
  accent-sage: "#6f9457"
  accent-cool: "#5b7f9e"
  accent-tan: "#c99a68"
  accent-caramel: "#a5805f"
  rm1: "#2b5faa"
  rm5: "#2e7d4f"
  rm10: "#b8362f"
  rm20: "#c96a1e"
  rm50: "#0f7f8c"
  rm100: "#6a4193"
  border: "rgba(36, 31, 26, 0.15)"
  line: "rgba(36, 31, 26, 0.09)"
  stage-dark: "#131110"
  bg-dark: "#191614"
  card-dark: "#221e1a"
  card-soft-dark: "#2b2622"
  text-dark: "#f3ede1"
  ink2-dark: "#c4bdb0"
  muted-dark: "#a8a097"
  primary-dark: "#e8d5b9"
  brand-dark: "#dd8a63"
  gain-dark: "#7eaa7e"
  loss-dark: "#e07277"
  stage-pastel: "#f8e3cf"
  bg-pastel: "#fcecdc"
  card-pastel: "#fde3d1"
  card-strong-pastel: "#fcd7bf"
  card-soft-pastel: "#fff2e7"
  text-pastel: "#3d2b1f"
  ink2-pastel: "#634636"
  muted-pastel: "#77553f"
  primary-pastel: "#9c4325"
  action-pastel: "#f08b61"
  brand-pastel: "#ec8a5e"
  brand-ink-pastel: "#a3461f"
  accent-sage-pastel: "#7c9f6d"
  gain-pastel: "#2c6a3c"
  loss-pastel: "#b02e3a"
  warn-pastel: "#8f500c"
  stage-ocean: "#dce8f1"
  bg-ocean: "#eaf2f8"
  card-ocean: "#fbfdff"
  card-strong-ocean: "#e8f2fa"
  card-soft-ocean: "#f0f6fb"
  text-ocean: "#12263a"
  ink2-ocean: "#344d65"
  muted-ocean: "#4f6780"
  primary-ocean: "#1f5f8b"
  primary-hover-ocean: "#184d72"
  accent-sea-ocean: "#3f8f84"
  accent-cool-ocean: "#3f6f9a"
  brand-ink-ocean: "#a1502f"
  gain-ocean: "#226b45"
  loss-ocean: "#b42f3d"
  warn-ocean: "#93560f"
typography:
  display:
    fontFamily: "Fraunces, Georgia, serif"
    fontSize: "2.75rem"
    fontWeight: 500
    lineHeight: 1
    letterSpacing: "-0.04em"
  headline:
    fontFamily: "Fraunces, Georgia, serif"
    fontSize: "1.25rem"
    fontWeight: 600
    lineHeight: 1.5
    letterSpacing: "-0.2px"
  title:
    fontFamily: "Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif"
    fontSize: "1.15rem"
    fontWeight: 600
    lineHeight: 1.3
    letterSpacing: "-0.02em"
  body:
    fontFamily: "Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif"
    fontSize: "1rem"
    fontWeight: 400
    lineHeight: 1.5
    letterSpacing: "-0.1px"
  figure:
    fontFamily: "Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif"
    fontSize: "1.15rem"
    fontWeight: 500
    lineHeight: 1.5
    letterSpacing: "-0.02em"
    fontFeature: "tnum"
  label:
    fontFamily: "Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif"
    fontSize: "0.82rem"
    fontWeight: 400
    lineHeight: 1.45
  code:
    fontFamily: "'JetBrains Mono', ui-monospace, Menlo, monospace"
    fontSize: "0.9em"
    fontWeight: 400
    letterSpacing: "0.04em"
rounded:
  xs: "3px"
  sm: "8px"
  md: "14px"
  pill: "999px"
spacing:
  xs: "0.35rem"
  sm: "0.5rem"
  md: "0.75rem"
  lg: "1rem"
  xl: "1.2rem"
components:
  button-primary:
    backgroundColor: "{colors.text}"
    textColor: "{colors.card}"
    typography: "{typography.body}"
    rounded: "{rounded.sm}"
    padding: "0.7rem 1rem"
  button-primary-hover:
    backgroundColor: "#1f1a17"
  button-ghost:
    backgroundColor: "transparent"
    textColor: "{colors.ink2}"
    rounded: "{rounded.sm}"
    padding: "0.45rem 0.7rem"
  button-ghost-hover:
    backgroundColor: "{colors.card-soft}"
    textColor: "{colors.text}"
  button-danger:
    backgroundColor: "transparent"
    textColor: "{colors.loss}"
    rounded: "{rounded.sm}"
    padding: "0.7rem 1rem"
  button-danger-hover:
    backgroundColor: "{colors.loss}"
    textColor: "#ffffff"
  card:
    backgroundColor: "{colors.card}"
    textColor: "{colors.text}"
    rounded: "{rounded.md}"
    padding: "1rem"
  input:
    backgroundColor: "{colors.card-soft}"
    textColor: "{colors.text}"
    typography: "{typography.body}"
    rounded: "{rounded.md}"
    padding: "0.75rem 0.85rem"
  chip:
    backgroundColor: "{colors.card}"
    textColor: "{colors.ink2}"
    rounded: "{rounded.pill}"
    padding: "0.45rem 0.75rem"
  chip-selected:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.card}"
  tab-active-icon:
    backgroundColor: "rgba(200, 112, 75, 0.2)"
    textColor: "{colors.brand-ink}"
    rounded: "{rounded.pill}"
    height: "28px"
---

# Design System: Duitful

This file describes the app in `app/` (web, PWA and the Capacitor shell). `app/styles.css` is the implementation; the `:root` block at its top holds every token, with the dark values in the two blocks under it, the Pastel values in `html[data-theme="pastel"]` near the end of the file and the Ocean values in `html[data-theme="ocean"]` right after Pastel's. The landing page, guides and `/split` page have their own stylesheets and are not covered here.

## Overview

**Creative North Star: "The Ringgit Ledger"**

Duitful looks like a household ledger kept on warm paper. The page is a cream stock, the writing is near-black ink, and the cards are slightly whiter sheets laid on top. Almost nothing is coloured. That restraint has a purpose: the user is reading their own money, often with some worry, and a calm page lets the few coloured marks mean something.

The colour that does appear is borrowed from the Malaysian banknote series. A blue mark is an RM 1 sized amount, green RM 5, red RM 10, orange RM 20, teal RM 50, purple RM 100 and above. Every user already reads that scale without a legend, so it carries the size of a number at a glance. Terracotta, the colour of the wallet logo, marks where you are and what has focus. Red is reserved for trouble.

Density is a phone ledger: one column of cards, rows separated by hairlines, figures right-aligned in tabular digits. On wider screens the same cards flow into columns and navigation moves to the side; the cards themselves do not change.

**Key Characteristics:**
- Warm paper surfaces in three steps (stage, background, card), in light and in dark.
- Ink for text and for every action. No coloured buttons.
- Banknote hues carry amount size and nothing else.
- Terracotta for identity, location and focus only.
- Red only when something is actually wrong.
- One serif moment per screen: the wordmark and the balance.
- Flat cards with hairline borders; shadows are reserved for things that float.

## Colors

A near-monochrome warm palette, with three small sets of chroma that each have one job.

### Primary
- **Ledger Ink** (`text`, `text-dark`): body text and the fill of the primary button. In light mode the button is ink on paper; in dark mode it inverts to **Warm Sand** (`primary-dark`) with the background colour as its label, so the primary action is always the highest-contrast thing on the surface.
- **Ink Navy** (`primary`, `primary-hover`): the interactive tint in light mode. Selected filter chips fill with it, checkboxes and radios take it as their accent, today's calendar cell is outlined in it, and soft "selected" washes are a percentage of it. In dark mode the same token resolves to Warm Sand.

### Secondary
- **Terracotta** (`brand`, `brand-dark`): the wallet mark, the active tab's icon pill, the selected entry type, the spending-calendar heat ramp (14 / 28 / 44 / 60% over the card), search highlights. Used as a fill or tint.
- **Terracotta Ink** (`brand-ink`): the same hue darkened to pass contrast as a line. Focus rings, active-tab glyphs, small inline links that need to stand out.

### Tertiary
- **Banknote scale** (`rm1`, `rm5`, `rm10`, `rm20`, `rm50`, `rm100`): amount size. The thresholds live in `denomToken()` in `app/script.js`: up to RM 1, 5, 10, 20, 50, then everything above. Each has a brightened dark-mode value in `styles.css`.
- **Money Green** (`gain`) and **Trouble Red** (`loss`): a positive balance or incoming money; an overspend, an overdue payment or a negative balance. `over-neon` is the hotter alarm used only on a blown budget bar.
- **Amber** (`warn`): attention without alarm, such as a payment due soon or an OCR total to double-check.
- **Sage, Slate, Tan, Caramel** (`accent-sage`, `accent-cool`, `accent-tan`, `accent-caramel`): quiet category accents. Sage for savings and progress bars, Slate for Pro, Drive and licence tags, Tan and Caramel for instalment badges and the gradient on a few feature cards.

### Neutral
- **Stage, Paper, Sheet** (`stage`, `bg`, `card`, plus `card-strong` for the balance card and `card-soft` for inputs and hovers): the three surface steps. Dark mode keeps the same three steps in warm near-black (`stage-dark`, `bg-dark`, `card-dark`).
- **Second Ink and Muted** (`ink2`, `muted`): secondary text and captions. Both pass 4.5:1 on a card in both themes.
- **Hairlines** (`line`, `border`): row dividers and card or control outlines, drawn as transparent ink so they sit correctly on any surface step.

### Named Rules
**The Banknote Rule.** Chroma states the size of a number. If a colour is not telling the user how big an amount is, where they are, or that something is wrong, it should be ink.

**The Trouble Rule.** Red means trouble. Having a debt is not an error, so debt totals and upcoming payments are plain ink. Overdue, overspent and negative are red.

**The Token Tint Rule.** Soft washes are written as `color-mix(in srgb, var(--token) N%, transparent)`, never as a literal `rgba()` of the light value. A literal navy tint disappears on a dark card.

## Typography

**Display Font:** Fraunces (with Georgia, serif)
**Body Font:** Inter (with the system sans stack)
**Label/Mono Font:** JetBrains Mono (with ui-monospace, Menlo)

**Character:** Inter does nearly all the work, quietly and in three weights (400, 500, 600). Fraunces appears twice per screen at most, which is what lets the balance read as the reason the app exists.

### Hierarchy
- **Display** (Fraunces 500, 2.75rem, line-height 1, -0.04em): the balance on Home. The currency sits at half size and the cents at about 0.38 of it, in muted ink. Steps down to 2.15rem and 1.6rem for 7 and 10 digit figures.
- **Headline** (Fraunces 600, 1.25rem): the Duitful wordmark in the header and on the lock screen. Nothing else.
- **Title** (Inter 600, 1.15rem, -0.02em): card headings and subpage titles.
- **Body** (Inter 400, 1rem, line-height 1.5): row names, form values, prose. Row names run at 0.95rem.
- **Figure** (Inter 500, tabular digits, 0.95 to 1.15rem): every ringgit amount. Weight 500, not bold; alignment and tabular digits make the column, not heaviness.
- **Label** (Inter 400 to 600, 0.72 to 0.85rem, muted or second ink): captions, hints, field labels, chips, tab labels (0.82rem / 600).
- **Code** (JetBrains Mono, 0.9em): currency codes such as `MYR`, raw receipt text, licence keys, n-of-m counters.

### Named Rules
**The Scarce Serif Rule.** Fraunces is for the wordmark and the one headline figure. Card titles are Inter.

**The Machine Text Rule.** Monospace is for text a machine produced or will read. Words like "Min payment" or "Instalment" are Inter, even inside a badge.

## Layout

One column of cards on a phone: `main` is capped at 640px with a 0.75rem gutter, cards are 0.85rem apart with 1rem of padding. Inside a card, related controls sit 0.35 to 0.5rem apart and groups 0.75 to 1rem apart.

From 640px the cards flow into a grid (`auto-fill`, 280px minimum column, 1.2rem gap), and the frame widens to 1320px on desktop. Headline cards span the full width. Between 1000 and 1280px wide (iPad landscape, iPad Pro upright) the grid is held at two columns, since three 280px columns squeeze a card's controls; on Home the Add entry form spans two rows so Today sits under the balance, and one-off notes take the row. Debt and goal lists span the row from 640px. A card whose inside depends on its own width (the balance breakdown's four tiles) uses a container query, not a viewport one: half an iPad is a phone-width card.

Navigation follows the screen, not the device:
- **Bottom bar** on a tall phone: five tabs (Home, Monthly, Debts, Savings, Settings).
- **Side rail** (5rem) from 600px wide, or from 440px wide when the screen is shorter than 720px.
- **Sidebar** with labels from 1000px.

The same rule lives in `FoldLab.navFor` in `folds/fold-lab.js`, and the e2e suite checks the two agree. Daily, Reports and Tax are subpages of Home, reached from Home and left with a pill-shaped back button.

Touch targets are at least 44px, sidebar rows included (an iPad is fingers). Safe-area insets pad the header, the bottom bar and the rail. Every modal sheet keeps 8px clear of the status bar and the home indicator (`--sat` / `--sab` on `:root`, which are `env(safe-area-inset-top/bottom)`) and scrolls inside when it is taller. On iPad the app runs full screen in every orientation (no Split View), so these sizes are the whole screen.

## Elevation & Depth

Flat by default. Depth comes from the three paper tones and a hairline border; a card's own shadow is a single 1px contact line that is barely visible. The page backdrop carries faint radial washes of ink, sage and tan in light mode so the paper does not look like a flat fill.

### Shadow Vocabulary
- **Contact** (`0 1px 2px rgba(0,0,0,.05)`): every card at rest.
- **Lift** (`0 1px 2px rgba(42,36,32,.04), 0 8px 24px rgba(42,36,32,.05)`): the lock screen mark and the few things that sit above the page.
- **Sheet** (`0 -10px 40px rgba(42,36,32,.12), 0 1px 3px rgba(42,36,32,.05)`): dialogs and bottom sheets, over a `rgba(42,36,32,.35)` backdrop.
- **Float** (`0 10px 30px rgba(0,0,0,.18)`): toasts and the save-failed banner.

### Named Rules
**The Flat Sheet Rule.** If it scrolls with the page it has no drop shadow. Shadows mean "this is floating above your ledger": dialogs, menus, toasts.

**The One Blur Rule.** Cards never blur — the `--glass-*` tokens are historical names for solid card colours. Frosted/blurred surfaces are limited strictly to the bottom tab bar (88% stage colour, 14px blur), the `#ai-think` backdrop (6px blur), and the 2.0 Jelly Bubble capsules & radial scrim (`--jelly-scrim`, 7px blur).

## Shapes

Four radii, each with a job. Hairline marks and bars are barely rounded (3px). Things you tap are gently rounded (8px): buttons, tabs, day chips, tiles. Containers are softer (14px): cards, dialogs, inputs, list tiles, toasts. Pills are fully round: amount shortcuts, filters, badges, the active-tab highlight, round icon buttons. Circles stay a literal 50% where the circle is structural, such as avatars and step numbers.

Borders are hairlines (0.5px, rendering as 1px on standard screens) in transparent ink. A debt row carries a 3px left stripe in its banknote hue; that stripe is data, not decoration.

**The Four Radii Rule.** Use `--r-xs`, `--r-sm`, `--r-md` or `--r-pill`. A literal pixel radius is a bug.

## Components

### Buttons
Calm and literal: one filled button per card at most, everything else outlined.
- **Shape:** gently rounded (8px), 0.7rem by 1rem padding, Inter 600 at 0.95rem.
- **Primary:** ink fill with card-coloured label; warm sand with dark label in dark mode.
- **Ghost:** transparent with a hairline border and second-ink label, 0.85rem. Hover fills with `card-soft`.
- **Danger:** outlined in red at rest, fills red on hover or focus. Destructive actions in a row of actions use the ghost-danger variant and are pushed to the far edge.
- **Pressed:** every button scales down (0.98; small round controls 0.95) in 60ms and eases back over 220ms. Colour, border and shadow changes take 150ms.
- **Focus:** a 2px terracotta-ink ring, 2px offset, on every focusable control.

### Chips
- **Amount shortcuts and filters:** pills on the card colour with a hairline border and second-ink label (0.82rem / 500).
- **Selected filter:** fills ink navy with a card-coloured label.
- **Entry type (Spend / Pay debt / Save):** larger 14px tiles; the selected one takes a 14% terracotta wash, a terracotta border and a terracotta-ink icon.
- **Day chips and badges:** 8px or pill, tinted from the token that explains them: neutral ink for today, amber for soon, red for late, green for income.

### Cards / Containers
- **Corner Style:** softly rounded (14px).
- **Background:** `card`; the balance card uses `card-strong`.
- **Shadow Strategy:** Contact only. See Elevation.
- **Border:** 0.5px hairline.
- **Internal Padding:** 1rem. Never nest a card in a card; inner groups are list tiles or hairline-separated rows.

### Inputs / Fields
- **Style:** `card-soft` fill, hairline border, 14px radius, 1rem text so iOS does not zoom.
- **Amount fields:** 1.5rem, weight 500, tabular digits.
- **Focus:** 2px terracotta-ink outline and matching border.
- **Error:** message below in red on an 8% red wash with a 25% red hairline.

### Navigation
- **Bottom bar:** frosted stage colour, icon over label. The active tab's icon sits in a terracotta-tinted pill and its label turns full ink; inactive tabs are muted.
- **Rail and sidebar:** same icons; in the sidebar the active row gets a terracotta bar on its leading edge.
- **Middle Jelly Bubble (2.0):** the one way to add or ask. A 64px glossy translucent Jelly capsule (56px on the rail / sidebar) raised 1.4rem out of the bottom bar, cut from it by a 4px `--stage` ring, styled from tokenized `--jelly-*` properties across Light, Dark, and Pastel (stacked radial gradients, glossy specular `::before`, bottom glint `::after`, soft rim & glow). Free: a 1.9rem `+` inside a dark Jelly capsule (`--jelly-dark-a` / `--jelly-dark-b`). Paid/Pro/Trial: Kira inside the warm translucent Jelly capsule. Tap plays a soft bloop + light haptic + elastic squish; hold (480ms, both Free and Paid) charges with rising liquid bubbling blips + escalating haptics (cancelling immediately on early release) then pops with 14 fixed droplets into `#voice-dialog`. Pressed scales to 0.94; focus is a 3px `--brand` ring. Under `prefers-reduced-motion: reduce`, morph, squish, charge, pop, and droplets are disabled.
- **4-Bubble Jelly Radial:** 4 glossy 56px Jelly bubbles left → right (**Scan**, **Money out** [dark Jelly], **Income** [gain Jelly], **Kira** [Paid/Pro/Trial, sparkle] / **Docs** [Free, document]) over a blurred `--jelly-scrim`, each with a `--card` pill label (0.72rem, 600) under it; on the rail / sidebar a curved column with labels beside. The bubble's place shows a Jelly close button. Items spring out of the bubble (0.38s overshoot, 22ms stagger) under `prefers-reduced-motion: no-preference`, fading in place under reduced motion.
- **Sheets:** the **Money out** 3-tab modal (`#add-dialog`: Spend / Split / Pay debt), the **Income** modal (`#income-dialog`, `--gain` accent), the **Unified Kira / Docs hub sheet** (`#kira-hub-dialog`: compact Kira meter or "Get Kira" card + accessible voice entry + 4 doc import rows), the ☰ menu (48px rows, muted 1.2rem icons, a `/` key hint where there is a keyboard), and every other form are `.edit-dialog` cards; Home itself has no form.
- **Header:** the wallet mark in a small card tile, the serif wordmark, a one-line greeting and date, then round ☰ (menu: Search, Settings, Reports, Tax, help) and privacy buttons. Once after 2.0 a small `--card` callout with happy Kira points at ☰ ("Settings moved here").
- **On-device AI badge:** in the phone app, when the phone's own AI is ready and switched on, a 22px terracotta-tinted pill beside the wordmark: a sempoa (inline SVG, `currentColor`, 14px, `20×20` viewBox: a light frame at 75%, two rods at 45%, a solid beam, and six pill beads — one heaven bead above the beam and two earth beads below on each rod; the beads carry the weight so it reads as an abacus, not a dice face) and "AI". Terracotta because it states identity, not an amount. Static at idle; it shimmers once, the first time it ever appears, only with motion allowed. While on-device AI works (`.is-thinking`) the beads count: four flicks (left earth, right earth, left earth, right heaven), each a quick snap with a hair of overshoot and a settle, a hold, then a smooth reset — a 2.2s loop, transform and opacity only — and the chip's tint blinks with each flick. Under reduced motion the whole badge breathes in opacity instead. Nothing on the web, while the model downloads, or when switched off.
- **Kira (mascot, `kira.js`):** a cartoon receipt with a face (spec: `docs/plans/kira-moods.html`). Paper `--card-soft`, outline, receipt lines (45%), cheeks (28%) and arms `--brand` — identity, so terracotta; face `--text`; sparkle, coin and party pom `--accent-3`; sweat drop `--accent-4` mixed 70% into `--card`. Moods: happy (empty states, welcome with a wave), proud (a logged spend, a running streak), sleepy (no-spend day), worried, party, and counting — holding the badge's sempoa, **only while on-device AI runs** (the `#ai-think` sheet). Moments only: never over a balance, a debt, a tax figure or a form, one Kira per screen, one short line of words. Idle float/blink loops only on empty states and the welcome; everything else plays once and rests; nothing moves under reduced motion, and the logging hop is skipped. Since 1.75.0: the eyes (`.kira-eyes`, round or ^^) follow the last tap by up to 1.6 SVG units and ease back; only the receipt paper takes the pointer (squish + blink + `--accent-3` sparkles, ~500ms); celebrations (debt paid off, a milestone, a later goal, the first-run debt-free date, the tour's last step) are party Kira plus a 22-piece burst in `--brand` / `--accent-3` / `--accent` / `--primary` / `--accent-4`, 1.1s; worried Kira appears only beside the kind line `.kira-note` (`--ink2` text) under the figures. Since 1.80.0: listening Kira (eyes up, a small "o", `--brand` sound arcs `.kira-ear` at 70% / 40% that pulse while the mic is open, one nod per new word) sits beside the Voice sheet's title only — happy at rest, proud once there is a spend; it is not the sempoa. Holding Home's Kira (350 ms) opens that sheet listening; the status line under the mic row is `--primary` ("Listening…") or `--warn-yellow-ink` (the microphone note). Widgets draw a static Kira from the widget palette (paper = card, outline = icon / ring colour, face = text).
- **Festive Kira (1.76.0, `kira-seasons.js`, "Kira festive" in `styles.css`):** outfits for Malaysian holidays (rules: `docs/plans/kira-festive.md`). Props only on the head, in the hand or beside / under the feet — never on the face or the paper. These are the one place fixed colours are allowed, as named custom properties with dark and Pastel variants: `--kf-flag-red` `#cc0001`, `--kf-flag-white`, `--kf-flag-blue` `#010066`, `--kf-flag-yellow` `#ffcc00` (the Jalur Gemilang, never tinted; 14 stripes, canton over the top eight, crescent and 14-point star), `--kf-red` (ang pao, lantern, Santa hat), `--kf-gold` / `--kf-gold-deep` (crown, crescent, party hat, kolam dots), `--kf-orange` (mandarin), `--kf-green` (duit raya, Maulidur Rasul crescent), `--kf-songkok` (+ `-hi`, `-edge` so it reads on dark), `--kf-fur`, `--kf-hardhat`, `--kf-flame`, `--kf-pelita`, `--kf-diya`, `--kf-lotus`, `--kf-ketupat`, the Thaipusam garland (`--kf-saffron`, `--kf-marigold`, `--kf-teal`, `--kf-magenta`) and the Kaamatan / Gawai beads (`--kf-bead-r/y/k/w`). The shared-holiday bunting and the kolam line use tokens (`--brand`, `--accent-3`, `--accent`, `--accent-4`). No festive colour ever means money. Ramadan and the religious days are calm: no party mood, no confetti, no food props. The greeting is one `.kira-greet` card line on Home (600 weight, `--text`), dismissible.
- **AI thinking sheet (`#ai-think`):** only for an AI call the person is waiting on. The badge's sempoa lifts out of the header and grows (14px → 104px, FLIP, a slight spring past full size) into a small centred card on a `--stage` 55% backdrop with a 6px blur; there it counts with a soft terracotta glow pulsing on each flick, under "Your phone's AI is reading…" and one task line. It floats back into the badge when done (never shown under 700ms) and the badge glyph lands with a small pop. A quiet Hide (and Escape / Back, or a tap on the backdrop) puts it away. Reduced motion: no flight, the card fades and the mark breathes.
- **AI progress:** a long batch (a statement's suggestions, a pile of tax spends) fills the badge's tint left to right in `--brand` at 34% (clipped, so the pill ends stay round), and the sheet shows a 6px `--brand` bar with "4 of 20" in tabular figures. A statement batch shows the sheet for 1.2s, then the mark tucks back into the badge so the review stays usable; answers land in their rows in place with a terracotta "AI" pill beside the payee and one soft terracotta flash. Done: the tint fills, the beads land with a small pop, the tint fades. Reduced motion: no fill; the progress is in words (the badge label, the live region, the sheet). The "What on-device AI does" sheet wears the same mark (`.ai-info-mark`, terracotta tile). A tap opens the "What on-device AI does" sheet: sage icon tiles (the `.ai-intro-mark` tint) on `--card-soft` rows, one title and one line each, then a plain "never" list with a muted no-sign; no paragraphs.

### Balance card (signature)
The first thing on Home. A caption, the month, then the balance in Fraunces, green when positive and red when negative. Under it a thin progress bar of spend against income, the per-day figure to stay on track, and a hairline-separated debt total with the debt-free date. It is the only place the serif figure appears.

### Home cards (1.101.0)
The optional dashboard cards on Home are plain cards, never a second balance: a Title, at most one figure in Inter 500 at 1.5rem with tabular digits (the serif stays the balance's), rows like Top spending (name left, figure right, a 6px `--primary` bar at 10% track), and the same quiet full-width ghost link as Today and Top spending. A negative net worth or an over pool is `--loss` (trouble); everything else is ink. Empty states are one muted line, no glyph, no Kira. "Edit Home" is a ghost button centred under the last card. The Edit Home sheet is an `.edit-dialog`: hairline rows with 44px ↑ / ↓ / − icon buttons (the accessible path), a muted six-dot grip shown only under `prefers-reduced-motion: no-preference` (the lifted row takes the Float shadow), "Add a card" as full-width ghost rows with a +, and an underlined muted "Reset to default" beside the one primary Done.

### Toasts (snackbar, 1.107.0)
`#toast` (and `.app-toast`) is a bar, not a pill: up to 32rem wide with a 16px gutter, `--r-md`, the inverse surface (`--text` fill, `--bg` words), the Float shadow, 48px tall. It sits above the bottom bar and the lifted bubble on phones (`--tabbar-h` + `--toast-lift`), beside the rail / sidebar on wider screens, and at `--sab` + 12px inside an open sheet. Actions (Undo, Split…) are text buttons at its end in a `--brand` tint of `--bg`, no underline. It slides up 14px only under `prefers-reduced-motion: no-preference`.

### Pickers (1.107.0)
`<select>`, date and month fields keep the phone's own picker (iPhone wheel, Android calendar): only the closed field is styled, the same as a text field, at least 2.75rem tall, with a small `--muted` chevron drawn by two gradients (no image, so it follows every theme). Quiet in-row pickers (`.currency-picker`, `.voice-chip`) keep their own look.

### List rows
A name on the left, a tabular figure on the right, a muted meta line under each, hairlines between rows. Row actions are one visible button (Pay, Add) plus a `⋯` menu for Edit and Delete.

### Interaction motion
Motion here is feedback, not decoration. The tokens are `--ease-out` (`cubic-bezier(0.22, 1, 0.36, 1)`), `--dur-press` (60ms), `--dur-fast` (150ms) and `--dur-open` (200ms) in `app/styles.css`.
- **Press:** every tappable control scales in quickly and eases back. On pointer devices, tiles that open something lift by 1px on hover.
- **Select:** the tab you open pops its icon pill into place (320ms); a chosen entry type or chip settles in (240 to 300ms).
- **Open:** row menus, the balance breakdown and anything behind a disclosure fade down 4px into place (200ms). Dialogs rise 12px over a fading backdrop (280ms).
- **Arrive:** a new entry lands at the top of Today under a green wash; savings and budget bars grow to their value when drawn.
- **Close:** instant. The user is done; do not make them watch it leave. The one exception (1.107.0) is a sheet swiped down on a phone: it keeps following the finger off the bottom (180ms) or springs back (220ms, none under reduced motion).
- **Hover (1.107.0):** every `:hover` rule lives inside `@media (hover: hover)`; a tap never leaves a control lit. Put the `:focus-visible` half of a shared rule outside it (e2e parses `styles.css` for this).

**The Reduce Motion Rule.** Every movement sits behind `prefers-reduced-motion: no-preference`. Colour changes stay on for everyone, because they do not move.

## Pastel theme

Settings → Appearance offers System, Light, Dark, **Pastel** and **Ocean** (below). The choice lives in `localStorage` (`duit-tracker.theme`, outside the vault, applied before first paint by `theme-boot.js`). The first-run setup's name page offers the same five as small live preview tiles (`setThemeChoice`, the same setting); their swatches are the `--preview-*` tokens in `:root`, fixed in every theme because each tile shows another look. Pastel is free, like every theme, and it is a light theme: `color-scheme: light`, and every dark media block is guarded with `:not([data-theme="light"]):not([data-theme="pastel"]):not([data-theme="ocean"])` so a phone in dark mode never leaks dark tokens into it (Ocean is light too).

Pastel is bubbly, soft and warm: cream-peach paper, deep cocoa ink, peach cards that look slightly puffed up, a coral pill for the main action and a sage tab bar. It changes values, not meanings. Ink is still text, green is still money in, red is still trouble, amber is still attention, and the banknote scale is untouched.

| Token | Pastel | On the card |
|---|---|---|
| `stage` / `bg` / `bg-elev` | `#f8e3cf` / `#fcecdc` / `#fae5d2` | |
| `card` (peach sheet) | `#fde3d1` | |
| `glass-bg-strong` (balance card) | `#fcd7bf` | |
| `card-soft` (cream well: inputs, inner tiles, ghost buttons) | `#fff2e7` | |
| `text` (cocoa ink) | `#3d2b1f` | 10.9:1 |
| `ink2` | `#634636` | 7.0:1 |
| `muted` | `#77553f` | 5.4:1 (4.9:1 on the balance card) |
| `primary` (deep coral: links, selected chips, checkboxes) | `#9c4325` | 5.3:1; cream label on it 5.6:1 |
| `pastel-action` / hover (the primary button fill, cocoa label) | `#f08b61` / `#ea7c4f` | label 5.4:1 / 4.7:1 |
| `brand` / `brand-ink` (coral) | `#ec8a5e` / `#a3461f` | ink 5.0:1 |
| `accent` (sage: the wallet tile, the tab bar tint) | `#7c9f6d` | |
| `gain` / `loss` / `warn` | `#2c6a3c` / `#b02e3a` / `#8f500c` | 5.3 / 5.2 / 5.1:1 |
| `warn-red-ink` / `warn-yellow-ink` | `#9a3a1f` / `#7f5a0e` | 5.7 / 5.1:1 |
| `pastel-shine` / `pastel-shade` (shadow tints only) | `#fffaf5` / `#96623c` | |
| `r-sm` / `r-md` | 12px / 22px | |

Every text pair is AA on the card, the cream well and the page, and the e2e suite measures them.

- **Puffy cards.** Cards and dialogs carry `inset 0 2px 0` shine (55%), `inset 0 -3px 6px` shade (8%) and a low `0 10px 22px -14px` shade drop (50%), each a `color-mix()` of `--pastel-shine` / `--pastel-shade`. This is the one place the Flat Sheet Rule bends, and only in Pastel.
- **Pills.** Primary, ghost and danger buttons are pills. The primary button is the coral pill with a cocoa label (weight 800), not ink. Chips take a 14% coral wash over the cream well. Tiles and tabs keep their own corners.
- **Navigation.** The bottom bar is sage-tinted stage (34% sage), labels in `ink2`; the tab you are on sits in a cream pill.
- **Type.** Nunito (SIL OFL 1.1, `app/vendor/fonts/`, one variable woff2, latin subset, 38 KB) replaces Inter and Fraunces in Pastel, body at 500, headings and the balance at 800. The wordmark gets a coral highlighter swash. The `@font-face` is fetched only when an element uses the family, and only Pastel rules name it, so Light and Dark never download it; `sw.js` precaches it and `build-web.mjs` bundles it so Pastel works offline. Chinese falls through to the system font.

**The Pastel Rule.** Pastel may change a value, a radius, a shadow or the font. It may not change what a colour means.

## Ocean theme

Ocean (1.105.0) is the fifth choice in Settings → Appearance and the setup's look tiles (swatch `--preview-ocean-*`). It is calm and quiet, like a good bank app: pale blue-white paper, white cards with a faint blue edge, deep navy ink, a calm deep-blue main button and sea-green touches. Like Pastel it is free and light (`color-scheme: light`, skipped by every dark guard, painted before the first frame by `theme-boot.js`, splash colours inline in `index.html`, status bar `#dce8f1`). Unlike Pastel it moves **only the palette**: Inter and Fraunces, the four radii and the flat sheets stay exactly as in Light.

| Token | Ocean | On the card |
|---|---|---|
| `stage` / `bg` / `bg-elev` | `#dce8f1` / `#eaf2f8` / `#e2edf5` | |
| `card` (white sheet, a breath of blue) | `#fbfdff` | |
| `glass-bg-strong` (balance card) | `#e8f2fa` | |
| `card-soft` (inputs, inner tiles) | `#f0f6fb` | |
| `text` (deep navy) | `#12263a` | 15.1:1 |
| `ink2` | `#344d65` | 8.6:1 |
| `muted` | `#4f6780` | 5.8:1 (5.0:1 on the balance card) |
| `primary` / hover (calm blue: the main button, links, selected chips) | `#1f5f8b` / `#184d72` | 6.7:1; white-ish `card` label on it 6.7:1 |
| `accent` (sea green: jelly tints, the lock-screen wash) / `accent-4` (harbour blue) | `#3f8f84` / `#3f6f9a` | accent-4 5.2:1 |
| `accent-3` (sand: Kira's sparkle and coin) / `accent-5` (driftwood) | `#d2a76c` / `#9c8466` | |
| `brand` / `brand-ink` (terracotta stays: it is the icon's colour) | `#c8704b` / `#a1502f` | ink 5.6:1 |
| `gain` / `loss` / `warn` | `#226b45` / `#b42f3d` / `#93560f` | 6.3 / 6.0 / 5.8:1 |
| `warn-red-ink` / `warn-yellow-ink` | `#9c3a22` / `#7d5a0c` | 6.8 / 6.2:1 |

Every text pair is AA on the card, the well, the page and the balance card, and the e2e suite measures them. Borders, lines, shadows, glass edges, the warn tints, the over-neon glow and every `--jelly-*` value are `color-mix()` of Ocean tokens (navy for lines, the blue for shadows, sea green for the bubble's glow), never literal rgba.

- **Main button.** `button.primary` is `--primary` with a `--card` label (Light uses `--text`), so the one blue thing on a screen is the thing to press; the lock screen's Get started and an armed Slide to Save follow it.
- **Lock screen.** No picture: a token-only `linear-gradient` from harbour blue through sea green into the stage stands in for the dawn horizon.
- **What stays.** Terracotta still marks where you are (the active tab) and focus; the banknote scale and festive colours are Light's. Home-screen widgets show the Light look for Ocean (they have no Ocean palette).

**The Ocean Rule.** Ocean changes values only. Not the type, not a radius, not a shadow's shape, and never what a colour means.

## Do's and Don'ts

### Do:
- **Do** read every colour from a token in `:root`, and keep the two dark blocks in `styles.css` identical to each other.
- **Do** write tints as `color-mix()` of a token so they survive the theme switch.
- **Do** use ink for actions. The primary button is `text` on light and warm sand on dark.
- **Do** set amounts in Inter 500 with tabular digits, right-aligned.
- **Do** keep body and caption text at 4.5:1 or better; `ink2` and `muted` are tuned for that on a card.
- **Do** keep touch targets at 44px or more.
- **Do** respect `prefers-reduced-motion`; give every new animation a reduced variant, as the existing ones have.

### Don't:
- **Don't** use a banknote hue, terracotta or red for decoration. Each has one meaning.
- **Don't** colour a debt total or a normal upcoming payment red.
- **Don't** add a radius outside the four, or a drop shadow to anything that scrolls with the page.
- **Don't** set words in monospace, or a second heading in Fraunces.
- **Don't** hard-code a hex or `rgba()` in a component rule, or reference a token that `:root` does not define.
- **Don't** add blur or glass to cards; only the bottom bar, `#ai-think` backdrop, 2.0 Jelly Bubble capsules / radial scrim, and the full-screen `#voice-dialog` stage (`backdrop-filter: blur(22px)` with solid dim fallback and `--sat`/`--sab` safe-area padding) use blur.
- **Voice stage waves (2.0 Stage B):** Three SVG stroke layers using tokens only (`--primary`, `--accent-3`, `--paid`/`--brand` with `color-mix()` tints) driven by native `speechLevel` (`0..1` float), falling back to a calm idle wave when no level is available; under `prefers-reduced-motion: reduce`, moving waves are hidden and replaced by a single level-scaled ring (`.voice-rm-ring`).
- **Voice slide targets (1.97.0):** while the bubble is held, the mic sits at the bubble (`--card` disc, `--primary` glyph and 1.5px ring; a `--primary` 55% ring pulses with `speechLevel`) with two 64px discs on a small arc above: Cancel (`--card`, `--text` ✕; hovered: `--text` 12% tint and border) up-left, Save up-right — dimmed (`--card-soft`, `--text` 38%) until there is something to save, then filled like the primary button in each theme (light `--text` / `--card`, dark `--primary` / `--bg`, Pastel `--pastel-action`, Ocean `--primary` / `--card`). Hovered targets grow to 1.12 and show a `--card` pill label beside them (outward); under reduced motion only the colour changes. The thumb's path is never drawn. The first-hold hint reuses the `.bubble-hold-hint` pill. An empty stage's Save (`#voice-save:disabled`) is a `--text` 10% fill with 42% text, no shadow, default cursor in every theme.
- **Don't** put a card inside a card.
- **Don't** add a looping animation, a delay before a tap registers, or an exit animation on a dialog.
