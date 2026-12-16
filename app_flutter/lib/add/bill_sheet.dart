// The Recurring expenses add form (#form-expense in app/index.html) as a
// sheet: item, amount, due day, budget pool, "Repeat next month" (ticked),
// and under "More details" the month and wallet. Save writes through addBill
// (lib/data/monthly.dart).
import 'package:material_ui/material_ui.dart';

import '../data/js.dart' show jsNumber;
import '../data/money_out.dart'
    show
        MoneyOutType,
        moneyOutDefaultWallet,
        moneyOutPools,
        moneyOutShowsPools,
        moneyOutShowsWallets,
        moneyOutSuggestPool,
        moneyOutWallets;
import '../data/monthly.dart';
import '../data/pools.dart' show poolPreview;
import '../data/state.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'sheet_parts.dart';
import '../i18n.dart';

/// Resolves with the saved bill (the vault is already changed), or null.
Future<FlowSaved?> showBillSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  String? month,
}) => showDuitfulSheet<FlowSaved>(
  context,
  (_) => BillSheet(state: state, now: now, month: month),
);

class BillSheet extends StatefulWidget {
  const BillSheet({
    super.key,
    required this.state,
    required this.now,
    this.month,
  });

  final DuitfulState state;
  final DateTime now;

  /// The month on screen; this month when not given.
  final String? month;

  @override
  State<BillSheet> createState() => _BillSheetState();
}

class _BillSheetState extends State<BillSheet> {
  Json get _st => widget.state.raw;
  late final String _screenMonth = widget.month ?? monthIso(widget.now);
  late String _month = _screenMonth;
  late String _wallet = moneyOutDefaultWallet(_st);
  late String _pool = moneyOutSuggestPool(_st, '');
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _day = TextEditingController();
  final _nameFocus = FocusNode();
  final _amountFocus = FocusNode();
  final _dayFocus = FocusNode();
  bool _repeat = true;
  bool _more = false;
  FlowRefused? _error;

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
    final r = addBill(
      _st,
      BillForm(
        name: _name.text,
        amount: _amount.text,
        month: _month,
        day: _day.text,
        repeatNext: _repeat,
        pool: moneyOutShowsPools(_st, MoneyOutType.expense) ? _pool : '',
        wallet: moneyOutShowsWallets(_st) ? _wallet : '',
      ),
      id: uid(),
      today: dayIso(widget.now),
      selectedMonth: _screenMonth,
    );
    switch (r) {
      case FlowSaved():
        Navigator.of(context).pop(r);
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
    return SheetFrame(
      key: const Key('bill-sheet'),
      title: tr('Add a recurring expense'),
      closeKey: const Key('bill-close'),
      children: [
        LabelledField(
          label: tr('Item'),
          child: TextField(
            key: const Key('bill-name'),
            controller: _name,
            focusNode: _nameFocus,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _amountFocus.requestFocus(),
            onChanged: (_) => _clear('name'),
            style: DuitfulType.body(c, size: 15.2),
            decoration: fieldBox(
              c,
              hint: tr('e.g. Rent'),
              error: _errorFor('name'),
            ),
          ),
        ),
        AmountField(
          fieldKey: const Key('bill-amount'),
          controller: _amount,
          focusNode: _amountFocus,
          currency: widget.state.currency,
          error: _errorFor('amount'),
          autofocus: false,
          onSubmitted: () => _dayFocus.requestFocus(),
          onChanged: () => _clear('amount'),
        ),
        const SizedBox(height: DuitfulSpace.s8),
        LabelledField(
          label: tr('Due day (1–31)'),
          child: DayField(
            key: const Key('bill-day'),
            controller: _day,
            focusNode: _dayFocus,
            hint: tr('Optional. A reminder on the day.'),
            error: _errorFor('day'),
            onChanged: () => _clear('day'),
          ),
        ),
        if (moneyOutShowsPools(_st, MoneyOutType.expense))
          LabelledField(
            label: tr('Budget pool'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ChoiceField(
                  key: const Key('bill-pool'),
                  value: _pool,
                  options: moneyOutPools(_st),
                  onChanged: (v) => setState(() => _pool = v),
                ),
                ListenableBuilder(
                  listenable: _amount,
                  builder: (context, _) => PoolLine(
                    key: const Key('bill-pool-line'),
                    preview: poolPreview(
                      _st,
                      _pool,
                      jsNumber(_amount.text.trim()),
                      _month,
                    ),
                  ),
                ),
              ],
            ),
          ),
        SwitchRow(
          key: const Key('bill-repeat'),
          label: tr('Repeat next month'),
          value: _repeat,
          onChanged: (v) => setState(() => _repeat = v),
        ),
        MoreToggle(
          key: const Key('bill-more'),
          open: _more,
          label: tr('More details'),
          onTap: () => setState(() => _more = !_more),
        ),
        if (_more) ...[
          LabelledField(
            label: tr('Month'),
            child: PickerField(
              key: const Key('bill-month'),
              label: tr('Month'),
              text: monthLabel(_month),
              onTap: () async {
                final m = await showMonthPicker(context, _month);
                if (m != null) setState(() => _month = m);
              },
            ),
          ),
          if (moneyOutShowsWallets(_st))
            LabelledField(
              label: tr('Wallet'),
              child: ChoiceField(
                key: const Key('bill-wallet'),
                value: _wallet,
                options: moneyOutWallets(_st, _wallet),
                onChanged: (v) => setState(() => _wallet = v),
              ),
            ),
        ],
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('bill-save'),
          label: flowAddLabel(FlowKind.bill, _month, widget.now),
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }
}
