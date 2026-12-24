import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/vault_crypto.dart';
import 'package:duitful/pro/license.dart';
import 'package:duitful/pro/paywall_sheet.dart';
import 'package:duitful/pro/pro.dart';
import 'package:duitful/pro/pro_store.dart';
import 'package:duitful/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<VaultKey> fastDerive(String p, String s) =>
    VaultKey.derive(p, s, rounds: 1000);

// A throwaway key pair; the app's real key is in license.dart.
const _pem = '''-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEa4AdZZ8OAsvHSlVM05Eh+NTYyFlD
/NEfDw7M+pyzb0eym0U2OjQ7orYKTSATzxzMXqOkrNMwygx8QdUF3iOHsg==
-----END PUBLIC KEY-----''';
const _good =
    'eyJwcm9kdWN0IjoiZHVpdGZ1bF9wcm8iLCJzdWIiOiJsaWNfMSIsImVtYWlsIjoiYnV5ZXJAZXhhbXBsZS5jb20iLCJyZWYiOiI0MThjMzNiNCIsImlhdCI6MTc4MDAwMDAwMH0.AX1c8LOvAr5x6wpYFUzh3f_V7bwIardNKmqJ5DPQAckzgjfjvoW1MiCiUr8gF5PP9ZwTaYzefrfxrIigtpQpaQ';
const _other =
    'eyJwcm9kdWN0Ijoic29tZXRoaW5nX2Vsc2UifQ.IaGTLeVCMJhjZ7rRVHP__8OXIoB99G-6vyUxSJQLacdIBqTJyYN-8yakk4Pq7bhP3tm1NvABFAMR8fqvNOpyzw';
const _expired =
    'eyJwcm9kdWN0IjoiZHVpdGZ1bF9wcm8iLCJleHAiOjE3MDAwMDAwMDB9.SBlF4jGr6ziETIPifkF-1psho3jF84VIbJIbb2RMpPFV-euGyLfD-SZVWRLG8kARntWfkAZKDd4-dmrOQvZlVg';

class FakeStore implements ProStore {
  final out = StreamController<List<StorePurchase>>.broadcast();
  Map<String, String> sells = {
    'duitful_pro': 'RM 19.90',
    'duitful_pro_launch': 'RM 14.90',
  };
  final bought = <String>[];
  final finished = <String>[];
  String? account;

  /// What the store answers a buy with; null = nothing (time out).
  List<StorePurchase> Function(String sku)? answer = (sku) => [
    StorePurchase(sku: sku, id: 't-$sku'),
  ];
  List<StorePurchase> owned = [];

  @override
  Stream<List<StorePurchase>> get purchases => out.stream;
  @override
  Future<Map<String, String>> prices(Set<String> skus) async => {
    for (final e in sells.entries)
      if (skus.contains(e.key)) e.key: e.value,
  };
  @override
  Future<bool> buy(String sku, {String? account}) async {
    if (!sells.containsKey(sku)) return false;
    this.account = account;
    bought.add(sku);
    final a = answer?.call(sku);
    if (a != null) scheduleMicrotask(() => out.add(a));
    return true;
  }

  @override
  Future<void> restore({String? account}) async {
    if (owned.isNotEmpty) out.add(owned);
  }

  @override
  Future<void> finish(StorePurchase p) async => finished.add(p.id);

  @override
  Future<List<StoreOffer>> offers(Set<String> skus) async => const [];

  @override
  Future<bool> buyOffer(StoreOffer offer, {String? account}) async => false;
}

String _jws(Map<String, Object?> payload) =>
    'h.${base64Url.encode(utf8.encode(jsonEncode(payload))).replaceAll('=', '')}.s';

void main() {
  late VaultController v;
  late FakeStore store;
  late DateTime now;

  Future<ProController> make({bool ios = false}) async {
    final c = ProController(
      vault: v,
      store: store,
      ios: ios,
      clock: () => now,
      random: Random(2),
      verifyTimeout: const Duration(milliseconds: 200),
    );
    await c.loadPrices();
    return c;
  }

  setUp(() async {
    now = DateTime(2026, 12, 12, 10);
    store = FakeStore();
    v = VaultController(
      store: MemoryLocalStore(),
      derive: fastDerive,
      clock: () => now,
      random: Random(4),
    );
    await v.boot();
    await v.setup('1357', '1357');
  });

  group('trial and price', () {
    test('the trial is opt-in, once, 14 days', () {
      final raw = v.state.raw;
      expect(canStartTrial(raw), isTrue);
      expect(isPro(raw, now.millisecondsSinceEpoch), isFalse);
      expect(startTrial(raw, now), isTrue);
      expect(startTrial(raw, now), isFalse);
      expect(isPro(raw, now.millisecondsSinceEpoch), isTrue);
      expect(trialDaysLeft(raw, now), 14);
      final later = now.add(const Duration(days: 13, hours: 23));
      expect(trialDaysLeft(raw, later), 1);
      final over = now.add(const Duration(days: 14));
      expect(isPro(raw, over.millisecondsSinceEpoch), isFalse);
      expect(trialExpired(raw, over), isTrue);
      expect(canStartTrial(raw), isFalse);
    });

    test('LAUNCH100: Android only, while the store sells it', () async {
      final android = await make();
      expect(android.priceLabel, 'RM 14.90');
      final iphone = await make(ios: true);
      expect(iphone.launchPromo, isNull);
      expect(iphone.priceLabel, 'RM 19.90');
      store.sells.remove('duitful_pro_launch');
      final notLive = await make();
      expect(notLive.priceLabel, 'RM 19.90');
      expect(lookupPromo(' launch100 ', now)?.sku, 'duitful_pro_launch');
      expect(lookupPromo('LAUNCH100', DateTime(2027, 5, 15)), isNull);
      expect(
        promoLabelText(lookupPromo('LAUNCH100', now)!),
        'Launch price until 14 May 2027',
      );
    });
  });

  group('store', () {
    test(
      'a purchase unlocks Pro once, with the vault\'s purchase id',
      () async {
        final pro = await make();
        final r = await pro.buy();
        expect(r.ok, isTrue);
        expect(v.state.raw['pro'], isTrue);
        expect(store.finished, ['t-duitful_pro']);
        final id = v.state.raw['purchaseId'] as String;
        expect(store.account, id);
        expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4').hasMatch(id), isTrue);
        expect(pro.welcomeDue, isFalse); // the paywall shows it itself
        // The same id next time.
        await pro.buy();
        expect(store.account, id);
      },
    );

    test('cancelled and failed sheets', () async {
      final pro = await make();
      store.answer = (sku) => [
        StorePurchase(sku: sku, id: 'x', failed: true, cancelled: true),
      ];
      final c = await pro.buy();
      expect(c.cancelled, isTrue);
      expect(v.state.raw['pro'], isNot(true));
      store.answer = (sku) => [
        StorePurchase(
          sku: sku,
          id: 'x',
          failed: true,
          message: 'Card declined',
        ),
      ];
      expect((await pro.buy()).message, 'Card declined');
      store.answer = null;
      expect((await pro.buy()).message, contains('timed out'));
      store.sells.clear();
      expect((await pro.buy()).ok, isFalse);
    });

    test('restore never shows the welcome; a refund locks again', () async {
      final pro = await make();
      store.owned = [
        const StorePurchase(sku: 'duitful_pro', id: 'r1', restored: true),
      ];
      await pro.restore();
      expect(v.state.raw['pro'], isTrue);
      expect(pro.welcomeDue, isFalse);
      // Refunded on the App Store.
      store.out.add([
        StorePurchase(
          sku: 'duitful_pro',
          id: 'r2',
          jws: _jws({'productId': 'duitful_pro', 'revocationDate': 1}),
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(v.state.raw['pro'], isFalse);
      // A web licence keeps it.
      v.state.raw['pro'] = true;
      v.state.raw['license'] = {'token': 't'};
      store.out.add([
        StorePurchase(
          sku: 'duitful_pro',
          id: 'r3',
          jws: _jws({'revocationDate': 1}),
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(v.state.raw['pro'], isTrue);
    });

    test('Ask to Buy approved later gets the welcome once', () async {
      final pro = await make();
      store.out.add([const StorePurchase(sku: 'duitful_pro', id: 'late')]);
      await Future<void>.delayed(Duration.zero);
      expect(v.state.raw['pro'], isTrue);
      expect(pro.welcomeDue, isTrue);
    });
  });

  group('licence', () {
    test('a signed key unlocks; others say why', () {
      final p = verifyLicense(_good, now, pem: _pem);
      expect(p['email'], 'buyer@example.com');
      applyLicense(v.state.raw, _good, p, now);
      expect(v.state.raw['pro'], isTrue);
      expect((v.state.raw['license'] as Map)['ref'], '418c33b4');
      LicenseError err(String t) {
        try {
          verifyLicense(t, now, pem: _pem);
        } on LicenseError catch (e) {
          return e;
        }
        fail('accepted $t');
      }

      expect(err('nonsense').message, 'Malformed key');
      expect(err(_other).message, 'License is for a different product');
      expect(err(_expired).message, startsWith('License has expired'));
      // Signed with another key.
      expect(() => verifyLicense(_good, now), throwsA(isA<LicenseError>()));
      final tampered = 'e30${_good.substring(_good.indexOf('.'))}';
      expect(err(tampered).message, "Signature doesn't match");
    });
  });

  testWidgets('the paywall: reason, price, trial, Maybe later', (tester) async {
    late ProController pro;
    await tester.runAsync(() async => pro = await make());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDuitfulTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () =>
                  openPaywall(ctx, PaywallFeature.savings, pro: pro),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      find.text("You've hit the free limit of 5 goals. Pro tracks unlimited."),
      findsOneWidget,
    );
    expect(find.text('RM 14.90'), findsOneWidget);
    expect(find.text('Unlock Pro — RM 14.90'), findsOneWidget);
    await tester.tap(find.byKey(const Key('paywall-trial')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('paywall')), findsNothing);
    expect(isTrialActive(v.state.raw, now.millisecondsSinceEpoch), isTrue);
    // The trial is offered once.
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('paywall-trial')), findsNothing);
    await tester.tap(find.byKey(const Key('paywall-later')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('paywall')), findsNothing);
  });

  for (final ios in [true, false]) {
    testWidgets('license keys: ${ios ? 'never on iPhone' : 'on Android'}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1206, 3600);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      late ProController pro;
      await tester.runAsync(() async => pro = await make(ios: ios));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDuitfulTheme(Brightness.light),
          home: Scaffold(
            body: ProCard(pro: pro, now: now),
          ),
        ),
      );
      final some = ios ? findsNothing : findsOneWidget;
      expect(find.byKey(const Key('btn-pro-activate')), some);
      expect(find.byKey(const Key('btn-pro-restore')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn-pro-unlock')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('paywall-license')), some);
      expect(find.byKey(const Key('paywall-restore')), findsOneWidget);
    });
  }
}
