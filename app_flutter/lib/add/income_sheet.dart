// The Income sheet (#income-dialog in app/index.html): amount, source, and
// under "More details" the month, pay day, wallet and "Repeat next month".
// Save writes through addIncome (lib/data/income_entry.dart).
import 'package:material_ui/material_ui.dart';

import '../data/income_entry.dart';
import '../data/money_out.dart'
    show moneyOutDefaultWallet, moneyOutShowsWallets, moneyOutWallets;
import '../data/state.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'sheet_parts.dart';
import '../i18n.dart';

/// Resolves with the saved income (the vault is already changed), or null.
Future<IncomeSaved?> showIncomeSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  String? month,
  bool repeatNext = false,
  String source = '',
}) => showDuitfulSheet<IncomeSaved>(
  context,
  (_) => IncomeSheet(
    state: state,
    now: now,
    month: month,
    repeatNext: repeatNext,
    source: source,
  ),
);

class IncomeSheet extends StatefulWidget {
  const IncomeSheet({
    super.key,
    required this.state,
    required this.now,
    this.month,
    this.repeatNext = false,
    this.source = '',
  });

  final DuitfulState state;
  final DateTime now;

  /// The month on screen (selectedMonth); this month when not given.
  final String? month;

  /// "Repeat next month" ticked to start with: the Monthly tab's form starts
  /// ticked, the radial's Income sheet doesn't.
  final bool repeatNext;

  /// Filled in to start with (money in read from a foreign alert).
  final String source;

  @override
  State<IncomeSheet> createState() => _IncomeSheetState();
}

class _IncomeSheetState extends State<IncomeSheet> {
  Json get _st => widget.state.raw;
  late final String _screenMonth = widget.month ?? monthIso(widget.now);
  late String _month = _screenMonth;
  late String _wallet = moneyOutDefaultWallet(_st);
  final _amount = TextEditingController();
  late final _source = TextEditingController(text: widget.source);
  final _day = TextEditingController();
  final _amountFocus = FocusNode();
  final _sourceFocus = FocusNode();
  final _dayFocus = FocusNode();
  late bool _repeat = widget.repeatNext;
  bool _more = false;
  IncomeRefused? _error;

  @override
  void dispose() {
    _amount.dispose();
    _source.dispose();
    _day.dispose();
    _amountFocus.dispose();
    _sourceFocus.dispose();
    _dayFocus.dispose();
    super.dispose();
  }

  void _save() {
    final r = addIncome(
      _st,
      IncomeForm(
        amount: _amount.text,
        source: _source.text,
        month: _month,
        day: _day.text,
        repeatNext: _repeat,
        wallet: moneyOutShowsWallets(_st) ? _wallet : '',
      ),
      id: uid(),
      today: dayIso(widget.now),
      selectedMonth: _screenMonth,
    );
    switch (r) {
      case IncomeSaved():
        Navigator.of(context).pop(r);
      case IncomeRefused():
        setState(() {
          _error = r;
          if (r.field == 'day') _more = true;
        });
        (switch (r.field) {
          'source' => _sourceFocus,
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
      key: const Key('income-sheet'),
      title: tr('Add income'),
      titleColor: c.gain,
      closeKey: const Key('income-close'),
      children: [
        AmountField(
          fieldKey: const Key('income-amount'),
          controller: _amount,
          focusNode: _amountFocus,
          currency: widget.state.currency,
          error: _errorFor('amount'),
          onSubmitted: () => _sourceFocus.requestFocus(),
          onChanged: () => _clear('amount'),
        ),
        const SizedBox(height: DuitfulSpace.s8),
        LabelledField(
          label: tr('Source'),
          child: TextField(
            key: const Key('income-source'),
            controller: _source,
            focusNode: _sourceFocus,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            onChanged: (_) => _clear('source'),
            style: DuitfulType.body(c, size: 15.2),
            decoration: fieldBox(
              c,
              hint: tr('e.g. Salary'),
              error: _errorFor('source'),
            ),
          ),
        ),
        MoreToggle(
          key: const Key('income-more'),
          open: _more,
          label: tr('More details'),
          onTap: () => setState(() => _more = !_more),
        ),
        if (_more) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: LabelledField(
                  label: tr('Month'),
                  child: PickerField(
                    key: const Key('income-month'),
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
                  label: tr('Pay day'),
                  child: TextField(
                    key: const Key('income-day'),
                    controller: _day,
                    focusNode: _dayFocus,
                    keyboardType: TextInputType.number,
                    maxLength: 2,
                    buildCounter: (
                      _, {
                      required currentLength,
                      required isFocused,
                      maxLength,
                    }) => null,
                    onChanged: (_) => _clear('day'),
                    style: DuitfulType.body(c, size: 15.2),
                    decoration: fieldBox(
                      c,
                      hint: 'e.g. 25',
                      error: _errorFor('day'),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (moneyOutShowsWallets(_st))
            LabelledField(
              label: tr('Wallet'),
              child: ChoiceField(
                key: const Key('income-wallet'),
                value: _wallet,
                options: moneyOutWallets(_st, _wallet),
                onChanged: (v) => setState(() => _wallet = v),
              ),
            ),
          SwitchRow(
            key: const Key('income-repeat'),
            label: tr('Repeat next month'),
            value: _repeat,
            activeColor: c.gain,
            onChanged: (v) => setState(() => _repeat = v),
          ),
        ],
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('income-save'),
          label: tr('Save income'),
          look: ButtonLook.gain,
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }
}
