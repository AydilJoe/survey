import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

Future<DuitfulState> pumpApp(
  WidgetTester tester, {
  double width = 360,
  double height = 780,
  void Function(Json raw)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = Size(width * 3, height * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(now);
  edit?.call(st.raw);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  return st;
}

Future<void> openIncome(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('kira-bubble')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('radial-income')));
  await tester.pumpAndSettle();
}

Finder get sheet => find.byKey(const Key('income-sheet'));

Finder inSheet(String text) =>
    find.descendant(of: sheet, matching: find.text(text));

Future<void> save(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('income-save')));
  await tester.tap(find.byKey(const Key('income-save')));
  await tester.pumpAndSettle();
}

Future<void> openMore(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('income-more')));
  await tester.pumpAndSettle();
}

void wallets(Json raw) {
  raw['wallets'] = [
    {'id': 'w1', 'name': 'Maybank', 'type': 'bank', 'archived': false},
    {'id': 'w2', 'name': "Touch 'n Go", 'type': 'ewallet', 'archived': false},
  ];
  raw['walletLast'] = 'w2';
}

List<Json> income(DuitfulState st) => (st.raw['income'] as List).cast<Json>();

void main() {
  testWidgets('Income opens from the radial, amount first', (tester) async {
    await pumpApp(tester);
    await openIncome(tester);
    expect(sheet, findsOneWidget);
    expect(find.text('Add income'), findsOneWidget);
    expect(find.text('Amount (MYR)'), findsOneWidget);
    expect(find.text('Save income'), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const Key('income-amount')),
    );
    expect(field.focusNode!.hasFocus, isTrue);
    // Details stay folded until asked for.
    expect(find.byKey(const Key('income-month')), findsNothing);
  });

  testWidgets('income is saved for this month and the sheet says so', (
    tester,
  ) async {
    final st = await pumpApp(tester);
    final before = income(st).length;
    await openIncome(tester);
    await tester.enterText(find.byKey(const Key('income-amount')), '4200');
    await tester.enterText(find.byKey(const Key('income-source')), 'Salary');
    await save(tester);
    expect(sheet, findsNothing);
    expect(find.text('Income added: Salary'), findsOneWidget);
    expect(income(st).length, before + 1);
    final e = income(st).last;
    expect(e['name'], 'Salary');
    expect(e['amount'], 4200);
    expect(e['month'], '2026-12');
    expect(e['repeatNext'], false);
    expect(st.raw['streak']['activityDates'], contains('2026-12-10'));
  });

  testWidgets('no amount or no source keeps the sheet open', (tester) async {
    final st = await pumpApp(tester);
    final before = income(st).length;
    await openIncome(tester);
    await save(tester);
    expect(sheet, findsOneWidget);
    expect(find.text('Enter an amount.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('income-amount')), '50');
    await tester.pump();
    expect(find.text('Enter an amount.'), findsNothing);
    await save(tester);
    expect(find.text('Say where it came from.'), findsOneWidget);
    final src = tester.widget<TextField>(
      find.byKey(const Key('income-source')),
    );
    expect(src.focusNode!.hasFocus, isTrue);
    expect(income(st).length, before);
  });

  testWidgets('a pay day out of range opens the details and says so', (
    tester,
  ) async {
    final st = await pumpApp(tester);
    final before = income(st).length;
    await openIncome(tester);
    await tester.enterText(find.byKey(const Key('income-amount')), '50');
    await tester.enterText(find.byKey(const Key('income-source')), 'Gig');
    await openMore(tester);
    await tester.enterText(find.byKey(const Key('income-day')), '32');
    await openMore(tester); // fold it away again
    expect(find.byKey(const Key('income-day')), findsNothing);
    await save(tester);
    expect(find.byKey(const Key('income-day')), findsOneWidget);
    expect(find.text('A day from 1 to 31.'), findsOneWidget);
    expect(income(st).length, before);
  });

  testWidgets('month, pay day, wallet and repeat are saved', (tester) async {
    final st = await pumpApp(tester, edit: wallets);
    await openIncome(tester);
    await tester.enterText(find.byKey(const Key('income-amount')), '350.50');
    await tester.enterText(find.byKey(const Key('income-source')), 'Freelance');
    await openMore(tester);
    expect(inSheet('December 2026'), findsOneWidget);
    // The wallet starts on the last one used.
    expect(inSheet("Touch 'n Go"), findsOneWidget);
    await tester.tap(find.byKey(const Key('income-month')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('month-11')));
    await tester.pumpAndSettle();
    expect(inSheet('November 2026'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('income-day')), '15');
    await tester.tap(find.byKey(const Key('income-wallet')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maybank').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('income-repeat')));
    await tester.tap(find.byKey(const Key('income-repeat')));
    await tester.pumpAndSettle();
    await save(tester);
    expect(sheet, findsNothing);
    final e = income(st).last;
    expect(e['name'], 'Freelance');
    expect(e['amount'], 350.5);
    expect(e['month'], '2026-11');
    expect(e['day'], 15);
    expect(e['repeatNext'], true);
    expect(e['walletId'], 'w1');
    expect(st.raw['walletLast'], 'w1');
  });

  testWidgets('no wallets: the wallet field stays away', (tester) async {
    await pumpApp(tester, edit: (raw) => raw['wallets'] = []);
    await openIncome(tester);
    await openMore(tester);
    expect(find.byKey(const Key('income-wallet')), findsNothing);
    expect(find.byKey(const Key('income-repeat')), findsOneWidget);
  });

  testWidgets('close and Back leave the vault alone', (tester) async {
    final st = await pumpApp(tester);
    final before = income(st).length;
    await openIncome(tester);
    await tester.enterText(find.byKey(const Key('income-amount')), '10');
    await tester.tap(find.byKey(const Key('income-close')));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    await openIncome(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(income(st).length, before);
  });

  for (final width in [320.0, 412.0]) {
    testWidgets('fits at ${width.toInt()}px with details open', (tester) async {
      await pumpApp(tester, width: width, edit: wallets);
      await openIncome(tester);
      await openMore(tester);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const Key('income-save')));
      final r = tester.getRect(find.byKey(const Key('income-save')));
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(width));
    });
  }
}
