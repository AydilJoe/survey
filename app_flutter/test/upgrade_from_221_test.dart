// The same for the live 2.2.1 build (Play versionCode 1046359, commit
// f60d694e): test/fixtures/live221 was made by that commit's own code from
// the 2.2.0 fixture. Its salary and rent were in Maybank in November and
// 2.2.1 copied both into December without the wallet; Tuition was added in
// December, in Maybank. Made-up people only.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duitful/data/coerce.dart';
import 'package:duitful/data/csv.dart';
import 'package:duitful/data/js.dart';
import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/upkeep.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/wallets.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'upgrade_from_live_test.dart' show fastDerive, lost;

String read(String name) =>
    File('test/fixtures/live221/$name').readAsStringSync();
Json fixture(String name) => jsonDecode(read(name)) as Json;

const bank = '00000000-0000-4000-8000-000000000002';
final day = DateTime(2026, 12, 28, 13);

Map<String, double> balances(Json st, [String on = '2026-12-28']) => {
  for (final w in walletsList(st)) '${w['id']}': walletBalance(st, w, on),
};

List<Json> rows(Json st, String key) => (st[key] as List).cast<Json>();

void main() {
  testWidgets('a 2.2.1 vault opens unchanged, both ways', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final v = VaultController(
      store: MemoryLocalStore(fixture('store-221.json').cast<String, String>()),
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
    // The two copies without a wallet: asked about, and closed here.
    expect(find.byKey(const Key('copied-wallets')), findsOneWidget);
    await tester.tap(find.byKey(const Key('copied-wallets-close')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    if (find.byKey(const Key('whats-new-done')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('whats-new-done')));
      await tester.pumpAndSettle();
    }
    for (final t in ['monthly', 'debts', 'savings', 'home']) {
      await tester.tap(find.byKey(Key('tab-$t')).first, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'the $t tab');
    }
    await tester.runAsync(() async {
      await v.save();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    final old = fixture('raw-221.json');
    expect(lost(old, v.state.raw), isEmpty);
    // The copies 2.2.1 made stay without a wallet: no balance moves.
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
    expect(balances(v.state.raw), fixture('balances-221.json'));
  });

  test('its CSV is written and read the same', () {
    expect(toCsv(fixture('raw-221.json')), read('csv-221.csv'));
    final back = fromCsv(read('csv-221.csv'), coercer: Coercer(now: day)).state;
    renderUpkeep(DuitfulState(back), day);
    expect(balances(back), fixture('balances-221.json'));
  });

  test('the next month: only new rows, and only a kept wallet carries', () {
    final st = fixture('raw-221.json');
    final old = jsonCopy(st) as Json;
    var n = 0;
    renderUpkeep(
      DuitfulState(st),
      DateTime(2027, 1, 31),
      newId: () => 'jan${++n}',
    );
    for (final k in ['income', 'expenses']) {
      expect(
        [
          for (final x in rows(st, k))
            if (x['month'] != '2027-01') x,
        ],
        old[k],
        reason: 'older months stay as they were',
      );
    }
    Json jan(String k, String name) => rows(
      st,
      k,
    ).singleWhere((x) => x['month'] == '2027-01' && x['name'] == name);
    expect(jan('income', 'Tuition')['walletId'], bank);
    expect(jan('income', 'Salary'), isNot(contains('walletId')));
    expect(jan('expenses', 'Rent'), isNot(contains('walletId')));
    expect(
      balances(st, '2027-01-31')[bank]! - balances(old, '2027-01-31')[bank]!,
      800,
    );
  });
}
