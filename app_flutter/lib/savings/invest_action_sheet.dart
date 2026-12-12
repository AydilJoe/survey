// A holding's three small forms: Top up (negative to withdraw), Update value
// and Dividend (the web's inline .invest-panel under the row), each as a
// short sheet with the same labels. Saves through lib/data/investments.dart;
// a box that can't be saved says why beside it (the web only swapped the
// placeholder, or did nothing).
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/investments.dart';
import '../data/state.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../i18n.dart';

enum InvestAction { topUp, revalue, dividend }

/// Resolves with the toast, or null when closed.
Future<String?> showInvestActionSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required String id,
  required InvestAction action,
}) => showDuitfulSheet<String>(
  context,
  (_) => InvestActionSheet(state: state, now: now, id: id, action: action),
);

class InvestActionSheet extends StatefulWidget {
  const InvestActionSheet({
    super.key,
    required this.state,
    required this.now,
    required this.id,
    required this.action,
  });

  final DuitfulState state;
  final DateTime now;
  final String id;
  final InvestAction action;

  @override
  State<InvestActionSheet> createState() => _InvestActionSheetState();
}

class _InvestActionSheetState extends State<InvestActionSheet> {
  Json get _st => widget.state.raw;
  late final Json _h = holdingOf(_st, widget.id) ?? const {};
  bool get _units => _h['kind'] == 'units';

  late final _box = TextEditingController(
    text: widget.action == InvestAction.revalue ? investRevalueStart(_h) : '',
  );
  final _focus = FocusNode();
  late String _date = dayIso(widget.now);
  bool _reinvested = false;
  String? _error;

  @override
  void dispose() {
    _box.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _save() {
    final r = switch (widget.action) {
      InvestAction.topUp => investTopUp(_st, widget.id, _box.text, widget.now),
      InvestAction.revalue => investRevalue(
        _st,
        widget.id,
        _box.text,
        widget.now,
      ),
      InvestAction.dividend => investDividend(
        _st,
        widget.id,
        _box.text,
        _date,
        _reinvested,
        widget.now,
      ),
    };
    switch (r) {
      case InvestActed():
        Navigator.of(context).pop(r.toast);
      case InvestActRefused():
        setState(() => _error = r.error);
        _focus.requestFocus();
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date) ?? widget.now,
      firstDate: DateTime(2000),
      // A dividend that's been paid: today at the latest.
      lastDate: widget.now,
    );
    if (picked != null) setState(() => _date = dayIso(picked));
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final cur = widget.state.currency;
    final name = jsonName(_h);
    final (title, label, hint, button, keyName) = switch (widget.action) {
      InvestAction.topUp => (
        tr('Top up {name}', {'name': name}),
        tr('Top up ({cur}) — negative to withdraw', {'cur': cur}),
        tr('e.g. 200 or −200'),
        tr('Record'),
        'topup',
      ),
      InvestAction.revalue => (
        tr('Update value of {name}', {'name': name}),
        _units ? '${tr('New unit price')} ($cur)' : '${tr('New value')} ($cur)',
        null,
        tr('Update'),
        'revalue',
      ),
      InvestAction.dividend => (
        tr('Dividend from {name}', {'name': name}),
        tr('Dividend ({cur})', {'cur': cur}),
        tr('e.g. 320'),
        'Record',
        'dividend',
      ),
    };
    final decimals = widget.action == InvestAction.revalue && _units ? 4 : 2;
    final minus = widget.action == InvestAction.topUp;
    return SheetFrame(
      key: Key('invest-$keyName-sheet'),
      title: title,
      closeKey: const Key('invest-action-close'),
      children: [
        LabelledField(
          label: label,
          child: TextField(
            key: Key('invest-$keyName-amount'),
            controller: _box,
            focusNode: _focus,
            autofocus: true,
            // A minus needs a signed keyboard: the decimal pad has none.
            keyboardType: TextInputType.numberWithOptions(
              decimal: true,
              signed: minus,
            ),
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(
                  minus
                      ? '^[-−]?\\d{0,9}(\\.\\d{0,2})?'
                      : '^\\d{0,9}(\\.\\d{0,$decimals})?',
                ),
              ),
            ],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            style: DuitfulType.figure(c, size: 20, weight: FontWeight.w500),
            decoration: fieldBox(
              c,
              hint: hint,
              error: _error,
            ).copyWith(errorMaxLines: 3),
          ),
        ),
        if (widget.action == InvestAction.revalue)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              tr('Revaluation only — no money moved in or out.'),
              style: DuitfulType.label(c, size: 12.5),
            ),
          ),
        if (widget.action == InvestAction.dividend) ...[
          LabelledField(
            label: tr('Date'),
            child: PickerField(
              key: const Key('invest-dividend-date'),
              label: tr('Date'),
              text: dayLabel(_date),
              onTap: _pickDate,
            ),
          ),
          SwitchRow(
            key: const Key('invest-dividend-reinvested'),
            label: tr('Reinvested (added back to this holding)'),
            value: _reinvested,
            onChanged: (v) => setState(() => _reinvested = v),
          ),
          const SizedBox(height: 6),
        ],
        DuitfulButton(
          key: Key('invest-$keyName-save'),
          label: button,
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }
}

String jsonName(Json h) => h['name'] is String ? h['name'] as String : '';
