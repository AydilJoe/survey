// Bank alerts and the quick-add notification on channel `duitful/capture`
// (NotificationListenerPlugin.java, Android only). The listener keeps each
// alert in an encrypted store until the app drains it, so alerts that arrive
// while the app is closed are kept. Anything missing or failing means "no
// alerts": the app carries on as before.
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import 'capture_queue.dart' show CaptureData;

/// What Settings → Bank alerts → Check auto-capture shows. Facts only, no text.
class CaptureStatus {
  const CaptureStatus({
    required this.accessGranted,
    required this.batteryUnrestricted,
    required this.connectedAt,
    required this.disconnectedAt,
    required this.stored,
    required this.log,
    this.manufacturer = '',
    this.model = '',
    this.sdk = 0,
  });
  final bool accessGranted;
  final bool batteryUnrestricted;
  final int connectedAt;
  final int disconnectedAt;
  final int stored;

  /// What the listener did with each alert: package, time, outcome.
  final List<({String pkg, int at, String result})> log;
  final String manufacturer;
  final String model;
  final int sdk;
}

/// A tap on the quick-add notification or the widget, as the store keeps
/// it: {a: amount, c: category, t: time}. quickAddToPending reads it.
typedef QuickAddItem = Map<String, Object?>;

/// The kit the app uses; tests put a fake here.
CaptureKit captureKit = Platform.isAndroid
    ? ChannelCaptureKit()
    : Platform.isIOS
    ? const IosQuickAddKit()
    : const NoCaptureKit();

abstract class CaptureKit {
  /// False on iPhone and the web: no bank-alert capture there.
  bool get available;
  Future<bool> isEnabled();
  Future<void> openSettings();
  Future<List<CaptureData>> drainCaptured();
  Future<List<QuickAddItem>> drainQuickAdd();
  Future<CaptureStatus?> status();
  Future<void> setPendingCount(int count);
  Future<void> setStrings(Map<String, String> strings);

  /// Kira's picture on the always-there notification (a PNG), or null for
  /// the notification as it was.
  Future<void> setKira(Uint8List? png);

  /// The always-there quick-add notification: whether it's on.
  Future<bool> quickAddOn();

  /// Turns it on or off; returns whether Android will show it.
  Future<bool> setQuickAdd(bool on);

  /// A new alert reached the store (or, with queued false, could not be
  /// stored and carries its own text).
  Stream<({CaptureData data, bool queued})> get nudges;
}

class NoCaptureKit implements CaptureKit {
  const NoCaptureKit();
  @override
  bool get available => false;
  @override
  Future<bool> isEnabled() async => false;
  @override
  Future<void> openSettings() async {}
  @override
  Future<List<CaptureData>> drainCaptured() async => const [];
  @override
  Future<List<QuickAddItem>> drainQuickAdd() async => const [];
  @override
  Future<CaptureStatus?> status() async => null;
  @override
  Future<void> setPendingCount(int count) async {}
  @override
  Future<void> setStrings(Map<String, String> strings) async {}
  @override
  Future<void> setKira(Uint8List? png) async {}
  @override
  Future<bool> quickAddOn() async => false;
  @override
  Future<bool> setQuickAdd(bool on) async => false;
  @override
  Stream<({CaptureData data, bool queued})> get nudges => const Stream.empty();
}

/// iPhone: no bank alerts, but Siri / Shortcuts "Log a spend" queues
/// entries the same shape as Android's quick add (DuitfulQuickAddQueue).
class IosQuickAddKit extends NoCaptureKit {
  const IosQuickAddKit();
  static const _ch = MethodChannel('duitful/kit');

  @override
  Future<List<QuickAddItem>> drainQuickAdd() async {
    try {
      final r = await _ch.invokeMethod<List<Object?>>('drainQuickAdd');
      return [
        for (final m in r ?? const [])
          if (m is Map) m.cast<String, Object?>(),
      ];
    } on Object {
      return const [];
    }
  }
}

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
String _str(Object? v) => v == null ? '' : '$v';

class ChannelCaptureKit implements CaptureKit {
  ChannelCaptureKit() {
    _ch.setMethodCallHandler((call) async {
      if (call.method != 'notification') return;
      final m = call.arguments;
      if (m is! Map) return;
      _nudges.add((
        data: (
          pkg: _str(m['package']),
          title: _str(m['title']),
          text: _str(m['text']),
          postedAt: DateTime.now().millisecondsSinceEpoch,
        ),
        queued: m['queued'] != false,
      ));
    });
  }

  static const _ch = MethodChannel('duitful/capture');
  final _nudges =
      StreamController<({CaptureData data, bool queued})>.broadcast();

  @override
  bool get available => true;

  @override
  Stream<({CaptureData data, bool queued})> get nudges => _nudges.stream;

  @override
  Future<bool> isEnabled() async {
    try {
      return await _ch.invokeMethod<bool>('isEnabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await _ch.invokeMethod<void>('openSettings');
    } catch (_) {}
  }

  @override
  Future<List<CaptureData>> drainCaptured() async {
    try {
      final items = await _ch.invokeListMethod<Object?>('drainCaptured') ?? [];
      return [
        for (final it in items)
          if (it is Map)
            (
              pkg: _str(it['p']),
              title: _str(it['ti']),
              text: _str(it['tx']),
              postedAt: _int(it['t']),
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<QuickAddItem>> drainQuickAdd() async {
    try {
      final items = await _ch.invokeListMethod<Object?>('drainQuickAdd') ?? [];
      return [
        for (final it in items)
          if (it is Map) it.map((k, v) => MapEntry('$k', v)),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<CaptureStatus?> status() async {
    try {
      final m = await _ch.invokeMapMethod<String, Object?>('captureStatus');
      if (m == null) return null;
      final log = m['log'];
      return CaptureStatus(
        accessGranted: m['accessGranted'] == true,
        batteryUnrestricted: m['batteryUnrestricted'] != false,
        connectedAt: _int(m['connectedAt']),
        disconnectedAt: _int(m['disconnectedAt']),
        stored: _int(m['stored']),
        log: [
          if (log is List)
            for (final r in log)
              if (r is Map)
                (pkg: _str(r['p']), at: _int(r['t']), result: _str(r['r'])),
        ],
        manufacturer: _str(m['manufacturer']),
        model: _str(m['model']),
        sdk: _int(m['sdk']),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> setPendingCount(int count) async {
    try {
      await _ch.invokeMethod<void>('setPendingCount', {'count': count});
    } catch (_) {}
  }

  @override
  Future<void> setStrings(Map<String, String> strings) async {
    try {
      await _ch.invokeMethod<void>('setStrings', {'strings': strings});
    } catch (_) {}
  }

  @override
  Future<void> setKira(Uint8List? png) async {
    try {
      await _ch.invokeMethod<void>('setKira', {'png': png});
    } catch (_) {}
  }

  @override
  Future<bool> quickAddOn() async {
    try {
      final m = await _ch.invokeMapMethod<String, Object?>('quickAddState');
      return m?['enabled'] == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setQuickAdd(bool on) async {
    try {
      final m = await _ch.invokeMapMethod<String, Object?>(
        on ? 'enableQuickAddNotification' : 'disableQuickAddNotification',
      );
      return m?['permitted'] == true;
    } catch (_) {
      return false;
    }
  }
}
