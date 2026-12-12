/// Fingerprint / face unlock. Like the web app's native shells, the passcode
/// itself is kept in the phone's secure store (Keychain on iPhone, Keystore
/// on Android), only on this device, and read back after a successful scan.
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

abstract class BiometricGate {
  /// The phone can scan and has a fingerprint or face enrolled.
  Future<bool> available();

  /// Scan, then keep [passcode]. False when the scan was cancelled or the
  /// phone refused to store it.
  Future<bool> enable(String passcode);

  /// Scan, then hand back the kept passcode; null when cancelled or none.
  Future<String?> unlock();

  Future<void> disable();
}

/// No scanner: tests and platforms without one.
class NoBiometricGate implements BiometricGate {
  const NoBiometricGate();
  @override
  Future<bool> available() async => false;
  @override
  Future<bool> enable(String passcode) async => false;
  @override
  Future<String?> unlock() async => null;
  @override
  Future<void> disable() async {}
}

class DeviceBiometricGate implements BiometricGate {
  DeviceBiometricGate({LocalAuthentication? auth, FlutterSecureStorage? store})
    : _auth = auth ?? LocalAuthentication(),
      _store =
          store ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.unlocked_this_device,
            ),
          );

  final LocalAuthentication _auth;
  final FlutterSecureStorage _store;
  static const _key = 'duitful.passcode';

  @override
  Future<bool> available() async {
    try {
      if (!await _auth.isDeviceSupported()) return false;
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _scan(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
      );
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> enable(String passcode) async {
    if (!await _scan('Turn on unlock with fingerprint or face')) return false;
    try {
      await _store.write(key: _key, value: passcode);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> unlock() async {
    if (!await _scan('Unlock Duitful')) return null;
    try {
      return await _store.read(key: _key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> disable() async {
    try {
      await _store.delete(key: _key);
    } catch (_) {}
  }
}
