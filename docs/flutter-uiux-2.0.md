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

The full screen-by-screen audit runs at the 80 % build, with screenshots of
every screen in all four themes.

## Decisions (answered by the owner)

1. **A new direction for 2.0: "a ruled ledger page in ballpoint ink".**
   Flutter only; the web app, icon and landing page stay as they are.
   - Paper (light): cool paper `#F4F5F7`, blue-black ink `#141A2B`,
     ballpoint blue `#1F3A8A` as the one accent. Carbon (dark): `#10131C`
     with pale ink-blue `#B4C4F5`.
   - Red ink only for trouble, plus the hero's margin rule.
   - One family, Instrument Sans (OFL), weights 400 / 500 / 600 only,
     tabular figures. Fraunces and Inter are gone.
   - Cards are ruled sections: a hairline above, no box, no shadow.
   - Bars, discs and buttons are solid: no gradients, no glow, no gloss,
     no washes or blobs. One hard 2px offset shadow on the bubble and the
     radial discs.
   - Sentence case; no tracked caps.
   - Every ink role is at least 4.5:1 on bg, card and soft paper
     (`test/theme_test.dart`).
2. **Reports: a ranked bar list with one accent.** Biggest first; only the
   top category's bar is ink blue, the rest are quiet grey.
3. **Kira and the bubble stay**, restyled: a solid ink disc, no gloss or
   glow, press scale 0.97. Jelly and Kira motion stay behind reduced
   motion.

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
