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
  DuitfulState? state,
  void Function(Json raw)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = Size(width * 3, height * 3);
  addTearDown(tester.view.reset);
  final st = state ?? sampleState(now);
  edit?.call(st.raw);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  return st;
}

Future<void> openMoneyOut(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('kira-bubble')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('radial-outflow')));
  await tester.pumpAndSettle();
}

Finder get sheet => find.byKey(const Key('money-out-sheet'));

Future<void> save(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('money-out-save')));
  await tester.tap(find.byKey(const Key('money-out-save')));
  await tester.pumpAndSettle();
}

/// The vault with a goal, two wallets and a pool, so every field shows.
void rich(Json raw) {
  raw['savings'] = [
    {'id': 'g1', 'name': 'Emergency fund', 'target': 5000, 'current': 100},
  ];
  raw['wallets'] = [
    {'id': 'w1', 'name': 'Maybank', 'type': 'bank', 'archived': false},
    {'id': 'w2', 'name': "Touch 'n Go", 'type': 'ewallet', 'archived': false},
  ];
  raw['walletLast'] = 'w2';
  (raw['budgetPools'] as List).add({
    'id': 'p1',
    'name': 'Makan',
    'limit': 800,
    'active': true,
  });
}

List<Json> entries(DuitfulState st) => st.dailyExpenses;

void main() {
  testWidgets('Money out opens from the radial, amount first', (tester) async {
    await pumpApp(tester);
    await openMoneyOut(tester);
    expect(sheet, findsOneWidget);
    expect(find.text('Money out'), findsWidgets);
    expect(find.text('Amount (MYR)'), findsOneWidget);
    expect(find.text('Save spend'), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const Key('money-out-amount')),
    );
    expect(field.focusNode!.hasFocus, isTrue);
  });

  testWidgets('a spend is saved, the sheet closes and says so', (tester) async {
    final st = await pumpApp(tester, edit: rich);
    final before = entries(st).length;
    await openMoneyOut(tester);
    await tester.enterText(find.byKey(const Key('money-out-amount')), '12.5');
    await save(tester);
    expect(sheet, findsNothing);
    expect(find.text('Spending added · RM\u00a012.50'), findsOneWidget);
    expect(entries(st).length, before + 1);
    final e = entries(st).last;
    expect(e['kind'], 'expense');
    expect(e['amount'], 12.5);
    expect(e['date'], '2026-12-10');
    expect(e['category'], 'Others');
    // The defaults: the last wallet, the active pool.
    expect(e['walletId'], 'w2');
    expect(e['budgetPoolId'], 'p1');
    // The render upkeep ran: the Debt pool is there.
    expect(
      (st.raw['budgetPools'] as List).any(
        (p) => (p as Map)['system'] == 'debt',
      ),
      isTrue,
    );
  });

  testWidgets('quick amounts add up; an empty amount is refused', (
    tester,
  ) async {
    final st = await pumpApp(tester);
    final before = entries(st).length;
    await openMoneyOut(tester);
    await save(tester);
    expect(find.text('Enter an amount above 0.'), findsOneWidget);
    expect(sheet, findsOneWidget);
    expect(entries(st).length, before);

    await tester.tap(find.byKey(const Key('quick-5')));
    await tester.tap(find.byKey(const Key('quick-10')));
    await tester.pump();
    expect(find.text('15'), findsOneWidget);
    expect(find.text('Enter an amount above 0.'), findsNothing);
  });

  testWidgets('More details: category, note, date, wallet', (tester) async {
    final st = await pumpApp(tester, edit: rich);
    await openMoneyOut(tester);
    expect(find.text("More details · Touch 'n Go"), findsOneWidget);
    await tester.tap(find.byKey(const Key('money-out-more')));
    await tester.pumpAndSettle();
    expect(find.text('Hide details'), findsOneWidget);
    expect(find.text('Paid with'), findsOneWidget);
    expect(find.text('Budget pool'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('money-out-amount')), '30');
    await tester.enterText(find.byKey(const Key('money-out-category')), 'Food');
    await tester.enterText(
      find.byKey(const Key('money-out-note')),
      '  Roti canai ',
    );
    await save(tester);
    final e = entries(st).last;
    expect(e['category'], 'Food');
    expect(e['note'], 'Roti canai');
  });

  testWidgets('ready-made category chips fill the box', (tester) async {
    final st = await pumpApp(
      tester,
      height: 1400,
      edit: (raw) => raw['dailyExpenses'] = <Object?>[],
    );
    await openMoneyOut(tester);
    await tester.tap(find.byKey(const Key('money-out-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cat-pick-0')), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('money-out-amount')), '42');
    await tester.ensureVisible(find.text('Groceries'));
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('money-out-category')))
          .controller!
          .text,
      'Groceries',
    );
    await save(tester);
    expect(entries(st).last['category'], 'Groceries');
  });

  testWidgets('a spend charged to a card raises what the card owes', (
    tester,
  ) async {
    final st = await pumpApp(tester);
    await openMoneyOut(tester);
    await tester.tap(find.byKey(const Key('money-out-more')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('money-out-amount')), '100');
    await tester.ensureVisible(find.byKey(const Key('money-out-card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('money-out-card')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maybank card · RM\u00a04,620.00').last);
    await tester.pumpAndSettle();
    await save(tester);
    final card = st.debts.firstWhere((d) => d['id'] == 'debt-card');
    expect(card['balance'], 4720);
    expect(entries(st).last['cardDebtId'], 'debt-card');
  });

  testWidgets('Pay debt opens the details and lowers the debt', (tester) async {
    final st = await pumpApp(tester);
    await openMoneyOut(tester);
    await tester.tap(find.byKey(const Key('money-out-debt')));
    await tester.pumpAndSettle();
    expect(find.text('Record payment'), findsOneWidget);
    // Three debts: which one isn't obvious, so the details open.
    expect(find.text('Pay which debt'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('money-out-amount')), '200');
    await tester.tap(find.byKey(const Key('money-out-target-debt')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maybank card · RM\u00a04,620.00').last);
    await tester.pumpAndSettle();
    await save(tester);
    expect(find.text('Payment recorded · RM\u00a0200.00'), findsOneWidget);
    expect(st.debts.firstWhere((d) => d['id'] == 'debt-card')['balance'], 4420);
    final e = entries(st).last;
    expect(e['kind'], 'debt');
    expect(e['budgetPoolId'], 'system-debt');
  });

  testWidgets('To savings with one goal stays tucked and adds to it', (
    tester,
  ) async {
    final st = await pumpApp(tester, edit: rich);
    await openMoneyOut(tester);
    await tester.tap(find.byKey(const Key('money-out-saving')));
    await tester.pumpAndSettle();
    expect(find.text('Save deposit'), findsOneWidget);
    expect(find.text('Save to which goal'), findsNothing);
    await tester.enterText(find.byKey(const Key('money-out-amount')), '250');
    await save(tester);
    expect(find.text('Savings added · RM\u00a0250.00'), findsOneWidget);
    expect(st.savings.single['current'], 350);
  });

  testWidgets('an empty vault: first spend, and no debt to pay yet', (
    tester,
  ) async {
    await pumpApp(tester, state: DuitfulState.empty());
    await openMoneyOut(tester);
    expect(find.text('Log your first spend'), findsOneWidget);
    await tester.tap(find.byKey(const Key('money-out-debt')));
    await tester.pumpAndSettle();
    expect(find.text('Add a debt first →'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('money-out-amount')), '50');
    await save(tester);
    expect(find.text('No debts yet.'), findsOneWidget);
    expect(sheet, findsOneWidget);
    await tester.tap(find.text('Add a debt'));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    // The Debts tab opens with its Add debt sheet, as the web's form does.
    expect(find.byKey(const Key('debts-screen')), findsOneWidget);
    expect(find.byKey(const Key('debt-sheet')), findsOneWidget);
  });

  testWidgets('a recent spend fills the form', (tester) async {
    final st = await pumpApp(
      tester,
      edit: (raw) => (raw['dailyExpenses'] as List).add({
        'id': 'r1',
        'createdAt': now.millisecondsSinceEpoch - 1000,
        'kind': 'expense',
        'date': '2026-12-09',
        'amount': 22.5,
        'category': 'Transport',
        'note': 'Grab',
      }),
    );
    await openMoneyOut(tester);
    expect(find.text('Recent'), findsOneWidget);
    await tester.tap(find.text('Grab'));
    await tester.pump();
    expect(find.text('22.50'), findsOneWidget);
    await save(tester);
    final e = entries(st).last;
    expect(
      (e['category'], e['note'], e['amount']),
      ('Transport', 'Grab', 22.5),
    );
  });

  testWidgets('the next sheet starts on the date last saved', (tester) async {
    final st = await pumpApp(tester);
    await openMoneyOut(tester);
    await tester.tap(find.byKey(const Key('money-out-more')));
    await tester.pumpAndSettle();
    expect(find.text('10 Dec 2026'), findsOneWidget);
    await tester.tap(find.byKey(const Key('money-out-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('8'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('8 Dec 2026'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('money-out-amount')), '4');
    await save(tester);
    expect(entries(st).last['date'], '2026-12-08');
    await openMoneyOut(tester);
    await tester.tap(find.byKey(const Key('money-out-more')));
    await tester.pumpAndSettle();
    expect(find.text('8 Dec 2026'), findsOneWidget);
  });

  testWidgets('Split hands over; close and Back keep the vault as it was', (
    tester,
  ) async {
    final st = await pumpApp(tester);
    final before = entries(st).length;
    await openMoneyOut(tester);
    await tester.tap(find.byKey(const Key('money-out-split')));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(find.byKey(const Key('split-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const Key('split-close')));
    await tester.pumpAndSettle();

    await openMoneyOut(tester);
    await tester.enterText(find.byKey(const Key('money-out-amount')), '9');
    await tester.tap(find.byKey(const Key('money-out-close')));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);

    await openMoneyOut(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(entries(st).length, before);
  });

  for (final width in [320.0, 412.0]) {
    testWidgets('nothing overflows at ${width.toInt()}px, details open', (
      tester,
    ) async {
      await pumpApp(tester, width: width, edit: rich);
      await openMoneyOut(tester);
      await tester.tap(find.byKey(const Key('money-out-more')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final k in ['money-out-debt', 'money-out-saving']) {
        await tester.tap(find.byKey(Key(k)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: k);
      }
    });
  }

  testWidgets('the type pills read as a choice for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);
    await openMoneyOut(tester);
    expect(
      tester.getSemantics(find.byKey(const Key('money-out-expense'))),
      isSemantics(
        label: 'Spend',
        isButton: true,
        isInMutuallyExclusiveGroup: true,
        hasCheckedState: true,
        isChecked: true,
      ),
    );
    handle.dispose();
  });
}
