# Duitful 2.0: UI / UX polish plan (Flutter)

The dedicated polish pass that runs after the 80 % TestFlight build
(`docs/flutter-progress.md`). `DESIGN.md` stays the owner of Duitful's look;
this plan only tightens how the Flutter app uses it, with three outside
references as checklists. Nothing here changes the brand without a yes.

## The references

| Source | Licence | What we take |
| --- | --- | --- |
| [unslop](https://github.com/heydamir/unslop) by Damir Sokolovsky | CC BY 4.0 | The "signs of slop" checklist and its starting tokens (4px spacing, type scale, radius by role, motion timings) |
| [Hallmark](https://github.com/Nutlope/hallmark) | MIT | The gate tiers (a Floor that never ships, Reflex defaults, Finish detail) and its craft numbers for colour, type, surfaces and motion |
| [Astryx](https://github.com/meta/astryx) (Meta) | MIT | The design-spec rules for user states, motion, spatial hierarchy, shape relationships and mobile type |

They are web tools (React, HTML, CSS); only their rules carry over, never
their code. unslop's checklist is adapted here with credit, as its licence
asks.

## The floor (never ships broken)

From Hallmark's Floor and Astryx's accessibility rules, checked on every
screen at 320, 360 and 430 wide, in Light, Dark, Pastel and Ocean, in
English, Malay and Chinese:

- Body text 4.5:1 on its surface, large text, icons, focus rings and field
  edges 3:1 (WCAG 1.4.3 / 1.4.11).
- Every tap target at least 44 × 44.
- Every control has a visible focus state and a screen-reader label.
- Reduced motion (`MediaQuery.disableAnimations`) shows each end state at
  once; Kira's loops stop.
- Nothing overflows, clips or truncates at 320 wide or with the phone's
  text at 130 %.
- No card inside a card.

A widget test per screen walks these (`meetsGuideline(textContrastGuideline)`,
`androidTapTargetGuideline`, `iOSTapTargetGuideline`, `labeledTapTargetGuideline`,
plus an overflow check at 320 × 640 and text scale 1.3).

## Rules for the pass

**Spacing.** One scale: 4, 8, 12, 16, 20, 24, 32, 40, 48. The web's rem
values (9.6, 8.8, 7.2, 13.6 …) round to the nearest step, inside a group
smaller than between groups (Astryx spatial hierarchy DR1–DR2). One padding
for sibling cards, one row height per list.

**Type.** Sentence case everywhere, no tracked capitals on small text (Hallmark
67, unslop "Type"). Weights 400 and 500, 600 only for a figure that must lead;
no 700. Tabular figures on every amount that compares. Body at least 15,
captions at least 12.

**Colour.** The accent (terracotta / the theme's primary) is a signal: the
main action, the selection, one key figure per screen. Red only for trouble,
green only for money in. No glow shadows; depth from surface steps and one
contact shadow.

**Shape.** Radius by role (DESIGN.md's four radii), nested radius = outer −
padding (Astryx shape DR2), focus and selection rings follow the shape they
belong to.

**Motion.** One ease-out curve for arrivals, 120–180 ms for press and
toggles, 160–220 ms for menus, 300–420 ms for sheets; press scale 0.97;
only transform and opacity; no bounce on plain UI (the jelly bubble and Kira
keep their personality, behind reduced motion). Motion explains a change and
never moves stable content (Astryx motion DR1–DR4).

**Copy.** Plain statements, no exclamation marks, a change always names what
it compares with ("+12% vs last month"), no trailing periods on buttons and
labels.

## Found so far (first audit of the Flutter code)

| Where | Finding | Fix |
| --- | --- | --- |
| `lib/home/balance_hero.dart:60` | "BALANCE LEFT THIS MONTH": capitals at 10.9px tracked 1.5 | "Balance left this month", sentence case, 12px, untracked |
| `lib/theme/theme.dart` and many widgets | Spacing from the web's rems (9.6, 8.8, 7.2, 13.6, 17.6 …) | Round to the 4px scale, one token set (`DuitfulSpace`) |
| `debts_screen.dart:601, 761`, `debt_sheet.dart:477`, `search_sheet.dart:334`, `zakat_card.dart:277` | Weight 700 | 600 at most, or size for hierarchy |
| `lib/shell/radial.dart:403`, `bottom_bar.dart:221` | Coloured glow shadows | Keep the jelly look but take the colour out of the shadow; one offset shadow |
| `lib/lock/lock_screen.dart:275` | Tracked small label | Untracked |
| All sheets | Sheet entrance and close timing not yet tied to one curve | One curve, 300–420 ms, reduced-motion fade |
| Reports, Home | Charts use six pool colours at once | Neutral steps with the accent on the one figure that matters (needs a yes: it changes the web's pie) |

**Status at 2.0.0:** all fixed. The hero label is sentence case 13px
untracked; the radial and bubble use one hard offset shadow with no colour;
the lock screen's tracked label and the glossy bubble survive only in the
old Classic look, which no theme uses any more (Teh ais / Kopi ais are
colour only, `DuitfulLook.soft`); every weight is 600 at most; the web's
rem gaps (9.6, 8.8, 7.2, 10.4, 13.6 …) round to `DuitfulSpace` (4px scale,
`lib/theme/tokens.dart`); every sheet opens on `DuitfulMotion.sheet` (ease-out, 340 / 300 ms, no animation under reduced motion); Reports is the ranked bar
list with one accent.

The full screen-by-screen audit runs at the 80 % build, with screenshots of
every screen in all four themes.

## Decisions (answered by the owner)

1. **Themes for 2.0: soft pastel cards, plus Classic.** The first try, a
   ruled ledger page in navy ink, read as "boring and corporate", so the
   owner asked for pastel. Flutter only; the web app, icon and landing page
   stay as they are.
   - **Light / Dark / System = Kuih lapis**: rose-milk page, a pandan-green
     balance card and + button, kaya yellow for highlights. Dark is the
     same at night (plum-black, deep pandan card, pale pandan actions).
   - **Ais kacang**: lilac page, grape ink, jelly red and mint.
   - **Riso**: mint paper, fluorescent pink balance card, deep teal ink.
   - **Teh ais** (light) and **Kopi ais** (dark), named by the owner on
     14 Dec 2026 (one "Classic" that followed the phone before; a saved
     `classic` opens as Teh ais): the original Duitful colours (the web's tokens) on the
     same 2.0 layout, type and bubble as every theme: colour only, no
     layout or design change (owner, 13 Dec 2026; it used to bring back
     bordered sheets, Fraunces / Inter and the glossy bubble). Each is its
     own choice now, light or dark, not following the phone.
   - The web's Pastel and Ocean choices open as Ais kacang and Riso.
   - Soft themes: one family, Instrument Sans (OFL), weights 400 / 500 /
     600, tabular figures; rounded filled cards (r-lg 24) with no border
     or shadow; solid bars and discs, one hard 2px offset shadow on the
     bubble and radial; sentence case, no tracked caps; red only for
     trouble.
   - Every ink role is at least 4.5:1 on bg, card and soft paper in every
     soft theme (`test/theme_test.dart`); Classic's colours must equal the web.
2. **Reports: a ranked bar list with one accent.** Biggest first; only the
   top category's bar is ink blue, the rest are quiet grey.
3. **Kira and the bubble stay**, restyled in the soft themes: a solid disc, no gloss or
   glow, press scale 0.97. Jelly and Kira motion stay behind reduced
   motion.

4. **Friendly, not business.** Soft themes, by screen:
   - Home greets by name ("Good morning, Aina") from the name asked at
     setup, else the plain greeting.
   - Bottom bar: icons only, the + floats in a round notch without
     touching the bar; long press shows the tab's name.
   - Each tab opens with a big title and a short line under it; Debts and
     Savings open with a coloured summary card (total debt, saved in
     goals).
   - Rows sit in filled pebbles with a coloured letter badge; card and
     menu headings get a round glyph badge.
   - Buttons are pills: green for the main action, a quiet filled pill
     for the rest, a red wash for danger; no outlines. Chips are pills,
     the picked one in the green wash; theme chips show two swatch dots.
   - Sheets: r-lg corners, a grab handle, a 22px title and a round ✕.
     Fields are filled boxes with no outline until focused (green ring).
   - Every icon is a Duitful glyph (back, close, check, search, chevrons,
     lock, ⋯), Classic included.

The redesign started at 55%; every screen built from here follows it.

## Order of the pass

1. Tokens: `DuitfulSpace`, the type roles, the motion curve and durations.
2. The floor tests for every screen, fixing what fails.
3. Home, Money out and the radial (the screens people see most).
4. Monthly, Debts, Savings, then the pages under ☰.
5. Sheets and their motion.
6. Screenshots of every screen in four themes and three languages, before /
   after, for the owner.

---

Signs-of-slop checklist adapted from unslop by Damir Sokolovsky
([@heydamir](https://x.com/heydamir)), CC BY 4.0.
