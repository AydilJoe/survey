// Add or edit a savings goal: the Goals card's Add form (#form-saving) and
// the edit dialog's goal fields as one sheet, with the same labels and the
// same limits. Saves through lib/data/goals.dart.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/goals.dart';
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../i18n.dart';

/// Resolves with the save (the vault is already changed), or null.
Future<GoalSaved?> showGoalSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  String? editId,
}) => showDuitfulSheet<GoalSaved>(
  context,
  (_) => GoalSheet(state: state, now: now, editId: editId),
);

class GoalSheet extends StatefulWidget {
  const GoalSheet({
    super.key,
    required this.state,
    required this.now,
    this.editId,
  });

  final DuitfulState state;
  final DateTime now;

  /// The goal being edited; null adds one.
  final String? editId;

  @override
  State<GoalSheet> createState() => _GoalSheetState();
}

class _GoalSheetState extends State<GoalSheet> {
  Json get _st => widget.state.raw;
  bool get _editing => widget.editId != null;
  late final Json? _goal = _editing
      ? (_st['savings'] as List)
            .cast<Map>()
            .where((g) => g['id'] == widget.editId)
            .firstOrNull
            ?.cast<String, Object?>()
      : null;
  late final GoalDraft _f = _goal == null ? GoalDraft() : GoalDraft.of(_goal);
  late final _c = {
    'name': TextEditingController(text: _f.name),
    'target': TextEditingController(text: _f.target),
    'current': TextEditingController(text: _f.current),
  };
  final _focus = {
    'name': FocusNode(),
    'target': FocusNode(),
    'current': FocusNode(),
  };
  Map<String, String> _errors = const {};

  bool get _pro => isPro(_st, widget.now.millisecondsSinceEpoch);

  /// At the free limit the sheet says so before any typing.
  late String? _gate = _editing ? null : goalGate(_st, pro: _pro);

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
      ..target = _c['target']!.text
      ..current = _c['current']!.text;
    final r = _editing
        ? editGoal(_st, widget.editId!, _f)
        : addGoal(_st, _f, uid, pro: _pro);
    switch (r) {
      case GoalSaved():
        Navigator.of(context).pop(r);
      case GoalGated():
        setState(() {
          _gate = r.reason;
          _errors = const {};
        });
      case GoalRefused():
        setState(() => _errors = r.errors);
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
      key: const Key('goal-sheet'),
      title: _editing ? tr('Edit savings goal') : tr('Add a savings goal'),
      closeKey: const Key('goal-close'),
      children: [
        if (_gate != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              _gate!,
              key: const Key('goal-gate'),
              style: DuitfulType.label(c, color: c.warn),
            ),
          ),
        _text(
          'name',
          tr('What are you saving for?'),
          hint: tr('Emergency fund, Umrah, new phone…'),
          autofocus: !_editing,
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _text('target', '${tr('Target (')}$cur)', money: true),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _text(
                'current',
                '${tr('Saved so far')} ($cur)',
                money: true,
                hint: '0',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('goal-save'),
          label: _editing ? 'Save' : tr('Add goal'),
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
    bool money = false,
    bool autofocus = false,
  }) {
    final c = DuitfulColors.of(context);
    return LabelledField(
      label: label,
      child: TextField(
        key: Key('goal-$k'),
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
        textInputAction: k == 'current'
            ? TextInputAction.done
            : TextInputAction.next,
        onSubmitted: k == 'current' ? (_) => _save() : null,
        onChanged: (_) => _clear(k),
        style: DuitfulType.body(c, size: 15.2),
        decoration: fieldBox(
          c,
          hint: hint,
          error: _errors[k],
        ).copyWith(errorMaxLines: 3),
      ),
    );
  }
}
