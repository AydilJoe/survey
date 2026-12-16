// "Split this month" on Home (#rs-home, rsHomeItemHtml in
// app/split-recurring.js): one line per recurring split whose month is due,
// one tap sends everyone's request. A changing amount asks for this month's
// figure first (or reads it off the bill with a scan).
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart' show fieldBox;
import '../data/state.dart';
import '../dates.dart' show dayMonth;
import '../i18n.dart';
import '../scan/receipt_scan.dart' show scanReceiptForSplit;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import 'split_core.dart';
import 'split_recurring.dart';
import 'split_share_sheet.dart';

class RsHomeCard extends StatefulWidget {
  const RsHomeCard({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    required this.say,
  });
  final DuitfulState state;
  final DateTime now;
  final VoidCallback onChanged;
  final void Function(String text, {SnackBarAction? action}) say;

  /// Whether the card has anything to show (rsHomeItems).
  static bool shows(DuitfulState state, DateTime now) =>
      RsBook(SplitBook(state, now: now)).homeItems().isNotEmpty;

  @override
  State<RsHomeCard> createState() => _RsHomeCardState();
}

class _RsHomeCardState extends State<RsHomeCard> {
  RsBook get _r => RsBook(SplitBook(widget.state, now: widget.now));
  final Map<String, TextEditingController> _amounts = {};
  final Set<String> _missing = {};

  @override
  void dispose() {
    for (final c in _amounts.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _amount(Json rs, String m) =>
      _amounts.putIfAbsent('${rs['id']}', () {
        final last = _r.lastTotal(rs, m);
        return TextEditingController(
          text: last > 0 ? last.toStringAsFixed(2) : '',
        );
      });

  /// rsSendFromCard.
  Future<void> _send(Json rs, String m) async {
    final id = '${rs['id']}';
    var total = 0.0;
    if (rs['variable'] == true) {
      total =
          double.tryParse(
            (_amounts[id]?.text ?? '').trim().replaceAll(',', ''),
          ) ??
          0;
      if (!(total > 0)) {
        setState(() => _missing.add(id));
        return;
      }
    }
    final r = _r;
    final res = r.send(id, m, total: total);
    if (res.error != null) {
      widget.say(
        res.error == 'over'
            ? tr('Their fixed shares are more than the bill.')
            : res.error == 'amount'
            ? tr('Add the total.')
            : tr('Already sent.'),
      );
      return;
    }
    _amounts.remove(id)?.dispose();
    widget.onChanged();
    if (res.rec == null) {
      widget.say(tr("Your share is in this month's bills"));
      return;
    }
    await showSplitShareSheet(
      context,
      state: widget.state,
      now: widget.now,
      target: ShareRequest('${res.rec!['id']}'),
    );
    widget.onChanged();
  }

  void _skip(Json rs, String m) {
    final id = '${rs['id']}';
    if (!_r.skip(id, m)) return;
    widget.onChanged();
    widget.say(
      tr('Skipped {m}', {'m': rsMonthShort(m, widget.now)}),
      action: SnackBarAction(
        label: tr('Undo'),
        onPressed: () {
          _r.unskip(id, m);
          widget.onChanged();
        },
      ),
    );
  }

  /// rsStartBillScan / rsApplyScan: the bill's total into this month's box.
  Future<void> _scan(Json rs, String m) async {
    final p = await scanReceiptForSplit(
      context,
      state: widget.state,
      now: () => widget.now,
      save: widget.onChanged,
    );
    if (p == null || !mounted || !(p.amount > 0)) return;
    setState(() {
      _amount(rs, m).text = p.amount.toStringAsFixed(2);
      _missing.remove('${rs['id']}');
    });
    widget.say(
      tr('Filled {name}: {a}', {'name': rs['name'], 'a': rm(p.amount)}),
    );
  }

  Widget _item(DuitfulColors c, Json rs, String m) {
    final r = _r;
    final id = '${rs['id']}';
    final plan = r.planFor(rs, m);
    final n = (plan['people'] as List).length;
    final variable = rs['variable'] == true;
    final due = dayMonth(DateTime.parse(r.dueDate(rs, m)));
    final line = variable
        ? tr("Add this month's amount, then send {n}", {'n': n})
        : trn(n, 'send {n} request', 'send {n} requests');
    final sub = variable
        ? tr('due {date}', {'date': due})
        : tr('Your share {a} · due {date}', {
            'a': rm(rsShares(plan, (plan['total'] as num).toDouble()).mine),
            'date': due,
          });
    return Padding(
      key: Key('rs-due-$id'),
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${rs['name']} · ${rsMonthShort(m, widget.now)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: ' — $line'),
              ],
            ),
            style: DuitfulType.label(c, size: 14.4),
          ),
          Text(sub, style: DuitfulType.label(c, size: 13, color: c.ink2)),
          if (variable) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(
                    label: tr("This month's amount ({c})", {
                      'c': widget.state.currency,
                    }),
                    child: TextField(
                      key: Key('rs-amount-$id'),
                      controller: _amount(rs, m),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() => _missing.remove(id)),
                      decoration: fieldBox(
                        c,
                        hint: '0.00',
                        error: _missing.contains(id)
                            ? tr('Enter a positive amount')
                            : null,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                DuitfulButton(
                  key: Key('rs-scan-$id'),
                  label: tr('Scan bill'),
                  look: ButtonLook.ghost,
                  onPressed: () => _scan(rs, m),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DuitfulButton(
                key: Key('rs-send-$id'),
                label: trn(n, 'Send {n} request', 'Send {n} requests'),
                onPressed: () => _send(rs, m),
              ),
              DuitfulButton(
                key: Key('rs-skip-$id'),
                label: tr('Skip this month'),
                look: ButtonLook.ghost,
                onPressed: () => _skip(rs, m),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final items = _r.homeItems();
    if (items.isEmpty) return const SizedBox.shrink();
    return LedgerCard(
      key: const Key('rs-home'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              tr('Split this month'),
              style: DuitfulType.title(c).copyWith(fontSize: 17),
            ),
          ),
          for (final x in items) _item(c, x.rs, x.m),
        ],
      ),
    );
  }
}
