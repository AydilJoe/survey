/// Crash reports and feedback, sent to duitful.app only when the person says
/// so.
///
/// A crash report waits on the phone. The next time Home shows, a card asks:
/// send it, always send them, or don't. Nothing leaves before that answer.
/// What is in it: the error's type, one reason from a fixed list, stack lines
/// (code names), the screen, the platform, the app and iOS version, and a
/// random ID that only serves to count how many people a crash hits. The
/// error's own message is never sent, because it can quote what was typed
/// (crash_shape.dart).
///
/// The ID is made here with the first crash report sent, is neither the
/// usage-count ID nor the purchase ID, and feedback is never filed with it.
/// Turning "Always send" off asks the server to forget it.
///
/// Kept per phone, outside the vault, so a backup never carries it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/local_store.dart';
import 'crash_shape.dart';

const String kIntakeUrl = 'https://duitful.app/api/admin/ops/?op=intake-ingest';

const String kIntakeIdKey = 'duitful.intake.id';
const String kIntakeAlwaysKey = 'duitful.intake.always';
const String kIntakeQueueKey = 'duitful.intake.q';
const String kIntakeForgetKey = 'duitful.intake.forget';

/// At most this many crash reports wait on the phone; later ones are dropped.
const int kIntakeQueueCap = 5;

/// Set in main on Android and iOS. Null in tests and on desktop.
Intake? intake;

/// Errors that are the network's or the phone's doing, not a fault to fix.
const _notCrashes = {'network', 'timeout'};

class Intake extends ChangeNotifier {
  Intake({
    required this.store,
    required this.platform,
    this.version = '',
    this.os = '',
    http.Client? client,
    Random? random,
    this.url = kIntakeUrl,
  }) : _client = client ?? http.Client(),
       _random = random ?? Random.secure();

  final LocalStore store;

  /// 'android' or 'ios'.
  final String platform;
  String version;

  /// "26.1" on iPhone; empty where the phone doesn't say it plainly.
  final String os;
  final String url;
  final http.Client _client;
  final Random _random;

  /// Where the person is, for a crash report. One of [kCrashScreens].
  String screen = 'lock';

  String _id = '';
  bool _always = false;
  final List<Map<String, Object>> _queue = [];
  final Set<String> _seen = {};
  bool _loaded = false;
  bool _sending = false;

  /// "Always send" is on.
  bool get always => _always;

  /// The card on Home has a report to ask about.
  bool get asking => _loaded && !_always && _queue.isNotEmpty;

  /// The reports that wait, exactly as they would be sent (less the ID).
  List<Map<String, Object>> get waiting => List.unmodifiable(_queue);

  /// Reads what this phone kept, and sends if that was agreed to.
  Future<void> start() async {
    try {
      _id = await store.get(kIntakeIdKey) ?? '';
      _always = await store.get(kIntakeAlwaysKey) == '1';
      final q = await store.get(kIntakeQueueKey);
      if (q != null && q.isNotEmpty) {
        final kept = [
          for (final e in jsonDecode(q) as List)
            (e as Map).cast<String, Object>(),
        ];
        _queue.insertAll(0, kept);
        _seen.addAll(kept.map(_key));
        if (_queue.length > kIntakeQueueCap) {
          _queue.removeRange(kIntakeQueueCap, _queue.length);
        }
      }
    } catch (_) {
      // A damaged file starts over; it never stops the app.
    }
    _loaded = true;
    await _save();
    notifyListeners();
    await flush();
  }

  String _key(Map<String, Object> r) =>
      '${r['type']}|${r['reason']}|${(r['frames'] as List).first}';

  /// Keeps a report of [error]. Never throws and never sends by itself unless
  /// "Always send" is on.
  void record(Object error, StackTrace? stack) {
    try {
      final reason = crashReason(error);
      final frames = crashFrames(stack);
      if (frames.isEmpty || _notCrashes.contains(reason)) return;
      final report = <String, Object>{
        'k': 'crash',
        'type': crashType(error),
        'reason': reason,
        'frames': frames,
        'screen': kCrashScreens.contains(screen) ? screen : 'unknown',
        'v': version.isEmpty ? 'unknown' : version,
      };
      // A fault in a build runs again on every frame: once is enough.
      if (_queue.length >= kIntakeQueueCap || !_seen.add(_key(report))) return;
      _queue.add(report);
      if (!_loaded) return;
      unawaited(_save());
      // The error may have come from the middle of a build.
      scheduleMicrotask(() {
        notifyListeners();
        if (_always) unawaited(flush());
      });
    } catch (_) {
      // Reporting a fault must not make another.
    }
  }

  Future<void> _save() async {
    try {
      await store.set(kIntakeQueueKey, jsonEncode(_queue));
    } catch (_) {}
  }

  /// "Send report" on the card: these reports, this once.
  Future<bool> sendWaiting() => _send();

  /// "Don't send" on the card.
  Future<void> dropWaiting() async {
    _queue.clear();
    await _save();
    notifyListeners();
  }

  /// "Always send" on the card, or the Settings switch. Off goes back to
  /// asking each time and asks the server to forget this phone's ID.
  Future<void> setAlways(bool on) async {
    _always = on;
    await store.set(kIntakeAlwaysKey, on ? '1' : '0');
    if (on) {
      await store.remove(kIntakeForgetKey);
    } else {
      _queue.clear();
      await _save();
      if (_id.isNotEmpty) await store.set(kIntakeForgetKey, '1');
    }
    notifyListeners();
    await flush();
  }

  /// Sends what was agreed to earlier and could not go then.
  Future<void> flush() async {
    if (!_loaded) return;
    if (_always) {
      await _send();
    } else if (_id.isNotEmpty && await store.get(kIntakeForgetKey) == '1') {
      if (await _post({'id': _id, 'forget': true}) == 200) {
        await store.remove(kIntakeForgetKey);
        await store.remove(kIntakeIdKey);
        _id = '';
      }
    }
  }

  Future<bool> _send() async {
    if (_sending) return false;
    _sending = true;
    var ok = true;
    try {
      if (_queue.isNotEmpty && _id.isEmpty) {
        _id = _newId();
        await store.set(kIntakeIdKey, _id);
      }
      while (_queue.isNotEmpty) {
        final r = _queue.first;
        final code = await _post({
          'id': _id,
          'p': platform,
          if (os.isNotEmpty) 'os': os,
          ...r,
        });
        // 400: the server will never take this one, so drop it.
        if (code != 200 && code != 400) {
          ok = false;
          break;
        }
        _queue.remove(r);
        await _save();
      }
    } finally {
      _sending = false;
      notifyListeners();
    }
    return ok;
  }

  /// Sends feedback. [text] is already scrubbed and is what the person saw.
  /// It goes with a one-time ID, so it can't be tied to a crash report.
  Future<bool> sendFeedback({
    required String topic,
    required String text,
  }) async {
    final code = await _post({
      'id': _newId(),
      'p': platform,
      'v': version.isEmpty ? 'unknown' : version,
      if (os.isNotEmpty) 'os': os,
      'k': 'feedback',
      'topic': topic,
      'text': text,
    });
    return code == 200;
  }

  String _newId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  Future<int> _post(Map<String, Object> body) async {
    try {
      final r = await _client
          .post(
            Uri.parse(url),
            headers: {'content-type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
      return r.statusCode;
    } catch (_) {
      return 0;
    }
  }
}

/// Listens for errors nothing caught. What the app did with them before stays
/// the same.
void watchCrashes(Intake i) {
  final inFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    if (!details.silent) i.record(details.exception, details.stack);
    inFlutter?.call(details);
  };
  final elsewhere = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    i.record(error, stack);
    return elsewhere?.call(error, stack) ?? false;
  };
}

/// "26.1" out of iOS's "Version 26.1 (Build 23B85)".
String iosVersion(String said) =>
    RegExp(r'^Version (\d{1,3}(?:\.\d{1,3}){0,2})\b').firstMatch(said)?[1] ??
    '';
