// "Pay this month's minimums" as a sheet: one date for every payment, a row
// per debt (tick, what's still due, the amount), the total, and Confirm.
// Figures and booking from lib/data/bulk_pay.dart.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../haptics.dart';

import '../add/sheet_parts.dart';
import '../data/bulk_pay.dart';
import '../data/state.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../i18n.dart';

/// Resolves with what was booked (the vault is already changed), or null.
Future<BulkPaid?> showBulkPaySheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
}) => showDuitfulSheet<BulkPaid>(
  context,
  (_) => BulkPaySheet(state: state, now: now),
);

class BulkPaySheet extends StatefulWidget {
  const BulkPaySheet({super.key, required this.state, required this.now});
  final DuitfulState state;
  final DateTime now;

  @override
  State<BulkPaySheet> createState() => _BulkPaySheetState();
}

class _BulkPaySheetState extends State<BulkPaySheet> {
  late final List<BulkRow> _rows = bulkPayRows(widget.state.raw, widget.now);
  late final Map<String, TextEditingController> _amounts = {
    for (final r in _rows) r.id: TextEditingController(text: r.amount),
  };
  late final Set<String> _ticked = {
    for (final r in _rows)
      if (r.checked) r.id,
  };
  late String _date = dayIso(widget.now);

  @override
  void dispose() {
    for (final c in _amounts.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, String> get _picks => {
    for (final r in _rows)
      if (_ticked.contains(r.id)) r.id: _amounts[r.id]!.text,
  };

  bool get _anything => _rows.any(
    (r) =>
        r.enabled &&
        _ticked.contains(r.id) &&
        bulkApplied(r, _amounts[r.id]!.text) > 0,
  );

  Future<void> _pickDate() async {
    final cur = DateTime.tryParse(_date) ?? widget.now;
    final picked = await showDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked != null) setState(() => _date = dayIso(picked));
  }

  void _confirm() {
    final r = bulkPay(widget.state, widget.now, _picks, _date, uid);
    Haptics.light();
    Navigator.of(context).pop(r);
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      key: const Key('bulk-pay-sheet'),
      title: tr('Pay monthly minimums'),
      closeKey: const Key('bulk-pay-close'),
      children: [
        LabelledField(
          label: tr('Date for all payments'),
          child: PickerField(
            key: const Key('bulk-pay-date'),
            label: tr('Date for all payments'),
            text: dayLabel(_date),
            onTap: _pickDate,
          ),
        ),
        for (final r in _rows) _row(c, r),
        const SizedBox(height: 8),
        Text(
          bulkTotal(_rows, _picks),
          key: const Key('bulk-pay-total'),
          style: DuitfulType.body(
            c,
            size: 15,
          ).copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('bulk-pay-confirm'),
          label: tr('Confirm payments'),
          big: true,
          onPressed: _anything ? _confirm : null,
        ),
      ],
    );
  }

  Widget _row(DuitfulColors c, BulkRow r) {
    final on = _ticked.contains(r.id);
    final label = r.plain
        ? bulkBalanceAfter(r.balance, bulkApplied(r, _amounts[r.id]!.text))
        : r.label;
    return Padding(
      key: Key('bulk-row-${r.id}'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Checkbox(
            key: Key('bulk-tick-${r.id}'),
            value: on,
            onChanged: r.enabled
                ? (v) => setState(() {
                    if (v == true) {
                      _ticked.add(r.id);
                    } else {
                      _ticked.remove(r.id);
                    }
                  })
                : null,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.name,
                  overflow: TextOverflow.ellipsis,
                  style: DuitfulType.body(
                    c,
                    size: 15,
                  ).copyWith(color: r.enabled ? c.text : c.muted),
                ),
                Text(
                  label,
                  key: Key('bulk-label-${r.id}'),
                  style: DuitfulType.label(c, size: 12.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 104,
            child: Semantics(
              label: tr('Payment for {name}', {'name': r.name}),
              textField: true,
              child: TextField(
                key: Key('bulk-amount-${r.id}'),
                controller: _amounts[r.id],
                enabled: r.enabled,
                textAlign: TextAlign.end,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                onChanged: (v) => setState(() {
                  // Typing an amount on an unticked row means paying it.
                  if (r.enabled && v.isNotEmpty) _ticked.add(r.id);
                }),
                style: DuitfulType.figure(c, size: 14.5),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '0.00',
                  border: OutlineInputBorder(borderRadius: DuitfulRadii.mdAll),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
