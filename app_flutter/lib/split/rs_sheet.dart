// The recurring split setup sheet (#rs-dialog, rsRenderForm in
// app/split-recurring.js): name, fixed or changing amount, due day, people
// (equal / fixed RM / weighted), first month or "changes start", an
// optional end month, and a live preview of everyone's share.
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/money_out.dart' show Choice;
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../i18n.dart';
import '../pro/paywall_sheet.dart' show openPaywall;
import '../pro/pro.dart' show PaywallFeature;
import '../shell/bottom_bar.dart' show Pressable;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'split_core.dart';
import 'split_recurring.dart';

/// rsOpenNew / rsOpenEdit. Resolves with the toast to show, or null.
Future<String?> showRsSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  String id = '',
}) async {
  final r = RsBook(SplitBook(state, now: now));
  final pro = isPro(state.raw, now.millisecondsSinceEpoch);
  if (id.isEmpty && !r.canAdd(pro: pro)) {
    await openPaywall(context, PaywallFeature.recurringSplits);
    return null;
  }
  final out = await showDuitfulSheet<Object>(
    context,
    (_) => RsSheet(state: state, now: now, id: id),
  );
  if (out == 'limit' && context.mounted) {
    await openPaywall(context, PaywallFeature.recurringSplits);
    return null;
  }
  return out is String ? out : null;
}

/// The free count line (freeCountText("recurring")), null with Pro.
String? rsFreeCount(DuitfulState state, DateTime now) {
  if (isPro(state.raw, now.millisecondsSinceEpoch)) return null;
  final used = RsBook(SplitBook(state, now: now)).activeCount;
  const l = kFreeRecurringSplits;
  return used > l
      ? tr(
          '{u} recurring splits · Free starts up to {l}. Yours keep running.',
          {'u': used, 'l': l},
        )
      : tr('{u} of {l} free recurring split used', {'u': used, 'l': l});
}

class RsSheet extends StatefulWidget {
  const RsSheet({
    super.key,
    required this.state,
    required this.now,
    this.id = '',
  });
  final DuitfulState state;
  final DateTime now;
  final String id;

  @override
  State<RsSheet> createState() => _RsSheetState();
}

class _RsSheetState extends State<RsSheet> {
  late final RsBook _r = RsBook(SplitBook(widget.state, now: widget.now));
  late final RsInput f;
  final _name = TextEditingController();
  final _total = TextEditingController();
  final _due = TextEditingController();
  final _meW = TextEditingController();
  final List<TextEditingController> _pName = [];
  final List<TextEditingController> _pVal = [];
  String? _error;

  Json? get _rs => widget.id.isEmpty ? null : _r.find(widget.id);

  @override
  void initState() {
    super.initState();
    final rs = _rs;
    final cur = _r.thisMonth;
    if (rs == null) {
      f = RsInput(
        from: widget.now.day > 1 ? shiftMonth(cur, 1) : cur,
        pro: isPro(widget.state.raw, widget.now.millisecondsSinceEpoch),
      );
    } else {
      final choices = _r.fromChoices(rs);
      final from = choices.isNotEmpty ? choices.first : shiftMonth(cur, 1);
      final plan = _r.planFor(rs, from);
      f = RsInput(
        id: '${rs['id']}',
        name: '${rs['name']}',
        variable: rs['variable'] == true,
        total: (plan['total'] as num).toDouble(),
        dueDay: (rs['dueDay'] as num).toInt(),
        mode: '${plan['mode']}',
        meWeight: ((plan['me'] as Map)['w'] as num).toDouble(),
        people: [
          for (final p in plan['people'] as List)
            RsPersonInput(
              id: '${p['id']}',
              name: '${p['name']}',
              w: (p['w'] as num).toDouble(),
              a: (p['a'] as num).toDouble(),
            ),
        ],
        from: from,
        endMonth: '${rs['endMonth'] ?? ''}',
      );
    }
    _name.text = f.name;
    _total.text = f.total > 0 ? f.total.toStringAsFixed(2) : '';
    _due.text = '${f.dueDay}';
    _meW.text = _num(f.meWeight);
    for (final p in f.people) {
      _addControllers(p);
    }
  }

  String _num(double v) => v == v.truncateToDouble() ? '${v.toInt()}' : '$v';

  void _addControllers(RsPersonInput p) {
    _pName.add(TextEditingController(text: p.name));
    _pVal.add(
      TextEditingController(
        text: f.mode == 'fixed'
            ? (p.a > 0 ? p.a.toStringAsFixed(2) : '')
            : _num(p.w),
      ),
    );
  }

  @override
  void dispose() {
    for (final c in [_name, _total, _due, _meW, ..._pName, ..._pVal]) {
      c.dispose();
    }
    super.dispose();
  }

  double _parse(String t) => double.tryParse(t.trim().replaceAll(',', '')) ?? 0;

  /// rsSyncForm: what is on screen back into the form.
  void _sync() {
    f.name = _name.text;
    f.total = _parse(_total.text);
    f.dueDay = int.tryParse(_due.text.trim()) ?? 1;
    f.meWeight = _parse(_meW.text) > 0 ? _parse(_meW.text) : 1;
    for (var i = 0; i < f.people.length; i++) {
      f.people[i].name = _pName[i].text;
      final v = _parse(_pVal[i].text);
      if (f.mode == 'fixed') {
        f.people[i].a = v;
      } else if (f.mode == 'weight') {
        f.people[i].w = v > 0 ? v : 1;
      }
    }
  }

  void _setMode(String mode) {
    _sync();
    setState(() {
      f.mode = mode;
      for (var i = 0; i < f.people.length; i++) {
        final p = f.people[i];
        _pVal[i].text = mode == 'fixed'
            ? (p.a > 0 ? p.a.toStringAsFixed(2) : '')
            : _num(p.w);
      }
    });
  }

  /// rsPreviewText.
  String _preview() {
    final named = [
      for (final p in f.people)
        if (p.name.trim().isNotEmpty) p,
    ];
    if (!(f.total > 0) || named.isEmpty) {
      return f.variable
          ? tr('Shares are worked out each month from the amount you add.')
          : '';
    }
    final plan = {
      'mode': f.mode,
      'me': {'w': f.meWeight},
      'people': [
        for (var i = 0; i < named.length; i++)
          {
            'id': 'p$i',
            'name': named[i].name.trim(),
            'w': named[i].w,
            'a': named[i].a,
          },
      ],
    };
    final sh = rsShares(plan, f.total);
    if (sh.over) return tr('Their fixed shares are more than the bill.');
    return [
      tr('You {a}', {'a': rm(sh.mine)}),
      for (final o in sh.others) '${o.name} ${rm(o.a)}',
    ].join(' · ');
  }

  void _save() {
    _sync();
    final res = _r.save(f);
    if (res.error == 'limit') {
      Navigator.of(context).pop('limit');
      return;
    }
    if (res.error != null) {
      setState(() => _error = rsErrorText(res.error!));
      return;
    }
    Navigator.of(context).pop(
      f.id.isNotEmpty
          ? tr('Saved · past months keep their figures')
          : tr("{name} added · it shows on Home when it's due", {
              'name': res.rs!['name'],
            }),
    );
  }

  Widget _pills(
    DuitfulColors c,
    List<({String label, bool on, VoidCallback tap, String key})> items,
  ) => Row(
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
              child: Container(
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
                        : c.border,
                  ),
                ),
                child: Text(
                  items[i].label,
                  textAlign: TextAlign.center,
                  style: DuitfulType.label(
                    c,
                    size: 13.6,
                    weight: items[i].on ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ],
  );

  Widget _field(
    DuitfulColors c,
    String key,
    TextEditingController ctl, {
    String? hint,
    bool money = false,
    bool whole = false,
    String? semantic,
  }) => Semantics(
    label: semantic,
    child: TextField(
      key: Key(key),
      controller: ctl,
      keyboardType: whole
          ? TextInputType.number
          : money
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      onChanged: (_) => setState(() {
        _sync();
        _error = null;
      }),
      decoration: fieldBox(c, hint: hint),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final cur = widget.state.currency;
    final edit = f.id.isNotEmpty;
    final fromChoices = edit
        ? _r.fromChoices(_rs)
        : [_r.thisMonth, shiftMonth(_r.thisMonth, 1)];
    final ends = [for (var i = 0; i < 36; i++) shiftMonth(f.from, i)];
    final free = edit ? null : rsFreeCount(widget.state, widget.now);
    final preview = _preview();
    return SheetFrame(
      key: const Key('rs-sheet'),
      title: edit ? tr('Change recurring split') : tr('New recurring split'),
      closeKey: const Key('rs-close'),
      children: [
        LabelledField(
          label: tr('Name'),
          child: _field(c, 'rs-name', _name, hint: tr('e.g. Rent')),
        ),
        _pills(c, [
          (
            label: tr('Fixed amount'),
            on: !f.variable,
            tap: () => setState(() => f.variable = false),
            key: 'rs-kind-fixed',
          ),
          (
            label: tr('Amount changes'),
            on: f.variable,
            tap: () => setState(() => f.variable = true),
            key: 'rs-kind-variable',
          ),
        ]),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: LabelledField(
                label: f.variable
                    ? tr('Usual total ({c})', {'c': cur})
                    : tr('Total ({c})', {'c': cur}),
                child: _field(c, 'rs-total', _total, hint: '0.00', money: true),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LabelledField(
                label: tr('Due day'),
                child: _field(c, 'rs-due', _due, whole: true),
              ),
            ),
          ],
        ),
        FieldLabel(tr('People')),
        _pills(c, [
          (
            label: tr('Equal'),
            on: f.mode == 'equal',
            tap: () => _setMode('equal'),
            key: 'rs-mode-equal',
          ),
          (
            label: tr('Fixed RM'),
            on: f.mode == 'fixed',
            tap: () => _setMode('fixed'),
            key: 'rs-mode-fixed',
          ),
          (
            label: tr('Weighted'),
            on: f.mode == 'weight',
            tap: () => _setMode('weight'),
            key: 'rs-mode-weight',
          ),
        ]),
        const SizedBox(height: 8),
        if (f.mode == 'weight')
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr('You'),
                    style: DuitfulType.label(c, size: 14.4),
                  ),
                ),
                SizedBox(
                  width: 96,
                  child: _field(
                    c,
                    'rs-me-w',
                    _meW,
                    money: true,
                    semantic: tr('Your share'),
                  ),
                ),
                const SizedBox(width: 48),
              ],
            ),
          ),
        for (var i = 0; i < f.people.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: _field(
                    c,
                    'rs-person-name-$i',
                    _pName[i],
                    hint: tr('Name'),
                    semantic: tr('Person {n} name', {'n': i + 1}),
                  ),
                ),
                if (f.mode != 'equal') ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 96,
                    child: _field(
                      c,
                      'rs-person-val-$i',
                      _pVal[i],
                      hint: f.mode == 'fixed' ? '0.00' : '1',
                      money: true,
                      semantic: f.mode == 'fixed'
                          ? tr('Person {n} amount', {'n': i + 1})
                          : tr('Person {n} share', {'n': i + 1}),
                    ),
                  ),
                ],
                IconButton(
                  key: Key('rs-person-remove-$i'),
                  tooltip: tr('Remove person'),
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => setState(() {
                    _sync();
                    f.people.removeAt(i);
                    _pName.removeAt(i).dispose();
                    _pVal.removeAt(i).dispose();
                    if (f.people.isEmpty) {
                      f.people.add(RsPersonInput());
                      _addControllers(f.people.first);
                    }
                  }),
                ),
              ],
            ),
          ),
        if (f.people.length < kRsPeopleMax)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('rs-person-add'),
              onPressed: () => setState(() {
                _sync();
                final p = RsPersonInput();
                f.people.add(p);
                _addControllers(p);
              }),
              child: Text(tr('+ Add person')),
            ),
          ),
        if (preview.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              preview,
              key: const Key('rs-preview'),
              style: DuitfulType.label(c, size: 13.2, color: c.ink2),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: LabelledField(
                label: edit ? tr('Changes start') : tr('First month'),
                child: ChoiceField(
                  key: const Key('rs-from'),
                  value: f.from,
                  options: [
                    for (final m in fromChoices) Choice(m, monthLabel(m)),
                  ],
                  onChanged: (v) => setState(() => f.from = v),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LabelledField(
                label: tr('Ends (optional)'),
                child: ChoiceField(
                  key: const Key('rs-end'),
                  value: f.endMonth,
                  options: [
                    Choice('', tr('None')),
                    if (f.endMonth.isNotEmpty && !ends.contains(f.endMonth))
                      Choice(f.endMonth, monthLabel(f.endMonth)),
                    for (final m in ends) Choice(m, monthLabel(m)),
                  ],
                  onChanged: (v) => setState(() {
                    f.endMonth = v;
                    _error = null;
                  }),
                ),
              ),
            ),
          ],
        ),
        if (free != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              free,
              key: const Key('rs-free-count'),
              style: DuitfulType.label(c, size: 13, color: c.ink2),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const Key('rs-error'),
                style: DuitfulType.label(c, size: 13.6, color: c.warn),
              ),
            ),
          ),
        DuitfulButton(
          key: const Key('rs-save'),
          label: edit ? tr('Save changes') : tr('Save'),
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }
}
