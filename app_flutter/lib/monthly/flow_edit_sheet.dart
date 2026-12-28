// The edit sheet for an income or a recurring bill (openEditDialog /
// editForm in app/script.js): name, amount, month, pay / due day, "Repeat
// next month", and for a bill its budget pool behind "Change…" / "Add" (left
// alone until opened). A row entered in another currency says what it was
// and keeps its fx block. Save writes through editFlowRow.
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/money_out.dart'
    show moneyOutPools, moneyOutShowsWallets, moneyOutWallets;
import '../data/monthly.dart';
import '../data/state.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../i18n.dart';

/// Resolves true once saved (the vault is already changed).
Future<bool> showFlowEditSheet(
  BuildContext context, {
  required DuitfulState state,
  required FlowKind kind,
  required String id,
}) async {
  final row = flowRow(state.raw, kind, id);
  if (row == null) return false;
  final saved = await showDuitfulSheet<bool>(
    context,
    (_) => FlowEditSheet(state: state, kind: kind, id: id),
  );
  return saved == true;
}

class FlowEditSheet extends StatefulWidget {
  const FlowEditSheet({
    super.key,
    required this.state,
    required this.kind,
    required this.id,
  });

  final DuitfulState state;
  final FlowKind kind;
  final String id;

  @override
  State<FlowEditSheet> createState() => _FlowEditSheetState();
}

class _FlowEditSheetState extends State<FlowEditSheet> {
  Json get _st => widget.state.raw;
  late final Json _row = flowRow(_st, widget.kind, widget.id) ?? {};
  late final FlowEditForm _start = FlowEditForm.of(_row);
  late final _name = TextEditingController(text: _start.name);
  late final _amount = TextEditingController(text: _start.amount);
  late final _day = TextEditingController(text: _start.day);
  final _nameFocus = FocusNode();
  final _amountFocus = FocusNode();
  final _dayFocus = FocusNode();
  late String _month = _start.month;
  late bool _repeat = _start.repeatNext;

  /// Null until "Change…" / "Add" opens the picker.
  String? _pool;
  late final String _landed = '${_row['walletId'] ?? ''}';
  late String _wallet = _landed;
  FlowRefused? _error;

  bool get _bill => widget.kind == FlowKind.bill;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _day.dispose();
    _nameFocus.dispose();
    _amountFocus.dispose();
    _dayFocus.dispose();
    super.dispose();
  }

  void _save() {
    final r = editFlowRow(
      _st,
      widget.kind,
      widget.id,
      FlowEditForm(
        name: _name.text,
        amount: _amount.text,
        month: _month,
        day: _day.text,
        repeatNext: _repeat,
        pool: _pool,
        wallet: _wallet == _landed ? null : _wallet,
      ),
    );
    switch (r) {
      case FlowSaved():
        Navigator.of(context).pop(true);
      case FlowRefused():
        setState(() => _error = r);
        (switch (r.field) {
          'name' => _nameFocus,
          'day' => _dayFocus,
          _ => _amountFocus,
        }).requestFocus();
    }
  }

  String? _errorFor(String field) =>
      _error?.field == field ? _error!.message : null;

  void _clear(String field) {
    if (_error?.field == field) setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final fx = flowFxHint(_row);
    final hasPool = _row['budgetPoolId'] != null;
    return SheetFrame(
      key: const Key('flow-edit-sheet'),
      title: widget.kind.editTitle,
      closeKey: const Key('flow-edit-close'),
      children: [
        LabelledField(
          label: tr('Name'),
          child: TextField(
            key: const Key('flow-edit-name'),
            controller: _name,
            focusNode: _nameFocus,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _amountFocus.requestFocus(),
            onChanged: (_) => _clear('name'),
            style: DuitfulType.body(c, size: 15.2),
            decoration: fieldBox(c, error: _errorFor('name')),
          ),
        ),
        AmountField(
          fieldKey: const Key('flow-edit-amount'),
          controller: _amount,
          focusNode: _amountFocus,
          currency: widget.state.currency,
          error: _errorFor('amount'),
          autofocus: false,
          onChanged: () => _clear('amount'),
        ),
        if (fx != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              fx,
              key: const Key('flow-edit-fx'),
              style: DuitfulType.label(c),
            ),
          ),
        const SizedBox(height: DuitfulSpace.s8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: LabelledField(
                label: tr('Month'),
                child: PickerField(
                  key: const Key('flow-edit-month'),
                  label: tr('Month'),
                  text: monthLabel(_month),
                  onTap: () async {
                    final m = await showMonthPicker(context, _month);
                    if (m != null) setState(() => _month = m);
                  },
                ),
              ),
            ),
            const SizedBox(width: DuitfulSpace.s8),
            Expanded(
              child: LabelledField(
                label: _bill ? tr('Due day (1–31)') : tr('Pay day (1–31)'),
                child: DayField(
                  key: const Key('flow-edit-day'),
                  controller: _day,
                  focusNode: _dayFocus,
                  hint: '',
                  error: _errorFor('day'),
                  onChanged: () => _clear('day'),
                ),
              ),
            ),
          ],
        ),
        SwitchRow(
          key: const Key('flow-edit-repeat'),
          label: tr('Repeat next month'),
          value: _repeat,
          activeColor: _bill ? null : c.gain,
          onChanged: (v) => setState(() => _repeat = v),
        ),
        if (!_bill && moneyOutShowsWallets(_st))
          LabelledField(
            label: tr('Landed in'),
            child: ChoiceField(
              key: const Key('flow-edit-wallet'),
              value: _wallet,
              options: moneyOutWallets(_st, _landed),
              onChanged: (v) => setState(() => _wallet = v),
            ),
          ),
        if (_bill && _pool == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Budget pool: ${flowPoolLine(_st, _row)}',
                    style: DuitfulType.label(c),
                  ),
                ),
                TextButton(
                  key: const Key('flow-edit-pool-open'),
                  onPressed: () =>
                      setState(() => _pool = '${_row['budgetPoolId'] ?? ''}'),
                  child: Text(hasPool ? tr('Change…') : tr('Add')),
                ),
              ],
            ),
          ),
        if (_bill && _pool != null)
          LabelledField(
            label: tr('Budget pool'),
            child: ChoiceField(
              key: const Key('flow-edit-pool'),
              value: _pool!,
              options: moneyOutPools(_st),
              onChanged: (v) => setState(() => _pool = v),
            ),
          ),
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('flow-edit-save'),
          label: tr('Save'),
          look: _bill ? ButtonLook.primary : ButtonLook.gain,
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }
}
