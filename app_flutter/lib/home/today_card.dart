import 'package:material_ui/material_ui.dart';

import '../data/glance.dart';
import '../data/streak.dart' show StreakInfo;
import 'streak_sheet.dart' show StreakPill;
import '../kira/kira.dart' show Kira;
import '../money.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/bubbles.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import '../widgets/motion.dart';
import '../widgets/sub_page.dart' show LinkButton;
import '../i18n.dart';

/// Today, at a glance (`#today-card`): what was logged today and its total.
class TodayCard extends StatelessWidget {
  const TodayCard({
    super.key,
    required this.glance,
    this.onAllEntries,
    this.streak,
    this.onStreak,
    this.onNoSpend,
    this.kira = true,
  });

  /// Kira beside the empty line (happy; sleepy on a no-spend check-in).
  final bool kira;

  final HomeGlance glance;

  /// The check-in streak; its chip shows only while streaks are on.
  final StreakInfo? streak;

  /// The chip opens the streak sheet.
  final VoidCallback? onStreak;

  /// "No spend today".
  final VoidCallback? onNoSpend;

  /// The "All entries" link under the list.
  final VoidCallback? onAllEntries;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final entries = glance.todayShown;
    final st = streak;
    final on = st != null && st.enabled;
    // A no-spend check-in with nothing logged replaces "Nothing logged".
    final noSpendDone =
        on && st.todayKind == 'no-spend' && !st.hasDailyEntryToday;
    final askNoSpend =
        on && onNoSpend != null && !st.checkedInToday && !st.hasDailyEntryToday;
    return LedgerCard(
      key: const Key('today-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            title: tr('Today'),
            after: on && onStreak != null
                ? StreakPill(info: streak!, onTap: onStreak!)
                : null,
            trailing: entries.isEmpty
                ? null
                : RollingMoney(
                    sen: glance.todaySen,
                    wait: true,
                    style: DuitfulType.figure(
                      c,
                      weight: FontWeight.w600,
                      size: 16,
                    ),
                  ),
          ),
          if (entries.isEmpty)
            Row(
              children: [
                if (kira) ...[
                  Kira(
                    key: Key(noSpendDone ? 'today-kira-sleepy' : 'today-kira'),
                    mood: noSpendDone ? 'sleepy' : 'happy',
                    width: 26,
                    moment: true,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    noSpendDone
                        ? tr('No spend day logged.')
                        : tr('Nothing logged today.'),
                    key: Key(
                      noSpendDone ? 'today-nospend-done' : 'today-empty',
                    ),
                    style: DuitfulType.label(c, size: 14.4),
                  ),
                ),
              ],
            ),
          // Always here, so the day's first entry lands like the rest. A new
          // day starts afresh.
          LandingRows(
            key: const Key('today-rows'),
            scope: glance.today,
            wait: true,
            rows: [
              for (final (i, e) in entries.indexed)
                (
                  e.id,
                  _TodayRow(
                    entry: e,
                    last: i == entries.length - 1 && glance.todayMore == 0,
                  ),
                ),
            ],
          ),
          if (glance.todayMore > 0)
            Padding(
              padding: const EdgeInsets.only(top: DuitfulSpace.s8),
              child: Text(
                tr('+{n} more today', {'n': glance.todayMore}),
                style: DuitfulType.label(c),
              ),
            ),
          if (askNoSpend)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: DuitfulButton(
                  key: const Key('btn-no-spend-today'),
                  label: tr('No spend today'),
                  look: ButtonLook.ghost,
                  icon: Icon(Icons.check_rounded, size: 18, color: c.text),
                  onPressed: onNoSpend,
                ),
              ),
            ),
          if (onAllEntries != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: LinkButton(
                  key: const Key('today-all-entries'),
                  label: tr('All entries'),
                  onTap: onAllEntries!,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TodayRow extends StatelessWidget {
  const _TodayRow({required this.entry, required this.last});

  final TodayRow entry;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    if (!c.classic) return _soft(c);
    return _classic(c);
  }

  /// Soft: a letter bubble for the category, the name over it, the amount.
  Widget _soft(DuitfulColors c) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          LetterBubble(name: entry.meta.isEmpty ? entry.label : entry.meta),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(text: entry.label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DuitfulType.body(
                    c,
                    size: 15.5,
                  ).copyWith(fontWeight: FontWeight.w500, height: 1.3),
                ),
                if (entry.meta.isNotEmpty)
                  Text(entry.meta, style: DuitfulType.label(c, size: 12.5)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            formatRm(toSen(entry.amount)),
            style: DuitfulType.figure(
              c,
              weight: FontWeight.w600,
              color: entry.kind == 'saving' ? c.gain : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _classic(DuitfulColors c) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: DuitfulSpace.s8),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(
                bottom: BorderSide(color: c.line, width: hairline),
              ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                style: DuitfulType.body(c, size: 15.2),
                children: [
                  TextSpan(text: entry.label),
                  if (entry.meta.isNotEmpty)
                    TextSpan(
                      text: '  ${entry.meta}',
                      style: DuitfulType.label(c, size: 12.8),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            formatRm(toSen(entry.amount)),
            style: DuitfulType.figure(
              c,
              weight: FontWeight.w600,
              // A deposit into savings is money kept, not spent.
              color: entry.kind == 'saving' ? c.gain : null,
            ),
          ),
        ],
      ),
    );
  }
}
