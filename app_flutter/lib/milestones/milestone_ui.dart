// Milestones on screen (#milestone-dialog and #milestones-card in the web
// app): the celebration sheet with party Kira and confetti, a share that
// plays the milestone as a story slide (with motion, saved as a picture,
// never an amount), and the Reports card with what's earned and the next
// two to aim for.
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/milestones.dart';
import '../haptics.dart';
import '../home/streak_sheet.dart' show StreakFlame;
import '../i18n.dart';
import '../kira/kira_moments.dart';
import '../story/story_facts.dart';
import '../story/story_page.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';

/// Off in tests unless a test turns it on (the web's
/// DUITFUL_MILESTONE_SHEETS), so sheets never pop up mid-test.
bool milestoneSheets = true;

/// The milestone as one story slide.
StorySlide milestoneSlide(Milestone m) => StorySlide(
  kind: StorySlideKind.milestone,
  kicker: tr('Milestone unlocked'),
  count: m.streak,
  big: m.streak == null ? milestoneShareTitle(m) : null,
  line: m.streak != null ? tr('days in a row. One day at a time.') : tr(m.sub),
  mood: 'party',
);

String milestoneShareText(Milestone m) =>
    '${tr(m.share)}\n\n${tr('Duitful: a private money and debt tracker.')} '
    'https://duitful.app/?utm_source=app&utm_medium=share&utm_content=milestone-${m.id}';

Future<void> shareMilestone(BuildContext context, Milestone m) =>
    openStorySlides(
      context,
      [milestoneSlide(m)],
      shareText: milestoneShareText(m),
      first: m.id.length,
    );

Future<void> showMilestoneSheet(BuildContext context, Milestone m) {
  Haptics.heavy();
  return showDuitfulSheet<void>(context, (_) => MilestoneSheet(milestone: m));
}

/// The milestone's mark: the streak flame, or a Duitful glyph.
Widget _mark(String icon, double size, Color colour) => icon == 'flame'
    ? StreakFlame(
        size: size,
        stroke: colour,
        fill: DuitfulColors.tint(colour, 0.25),
      )
    : GlyphIcon(
        switch (icon) {
          'down' => Glyph.debts,
          'calendar' => Glyph.monthly,
          'target' => Glyph.savings,
          'pen' => Glyph.sparkle,
          _ => Glyph.check,
        },
        size: size,
        color: colour,
        stroke: 2,
      );

class MilestoneSheet extends StatelessWidget {
  const MilestoneSheet({super.key, required this.milestone});
  final Milestone milestone;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final m = milestone;
    return SheetFrame(
      key: const Key('milestone-sheet'),
      title: '${milestoneTitle(m)}.',
      titleColor: c.gain,
      closeKey: const Key('milestone-close'),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: DuitfulSpace.s12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const KiraCelebrate(key: Key('milestone-kira'), width: 46),
              const SizedBox(width: DuitfulSpace.s12),
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: DuitfulColors.tint(c.gain, 0.14),
                ),
                child: Center(child: _mark(m.icon, 34, c.gain)),
              ),
            ],
          ),
        ),
        Text(
          tr(m.sub),
          key: const Key('milestone-sub'),
          textAlign: TextAlign.center,
          style: DuitfulType.body(c, size: 15.5),
        ),
        const SizedBox(height: DuitfulSpace.s16),
        DuitfulButton(
          key: const Key('milestone-share'),
          label: tr('Share it'),
          big: true,
          look: ButtonLook.gain,
          icon: GlyphIcon(Glyph.send, size: 18, color: c.card),
          onPressed: () => shareMilestone(context, m),
        ),
        const SizedBox(height: DuitfulSpace.s8),
        DuitfulButton(
          key: const Key('milestone-done'),
          label: tr('Nice'),
          big: true,
          look: ButtonLook.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

/// Reports → Milestones.
class MilestonesCard extends StatefulWidget {
  const MilestonesCard({super.key, required this.raw, required this.today});
  final Map<String, dynamic> raw;
  final String today;

  @override
  State<MilestonesCard> createState() => _MilestonesCardState();
}

class _MilestonesCardState extends State<MilestonesCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final rows = milestoneRows(widget.raw, widget.today, all: _all);
    final earned = milestonesEarned(widget.raw);
    final total = activeMilestones(widget.raw).length;
    return LedgerCard(
      key: const Key('milestones-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(title: tr('Milestones'), glyph: Glyph.check),
          Text(
            tr('{n} of {total} earned', {'n': earned, 'total': total}),
            key: const Key('milestones-count'),
            style: DuitfulType.label(c, size: 13),
          ),
          const SizedBox(height: DuitfulSpace.s8),
          for (final r in rows)
            _Row(
              row: r,
              onShare: r.earned ? () => shareMilestone(context, r.m) : null,
            ),
          if (!_all && rows.length < total)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('milestones-more'),
                onPressed: () => setState(() => _all = true),
                child: Text(tr('Show all')),
              ),
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.row, this.onShare});
  final MilestoneRow row;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final r = row;
    final colour = r.earned ? c.gain : c.muted;
    final progress = !r.earned && r.p.need > 0 && !r.p.money
        ? tr('{have} of {need}', {
            'have': r.p.have.round(),
            'need': r.p.need.round(),
          })
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DuitfulSpace.s4),
      child: Opacity(
        opacity: r.earned ? 1 : 0.6,
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: DuitfulColors.tint(colour, 0.14),
              ),
              child: Center(child: _mark(r.m.icon, 20, colour)),
            ),
            const SizedBox(width: DuitfulSpace.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    milestoneTitle(r.m),
                    style: DuitfulType.body(c, size: 15),
                  ),
                  if (progress != null)
                    Text(progress, style: DuitfulType.label(c, size: 12.5)),
                ],
              ),
            ),
            if (onShare != null)
              IconButton(
                key: Key('milestone-share-${r.m.id}'),
                tooltip: tr('Share'),
                onPressed: onShare,
                icon: GlyphIcon(Glyph.send, size: 20, color: c.ink2),
              ),
          ],
        ),
      ),
    );
  }
}
