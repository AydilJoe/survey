// Quick picks for "Add a debt": what is it (SPayLater, a credit card, a
// friend …), then the two numbers that matter. The rate and the extra
// payment rule come from the same typical figures the full form offers
// (kAprPresets), and it saves through the same addDebt, so a debt added
// here is no different from one typed out in full. "Type all the details"
// opens the full form with whatever was typed so far.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/brands.dart';
import '../data/debt_form.dart';
import '../data/js.dart';
import '../data/money_out.dart' show kMaxAmount;
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../i18n.dart';
import '../money.dart';
import '../pro/paywall_sheet.dart' show GateNote;
import '../pro/pro.dart' show PaywallFeature;
import '../shell/bottom_bar.dart' show Pressable;
import '../split/split_core.dart' show SplitBook;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/bubbles.dart';
import '../widgets/buttons.dart';
import 'debt_sheet.dart';

/// One thing to pick from the list.
class DebtPick {
  const DebtPick(
    this.id,
    this.label, {
    this.kind = DebtKind.standard,
    this.name,
    this.brand = '',
    this.apr = '',
    this.effect = '',
  });

  final String id;

  /// What the list says.
  final String label;
  final DebtKind kind;

  /// The name it starts with; null = [label].
  final String? name;

  /// A pay-later brand in the catalogue (brands.dart).
  final String brand;

  /// A typical rate and extra payment rule (kAprPresets).
  final String apr;
  final String effect;
}

List<DebtPick> get kPayLaterPicks => [
  const DebtPick(
    'spaylater',
    'SPayLater',
    kind: DebtKind.installment,
    brand: 'spaylater',
  ),
  const DebtPick('atome', 'Atome', kind: DebtKind.installment, brand: 'atome'),
  const DebtPick(
    'grabpay',
    'GrabPayLater',
    kind: DebtKind.installment,
    brand: 'grabpay',
  ),
  DebtPick(
    'paylater',
    tr('Other pay later'),
    kind: DebtKind.installment,
    name: tr('Pay later'),
  ),
];

List<DebtPick> get kLoanPicks => [
  DebtPick('card', tr('Credit card'), apr: '18'),
  DebtPick('car', tr('Car loan'), apr: '3.5', effect: 'full_settlement_only'),
  const DebtPick('ptptn', 'PTPTN', apr: '1'),
  DebtPick(
    'personal',
    tr('Personal loan'),
    apr: '10',
    effect: 'full_settlement_only',
  ),
];

/// How the sheet ended.
sealed class QuickDebt {
  const QuickDebt();
}

/// Saved (the vault is already changed); [toast] says what.
class QuickDebtSaved extends QuickDebt {
  const QuickDebtSaved(this.toast);
  final String toast;
}

/// Open the full form with what was typed.
class QuickDebtFull extends QuickDebt {
  const QuickDebtFull(this.draft);
  final DebtDraft draft;
}

/// "I lent someone money": the other way round.
class QuickDebtLent extends QuickDebt {
  const QuickDebtLent();
}

/// Add a debt from the list, then the full form or the loan if asked for.
/// [onChanged] runs after a save, [onLent] when they lent instead.
Future<void> addDebtFlow(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required VoidCallback onChanged,
  required void Function(String text) say,
  required VoidCallback onLent,
  VoidCallback? save,
  bool friend = false,
}) async {
  final r = await showDuitfulSheet<QuickDebt>(
    context,
    (_) => DebtQuickSheet(state: state, now: now, friend: friend),
  );
  if (r == null || !context.mounted) return;
  switch (r) {
    case QuickDebtSaved(:final toast):
      onChanged();
      say(toast);
    case QuickDebtFull(:final draft):
      final saved = await showDebtSheet(
        context,
        state: state,
        now: now,
        draft: draft,
        save: save,
      );
      if (saved == null || !context.mounted) return;
      onChanged();
      if (saved.toast case final t?) say(t);
    case QuickDebtLent():
      onLent();
  }
}

class DebtQuickSheet extends StatefulWidget {
  const DebtQuickSheet({
    super.key,
    required this.state,
    required this.now,
    this.friend = false,
  });

  final DuitfulState state;
  final DateTime now;

  /// Open on "a friend or family" (Debts → You owe → Add by hand).
  final bool friend;

  @override
  State<DebtQuickSheet> createState() => _DebtQuickSheetState();
}

class _DebtQuickSheetState extends State<DebtQuickSheet> {
  static const _keys = [
    'balance',
    'minPayment',
    'installment',
    'monthsLeft',
    'name',
    'dueDay',
    'who',
    'amount',
    'what',
  ];
  final _c = {for (final k in _keys) k: TextEditingController()};
  final _focus = {for (final k in _keys) k: FocusNode()};
  late bool _friend = widget.friend;
  DebtPick? _pick;
  Map<String, String> _errors = const {};
  String? _gate;
  PaywallFeature _gateFeature = PaywallFeature.debts;
  String _payBack = '';

  Json get _st => widget.state.raw;
  bool get _pro => isPro(_st, widget.now.millisecondsSinceEpoch);
  String _t(String k) => _c[k]!.text;

  /// "1,200" as typed is 1200. Only a comma before three digits is taken
  /// out: "45,50" from a keypad whose decimal key is a comma stays as typed
  /// and is refused, never saved as 4550.
  String _n(String k) => _t(k).replaceAll(RegExp(r',(?=\d{3}(\D|$))'), '');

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

  void _choose(DebtPick p) {
    final gate = debtGate(_st, p.kind, pro: _pro);
    setState(() {
      _gate = gate;
      _gateFeature = p.kind == DebtKind.installment
          ? PaywallFeature.installment
          : PaywallFeature.debts;
      // At the free limit the list stays, and the line says why.
      if (gate != null) return;
      _pick = p;
      _errors = const {};
      _c['name']!.text = p.name ?? p.label;
    });
  }

  void _back() => setState(() {
    _pick = null;
    _friend = false;
    _gate = null;
    _errors = const {};
  });

  DebtDraft _draft(DebtPick p) {
    final name = _t('name').trim();
    return DebtDraft(
      kind: p.kind,
      name: name,
      // A name typed over the brand's drops its colours.
      brand: name == (p.name ?? p.label) ? p.brand : '',
      balance: _n('balance'),
      apr: p.apr,
      minPayment: _n('minPayment'),
      installment: _n('installment'),
      monthsLeft: _t('monthsLeft'),
      dueDay: _t('dueDay'),
      extraEffect: p.effect,
    );
  }

  void _refuse(Map<String, String> errors) {
    setState(() => _errors = errors);
    final first = _keys.where(errors.containsKey).firstOrNull;
    if (first != null) _focus[first]!.requestFocus();
  }

  void _saveDebt(DebtPick p) {
    switch (addDebt(_st, _draft(p), uid, pro: _pro)) {
      case DebtSaved(:final toast):
        Navigator.of(context).pop(QuickDebtSaved(toast ?? ''));
      case DebtRefused(:final errors):
        _refuse(errors);
      case DebtGated(:final reason):
        setState(() => _gate = reason);
    }
  }

  void _saveFriend() {
    final who = _t('who').trim();
    final amount = jsNumber(_n('amount'));
    final errors = {
      if (who.isEmpty) 'who': tr('Enter a name.'),
      if (!amount.isFinite || amount <= 0)
        'amount': tr('Enter an amount.')
      else if (amount > kMaxAmount)
        'amount': tr('That’s too large. Up to 100,000,000.'),
    };
    if (errors.isNotEmpty) return _refuse(errors);
    final rec = SplitBook(
      widget.state,
      now: widget.now,
    ).addOwed(from: who, amount: amount, title: _t('what'), dueDate: _payBack);
    Navigator.of(context).pop(
      QuickDebtSaved(
        tr('Added: you owe {name} {a}', {
          'name': rec['from'],
          'a': formatRm((numOf(rec['amount']) * 100).round()),
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final p = _pick;
    return SheetFrame(
      key: Key(
        _friend
            ? 'debt-quick-friend'
            : p == null
            ? 'debt-quick'
            : 'debt-quick-form',
      ),
      title: _friend
          ? tr('Who do you owe?')
          : p == null
          ? tr('What do you owe?')
          : p.label,
      closeKey: const Key('debt-quick-close'),
      children: _friend
          ? _friendForm(c)
          : p == null
          ? _list(c)
          : _debtForm(c, p),
    );
  }

  // ------------------------------------------------------------ the list

  List<Widget> _list(DuitfulColors c) => [
    if (_gate != null)
      GateNote(
        text: _gate!,
        textKey: const Key('debt-gate'),
        feature: _gateFeature,
      ),
    _group(c, tr('Pay later')),
    _tiles([for (final p in kPayLaterPicks) _tileFor(c, p)]),
    _group(c, tr('Cards and loans')),
    _tiles([
      for (final p in kLoanPicks) _tileFor(c, p),
      _tile(
        c,
        id: 'islamic',
        label: tr('Islamic financing'),
        // Its balance needs four figures: straight to the full form.
        onTap: () => _full(DebtDraft(kind: DebtKind.islamic)),
      ),
    ]),
    _group(c, tr('People')),
    _tiles([
      _tile(
        c,
        id: 'friend',
        label: tr('A friend or family'),
        onTap: () => setState(() {
          _friend = true;
          _gate = null;
          _errors = const {};
        }),
      ),
      _tile(
        c,
        id: 'lent',
        label: tr('I lent someone money'),
        onTap: () => Navigator.of(context).pop(const QuickDebtLent()),
      ),
    ]),
    const SizedBox(height: 4),
    _more(() => _full(DebtDraft())),
  ];

  void _full(DebtDraft d) => Navigator.of(context).pop(QuickDebtFull(d));

  Widget _more(VoidCallback onTap) => Center(
    child: TextButton(
      key: const Key('debt-quick-full'),
      onPressed: onTap,
      child: Text(tr('Type all the details')),
    ),
  );

  Widget _group(DuitfulColors c, String text) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 6),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: DuitfulType.label(
          c,
          size: 13,
          weight: FontWeight.w600,
          color: c.ink2,
        ),
      ),
    ),
  );

  /// Two to a row, one on a very narrow phone.
  Widget _tiles(List<Widget> tiles) {
    final two = MediaQuery.sizeOf(context).width >= 350;
    if (!two) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final t in tiles)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: t),
        ],
      );
    }
    return Column(
      children: [
        for (var i = 0; i < tiles.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tiles[i]),
                  const SizedBox(width: 8),
                  Expanded(
                    child: i + 1 < tiles.length
                        ? tiles[i + 1]
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _tileFor(DuitfulColors c, DebtPick p) => _tile(
    c,
    id: p.id,
    label: p.label,
    brand: p.brand,
    onTap: () => _choose(p),
  );

  Widget _tile(
    DuitfulColors c, {
    required String id,
    required String label,
    required VoidCallback onTap,
    String brand = '',
  }) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Pressable(
      key: Key('debt-pick-$id'),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: c.classic ? c.card : c.bg,
          borderRadius: DuitfulRadii.mdAll,
          border: c.classic
              ? Border.all(color: c.border, width: hairline)
              : null,
        ),
        child: Row(
          children: [
            if (brand.isNotEmpty)
              _BrandMark(look: brandResolve({'name': label, 'brand': brand}))
            else
              LetterBubble(name: label, size: 26),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: DuitfulType.body(
                  c,
                  size: 14,
                ).copyWith(fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  // ------------------------------------------------------------ the forms

  List<Widget> _debtForm(DuitfulColors c, DebtPick p) {
    final cur = widget.state.currency;
    final plan = p.kind == DebtKind.installment;
    return [
      if (_gate != null)
        GateNote(
          text: _gate!,
          textKey: const Key('debt-gate'),
          feature: _gateFeature,
        ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: plan
                ? _field(
                    c,
                    'installment',
                    '${tr('Monthly (')}$cur)',
                    money: true,
                    hint: '0.00',
                    first: true,
                  )
                : _field(
                    c,
                    'balance',
                    '${tr('Balance (')}$cur)',
                    money: true,
                    hint: '0.00',
                    first: true,
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: plan
                ? _field(c, 'monthsLeft', tr('Months left'), whole: true)
                : _field(
                    c,
                    'minPayment',
                    '${tr('Monthly (')}$cur)',
                    money: true,
                    hint: '0.00',
                  ),
          ),
        ],
      ),
      if (_note(p) case final n?)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            n,
            key: const Key('debt-quick-note'),
            style: DuitfulType.label(c, size: 12.8),
          ),
        ),
      _field(c, 'name', tr('Name')),
      LabelledField(
        label: tr('Due day (1–31)'),
        child: DayField(
          key: const Key('quick-dueDay'),
          controller: _c['dueDay']!,
          focusNode: _focus['dueDay']!,
          hint: tr('Optional. A reminder on the day.'),
          error: _errors['dueDay'],
          onChanged: () => _clear('dueDay'),
        ),
      ),
      const SizedBox(height: 6),
      DuitfulButton(
        key: const Key('debt-quick-save'),
        label: tr('Add debt'),
        big: true,
        onPressed: () => _saveDebt(p),
      ),
      _foot(() => _full(_draft(p))),
    ];
  }

  /// What the two numbers come to, or the rate filled in for them.
  String? _note(DebtPick p) {
    if (p.kind == DebtKind.installment) {
      final monthly = jsNumber(_n('installment'));
      final left = jsNumber(_t('monthsLeft'));
      if (!monthly.isFinite || !left.isFinite || monthly <= 0 || left < 1) {
        return tr('Both are in the app you bought with.');
      }
      return tr('{a} left to pay', {
        'a': formatRm((monthly * left.round() * 100).round()),
      });
    }
    return p.apr.isEmpty
        ? null
        : tr('Set at {p}% a year, a typical rate. Change it any time.', {
            'p': p.apr,
          });
  }

  List<Widget> _friendForm(DuitfulColors c) => [
    _field(c, 'who', tr('Name'), first: true, words: true),
    _field(
      c,
      'amount',
      tr('Amount ({cur})', {'cur': widget.state.currency}),
      money: true,
      hint: '0.00',
    ),
    _field(c, 'what', tr('What for (optional)')),
    LabelledField(
      label: tr('Pay back by (optional)'),
      child: PickerField(
        key: const Key('quick-payback'),
        label: tr('Pay back by (optional)'),
        text: _payBack.isEmpty ? tr('No date') : dayLabel(_payBack),
        onTap: _pickPayBack,
      ),
    ),
    Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        tr("Only you see this. It doesn't use a free debt."),
        style: DuitfulType.label(c, size: 12.8),
      ),
    ),
    DuitfulButton(
      key: const Key('debt-quick-save'),
      label: tr('Add'),
      big: true,
      onPressed: _saveFriend,
    ),
    if (!widget.friend) _foot(null),
  ];

  Future<void> _pickPayBack() async {
    final today = DateTime(widget.now.year, widget.now.month, widget.now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_payBack) ?? today,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked != null && mounted) setState(() => _payBack = dayIso(picked));
  }

  /// Back to the list, and the full form where there is one.
  Widget _foot(VoidCallback? full) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      children: [
        TextButton(
          key: const Key('debt-quick-back'),
          onPressed: _back,
          child: Text(tr('Back')),
        ),
        if (full != null)
          TextButton(
            key: const Key('debt-quick-full'),
            onPressed: full,
            child: Text(tr('Type all the details')),
          ),
      ],
    ),
  );

  void _clear(String k) {
    if (_errors.containsKey(k)) {
      setState(() => _errors = {..._errors}..remove(k));
    }
  }

  Widget _field(
    DuitfulColors c,
    String k,
    String label, {
    String? hint,
    bool money = false,
    bool whole = false,
    bool words = false,
    bool first = false,
  }) => LabelledField(
    label: label,
    child: TextField(
      key: Key('quick-$k'),
      controller: _c[k],
      focusNode: _focus[k],
      autofocus: first,
      keyboardType: money
          ? const TextInputType.numberWithOptions(decimal: true)
          : whole
          ? TextInputType.number
          : TextInputType.text,
      inputFormatters: whole
          ? [FilteringTextInputFormatter.digitsOnly]
          : money
          ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))]
          : null,
      textCapitalization: words
          ? TextCapitalization.words
          : money || whole
          ? TextCapitalization.none
          : TextCapitalization.sentences,
      textInputAction: TextInputAction.next,
      onChanged: (_) {
        _clear(k);
        if (k == 'installment' || k == 'monthsLeft') setState(() {});
      },
      style: DuitfulType.body(c, size: 15.2),
      decoration: fieldBox(c, hint: hint, error: _errors[k]),
    ),
  );
}

/// A pay-later brand's square, as on its debt row.
class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.look});

  final BrandLook look;

  static Color _hex(String h) =>
      Color(int.parse('ff${h.substring(1)}', radix: 16));

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _hex(look.color),
        borderRadius: DuitfulRadii.smAll,
      ),
      child: Text(
        look.monogram,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: _hex(look.ink),
        ),
      ),
    ),
  );
}
