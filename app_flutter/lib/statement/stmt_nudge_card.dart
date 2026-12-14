/// Home's "Your {name} statement should be out" card (#stmt-nudge,
/// renderStatementNudge in app/statement.js): 33 days after the last import
/// of a bank layout, once per statement. Import opens the sheet; Not now
/// skips this statement only.
library;

import 'package:material_ui/material_ui.dart';

import '../data/state.dart';
import '../dates.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/bubbles.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';
import '../i18n.dart';
import 'statement_match.dart';

class StmtNudgeCard extends StatelessWidget {
  const StmtNudgeCard({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    required this.onImport,
  });

  final DuitfulState state;
  final DateTime now;

  /// Saves the vault (which reschedules the reminders).
  final VoidCallback onChanged;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final rec = statementDue(state.raw, dayIso(now));
    if (rec == null) return const SizedBox.shrink();
    final c = DuitfulColors.of(context);
    final end = DateTime.tryParse('${rec['end']}');
    return LedgerCard(
      key: const Key('stmt-nudge'),
      color: c.classic ? null : c.cardSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (!c.classic) ...[
                GlyphBubble(
                  glyph: Glyph.docs,
                  fill: c.card,
                  ink: c.text,
                  size: 36,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    tr('Your {name} statement should be out', {
                      'name': stmtNameOf(rec),
                    }),
                    key: const Key('stmt-nudge-title'),
                    style: DuitfulType.title(c),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            tr(
              'The last one you imported ran to {date}. Import the next to catch every spend.',
              {'date': end == null ? '${rec['end']}' : dayMonthYear(end)},
            ),
            style: DuitfulType.label(c, size: 14),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                DuitfulButton(
                  key: const Key('stmt-nudge-import'),
                  label: tr('Import'),
                  onPressed: onImport,
                ),
                DuitfulButton(
                  key: const Key('stmt-nudge-later'),
                  label: tr('Not now'),
                  look: ButtonLook.ghost,
                  onPressed: () {
                    rec['skipped'] = rec['end'];
                    onChanged();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
