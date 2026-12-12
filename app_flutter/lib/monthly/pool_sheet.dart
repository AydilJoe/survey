// Add or edit a budget pool: the Budget Pools card's form (#form-budget-pool)
// as a sheet, with the same labels, colours and Pro gates. Saves through
// lib/data/pools.dart.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/tab_bits.dart';
import '../widgets/glyphs.dart';

import '../add/sheet_parts.dart';
import '../data/pools.dart';
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../i18n.dart';

/// Resolves with the saved pool's id (the vault is already changed), or
/// null. [name] fills a new pool's name (the "Start with" chips).
Future<String?> showPoolSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  String? editId,
  String name = '',
}) => showDuitfulSheet<String>(
  context,
  (_) => PoolSheet(state: state, now: now, editId: editId, name: name),
);

Color poolColor(String hex) {
  final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
  return v == null ? const Color(0xFF3F4747) : Color(0xFF000000 | v);
}

class PoolSheet extends StatefulWidget {
  const PoolSheet({
    super.key,
    required this.state,
    required this.now,
    this.editId,
    this.name = '',
  });

  final DuitfulState state;
  final DateTime now;

  /// The pool being edited; null adds one.
  final String? editId;
  final String name;

  @override
  State<PoolSheet> createState() => _PoolSheetState();
}

class _PoolSheetState extends State<PoolSheet> {
  Json get _st => widget.state.raw;
  bool get _editing => widget.editId != null;

  /// The month a "this month only" limit is for: today's, like the web.
  late final String _month = monthIso(widget.now);
  late final Json? _pool = _editing
      ? poolsOf(_st).where((p) => p['id'] == widget.editId).firstOrNull
      : null;
  late final PoolDraft _f = _pool == null
      ? PoolDraft(name: widget.name)
      : PoolDraft.of(_pool, _month);
  late final _c = {
    'name': TextEditingController(text: _f.name),
    'limit': TextEditingController(text: _f.limit),
    'override': TextEditingController(text: _f.override),
  };
  final _focus = {
    'name': FocusNode(),
    'limit': FocusNode(),
    'override': FocusNode(),
  };
  late bool _more = _f.moreOpen;
  Map<String, String> _errors = const {};

  bool get _pro => isPro(_st, widget.now.millisecondsSinceEpoch);

  /// Free with a pool already: the sheet says so before any typing.
  late String? _gate = _editing ? null : poolAddGate(_st, pro: _pro);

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

  void _save() {
    _f
      ..name = _c['name']!.text
      ..limit = _c['limit']!.text
      ..override = _c['override']!.text;
    final r = savePool(
      _st,
      _f,
      uid,
      editId: widget.editId,
      pro: _pro,
      month: _month,
    );
    switch (r) {
      case PoolSaved():
        Navigator.of(context).pop(r.id);
      case PoolGated():
        setState(() {
          _gate = r.reason;
          _errors = const {};
        });
      case PoolRefused():
        setState(() {
          _errors = r.errors;
          if (r.errors.containsKey('override')) _more = true;
        });
        final first = _c.keys.where(r.errors.containsKey).firstOrNull;
        if (first != null) _focus[first]!.requestFocus();
    }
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
      key: const Key('pool-sheet'),
      title: _editing
          ? tr('Edit {name}', {'name': _pool?['name'] ?? ''})
          : tr('New pool'),
      closeKey: const Key('pool-close'),
      children: [
        if (_gate != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              _gate!,
              key: const Key('pool-gate'),
              style: DuitfulType.label(c, color: c.warn),
            ),
          ),
        _text(
          'name',
          tr('Pool name'),
          hint: tr('e.g. Shopping'),
          autofocus: !_editing,
        ),
        _text('limit', '${tr('Monthly limit (')}$cur)', money: true),
        FieldLabel(tr('Color')),
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Wrap(
            spacing: 4,
            children: [
              for (final (i, hex) in kPoolColors.indexed)
                _Swatch(
                  key: Key('pool-color-$i'),
                  color: poolColor(hex),
                  label: tr('Colour {n}', {'n': i + 1}),
                  selected: _f.color == hex,
                  onTap: () => setState(() => _f.color = hex),
                ),
            ],
          ),
        ),
        MoreToggle(
          key: const Key('pool-more'),
          open: _more,
          label: tr('More'),
          onTap: () => setState(() => _more = !_more),
        ),
        if (_more) ...[
          SwitchRow(
            key: const Key('pool-rollover'),
            label: tr('Roll over unspent next month'),
            value: _f.rollover,
            onChanged: (v) => setState(() => _f.rollover = v),
          ),
          _text(
            'override',
            tr('Limit for {month} only', {'month': monthLabel(_month)}),
            money: true,
            helper: tr('Leave empty to use the monthly limit.'),
          ),
        ],
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('pool-save'),
          label: tr('Save pool'),
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }

  Widget _text(
    String k,
    String label, {
    String? hint,
    String? helper,
    bool money = false,
    bool autofocus = false,
  }) {
    final c = DuitfulColors.of(context);
    final last = k == 'override' || (k == 'limit' && !_more);
    return LabelledField(
      label: label,
      child: TextField(
        key: Key('pool-$k'),
        controller: _c[k],
        focusNode: _focus[k],
        autofocus: autofocus,
        keyboardType: money
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        inputFormatters: money
            ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
            : null,
        textCapitalization: money
            ? TextCapitalization.none
            : TextCapitalization.sentences,
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        onSubmitted: last ? (_) => _save() : null,
        onChanged: (_) => _clear(k),
        style: DuitfulType.body(c, size: 15.2),
        decoration: fieldBox(c, hint: hint, error: _errors[k]).copyWith(
          errorMaxLines: 3,
          helperText: helper,
          helperMaxLines: 2,
          helperStyle: DuitfulType.label(c, size: 12.5),
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    super.key,
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? c.text : Colors.transparent,
                  width: 2.5,
                ),
              ),
              child: selected
                  ? uiIcon(
                      c,
                      Glyph.check,
                      Icons.check,
                      size: 16,
                      color: Colors.white,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
