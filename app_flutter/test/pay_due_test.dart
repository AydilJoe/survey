// From a due day to its payment: a tapped reminder and an Upcoming row open
// the payment with the amount filled in, bills can be marked paid (and back),
// and Kira's story waits on Home. Made-up entries only.
import 'package:duitful/data/ledger.dart';
import 'package:duitful/data/monthly.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/reminders/reminder_taps.dart';
import 'package:duitful/story/story_facts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

Future<DuitfulState> pumpHome(
  WidgetTester tester, {
  DateTime? at,
  void Function(DuitfulState s)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
  addTearDown(tester.view.reset);
  final s = sampleState(at ?? now);
  edit?.call(s);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(s), now: at ?? now),
  );
  await tester.pumpAndSettle();
  return s;
}

String amountIn(WidgetTester tester, String key) =>
    tester.widget<TextField>(find.byKey(Key(key))).controller!.text;

/// Days logged in [month], a few of them.
void logDays(DuitfulState s, String month, int days) {
  s.raw['dailyExpenses'] = [
    for (var d = 1; d <= days; d++)
      <String, dynamic>{
        'id': 'l$d',
        'date': '$month-0$d',
        'kind': 'expense',
        'amount': 5,
        'category': 'Food',
        'createdAt': d,
      },
  ];
}

void main() {
  test('paid and cleared debts are not coming up', () {
    final s = sampleState(now);
    List<String> debts() => [
      for (final u in upcomingReminders(s, now, daysAhead: 31))
        if (u.kind == UpcomingKind.debt) u.id,
    ];
    expect(debts(), ['debt-ptptn', 'debt-card']);
    s.dailyExpenses.add({
      'id': 'p',
      'kind': 'debt',
      'debtId': 'debt-ptptn',
      'date': '2026-12-02',
      'amount': 200,
    });
    expect(debts(), ['debt-card']);
    s.debts.firstWhere((d) => d['id'] == 'debt-card')['balance'] = 0;
    expect(debts(), isEmpty);
  });

  test('a bill marked paid keeps its plan, and Undo puts it all back', () {
    final s = sampleState(now);
    final before = {...flowRow(s.raw, FlowKind.bill, 'bill-unifi')!};
    final done = markBillPaid(s.raw, 'bill-unifi', 135.5, '2026-12-10')!;
    final row = flowRow(s.raw, FlowKind.bill, 'bill-unifi')!;
    expect(row['amount'], 135.5);
    expect(row['plannedAmount'], 129);
    expect(row['paidDate'], '2026-12-10');
    done.undo(s.raw);
    expect({...flowRow(s.raw, FlowKind.bill, 'bill-unifi')!}, before);
    expect(markBillPaid(s.raw, 'bill-unifi', 0, '2026-12-10'), isNull);
    // Past the most the app takes anywhere else.
    expect(markBillPaid(s.raw, 'bill-unifi', 100000001, '2026-12-10'), isNull);
    expect({...flowRow(s.raw, FlowKind.bill, 'bill-unifi')!}, before);
    expect(markBillPaid(s.raw, 'nope', 5, '2026-12-10'), isNull);
    expect(markBillUnpaid(s.raw, 'bill-unifi'), isNull);
    markBillUnpaid(s.raw, 'bill-rent');
    expect(
      flowRow(s.raw, FlowKind.bill, 'bill-rent')!.containsKey('paidDate'),
      isFalse,
    );
  });

  testWidgets('an Upcoming debt opens Pay debt with its minimum', (
    tester,
  ) async {
    final s = await pumpHome(tester);
    await tester.tap(find.byKey(const Key('upcoming-debt-debt-ptptn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('money-out-sheet')), findsOneWidget);
    expect(amountIn(tester, 'money-out-amount'), '200.00');
    await tester.ensureVisible(find.byKey(const Key('money-out-save')));
    await tester.tap(find.byKey(const Key('money-out-save')));
    await tester.pumpAndSettle();
    expect(paidThisMonth(s.raw, 'debt-ptptn', '2026-12'), 200);
    expect(find.byKey(const Key('upcoming-debt-debt-ptptn')), findsNothing);
  });

  testWidgets('an Upcoming bill is marked paid in one tap; pay day stays '
      'still', (tester) async {
    final s = await pumpHome(tester);
    expect(find.byKey(const Key('upcoming-income-inc-salary')), findsNothing);
    await tester.tap(find.byKey(const Key('upcoming-bill-bill-unifi')));
    await tester.pumpAndSettle();
    expect(find.text('Unifi'), findsWidgets);
    expect(amountIn(tester, 'bill-paid-amount'), '129.00');
    await tester.tap(find.byKey(const Key('bill-paid-save')));
    await tester.pumpAndSettle();
    final row = flowRow(s.raw, FlowKind.bill, 'bill-unifi')!;
    expect(row['paidDate'], '2026-12-10');
    expect(find.text('Unifi marked as paid'), findsOneWidget);
    expect(find.byKey(const Key('upcoming-bill-bill-unifi')), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('upcoming-bill-bill-unifi')), findsOneWidget);
  });

  testWidgets('a tapped reminder waits for the vault, then opens the payment', (
    tester,
  ) async {
    ReminderTaps.instance.add('debt:debt-card');
    await pumpHome(tester);
    expect(find.byKey(const Key('money-out-sheet')), findsOneWidget);
    expect(amountIn(tester, 'money-out-amount'), '231.00');
    // The next tap, while the app is open, takes over.
    ReminderTaps.instance.add('bill:bill-unifi');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('money-out-sheet')), findsNothing);
    expect(find.byKey(const Key('bill-paid-sheet')), findsOneWidget);
    // Paid already: its list, never a second payment.
    ReminderTaps.instance.add('bill:bill-rent');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bill-paid-sheet')), findsNothing);
    expect(find.byKey(const Key('monthly-screen')), findsOneWidget);
    ReminderTaps.instance.add('debt:gone');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('debts-screen')).hitTestable(), findsOneWidget);
  });

  group("Kira's story on Home", () {
    test('the year through January, then a month in its first week', () {
      final s = DuitfulState.empty();
      logDays(s, '2026-12', 4);
      String? key(String today) => storyForHome(s.raw, today)?.key;
      expect(key('2026-12-20'), '2026-so-far');
      expect(key('2027-01-31'), '2026');
      expect(key('2027-02-01'), isNull); // nothing logged in January
      logDays(s, '2027-01', 4);
      expect(key('2027-02-01'), '2027-01');
      expect(key('2027-02-07'), '2027-01');
      expect(key('2027-02-08'), isNull);
      s.raw[kStorySeenKey] = '2027-01';
      expect(key('2027-02-02'), isNull);
      logDays(s, '2027-01', 2);
      s.raw[kStorySeenKey] = '';
      expect(key('2027-02-02'), isNull); // too thin to tell
    });

    testWidgets('opens from Home; the ✕ puts it away', (tester) async {
      final s = await pumpHome(tester, edit: (s) => logDays(s, '2026-12', 5));
      expect(find.byKey(const Key('story-home')), findsOneWidget);
      expect(find.text('Your 2026'), findsOneWidget);
      await tester.tap(find.byKey(const Key('story-home-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('story-home')), findsNothing);
      expect(s.raw[kStorySeenKey], '2026-so-far');
    });
  });
}
