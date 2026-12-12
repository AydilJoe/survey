/// Bringing data back from the start screen (#lock-restore in
/// app/index.html): picking a CSV export, the "Welcome back." sheet
/// (#restore-dialog, showRestoreCelebration in app/pro.js) and, new here,
/// a passcode for the restored vault.
library;

import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/tab_bits.dart';
import '../widgets/glyphs.dart';

import '../add/sheet_parts.dart';
import '../data/state.dart';
import '../data/vault.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'lock_screen.dart' show PasscodeField;
import '../i18n.dart';

/// Asks for a file and returns its text, or null when none was picked.
typedef CsvPicker = Future<String?> Function();

/// The phone's own file picker; tests put their own in its place.
CsvPicker csvPicker = pickCsvWithSelector;

/// CSV files carry several types depending on the app that saved them
/// (Excel says vnd.ms-excel, a chat app often octet-stream), so the picker
/// lets them all through and the import says when one isn't an export.
XTypeGroup get _csvTypes => XTypeGroup(
  label: tr('CSV'),
  extensions: ['csv'],
  mimeTypes: [
    'text/csv',
    'text/comma-separated-values',
    'text/plain',
    'application/csv',
    'application/vnd.ms-excel',
    'application/octet-stream',
  ],
  uniformTypeIdentifiers: [
    'public.comma-separated-values-text',
    'public.plain-text',
    'public.data',
  ],
);

Future<String?> pickCsvWithSelector() async {
  final file = await openFile(acceptedTypeGroups: [_csvTypes]);
  if (file == null) return null;
  // A file saved from Excel may not be UTF-8: read what can be read and let
  // the import judge it.
  return utf8.decode(await file.readAsBytes(), allowMalformed: true);
}

/// The lines under "Welcome back.": up to three counts, else "Your
/// settings".
List<String> restoredStats(DuitfulState s) {
  int n(String k) => s.raw[k] is List ? (s.raw[k] as List).length : 0;
  String count(int v, String one, String many) =>
      trn(v, one, many, {'n': _group(v)});
  final entries = n('dailyExpenses');
  final monthly = n('income') + n('expenses');
  final debts = n('debts');
  final goals = n('savings');
  final out = [
    if (entries > 0) count(entries, '{n} entry', '{n} entries'),
    if (monthly > 0) count(monthly, '{n} monthly item', '{n} monthly items'),
    if (debts > 0) count(debts, '{n} debt', '{n} debts'),
    if (goals > 0) count(goals, '{n} savings goal', '{n} savings goals'),
  ];
  return out.isEmpty ? [tr('Your settings')] : out.take(3).toList();
}

String restoredFrom(String from) => switch (from) {
  'icloud' => 'iCloud',
  'drive' => 'Google Drive',
  _ => tr('your CSV'),
};

String get kLegacyCardsNote => tr(
  'This file is from an older version of Duitful, which didn\'t save which spends went on a credit card, so they count as cash here. If you charged spends to a card, update Duitful where you made this file, export again and import the new file.',
);

String get kNoPasscodeYet => tr(
  'It opens without a passcode for now: anyone holding this phone can see it.',
);

String _group(int v) {
  final s = v.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// Shows the welcome once after a restore.
Future<void> showWelcomeBack(BuildContext context, VaultController v) {
  final r = v.restored;
  v.restored = null;
  if (r == null) return Future.value();
  return showDuitfulSheet<void>(
    context,
    (_) => WelcomeBackSheet(vault: v, restored: r),
  );
}

class WelcomeBackSheet extends StatelessWidget {
  const WelcomeBackSheet({
    super.key,
    required this.vault,
    required this.restored,
  });

  final VaultController vault;
  final Restored restored;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return ListenableBuilder(
      listenable: vault,
      builder: (context, _) {
        final open = vault.isOpenVault;
        return SheetFrame(
          key: const Key('restore-sheet'),
          title: tr('Welcome back.'),
          titleColor: c.gain,
          closeKey: const Key('restore-close'),
          children: [
            Text(
              tr('Everything is back from {where}.', {
                'where': restoredFrom(restored.from),
              }),
              key: const Key('restore-sub'),
              style: DuitfulType.body(c, size: 15.5),
            ),
            const SizedBox(height: 10),
            for (final s in restoredStats(vault.state))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    uiIcon(
                      c,
                      Glyph.check,
                      Icons.check,
                      size: 16,
                      color: c.gain,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(s, style: DuitfulType.label(c, size: 14)),
                    ),
                  ],
                ),
              ),
            if (restored.legacyCards) ...[
              const SizedBox(height: 10),
              Text(
                kLegacyCardsNote,
                key: const Key('restore-legacy-cards'),
                style: DuitfulType.label(c, size: 13.1),
              ),
            ],
            if (open) ...[
              const SizedBox(height: 12),
              Text(
                kNoPasscodeYet,
                key: const Key('restore-no-passcode'),
                style: DuitfulType.label(c, size: 13.1),
              ),
              const SizedBox(height: 8),
              DuitfulButton(
                key: const Key('restore-set-passcode'),
                label: tr('Set a passcode'),
                look: ButtonLook.ghost,
                icon: const Icon(Icons.lock_outline),
                onPressed: () => showPasscodeSheet(context, vault),
              ),
            ],
            const SizedBox(height: 12),
            DuitfulButton(
              key: const Key('restore-done'),
              label: tr('Let\'s go'),
              big: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        );
      },
    );
  }
}

/// A passcode for a vault that opens without one.
Future<void> showPasscodeSheet(BuildContext context, VaultController v) =>
    showDuitfulSheet<void>(context, (_) => PasscodeSheet(vault: v));

class PasscodeSheet extends StatefulWidget {
  const PasscodeSheet({super.key, required this.vault});

  final VaultController vault;

  @override
  State<PasscodeSheet> createState() => _PasscodeSheetState();
}

class _PasscodeSheetState extends State<PasscodeSheet> {
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _pass.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final why = await widget.vault.setPasscode(_pass.text, _confirm.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = why;
    });
    if (why == null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      key: const Key('passcode-sheet'),
      title: tr('Set a passcode'),
      closeKey: const Key('passcode-close'),
      children: [
        Text(
          tr('Duitful will ask for it each time it opens.'),
          style: DuitfulType.label(c, size: 14),
        ),
        const SizedBox(height: 12),
        PasscodeField(
          key: const Key('passcode-new'),
          controller: _pass,
          label: tr('Passcode'),
          hint: tr('New passcode (min 4 digits)'),
          autofocus: true,
        ),
        const SizedBox(height: 9),
        PasscodeField(
          key: const Key('passcode-confirm'),
          controller: _confirm,
          label: tr('Confirm passcode'),
          hint: tr('Confirm'),
          onSubmitted: (_) => _save(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              key: const Key('passcode-error'),
              textAlign: TextAlign.center,
              style: DuitfulType.label(c, size: 14, color: c.warn),
            ),
          ),
        ],
        const SizedBox(height: 12),
        DuitfulButton(
          key: const Key('passcode-save'),
          label: tr('Save passcode'),
          big: true,
          busy: _busy,
          onPressed: _save,
        ),
      ],
    );
  }
}
