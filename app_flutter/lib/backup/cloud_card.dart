/// Settings → Cloud backup (#drive-card in app/index.html, renderDriveCard)
/// and the restore questions (checkDriveOnBoot, restoreFromDrive).
library;

import 'package:material_ui/material_ui.dart';

import '../data/offered.dart';
import '../haptics.dart';
import '../i18n.dart';
import '../pro/paywall_sheet.dart' show openPaywall, proHub;
import '../pro/pro.dart' show PaywallFeature;
import '../settings/passcode_sheet.dart' show askPasscode;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';
import 'cloud_backup.dart';

void _say(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

String _why(Object e) {
  final s = '$e';
  return s.startsWith('Exception: ') ? s.substring(11) : s;
}

/// restoreFromDrive: this vault's key, then the open code, then the
/// passcode the backup was made with. True once restored.
Future<bool> restoreFromCloud(
  BuildContext context,
  CloudBackup cloud,
  String id,
) async {
  final t = cloud.byId(id);
  if (t == null) return false;
  final where = t.name;
  RestoreOutcome out;
  try {
    out = await cloud.restore(id);
  } catch (e) {
    if (context.mounted) {
      _say(context, '${tr("Couldn't download backup:")} ${_why(e)}');
    }
    return false;
  }
  if (!context.mounted) return false;
  if (out == RestoreOutcome.none) {
    _say(
      context,
      id == 'icloud'
          ? tr('No backup found in iCloud.')
          : tr('No backup found in your Google Drive.'),
    );
    return false;
  }
  if (out == RestoreOutcome.needsPasscode) {
    final code = await askPasscode(
      context,
      title: tr('Restore from {where}', {'where': where}),
      label: tr('Passcode used for that backup'),
      ok: tr('Restore'),
      check: (p) async =>
          await cloud.restore(id, passcode: p) == RestoreOutcome.restored,
    );
    if (code == null) return false;
    out = RestoreOutcome.restored;
  }
  if (out != RestoreOutcome.restored) {
    if (context.mounted) _say(context, tr("Couldn't download backup:"));
    return false;
  }
  if (context.mounted) {
    _say(context, tr('Everything is back from {where}.', {'where': where}));
  }
  return true;
}

/// checkDriveOnBoot after unlock: a strictly newer backup is offered.
Future<void> offerNewerBackup(BuildContext context, CloudBackup cloud) async {
  final newer = await cloud.checkAfterUnlock();
  if (newer == null || !context.mounted) return;
  final ok = await duitfulConfirm(
    context,
    '${tr('A newer backup exists in {where} (last edited {when}).', {'where': newer.transport.name, 'when': formatRelative(newer.lastEditedAt, DateTime.now())})}'
    '\n\n${tr('Restore it now? Your current data on this device will be replaced.')}',
    ok: tr('Restore'),
    cancel: tr('Not now'),
  );
  if (ok && context.mounted) {
    await restoreFromCloud(context, cloud, newer.transport.id);
  }
}

class CloudBackupCard extends StatefulWidget {
  const CloudBackupCard({
    super.key,
    required this.cloud,
    required this.now,
    this.onRestored,
  });

  final CloudBackup cloud;
  final DateTime now;
  final VoidCallback? onRestored;

  @override
  State<CloudBackupCard> createState() => _CloudBackupCardState();
}

class _CloudBackupCardState extends State<CloudBackupCard> {
  CloudBackup get _cb => widget.cloud;
  bool _busy = false;

  Future<void> _run(Future<void> Function() fn) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await fn();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backUpNow(String id) => _run(() async {
    try {
      await _cb.upload(only: id);
      if (mounted) {
        _say(
          context,
          id == 'icloud'
              ? tr('Backed up to iCloud.')
              : tr('Backed up to Google Drive.'),
        );
      }
    } catch (e) {
      if (mounted) {
        _say(
          context,
          '${id == 'icloud' ? tr('iCloud backup failed:') : tr('Sync failed:')} ${_why(e)}',
        );
      }
    }
  });

  Future<void> _restore(String id) => _run(() async {
    final ok = await duitfulConfirm(
      context,
      id == 'icloud'
          ? tr(
              'Restore from iCloud will replace the data on this device. '
              'Continue?',
            )
          : tr(
              'Restore from Google Drive will replace the data on this '
              'device. Continue?',
            ),
      ok: tr('Restore'),
      cancel: tr('Cancel'),
      danger: true,
    );
    if (!ok || !mounted) return;
    if (await restoreFromCloud(context, _cb, id)) widget.onRestored?.call();
  });

  Future<void> _signIn() => _run(() async {
    final t = _cb.byId('drive');
    if (t == null) return;
    try {
      await t.signIn();
      if (mounted) await offerNewerBackup(context, _cb);
    } catch (e) {
      if (mounted) _say(context, '${tr('Sign-in failed:')} ${_why(e)}');
    }
  });

  Future<void> _signOut() => _run(() async {
    final ok = await duitfulConfirm(
      context,
      tr(
        'Disconnect Google Drive? Your local data is unchanged; the '
        'encrypted backup stays in your Drive.',
      ),
      ok: tr('Disconnect'),
      cancel: tr('Cancel'),
    );
    if (ok) await _cb.byId('drive')?.signOut();
  });

  String _iCloudWhy(String reason) => switch (reason) {
    'no-account' => tr(
      "You're not signed in to iCloud on this iPhone. Sign in from the "
      'Settings app, then tap Check again.',
    ),
    'restricted' =>
      '${tr('iCloud is restricted on this iPhone (Screen Time or a work profile). Lift the restriction, then tap Check again.')} (restricted)',
    'temporarily-unavailable' =>
      '${tr('iCloud needs your attention in the Settings app, often to re-enter your password. Then tap Check again.')} (temporarily-unavailable)',
    _ =>
      '${tr("Couldn't reach iCloud just now. Tap Check again.")} (${reason.isEmpty ? 'unknown' : reason})',
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _cb,
      builder: (context, _) {
        final c = DuitfulColors.of(context);
        final pro = _cb.pro;
        Text hint(String s, {Key? key}) =>
            Text(s, key: key, style: DuitfulType.label(c, size: 14));
        Widget row(List<Widget> buttons) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(spacing: 8, runSpacing: 8, children: buttons),
        );
        Widget auto(String id, String label, Key key) => SwitchListTile(
          key: key,
          contentPadding: EdgeInsets.zero,
          title: Text(label, style: DuitfulType.body(c, size: 15.2)),
          value: pro && _cb.switchOn(id),
          onChanged: Haptics.ticked(
            _busy
                ? null
                : !pro
                ? (proHub == null
                      ? null
                      : (_) => openPaywall(context, PaywallFeature.cloudBackup))
                : (on) => _cb.setAuto(id, on),
          ),
        );
        final ic = _cb.byId('icloud');
        final dr = _cb.byId('drive');
        final icShown = ic != null && ic.configured;
        final icOn = icShown && ic.signedIn;
        final drOk = dr != null && dr.configured;
        final drOn = drOk && dr.signedIn;

        // One pill: whichever provider is busy or failing says so.
        final live = [if (icOn) ic, if (drOn) dr];
        String? pill;
        CloudTransport? busy, failed;
        for (final t in live) {
          if (t.status.phase == CloudPhase.working) busy ??= t;
          if (t.status.phase == CloudPhase.error) failed ??= t;
        }
        String prefix(CloudTransport t) => live.length > 1 ? '${t.name}: ' : '';
        if (busy != null) {
          pill =
              prefix(busy) +
              (busy.status.message.isEmpty
                  ? tr('Syncing…')
                  : busy.status.message);
        } else if (failed != null) {
          pill =
              prefix(failed) +
              (failed.status.message.isEmpty
                  ? tr('Error')
                  : failed.status.message);
        } else if (live.isNotEmpty) {
          pill = tr('Synced');
        }

        return LedgerCard(
          key: const Key('settings-cloud'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CardHead(title: tr('Cloud backup'), glyph: Glyph.docs),
              hint(tr('Encrypted before upload. Only your passcode opens it.')),
              const SizedBox(height: 10),
              if (pill != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      pill,
                      key: const Key('cloud-pill'),
                      style: DuitfulType.label(c, size: 13).copyWith(
                        color: failed != null && busy == null ? c.danger : null,
                      ),
                    ),
                  ),
                ),
              if (icShown) ...[
                Text(
                  'iCloud',
                  style: DuitfulType.title(c).copyWith(fontSize: 16),
                ),
                const SizedBox(height: 4),
                if (!icOn) ...[
                  hint(
                    _iCloudWhy(ic.unavailableReason),
                    key: const Key('icloud-why'),
                  ),
                  row([
                    DuitfulButton(
                      key: const Key('btn-icloud-recheck'),
                      label: tr('Check again'),
                      look: ButtonLook.ghost,
                      onPressed: _busy ? null : () => _run(ic.refresh),
                    ),
                  ]),
                ] else ...[
                  hint(() {
                    final last = ic.status.lastSyncedAt;
                    final lastText = last != null
                        ? tr('Last backed up {when}.', {
                            'when': formatRelative(last, widget.now),
                          })
                        : tr('Not backed up yet.');
                    if (!pro) {
                      return '${tr('Automatic backup is off (Pro). Back up now and restoring are free.')} $lastText';
                    }
                    if (last == null && !_cb.switchOn('icloud')) {
                      return tr('Automatic backup is off.');
                    }
                    return lastText;
                  }(), key: const Key('icloud-last')),
                  auto(
                    'icloud',
                    tr('Back up to iCloud on every change'),
                    const Key('icloud-auto'),
                  ),
                  row([
                    DuitfulButton(
                      key: const Key('btn-icloud-now'),
                      label: tr('Back up now'),
                      onPressed: _busy ? null : () => _backUpNow('icloud'),
                    ),
                    DuitfulButton(
                      key: const Key('btn-icloud-restore'),
                      label: tr('Restore from iCloud'),
                      look: ButtonLook.ghost,
                      onPressed: _busy ? null : () => _restore('icloud'),
                    ),
                  ]),
                ],
                const SizedBox(height: 16),
              ],
              if (dr != null || googleDriveOffered) ...[
                Text(
                  'Google Drive',
                  style: DuitfulType.title(c).copyWith(fontSize: 16),
                ),
                const SizedBox(height: 4),
                hint(
                  tr('Lets you restore on another phone or on the web, too.'),
                ),
                const SizedBox(height: 4),
                if (!drOk)
                  hint(
                    tr("Google Drive backup isn't set up in this build."),
                    key: const Key('drive-unconfigured'),
                  )
                else if (!drOn) ...[
                  row([
                    DuitfulButton(
                      key: const Key('btn-drive-signin'),
                      label: tr('Connect Google Drive'),
                      look: icOn ? ButtonLook.ghost : ButtonLook.primary,
                      onPressed: _busy ? null : _signIn,
                    ),
                  ]),
                ] else ...[
                  hint(
                    dr.accountEmail.isNotEmpty
                        ? tr('Connected as {email}.', {
                            'email': dr.accountEmail,
                          })
                        : tr('Connected to Google Drive.'),
                    key: const Key('drive-account'),
                  ),
                  const SizedBox(height: 4),
                  hint(
                    dr.status.lastSyncedAt != null
                        ? tr('Last synced {when}.', {
                            'when': formatRelative(
                              dr.status.lastSyncedAt,
                              widget.now,
                            ),
                          })
                        : tr('Not synced yet.'),
                    key: const Key('drive-last'),
                  ),
                  auto(
                    'drive',
                    tr('Auto-sync on every change'),
                    const Key('drive-auto'),
                  ),
                  if (!pro)
                    hint(
                      tr(
                        'Automatic backup is off (Pro). Back up now and '
                        'restoring are free.',
                      ),
                      key: const Key('drive-pro-hint'),
                    ),
                  row([
                    DuitfulButton(
                      key: const Key('btn-drive-now'),
                      label: tr('Back up now'),
                      onPressed: _busy ? null : () => _backUpNow('drive'),
                    ),
                    DuitfulButton(
                      key: const Key('btn-drive-restore'),
                      label: tr('Restore from cloud'),
                      look: ButtonLook.ghost,
                      onPressed: _busy ? null : () => _restore('drive'),
                    ),
                    DuitfulButton(
                      key: const Key('btn-drive-signout'),
                      label: tr('Disconnect'),
                      look: ButtonLook.ghost,
                      onPressed: _busy ? null : _signOut,
                    ),
                  ]),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}
