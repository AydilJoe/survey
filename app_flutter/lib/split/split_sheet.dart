// The Split & request sheet (#split-compose-dialog in app/index.html):
// Split a bill (two steps: the bill, then who owes; by person or by item),
// Request money, Lent money. Save goes through splitSaveDraft.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/money_out.dart'
    show categoryPicks, moneyOutCategories, moneyOutDefaultWallet;
import '../data/state.dart';
import '../i18n.dart';
import '../money.dart';
import '../shell/bottom_bar.dart' show Pressable;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../scan/receipt_scan.dart' show scanReceiptForSplit;
import 'split_compose.dart';
import 'split_core.dart';
import 'split_mine.dart' show mineAllowed;
import 'split_pick.dart';
import 'split_relay.dart' show relayPendingPhoto;

/// Opens the sheet; resolves with what was saved (the vault is changed).
Future<SplitSaved?> showSplitSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  SplitMode mode = SplitMode.split,
  SplitMethod method = SplitMethod.equal,
  String expenseId = '',
  String title = '',
  double total = 0,
  String? date,
  String category = '',
  String? walletId,
  void Function()? save,
}) {
  final draft = SplitDraft(
    mode: mode,
    method: method,
    expenseId: expenseId,
    walletId: walletId ?? moneyOutDefaultWallet(state.raw),
    title: oneLineTitle(title),
    date: isDay(date) ? date! : dayIso(now),
    total: total > 0 ? (total * 100).round() / 100 : 0,
    category: category,
  );
  return showDuitfulSheet<SplitSaved>(
    context,
    (_) => SplitSheet(state: state, now: now, draft: draft, save: save),
  );
}

String oneLineTitle(String t) {
  final s = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.length > kSplitTitleMax ? s.substring(0, kSplitTitleMax) : s;
}

bool isDay(String? s) =>
    s != null && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s);

/// splitFromExpense: "Split this bill" on a logged spend or a Monthly bill.
Future<SplitSaved?> splitFromEntry(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required Json entry,
  bool bill = false,
}) {
  if (!bill) {
    final note = '${entry['note'] ?? ''}'.trim();
    final cat = '${entry['category'] ?? ''}'.trim();
    return showSplitSheet(
      context,
      state: state,
      now: now,
      expenseId: '${entry['id']}',
      title: note.isNotEmpty ? note : (cat.isNotEmpty ? cat : 'Split bill'),
      total: numOf(entry['amount']),
      date: '${entry['date'] ?? ''}',
    );
  }
  final d = entry['day'];
  final day = d is num && d > 0 ? d.toInt() : 1;
  final m = entry['month'];
  final month = m is String && RegExp(r'^\d{4}-\d{2}$').hasMatch(m)
      ? m
      : monthIso(now);
  final name = '${entry['name'] ?? ''}'.trim();
  return showSplitSheet(
    context,
    state: state,
    now: now,
    expenseId: '${entry['id']}',
    title: name.isNotEmpty ? name : 'Split bill',
    total: numOf(entry['amount']),
    date: '$month-${day.toString().padLeft(2, '0')}',
  );
}

class SplitSheet extends StatefulWidget {
  const SplitSheet({
    super.key,
    required this.state,
    required this.now,
    required this.draft,
    this.save,
  });
  final DuitfulState state;
  final DateTime now;
  final SplitDraft draft;

  /// Writes the vault after a scan changed the monthly scan count.
  final void Function()? save;

  @override
  State<SplitSheet> createState() => _SplitSheetState();
}

/// Strips the web's <strong> marks; the sentence reads the same without.
String plainHint(String s) => s.replaceAll(RegExp(r'</?strong>'), '');

class _SplitSheetState extends State<SplitSheet> {
  SplitDraft get d => widget.draft;
  late final SplitBook _book = SplitBook(widget.state, now: widget.now);

  final _title = TextEditingController();
  final _total = TextEditingController();
  final _note = TextEditingController();
  final _category = TextEditingController();
  final _me = TextEditingController();
  final _duitnow = TextEditingController();
  final _charges = TextEditingController();
  final Map<String, TextEditingController> _names = {};
  final Map<String, TextEditingController> _amounts = {};
  final Map<String, TextEditingController> _itemNames = {};
  final Map<String, TextEditingController> _itemPrices = {};
  bool _meShown = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _title.text = d.title;
    _total.text = d.total > 0 ? d.total.toStringAsFixed(2) : '';
    _category.text = d.category;
    d.onlyMine = widget.state.raw['splitMineOn'] == true && _canMine;
    d.applyAutoEqual();
    if (_book.me.isEmpty && _book.split['meAsked'] != true) {
      _meShown = true;
      _book.split['meAsked'] = true;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _total,
      _note,
      _category,
      _me,
      _duitnow,
      _charges,
      ..._names.values,
      ..._amounts.values,
      ..._itemNames.values,
      ..._itemPrices.values,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctl(
    Map<String, TextEditingController> m,
    String key,
    String text,
  ) => m.putIfAbsent(key, () => TextEditingController(text: text));

  double _num(String t) => double.tryParse(t.trim().replaceAll(',', '')) ?? 0;

  void _syncAmounts() {
    for (final p in d.people) {
      final c = _amounts[p.key];
      if (c != null) c.text = p.amount > 0 ? p.amount.toStringAsFixed(2) : '';
    }
  }

  void _read() {
    d.title = oneLineTitle(_title.text);
    d.note = _note.text.trim();
    d.category = _category.text.trim();
    d.me = _me.text.trim();
    d.duitnow = _duitnow.text.trim();
    if (!(d.mode == SplitMode.split && d.method == SplitMethod.item)) {
      d.total = (_num(_total.text) * 100).round() / 100;
    }
  }

  void _say(String text) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  String? _photo;

  /// splitStartScan: the composer stays open under the scan.
  Future<void> _scan() async {
    _read();
    final p = await scanReceiptForSplit(
      context,
      state: widget.state,
      now: () => widget.now,
      save: widget.save ?? () {},
    );
    if (p == null || !mounted) return;
    // The scanned photo rides along to the bill's mailbox when it's shared.
    if (p.image != null) _photo = p.image;
    final n = d.applyScan(
      amount: p.amount,
      vendor: p.vendor,
      date: p.date,
      category: p.category,
      raw: p.raw,
    );
    setState(() {
      _title.text = d.title;
      _total.text = d.total > 0 ? d.total.toStringAsFixed(2) : '';
      _category.text = d.category;
      _charges.text = d.charges > 0 ? d.charges.toStringAsFixed(2) : '';
      _error = null;
    });
    if (n == null) return;
    _say(
      n > 0
          ? trn(
              n,
              '{n} item read — check them before you split',
              '{n} items read — check them before you split',
            )
          : tr(
              "Couldn't read the item lines — type them in, or split equally "
              'instead.',
            ),
    );
  }

  Future<void> _pickDate({bool due = false}) async {
    final cur = DateTime.tryParse(due ? d.dueDate : d.date) ?? widget.now;
    final picked = await showDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked == null) return;
    setState(() {
      if (due) {
        d.dueDate = dayIso(picked);
      } else {
        d.date = dayIso(picked);
      }
    });
  }

  void _setMode(SplitMode m) {
    _read();
    setState(() {
      d.setMode(m);
      _error = null;
      if (d.mode != SplitMode.split) {
        final p = d.people.first;
        _total.text = p.amount > 0 ? p.amount.toStringAsFixed(2) : '';
      } else {
        _total.text = d.total > 0 ? d.total.toStringAsFixed(2) : '';
      }
    });
  }

  void _next() {
    _read();
    if (d.method != SplitMethod.item && !(d.total > 0)) {
      setState(() => _error = tr('Enter the bill total'));
      return;
    }
    setState(() {
      _error = null;
      d.step = 2;
      d.applyAutoEqual();
      _syncAmounts();
    });
  }

  void _save() {
    _read();
    if (d.mode != SplitMode.split) {
      final p = d.people.first;
      p.name = (_names[p.key]?.text ?? '').trim();
      p.amount = (_num(_total.text) * 100).round() / 100;
    }
    final r = splitSaveDraft(_book, d);
    switch (r) {
      case SplitSaved():
        _keepPhoto(r.record);
        Navigator.of(context).pop(r);
      case SplitSaveRefused(:final message):
        setState(() => _error = message);
    }
  }

  /// splitPickStart: the items become the bill and one link goes out.
  void _pickStart() {
    _read();
    final r = splitPickStart(_book, d);
    if (r.record == null) {
      setState(() => _error = r.refused);
      return;
    }
    _keepPhoto(r.record!);
    Navigator.of(context).pop(SplitSaved(r.record!, toast: ''));
  }

  void _keepPhoto(Json record) {
    final photo = _photo;
    if (photo != null && record['kind'] != 'loan') {
      relayPendingPhoto['${record['id']}'] = photo;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      key: const Key('split-sheet'),
      title: tr('Split & request'),
      closeKey: const Key('split-close'),
      children: [
        _modePills(c),
        const SizedBox(height: 12),
        if (d.mode == SplitMode.split && d.step == 1) ..._stepOne(c),
        if (d.mode == SplitMode.split && d.step == 2) ..._stepTwo(c),
        if (d.mode != SplitMode.split) ..._single(c),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const Key('split-error'),
                style: DuitfulType.label(c, size: 13.6, color: c.danger),
              ),
            ),
          ),
      ],
    );
  }

  Widget _pills(
    DuitfulColors c,
    List<({String label, bool on, VoidCallback tap, String key})> items,
  ) {
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              inMutuallyExclusiveGroup: true,
              checked: items[i].on,
              button: true,
              label: items[i].label,
              excludeSemantics: true,
              child: Pressable(
                key: Key(items[i].key),
                onTap: items[i].tap,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  height: 42,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: items[i].on
                        ? DuitfulColors.mix(c.brand, 0.14, c.card)
                        : DuitfulColors.tint(c.cardSoft, 0.6),
                    borderRadius: DuitfulRadii.mdAll,
                    border: Border.all(
                      color: items[i].on
                          ? DuitfulColors.tint(c.brand, 0.65)
                          : DuitfulColors.tint(c.border, 0.6),
                      width: items[i].on ? 1.2 : hairline,
                    ),
                  ),
                  child: Text(
                    items[i].label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DuitfulType.label(
                      c,
                      size: 13.6,
                      weight: items[i].on ? FontWeight.w600 : FontWeight.w500,
                      color: items[i].on ? c.text : c.ink2,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _modePills(DuitfulColors c) => _pills(c, [
    (
      label: tr('Split a bill'),
      on: d.mode == SplitMode.split,
      tap: () => _setMode(SplitMode.split),
      key: 'split-mode-split',
    ),
    (
      label: tr('Request money'),
      on: d.mode == SplitMode.request,
      tap: () => _setMode(SplitMode.request),
      key: 'split-mode-request',
    ),
    (
      label: tr('Lent money'),
      on: d.mode == SplitMode.loan,
      tap: () => _setMode(SplitMode.loan),
      key: 'split-mode-loan',
    ),
  ]);

  Widget _text(
    DuitfulColors c, {
    required Key key,
    required TextEditingController controller,
    String hint = '',
    bool money = false,
    bool readOnly = false,
    ValueChanged<String>? onChanged,
    TextCapitalization caps = TextCapitalization.sentences,
  }) => TextField(
    key: key,
    controller: controller,
    readOnly: readOnly,
    textCapitalization: money ? TextCapitalization.none : caps,
    keyboardType: money
        ? const TextInputType.numberWithOptions(decimal: true)
        : TextInputType.text,
    inputFormatters: money
        ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))]
        : null,
    onChanged: onChanged,
    style: DuitfulType.body(c, size: 15.2),
    decoration: fieldBox(c, hint: hint),
  );

  Widget _hint(DuitfulColors c, String text, {Key? key}) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 4),
    child: Text(
      plainHint(text),
      key: key,
      style: DuitfulType.label(c, size: 13.2, color: c.ink2),
    ),
  );

  Widget _dateField(String label, String value, Key key, {bool due = false}) =>
      LabelledField(
        label: label,
        child: PickerField(
          key: key,
          label: label,
          text: value.isEmpty ? tr('None') : dayLabel(value),
          onTap: () => _pickDate(due: due),
        ),
      );

  List<Widget> _meBlock(DuitfulColors c) {
    if (!_meShown || _book.me.isNotEmpty) return const [];
    return [
      _hint(
        c,
        tr(
          'Once only: your name and where to pay you go on every link you send.',
        ),
      ),
      LabelledField(
        label: tr('Your name'),
        child: _text(
          c,
          key: const Key('split-me'),
          controller: _me,
          hint: tr('e.g. Aydil'),
          caps: TextCapitalization.words,
        ),
      ),
      LabelledField(
        label: tr('DuitNow (optional)'),
        child: TextField(
          key: const Key('split-duitnow'),
          controller: _duitnow,
          keyboardType: TextInputType.phone,
          style: DuitfulType.body(c, size: 15.2),
          decoration: fieldBox(c),
        ),
      ),
      _hint(c, tr('Phone number or ID. Change it later under How to pay me.')),
    ];
  }

  /// A spend logged before can count only your share too, once: not a
  /// Monthly bill, nor one another split already counts that way.
  late final bool _canMine =
      d.expenseId.isEmpty ||
      mineAllowed(widget.state.raw, {
        'kind': 'split',
        'expenseId': d.expenseId,
      });

  Widget _mineRow(DuitfulColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SwitchRow(
        key: const Key('split-only-mine'),
        label: tr('Count only my share'),
        value: d.onlyMine,
        onChanged: (v) => setState(() => d.onlyMine = v),
      ),
      _hint(
        c,
        d.onlyMine
            ? tr(
                "Your spending shows your share. What friends pay back goes to your wallet, not your income.",
              )
            : tr(
                'Your spending shows the whole bill. What friends pay back is income.',
              ),
        key: const Key('split-only-mine-hint'),
      ),
    ],
  );

  Widget _paidBlock(DuitfulColors c) {
    if (d.expenseId.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!d.onlyMine)
            _hint(
              c,
              tr(
                'Linked to the spending you already logged. It stays at the full amount you paid.',
              ),
            ),
          if (_canMine) _mineRow(c),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchRow(
          key: const Key('split-log-paid'),
          label: tr('I paid the whole bill — add it to my spending'),
          value: d.logPaid,
          onChanged: (v) => setState(() => d.logPaid = v),
        ),
        if (d.logPaid)
          LabelledField(
            label: tr('Category'),
            child: CategoryField(
              fieldKey: const Key('split-category'),
              controller: _category,
              options: moneyOutCategories(widget.state.raw),
              picks: categoryPicks(widget.state.raw),
              decoration: fieldBox(c, hint: tr('Food')),
            ),
          ),
        if (d.logPaid) _mineRow(c),
      ],
    );
  }

  List<Widget> _stepOne(DuitfulColors c) => [
    _pills(c, [
      (
        label: tr('By person'),
        on: d.method == SplitMethod.equal,
        tap: () => setState(() => d.method = SplitMethod.equal),
        key: 'split-method-equal',
      ),
      (
        label: tr('By item'),
        on: d.method == SplitMethod.item,
        tap: () => setState(() => d.method = SplitMethod.item),
        key: 'split-method-item',
      ),
    ]),
    const SizedBox(height: 8),
    DuitfulButton(
      key: const Key('split-scan'),
      label: tr('Scan receipt to prefill'),
      look: ButtonLook.ghost,
      onPressed: _scan,
    ),
    const SizedBox(height: 8),
    LabelledField(
      label: tr('What for'),
      child: _text(
        c,
        key: const Key('split-title'),
        controller: _title,
        hint: tr('e.g. Dinner at Naz Kitchen'),
      ),
    ),
    if (d.method == SplitMethod.equal)
      LabelledField(
        label: tr('Bill total ({cur})', {'cur': widget.state.currency}),
        child: _text(
          c,
          key: const Key('split-total'),
          controller: _total,
          money: true,
          hint: '0.00',
        ),
      ),
    _dateField(tr('Date'), d.date, const Key('split-date')),
    _paidBlock(c),
    const SizedBox(height: 10),
    DuitfulButton(
      key: const Key('split-next'),
      label: d.method == SplitMethod.item
          ? tr('Next: items and people')
          : tr('Next: who owes'),
      big: true,
      onPressed: _next,
    ),
  ];

  Widget _recap(DuitfulColors c, double total) {
    final title = d.title.isEmpty ? tr('This bill') : d.title;
    final money = total > 0 ? ' · ${formatRm((total * 100).round())}' : '';
    return Row(
      children: [
        Expanded(
          child: Text(
            '$title$money',
            key: const Key('split-recap'),
            style: DuitfulType.label(c, size: 14.4, weight: FontWeight.w600),
          ),
        ),
        TextButton(
          key: const Key('split-back'),
          onPressed: () => setState(() => d.step = 1),
          child: Text(tr('Change')),
        ),
      ],
    );
  }

  Widget _personRow(DuitfulColors c, int i, {required bool amount}) {
    final p = d.people[i];
    final name = _ctl(_names, p.key, p.name);
    final amt = _ctl(
      _amounts,
      p.key,
      p.amount > 0 ? p.amount.toStringAsFixed(2) : '',
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Semantics(
              label: tr('Person {n} name', {'n': i + 1}),
              child: _text(
                c,
                key: Key('split-person-name-$i'),
                controller: name,
                hint: tr('Name'),
                caps: TextCapitalization.words,
                onChanged: (v) => setState(() => p.name = v.trim()),
              ),
            ),
          ),
          if (amount) ...[
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: Semantics(
                label: tr('Person {n} amount', {'n': i + 1}),
                child: _text(
                  c,
                  key: Key('split-person-amount-$i'),
                  controller: amt,
                  money: true,
                  hint: '0.00',
                  onChanged: (v) => setState(() {
                    d.autoEqual = false;
                    p.amount = (_num(v) * 100).round() / 100;
                  }),
                ),
              ),
            ),
          ],
          IconButton(
            key: Key('split-person-remove-$i'),
            tooltip: tr('Remove person'),
            onPressed: d.people.length <= 1
                ? null
                : () => setState(() {
                    d.people.removeAt(i);
                    for (final it in d.items) {
                      it.who.remove(p.key);
                    }
                    d.applyAutoEqual();
                    _syncAmounts();
                  }),
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }

  List<Widget> _stepTwo(DuitfulColors c) {
    final item = d.method == SplitMethod.item;
    final calc = item ? d.calc() : null;
    final pick =
        item &&
        d.mode == SplitMode.split &&
        d.items.isNotEmpty &&
        splitPickAvailable(_book);
    return [
      _recap(c, item ? 0 : d.total),
      ..._meBlock(c),
      FieldLabel(tr('People')),
      for (var i = 0; i < d.people.length; i++) _personRow(c, i, amount: !item),
      Wrap(
        spacing: 8,
        children: [
          TextButton(
            key: const Key('split-person-add'),
            onPressed: () => setState(() {
              d.people.add(d.newPerson());
              d.applyAutoEqual();
              _syncAmounts();
            }),
            child: Text(tr('+ Add person')),
          ),
          if (!item)
            TextButton(
              key: const Key('split-equally'),
              onPressed: () => setState(() {
                d.splitEqually();
                _syncAmounts();
              }),
              child: Text(tr('Split equally')),
            ),
        ],
      ),
      if (item) ..._items(c, calc!),
      _hint(c, d.hint(), key: const Key('split-hint')),
      const SizedBox(height: 6),
      if (pick) ...[
        DuitfulButton(
          key: const Key('split-pick-start'),
          label: tr('Let everyone tick their own'),
          big: true,
          onPressed: _pickStart,
        ),
        _hint(
          c,
          tr(
            'One link for the group chat. Each person ticks what they had; '
            "their share comes back to you, and you send the requests when "
            "everyone's in.",
          ),
        ),
        const SizedBox(height: 8),
      ],
      DuitfulButton(
        key: const Key('split-save'),
        label: d.ctaLabel(),
        big: !pick,
        look: pick ? ButtonLook.ghost : ButtonLook.primary,
        onPressed: _save,
      ),
    ];
  }

  List<Widget> _items(DuitfulColors c, ItemCalc calc) {
    final chips = [
      (key: kSplitYouKey, label: tr('You')),
      for (var i = 0; i < d.people.length; i++)
        (
          key: d.people[i].key,
          label: d.people[i].name.isEmpty
              ? tr('Person {n}', {'n': i + 2})
              : d.people[i].name,
        ),
    ];
    return [
      FieldLabel(tr('Items')),
      if (d.items.isEmpty)
        _hint(
          c,
          tr(
            'Scan the receipt above, or add the items by hand. Everything stays editable — the scan only fills the rows in.',
          ),
        ),
      for (var j = 0; j < d.items.length; j++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: _text(
                      c,
                      key: Key('split-item-name-$j'),
                      controller: _ctl(
                        _itemNames,
                        d.items[j].key,
                        d.items[j].name,
                      ),
                      hint: tr('Item'),
                      onChanged: (v) =>
                          setState(() => d.items[j].name = v.trim()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: _text(
                      c,
                      key: Key('split-item-price-$j'),
                      controller: _ctl(
                        _itemPrices,
                        d.items[j].key,
                        d.items[j].price > 0
                            ? d.items[j].price.toStringAsFixed(2)
                            : '',
                      ),
                      money: true,
                      hint: '0.00',
                      onChanged: (v) => setState(
                        () => d.items[j].price = (_num(v) * 100).round() / 100,
                      ),
                    ),
                  ),
                  IconButton(
                    key: Key('split-item-remove-$j'),
                    tooltip: tr('Remove {name}', {
                      'name': d.items[j].name.isEmpty
                          ? tr('this item')
                          : d.items[j].name,
                    }),
                    onPressed: () => setState(() => d.items.removeAt(j)),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final ch in chips)
                    FilterChip(
                      key: Key('split-item-who-$j-${ch.key}'),
                      label: Text(ch.label),
                      selected: d.items[j].who.contains(ch.key),
                      onSelected: (on) => setState(() {
                        final who = d.items[j].who;
                        if (on) {
                          if (!who.contains(ch.key)) who.add(ch.key);
                        } else {
                          who.remove(ch.key);
                        }
                      }),
                    ),
                ],
              ),
            ],
          ),
        ),
      TextButton(
        key: const Key('split-item-add'),
        onPressed: () => setState(
          () => d.items.add(DraftItem(d.newKey('i'), who: [...d.keys])),
        ),
        child: Text(tr('+ Add item')),
      ),
      FieldLabel(tr('Service charge, tax & rounding')),
      _text(
        c,
        key: const Key('split-charges'),
        controller: _charges,
        money: true,
        hint: '0.00',
        onChanged: (v) =>
            setState(() => d.charges = (_num(v) * 100).round() / 100),
      ),
      const SizedBox(height: 6),
      _pills(c, [
        (
          label: tr('Split equally'),
          on: !d.proportional,
          tap: () => setState(() => d.proportional = false),
          key: 'split-charge-equal',
        ),
        (
          label: tr('In proportion to items'),
          on: d.proportional,
          tap: () => setState(() => d.proportional = true),
          key: 'split-charge-proportional',
        ),
      ]),
      const SizedBox(height: 8),
      for (var i = 0; i < calc.people.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      calc.people[i].you
                          ? tr('You')
                          : (calc.people[i].name.isEmpty
                                ? tr('Person {n}', {'n': i + 1})
                                : calc.people[i].name),
                      style: DuitfulType.body(c, size: 14.4),
                    ),
                    if (calc.people[i].includes.isNotEmpty)
                      Text(
                        calc.people[i].includes,
                        style: DuitfulType.label(c, size: 12, color: c.ink2),
                      ),
                  ],
                ),
              ),
              Text(
                formatRm((calc.people[i].amount * 100).round()),
                key: Key('split-share-$i'),
                style: DuitfulType.label(
                  c,
                  size: 14.4,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      Row(
        children: [
          Expanded(
            child: Text(
              tr('Bill total'),
              style: DuitfulType.label(c, size: 14.4, weight: FontWeight.w600),
            ),
          ),
          Text(
            formatRm((calc.total * 100).round()),
            key: const Key('split-item-total'),
            style: DuitfulType.label(c, size: 14.4, weight: FontWeight.w600),
          ),
        ],
      ),
    ];
  }

  List<Widget> _single(DuitfulColors c) {
    final p = d.people.first;
    final loan = d.mode == SplitMode.loan;
    return [
      ..._meBlock(c),
      LabelledField(
        label: tr('Who'),
        child: _text(
          c,
          key: const Key('split-who'),
          controller: _ctl(_names, p.key, p.name),
          hint: tr('Name'),
          caps: TextCapitalization.words,
        ),
      ),
      if (!loan)
        LabelledField(
          label: tr('What for'),
          child: _text(
            c,
            key: const Key('split-title'),
            controller: _title,
            hint: tr('Concert ticket'),
          ),
        ),
      LabelledField(
        label: tr('Amount ({cur})', {'cur': widget.state.currency}),
        child: _text(
          c,
          key: const Key('split-amount'),
          controller: _total,
          money: true,
          hint: '0.00',
        ),
      ),
      _dateField(
        loan ? tr('Date lent') : tr('Date'),
        d.date,
        const Key('split-date'),
      ),
      if (loan) ...[
        _dateField(
          tr('Due date (optional — reminds you, not them)'),
          d.dueDate,
          const Key('split-due'),
          due: true,
        ),
        LabelledField(
          label: tr('Note (optional)'),
          child: _text(
            c,
            key: const Key('split-note'),
            controller: _note,
            hint: tr('Until gaji day'),
          ),
        ),
        SwitchRow(
          key: const Key('split-log-expense'),
          label: tr('Log as an expense — the money left me today'),
          value: d.logExpense,
          onChanged: (v) => setState(() => d.logExpense = v),
        ),
      ],
      _hint(c, d.hint(), key: const Key('split-hint')),
      const SizedBox(height: 6),
      DuitfulButton(
        key: const Key('split-save'),
        label: d.ctaLabel(),
        big: true,
        onPressed: _save,
      ),
    ];
  }
}
