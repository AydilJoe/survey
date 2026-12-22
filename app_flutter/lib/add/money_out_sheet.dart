// The Money out sheet (#add-dialog in app/index.html): Spend, Split, Pay
// debt, To savings. Amount first, quick amounts and recent spends under it,
// the rest behind "More details". Save writes through addMoneyOut
// (lib/data/money_out.dart), the web app's own rules.
import 'package:material_ui/material_ui.dart';

import '../haptics.dart';

import '../data/js.dart' show jsNumber;
import '../data/money_out.dart';
import '../data/pools.dart' show poolPreview;
import '../data/state.dart';
import '../shell/bottom_bar.dart' show Pressable;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import 'sheet_parts.dart';
import '../i18n.dart';

/// How the sheet closed.
sealed class MoneyOutOutcome {
  const MoneyOutOutcome();
}

/// Saved: the vault is already changed; the caller saves and says so.
class MoneyOutDone extends MoneyOutOutcome {
  const MoneyOutDone(this.saved, this.date);
  final MoneyOutSaved saved;

  /// The date it was saved on; the next sheet starts there (the web form
  /// keeps it after Add).
  final String date;
}

/// The Split pill: what was typed goes to the split sheet.
class MoneyOutSplit extends MoneyOutOutcome {
  const MoneyOutSplit({required this.amount, required this.note});
  final String amount;
  final String note;
}

/// "Add a debt" / "Add a goal" from the sheet: go to that tab.
class MoneyOutGoAdd extends MoneyOutOutcome {
  const MoneyOutGoAdd(this.type);
  final MoneyOutType type;
}

Future<MoneyOutOutcome?> showMoneyOutSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  MoneyOutType type = MoneyOutType.expense,
  String? date,
  String? target,
  String? amount,
  String? note,
  String? category,
  String? wallet,
}) {
  return showDuitfulSheet<MoneyOutOutcome>(
    context,
    (_) => MoneyOutSheet(
      state: state,
      now: now,
      type: type,
      date: date,
      target: target,
      amount: amount,
      note: note,
      category: category,
      wallet: wallet,
    ),
  );
}

/// Pay debt with [id] picked and its minimum filled in: a debt row's Pay,
/// its reminder and its Upcoming row. Null when the debt is gone.
Future<MoneyOutOutcome?> showPayDebtSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required String id,
}) async {
  final d = state.debts.where((x) => '${x['id']}' == id).firstOrNull;
  if (d == null) return null;
  final min = numOf(d['minPayment']);
  return showMoneyOutSheet(
    context,
    state: state,
    now: now,
    type: MoneyOutType.debt,
    target: 'debt:$id',
    amount: min > 0 ? min.toStringAsFixed(2) : null,
  );
}

class MoneyOutSheet extends StatefulWidget {
  const MoneyOutSheet({
    super.key,
    required this.state,
    required this.now,
    this.type = MoneyOutType.expense,
    this.date,
    this.target,
    this.amount,
    this.note,
    this.category,
    this.wallet,
  });

  /// A bank alert's Edit: what the alert said, shown under More details.
  final String? note;
  final String? category;
  final String? wallet;

  final DuitfulState state;
  final DateTime now;
  final MoneyOutType type;
  final String? date;

  /// Pay debt from a debt row: that debt (`debt:<id>`) and its minimum.
  final String? target;
  final String? amount;

  @override
  State<MoneyOutSheet> createState() => _MoneyOutSheetState();
}

class _MoneyOutSheetState extends State<MoneyOutSheet> {
  Json get _st => widget.state.raw;
  late MoneyOutType _type = widget.type;
  late String _date = widget.date ?? dayIso(widget.now);
  late String _target;
  final _amount = TextEditingController();
  final _category = TextEditingController();
  final _note = TextEditingController();
  final _amountFocus = FocusNode();
  String _card = '';
  late String _wallet = moneyOutDefaultWallet(_st);
  late String _pool = moneyOutSuggestPool(_st, '');
  bool _poolPicked = false;
  late bool _more = moneyOutOpensDetails(_st, widget.type);
  String? _amountError;
  MoneyOutNeedFirst? _needFirst;

  @override
  void initState() {
    super.initState();
    final targets = moneyOutTargets(_st, _type);
    _target = targets.any((t) => t.value == widget.target)
        ? widget.target!
        : targets.first.value;
    if (widget.amount != null) _amount.text = widget.amount!;
    if (widget.note != null) _note.text = widget.note!;
    if (widget.category != null) _category.text = widget.category!;
    if (widget.wallet case final w? when w.isNotEmpty) _wallet = w;
    // Pre-filled details open, so they're checked before saving.
    if (widget.note != null || widget.category != null) _more = true;
    _category.addListener(_suggestPool);
  }

  @override
  void dispose() {
    _amount.dispose();
    _category.dispose();
    _note.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  /// The pool follows the category until one is picked by hand.
  void _suggestPool() {
    if (_poolPicked) return;
    final next = moneyOutSuggestPool(_st, _category.text);
    if (next != _pool) setState(() => _pool = next);
  }

  void _setType(MoneyOutType t) {
    if (t == _type) return;
    Haptics.selection();
    setState(() {
      if (moneyOutOpensDetails(_st, t)) _more = true;
      _type = t;
      _target = moneyOutTargets(_st, t).first.value;
      _needFirst = null;
    });
  }

  void _save() {
    final result = addMoneyOut(
      _st,
      MoneyOutForm(
        type: _type,
        amount: _amount.text,
        date: _date,
        target: _target,
        category: _category.text,
        card: moneyOutShowsCards(_st, _type) ? _card : '',
        wallet: moneyOutShowsWallets(_st) ? _wallet : '',
        pool: moneyOutShowsPools(_st, _type) ? _pool : '',
        note: _note.text,
      ),
      id: uid(),
      createdAt: DateTime.now().millisecondsSinceEpoch,
      today: dayIso(widget.now),
    );
    switch (result) {
      case MoneyOutSaved():
        Navigator.of(context).pop(MoneyOutDone(result, _date));
      case MoneyOutNeedFirst():
        setState(() {
          _needFirst = result;
          _amountError = null;
        });
      case MoneyOutRefused():
        setState(() => _amountError = tr('Enter an amount above 0.'));
        _amountFocus.requestFocus();
    }
  }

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

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final chips = _type == MoneyOutType.expense
        ? moneyOutRecentChips(_st, widget.now.millisecondsSinceEpoch)
        : const <RecentChip>[];

    return SheetFrame(
      key: const Key('money-out-sheet'),
      title: moneyOutTitle(_st),
      closeKey: const Key('money-out-close'),
      children: [
        _pills(c),
        const SizedBox(height: 12),
        AmountField(
          fieldKey: const Key('money-out-amount'),
          controller: _amount,
          focusNode: _amountFocus,
          currency: widget.state.currency,
          error: _amountError,
          onSubmitted: _save,
          onChanged: () {
            if (_amountError != null) setState(() => _amountError = null);
          },
        ),
        const SizedBox(height: 8),
        _quickAmounts(c),
        // A spend's category in one tap, without opening More details
        // (which has the full box, with the same picks, once open).
        if (_type == MoneyOutType.expense && !_more) ...[
          const SizedBox(height: 10),
          _quickCategories(c),
        ],
        if (chips.isNotEmpty) ...[
          const SizedBox(height: 10),
          _recent(c, chips),
        ],
        const SizedBox(height: 6),
        MoreToggle(
          key: const Key('money-out-more'),
          open: _more,
          label: moneyOutMoreLabel(
            _st,
            open: _more,
            wallet: moneyOutShowsWallets(_st) ? _wallet : '',
          ),
          onTap: () => setState(() => _more = !_more),
        ),
        if (_more) _details(c),
        if (_needFirst != null) _needFirstRow(c, _needFirst!),
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('money-out-save'),
          label: _type.submitLabel,
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }

  Widget _pills(DuitfulColors c) {
    Widget pill(
      String label,
      Glyph g,
      String key,
      bool on,
      VoidCallback tap, {
      Color? accent,
    }) {
      final tone = accent ?? c.brand;
      return Semantics(
        inMutuallyExclusiveGroup: true,
        checked: on,
        button: true,
        label: label,
        excludeSemantics: true,
        child: Pressable(
          key: Key('money-out-$key'),
          onTap: tap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 46,
            decoration: BoxDecoration(
              color: on
                  ? DuitfulColors.mix(tone, 0.14, c.card)
                  : DuitfulColors.tint(c.cardSoft, 0.6),
              borderRadius: DuitfulRadii.mdAll,
              border: Border.all(
                color: on
                    ? DuitfulColors.tint(tone, 0.65)
                    : DuitfulColors.tint(c.border, 0.6),
                width: on ? 1.2 : hairline,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GlyphIcon(
                  g,
                  size: 18,
                  color: on ? (accent ?? c.brandInk) : c.ink2,
                  stroke: 1.8,
                ),
                const SizedBox(width: DuitfulSpace.s4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DuitfulType.label(
                      c,
                      size: 14,
                      weight: on ? FontWeight.w600 : FontWeight.w500,
                      color: on ? (accent ?? c.text) : c.ink2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final items = [
      pill(
        'Spend',
        Glyph.tag,
        'expense',
        _type == MoneyOutType.expense,
        () => _setType(MoneyOutType.expense),
      ),
      pill('Split', Glyph.split, 'split', false, () {
        Navigator.of(context)
            .pop(MoneyOutSplit(amount: _amount.text, note: _note.text.trim()));
      }),
      pill(
        tr('Pay debt'),
        Glyph.debts,
        'debt',
        _type == MoneyOutType.debt,
        () => _setType(MoneyOutType.debt),
        accent: c.danger,
      ),
      pill(
        tr('To savings'),
        Glyph.savings,
        'saving',
        _type == MoneyOutType.saving,
        () => _setType(MoneyOutType.saving),
        accent: c.accent,
      ),
    ];
    return Semantics(
      label: tr('Money out type'),
      container: true,
      child: LayoutBuilder(
        builder: (context, box) {
          // Three to a row, as the web's grid; four fit side by side when
          // the sheet is wide enough for their labels.
          final perRow = box.maxWidth >= 400 ? 4 : 2;
          final w = (box.maxWidth - 6.4 * (perRow - 1)) / perRow;
          return Wrap(
            spacing: 6.4,
            runSpacing: 6.4,
            children: [for (final i in items) SizedBox(width: w, child: i)],
          );
        },
      ),
    );
  }

  Widget _quickAmounts(DuitfulColors c) => Wrap(
    spacing: 5.6,
    runSpacing: 5.6,
    children: [
      for (final n in const [5, 10, 20, 50, 100])
        Semantics(
          button: true,
          label: tr('Add {amount}', {'amount': n}),
          excludeSemantics: true,
          child: Pressable(
            key: Key('quick-$n'),
            onTap: () {
              _amount.text = moneyOutQuickAdd(_amount.text, n);
              _amount.selection = TextSelection.collapsed(
                offset: _amount.text.length,
              );
              setState(() => _amountError = null);
              _amountFocus.requestFocus();
            },
            scale: 0.95,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 7.2,
              ),
              decoration: BoxDecoration(
                color: DuitfulColors.tint(c.cardSoft, 0.6),
                borderRadius: DuitfulRadii.pillAll,
                border: Border.all(
                  color: DuitfulColors.tint(c.border, 0.6),
                  width: hairline,
                ),
              ),
              child: Text(
                '+$n',
                style: DuitfulType.label(
                  c,
                  size: 13.1,
                  weight: FontWeight.w500,
                  color: c.ink2,
                ).copyWith(fontFeatures: kTabular),
              ),
            ),
          ),
        ),
    ],
  );

  /// How many ready-made categories the sheet shows before "More".
  static const _quickShown = 6;

  Widget _quickCategories(DuitfulColors c) {
    final picks = categoryPicks(_st).take(_quickShown).toList();
    final cur = _category.text.trim().toLowerCase();
    Widget chip(Key key, String text, bool on, VoidCallback tap) => Semantics(
      button: true,
      selected: on,
      label: text,
      excludeSemantics: true,
      child: Pressable(
        key: key,
        onTap: tap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: on
                ? DuitfulColors.tint(c.brand, 0.14)
                : DuitfulColors.tint(c.cardSoft, 0.6),
            borderRadius: DuitfulRadii.pillAll,
            border: Border.all(
              color: on ? c.brand : DuitfulColors.tint(c.border, 0.6),
              width: hairline,
            ),
          ),
          child: Text(
            text,
            style: DuitfulType.label(
              c,
              size: 13.1,
              weight: FontWeight.w500,
              color: on ? c.brandInk : c.ink2,
            ),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(tr('Category')),
        Wrap(
          spacing: 6.4,
          runSpacing: 6.4,
          children: [
            for (final (i, p) in picks.indexed)
              chip(
                Key('quick-cat-$i'),
                p,
                p.toLowerCase() == cur,
                () => setState(() {
                  Haptics.selection();
                  final on = p.toLowerCase() == cur;
                  _category.text = on ? '' : p;
                }),
              ),
            chip(
              const Key('quick-cat-more'),
              tr('More'),
              false,
              () => setState(() => _more = true),
            ),
          ],
        ),
      ],
    );
  }

  Widget _recent(DuitfulColors c, List<RecentChip> chips) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FieldLabel(tr('Recent')),
      Wrap(
        spacing: 6.4,
        runSpacing: 6.4,
        children: [
          for (final (i, chip) in chips.indexed)
            Tooltip(
              message: chip.title,
              child: Semantics(
                button: true,
                label: '${chip.label}, ${chip.shown}',
                excludeSemantics: true,
                child: Pressable(
                  key: Key('recent-$i'),
                  onTap: () => setState(() {
                    _amount.text = chip.fill;
                    if (chip.category.isNotEmpty) {
                      _category.text = chip.category;
                    }
                    _note.text = chip.note;
                    _amountError = null;
                    _amountFocus.requestFocus();
                    _amount.selection = TextSelection(
                      baseOffset: 0,
                      extentOffset: _amount.text.length,
                    );
                  }),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11.2,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: DuitfulColors.tint(c.cardSoft, 0.6),
                      borderRadius: DuitfulRadii.mdAll,
                      border: Border.all(
                        color: DuitfulColors.tint(c.border, 0.6),
                        width: hairline,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          chip.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DuitfulType.label(
                            c,
                            size: 13.1,
                            weight: FontWeight.w500,
                            color: c.text,
                          ),
                        ),
                        Text(
                          chip.shown,
                          style: DuitfulType.label(
                            c,
                            size: 12,
                          ).copyWith(fontFeatures: kTabular),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ],
  );

  Widget _details(DuitfulColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabelledField(
          label: tr('Date'),
          child: PickerField(
            key: const Key('money-out-date'),
            label: tr('Date'),
            text: dayLabel(_date),
            onTap: _pickDate,
          ),
        ),
        if (_type != MoneyOutType.expense)
          LabelledField(
            label: moneyOutTargetLabel(_type),
            child: ChoiceField(
              key: Key('money-out-target-${_type.name}'),
              value: _target,
              options: moneyOutTargets(_st, _type),
              onChanged: (v) => setState(() {
                _target = v;
                _needFirst = null;
              }),
            ),
          ),
        if (_type == MoneyOutType.expense)
          LabelledField(
            label: tr('Category'),
            child: CategoryField(
              fieldKey: const Key('money-out-category'),
              controller: _category,
              options: moneyOutCategories(_st),
              picks: categoryPicks(_st),
              decoration: fieldBox(c, hint: tr('Food, Transport…')),
            ),
          ),
        if (moneyOutShowsCards(_st, _type))
          LabelledField(
            label: tr('Paid with'),
            child: ChoiceField(
              key: const Key('money-out-card'),
              value: _card,
              options: moneyOutCards(_st),
              onChanged: (v) => setState(() => _card = v),
            ),
          ),
        if (moneyOutShowsWallets(_st))
          LabelledField(
            label: tr('Wallet'),
            child: ChoiceField(
              key: const Key('money-out-wallet'),
              value: _wallet,
              options: moneyOutWallets(_st, _wallet),
              onChanged: (v) => setState(() => _wallet = v),
            ),
          ),
        if (moneyOutShowsPools(_st, _type))
          LabelledField(
            label: tr('Budget pool'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ChoiceField(
                  key: const Key('money-out-pool'),
                  value: _pool,
                  options: moneyOutPools(_st),
                  onChanged: (v) => setState(() {
                    _pool = v;
                    _poolPicked = true;
                  }),
                ),
                ListenableBuilder(
                  listenable: _amount,
                  builder: (context, _) => PoolLine(
                    key: const Key('money-out-pool-line'),
                    preview: poolPreview(
                      _st,
                      _pool,
                      jsNumber(_amount.text.trim()),
                      _date.substring(0, 7),
                    ),
                  ),
                ),
              ],
            ),
          ),
        LabelledField(
          label: tr('Note (optional)'),
          child: TextField(
            key: const Key('money-out-note'),
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            style: DuitfulType.body(c, size: 15.2),
            decoration: fieldBox(c, hint: tr('Lunch at mamak')),
          ),
        ),
      ],
    );
  }

  Widget _needFirstRow(DuitfulColors c, MoneyOutNeedFirst n) => Container(
    key: const Key('money-out-need-first'),
    margin: const EdgeInsets.only(top: 4),
    padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
    decoration: BoxDecoration(
      color: c.cardSoft,
      borderRadius: DuitfulRadii.smAll,
    ),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(n.message, style: DuitfulType.body(c, size: 14.4)),
          ),
        ),
        DuitfulButton(
          label: n.actionLabel,
          look: ButtonLook.ghost,
          onPressed: () => Navigator.of(context).pop(MoneyOutGoAdd(n.type)),
        ),
      ],
    ),
  );
}
