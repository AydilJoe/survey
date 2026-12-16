// The encrypted vault record, byte-for-byte the web app's format
// (app/script.js: deriveKey, encryptWith, decryptRecord):
//
//   { "v": 1, "salt": b64(16 bytes), "iv": b64(12 bytes), "cipher": b64 }
//
// The key is PBKDF2-HMAC-SHA256 over the passcode, 250,000 rounds, 256 bits;
// the cipher is AES-256-GCM over the state JSON, with WebCrypto's layout
// (ciphertext followed by the 16-byte tag). Keeping the same format means a
// vault, an iCloud / Drive backup or the Capacitor app's own record opens in
// either app with the same passcode.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

const int kPbkdf2Rounds = 250000;
const int kSaltBytes = 16;
const int kIvBytes = 12;
const int kTagBytes = 16;

/// A vault without a passcode still encrypts, under this fixed code, so
/// storage, backups and restore stay one path (OPEN_PASSCODE in script.js).
/// Nobody may choose it as their own passcode.
const String kOpenPasscode = '0000';

class VaultRecord {
  const VaultRecord({
    required this.salt,
    required this.iv,
    required this.cipher,
  });

  final String salt;
  final String iv;
  final String cipher;

  Map<String, Object> toJson() => {
    'v': 1,
    'salt': salt,
    'iv': iv,
    'cipher': cipher,
  };

  String encode() => jsonEncode(toJson());

  /// Null when the text is not a vault record.
  static VaultRecord? tryParse(String? text) {
    if (text == null || text.isEmpty) return null;
    try {
      final j = jsonDecode(text);
      if (j is! Map) return null;
      final salt = j['salt'], iv = j['iv'], cipher = j['cipher'];
      if (salt is! String || iv is! String || cipher is! String) return null;
      return VaultRecord(salt: salt, iv: iv, cipher: cipher);
    } catch (_) {
      return null;
    }
  }
}

/// A key derived from a passcode and the salt it was derived with.
class VaultKey {
  VaultKey._(this._key, this.salt);

  final SecretKey _key;
  final String salt;

  static final _aes = AesGcm.with256bits();

  /// Derive the key for [passcode] and a record's base64 [salt]. Slow on
  /// purpose (250k rounds); call once per unlock.
  /// [rounds] is for tests only: a vault is always [kPbkdf2Rounds].
  static Future<VaultKey> derive(
    String passcode,
    String salt, {
    int rounds = kPbkdf2Rounds,
  }) async {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: rounds,
      bits: 256,
    );
    final key = await pbkdf2.deriveKeyFromPassword(
      password: passcode,
      nonce: base64Decode(salt),
    );
    return VaultKey._(key, salt);
  }

  /// A new random salt, base64.
  static String newSalt([Random? random]) =>
      base64Encode(_randomBytes(kSaltBytes, random));

  Future<VaultRecord> encrypt(Object? state, [Random? random]) async {
    final iv = _randomBytes(kIvBytes, random);
    final plain = utf8.encode(jsonEncode(state));
    final box = await _aes.encrypt(plain, secretKey: _key, nonce: iv);
    final out = Uint8List(box.cipherText.length + kTagBytes)
      ..setAll(0, box.cipherText)
      ..setAll(box.cipherText.length, box.mac.bytes);
    return VaultRecord(
      salt: salt,
      iv: base64Encode(iv),
      cipher: base64Encode(out),
    );
  }

  /// Seals raw bytes as WebCrypto's AES-GCM does (the cipher text with its
  /// tag at the end): the receipt photos, base64 like the web app's.
  Future<({String iv, String ct})> sealBytes(
    List<int> plain, [
    Random? random,
  ]) async {
    final iv = _randomBytes(kIvBytes, random);
    final box = await _aes.encrypt(plain, secretKey: _key, nonce: iv);
    final out = Uint8List(box.cipherText.length + kTagBytes)
      ..setAll(0, box.cipherText)
      ..setAll(box.cipherText.length, box.mac.bytes);
    return (iv: base64Encode(iv), ct: base64Encode(out));
  }

  /// Opens what [sealBytes] (or the web app) sealed; throws [VaultLocked]
  /// when this key didn't seal it.
  Future<Uint8List> openBytes(String iv, String ct) async {
    final all = base64Decode(ct);
    if (all.length < kTagBytes) throw const VaultLocked();
    final box = SecretBox(
      all.sublist(0, all.length - kTagBytes),
      nonce: base64Decode(iv),
      mac: Mac(all.sublist(all.length - kTagBytes)),
    );
    try {
      return Uint8List.fromList(await _aes.decrypt(box, secretKey: _key));
    } on SecretBoxAuthenticationError {
      throw const VaultLocked();
    }
  }

  /// The decoded state. Throws [VaultLocked] when the passcode is wrong.
  Future<Object?> decrypt(VaultRecord rec) async {
    final iv = base64Decode(rec.iv);
    final all = base64Decode(rec.cipher);
    if (all.length < kTagBytes) throw const VaultLocked();
    final box = SecretBox(
      all.sublist(0, all.length - kTagBytes),
      nonce: iv,
      mac: Mac(all.sublist(all.length - kTagBytes)),
    );
    try {
      final plain = await _aes.decrypt(box, secretKey: _key);
      return jsonDecode(utf8.decode(plain));
    } on SecretBoxAuthenticationError {
      throw const VaultLocked();
    }
  }
}

class VaultLocked implements Exception {
  const VaultLocked();
  @override
  String toString() => 'Wrong passcode';
}

Uint8List _randomBytes(int n, [Random? random]) {
  final r = random ?? Random.secure();
  return Uint8List.fromList(List<int>.generate(n, (_) => r.nextInt(256)));
}
