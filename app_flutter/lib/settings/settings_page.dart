/// Settings (#tab-data in app/index.html), the parts this app has so far:
/// Security, CSV backup, Appearance, About / Contact / Legal and Clear all
/// data. Pro, AI, cloud backup, bank statements, reminders, languages and
/// bank alerts join as their own parts arrive.
library;

import '../ai/device_ai_ui.dart' show AiSettingsCard;
import '../data/streak.dart' show computeStreak, streakIso, streakSet;
import '../kira/closet_page.dart' show openKiraCloset;
import '../weather/city_sheet.dart' show showCitySheet;
import '../weather/kira_sky.dart' show skyOffered;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../split/split_core.dart';
import '../haptics.dart';

import 'package:package_info_plus/package_info_plus.dart';

import '../capture/bank_alerts_card.dart';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../backup/cloud_card.dart' show CloudBackupCard;
import '../pro/ai_plus_sheet.dart' show AiPlusCard, aiHub;
import '../pro/paywall_sheet.dart' show ProCard, proHub;
import '../add/sheet_parts.dart' show ChoiceField, FieldLabel, fieldBox;
import '../data/money_out.dart' show Choice;
import '../money.dart' show kCurrencies;
import '../data/reminders.dart' show remindersDaysAhead;
import '../data/state.dart';
import '../data/vault.dart';
import '../lock/restore.dart' show csvPicker, kLegacyCardsNote;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';
import '../widgets/sub_page.dart';
import 'passcode_sheet.dart';
import '../i18n.dart';
import '../intake/feedback_sheet.dart' show showFeedbackSheet;
import '../intake/intake.dart' show Intake, intake;
import '../statement/statement_sheet.dart' show openStatementImport;
import '../usage/usage.dart' show usage, UsageChoice;

/// Hands a finished export to the phone (the share sheet: Files, Drive,
/// mail …). Tests put their own in its place.
typedef CsvSharer = Future<void> Function(
  String fileName,
  String csv,
  Rect? origin,
);
CsvSharer csvSharer = shareCsvFile;

Future<void> shareCsvFile(String fileName, String csv, Rect? origin) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}${Platform.pathSeparator}$fileName');
  await file.writeAsString(csv, flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'text/csv')],
      fileNameOverrides: [fileName],
      subject: fileName,
      sharePositionOrigin: origin,
    ),
  );
}

/// Opens a link or mail outside the app.
typedef LinkOpener = Future<bool> Function(Uri uri);
LinkOpener linkOpener = (u) =>
    launchUrl(u, mode: LaunchMode.externalApplication);

/// "Duitful 1.110.0 (1021884)".
typedef VersionReader = Future<String> Function();
VersionReader versionReader = () async {
  final p = await PackageInfo.fromPlatform();
  return 'Duitful ${p.version} (${p.buildNumber})';
};

/// Whether the phone can unlock with a fingerprint or face.
typedef BiometricCheck = Future<bool> Function(VaultController v);
BiometricCheck biometricCheck = (v) => v.biometric.available();

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.vault,
    required this.now,
    this.onChanged,
  });

  final VaultController vault;
  final DateTime now;

  /// After an import or a clear: the shell redraws.
  final VoidCallback? onChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  VaultController get _v => widget.vault;

  /// Notifications allowed on this phone; null until known, or on a
  /// platform without them.
  bool? _notif;
  late final _daysCtl = TextEditingController(
    text: '${remindersDaysAhead(widget.vault.state)}',
  );

  Future<void> _checkNotif() async {
    final r = _v.reminders;
    if (r == null) return;
    final ok = await r.scheduler.granted();
    if (mounted) setState(() => _notif = ok);
  }

  Future<void> _allowNotif() async {
    final r = _v.reminders;
    if (r == null) return;
    final ok = await r.sync(_v.state, ask: true);
    if (mounted) setState(() => _notif = ok);
  }

  SplitBook get _split => SplitBook(_v.state, now: DateTime.now());

  Future<void> _setDays(String text) async {
    final n = int.tryParse(text.trim());
    if (n == null) return;
    await _v.setDaysAhead(n);
    final v = '${remindersDaysAhead(_v.state)}';
    if (_daysCtl.text != v) _daysCtl.text = v;
    widget.onChanged?.call();
  }

  String? _importStatus;
  String _version = '';

  /// Taps on the version line; [_testerTaps] of them show the hidden
  /// "This is a test phone" switch (Android only).
  int _versionTaps = 0;
  static const int _testerTaps = 7;
  bool _canBio = false;
  final _exportKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    versionReader().then((s) {
      if (mounted) setState(() => _version = s);
    }, onError: (_) {});
    biometricCheck(_v).then((ok) {
      if (mounted) setState(() => _canBio = ok);
    }, onError: (_) {});
    _checkNotif();
  }

  @override
  void dispose() {
    _daysCtl.dispose();
    super.dispose();
  }

  Future<void> _importStatement() async {
    final toast = await openStatementImport(
      context,
      state: _v.state,
      now: () => widget.now,
      save: () => _v.save(),
    );
    if (!mounted || toast == null) return;
    widget.onChanged?.call();
    _say(toast);
  }

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _feedback(Intake i) async {
    final sent = await showFeedbackSheet(
      context,
      intake: i,
      state: _v.state.raw,
    );
    if (mounted && sent == true) _say(tr('Feedback sent. Thank you.'));
  }

  // ------------------------------------------------------------- security

  Future<void> _changePasscode() async {
    if (_v.isOpenVault) {
      final p1 = await askPasscode(
        context,
        title: tr('Set a passcode'),
        label: tr('New passcode'),
        ok: tr('Save'),
        isNew: true,
      );
      if (p1 == null || !mounted) return;
      await _v.setPasscode(p1, p1);
      _say(tr('Passcode set.'));
      return;
    }
    final cur = await askPasscode(
      context,
      title: tr('Change passcode'),
      label: tr('Current passcode'),
      check: _v.passcodeMatches,
    );
    if (cur == null || !mounted) return;
    final p1 = await askPasscode(
      context,
      title: tr('Change passcode'),
      label: tr('New passcode'),
      ok: tr('Save'),
      isNew: true,
      notSameAs: cur,
    );
    if (p1 == null || !mounted) return;
    await _v.rekey(p1);
    _say(tr('Passcode changed.'));
  }

  Future<void> _turnOffPasscode() async {
    final cur = await askPasscode(
      context,
      title: tr('Turn off passcode'),
      label: tr('Current passcode'),
      note: tr('Duitful will open without asking.'),
      ok: tr('Turn off'),
      check: _v.passcodeMatches,
    );
    if (cur == null || !mounted) return;
    await _v.rekey(kOpenPasscode, open: true);
    _say(tr('Passcode off.'));
  }

  Future<void> _biometric(bool on) async {
    if (!on) {
      await _v.disableBiometric();
      return;
    }
    final cur = await askPasscode(
      context,
      title: tr('Unlock with fingerprint / Face ID'),
      label: tr('Current passcode'),
      check: _v.passcodeMatches,
    );
    if (cur == null || !mounted) return;
    if (!await _v.enableBiometric(cur) && mounted) {
      _say(tr("Couldn't turn it on. Try again."));
    }
  }

  // ------------------------------------------------------------------ csv

  Future<void> _export() async {
    final box = _exportKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    final name = 'duitful-${dayIso(widget.now)}.csv';
    try {
      await csvSharer(name, _v.exportCsv(), origin);
    } catch (_) {
      if (mounted) _say(tr("Couldn't share the file. Try again."));
    }
  }

  Future<void> _import() async {
    final text = await csvPicker();
    if (text == null || !mounted) return;
    final ok = await duitfulConfirm(
      context,
      tr('Replace all current data with the CSV contents?'),
      ok: tr('Replace'),
      danger: true,
    );
    if (!ok || !mounted) return;
    final why = await _v.importCsv(text);
    if (!mounted) return;
    if (why != null) {
      setState(() => _importStatus = tr('Import failed: {err}', {'err': why}));
      return;
    }
    final s = _v.state;
    int n(String k) => s.raw[k] is List ? (s.raw[k] as List).length : 0;
    var line = tr(
      'Imported {income} income, {expense} expense, {debt} debt, '
      '{daily} daily, {savings} savings, {inv} investment rows.',
      {
        'income': n('income'),
        'expense': n('expenses'),
        'debt': n('debts'),
        'daily': n('dailyExpenses'),
        'savings': n('savings'),
        'inv': n('investments'),
      },
    );
    if (_v.lastImport?.legacyCards ?? false) {
      line += ' $kLegacyCardsNote';
    }
    setState(() => _importStatus = line);
    widget.onChanged?.call();
  }

  // ---------------------------------------------------------------- clear

  Future<void> _clear() async {
    final open = _v.isOpenVault;
    final ok = await askPasscode(
      context,
      title: tr('Clear all data'),
      note: tr('Erases everything on this device. This can\'t be undone.'),
      label: open ? tr('Type DELETE') : 'Passcode',
      text: open,
      ok: tr('Erase everything'),
      danger: true,
      wrong: open ? tr('Type DELETE to confirm.') : tr('Wrong passcode.'),
      check: open
          ? (v) async => v.toUpperCase() == 'DELETE'
          : _v.passcodeMatches,
    );
    if (ok == null || !mounted) return;
    await _v.clearAll();
    widget.onChanged?.call();
    if (mounted) _say(tr('All data cleared.'));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _v,
      builder: (context, _) {
        final c = DuitfulColors.of(context);
        Text hint(String s, {Key? key}) =>
            Text(s, key: key, style: DuitfulType.label(c, size: 14));
        Widget row(List<Widget> buttons) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(spacing: 8, runSpacing: 8, children: buttons),
        );
        final open = _v.isOpenVault;
        return SubPage(
          title: tr('Settings'),
          children: [
            if (proHub case final pro?) ProCard(pro: pro, now: widget.now),
            AiSettingsCard(
              st: _v.state.raw,
              save: () async {
                await _v.save();
                widget.onChanged?.call();
              },
            ),
            if (aiHub case final ai?) AiPlusCard(ai: ai, now: widget.now),
            LedgerCard(
              key: const Key('settings-security'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CardHead(title: tr('Security'), glyph: Glyph.lock),
                  hint(
                    open
                        ? tr('No passcode set.')
                        : tr(
                            'Locked with your passcode. Lose it and nobody '
                            'can recover your data.',
                          ),
                    key: const Key('security-hint'),
                  ),
                  _link(
                    c,
                    tr("How it's protected"),
                    'https://duitful.app/privacy/',
                  ),
                  row([
                    DuitfulButton(
                      key: const Key('btn-change-passcode'),
                      label: open
                          ? tr('Set a passcode')
                          : tr('Change passcode'),
                      onPressed: _changePasscode,
                    ),
                    if (!open)
                      DuitfulButton(
                        key: const Key('btn-remove-passcode'),
                        label: tr('Turn off passcode'),
                        look: ButtonLook.ghost,
                        onPressed: _turnOffPasscode,
                      ),
                  ]),
                  if (!open && (_canBio || _v.biometricOn)) ...[
                    const SizedBox(height: 8),
                    // Its own Material, so the ink shows on the card.
                    Material(
                      type: MaterialType.transparency,
                      child: SwitchListTile(
                        key: const Key('toggle-biometric'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          tr('Unlock with fingerprint / Face ID'),
                          style: DuitfulType.body(c, size: 15),
                        ),
                        subtitle: Text(
                          tr(
                            'Your passcode still works. This turns off if your '
                            'enrolled fingerprints or faces change.',
                          ),
                          style: DuitfulType.label(c, size: 12.5),
                        ),
                        value: _v.biometricOn,
                        onChanged: Haptics.ticked(_biometric),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (_v.cloud case final cloud?)
              CloudBackupCard(
                cloud: cloud,
                now: widget.now,
                onRestored: widget.onChanged,
              ),
            LedgerCard(
              key: const Key('settings-csv'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CardHead(title: tr('CSV backup'), glyph: Glyph.docs),
                  hint(
                    tr(
                      'A copy you keep. Import it to restore or move devices.',
                    ),
                  ),
                  row([
                    DuitfulButton(
                      key: _exportKey,
                      label: tr('Export CSV'),
                      onPressed: _export,
                    ),
                    DuitfulButton(
                      key: const Key('btn-import'),
                      label: tr('Import CSV'),
                      onPressed: _import,
                    ),
                  ]),
                  if (_importStatus != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Semantics(
                        liveRegion: true,
                        child: hint(
                          _importStatus!,
                          key: const Key('import-status'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            LedgerCard(
              key: const Key('settings-statements'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CardHead(title: tr('Bank statements'), glyph: Glyph.docs),
                  hint(
                    tr(
                      'A PDF from your bank, a scan or photos of the pages. Read on your phone, checked, then imported.',
                    ),
                  ),
                  row([
                    DuitfulButton(
                      key: const Key('btn-stmt-import'),
                      label: tr('Import bank statement'),
                      onPressed: _importStatement,
                    ),
                  ]),
                ],
              ),
            ),
            LedgerCard(
              key: const Key('settings-appearance'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CardHead(title: tr('Appearance'), glyph: Glyph.sparkle),
                  Semantics(
                    label: tr('Theme'),
                    container: true,
                    child: Wrap(
                      spacing: 6,
                      children: [
                        for (final t in ThemeChoice.values)
                          ChoiceChip(
                            key: Key('theme-${t.name}'),
                            avatar: c.classic ? null : _swatch(t),
                            label: Text(t.label),
                            selected: _v.theme == t,
                            showCheckmark: false,
                            onSelected: (_) {
                              Haptics.selection();
                              _v.setTheme(t);
                            },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      key: const Key('pref-festive-kira'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        tr('Festive Kira'),
                        style: DuitfulType.body(c, size: 15),
                      ),
                      subtitle: Text(
                        tr('Kira dresses up for Malaysian holidays.'),
                        style: DuitfulType.label(c, size: 13),
                      ),
                      value: _v.festiveKira,
                      onChanged: Haptics.ticked((on) => _v.setFestiveKira(on)),
                    ),
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      key: const Key('pref-kira-water'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        tr('Kira in the water'),
                        style: DuitfulType.body(c, size: 15),
                      ),
                      subtitle: Text(
                        tr('Your debts as a picture, on Home and Debts.'),
                        style: DuitfulType.label(c, size: 13),
                      ),
                      value: _v.kiraWater,
                      onChanged: (on) => _v.setKiraWater(on),
                    ),
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      key: const Key('pref-kira-closet'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        tr("Kira's closet"),
                        style: DuitfulType.body(c, size: 15),
                      ),
                      subtitle: Text(
                        tr('Characters, clothes and a card to share.'),
                        style: DuitfulType.label(c, size: 13),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => openKiraCloset(
                        context,
                        vault: _v,
                        now: () => widget.now,
                        onChanged: () {
                          _v.save();
                          widget.onChanged?.call();
                        },
                      ),
                    ),
                  ),
                  if (skyOffered)
                    Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                        key: const Key('pref-kira-weather'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          tr("Kira's weather"),
                          style: DuitfulType.body(c, size: 15),
                        ),
                        subtitle: Text(
                          _v.sky.city?.label ??
                              tr('Pick a city for real sun, rain and storms.'),
                          style: DuitfulType.label(c, size: 13),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => showCitySheet(context, _v.sky),
                      ),
                    ),
                ],
              ),
            ),
            LedgerCard(
              key: const Key('settings-preferences'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CardHead(title: tr('Preferences'), glyph: Glyph.settings),
                  FieldLabel(tr('Language')),
                  KeyedSubtree(
                    key: const Key('pref-language'),
                    child: ChoiceField(
                      value: _v.language,
                      options: [
                        Choice('auto', tr("Phone's language")),
                        // Each language names itself.
                        for (final (code, name) in kLanguages)
                          Choice(code, name),
                      ],
                      onChanged: (code) async {
                        await _v.setLanguage(code);
                        widget.onChanged?.call();
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  FieldLabel(tr('Currency')),
                  KeyedSubtree(
                    key: const Key('pref-currency'),
                    child: ChoiceField(
                      value: widget.vault.state.currency.toUpperCase(),
                      options: [
                        for (final (code, name) in kCurrencies)
                          Choice(code, '$code — $name'),
                      ],
                      onChanged: (code) async {
                        await _v.setCurrency(code);
                        widget.onChanged?.call();
                      },
                    ),
                  ),
                  const SizedBox(height: 6),
                  hint(tr('Changes the display only. Amounts stay as saved.')),
                  const SizedBox(height: 4),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      key: const Key('pref-bubble-sound'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        tr('Sounds'),
                        style: DuitfulType.body(c, size: 15),
                      ),
                      subtitle: hint(tr("The bubble, saves and Kira's story")),
                      value: _v.sounds,
                      onChanged: Haptics.ticked((on) => _v.setSounds(on)),
                    ),
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      key: const Key('pref-haptics'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        tr('Haptics'),
                        style: DuitfulType.body(c, size: 15),
                      ),
                      value: _v.haptics,
                      onChanged: (on) => _v.setHaptics(on),
                    ),
                  ),
                  if (usage case final u?)
                    ListenableBuilder(
                      listenable: u,
                      builder: (context, _) => Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          key: const Key('pref-usage'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            tr('Share usage counts'),
                            style: DuitfulType.body(c, size: 15),
                          ),
                          subtitle: Text(
                            tr(
                              'Which screens and steps you use. Never amounts or what you type.',
                            ),
                            style: DuitfulType.label(c),
                          ),
                          value: u.choice == UsageChoice.on,
                          onChanged: Haptics.ticked(
                            (on) => u.setChoice(
                              on ? UsageChoice.on : UsageChoice.off,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (intake case final i?)
                    ListenableBuilder(
                      listenable: i,
                      builder: (context, _) => Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          key: const Key('pref-crash'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            tr('Always send crash reports'),
                            style: DuitfulType.body(c, size: 15),
                          ),
                          subtitle: Text(
                            tr(
                              'Where in the app it broke. Never amounts, names or what you type. When off, Duitful asks each time.',
                            ),
                            style: DuitfulType.label(c),
                          ),
                          value: i.always,
                          onChanged: i.setAlways,
                        ),
                      ),
                    ),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      key: const Key('pref-split-relay'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        tr('Track split payments (encrypted relay)'),
                        style: DuitfulType.body(c, size: 15),
                      ),
                      value: _split.split['relayOff'] != true,
                      onChanged: Haptics.ticked((on) async {
                        setState(() => _split.split['relayOff'] = !on);
                        await _v.save();
                        widget.onChanged?.call();
                      }),
                    ),
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      key: const Key('pref-split-notify'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        tr("Notify me when someone says they've paid"),
                        style: DuitfulType.body(c, size: 15),
                      ),
                      value: _split.split['relayNotifyOff'] != true,
                      onChanged: Haptics.ticked((on) async {
                        setState(() => _split.split['relayNotifyOff'] = !on);
                        await _v.save();
                        widget.onChanged?.call();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(
                                on
                                    ? tr(
                                        "You'll be told when someone says they've paid",
                                      )
                                    : tr('No payment notifications'),
                              ),
                            ),
                          );
                      }),
                    ),
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      key: const Key('pref-streak-enabled'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        tr('Show daily check-in streak'),
                        style: DuitfulType.body(c, size: 15),
                      ),
                      value: computeStreak(
                        _v.state.raw,
                        streakIso(DateTime.now()),
                      ).enabled,
                      onChanged: Haptics.ticked((on) async {
                        setState(() => streakSet(_v.state.raw, enabled: on));
                        await _v.save();
                        widget.onChanged?.call();
                      }),
                    ),
                  ),
                ],
              ),
            ),
            LedgerCard(
              key: const Key('settings-reminders'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CardHead(title: tr('Reminders'), glyph: Glyph.monthly),
                  FieldLabel(tr('Show upcoming items this many days ahead')),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      key: const Key('pref-reminders-days'),
                      controller: _daysCtl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(2),
                      ],
                      style: DuitfulType.body(c, size: 15.2),
                      decoration: fieldBox(c),
                      onSubmitted: _setDays,
                      onTapOutside: (_) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        _setDays(_daysCtl.text);
                      },
                    ),
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      key: const Key('pref-split-overdue'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        tr('Chase requests that have gone quiet'),
                        style: DuitfulType.body(c, size: 15),
                      ),
                      value: _split.overdueEnabled,
                      onChanged: Haptics.ticked((on) async {
                        final r = _v.state.raw['reminders'];
                        final map = r is Map
                            ? SplitBook.writable(r)
                            : <String, dynamic>{};
                        map['splitOverdue'] = on;
                        setState(() => _v.state.raw['reminders'] = map);
                        await _v.save();
                        widget.onChanged?.call();
                      }),
                    ),
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      key: const Key('pref-streak-reminder'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        tr('Evening check-in reminder (8:30pm)'),
                        style: DuitfulType.body(c, size: 15),
                      ),
                      value: computeStreak(
                        _v.state.raw,
                        streakIso(DateTime.now()),
                      ).reminder,
                      onChanged: Haptics.ticked((on) async {
                        setState(() => streakSet(_v.state.raw, reminder: on));
                        await _v.save();
                        widget.onChanged?.call();
                      }),
                    ),
                  ),
                  if (_v.reminders != null) ...[
                    if (_notif == false)
                      row([
                        DuitfulButton(
                          key: const Key('btn-enable-notifications'),
                          label: tr('Allow notifications'),
                          look: ButtonLook.ghost,
                          onPressed: _allowNotif,
                        ),
                      ]),
                    if (_notif != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: hint(
                          _notif!
                              ? tr(
                                  'Notifications: on. Reminders arrive at 9am '
                                  'on each due date.',
                                )
                              : tr('Notifications: off.'),
                          key: const Key('notifications-status'),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            BankAlertsCard(
              state: _v.state,
              onChanged: () async {
                await _v.save();
                widget.onChanged?.call();
              },
            ),
            LedgerCard(
              key: const Key('settings-about'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CardHead(title: tr('About'), glyph: Glyph.wallet),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: () {
                      if (++_versionTaps == _testerTaps) setState(() {});
                    },
                    child: hint(_version, key: const Key('about-version')),
                  ),
                  if (usage case final u?)
                    ListenableBuilder(
                      listenable: u,
                      builder: (context, _) =>
                          u.canMarkTester &&
                              (u.tester || _versionTaps >= _testerTaps)
                          ? Material(
                              type: MaterialType.transparency,
                              child: SwitchListTile(
                                key: const Key('pref-tester'),
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  tr('This is a test phone'),
                                  style: DuitfulType.body(c, size: 15),
                                ),
                                subtitle: Text(
                                  tr(
                                    "Marks your usage counts as a tester's. Works while Share usage counts is on.",
                                  ),
                                  style: DuitfulType.label(c),
                                ),
                                value: u.tester,
                                onChanged: Haptics.ticked(
                                  (on) => u.setTester(on),
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  const SizedBox(height: 14),
                  CardHead(title: tr('Contact')),
                  hint(tr('Bugs, ideas, help — I read every one.')),
                  row([
                    if (intake case final i?)
                      DuitfulButton(
                        key: const Key('btn-feedback'),
                        label: tr('Send feedback'),
                        onPressed: () => _feedback(i),
                      ),
                    DuitfulButton(
                      key: const Key('btn-email'),
                      label: tr('Email hello@duitful.app'),
                      look: intake == null
                          ? ButtonLook.primary
                          : ButtonLook.ghost,
                      onPressed: () => linkOpener(
                        Uri.parse(
                          'mailto:hello@duitful.app?subject=Duitful%20feedback',
                        ),
                      ),
                    ),
                    DuitfulButton(
                      key: const Key('btn-whatsapp'),
                      label: tr('WhatsApp'),
                      look: ButtonLook.ghost,
                      onPressed: () =>
                          linkOpener(Uri.parse('https://wa.me/60134932131')),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  hint(
                    tr(
                      'Duitful is a product of Codyl Enterprise · '
                      '+60 13-493 2131',
                    ),
                  ),
                  const SizedBox(height: 14),
                  CardHead(title: tr('Legal')),
                  row([
                    DuitfulButton(
                      label: tr('Privacy policy'),
                      look: ButtonLook.ghost,
                      onPressed: () =>
                          linkOpener(Uri.parse('https://duitful.app/privacy/')),
                    ),
                    DuitfulButton(
                      label: tr('Terms of service'),
                      look: ButtonLook.ghost,
                      onPressed: () =>
                          linkOpener(Uri.parse('https://duitful.app/terms/')),
                    ),
                  ]),
                ],
              ),
            ),
            LedgerCard(
              key: const Key('settings-danger'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CardHead(title: tr('Danger zone'), glyph: Glyph.close),
                  DuitfulButton(
                    key: const Key('btn-clear'),
                    label: tr('Clear all data'),
                    look: ButtonLook.danger,
                    onPressed: _clear,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// Two overlapping dots in a theme's own colours, on its chip.
  Widget _swatch(ThemeChoice t) {
    final p = switch (t) {
      ThemeChoice.dark => DuitfulColors.dark,
      ThemeChoice.aisKacang => DuitfulColors.aisKacang,
      ThemeChoice.riso => DuitfulColors.riso,
      ThemeChoice.tehAis => DuitfulColors.classicLight,
      ThemeChoice.kopiAis => DuitfulColors.classicDark,
      ThemeChoice.system || ThemeChoice.light => DuitfulColors.light,
    };
    Widget dot(Color fill) => Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: p.text.withValues(alpha: 0.15)),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: 22,
        height: 14,
        child: Stack(
          children: [
            dot(p.cardStrong),
            Positioned(left: 8, child: dot(p.primary)),
          ],
        ),
      ),
    );
  }

  Widget _link(DuitfulColors c, String label, String url) => Align(
    alignment: Alignment.centerLeft,
    child: LinkButton(label: label, onTap: () => linkOpener(Uri.parse(url))),
  );
}
