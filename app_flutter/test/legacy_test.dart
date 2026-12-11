import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duitful/data/legacy.dart';
import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/vault_crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'web_vector.dart';

Future<VaultKey> fastDerive(String p, String s) =>
    VaultKey.derive(p, s, rounds: 1000);

/// The old app's WebView storage, one per address; null = can't be opened.
class FakeWebView implements LegacyWebView {
  FakeWebView(this.sites);

  final Map<String, Map<String, String>?> sites;
  final receipts = <String, List<Json>>{};
  final runs = <String>[];
  var failReceipts = false;

  @override
  Future<bool> run(
    String origin,
    String script,
    void Function(Json message) onMessage, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    runs.add(origin);
    final site = sites[origin];
    if (site == null) return false;
    expect(script, contains('window.__duitfulMoveMode'));
    if (script.contains('= "receipts"')) {
      if (failReceipts) return false;
      for (final r in receipts[origin] ?? const <Json>[]) {
        onMessage({'kind': 'receipt', ...r});
      }
      return true;
    }
    onMessage({'kind': 'storage', 'data': Map<String, dynamic>.of(site)});
    return true;
  }
}

void main() {
  late MemoryLocalStore store;
  late FakeWebView web;

  LegacyMover mover({List<String>? origins}) => LegacyMover(
    store: store,
    web: web,
    origins: origins ?? legacyOrigins(TargetPlatform.android),
    loadScript: () async => '(function(){ /* legacy_move.js */ })();',
  );

  setUp(() {
    store = MemoryLocalStore();
    web = FakeWebView({});
  });

  group('which keys come over', () {
    test(
      'the vault, open flag and choices; not the old unlock or sign-ins',
      () {
        expect(legacyKeyCopied(kEncKey), isTrue);
        expect(legacyKeyCopied(kOpenFlag), isTrue);
        expect(legacyKeyCopied('duit-tracker.theme'), isTrue);
        expect(legacyKeyCopied('duitful.lang'), isTrue);
        expect(legacyKeyCopied('duitful-review-asked'), isTrue);
        for (final k in [
          kBiometricFlag,
          'duitful.biometricOffered',
          'duitful.biometricUnlock',
          'duit-tracker.drive',
          'duit-tracker.icloud',
          'duit-tracker.icloud-web',
          'duit-tracker.v1',
          'duitful.debug',
          kLegacyChecked,
          kLegacyReceipts,
          'someone-else',
        ]) {
          expect(legacyKeyCopied(k), isFalse, reason: k);
        }
      },
    );

    test('the old addresses per platform', () {
      expect(legacyOrigins(TargetPlatform.android), [
        'https://localhost',
        'http://localhost',
      ]);
      expect(legacyOrigins(TargetPlatform.iOS), ['capacitor://localhost']);
      expect(legacyOrigins(TargetPlatform.linux), isEmpty);
    });
  });

  group('moveVault', () {
    test('brings the vault and choices over, vault last', () async {
      web.sites['https://localhost'] = {
        kEncKey: webRecord,
        'duit-tracker.theme': 'dark',
        'duitful.lang': 'ms',
        'duitful.biometricUnlock': '1',
        'duit-tracker.drive': '{"token":"x"}',
        'other-app': 'x',
      };
      expect(await mover().moveVault(), LegacyMove.moved);
      expect(store.data[kEncKey], webRecord);
      expect(store.data['duit-tracker.theme'], 'dark');
      expect(store.data['duitful.lang'], 'ms');
      expect(store.data.containsKey('duitful.biometricUnlock'), isFalse);
      expect(store.data.containsKey('duit-tracker.drive'), isFalse);
      expect(store.data.containsKey('other-app'), isFalse);
      expect(store.data[kLegacyChecked], 'moved https://localhost');
      expect(web.runs, ['https://localhost']);
    });

    test('this app already has a vault: nothing looked at', () async {
      store.data[kEncKey] = webRecord;
      web.sites['https://localhost'] = {kEncKey: 'other'};
      expect(await mover().moveVault(), LegacyMove.here);
      expect(web.runs, isEmpty);
      expect(store.data[kEncKey], webRecord);
    });

    test('an older http build is found after an empty https', () async {
      web.sites['https://localhost'] = {'duitful.lang': 'zh'};
      web.sites['http://localhost'] = {kEncKey: webRecord};
      expect(await mover().moveVault(), LegacyMove.moved);
      expect(store.data[kLegacyChecked], 'moved http://localhost');
      // Choices come only from where the vault was.
      expect(store.data.containsKey('duitful.lang'), isFalse);
    });

    test('unreadable storage is tried again on the next start', () async {
      // https can't be opened, http has nothing.
      web.sites['http://localhost'] = {};
      expect(await mover().moveVault(), LegacyMove.unreadable);
      expect(store.data.containsKey(kLegacyChecked), isFalse);
      web.sites['https://localhost'] = {kEncKey: webRecord};
      expect(await mover().moveVault(), LegacyMove.moved);
    });

    test('read and empty everywhere: asked once', () async {
      web.sites['https://localhost'] = {};
      web.sites['http://localhost'] = {'duitful.lang': 'ms'};
      expect(await mover().moveVault(), LegacyMove.nothing);
      expect(store.data[kLegacyChecked], 'none');
      expect(store.data.containsKey('duitful.lang'), isFalse);
      web.runs.clear();
      expect(await mover().moveVault(), LegacyMove.nothing);
      expect(web.runs, isEmpty);
    });

    test('a damaged vault is left behind', () async {
      web.sites['https://localhost'] = {kEncKey: '{"v":1,"salt":"x"}'};
      web.sites['http://localhost'] = {};
      expect(await mover().moveVault(), LegacyMove.nothing);
      expect(store.data.containsKey(kEncKey), isFalse);
    });

    test('desktop and tests look nowhere', () async {
      expect(await mover(origins: const []).moveVault(), LegacyMove.nothing);
      expect(store.data, isEmpty);
    });
  });

  group('boot', () {
    test('the old vault opens with the old passcode', () async {
      web.sites['https://localhost'] = {kEncKey: webRecord};
      final v = VaultController(
        store: store,
        clock: () => DateTime(2026, 12, 10, 9),
        legacy: mover(),
      );
      await v.boot();
      expect(v.mode, LockMode.unlock);
      expect(v.movedFromOldApp, isTrue);
      expect(await v.unlock('2468'), isTrue);
      expect(v.state.income.single['name'], 'Salary');
    });

    test('an old vault with no passcode opens by itself', () async {
      final key = await fastDerive(kOpenPasscode, VaultKey.newSalt(Random(3)));
      final rec = (await key.encrypt(webState)).encode();
      web.sites['https://localhost'] = {kEncKey: rec, kOpenFlag: '1'};
      final v = VaultController(
        store: store,
        derive: fastDerive,
        clock: () => DateTime(2026, 12, 10, 9),
        legacy: mover(),
      );
      await v.boot();
      expect(v.mode, LockMode.open);
      expect(v.state.income.single['amount'], 5200);
    });

    test('nothing on the phone: Get started', () async {
      web.sites['https://localhost'] = {};
      web.sites['http://localhost'] = {};
      final v = VaultController(store: store, legacy: mover());
      await v.boot();
      expect(v.mode, LockMode.setup);
      expect(v.movedFromOldApp, isFalse);
    });

    test('a wiped vault never comes back', () async {
      web.sites['https://localhost'] = {kEncKey: webRecord};
      final v = VaultController(store: store, legacy: mover());
      await v.boot();
      await v.resetAndWipe();
      final again = VaultController(store: store, legacy: mover());
      await again.boot();
      expect(again.mode, LockMode.setup);
      expect(again.movedFromOldApp, isFalse);
    });

    test('a broken mover never stops the app', () async {
      final v = VaultController(
        store: store,
        legacy: LegacyMover(
          store: store,
          web: web,
          origins: const ['https://localhost'],
          loadScript: () async => throw StateError('no asset'),
        ),
      );
      await v.boot();
      expect(v.mode, LockMode.setup);
    });
  });

  group('moveReceipts', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('legacy');
    });
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('only after the vault came over', () async {
      expect(await mover().moveReceipts(dir), isNull);
      store.data[kLegacyChecked] = 'none';
      expect(await mover().moveReceipts(dir), isNull);
      expect(web.runs, isEmpty);
    });

    test('each photo kept as sealed, once', () async {
      store.data[kLegacyChecked] = 'moved https://localhost';
      web.sites['https://localhost'] = {};
      web.receipts['https://localhost'] = [
        {'id': 'r1', 'iv': 'aXY=', 'ct': 'Y3Q=', 'type': 'image/png', 'at': 5},
        {'id': 'a/b', 'iv': 'aXY=', 'ct': 'Y3Q='},
        {'id': '', 'iv': 'aXY=', 'ct': 'Y3Q='},
        {'id': 'r3', 'iv': 7, 'ct': 'Y3Q='},
      ];
      expect(await mover().moveReceipts(dir), 2);
      expect(store.data[kLegacyReceipts], '2');
      final r1 = jsonDecode(File('${dir.path}/r1.json').readAsStringSync());
      expect(r1, {
        'id': 'r1',
        'iv': 'aXY=',
        'ct': 'Y3Q=',
        'type': 'image/png',
        'at': 5,
      });
      final ab = jsonDecode(File('${dir.path}/a%2Fb.json').readAsStringSync());
      expect(ab['type'], 'image/jpeg');
      expect(ab['at'], 0);
      web.runs.clear();
      expect(await mover().moveReceipts(dir), isNull);
      expect(web.runs, isEmpty);
    });

    test('a failed read is tried again', () async {
      store.data[kLegacyChecked] = 'moved https://localhost';
      web.sites['https://localhost'] = {};
      web.failReceipts = true;
      expect(await mover().moveReceipts(dir), isNull);
      expect(store.data.containsKey(kLegacyReceipts), isFalse);
      web.failReceipts = false;
      expect(await mover().moveReceipts(dir), 0);
      expect(store.data[kLegacyReceipts], '0');
    });
  });
}
