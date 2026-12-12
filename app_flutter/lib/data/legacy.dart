/// Moving data over from the Capacitor app ("Moving data over" in
/// docs/flutter-plan.md).
///
/// The Flutter app replaces the Capacitor app under the same app ID, so
/// that app's WebView storage is still on the phone: the vault in
/// localStorage (`duit-tracker.enc`, encrypted with the person's passcode)
/// and the receipt photos kept for tax in IndexedDB. Nothing in Flutter can
/// open those files directly, so a hidden WebView is opened at the old
/// app's own address, where it sees them, and assets/legacy_move.js reads
/// them out. It only reads: the old storage stays as it was, so a later
/// version can read it again.
///
/// This is the way in for people who never opened a bridge update; restore
/// from iCloud, Google Drive or a CSV file is the other.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'local_store.dart';
import 'state.dart';
import 'vault_crypto.dart';

/// Set once the old storage was looked at: "moved {origin}" when the vault
/// came over from there, "none" when there was nothing to bring. A vault
/// wiped later in this app is never brought back.
const kLegacyChecked = 'duitful.legacyChecked';

/// Set once the receipt photos came over: how many.
const kLegacyReceipts = 'duitful.legacyReceipts';

/// The old app's addresses on this platform, in the order tried. Android's
/// Capacitor serves https://localhost (`androidScheme` in
/// capacitor.config.json); http first came before that setting. iPhone's is
/// capacitor://localhost.
List<String> legacyOrigins(TargetPlatform platform) => switch (platform) {
  TargetPlatform.android => const ['https://localhost', 'http://localhost'],
  TargetPlatform.iOS => const ['capacitor://localhost'],
  _ => const [],
};

/// The old app's own keys that stay on the old phone side: its fingerprint
/// unlock (the passcode it kept sits in the old app's keychain entry, so
/// this app offers fingerprint again after the first unlock), its cloud
/// sign-in caches, the plain store from before encryption and debug.
const _notCopied = {
  'duitful.biometric',
  'duitful.biometricOffered',
  'duitful.biometricUnlock',
  'duit-tracker.drive',
  'duit-tracker.icloud',
  'duit-tracker.icloud-web',
  'duit-tracker.v1',
  'duitful.debug',
  kLegacyChecked,
  kLegacyReceipts,
};

/// Which of the old localStorage keys come over: the vault, whether it
/// opens without a passcode, and the phone's own choices (language, theme,
/// sounds, what was already seen), key for key.
bool legacyKeyCopied(String key) =>
    key.startsWith('duit') && !_notCopied.contains(key);

/// Runs the script in a hidden WebView at an address.
abstract class LegacyWebView {
  /// Runs [script] at [origin], handing each message it sends to
  /// [onMessage]; true once it says "done", false when it failed, the
  /// address can't be opened or it went quiet.
  Future<bool> run(
    String origin,
    String script,
    void Function(Json message) onMessage, {
    Duration timeout,
  });
}

/// The platform side: MainActivity.kt on Android, AppDelegate.swift on
/// iPhone, over the `duitful/legacy` channel. Elsewhere (tests, desktop)
/// every run fails quietly.
class ChannelLegacyWebView implements LegacyWebView {
  ChannelLegacyWebView();

  static const _channel = MethodChannel('duitful/legacy');
  final _sessions = <int, (void Function(Json), Completer<bool>)>{};
  var _next = 0;
  var _listening = false;

  @override
  Future<bool> run(
    String origin,
    String script,
    void Function(Json message) onMessage, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (!_listening) {
      _channel.setMethodCallHandler(_incoming);
      _listening = true;
    }
    final id = ++_next;
    final done = Completer<bool>();
    _sessions[id] = (onMessage, done);
    try {
      final started = await _channel.invokeMethod<bool>('run', {
        'session': id,
        'origin': origin,
        'script': script,
      });
      if (started != true) return false;
      return await done.future.timeout(timeout, onTimeout: () => false);
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } finally {
      _sessions.remove(id);
      try {
        await _channel.invokeMethod<void>('stop', {'session': id});
      } catch (_) {}
    }
  }

  Future<Object?> _incoming(MethodCall call) async {
    if (call.method != 'message') return null;
    final args = call.arguments;
    if (args is! Map) return null;
    final s = _sessions[args['session']];
    final body = args['body'];
    if (s == null || body is! String) return null;
    final (onMessage, done) = s;
    Object? msg;
    try {
      msg = jsonDecode(body);
    } catch (_) {
      return null;
    }
    if (msg is! Map || done.isCompleted) return null;
    switch (msg['kind']) {
      case 'done':
        done.complete(true);
      case 'failed':
        done.complete(false);
      default:
        onMessage(msg.cast<String, dynamic>());
    }
    return null;
  }
}

/// What looking for the old app's data found.
enum LegacyMove {
  /// This app already has a vault: nothing looked at.
  here,

  /// The vault came over.
  moved,

  /// Nothing to bring (or it was looked at before).
  nothing,

  /// The old storage couldn't be read this time; the next start tries
  /// again.
  unreadable,
}

class LegacyMover {
  LegacyMover({
    required this.store,
    required this.web,
    required this.origins,
    required this.loadScript,
  });

  /// The app's own store, where the vault and choices are copied to.
  final LocalStore store;
  final LegacyWebView web;
  final List<String> origins;

  /// assets/legacy_move.js.
  final Future<String> Function() loadScript;

  Future<String> _script(String mode) async =>
      'window.__duitfulMoveMode = ${jsonEncode(mode)};\n'
      '${await loadScript()}';

  /// On a start with no vault: bring the old app's vault and choices over.
  Future<LegacyMove> moveVault() async {
    if (await store.get(kEncKey) != null) return LegacyMove.here;
    if (await store.get(kLegacyChecked) != null) return LegacyMove.nothing;
    if (origins.isEmpty) return LegacyMove.nothing;
    final script = await _script('storage');
    var allRead = true;
    for (final origin in origins) {
      Map<String, String>? data;
      final ok = await web.run(origin, script, (m) {
        final d = m['data'];
        if (m['kind'] == 'storage' && d is Map) {
          data = {
            for (final MapEntry(:key, :value) in d.entries)
              if (key is String && value is String) key: value,
          };
        }
      });
      final got = data;
      if (!ok || got == null) {
        allRead = false;
        continue;
      }
      if (VaultRecord.tryParse(got[kEncKey]) == null) continue;
      // The vault last: a start cut short mid-copy finds no vault and
      // copies again.
      for (final MapEntry(:key, :value) in got.entries) {
        if (key != kEncKey && legacyKeyCopied(key)) {
          await store.set(key, value);
        }
      }
      await store.set(kEncKey, got[kEncKey]!);
      await store.set(kLegacyChecked, 'moved $origin');
      return LegacyMove.moved;
    }
    if (!allRead) return LegacyMove.unreadable;
    await store.set(kLegacyChecked, 'none');
    return LegacyMove.nothing;
  }

  /// After the vault came over: the receipt photos, into [dir], one file
  /// each, still encrypted with the vault's key as the old app sealed them.
  /// How many came, or null when there was nothing to do or it failed (the
  /// next start tries again; a photo already copied is written again).
  Future<int?> moveReceipts(Directory dir) async {
    final checked = await store.get(kLegacyChecked);
    if (checked == null || !checked.startsWith('moved ')) return null;
    if (await store.get(kLegacyReceipts) != null) return null;
    final origin = checked.substring('moved '.length);
    await dir.create(recursive: true);
    var count = 0;
    final ok = await web.run(origin, await _script('receipts'), (m) {
      if (m['kind'] != 'receipt') return;
      final id = m['id'], iv = m['iv'], ct = m['ct'];
      if (id is! String || id.isEmpty || iv is! String || ct is! String) {
        return;
      }
      File(
        '${dir.path}${Platform.pathSeparator}${Uri.encodeComponent(id)}.json',
      ).writeAsStringSync(
        jsonEncode({
          'id': id,
          'iv': iv,
          'ct': ct,
          'type': m['type'] is String ? m['type'] : 'image/jpeg',
          'at': m['at'] is num ? m['at'] : 0,
        }),
        flush: true,
      );
      count++;
    }, timeout: const Duration(minutes: 3));
    if (!ok) return null;
    await store.set(kLegacyReceipts, '$count');
    return count;
  }
}
