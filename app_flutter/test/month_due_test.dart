// "Left to pay in December": the figures behind the card that opens Home,
// and the card itself.
import 'package:duitful/data/bulk_pay.dart';
import 'package:duitful/data/month_due.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/money.dart';
import 'package:duitful/split/split_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

DuitfulState withDebts(List<Json> debts, [List<Json> paid = const []]) {
  final st = DuitfulState.empty();
  (st.raw['debts'] as List).addAll(debts);
  (st.raw['dailyExpenses'] as List).addAll(<Json>[
    for (final (i, p) in paid.indexed)
      {'id': 'pay$i', 'kind': 'debt', 'date': '2026-12-05', ...p},
  ]);
  return st;
}

Json debt(String id, num balance, num monthly) => {
  'id': id,
  'name': id,
  'kind': 'standard',
  'balance': balance,
  'apr': 0,
  'minPayment': monthly,
};

void main() {
  group('MonthDue', () {
    test('nothing to pay: no card', () {
      expect(MonthDue.of(DuitfulState.empty(), now), isNull);
      // A debt with no monthly amount has nothing due this month.
      expect(MonthDue.of(withDebts([debt('a', 500, 0)]), now), isNull);
    });

    test('part paid, paid and small balances', () {
      final m = MonthDue.of(
        withDebts(
          [
            debt('part', 1000, 200),
            debt('paid', 1000, 100),
            debt('small', 30, 50),
          ],
          [
            {'debtId': 'part', 'amount': 50},
            {'debtId': 'paid', 'amount': 120},
          ],
        ),
        now,
      )!;
      expect(m.leftSen, 15000 + 3000);
      expect(m.paidSen, 5000 + 10000);
      expect(m.count, 3);
      expect(m.done, 1);
      expect(m.allPaid, isFalse);
      expect(m.debtSen, 203000);
    });

    test('cleared this month counts as done, earlier is left out', () {
      final m = MonthDue.of(
        withDebts(
          [debt('cleared', 0, 100), debt('old', 0, 100)],
          [
            {'debtId': 'cleared', 'amount': 80},
          ],
        ),
        now,
      )!;
      expect(m.count, 1);
      expect(m.allPaid, isTrue);
      expect(m.leftSen, 0);
    });

    test('agrees with "Pay this month\'s minimums"', () {
      final st = sampleState(now);
      final rows = bulkPayRows(st.raw, now);
      final sum = rows
          .where((r) => r.checked)
          .fold<double>(0, (a, r) => a + double.parse(r.amount));
      expect(MonthDue.of(st, now)!.leftSen, (sum * 100).round());
    });

    test('a friend counts once the pay-back day is this month or past', () {
      final st = DuitfulState.empty();
      final b = SplitBook(st, now: now);
      b.addOwed(from: 'Ali', amount: 40);
      b.addOwed(from: 'Mei', amount: 60, dueDate: '2027-01-05');
      expect(MonthDue.of(st, now), isNull);
      b.addOwed(from: 'Raj', amount: 25, dueDate: '2026-12-20');
      final past = b.addOwed(from: 'Siti', amount: 10, dueDate: '2026-11-30');
      final m = MonthDue.of(st, now)!;
      expect(m.count, 2);
      expect(m.leftSen, 3500);
      expect(m.friendsSen, 13500);
      b.settleIncoming('${past['id']}');
      final after = MonthDue.of(st, now)!;
      expect(after.done, 1);
      expect(after.leftSen, 2500);
    });
  });

  Future<void> pump(WidgetTester tester, DuitfulState st) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(320 * 3, 1600 * 3);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: now),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Home opens on this month and Add a debt', (tester) async {
    final st = sampleState(now);
    await pump(tester, st);
    final m = MonthDue.of(st, now)!;
    expect(
      (tester.widget(find.byKey(const Key('month-due-left'))) as Text).data,
      formatRm(m.leftSen),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('month-due-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('debt-quick')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all paid says so', (tester) async {
    await pump(
      tester,
      withDebts(
        [debt('a', 1000, 100)],
        [
          {'debtId': 'a', 'amount': 100},
        ],
      ),
    );
    expect(find.text('December is done'), findsOneWidget);
  });

  testWidgets('no monthly amount: the balance card keeps the total', (
    tester,
  ) async {
    await pump(tester, withDebts([debt('a', 500, 0)]));
    expect(find.byKey(const Key('month-due-card')), findsNothing);
    expect(find.text('Total debt'), findsOneWidget);
  });
}
