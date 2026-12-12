// Add or edit an investment holding: the Investments card's Add form
// (#form-investment: Balance / Units, Name, Account type, the figures, More
// → Cost basis) and the edit dialog's holding fields as one sheet, with the
// same labels. Saves through lib/data/investments.dart.
import '../pro/paywall_sheet.dart' show GateNote;
import '../pro/pro.dart' show PaywallFeature;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/investments.dart';
import '../data/money_out.dart' show Choice;
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../i18n.dart';

/// Resolves with the toast after an add ('' after an edit), or null.
Future<String?> showHoldingSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  String? editId,
}) => showDuitfulSheet<String>(
  context,
  (_) => HoldingSheet(state: state, now: now, editId: editId),
);

class HoldingSheet extends StatefulWidget {
  const HoldingSheet({
    super.key,
    required this.state,
    required this.now,
    this.editId,
  });

  final DuitfulState state;
  final DateTime now;

  /// The holding being edited; null adds one.
  final String? editId;

  @override
  State<HoldingSheet> createState() => _HoldingSheetState();
}

class _HoldingSheetState extends State<HoldingSheet> {
  Json get _st => widget.state.raw;
  bool get _editing => widget.editId != null;
  late final Json? _h = _editing ? holdingOf(_st, widget.editId!) : null;
  late final InvestEditDraft? _edit = _h == null
      ? null
      : InvestEditDraft.of(_h);

  late bool _units = _edit?.units ?? false;
  late String _account = _edit?.account ?? 'ASB';
  late bool _zakatable = _edit?.zakatable ?? true;
  late bool _more = false;

  late final _c = {
    'name': TextEditingController(text: _edit?.name ?? ''),
    'balance': TextEditingController(text: _edit?.balance ?? ''),
    'units': TextEditingController(text: _edit?.unitCount ?? ''),
    'unitPrice': TextEditingController(text: _edit?.unitPrice ?? ''),
    'costBasis': TextEditingController(text: _edit?.costBasis ?? ''),
  };
  late final _focus = {for (final k in _c.keys) k: FocusNode()};
  Map<String, String> _errors = const {};

  bool get _pro => isPro(_st, widget.now.millisecondsSinceEpoch);

  /// At the free limit the sheet says so before any typing.
  late String? _gate = _editing ? null : investGate(_st, pro: _pro);

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  String _t(String k) => _c[k]!.text;

  void _save() {
    if (_editing) {
      final d = _edit!
        ..name = _t('name')
        ..account = _account
        ..balance = _t('balance')
        ..unitCount = _t('units')
        ..unitPrice = _t('unitPrice')
        ..costBasis = _t('costBasis')
        ..zakatable = _zakatable;
      final errors = editInvestment(_st, widget.editId!, d, widget.now);
      if (errors.isEmpty) {
        Navigator.of(context).pop('');
      } else {
        _refuse(errors);
      }
      return;
    }
    final r = addInvestment(
      _st,
      InvestDraft(
        kind: _units ? 'units' : 'balance',
        name: _t('name'),
        account: _account,
        balance: _t('balance'),
        units: _t('units'),
        unitPrice: _t('unitPrice'),
        costBasis: _t('costBasis'),
      ),
      uid,
      pro: _pro,
      now: widget.now,
    );
    switch (r) {
      case InvestSaved():
        Navigator.of(context).pop(r.toast);
      case InvestGated():
        setState(() {
          _gate = r.reason;
          _errors = const {};
        });
      case InvestRefused():
        _refuse(r.errors);
    }
  }

  void _refuse(Map<String, String> errors) {
    setState(() {
      _errors = errors;
      if (errors.containsKey('costBasis')) _more = true;
    });
    final first = _c.keys.where(errors.containsKey).firstOrNull;
    if (first != null) _focus[first]!.requestFocus();
  }

  void _clear(String k) {
    if (_errors.containsKey(k)) {
      setState(() => _errors = {..._errors}..remove(k));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final cur = widget.state.currency;
    return SheetFrame(
      key: const Key('holding-sheet'),
      title: _editing ? tr('Edit holding') : tr('Add a holding'),
      closeKey: const Key('holding-close'),
      children: [
        if (_gate != null)
          GateNote(
            text: _gate!,

            textKey: const Key('holding-gate'),

            feature: PaywallFeature.investments,
          ),
        if (!_editing) ...[_kindPills(c), const SizedBox(height: 10)],
        _text(
          'name',
          'Name',
          hint: tr('e.g. ASB or EPF'),
          autofocus: !_editing,
          money: false,
        ),
        LabelledField(
          label: tr('Account type'),
          child: ChoiceField(
            key: const Key('holding-account'),
            value: _account,
            options: [for (final a in kInvestmentAccounts) Choice(a, tr(a))],
            onChanged: (v) => setState(() => _account = v),
          ),
        ),
        if (!_units)
          _text(
            'balance',
            tr('Current value ({cur})', {'cur': cur}),
            hint: _editing ? null : 'e.g. 12000',
          )
        else ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _text('units', 'Units', decimals: 4)),
              const SizedBox(width: 10),
              Expanded(
                child: _text(
                  'unitPrice',
                  tr('Unit price ({cur})', {'cur': cur}),
                  decimals: 4,
                  help: _editing ? null : tr('From the fund\'s latest price.'),
                ),
              ),
            ],
          ),
          if (_editing)
            _text('costBasis', tr('Cost basis ({cur})', {'cur': cur}))
          else ...[
            MoreToggle(
              key: const Key('holding-more'),
              open: _more,
              label: tr('More'),
              onTap: () => setState(() => _more = !_more),
            ),
            if (_more)
              _text(
                'costBasis',
                tr('Cost basis ({cur})', {'cur': cur}),
                help: tr('What you paid in total. Shows your yield on cost.'),
              ),
          ],
        ],
        if (_editing && zakatSurfaceOn(_st))
          SwitchRow(
            key: const Key('holding-zakatable'),
            label: tr('Counts towards my zakat base'),
            value: _zakatable,
            onChanged: (v) => setState(() => _zakatable = v),
          ),
        if (_editing)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              tr(
                'Editing these numbers values it again for today. It records '
                'no top-up — use Top up when money actually moved.',
              ),
              key: const Key('holding-edit-hint'),
              style: DuitfulType.label(c, size: 12.5),
            ),
          ),
        const SizedBox(height: 4),
        DuitfulButton(
          key: const Key('holding-save'),
          label: _editing ? 'Save' : tr('Add holding'),
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }

  Widget _kindPills(DuitfulColors c) {
    Widget pill(String label, bool on, VoidCallback tap, String key) =>
        Semantics(
          inMutuallyExclusiveGroup: true,
          checked: on,
          button: true,
          label: label,
          excludeSemantics: true,
          child: ChoiceChip(
            key: Key(key),
            label: Text(label),
            selected: on,
            showCheckmark: false,
            onSelected: (_) => tap(),
          ),
        );
    return Semantics(
      label: tr('Holding type'),
      child: Wrap(
        spacing: 8,
        children: [
          pill(
            'Balance',
            !_units,
            () => setState(() {
              _units = false;
              _errors = const {};
            }),
            'holding-kind-balance',
          ),
          pill(
            'Units',
            _units,
            () => setState(() {
              _units = true;
              _errors = const {};
            }),
            'holding-kind-units',
          ),
        ],
      ),
    );
  }

  Widget _text(
    String k,
    String label, {
    String? hint,
    String? help,
    bool money = true,
    int decimals = 2,
    bool autofocus = false,
  }) {
    final c = DuitfulColors.of(context);
    return LabelledField(
      label: label,
      child: TextField(
        key: Key('holding-$k'),
        controller: _c[k],
        focusNode: _focus[k],
        autofocus: autofocus,
        keyboardType: money
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        inputFormatters: money
            ? [
                FilteringTextInputFormatter.allow(
                  RegExp('^\\d{0,9}(\\.\\d{0,$decimals})?'),
                ),
              ]
            : null,
        textCapitalization: money
            ? TextCapitalization.none
            : TextCapitalization.words,
        textInputAction: TextInputAction.next,
        onChanged: (_) => _clear(k),
        style: DuitfulType.body(c, size: 15.2),
        decoration: fieldBox(
          c,
          hint: hint,
          error: _errors[k],
        ).copyWith(helperText: help, helperMaxLines: 2, errorMaxLines: 3),
      ),
    );
  }
}
