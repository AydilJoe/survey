import 'dart:io';
import 'dart:math';

import 'package:duitful/data/csv.dart';
import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/vault_crypto.dart';
import 'package:duitful/lock/restore.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<VaultKey> fastDerive(String p, String s) =>
    VaultKey.derive(p, s, rounds: 1000);

final day = DateTime(2026, 12, 10, 9);
String golden(String name) => File('test/golden/csv/$name').readAsStringSync();

void main() {
  late MemoryLocalStore store;
  VaultController make() => VaultController(
    store: store,
    derive: fastDerive,
    clock: () => day,
    random: Random(4),
  );

  setUp(() => store = MemoryLocalStore());

  group('restoreCsv', () {
    test('a CSV export becomes a vault without a passcode', () async {
      final v = make();
      await v.boot();
      expect(await v.restoreCsv(golden('rich.csv')), isTrue);
      expect(v.mode, LockMode.open);
      expect(v.isOpenVault, isTrue);
      expect(store.data[kOpenFlag], '1');
      expect(v.restored?.from, 'csv');
      expect(v.state.raw['guideSeen'], isTrue);
      final file = fromCsv(golden('rich.csv')).state;
      for (final k in ['income', 'expenses', 'debts', 'dailyExpenses']) {
        expect(
          (v.state.raw[k] as List).length,
          (file[k] as List).length,
          reason: k,
        );
      }
      // What's stored opens again.
      final again = make();
      await again.boot();
      expect(again.mode, LockMode.open);
      expect(
        (again.state.raw['dailyExpenses'] as List).length,
        (file['dailyExpenses'] as List).length,
      );
    });

    test('a file saved again from Excel still restores', () async {
      final v = make();
      await v.boot();
      expect(await v.restoreCsv('﻿${golden('rich.csv')}'), isTrue);
      expect(v.mode, LockMode.open);
    });

    test('something else is refused and nothing is made', () async {
      final v = make();
      await v.boot();
      expect(await v.restoreCsv('name,amount\nRice,5\n'), isFalse);
      expect(v.error, "$kNotCsv CSV missing 'type' column");
      expect(await v.restoreCsv(''), isFalse);
      expect(v.error, '$kNotCsv Empty CSV');
      expect(v.mode, LockMode.setup);
      expect(store.data.containsKey(kEncKey), isFalse);
    });
  });

  group('setPasscode', () {
    test('checks like setup, then locks with it', () async {
      final v = make();
      await v.boot();
      await v.restoreCsv(golden('rich.csv'));
      expect(await v.setPasscode('0000', '0000'), kOpenRefused);
      expect(await v.setPasscode('12', '12'), kMinDigits);
      expect(await v.setPasscode('1234', '1235'), kNoMatch);
      expect(v.isOpenVault, isTrue);
      expect(await v.setPasscode('1234', '1234'), isNull);
      expect(v.isOpenVault, isFalse);
      expect(store.data.containsKey(kOpenFlag), isFalse);
      v.relock();
      expect(v.mode, LockMode.unlock);
      expect(await v.unlock('1234'), isTrue);
    });
  });

  test('the welcome counts what came back', () {
    final s = DuitfulState.coerce(fromCsv(golden('rich.csv')).state, now: day);
    final raw = s.raw;
    int n(String k) => (raw[k] as List).length;
    final stats = restoredStats(s);
    expect(stats.length, lessThanOrEqualTo(3));
    expect(stats.first, '${n('dailyExpenses')} entries');
    expect(restoredStats(DuitfulState.empty()), ['Your settings']);
    final one = DuitfulState.empty();
    one.raw['debts'] = [
      {'id': 'd1'},
    ];
    one.raw['dailyExpenses'] = List.generate(1234, (i) => {'id': 'e$i'});
    expect(restoredStats(one), ['1,234 entries', '1 debt']);
    expect(restoredFrom('csv'), 'your CSV');
  });

  group('the start screen', () {
    Future<VaultController> pumpApp(WidgetTester tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      addTearDown(tester.view.reset);
      final v = make();
      await tester.runAsync(v.boot);
      await tester.pumpWidget(
        DuitfulApp(vault: v, now: day, themeMode: ThemeMode.light),
      );
      await tester.pumpAndSettle();
      return v;
    }

    Future<void> tapAndWait(WidgetTester tester, Finder f) async {
      await tester.tap(f);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
    }

    tearDown(() => csvPicker = pickCsvWithSelector);

    testWidgets('restore a CSV, welcome back, then a passcode', (tester) async {
      csvPicker = () async => golden('rich.csv');
      final v = await pumpApp(tester);
      expect(find.byKey(const Key('restore-csv')), findsOneWidget);
      await tapAndWait(tester, find.byKey(const Key('restore-csv')));
      expect(find.byKey(const Key('lock')), findsNothing);
      expect(find.byKey(const Key('restore-sheet')), findsOneWidget);
      expect(find.text('Welcome back.'), findsOneWidget);
      expect(find.text('Everything is back from your CSV.'), findsOneWidget);
      for (final s in restoredStats(v.state)) {
        expect(find.text(s), findsOneWidget);
      }
      expect(find.byKey(const Key('restore-no-passcode')), findsOneWidget);

      await tester.tap(find.byKey(const Key('restore-set-passcode')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('passcode-new')), '0000');
      await tester.enterText(find.byKey(const Key('passcode-confirm')), '0000');
      await tapAndWait(tester, find.byKey(const Key('passcode-save')));
      expect(find.byKey(const Key('passcode-error')), findsOneWidget);
      expect(find.text(kOpenRefused), findsOneWidget);
      await tester.enterText(find.byKey(const Key('passcode-new')), '2580');
      await tester.enterText(find.byKey(const Key('passcode-confirm')), '2580');
      await tapAndWait(tester, find.byKey(const Key('passcode-save')));
      expect(find.byKey(const Key('passcode-sheet')), findsNothing);
      expect(v.isOpenVault, isFalse);
      expect(find.byKey(const Key('restore-no-passcode')), findsNothing);

      await tester.tap(find.byKey(const Key('restore-done')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('restore-sheet')), findsNothing);
      expect(find.byKey(const Key('home-hero')), findsOneWidget);
    });

    testWidgets('a file that isn\'t an export says so', (tester) async {
      csvPicker = () async => 'hello,world\n';
      await pumpApp(tester);
      await tapAndWait(tester, find.byKey(const Key('restore-csv')));
      expect(find.byKey(const Key('lock')), findsOneWidget);
      expect(find.text("$kNotCsv CSV missing 'type' column"), findsOneWidget);
    });

    testWidgets('no file picked: nothing happens', (tester) async {
      csvPicker = () async => null;
      await pumpApp(tester);
      await tapAndWait(tester, find.byKey(const Key('restore-csv')));
      expect(find.byKey(const Key('lock')), findsOneWidget);
      expect(find.byKey(const Key('lock-error')), findsNothing);
    });

    testWidgets('a picker that fails says so', (tester) async {
      csvPicker = () async => throw StateError('denied');
      await pumpApp(tester);
      await tapAndWait(tester, find.byKey(const Key('restore-csv')));
      expect(find.text("Couldn't open that file."), findsOneWidget);
    });

    testWidgets('the restore is offered only before there is a vault', (
      tester,
    ) async {
      final v = make();
      await v.boot();
      await v.setup('1234', '1234');
      v.relock();
      await pumpApp(tester);
      expect(find.byKey(const Key('restore-csv')), findsNothing);
    });
  });
}
