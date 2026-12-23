/// "Mark bill paid": from a bill's reminder, its Upcoming row or its ⋯ on
/// Monthly. The amount is filled in, so a bill that came as planned is one
/// tap; a different figure becomes this month's.
library;

import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/js.dart' show jsNumber;
import '../data/money_out.dart' show kMaxAmount;
import '../data/monthly.dart';
import '../data/state.dart';
import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';

/// Resolves with what changed (the vault already has it), or null.
Future<BillMarked?> showBillPaidSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required String id,
}) async {
  if (flowRow(state.raw, FlowKind.bill, id) == null) return null;
  return showDuitfulSheet<BillMarked>(
    context,
    (_) => BillPaidSheet(state: state, now: now, id: id),
  );
}

class BillPaidSheet extends StatefulWidget {
  const BillPaidSheet({
    super.key,
    required this.state,
    required this.now,
    required this.id,
  });

  final DuitfulState state;
  final DateTime now;
  final String id;

  @override
  State<BillPaidSheet> createState() => _BillPaidSheetState();
}

class _BillPaidSheetState extends State<BillPaidSheet> {
  late final Json _row =
      flowRow(widget.state.raw, FlowKind.bill, widget.id) ?? {};
  late final _amount = TextEditingController(
    text: numOf(_row['amount']).toStringAsFixed(2),
  );
  final _focus = FocusNode();
  late String _date = dayIso(widget.now);
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save() {
    final done = markBillPaid(
      widget.state.raw,
      widget.id,
      jsNumber(_amount.text.trim()),
      _date,
    );
    if (done == null) {
      final typed = jsNumber(_amount.text.trim());
      setState(
        () => _error = typed.isFinite && typed > kMaxAmount
            ? tr('That’s too large. Up to 100,000,000.')
            : tr('Enter an amount above 0.'),
      );
      _focus.requestFocus();
      return;
    }
    Navigator.of(context).pop(done);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date) ?? widget.now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked != null && mounted) setState(() => _date = dayIso(picked));
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      key: const Key('bill-paid-sheet'),
      title: tr('Mark bill paid'),
      closeKey: const Key('bill-paid-close'),
      children: [
        Text(
          '${_row['name'] ?? ''}',
          key: const Key('bill-paid-name'),
          style: DuitfulType.body(
            c,
            size: 16,
          ).copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: DuitfulSpace.s8),
        // The figure is already there: the keyboard waits for a tap.
        AmountField(
          fieldKey: const Key('bill-paid-amount'),
          controller: _amount,
          focusNode: _focus,
          currency: widget.state.currency,
          error: _error,
          autofocus: false,
          onSubmitted: _save,
          onChanged: () {
            if (_error != null) setState(() => _error = null);
          },
        ),
        const SizedBox(height: DuitfulSpace.s8),
        LabelledField(
          label: tr('Date paid'),
          child: PickerField(
            key: const Key('bill-paid-date'),
            label: tr('Date paid'),
            text: dayLabel(_date),
            onTap: _pickDate,
          ),
        ),
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('bill-paid-save'),
          label: tr('Mark paid'),
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }
}
