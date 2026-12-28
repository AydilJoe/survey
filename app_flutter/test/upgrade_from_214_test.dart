// The same for the live Android build 2.1.4 (Play versionCode 1041593,
// commit 90ab609c): test/fixtures/live214 was made by that commit's own
// code, from the 2.0.0 fixture plus splits of every kind (paid, part paid,
// cancelled, by item, linked to a spend, a loan, a request), repayments in
// two wallets and in none, and ordinary moves. Made-up people only.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duitful/data/coerce.dart';
import 'package:duitful/data/csv.dart';
import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/upkeep.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/vault_crypto.dart';
import 'package:duitful/data/wallets.dart';
import 'package:duitful/main.dart';
import 'package:duitful/split/split_core.dart';
import 'package:duitful/split/split_mine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'upgrade_from_live_test.dart' show fastDerive, lost;

String read(String name) =>
    File('test/fixtures/live214/$name').readAsStringSync();
Json fixture(String name) => jsonDecode(read(name)) as Json;

Map<String, double> balances(Json st) => {
  for (final w in walletsList(st))
    '${w['id']}': walletBalance(st, w, '2026-12-26'),
};

final day = DateTime(2026, 12, 26, 21);

void main() {
  testWidgets('a 2.1.4 vault opens unchanged, both ways', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final store = MemoryLocalStore(
      fixture('store-214.json').cast<String, String>(),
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
    for (final t in ['monthly', 'debts', 'savings', 'home']) {
      await tester.tap(find.byKey(Key('tab-$t')).first, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'the $t tab');
    }
    await tester.runAsync(() async {
      await v.save();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    final old = fixture('raw-214.json');
    // Nothing lost or changed, and nothing new on a record either.
    expect(lost(old, v.state.raw), isEmpty);
    for (final k in const [
      'split',
      'dailyExpenses',
      'income',
      'expenses',
      'debts',
      'savings',
      'wallets',
      'walletMoves',
    ]) {
      expect(lost(v.state.raw[k], old[k], k), isEmpty, reason: k);
    }
    expect(balances(v.state.raw), fixture('balances-214.json'));
    expect(
      SplitBook(v.state, now: day).outList.any(isMine),
      isFalse,
      reason: 'the switch is never on by itself',
    );
  });

  test('its CSV is written and read the same', () {
    // The CSV says when it was made; the rest is byte for byte.
    expect(toCsv(fixture('raw-214.json')), read('csv-214.csv'));
    final back = fromCsv(read('csv-214.csv'), coercer: Coercer(now: day)).state;
    renderUpkeep(DuitfulState(back), day);
    expect(balances(back), fixture('balances-214.json'));
  });

  test('every old split can be switched over and back without a sen lost', () {
    final s = DuitfulState(fixture('raw-214.json'));
    final before = balances(s.raw);
    double spent() => s.dailyExpenses.fold(0, (a, e) => a + numOf(e['amount']));
    double came() => s.income.fold(0, (a, e) => a + numOf(e['amount']));
    final spentBefore = spent(), cameBefore = came();
    final b = SplitBook(s, now: day);
    final can = [
      for (final r in b.outList)
        if (mineAllowed(s.raw, r)) r,
    ];
    expect(can, hasLength(4));
    for (final r in can) {
      b.countOnlyMine(r, true);
      renderUpkeep(s, day);
      expect(balances(s.raw), before, reason: '${r['title']}');
    }
    expect(spent(), lessThan(spentBefore));
    expect(came(), lessThan(cameBefore));
    for (final r in can) {
      b.countOnlyMine(r, false);
      renderUpkeep(s, day);
      expect(balances(s.raw), before, reason: '${r['title']} back');
    }
    expect(spent(), closeTo(spentBefore, 0.001));
    expect(came(), closeTo(cameBefore, 0.001));
  });
}
