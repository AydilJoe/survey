/// The phone's own small key-value store, the Flutter app's localStorage.
/// Keys are the web app's localStorage keys (`duit-tracker.enc`,
/// `duitful.noPasscode`, …), so moving data over from the Capacitor app is a
/// copy, key for key.
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The encrypted vault record (ENC_KEY in script.js).
const String kEncKey = 'duit-tracker.enc';

/// "1" when the vault opens with [kOpenPasscode] (OPEN_FLAG).
const String kOpenFlag = 'duitful.noPasscode';

/// "1" once fingerprint / face unlock was offered (BIOMETRIC_OFFERED).
const String kBiometricOffered = 'duitful.biometricOffered';

/// "1" while fingerprint / face unlock is on (BIOMETRIC_FLAG).
const String kBiometricFlag = 'duitful.biometric';

abstract class LocalStore {
  Future<String?> get(String key);
  Future<void> set(String key, String value);
  Future<void> remove(String key);
}

/// For tests, and the fallback when the file system is not there.
class MemoryLocalStore implements LocalStore {
  MemoryLocalStore([Map<String, String>? seed]) : data = {...?seed};

  final Map<String, String> data;

  @override
  Future<String?> get(String key) async => data[key];

  @override
  Future<void> set(String key, String value) async => data[key] = value;

  @override
  Future<void> remove(String key) async => data.remove(key);
}

/// One file per key in the app's private support folder. A write goes to a
/// temporary file first and is renamed over the old one, so a crash mid-save
/// leaves the previous vault, never half a file.
class FileLocalStore implements LocalStore {
  FileLocalStore(this.dir);

  final Directory dir;

  static Future<FileLocalStore> open() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}local');
    await dir.create(recursive: true);
    return FileLocalStore(dir);
  }

  File _file(String key) =>
      File('${dir.path}${Platform.pathSeparator}${Uri.encodeComponent(key)}');

  @override
  Future<String?> get(String key) async {
    final f = _file(key);
    return await f.exists() ? f.readAsString() : null;
  }

  @override
  Future<void> set(String key, String value) async {
    final f = _file(key);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(value, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<void> remove(String key) async {
    final f = _file(key);
    if (await f.exists()) await f.delete();
  }
}
