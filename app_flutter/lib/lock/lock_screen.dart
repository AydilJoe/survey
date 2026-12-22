/// The lock screen (#lock in app/index.html): the splash look, then first
/// open (Get started / Set a passcode), the passcode fields, fingerprint /
/// face unlock and "Forgot passcode?".
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'dart:convert';

import '../add/sheet_parts.dart' show showDuitfulSheet, SheetFrame;
import '../backup/cloud_backup.dart' show CloudTransport;
import '../data/vault.dart';
import '../data/vault_crypto.dart' show VaultRecord;
import '../haptics.dart';
import '../settings/passcode_sheet.dart' show askPasscode;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../widgets/motion.dart';
import 'restore.dart';
import '../i18n.dart';
import '../usage/usage.dart' show track;

class LockScreen extends StatefulWidget {
  const LockScreen({super.key, required this.vault});

  final VaultController vault;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  final _passFocus = FocusNode();
  bool _busy = false;
  bool _skipBusy = false;
  bool _restoreBusy = false;
  bool _cloudBusy = false;
  String? _pickError;
  bool _bioTried = false;
  LockMode? _lastMode;

  /// Refused passcodes: each one shakes the field.
  int _refused = 0;

  VaultController get v => widget.vault;

  @override
  void initState() {
    super.initState();
    v.addListener(_changed);
    _changed();
  }

  @override
  void didUpdateWidget(LockScreen old) {
    super.didUpdateWidget(old);
    if (old.vault != v) {
      old.vault.removeListener(_changed);
      v.addListener(_changed);
    }
  }

  @override
  void dispose() {
    v.removeListener(_changed);
    _pass.dispose();
    _confirm.dispose();
    _passFocus.dispose();
    super.dispose();
  }

  /// Each new presentation clears the fields and earns one automatic scan
  /// (maybeAutoBiometric).
  void _changed() {
    if (v.mode != _lastMode) {
      _lastMode = v.mode;
      _pass.clear();
      _confirm.clear();
      _bioTried = false;
      if (v.mode == LockMode.unlock && v.biometricOn) {
        scheduleMicrotask(() async {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          if (!mounted || _bioTried || v.mode != LockMode.unlock) return;
          if (!v.biometricOn) return;
          _bioTried = true;
          await v.biometricUnlock();
        });
      }
    }
    if (mounted) setState(() {});
  }

  bool get _choosing => v.mode == LockMode.setup && !v.wantsPasscode;
  bool get _showForm =>
      v.mode == LockMode.unlock || (v.mode == LockMode.setup && !_choosing);

  Future<void> _work(Future<void> Function() fn, {bool skip = false}) async {
    if (_busy || _skipBusy) return;
    setState(() => skip ? _skipBusy = true : _busy = true);
    try {
      await fn();
    } finally {
      if (mounted) setState(() => skip ? _skipBusy = false : _busy = false);
    }
  }

  Future<void> _submit() async {
    final pass = _pass.text;
    if (pass.isEmpty) return;
    await _work(() async {
      if (v.mode == LockMode.unlock) {
        await v.unlock(pass);
        if (mounted && v.mode == LockMode.unlock && v.error != null) {
          Haptics.medium();
          setState(() => _refused++);
        }
      } else {
        await v.setup(pass, _confirm.text);
      }
    });
  }

  Future<void> _startOpen() => _work(
    () => v.setup(kOpenPasscode, kOpenPasscode, open: true),
    skip: true,
  );

  /// "Restore from a CSV file": the file's data in a new vault.
  Future<void> _restoreCsv() async {
    if (_busy || _skipBusy || _restoreBusy) return;
    setState(() => _pickError = null);
    String? text;
    try {
      text = await csvPicker();
    } catch (_) {
      if (mounted) setState(() => _pickError = tr("Couldn't open that file."));
      return;
    }
    if (text == null || !mounted) return;
    setState(() => _restoreBusy = true);
    try {
      await v.restoreCsv(text);
    } finally {
      if (mounted) setState(() => _restoreBusy = false);
    }
  }

  /// The backups this build can reach (iCloud on iPhone, Google Drive).
  List<CloudTransport> get _clouds => [
    for (final t in v.cloud?.transports ?? const <CloudTransport>[])
      if (t.configured) t,
  ];

  /// "Restore from backup": one place goes straight there, two ask.
  Future<void> _restoreCloud() async {
    if (_busy || _skipBusy || _restoreBusy || _cloudBusy) return;
    final list = _clouds;
    if (list.isEmpty) return;
    final t = list.length == 1
        ? list.single
        : await showDuitfulSheet<CloudTransport>(
            context,
            (ctx) => SheetFrame(
              key: const Key('restore-pick'),
              title: tr('Restore from'),
              closeKey: const Key('restore-pick-close'),
              children: [
                for (final x in list)
                  Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      key: Key('restore-from-${x.id}'),
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        x.id == 'icloud'
                            ? Icons.cloud_outlined
                            : Icons.add_to_drive_outlined,
                      ),
                      title: Text(x.name),
                      onTap: () => Navigator.of(ctx).pop(x),
                    ),
                  ),
              ],
            ),
          );
    if (t == null || !mounted) return;
    await _fromCloud(t);
  }

  void _err(String text) {
    if (mounted) setState(() => _pickError = text);
  }

  /// openLockCloudPick → handleRestoreFromDrive.
  Future<void> _fromCloud(CloudTransport t) async {
    final icloud = t.id == 'icloud';
    setState(() {
      _cloudBusy = true;
      _pickError = null;
    });
    try {
      if (!t.signedIn) {
        if (icloud) {
          await t.refresh();
        } else {
          await t.signIn();
        }
      }
      if (!t.signedIn) {
        if (icloud) _err(tr('Sign in to iCloud in the Settings app first.'));
        return;
      }
      final raw = await t.download();
      final rec = raw == null ? null : VaultRecord.tryParse(jsonEncode(raw));
      if (rec == null) {
        _err(
          icloud
              ? tr('No Duitful backup found in this iCloud account.')
              : tr('No backup found in this Google account.'),
        );
        return;
      }
      // A backup made without a passcode opens by itself.
      if (await v.restoreBackup(rec, t.id)) return;
      if (!mounted) return;
      setState(() => _cloudBusy = false);
      await askPasscode(
        context,
        title: tr('Restore from {where}', {'where': t.name}),
        label: tr('Passcode used on other device'),
        note: tr('Enter the passcode you used on the other device.'),
        ok: tr('Restore'),
        wrong: 'Wrong passcode for that backup.',
        check: (p) => v.restoreBackup(rec, t.id, passcode: p),
      );
    } catch (e) {
      final why = '$e'.startsWith('Exception: ') ? '$e'.substring(11) : '$e';
      _err(
        '${icloud ? tr("Couldn't reach iCloud:") : tr('Google sign-in failed:')} $why',
      );
    } finally {
      if (mounted) setState(() => _cloudBusy = false);
    }
  }

  Future<void> _forgot() async {
    if (!await duitfulConfirm(
      context,
      tr('Reset will permanently delete all encrypted data. Continue?'),
      ok: tr('Reset'),
      danger: true,
    )) {
      return;
    }
    if (!mounted) return;
    if (!await duitfulConfirm(
      context,
      tr('Really sure? This cannot be undone.'),
      ok: tr('Delete everything'),
      danger: true,
    )) {
      return;
    }
    await v.resetAndWipe();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final splash = v.mode == LockMode.loading || v.mode == LockMode.opening;
    final setup = v.mode == LockMode.setup;
    return Scaffold(
      key: const Key('lock'),
      backgroundColor: c.stage,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Brand(busy: splash),
                  if (_choosing) ...[
                    const SizedBox(height: 18),
                    const _Welcome(),
                  ],
                  if (!splash) const SizedBox(height: 18),
                  if (v.movedFromOldApp && v.mode == LockMode.unlock) ...[
                    Text(
                      tr(
                        'Your Duitful data from the previous version is here. '
                        'Unlock it with the same passcode.',
                      ),
                      key: const Key('lock-moved'),
                      textAlign: TextAlign.center,
                      style: DuitfulType.body(c, size: 14.4),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (_showForm) ..._form(c, setup),
                  if (v.biometricOn && v.mode == LockMode.unlock) ...[
                    const SizedBox(height: 10),
                    DuitfulButton(
                      key: const Key('lock-biometric'),
                      label: tr('Unlock with fingerprint / face'),
                      look: ButtonLook.ghost,
                      icon: const Icon(Icons.fingerprint),
                      onPressed: () => v.biometricUnlock(),
                    ),
                  ],
                  if (setup) ...[
                    const SizedBox(height: 10),
                    DuitfulButton(
                      key: const Key('start-open'),
                      label: _choosing
                          ? tr('Get started')
                          : tr('Skip, no passcode'),
                      look: _choosing ? ButtonLook.primary : ButtonLook.ghost,
                      big: _choosing,
                      busy: _skipBusy,
                      onPressed: () {
                        track('start_choice', {'choice': 'start'});
                        _startOpen();
                      },
                    ),
                    if (_choosing) ...[
                      const SizedBox(height: 8),
                      DuitfulButton(
                        key: const Key('start-passcode'),
                        label: tr('Set a passcode'),
                        look: ButtonLook.ghost,
                        big: true,
                        onPressed: () {
                          track('start_choice', {'choice': 'passcode'});
                          v.chooseSetPasscode();
                          _passFocus.requestFocus();
                        },
                      ),
                    ],
                  ],
                  if (setup) ...[
                    const SizedBox(height: 16),
                    const _Or(),
                    const SizedBox(height: 10),
                    if (_clouds.isNotEmpty) ...[
                      DuitfulButton(
                        key: const Key('restore-cloud'),
                        label: tr('Restore from backup'),
                        look: ButtonLook.ghost,
                        icon: const Icon(Icons.cloud_download_outlined),
                        busy: _cloudBusy,
                        onPressed: () {
                          track('start_choice', {'choice': 'restore_cloud'});
                          _restoreCloud();
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                    DuitfulButton(
                      key: const Key('restore-csv'),
                      label: tr('Restore from a CSV file'),
                      look: ButtonLook.ghost,
                      icon: const Icon(Icons.description_outlined),
                      busy: _restoreBusy,
                      onPressed: () {
                        track('start_choice', {'choice': 'restore_csv'});
                        _restoreCsv();
                      },
                    ),
                  ],
                  if ((v.error ?? _pickError) != null) ...[
                    const SizedBox(height: 10),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        (v.error ?? _pickError)!,
                        key: const Key('lock-error'),
                        textAlign: TextAlign.center,
                        style: DuitfulType.label(c, size: 14, color: c.warn),
                      ),
                    ),
                  ],
                  if (v.mode == LockMode.unlock) ...[
                    const SizedBox(height: 14),
                    TextButton(
                      key: const Key('lock-forgot'),
                      onPressed: _forgot,
                      child: Text(
                        tr('Forgot passcode? Reset and wipe data'),
                        style: DuitfulType.label(c, size: 13.1),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _form(DuitfulColors c, bool setup) => [
    Text(
      setup ? tr('Pick a passcode.') : tr('Enter your passcode'),
      key: const Key('lock-sub'),
      style: DuitfulType.label(c, size: 12.5).copyWith(letterSpacing: 0.25),
    ),
    const SizedBox(height: 10),
    Shake(
      count: _refused,
      child: PasscodeField(
        key: const Key('lock-input'),
        controller: _pass,
        focusNode: _passFocus,
        label: tr('Passcode'),
        hint: setup ? tr('New passcode (min 4 digits)') : 'Passcode',
        autofocus: v.mode == LockMode.unlock,
        onSubmitted: setup ? null : (_) => _submit(),
      ),
    ),
    if (setup) ...[
      const SizedBox(height: 9),
      PasscodeField(
        key: const Key('lock-confirm'),
        controller: _confirm,
        label: tr('Confirm passcode'),
        hint: tr('Confirm'),
        onSubmitted: (_) => _submit(),
      ),
    ],
    const SizedBox(height: 9),
    DuitfulButton(
      key: const Key('lock-submit'),
      label: setup ? tr('Create passcode') : 'Unlock',
      big: true,
      busy: _busy,
      onPressed: _submit,
    ),
  ];
}

class _Brand extends StatelessWidget {
  const _Brand({required this.busy});

  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      label: busy ? tr('Duitful, opening') : null,
      child: Column(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: DuitfulRadii.mdAll,
              border: Border.all(color: c.line, width: 0.5),
              boxShadow: [
                BoxShadow(
                  color: DuitfulColors.tint(c.text, 0.08),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: GlyphIcon(Glyph.wallet, size: 38, color: c.brand),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            tr('Duitful'),
            style: DuitfulType.wordmark(c).copyWith(fontSize: 21.6),
          ),
        ],
      ),
    );
  }
}

/// The "or" between starting fresh and bringing data back.
class _Or extends StatelessWidget {
  const _Or();

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    Widget line() => Expanded(
      child: Container(height: hairline, color: c.line),
    );
    return ExcludeSemantics(
      child: Row(
        children: [
          line(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text('or', style: DuitfulType.label(c, size: 12.5)),
          ),
          line(),
        ],
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    Widget chip(IconData icon, String text) => DecoratedBox(
      decoration: BoxDecoration(
        color: Color.alphaBlend(DuitfulColors.tint(c.brand, 0.1), c.card),
        borderRadius: DuitfulRadii.pillAll,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: c.brandInk),
            const SizedBox(width: 6),
            Text(
              text,
              style: DuitfulType.label(
                c,
                size: 13.1,
                weight: FontWeight.w600,
                color: c.text,
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      key: const Key('lock-welcome'),
      children: [
        Text(
          tr('Your money, private to this phone.'),
          textAlign: TextAlign.center,
          style: DuitfulType.body(
            c,
            size: 18.4,
          ).copyWith(fontWeight: FontWeight.w500, height: 1.35),
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 7,
          runSpacing: 7,
          children: [
            chip(Icons.lock_outline, 'Encrypted'),
            chip(Icons.person_off_outlined, tr('No account')),
            chip(Icons.cloud_off_outlined, 'Offline'),
          ],
        ),
      ],
    );
  }
}

class PasscodeField extends StatelessWidget {
  const PasscodeField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    this.focusNode,
    this.autofocus = false,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String label;
  final String hint;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      label: label,
      textField: true,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        obscureText: true,
        enableSuggestions: false,
        autocorrect: false,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        textAlign: TextAlign.center,
        textInputAction: onSubmitted == null
            ? TextInputAction.next
            : TextInputAction.done,
        onSubmitted: onSubmitted,
        style: DuitfulType.body(
          c,
          size: 21.6,
        ).copyWith(letterSpacing: 4.3, height: 1.2),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: DuitfulType.body(c, size: 16).copyWith(color: c.muted),
          filled: true,
          fillColor: c.card,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 14,
          ),
          border: OutlineInputBorder(
            borderRadius: DuitfulRadii.mdAll,
            borderSide: BorderSide(color: c.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: DuitfulRadii.mdAll,
            borderSide: BorderSide(color: c.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: DuitfulRadii.mdAll,
            borderSide: BorderSide(color: c.brandInk, width: 2),
          ),
        ),
      ),
    );
  }
}
