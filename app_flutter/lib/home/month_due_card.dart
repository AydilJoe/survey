import 'package:material_ui/material_ui.dart';

import '../data/glance.dart' show longMonth;
import '../data/month_due.dart';
import '../i18n.dart';
import '../kira/kira.dart' show Kira;
import '../money.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';

/// What opens Home when there is debt: what's left to pay this month, with
/// the whole total one tap away (month_due.dart). The total stays closed
/// until asked for, and closes again with the app.
class MonthDueCard extends StatefulWidget {
  const MonthDueCard({
    super.key,
    required this.due,
    required this.debtMeta,
    required this.onAdd,
    this.kira = true,
    this.water,
  });

  final MonthDue due;

  /// The debt line the balance card used to carry ("3 debts · …").
  final String debtMeta;
  final VoidCallback onAdd;

  /// False while another Kira is on Home.
  final bool kira;

  /// Kira in the water (debt_water_card.dart), across the top of the card
  /// in place of the small Kira.
  final Widget? water;

  @override
  State<MonthDueCard> createState() => _MonthDueCardState();
}

class _MonthDueCardState extends State<MonthDueCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final m = widget.due;
    final month = longMonth(m.month.month);
    final hasTotal = m.debtCount > 0 || m.friendsSen > 0;
    return LedgerCard(
      key: const Key('month-due-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?widget.water,
          Row(
            children: [
              Expanded(
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.allPaid
                            ? tr('{month} is done', {'month': month})
                            : tr('Left to pay in {month}', {'month': month}),
                        key: const Key('month-due-title'),
                        style: DuitfulType.label(
                          c,
                          size: 13,
                          weight: FontWeight.w500,
                          color: c.ink2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatRm(m.leftSen),
                          key: const Key('month-due-left'),
                          style: DuitfulType.figure(
                            c,
                            size: 30,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.kira && widget.water == null) ...[
                const SizedBox(width: 12),
                Kira(
                  key: const Key('month-due-kira'),
                  mood: m.allPaid ? 'proud' : 'happy',
                  width: 48,
                  idle: true,
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: DuitfulRadii.pillAll,
              child: LinearProgressIndicator(
                value: m.share.clamp(0.0, 1.0),
                minHeight: 8,
                color: c.gain,
                backgroundColor: DuitfulColors.tint(c.line, 0.8),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            monthDueLine(m),
            key: const Key('month-due-line'),
            style: DuitfulType.label(c, size: 12.8),
          ),
          if (_open && hasTotal) ...[
            const SizedBox(height: 10),
            Divider(height: 1, thickness: hairline, color: c.line),
            const SizedBox(height: 10),
            if (m.debtCount > 0) ...[
              _line(c, tr('Total debt'), formatRm(m.debtSen)),
              if (widget.debtMeta.isNotEmpty)
                Text(
                  widget.debtMeta,
                  style: DuitfulType.label(c, size: 12.5),
                ),
            ],
            if (m.friendsSen > 0)
              _line(c, tr('You owe friends'), formatRm(m.friendsSen)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (hasTotal)
                DuitfulButton(
                  key: const Key('month-due-total'),
                  label: _open ? tr('Hide the total') : tr('See the total'),
                  look: ButtonLook.ghost,
                  onPressed: () => setState(() => _open = !_open),
                ),
              DuitfulButton(
                key: const Key('month-due-add'),
                label: tr('Add a debt'),
                look: ButtonLook.ghost,
                onPressed: widget.onAdd,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(DuitfulColors c, String label, String figure) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Text(
            label,
            style: DuitfulType.body(
              c,
              size: 14.5,
            ).copyWith(fontWeight: FontWeight.w500),
          ),
        ),
        Text(
          figure,
          style: DuitfulType.figure(c, size: 16.5, weight: FontWeight.w600),
        ),
      ],
    ),
  );
}
