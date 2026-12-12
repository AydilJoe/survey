/// iCloud backup (app/icloud-sync.js + native/icloud-backup): CloudKit's
/// private database in `iCloud.com.aydiljoe.duitful`, record type `Backup`,
/// record name `duitful-backup`, the body as an asset in `payload`. The body
/// is `{schema: 1, savedAt, appProperties, record}`, the same the Capacitor
/// app writes, so its backup restores here. No sign-in: it works whenever
/// the phone is signed in to iCloud. iPhone only (ios/Runner/AppDelegate).
library;

import 'dart:convert';

import 'package:flutter/services.dart';

import '../data/local_store.dart';
import '../i18n.dart';
import 'cloud_backup.dart';

const kICloudStatusKey = 'duitful.icloudStatus';

/// The native side: `status` → {available, reason}, `read` → {data},
/// `write` {data}. A fake in tests.
abstract class ICloudBridge {
  Future<Map<Object?, Object?>> status();
  Future<String?> read();
  Future<void> write(String data);
}

class ChannelICloudBridge implements ICloudBridge {
  static const _ch = MethodChannel('duitful/icloud');

  @override
  Future<Map<Object?, Object?>> status() async =>
      (await _ch.invokeMethod<Map<Object?, Object?>>('status')) ?? const {};

  @override
  Future<String?> read() async {
    final r = await _ch.invokeMethod<Map<Object?, Object?>>('read');
    final d = r?['data'];
    return d is String && d.isNotEmpty ? d : null;
  }

  @override
  Future<void> write(String data) =>
      _ch.invokeMethod<void>('write', {'data': data});
}

class ICloudTransport extends CloudTransport {
  ICloudTransport({
    required this.bridge,
    required this.store,
    required this.supported,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final ICloudBridge bridge;
  final LocalStore store;

  /// The iPhone app; false elsewhere (Android has no iCloud).
  final bool supported;
  final DateTime Function() _clock;

  bool _available = false;
  String _reason = '';
  String? _lastSynced;
  CloudStatus _status = const CloudStatus();

  // One read serves the meta probe and the download that usually follows.
  ({DateTime at, Map<String, Object?>? body})? _lastRead;
  static const _reuse = Duration(seconds: 30);

  @override
  String get id => 'icloud';
  @override
  String get name => 'iCloud';
  @override
  bool get configured => supported;
  @override
  bool get signedIn => supported && _available;
  @override
  String get unavailableReason => _reason;
  @override
  CloudStatus get status => _status;

  void _setStatus(CloudPhase p, String message) {
    _status = CloudStatus(
      phase: p,
      message: message,
      lastSyncedAt: _lastSynced,
    );
    notifyListeners();
  }

  @override
  Future<void> refresh() async {
    if (!supported) return;
    try {
      final j = jsonDecode(await store.get(kICloudStatusKey) ?? '{}');
      _lastSynced = j is Map ? j['lastSyncedAt'] as String? : null;
    } catch (_) {}
    try {
      final s = await bridge.status();
      _available = s['available'] == true;
      _reason = _available ? '' : '${s['reason'] ?? 'error'}';
    } catch (_) {
      _available = false;
      _reason = 'error';
    }
    _lastRead = null;
    _setStatus(CloudPhase.idle, '');
  }

  Future<Map<String, Object?>?> _readBody() async {
    final last = _lastRead;
    if (last != null && _clock().difference(last.at) < _reuse) return last.body;
    final text = await bridge.read();
    Map<String, Object?>? body;
    if (text != null) {
      try {
        final j = jsonDecode(text);
        if (j is Map && j['record'] is Map) body = j.cast<String, Object?>();
      } catch (_) {}
      if (body == null) throw Exception(tr('The iCloud backup is damaged.'));
    }
    _lastRead = (at: _clock(), body: body);
    return body;
  }

  @override
  Future<CloudMeta?> remoteMeta() async {
    if (!signedIn) return null;
    final body = await _readBody();
    if (body == null) return null;
    final props = body['appProperties'];
    return CloudMeta(
      lastEditedAt: props is Map ? '${props['lastEditedAt'] ?? ''}' : '',
      modifiedTime: '${body['savedAt'] ?? ''}',
    );
  }

  @override
  Future<void> upload(
    Map<String, Object?> record,
    Map<String, String> props,
  ) async {
    if (!signedIn) throw Exception(tr("iCloud isn't available on this iPhone"));
    _setStatus(CloudPhase.working, tr('Backing up…'));
    try {
      final savedAt = _clock().toUtc().toIso8601String();
      final body = <String, Object?>{
        'schema': 1,
        'savedAt': savedAt,
        'appProperties': props,
        'record': record,
      };
      await bridge.write(jsonEncode(body));
      _lastRead = (at: _clock(), body: body);
      _lastSynced = savedAt;
      await store.set(kICloudStatusKey, jsonEncode({'lastSyncedAt': savedAt}));
      _setStatus(CloudPhase.idle, tr('Backed up'));
    } catch (e) {
      _setStatus(CloudPhase.error, _message(e) ?? tr('Backup failed'));
      rethrow;
    }
  }

  @override
  Future<Map<String, Object?>?> download() async {
    if (!signedIn) throw Exception(tr("iCloud isn't available on this iPhone"));
    _setStatus(CloudPhase.working, tr('Downloading backup…'));
    try {
      final body = await _readBody();
      _setStatus(
        CloudPhase.idle,
        body != null ? tr('Downloaded') : tr('No backup in iCloud'),
      );
      final rec = body?['record'];
      return rec is Map ? rec.cast<String, Object?>() : null;
    } catch (e) {
      _setStatus(CloudPhase.error, _message(e) ?? tr('Download failed'));
      rethrow;
    }
  }

  /// The native side's own sentence (already plain English).
  String? _message(Object e) =>
      e is PlatformException && (e.message ?? '').isNotEmpty ? e.message : null;
}
