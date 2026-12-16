import 'dart:math';

import 'package:duitful/data/biometric.dart';
import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/vault_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'web_vector.dart';

/// 1,000 rounds keep the tests quick; the format is otherwise the vault's.
Future<VaultKey> fastDerive(String p, String s) =>
    VaultKey.derive(p, s, rounds: 1000);

class FakeBiometric implements BiometricGate {
  FakeBiometric({this.can = true});
  bool can;
  String? kept;
  bool scanOk = true;
  @override
  Future<bool> available() async => can;
  @override
  Future<bool> enable(String passcode) async {
    if (!scanOk) return false;
    kept = passcode;
    return true;
  }

  @override
  Future<String?> unlock() async => scanOk ? kept : null;
  @override
  Future<void> disable() async => kept = null;
}

void main() {
  late MemoryLocalStore store;
  late DateTime now;
  VaultController make({BiometricGate? bio}) => VaultController(
    store: store,
    derive: fastDerive,
    clock: () => now,
    random: Random(7),
    biometric: bio ?? const NoBiometricGate(),
  );

  setUp(() {
    store = MemoryLocalStore();
    now = DateTime(2026, 12, 10, 9);
  });

  test('a new phone starts at Get started', () async {
    final v = make();
    await v.boot();
    expect(v.mode, LockMode.setup);
    expect(v.unlocked, isFalse);
  });

  test('passcodes are checked in the web app\'s order', () {
    String? p(String a, [String? b]) =>
        VaultController.passcodeProblem(a, b ?? a);
    expect(p('0000'), kOpenRefused);
    expect(p('12ab'), kNumbersOnly);
    expect(p('123'), kMinDigits);
    expect(p('1234', '1235'), kNoMatch);
    expect(p('1234'), isNull);
    expect(VaultController.passcodeProblem('0000', '0000', open: true), isNull);
  });

  test('set a passcode, lock, unlock', () async {
    final v = make();
    await v.boot();
    expect(await v.setup('1234', '1234'), isTrue);
    expect(v.mode, LockMode.open);
    expect(store.data[kEncKey], isNotNull);
    expect(store.data[kOpenFlag], isNull);

    v.state.raw['income'] = [
      {'id': 'i1', 'name': 'Salary', 'amount': 5200, 'month': '2026-12'},
    ];
    await v.save();
    v.relock();
    expect(v.mode, LockMode.unlock);
    expect(v.state.income, isEmpty); // nothing decrypted is kept

    expect(await v.unlock('9999'), isFalse);
    expect(v.error, kWrongPasscode);
    expect(await v.unlock('1234'), isTrue);
    expect(v.error, isNull);
    expect(v.state.income.single['name'], 'Salary');
  });

  test('a refused passcode stays on the form with the reason', () async {
    final v = make();
    await v.boot();
    expect(await v.setup('0000', '0000'), isFalse);
    expect(v.error, kOpenRefused);
    expect(v.mode, LockMode.setup);
    expect(store.data, isEmpty);
  });

  test('Get started: encrypted under 0000, opens itself next time', () async {
    final v = make();
    await v.boot();
    await v.setup(kOpenPasscode, kOpenPasscode, open: true);
    expect(store.data[kOpenFlag], '1');
    v.relock(); // nothing to lock
    expect(v.mode, LockMode.open);

    final again = make();
    await again.boot();
    expect(again.mode, LockMode.open);
    expect(again.isOpenVault, isTrue);
  });

  test('a stale no-passcode flag falls back to the passcode screen', () async {
    store.data[kEncKey] = webRecord;
    store.data[kOpenFlag] = '1';
    final v = make();
    await v.boot();
    expect(v.mode, LockMode.unlock);
    expect(store.data[kOpenFlag], isNull);
  });

  test('opens a vault the web app wrote (250,000 rounds)', () async {
    store.data[kEncKey] = webRecord;
    final v = VaultController(store: store, clock: () => now);
    await v.boot();
    expect(v.mode, LockMode.unlock);
    expect(await v.unlock('2468'), isTrue);
    expect(v.state.income.single['name'], 'Salary');
    expect(v.state.raw['note'], 'Nasi lemak ✓'); // unknown keys survive
  });

  test('save stamps the device and time, keeps the salt', () async {
    final v = make();
    await v.boot();
    await v.setup('1234', '1234');
    final salt = VaultRecord.tryParse(store.data[kEncKey])!.salt;
    v.state.raw['futureField'] = {'kept': true};
    await v.save();
    final rec = VaultRecord.tryParse(store.data[kEncKey])!;
    expect(rec.salt, salt);
    final plain = await (await fastDerive('1234', rec.salt)).decrypt(rec);
    plain as Map;
    expect(
      plain['deviceId'],
      matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab]')),
    );
    expect(plain['lastEditedAt'], now.toUtc().toIso8601String());
    expect(plain['futureField'], {'kept': true});
  });

  test('locks again after 10 seconds away, not before', () async {
    final v = make();
    await v.boot();
    await v.setup('1234', '1234');
    v.appHidden();
    now = now.add(const Duration(seconds: 5));
    v.appShown();
    expect(v.mode, LockMode.open);
    v.appHidden();
    now = now.add(const Duration(seconds: 11));
    v.appShown();
    expect(v.mode, LockMode.unlock);
  });

  test('reset wipes the vault and starts over', () async {
    final bio = FakeBiometric();
    final v = make(bio: bio);
    await v.boot();
    await v.setup('1234', '1234');
    await v.answerBiometricOffer(enable: true);
    v.relock();
    await v.resetAndWipe();
    expect(v.mode, LockMode.setup);
    expect(store.data.containsKey(kEncKey), isFalse);
    expect(store.data.containsKey(kBiometricFlag), isFalse);
    expect(bio.kept, isNull);
  });

  test(
    'a new passcode re-encrypts; turning it off opens without one',
    () async {
      final v = make();
      await v.boot();
      await v.setup('1234', '1234');
      await v.rekey('5678');
      expect(await v.passcodeMatches('1234'), isFalse);
      expect(await v.passcodeMatches('5678'), isTrue);
      await v.rekey(kOpenPasscode, open: true);
      expect(store.data[kOpenFlag], '1');
      final again = make();
      await again.boot();
      expect(again.mode, LockMode.open);
    },
  );

  test('fingerprint unlock: offered once, then opens the vault', () async {
    final bio = FakeBiometric();
    final v = make(bio: bio);
    await v.boot();
    await v.setup('1234', '1234');
    expect(v.offerBiometricFor, '1234');
    expect(await v.answerBiometricOffer(enable: true), isTrue);
    expect(v.biometricOn, isTrue);
    expect(store.data[kBiometricOffered], '1');

    v.relock();
    expect(await v.biometricUnlock(), isTrue);
    expect(v.mode, LockMode.open);

    // A new passcode is handed to the scanner too.
    await v.rekey('5678');
    expect(bio.kept, '5678');

    // Never offered twice.
    v.relock();
    await v.unlock('5678');
    expect(v.offerBiometricFor, isNull);
  });

  test('a kept passcode that no longer opens switches the scan off', () async {
    final bio = FakeBiometric()..kept = '0001';
    store.data[kBiometricFlag] = '1';
    store.data[kEncKey] = (await (await fastDerive(
      '1234',
      VaultKey.newSalt(Random(1)),
    )).encrypt(emptyStateJson())).encode();
    final v = make(bio: bio);
    await v.boot();
    expect(v.biometricOn, isTrue);
    expect(await v.biometricUnlock(), isFalse);
    expect(v.biometricOn, isFalse);
    expect(v.mode, LockMode.unlock);
  });

  test('no scanner, no offer', () async {
    final v = make(bio: FakeBiometric(can: false));
    await v.boot();
    await v.setup('1234', '1234');
    expect(v.offerBiometricFor, isNull);
  });

  test('a read-only vault for previews never writes', () async {
    final v = VaultController.unlocked(DuitfulState.empty());
    expect(v.mode, LockMode.open);
    await v.save();
    expect((v.store as MemoryLocalStore).data, isEmpty);
  });
}
