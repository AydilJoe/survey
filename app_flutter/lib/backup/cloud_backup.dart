/// Cloud backup: iCloud and Google Drive (app/cloud.js).
///
/// Two transports, one encrypted record, one restore rule. Each save goes,
/// 5 s after the last edit, to every provider that is connected and
/// switched on, but only for Pro: "Back up now" and restoring are free.
/// After unlock the newest backup is compared with this device; a strictly
/// newer one is offered (last write wins, with a question), an older or
/// missing one gets this device's copy.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/state.dart' show DuitfulState;
import '../data/tier.dart' show isPro;
import '../data/vault.dart';
import '../data/vault_crypto.dart' show VaultRecord;
import '../i18n.dart';

/// What a provider says about itself, for the card's pill.
enum CloudPhase { idle, working, error }

class CloudStatus {
  const CloudStatus({
    this.phase = CloudPhase.idle,
    this.message = '',
    this.lastSyncedAt,
  });
  final CloudPhase phase;
  final String message;
  final String? lastSyncedAt;
}

/// The backup's `appProperties` and when it was saved.
class CloudMeta {
  const CloudMeta({this.lastEditedAt = '', this.modifiedTime = ''});
  final String lastEditedAt;
  final String modifiedTime;
}

/// One place a backup can live. Both keep the web app's shapes, so a
/// backup made by the Capacitor app or the web restores here and back.
abstract class CloudTransport extends ChangeNotifier {
  /// 'icloud' or 'drive'.
  String get id;
  String get name;

  /// Set up in this build (a Drive client id, the iCloud entitlement).
  bool get configured;

  /// Usable now: iCloud signed in on the phone, Drive connected.
  bool get signedIn;
  CloudStatus get status;

  /// iCloud only: why it isn't usable ('no-account', 'restricted', …).
  String get unavailableReason => '';

  /// Drive only: the account it is connected as.
  String get accountEmail => '';

  Future<void> refresh() async {}
  Future<void> signIn() async {}
  Future<void> signOut() async {}
  Future<CloudMeta?> remoteMeta();
  Future<void> upload(Map<String, Object?> record, Map<String, String> props);

  /// The encrypted record, or null when there is no backup.
  Future<Map<String, Object?>?> download();
}

/// A strictly newer backup than this device's data.
class NewerBackup {
  const NewerBackup(this.transport, this.lastEditedAt);
  final CloudTransport transport;
  final String lastEditedAt;
}

enum RestoreOutcome { restored, none, needsPasscode, failed }

const kCloudUploadDebounce = Duration(seconds: 5);

class CloudBackup extends ChangeNotifier {
  CloudBackup({
    required this.vault,
    required List<CloudTransport> transports,
    DateTime Function()? clock,
    this.debounce = kCloudUploadDebounce,
  }) : transports = List.unmodifiable(transports),
       _clock = clock ?? DateTime.now {
    vault.saveListeners.add(schedule);
    for (final t in this.transports) {
      t.addListener(notifyListeners);
    }
  }

  final VaultController vault;
  final List<CloudTransport> transports;
  final DateTime Function() _clock;
  final Duration debounce;
  Timer? _timer;

  /// The last upload's error, for a "Back up now" message.
  Object? lastError;

  DuitfulState get _st => vault.state;
  bool get pro => isPro(_st.raw, _clock().millisecondsSinceEpoch);

  CloudTransport? byId(String id) {
    for (final t in transports) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// cloudApi: configured and signed in.
  CloudTransport? usable(String id) {
    final t = byId(id);
    return t != null && t.configured && t.signedIn ? t : null;
  }

  /// The provider's own switch: `icloudBackup` / `driveAutoSync`.
  String switchKey(String id) =>
      id == 'icloud' ? 'icloudBackup' : 'driveAutoSync';
  bool switchOn(String id) => _st.raw[switchKey(id)] != false;

  /// cloudActive: connected AND switched on.
  bool active(String id) => usable(id) != null && switchOn(id);
  List<CloudTransport> get activeTransports => [
    for (final t in transports)
      if (active(t.id)) t,
  ];

  /// scheduleDriveUpload: after a save, Pro only.
  void schedule() {
    if (activeTransports.isEmpty || !pro) return;
    _timer?.cancel();
    _timer = Timer(debounce, () {
      _timer = null;
      upload().catchError((Object _) {});
    });
  }

  bool get uploadPending => _timer != null;

  Future<void>? _ready;

  /// At start: each provider checks itself (iCloud's account, Drive's
  /// silent sign-in). The after-unlock check waits for it.
  Future<void> start() => _ready ??= Future.wait([
    for (final t in transports) t.refresh().catchError((Object _) {}),
  ]);

  /// runDriveUpload: [only] is a "Back up now" button (free); without it
  /// every active provider, for Pro. One failing never stops the other;
  /// the first error is rethrown once both were tried.
  Future<void> upload({String? only}) async {
    final manual = only != null;
    if (!manual && !pro) return;
    final targets = manual ? [?usable(only)] : activeTransports;
    if (targets.isEmpty) return;
    final text = await vault.encryptedRecord();
    if (text == null) return;
    final rec = (jsonDecode(text) as Map).cast<String, Object?>();
    final props = {
      'lastEditedAt': '${_st.raw['lastEditedAt'] ?? ''}',
      'deviceId': '${_st.raw['deviceId'] ?? ''}',
      'schema': '1',
    };
    Object? first;
    for (final t in targets) {
      try {
        await t.upload(rec, props);
      } catch (e) {
        first ??= e;
      }
    }
    lastError = first;
    notifyListeners();
    if (first != null) throw first;
  }

  /// checkDriveOnBoot: the newest strictly newer backup, or null (and an
  /// upload scheduled when a provider is behind or empty). Drive is checked
  /// whenever connected, iCloud only while its switch is on.
  Future<NewerBackup?> checkAfterUnlock() async {
    await start();
    final local = '${_st.raw['lastEditedAt'] ?? ''}';
    NewerBackup? newest;
    var needsPush = false;
    for (final t in transports) {
      if (usable(t.id) == null) continue;
      if (t.id == 'icloud' && !switchOn('icloud')) continue;
      CloudMeta? meta;
      try {
        meta = await t.remoteMeta();
      } catch (_) {
        continue;
      }
      final remote = meta?.lastEditedAt ?? '';
      if (remote.isEmpty || (local.isNotEmpty && local.compareTo(remote) > 0)) {
        needsPush = true;
      }
      if (remote.isNotEmpty &&
          (newest == null || remote.compareTo(newest.lastEditedAt) > 0)) {
        newest = NewerBackup(t, remote);
      }
    }
    if (newest != null && newest.lastEditedAt.compareTo(local) > 0) {
      return newest;
    }
    if (needsPush) schedule();
    return null;
  }

  /// restoreFromDrive. [passcode] is the code the backup was made with,
  /// asked only after this vault's key and the open code both failed.
  Future<RestoreOutcome> restore(String id, {String? passcode}) async {
    final t = usable(id);
    if (t == null) return RestoreOutcome.failed;
    final raw = await t.download();
    if (raw == null) return RestoreOutcome.none;
    final rec = VaultRecord.tryParse(jsonEncode(raw));
    if (rec == null) return RestoreOutcome.failed;
    final ok = await vault.restoreRecord(rec, passcode: passcode);
    if (ok) {
      notifyListeners();
      return RestoreOutcome.restored;
    }
    return RestoreOutcome.needsPasscode;
  }

  /// The auto switch (Pro). Turning it on schedules an upload via save().
  Future<void> setAuto(String id, bool on) async {
    _st.raw[switchKey(id)] = on;
    await vault.save();
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    vault.saveListeners.remove(schedule);
    for (final t in transports) {
      t.removeListener(notifyListeners);
    }
    super.dispose();
  }
}

/// formatRelative in cloud.js.
String formatRelative(String? iso, DateTime now) {
  final t = iso == null ? null : DateTime.tryParse(iso);
  if (t == null) return tr('unknown');
  final diff = now.difference(t).inMilliseconds;
  if (diff < 60000) return tr('moments ago');
  if (diff < 3600000) return tr('{n}m ago', {'n': diff ~/ 60000});
  if (diff < 86400000) return tr('{n}h ago', {'n': diff ~/ 3600000});
  return tr('{n}d ago', {'n': diff ~/ 86400000});
}
