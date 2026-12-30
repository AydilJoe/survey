// The same for the live 2.2.2 build (Play versionCode 1048299, commit
// c3edc1c4): test/fixtures/live222 was made by that commit's own code, which
// opened the 2.2.1 fixture on 2 January 2027. January's salary and rent have
// no wallet, like December's; Tuition kept its own. Made-up people only.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duitful/data/coerce.dart';
import 'package:duitful/data/copied_wallets.dart';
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
    File('test/fixtures/live222/$name').readAsStringSync();
Json fixture(String name) => jsonDecode(read(name)) as Json;

const bank = '00000000-0000-4000-8000-000000000002';
final day = DateTime(2027, 1, 2, 9);

Map<String, double> balances(Json st, [String on = '2027-01-02']) => {
  for (final w in walletsList(st)) '${w['id']}': walletBalance(st, w, on),
};

void main() {
  testWidgets('a 2.2.2 vault opens unchanged, both ways', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final v = VaultController(
      store: MemoryLocalStore(fixture('store-222.json').cast<String, String>()),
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
    // The copies without a wallet: asked about, and closed here.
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
    final old = fixture('raw-222.json');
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
    expect(balances(v.state.raw), fixture('balances-222.json'));
  });

  test('its CSV is written and read the same', () {
    expect(toCsv(fixture('raw-222.json')), read('csv-222.csv'));
    final back = fromCsv(read('csv-222.csv'), coercer: Coercer(now: day)).state;
    renderUpkeep(DuitfulState(back), day);
    expect(balances(back), fixture('balances-222.json'));
  });

  test('each answer, on its balances', () {
    final old = fixture('raw-222.json');
    double after(CopiedAnswer a, DateTime day) {
      final st = jsonCopy(old) as Json;
      answerCopiedRows(st, a, DateTime(2027, 1, 2, 9));
      final on = day.toIso8601String().substring(0, 10);
      return balances(st, on)[bank]! - balances(old, on)[bank]!;
    }

    final today = DateTime(2027, 1, 2);
    final end = DateTime(2027, 1, 31);
    // December's salary and rent, and January's rent; then January's salary.
    expect(after(CopiedAnswer.all, today), closeTo(6000 - 2 * 1450.5, 0.001));
    expect(after(CopiedAnswer.all, end), closeTo(2 * 6000 - 2 * 1450.5, 0.001));
    // Today's balance is right: only January's salary is to come.
    expect(after(CopiedAnswer.next, today), closeTo(0, 0.001));
    expect(after(CopiedAnswer.next, end), closeTo(6000, 0.001));
    expect(after(CopiedAnswer.none, end), closeTo(0, 0.001));
  });
}
