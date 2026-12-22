import 'package:duitful/data/debts_view.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

/// A tall view so the whole tab is built (the page is a lazy ListView).
Future<DuitfulState> pumpDebts(
  WidgetTester tester, {
  double width = 360,
  double height = 2600,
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
  await tester.tap(find.byKey(const Key('tab-debts')));
  await tester.pumpAndSettle();
  return st;
}

Finder inside(String key, String text) => find.descendant(
  of: find.byKey(Key(key)),
  matching: find.text(text),
  matchRoot: true,
);

Finder textIn(String key, String text) => find.descendant(
  of: find.byKey(Key(key)),
  matching: find.textContaining(text, findRichText: true),
  matchRoot: true,
);

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

/// Add a debt opens on the quick picks; the full form is one tap further.
Future<void> openFullForm(WidgetTester tester) async {
  await tapKey(tester, 'add-debt');
  await tapKey(tester, 'debt-quick-full');
}

List<Json> debts(DuitfulState st) => (st.raw['debts'] as List).cast<Json>();

void main() {
  testWidgets('the tab lists the debts with the plan and the order', (
    tester,
  ) async {
    final st = await pumpDebts(tester);
    expect(find.byKey(const Key('debts-screen')), findsOneWidget);
    for (final r in debtRows(st.raw, now)) {
      expect(inside('debt-balance-${r.id}', r.balance), findsOneWidget);
    }
    final s = debtsSummary(st.raw);
    expect(inside('debt-banner', s.total), findsOneWidget);
    final p = payoffView(st.raw, now);
    expect(inside('stat-months', p.months), findsOneWidget);
    expect(inside('stat-interest', p.interest), findsOneWidget);
    expect(find.byKey(const Key('payoff-target')), findsOneWidget);
    expect(find.byKey(const Key('payoff-order-0')), findsOneWidget);
    // Free count: two counted debts, the Islamic one doesn't count.
    expect(
      inside(
        'debt-free-count',
        "2 of 3 free debts used · Islamic financing doesn't count",
      ),
      findsOneWidget,
    );
  });

  testWidgets('no debts: one empty card, no plan', (tester) async {
    await pumpDebts(tester, edit: (raw) => raw['debts'] = <Object?>[]);
    expect(find.byKey(const Key('debts-empty')), findsOneWidget);
    expect(find.byKey(const Key('payoff-plan-card')), findsNothing);
    expect(find.byKey(const Key('payoff-card')), findsNothing);
    expect(find.byKey(const Key('debt-free-count')), findsNothing);
  });

  testWidgets('a strategy pill changes the plan and is saved', (tester) async {
    final st = await pumpDebts(tester);
    await tapKey(tester, 'strategy-snowball');
    expect(st.raw['payoffStrategy'], 'snowball');
    final p = payoffView(st.raw, now);
    expect(p.strategy, 'snowball');
    expect(textIn('payoff-target', p.target!.bold!), findsOneWidget);
  });

  testWidgets('the extra monthly payment moves the debt-free date', (
    tester,
  ) async {
    final st = await pumpDebts(tester);
    final before = payoffView(st.raw, now).months;
    await type(tester, 'extra-monthly', '500');
    await tester.pumpAndSettle();
    expect(st.raw['extraMonthly'], 500);
    final after = payoffView(st.raw, now).months;
    expect(after, isNot(before));
    expect(inside('stat-months', after), findsOneWidget);
  });

  testWidgets('add a card: the sheet saves it and says so', (tester) async {
    final st = await pumpDebts(tester);
    await openFullForm(tester);
    expect(find.byKey(const Key('debt-sheet')), findsOneWidget);
    await type(tester, 'debt-name', 'CIMB card');
    await type(tester, 'debt-balance', '1200');
    await tapKey(tester, 'debt-apr-preset');
    await tapKey(tester, 'apr-preset-17');
    await type(tester, 'debt-minPayment', '60');
    await type(tester, 'debt-day', '20');
    await tapKey(tester, 'debt-save');
    expect(find.byKey(const Key('debt-sheet')), findsNothing);
    final d = debts(st).last;
    expect(d['name'], 'CIMB card');
    expect(d['balance'], 1200);
    expect(d['apr'], 17);
    expect(d['minPayment'], 60);
    expect(d['dueDay'], 20);
    expect(find.text('Debt added: CIMB card'), findsOneWidget);
  });

  testWidgets('a blank card says what is missing instead of nothing', (
    tester,
  ) async {
    final st = await pumpDebts(tester);
    final n = debts(st).length;
    await openFullForm(tester);
    await type(tester, 'debt-name', '   ');
    await tapKey(tester, 'debt-save');
    expect(find.text('Enter a name.'), findsOneWidget);
    expect(find.text('Enter the balance.'), findsOneWidget);
    expect(debts(st).length, n);
  });

  testWidgets('Islamic: the preview follows the figures', (tester) async {
    final st = await pumpDebts(tester);
    await openFullForm(tester);
    await tapKey(tester, 'debt-kind-islamic');
    await type(tester, 'debt-name', 'Personal financing');
    await type(tester, 'debt-principal', '20000');
    await type(tester, 'debt-totalProfit', '4000');
    await type(tester, 'debt-tenureMonths', '60');
    await type(tester, 'debt-monthsPaid', '24');
    await tester.pumpAndSettle();
    expect(
      textIn('debt-preview', 'effective rate ≈ 7.87% p.a.'),
      findsOneWidget,
    );
    await tapKey(tester, 'debt-save');
    final d = debts(st).last;
    expect(d['kind'], 'islamic');
    expect(d['balance'], 12000);
    expect(d['minPayment'], 400);
  });

  testWidgets('pay later at the free limit says why', (tester) async {
    await pumpDebts(
      tester,
      edit: (raw) => (raw['debts'] as List).add({
        'id': 'plan',
        'name': 'Atome',
        'kind': 'installment',
        'balance': 300,
        'installment': 100,
        'minPayment': 100,
        'monthsLeft': 3,
        'apr': 0,
      }),
    );
    await openFullForm(tester);
    await tapKey(tester, 'debt-kind-installment');
    expect(find.byKey(const Key('debt-gate')), findsOneWidget);
  });

  testWidgets('edit to zero: the paid-off sheet, once', (tester) async {
    final st = await pumpDebts(tester);
    await tapKey(tester, 'debt-menu-debt-card');
    await tester.tap(find.byKey(const Key('debt-edit')));
    await tester.pumpAndSettle();
    expect(find.text('Edit debt'), findsOneWidget);
    await type(tester, 'debt-balance', '0');
    await tapKey(tester, 'debt-save');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(debts(st).firstWhere((d) => d['id'] == 'debt-card')['balance'], 0);
    expect(find.byKey(const Key('paid-off-sheet')), findsOneWidget);
    expect(find.text('Maybank card is paid off.'), findsOneWidget);
    expect(find.text('2 to go. Next up: Car (AITAB).'), findsOneWidget);
    await tapKey(tester, 'paid-off-done');
    expect(find.byKey(const Key('paid-off-sheet')), findsNothing);
  });

  testWidgets('delete with Undo', (tester) async {
    final st = await pumpDebts(tester);
    await tapKey(tester, 'debt-menu-debt-ptptn');
    await tester.tap(find.byKey(const Key('debt-delete')));
    await tester.pumpAndSettle();
    expect(debts(st).any((d) => d['id'] == 'debt-ptptn'), isFalse);
    expect(find.text('Deleted PTPTN'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(debts(st).first['id'], 'debt-ptptn');
  });

  testWidgets('Pay opens Pay debt on that debt with its minimum', (
    tester,
  ) async {
    final st = await pumpDebts(tester);
    await tapKey(tester, 'debt-pay-debt-card');
    expect(find.byKey(const Key('money-out-sheet')), findsOneWidget);
    final amount = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('money-out-amount')),
        matching: find.byType(TextField),
        matchRoot: true,
      ),
    );
    expect(amount.controller!.text, '231.00');
    await tapKey(tester, 'money-out-save');
    expect(
      debts(st).firstWhere((d) => d['id'] == 'debt-card')['balance'],
      4620 - 231,
    );
  });

  testWidgets('the lump-sum tool shows its rows', (tester) async {
    final st = await pumpDebts(tester);
    await tapKey(tester, 'windfall-toggle');
    await type(tester, 'windfall-amount', '1000');
    await tester.pumpAndSettle();
    final w = windfallView(st.raw, 1000)!;
    expect(find.byKey(const Key('windfall-row-0')), findsOneWidget);
    expect(textIn('windfall-row-0', w.rows.first.name), findsOneWidget);
  });

  testWidgets('pay this month\'s minimums: one tap, with Undo', (tester) async {
    final st = await pumpDebts(tester);
    final before = {for (final d in debts(st)) d['id']: d['balance']};
    final entries = (st.raw['dailyExpenses'] as List).length;
    await tapKey(tester, 'pay-minimums');
    expect(find.byKey(const Key('bulk-pay-sheet')), findsOneWidget);
    await tapKey(tester, 'bulk-pay-confirm');
    expect(find.byKey(const Key('bulk-pay-sheet')), findsNothing);
    final paid = (st.raw['dailyExpenses'] as List).length - entries;
    expect(paid, greaterThan(0));
    expect(find.textContaining('Paid '), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect({for (final d in debts(st)) d['id']: d['balance']}, before);
    expect((st.raw['dailyExpenses'] as List).length, entries);
  });
}
