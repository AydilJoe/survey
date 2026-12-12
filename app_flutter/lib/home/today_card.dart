import 'package:material_ui/material_ui.dart';

import '../data/glance.dart';
import '../money.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/bubbles.dart';
import '../widgets/ledger_card.dart';
import '../widgets/sub_page.dart' show LinkButton;
import '../i18n.dart';

/// Today, at a glance (`#today-card`): what was logged today and its total.
class TodayCard extends StatelessWidget {
  const TodayCard({super.key, required this.glance, this.onAllEntries});

  final HomeGlance glance;

  /// The "All entries" link under the list.
  final VoidCallback? onAllEntries;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final entries = glance.todayShown;
    return LedgerCard(
      key: const Key('today-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            title: tr('Today'),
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
              tr('Nothing logged today.'),
              style: DuitfulType.label(c, size: 14.4),
            )
          else ...[
            for (final (i, e) in entries.indexed)
              _TodayRow(
                entry: e,
                last: i == entries.length - 1 && glance.todayMore == 0,
              ),
            if (glance.todayMore > 0)
              Padding(
                padding: const EdgeInsets.only(top: 7.2),
                child: Text(
                  tr('+{n} more today', {'n': glance.todayMore}),
                  style: DuitfulType.label(c),
                ),
              ),
          ],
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
