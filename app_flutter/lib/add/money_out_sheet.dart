// The Money out sheet (#add-dialog in app/index.html): Spend, Split, Pay
// debt, To savings. Amount first, quick amounts and recent spends under it,
// the rest behind "More details". Save writes through addMoneyOut
// (lib/data/money_out.dart), the web app's own rules.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/money_out.dart';
import '../data/state.dart';
import '../shell/bottom_bar.dart' show Pressable;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';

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
}) {
  return showModalBottomSheet<MoneyOutOutcome>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: DuitfulColors.tint(const Color(0xFF181411), 0.42),
    builder: (_) =>
        MoneyOutSheet(state: state, now: now, type: type, date: date),
  );
}

class MoneyOutSheet extends StatefulWidget {
  const MoneyOutSheet({
    super.key,
    required this.state,
    required this.now,
    this.type = MoneyOutType.expense,
    this.date,
  });

  final DuitfulState state;
  final DateTime now;
  final MoneyOutType type;
  final String? date;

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
    _target = moneyOutTargets(_st, _type).first.value;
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
    HapticFeedback.selectionClick();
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
        setState(() => _amountError = 'Enter an amount above 0.');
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
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final chips = _type == MoneyOutType.expense
        ? moneyOutRecentChips(_st, widget.now.millisecondsSinceEpoch)
        : const <RecentChip>[];

    return Padding(
      padding: EdgeInsets.only(bottom: insets),
      child: Container(
        key: const Key('money-out-sheet'),
        constraints: const BoxConstraints(maxWidth: 460),
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: DuitfulRadii.mdAll,
          border: Border.all(color: c.line, width: hairline),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _head(c),
              const SizedBox(height: 10),
              _pills(c),
              const SizedBox(height: 12),
              _amountField(c),
              const SizedBox(height: 8),
              _quickAmounts(c),
              if (chips.isNotEmpty) ...[
                const SizedBox(height: 10),
                _recent(c, chips),
              ],
              const SizedBox(height: 6),
              _moreToggle(c),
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
          ),
        ),
      ),
    );
  }

  Widget _head(DuitfulColors c) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            moneyOutTitle(_st),
            style: DuitfulType.title(c).copyWith(fontSize: 17.6),
          ),
        ),
      ),
      Semantics(
        button: true,
        label: 'Close',
        excludeSemantics: true,
        child: Pressable(
          key: const Key('money-out-close'),
          onTap: () => Navigator.of(context).pop(),
          scale: 0.94,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: GlyphIcon(Glyph.close, size: 20, color: c.ink2),
            ),
          ),
        ),
      ),
    ],
  );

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
                const SizedBox(width: 5.6),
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
        'Pay debt',
        Glyph.debts,
        'debt',
        _type == MoneyOutType.debt,
        () => _setType(MoneyOutType.debt),
        accent: c.danger,
      ),
      pill(
        'To savings',
        Glyph.savings,
        'saving',
        _type == MoneyOutType.saving,
        () => _setType(MoneyOutType.saving),
        accent: c.accent,
      ),
    ];
    return Semantics(
      label: 'Money out type',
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

  InputDecoration _box(DuitfulColors c, {String? hint, String? error}) =>
      InputDecoration(
        hintText: hint,
        errorText: error,
        hintStyle: DuitfulType.body(c, size: 15.2).copyWith(color: c.muted),
        isDense: true,
        filled: true,
        fillColor: c.bg,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: DuitfulRadii.smAll,
          borderSide: BorderSide(color: c.line, width: hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: DuitfulRadii.smAll,
          borderSide: BorderSide(color: c.line, width: hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: DuitfulRadii.smAll,
          borderSide: BorderSide(color: c.brandInk, width: 2),
        ),
      );

  Widget _label(DuitfulColors c, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4.8),
    child: Text(
      text,
      style: DuitfulType.label(
        c,
        size: 12.8,
        weight: FontWeight.w500,
        color: c.ink2,
      ),
    ),
  );

  Widget _amountField(DuitfulColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _label(c, 'Amount (${widget.state.currency})'),
      TextField(
        key: const Key('money-out-amount'),
        controller: _amount,
        focusNode: _amountFocus,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'^\d{0,9}(\.\d{0,2})?')),
        ],
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _save(),
        onChanged: (_) {
          if (_amountError != null) setState(() => _amountError = null);
        },
        style: DuitfulType.figure(c, size: 24, weight: FontWeight.w500),
        decoration: _box(c, hint: '0.00', error: _amountError).copyWith(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 15.2,
            vertical: 14.4,
          ),
        ),
      ),
    ],
  );

  Widget _quickAmounts(DuitfulColors c) => Wrap(
    spacing: 5.6,
    runSpacing: 5.6,
    children: [
      for (final n in const [5, 10, 20, 50, 100])
        Semantics(
          button: true,
          label: 'Add $n',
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

  Widget _recent(DuitfulColors c, List<RecentChip> chips) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _label(c, 'Recent'),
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

  Widget _moreToggle(DuitfulColors c) {
    final label = moneyOutMoreLabel(
      _st,
      open: _more,
      wallet: moneyOutShowsWallets(_st) ? _wallet : '',
    );
    return Semantics(
      button: true,
      expanded: _more,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        key: const Key('money-out-more'),
        onTap: () => setState(() => _more = !_more),
        child: SizedBox(
          height: 44,
          child: Row(
            children: [
              AnimatedRotation(
                turns: _more ? 0.5 : 0,
                duration: const Duration(milliseconds: 150),
                child: Text('▾', style: DuitfulType.label(c, color: c.ink2)),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: DuitfulType.label(
                    c,
                    size: 13.6,
                    weight: FontWeight.w500,
                    color: c.ink2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _select(
    DuitfulColors c,
    String key,
    String value,
    List<Choice> options,
    ValueChanged<String> onChanged,
  ) {
    final safe = options.any((o) => o.value == value)
        ? value
        : options.first.value;
    return DropdownButtonFormField<String>(
      key: Key(key),
      initialValue: safe,
      isExpanded: true,
      decoration: _box(c),
      style: DuitfulType.body(c, size: 15.2),
      dropdownColor: c.card,
      items: [
        for (final o in options)
          DropdownMenuItem(
            value: o.value,
            child: Text(o.text, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => onChanged(v ?? ''),
    );
  }

  Widget _details(DuitfulColors c) {
    final targets = moneyOutTargets(_st, _type);
    final fields = <Widget>[
      // Date
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _label(c, 'Date'),
          Semantics(
            button: true,
            label: 'Date, ${_dateLabel(_date)}',
            excludeSemantics: true,
            child: Pressable(
              key: const Key('money-out-date'),
              onTap: _pickDate,
              child: InputDecorator(
                decoration: _box(c),
                child: Text(
                  _dateLabel(_date),
                  style: DuitfulType.body(c, size: 15.2),
                ),
              ),
            ),
          ),
        ],
      ),
      if (_type != MoneyOutType.expense)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(c, moneyOutTargetLabel(_type)),
            _select(
              c,
              'money-out-target-${_type.name}',
              _target,
              targets,
              (v) => setState(() {
                _target = v;
                _needFirst = null;
              }),
            ),
          ],
        ),
      if (_type == MoneyOutType.expense)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(c, 'Category'),
            _CategoryField(
              controller: _category,
              options: moneyOutCategories(_st),
              decoration: _box(c, hint: 'Food, Transport…'),
            ),
          ],
        ),
      if (moneyOutShowsCards(_st, _type))
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(c, 'Paid with'),
            _select(
              c,
              'money-out-card',
              _card,
              moneyOutCards(_st),
              (v) => setState(() => _card = v),
            ),
          ],
        ),
      if (moneyOutShowsWallets(_st))
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(c, 'Wallet'),
            _select(
              c,
              'money-out-wallet',
              _wallet,
              moneyOutWallets(_st, _wallet),
              (v) => setState(() => _wallet = v),
            ),
          ],
        ),
      if (moneyOutShowsPools(_st, _type))
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(c, 'Budget pool'),
            _select(
              c,
              'money-out-pool',
              _pool,
              moneyOutPools(_st),
              (v) => setState(() {
                _pool = v;
                _poolPicked = true;
              }),
            ),
          ],
        ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _label(c, 'Note (optional)'),
          TextField(
            key: const Key('money-out-note'),
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            style: DuitfulType.body(c, size: 15.2),
            decoration: _box(c, hint: 'Lunch at mamak'),
          ),
        ],
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final f in fields)
          Padding(padding: const EdgeInsets.only(bottom: 9.6), child: f),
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

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "10 Dec 2026".
String _dateLabel(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

/// Category: type anything, or pick one used before (the web's datalist).
class _CategoryField extends StatefulWidget {
  const _CategoryField({
    required this.controller,
    required this.options,
    required this.decoration,
  });

  final TextEditingController controller;
  final List<String> options;
  final InputDecoration decoration;

  @override
  State<_CategoryField> createState() => _CategoryFieldState();
}

class _CategoryFieldState extends State<_CategoryField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final options = widget.options;
    return RawAutocomplete<String>(
      textEditingController: widget.controller,
      focusNode: _focus,
      optionsBuilder: (v) {
        final q = v.text.trim().toLowerCase();
        return options.where((o) => q.isEmpty || o.toLowerCase().contains(q));
      },
      fieldViewBuilder: (context, ctrl, focus, onSubmit) => TextField(
        key: const Key('money-out-category'),
        controller: ctrl,
        focusNode: focus,
        textCapitalization: TextCapitalization.words,
        style: DuitfulType.body(c, size: 15.2),
        decoration: widget.decoration,
        onSubmitted: (_) => onSubmit(),
      ),
      optionsViewBuilder: (context, onSelected, list) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          color: c.card,
          elevation: 4,
          borderRadius: DuitfulRadii.smAll,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200, maxWidth: 320),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [
                for (final o in list)
                  InkWell(
                    onTap: () => onSelected(o),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      child: Text(o, style: DuitfulType.body(c, size: 15.2)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
