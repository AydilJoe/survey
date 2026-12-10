import 'package:material_ui/material_ui.dart';

import '../data/glance.dart';
import '../money.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/ledger_card.dart';

/// Today, at a glance (`#today-card`): what was logged today and its total.
class TodayCard extends StatelessWidget {
  const TodayCard({super.key, required this.glance});

  final HomeGlance glance;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final entries = glance.todayEntries;
    return LedgerCard(
      key: const Key('today-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            title: 'Today',
            trailing: entries.isEmpty
                ? null
                : Text(
                    formatRm(glance.todaySen),
                    style: DuitfulType.figure(
                      c,
                      weight: FontWeight.w600,
                      size: 16,
                    ),
                  ),
          ),
          if (entries.isEmpty)
            Text(
              'Nothing logged today.',
              style: DuitfulType.label(c, size: 14.4),
            )
          else
            for (final (i, e) in entries.indexed)
              _TodayRow(entry: e, last: i == entries.length - 1),
        ],
      ),
    );
  }
}

class _TodayRow extends StatelessWidget {
  const _TodayRow({required this.entry, required this.last});

  final TodayEntry entry;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8.8),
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
                  TextSpan(text: entry.note),
                  TextSpan(
                    text: '  ${entry.category}',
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
            formatRm(entry.sen),
            style: DuitfulType.figure(c, weight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
