import 'dart:math';

import 'package:duitful/data/vault_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'web_vector.dart';

/// Hands out 200, 201, … so the IV matches the web vector's.
class _IvRandom implements Random {
  int _n = 200;
  @override
  int nextInt(int max) => _n++ % max;
  @override
  bool nextBool() => false;
  @override
  double nextDouble() => 0;
}

void main() {
  late VaultKey key;
  late VaultRecord rec;

  setUpAll(() async {
    rec = VaultRecord.tryParse(webRecord)!;
    key = await VaultKey.derive('2468', rec.salt);
  });

  test('opens a vault the web app wrote', () async {
    expect(await key.decrypt(rec), webState);
  });

  test('writes the same bytes the web app writes', () async {
    final mine = await key.encrypt(webState, _IvRandom());
    expect(mine.toJson(), VaultRecord.tryParse(webRecord)!.toJson());
  });

  test('a wrong passcode is refused, not garbled', () async {
    final wrong = await VaultKey.derive('1357', rec.salt);
    expect(() => wrong.decrypt(rec), throwsA(isA<VaultLocked>()));
  });

  test('round-trips with a fresh salt and iv', () async {
    final k = await VaultKey.derive(kOpenPasscode, VaultKey.newSalt());
    final r = await k.encrypt({'a': 1, 'b': 'RM 1.00'});
    final again = VaultRecord.tryParse(r.encode())!;
    expect(await k.decrypt(again), {'a': 1, 'b': 'RM 1.00'});
  });

  test('anything else is not a record', () {
    expect(VaultRecord.tryParse(null), isNull);
    expect(VaultRecord.tryParse(''), isNull);
    expect(VaultRecord.tryParse('{"v":1}'), isNull);
    expect(VaultRecord.tryParse('not json'), isNull);
  });
}
