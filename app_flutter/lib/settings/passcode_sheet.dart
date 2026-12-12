/// askPasscode (app/script.js): one sheet for every passcode question in
/// Settings — the current code, a new one with its confirm, or the word
/// DELETE when the vault has no passcode.
library;

import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/vault.dart';
import '../lock/lock_screen.dart' show PasscodeField;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../i18n.dart';

/// The answer, or null when the sheet was closed.
Future<String?> askPasscode(
  BuildContext context, {
  required String title,
  required String label,
  String? note,
  String ok = 'Continue',
  bool danger = false,
  bool isNew = false,
  bool text = false,
  String? notSameAs,
  String wrong = 'Wrong passcode.',
  Future<bool> Function(String)? check,
}) => showDuitfulSheet<String>(
  context,
  (_) => _PasscodeSheet(
    title: title,
    label: label,
    note: note,
    ok: ok,
    danger: danger,
    isNew: isNew,
    text: text,
    notSameAs: notSameAs,
    wrong: wrong,
    check: check,
  ),
);

class _PasscodeSheet extends StatefulWidget {
  const _PasscodeSheet({
    required this.title,
    required this.label,
    required this.note,
    required this.ok,
    required this.danger,
    required this.isNew,
    required this.text,
    required this.notSameAs,
    required this.wrong,
    required this.check,
  });

  final String title;
  final String label;
  final String? note;
  final String ok;
  final bool danger;
  final bool isNew;
  final bool text;
  final String? notSameAs;
  final String wrong;
  final Future<bool> Function(String)? check;

  @override
  State<_PasscodeSheet> createState() => _PasscodeSheetState();
}

class _PasscodeSheetState extends State<_PasscodeSheet> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  final _bFocus = FocusNode();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    _bFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final v = _a.text.trim();
    if (widget.isNew) {
      final why = VaultController.passcodeProblem(v, _b.text);
      if (why != null) return setState(() => _error = why);
      if (v == widget.notSameAs) {
        return setState(() => _error = tr('Pick a different passcode.'));
      }
    } else if (v.isEmpty) {
      return;
    }
    final check = widget.check;
    if (check != null) {
      setState(() => _busy = true);
      final good = await check(v);
      if (!mounted) return;
      if (!good) {
        return setState(() {
          _busy = false;
          _error = tr(widget.wrong);
          _a.clear();
        });
      }
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      title: widget.title,
      closeKey: const Key('passcode-close'),
      children: [
        if (widget.note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(widget.note!, style: DuitfulType.label(c, size: 14)),
          ),
        if (widget.text)
          TextField(
            key: const Key('passcode-a'),
            controller: _a,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(labelText: widget.label),
            onSubmitted: (_) => _submit(),
          )
        else
          PasscodeField(
            key: const Key('passcode-a'),
            controller: _a,
            label: widget.label,
            hint: widget.label,
            autofocus: true,
            onSubmitted: widget.isNew
                ? (_) => _bFocus.requestFocus()
                : (_) => _submit(),
          ),
        if (widget.isNew) ...[
          const SizedBox(height: 10),
          PasscodeField(
            key: const Key('passcode-b'),
            controller: _b,
            focusNode: _bFocus,
            label: tr('Confirm passcode'),
            hint: tr('Confirm passcode'),
            onSubmitted: (_) => _submit(),
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const Key('passcode-error'),
                style: DuitfulType.label(c, size: 13, color: c.danger),
              ),
            ),
          ),
        const SizedBox(height: 16),
        DuitfulButton(
          key: const Key('passcode-ok'),
          label: widget.ok,
          busy: _busy,
          look: widget.danger ? ButtonLook.danger : ButtonLook.primary,
          onPressed: _submit,
        ),
      ],
    );
  }
}
