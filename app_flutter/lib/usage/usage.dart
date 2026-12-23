/// Usage counts: which screens and steps people use, never what they type
/// or any amount. Sent to duitful.app only after the person has seen the
/// notice on Home and tapped "Keep on"; "Turn off" (there or in Settings)
/// stops it, clears what is waiting and asks the server to forget this
/// install. The server keeps only names on its allow-list
/// (api/_lib/usage/events.js); anything else is dropped there too.
///
/// What leaves the phone: a random install ID made here (not the purchase
/// ID), the platform, the app version, whether this is a tester's install or
/// one from the store ([Usage.source]), and events like
/// {n: "screen_open", d: "2026-12-17", k: {screen: "debts"}}.
///
/// Kept per phone, outside the vault, so a backup never carries it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/local_store.dart';

const String kUsageUrl = 'https://duitful.app/api/admin/ops/?op=usage-ingest';

const String kUsageIdKey = 'duitful.usage.id';
const String kUsageChoiceKey = 'duitful.usage.choice';
const String kUsageQueueKey = 'duitful.usage.q';
const String kUsageDayKey = 'duitful.usage.day';
const String kUsageForgetKey = 'duitful.usage.forget';
const String kUsageTesterKey = 'duitful.usage.tester';

/// At most this many events wait on the phone; the oldest go first.
const int kUsageQueueCap = 200;

/// At most this many go in one send (the server's own limit).
const int kUsageBatch = 50;

/// The person's answer to the notice.
enum UsageChoice { unset, on, off }

/// Set in main on Android and iOS. Null in tests and on desktop, where
/// [track] does nothing.
Usage? usage;

/// Counts one event, if counting is not off. Props must be on the server's
/// allow-list.
void track(String name, [Map<String, String>? props]) =>
    usage?.track(name, props);

/// The same, at most once a day for this exact event and props.
void trackDaily(String name, [Map<String, String>? props]) =>
    usage?.trackDaily(name, props);

class Usage extends ChangeNotifier {
  Usage({
    required this.store,
    required this.platform,
    required this.version,
    this.installer = '',
    http.Client? client,
    DateTime Function()? clock,
    Random? random,
    this.url = kUsageUrl,
  }) : _client = client ?? http.Client(),
       _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure();

  final LocalStore store;

  /// 'android' or 'ios'.
  final String platform;
  String version;

  /// What installed the app, as package_info_plus names it. Empty until the
  /// platform answers, or when it doesn't say.
  String installer;
  final String url;
  final http.Client _client;
  final DateTime Function() _clock;
  final Random _random;

  String _id = '';
  UsageChoice _choice = UsageChoice.unset;
  final List<Map<String, Object>> _queue = [];
  String _seenDay = '';
  final Set<String> _seen = {};
  bool _loaded = false;
  bool _tester = false;
  bool _sending = false;
  Timer? _saveSoon;

  String get id => _id;
  UsageChoice get choice => _choice;
  bool get loaded => _loaded;

  /// The "This is a test phone" switch in Settings, hidden until the version
  /// line there is tapped seven times (Android only).
  bool get tester => _tester;

  /// Whether the switch above is offered: Google Play names itself for every
  /// install and never says which track, so only the tester can tell us.
  /// TestFlight says so by itself.
  bool get canMarkTester => platform == 'android';

  /// 'test' for a tester's install, 'store' for one from the App Store or
  /// Google Play, and empty when the phone can't tell (nothing is sent then).
  String get source => switch ((platform, installer)) {
    ('android', _) when _tester => 'test',
    ('android', 'com.android.vending') => 'store',
    ('ios', 'com.apple.testflight') => 'test',
    ('ios', 'com.apple') => 'store',
    _ => '',
  };

  /// The notice on Home waits for an answer.
  bool get asking => _loaded && _choice == UsageChoice.unset;

  @visibleForTesting
  List<Map<String, Object>> get queue => List.unmodifiable(_queue);

  String _day(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}-'
      '${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';

  /// Reads what this phone kept. The first start makes the install ID and
  /// counts first_open.
  Future<void> start() async {
    final early = List<Map<String, Object>>.of(_queue);
    _queue.clear();
    try {
      _id = await store.get(kUsageIdKey) ?? '';
      _choice = switch (await store.get(kUsageChoiceKey)) {
        'on' => UsageChoice.on,
        'off' => UsageChoice.off,
        _ => UsageChoice.unset,
      };
      _tester = await store.get(kUsageTesterKey) == '1';
      final q = await store.get(kUsageQueueKey);
      if (q != null && q.isNotEmpty && _choice != UsageChoice.off) {
        for (final e in jsonDecode(q) as List) {
          _queue.add((e as Map).cast<String, Object>());
        }
      }
      final d = await store.get(kUsageDayKey);
      if (d != null && d.isNotEmpty) {
        final m = jsonDecode(d) as Map;
        _seenDay = '${m['d'] ?? ''}';
        _seen.addAll(((m['s'] as List?) ?? const []).map((e) => '$e'));
      }
    } catch (_) {
      // A damaged file starts the counts over; it never stops the app.
    }
    final fresh = _id.isEmpty;
    if (fresh) {
      _id = List.generate(
        16,
        (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      await store.set(kUsageIdKey, _id);
    }
    _loaded = true;
    if (fresh) track('first_open');
    if (_choice != UsageChoice.off) {
      for (final e in early) {
        _queue.add(e);
      }
      _trim();
    }
    await _save();
    notifyListeners();
  }

  void track(String name, [Map<String, String>? props]) =>
      _track(name, props, false);

  void trackDaily(String name, [Map<String, String>? props]) =>
      _track(name, props, true);

  void _track(String name, Map<String, String>? props, bool oncePerDay) {
    if (_choice == UsageChoice.off) return;
    final now = _clock();
    final day = _day(now);
    if (oncePerDay) {
      if (_seenDay != day) {
        _seenDay = day;
        _seen.clear();
      }
      final key = [name, ...?props?.entries.map((e) => '${e.key}=${e.value}')]
          .join('|');
      if (!_seen.add(key)) return;
    }
    _queue.add({
      'n': name,
      'd': day,
      if (props != null && props.isNotEmpty) 'k': props,
    });
    _trim();
    if (_loaded) {
      _saveSoon?.cancel();
      _saveSoon = Timer(const Duration(seconds: 2), _save);
    }
  }

  void _trim() {
    if (_queue.length > kUsageQueueCap) {
      _queue.removeRange(0, _queue.length - kUsageQueueCap);
    }
  }

  Future<void> _save() async {
    _saveSoon?.cancel();
    try {
      await store.set(kUsageQueueKey, jsonEncode(_queue));
      await store.set(
        kUsageDayKey,
        jsonEncode({'d': _seenDay, 's': _seen.toList()}),
      );
    } catch (_) {}
  }

  /// The answer to the notice, or the Settings switch.
  Future<void> setChoice(UsageChoice choice) async {
    if (choice == UsageChoice.unset) return;
    _choice = choice;
    await store.set(kUsageChoiceKey, choice == UsageChoice.on ? 'on' : 'off');
    if (choice == UsageChoice.off) {
      _queue.clear();
      _seen.clear();
      await _save();
      await store.set(kUsageForgetKey, '1');
    } else {
      await store.remove(kUsageForgetKey);
    }
    notifyListeners();
    await flush();
  }

  /// The "This is a test phone" switch. Goes with the next counts sent.
  Future<void> setTester(bool on) async {
    _tester = on;
    notifyListeners();
    if (on) {
      await store.set(kUsageTesterKey, '1');
    } else {
      await store.remove(kUsageTesterKey);
    }
  }

  /// Sends what is waiting, if counting is on. Called when the app goes to
  /// the background. Anything that fails stays for next time.
  Future<void> flush() async {
    if (!_loaded || _sending || _id.isEmpty) return;
    _sending = true;
    try {
      if (_choice == UsageChoice.off) {
        if (await store.get(kUsageForgetKey) == '1') {
          final r = await _post({'id': _id, 'forget': true});
          if (r == 200) await store.remove(kUsageForgetKey);
        }
        return;
      }
      if (_choice != UsageChoice.on) return;
      while (_queue.isNotEmpty) {
        final batch = _queue.take(kUsageBatch).toList();
        final r = await _post({
          'id': _id,
          'p': platform,
          'v': version,
          if (source.isNotEmpty) 't': source,
          'e': batch,
        });
        // 400: the server will never take this batch, so drop it.
        if (r == 200 || r == 400) {
          _queue.removeRange(0, batch.length);
          await _save();
        } else {
          break;
        }
      }
    } finally {
      _sending = false;
    }
  }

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

/// The tier name the server knows, from the app's KiraTier name
/// (proTaste is someone who owns Pro).
String usageTier(String kiraTier) => switch (kiraTier) {
  'aiplus' => 'aiplus',
  'trial' => 'trial',
  'free' => 'free',
  _ => 'pro',
};

/// PaywallFeature.name → the server's snake_case.
String usageSnake(String camel) => camel.replaceAllMapped(
  RegExp('[A-Z]'),
  (m) => '_${m.group(0)!.toLowerCase()}',
);
