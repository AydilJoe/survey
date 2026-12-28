// The same for the live Android build 2.2.0 (Play versionCode 1045690,
// commit d8bec7d8): test/fixtures/live220 was made by that commit's own
// code, from the 2.1.4 fixture plus "Count only my share" switched on for
// three bills, repayments into each wallet, and the setup's reminder.
// Made-up people only.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duitful/data/coerce.dart';
import 'package:duitful/data/csv.dart';
import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/upkeep.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/wallets.dart';
import 'package:duitful/main.dart';
import 'package:duitful/split/split_core.dart';
import 'package:duitful/split/split_mine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'upgrade_from_live_test.dart' show fastDerive, lost;

String read(String name) =>
    File('test/fixtures/live220/$name').readAsStringSync();
Json fixture(String name) => jsonDecode(read(name)) as Json;

Map<String, double> balances(Json st) => {
  for (final w in walletsList(st))
    '${w['id']}': walletBalance(st, w, '2026-12-28'),
};

final day = DateTime(2026, 12, 28, 13);

void main() {
  testWidgets('a 2.2.0 vault opens unchanged, both ways', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final store = MemoryLocalStore(
      fixture('store-220.json').cast<String, String>(),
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
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('whats-new')), findsOneWidget);
    await tester.tap(find.byKey(const Key('whats-new-done')));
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
    // The update's own news comes once, and closing it is all it asks.
    expect(find.byKey(const Key('whats-new')), findsNothing);
    final old = fixture('raw-220.json');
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
    expect(balances(v.state.raw), fixture('balances-220.json'));
    expect(
      SplitBook(v.state, now: day).outList.where(isMine),
      hasLength(3),
      reason: 'the switch stays where it was',
    );
  });

  test('its CSV is written and read the same', () {
    // The CSV says when it was made; the rest is byte for byte.
    expect(toCsv(fixture('raw-220.json')), read('csv-220.csv'));
    final back = fromCsv(read('csv-220.csv'), coercer: Coercer(now: day)).state;
    renderUpkeep(DuitfulState(back), day);
    expect(balances(back), fixture('balances-220.json'));
  });
}
