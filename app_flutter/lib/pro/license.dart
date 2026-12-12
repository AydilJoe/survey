/// Web licences (verifyLicense in app/pro.js): `<payload>.<signature>`,
/// both base64url, the signature ECDSA P-256 / SHA-256 over the payload
/// text in WebCrypto's raw r‖s form, made by api/billplz with the private
/// key that pairs with [kLicensePublicKeyPem].
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import '../data/state.dart';

const kLicensePublicKeyPem = '''-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEAA9RWb3uCMtVZWIVCQXAmEKpBwH0
stz6FAJVVkgALENTdj+Ge2JXuORpNgl2SttWZkqJx/nNe1X/BRa9ee6cdg==
-----END PUBLIC KEY-----''';

class LicenseError implements Exception {
  const LicenseError(this.message);
  final String message;
  @override
  String toString() => message;
}

Uint8List _b64url(String s) => base64Url.decode(base64Url.normalize(s));

BigInt _int(List<int> bytes) =>
    bytes.fold(BigInt.zero, (a, b) => (a << 8) | BigInt.from(b));

ECPublicKey _publicKey(String pem) {
  final body = pem
      .replaceAll('-----BEGIN PUBLIC KEY-----', '')
      .replaceAll('-----END PUBLIC KEY-----', '')
      .replaceAll(RegExp(r'\s+'), '');
  final der = base64.decode(body);
  // A P-256 SPKI ends with the 65-byte uncompressed point 04‖X‖Y.
  final point = der.sublist(der.length - 65);
  final curve = ECCurve_secp256r1();
  return ECPublicKey(curve.curve.decodePoint(point), curve);
}

/// The payload, or a [LicenseError] saying what is wrong (the web's words).
Json verifyLicense(
  String raw,
  DateTime now, {
  String pem = kLicensePublicKeyPem,
}) {
  final token = raw.trim();
  final dot = token.indexOf('.');
  if (dot < 1) throw const LicenseError('Malformed key');
  final payloadB64 = token.substring(0, dot);
  final Uint8List sig;
  try {
    sig = _b64url(token.substring(dot + 1));
  } catch (_) {
    throw const LicenseError('Malformed key');
  }
  var valid = false;
  if (sig.length == 64) {
    final signer = ECDSASigner(SHA256Digest())
      ..init(false, PublicKeyParameter<ECPublicKey>(_publicKey(pem)));
    valid = signer.verifySignature(
      Uint8List.fromList(utf8.encode(payloadB64)),
      ECSignature(_int(sig.sublist(0, 32)), _int(sig.sublist(32))),
    );
  }
  if (!valid) throw const LicenseError("Signature doesn't match");
  Object? payload;
  try {
    payload = jsonDecode(utf8.decode(_b64url(payloadB64)));
  } catch (_) {
    throw const LicenseError('Payload not readable');
  }
  if (payload is! Map) throw const LicenseError('Payload not readable');
  final p = payload.cast<String, Object?>();
  final product = p['product'];
  if (product != null && product != '' && product != 'duitful_pro') {
    throw const LicenseError('License is for a different product');
  }
  final exp = p['exp'];
  if (exp is num && exp < now.millisecondsSinceEpoch ~/ 1000) {
    throw const LicenseError(
      'License has expired — contact hello@duitful.app to reissue',
    );
  }
  return p;
}

/// activateLicenseToken's change to the state.
void applyLicense(Json raw, String token, Json payload, DateTime now) {
  raw['pro'] = true;
  raw['license'] = {
    'token': token.trim(),
    'sub': payload['sub'],
    'email': payload['email'],
    'ref': payload['ref'],
    'iat': payload['iat'],
    'activatedAt': now.millisecondsSinceEpoch,
  };
}
