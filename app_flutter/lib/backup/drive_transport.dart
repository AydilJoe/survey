/// Google Drive backup (app/drive-sync.js): one file, `duitful-backup.enc`,
/// in the app's hidden appDataFolder, holding the encrypted record as JSON,
/// with `lastEditedAt` / `deviceId` / `schema` as appProperties.
library;

import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../data/local_store.dart';
import '../i18n.dart';
import 'cloud_backup.dart';

/// app/drive-config.js. Client ids are public.
const kDriveWebClientId =
    '184121637925-il087n9kdirov78ko4jqiuo8t51vphe4.apps.googleusercontent.com';
const kDriveIosClientId =
    '184121637925-7aiidqonv3s7bhpppabi1hssjss8vvn3.apps.googleusercontent.com';
const kDriveScopes = [
  'https://www.googleapis.com/auth/drive.appdata',
  'https://www.googleapis.com/auth/userinfo.email',
];
const kDriveFileName = 'duitful-backup.enc';

/// Where the transport keeps its file id, account and last sync.
const kDriveCacheKey = 'duitful.driveCache';

/// Signing in and the bearer headers; the plugin in the app, a fake in tests.
abstract class DriveAuth {
  bool get available;

  /// Silent sign-in at start; the email when it worked.
  Future<String?> restore();

  /// The account picker; the email.
  Future<String> signIn();
  Future<void> signOut();

  /// Authorization headers for [kDriveScopes], asking if needed.
  Future<Map<String, String>> headers();
}

class DriveTransport extends CloudTransport {
  DriveTransport({
    required this.auth,
    required this.store,
    http.Client? client,
    DateTime Function()? clock,
    Random? random,
  }) : _http = client ?? http.Client(),
       _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure();

  final DriveAuth auth;
  final LocalStore store;
  final http.Client _http;
  final DateTime Function() _clock;
  final Random _random;

  Map<String, Object?> _cache = {};
  bool _signedIn = false;
  CloudStatus _status = const CloudStatus();

  @override
  String get id => 'drive';
  @override
  String get name => 'Google Drive';
  @override
  bool get configured => auth.available;
  @override
  bool get signedIn => _signedIn;
  @override
  CloudStatus get status => _status;
  @override
  String get accountEmail => '${_cache['email'] ?? ''}';

  Future<void> _load() async {
    try {
      final j = jsonDecode(await store.get(kDriveCacheKey) ?? '{}');
      _cache = j is Map ? j.cast<String, Object?>() : {};
    } catch (_) {
      _cache = {};
    }
  }

  Future<void> _save() => store.set(kDriveCacheKey, jsonEncode(_cache));

  void _setStatus(CloudPhase p, String message) {
    _status = CloudStatus(
      phase: p,
      message: message,
      lastSyncedAt: _cache['lastSyncedAt'] as String?,
    );
    notifyListeners();
  }

  /// Start: connected before means a silent sign-in now.
  @override
  Future<void> refresh() async {
    await _load();
    _setStatus(CloudPhase.idle, '');
    if (!configured || _cache['connected'] != true) return;
    try {
      final email = await auth.restore();
      _signedIn = email != null;
      if (email != null && email.isNotEmpty) _cache['email'] = email;
    } catch (_) {
      _signedIn = false;
    }
    notifyListeners();
  }

  @override
  Future<void> signIn() async {
    final email = await auth.signIn();
    _signedIn = true;
    _cache['connected'] = true;
    if (email.isNotEmpty) _cache['email'] = email;
    await _save();
    notifyListeners();
  }

  /// Disconnect: the backup stays in Drive.
  @override
  Future<void> signOut() async {
    try {
      await auth.signOut();
    } catch (_) {}
    _signedIn = false;
    _cache = {};
    await _save();
    _setStatus(CloudPhase.idle, '');
  }

  Future<http.Response> _send(
    String method,
    String url, {
    Map<String, String> extra = const {},
    List<int>? body,
  }) async {
    final req = http.Request(method, Uri.parse(url))
      ..headers.addAll(await auth.headers())
      ..headers.addAll(extra);
    if (body != null) req.bodyBytes = body;
    return http.Response.fromStream(await _http.send(req));
  }

  Future<String?> _fileId() async {
    final cached = _cache['fileId'];
    if (cached is String && cached.isNotEmpty) return cached;
    final q = Uri.encodeQueryComponent(
      "name='$kDriveFileName' and trashed=false",
    );
    final r = await _send(
      'GET',
      'https://www.googleapis.com/drive/v3/files?spaces=appDataFolder&q=$q'
          '&fields=files(id,name,modifiedTime,appProperties)',
    );
    if (r.statusCode != 200) {
      throw Exception('Drive list failed: ${r.statusCode}');
    }
    final files = (jsonDecode(r.body) as Map)['files'];
    if (files is List && files.isNotEmpty) {
      final id = (files.first as Map)['id'] as String;
      _cache['fileId'] = id;
      await _save();
      return id;
    }
    return null;
  }

  Future<void> _forgetFile() async {
    _cache.remove('fileId');
    await _save();
  }

  @override
  Future<CloudMeta?> remoteMeta() async {
    if (!signedIn) return null;
    final fid = await _fileId();
    if (fid == null) return null;
    final r = await _send(
      'GET',
      'https://www.googleapis.com/drive/v3/files/$fid?spaces=appDataFolder'
          '&fields=id,modifiedTime,size,appProperties',
    );
    if (r.statusCode == 404) {
      await _forgetFile();
      return null;
    }
    if (r.statusCode != 200) {
      throw Exception('Drive metadata failed: ${r.statusCode}');
    }
    final j = jsonDecode(r.body) as Map;
    final props = j['appProperties'];
    return CloudMeta(
      lastEditedAt: props is Map ? '${props['lastEditedAt'] ?? ''}' : '',
      modifiedTime: '${j['modifiedTime'] ?? ''}',
    );
  }

  /// buildMultipartBody.
  ({List<int> body, String type}) multipart(
    Map<String, Object?> metadata,
    List<int> bytes,
  ) {
    final boundary = 'duitful_${_random.nextInt(1 << 32).toRadixString(36)}';
    final head = utf8.encode(
      '--$boundary\r\n'
      'Content-Type: application/json; charset=UTF-8\r\n\r\n'
      '${jsonEncode(metadata)}\r\n'
      '--$boundary\r\n'
      'Content-Type: application/octet-stream\r\n\r\n',
    );
    final tail = utf8.encode('\r\n--$boundary--');
    return (
      body: [...head, ...bytes, ...tail],
      type: 'multipart/related; boundary=$boundary',
    );
  }

  @override
  Future<void> upload(
    Map<String, Object?> record,
    Map<String, String> props,
  ) async {
    if (!signedIn) throw Exception(tr('Not signed in to Google Drive'));
    _setStatus(CloudPhase.working, tr('Backing up…'));
    try {
      final fid = await _fileId();
      final meta = <String, Object?>{
        'appProperties': props,
        if (fid == null) 'name': kDriveFileName,
        if (fid == null) 'parents': ['appDataFolder'],
      };
      final mp = multipart(meta, utf8.encode(jsonEncode(record)));
      final r = await _send(
        fid == null ? 'POST' : 'PATCH',
        fid == null
            ? 'https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart&fields=id,modifiedTime'
            : 'https://www.googleapis.com/upload/drive/v3/files/$fid?uploadType=multipart&fields=id,modifiedTime',
        extra: {'Content-Type': mp.type},
        body: mp.body,
      );
      if (r.statusCode != 200) {
        if (r.statusCode == 404) await _forgetFile();
        throw Exception('Drive upload failed: ${r.statusCode}');
      }
      _cache['fileId'] = (jsonDecode(r.body) as Map)['id'];
      _cache['lastSyncedAt'] = _clock().toUtc().toIso8601String();
      await _save();
      _setStatus(CloudPhase.idle, tr('Backed up'));
    } catch (e) {
      _setStatus(CloudPhase.error, tr('Backup failed'));
      rethrow;
    }
  }

  @override
  Future<Map<String, Object?>?> download() async {
    if (!signedIn) throw Exception(tr('Not signed in to Google Drive'));
    _setStatus(CloudPhase.working, tr('Downloading backup…'));
    try {
      final fid = await _fileId();
      if (fid == null) {
        _setStatus(CloudPhase.idle, tr('No remote backup'));
        return null;
      }
      final r = await _send(
        'GET',
        'https://www.googleapis.com/drive/v3/files/$fid?alt=media',
      );
      if (r.statusCode == 404) {
        await _forgetFile();
        _setStatus(CloudPhase.idle, tr('No remote backup'));
        return null;
      }
      if (r.statusCode != 200) {
        throw Exception('Drive download failed: ${r.statusCode}');
      }
      final rec = jsonDecode(utf8.decode(r.bodyBytes));
      _setStatus(CloudPhase.idle, tr('Downloaded'));
      return rec is Map ? rec.cast<String, Object?>() : null;
    } catch (e) {
      _setStatus(CloudPhase.error, tr('Download failed'));
      rethrow;
    }
  }
}
