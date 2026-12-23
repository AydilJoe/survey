// Opening a vault saved by the live build (2.0.0, Play versionCode 1030392,
// commit 996f039e) in this build. The files in test/fixtures/live were made
// by that commit's own code: the web app's rich golden vault, coerced,
// opened and saved through its VaultController and app shell on 10 Dec 2026
// (store-*.json is the phone's store, raw-*.json the vault as saved).
//   done:    someone who finished setup.
//   wallets: someone who left setup on a page this build no longer has.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/vault_crypto.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<VaultKey> fastDerive(String p, String s) =>
    VaultKey.derive(p, s, rounds: 1000);

Object? fixture(String name) =>
    jsonDecode(File('test/fixtures/live/$name').readAsStringSync());

/// Where [now] differs from [old], as paths. Keys only [now] has are fine:
/// a newer build may add its own.
List<String> lost(Object? old, Object? now, [String at = '']) {
  if (old is Map) {
    if (now is! Map) return ['$at: was a map, now ${now.runtimeType}'];
    return [
      for (final k in old.keys) ...lost(old[k], now[k], '$at/$k'),
    ];
  }
  if (old is List) {
    if (now is! List) return ['$at: was a list, now ${now.runtimeType}'];
    if (old.length != now.length) {
      return ['$at: ${old.length} items, now ${now.length}'];
    }
    return [
      for (var i = 0; i < old.length; i++) ...lost(old[i], now[i], '$at[$i]'),
    ];
  }
  if (old is num && now is num) {
    return old.toDouble() == now.toDouble() ? [] : ['$at: $old, now $now'];
  }
  return old == now ? [] : ['$at: $old, now $now'];
}

void main() {
  Future<(VaultController, MemoryLocalStore)> open(
    WidgetTester tester,
    String variant,
    DateTime day,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final store = MemoryLocalStore(
      (fixture('store-$variant.json') as Map).cast<String, String>(),
    );
    final v = VaultController(
      store: store,
      derive: fastDerive,
      clock: () => day,
      random: Random(3),
    );
    await tester.runAsync(v.boot);
    await tester.pumpWidget(
      DuitfulApp(vault: v, now: day, themeMode: ThemeMode.light),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lock-input')), '2580');
    await tester.tap(find.byKey(const Key('lock-submit')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    return (v, store);
  }

  Future<void> tabs(WidgetTester tester) async {
    for (final t in ['monthly', 'debts', 'savings', 'home']) {
      await tester.tap(find.byKey(Key('tab-$t')).first, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'the $t tab');
    }
  }

  testWidgets('the same day: every tab opens and nothing saved is lost', (
    tester,
  ) async {
    final day = DateTime(2026, 12, 10, 21);
    final (v, store) = await open(tester, 'done', day);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('home-hero')), findsOneWidget);
    await tabs(tester);
    await tester.runAsync(() async {
      await v.save();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    // What the live build saved is all still there, to the last figure
    // (the time of the last save is this save's own).
    expect(
      lost(fixture('raw-done.json'), v.state.raw),
      ['/lastEditedAt: 2026-12-10T09:00:00.000Z, now 2026-12-10T21:00:00.000Z'],
    );
    // And what this build saved opens again, the same.
    final again = VaultController(
      store: store,
      derive: fastDerive,
      clock: () => day,
      random: Random(3),
    );
    await tester.runAsync(() async {
      await again.boot();
      expect(await again.unlock('2580'), isTrue);
    });
    expect(lost(v.state.raw, again.state.raw), isEmpty);
    expect(lost(again.state.raw, v.state.raw), isEmpty);
  });

  testWidgets('a month later: the new month is made, the old ones kept', (
    tester,
  ) async {
    final day = DateTime(2027, 1, 5, 9);
    final (v, _) = await open(tester, 'done', day);
    expect(tester.takeException(), isNull);
    await tabs(tester);
    final old = fixture('raw-done.json') as Map;
    final now = v.state.raw;
    expect(now['lastOpenedMonth'], '2027-01');
    // Everything entered by hand is as it was; only the month's own upkeep
    // (the new month's copies, the opened month) may differ.
    for (final k in const [
      'debts',
      'dailyExpenses',
      'savings',
      'investments',
      'budgetPools',
      'wallets',
      'walletMoves',
      'split',
      'tax',
      'shariah',
    ]) {
      expect(lost(old[k], now[k], k), isEmpty, reason: k);
    }
    for (final k in const ['income', 'expenses']) {
      final was = (old[k] as List).map(jsonEncode).toSet();
      final has = (now[k] as List).map(jsonEncode).toSet();
      expect(has.containsAll(was), isTrue, reason: '$k of earlier months');
    }
  });

  testWidgets('left mid-setup on a page that is gone: setup carries on', (
    tester,
  ) async {
    final day = DateTime(2026, 12, 10, 21);
    final (v, _) = await open(tester, 'wallets', day);
    expect(tester.takeException(), isNull);
    final o = v.state.raw['onboard'] as Map;
    expect(o['done'], isNot(true));
    // Setup is on screen, on a page this build has, and can be left.
    expect(find.byKey(const Key('setup-next')), findsOneWidget);
    final old = fixture('raw-wallets.json') as Map;
    for (final k in const ['income', 'expenses', 'debts', 'dailyExpenses']) {
      expect(lost(old[k], v.state.raw[k], k), isEmpty, reason: k);
    }
  });
}
