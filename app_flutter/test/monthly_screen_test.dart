import 'package:duitful/data/monthly.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

/// A tall view so the whole tab is built (the page is a lazy ListView).
Future<DuitfulState> pumpMonthly(
  WidgetTester tester, {
  double width = 360,
  double height = 2400,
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
  await tester.tap(find.byKey(const Key('tab-monthly')));
  await tester.pumpAndSettle();
  return st;
}

Finder get screen => find.byKey(const Key('monthly-screen'));

Finder onScreen(String text) =>
    find.descendant(of: screen, matching: find.text(text));

Finder inside(String key, String text) => find.descendant(
  of: find.byKey(Key(key)),
  matching: find.text(text),
  matchRoot: true,
);

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> rowAction(WidgetTester tester, String id, String action) async {
  await tapKey(tester, 'row-menu-$id');
  await tester.tap(find.byKey(Key('row-$action')));
  await tester.pumpAndSettle();
}

List<Json> rows(DuitfulState st, String k) => (st.raw[k] as List).cast<Json>();

void main() {
  testWidgets('the tab shows this month: income, bills, totals', (
    tester,
  ) async {
    final st = await pumpMonthly(tester);
    expect(screen, findsOneWidget);
    expect(inside('month-label', 'December 2026'), findsOneWidget);
    expect(inside('income-card', 'Salary'), findsOneWidget);
    expect(inside('bill-card', 'Unifi'), findsOneWidget);
    expect(inside('bill-card', 'Rent'), findsOneWidget);
    // Rent was paid on the 1st.
    expect(inside('bill-card', '✓ Paid'), findsOneWidget);
    expect(
      inside('income-total', flowTotal(st.raw, FlowKind.income, '2026-12')),
      findsOneWidget,
    );
    expect(
      inside('bill-total', flowTotal(st.raw, FlowKind.bill, '2026-12')),
      findsOneWidget,
    );
    // November is empty, so there is nothing to copy into December.
    expect(find.byKey(const Key('copy-prev')), findsNothing);
    expect(onScreen('Spending calendar'), findsOneWidget);
    expect(onScreen('Tap a day to see what you spent.'), findsOneWidget);
  });

  testWidgets('‹ and › change the month; an empty month says so', (
    tester,
  ) async {
    await pumpMonthly(tester);
    await tapKey(tester, 'month-prev');
    expect(inside('month-label', 'November 2026'), findsOneWidget);
    expect(onScreen(flowEmpty(FlowKind.income)), findsOneWidget);
    expect(onScreen(flowEmpty(FlowKind.bill)), findsOneWidget);
    await tapKey(tester, 'month-next');
    await tapKey(tester, 'month-next');
    expect(inside('month-label', 'January 2027'), findsOneWidget);
  });

  testWidgets('Copy from previous month copies, says so, and Undo works', (
    tester,
  ) async {
    final st = await pumpMonthly(tester);
    await tapKey(tester, 'month-next');
    expect(inside('copy-prev-hint', copyPrevHint('2027-01')), findsOneWidget);
    await tapKey(tester, 'copy-prev');
    List<Object?> jan() => [
      for (final k in ['income', 'expenses'])
        for (final r in rows(st, k))
          if (r['month'] == '2027-01') r['name'],
    ];
    expect(jan(), unorderedEquals(['Salary', 'Unifi', 'Rent']));
    expect(find.text('Copied 3 entries from December 2026.'), findsOneWidget);
    expect(inside('income-card', 'Salary'), findsOneWidget);
    expect(inside('bill-card', 'Unifi'), findsOneWidget);
    // Nothing left to copy: no button to tap for nothing, just the note.
    expect(find.byKey(const Key('copy-prev')), findsNothing);
    expect(
      inside('copy-prev-hint', copyPrevNothing('2027-01')),
      findsOneWidget,
    );
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(jan(), isEmpty);
    expect(find.byKey(const Key('copy-prev')), findsOneWidget);
  });

  testWidgets('Add on Recurring expenses saves a bill for that month', (
    tester,
  ) async {
    final st = await pumpMonthly(tester);
    await tapKey(tester, 'month-next');
    await tapKey(tester, 'add-bill');
    expect(find.byKey(const Key('bill-sheet')), findsOneWidget);
    expect(find.text('Add a recurring expense'), findsOneWidget);
    // Name first.
    await tapKey(tester, 'bill-save');
    expect(find.text('Give it a name.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('bill-name')), 'Gym');
    await tester.enterText(find.byKey(const Key('bill-amount')), '150');
    await tester.enterText(find.byKey(const Key('bill-day')), '5');
    await tapKey(tester, 'bill-save');
    expect(find.byKey(const Key('bill-sheet')), findsNothing);
    expect(find.text('Expense added: Gym'), findsOneWidget);
    final gym = rows(st, 'expenses').singleWhere((r) => r['name'] == 'Gym');
    expect(gym['month'], '2027-01');
    expect(gym['amount'], 150);
    expect(gym['day'], 5);
    expect(gym['repeatNext'], true);
    expect(inside('bill-card', 'Gym'), findsOneWidget);
  });

  testWidgets('Add on Income opens on the month shown, repeating', (
    tester,
  ) async {
    final st = await pumpMonthly(tester);
    await tapKey(tester, 'month-next');
    await tapKey(tester, 'add-income');
    expect(find.byKey(const Key('income-sheet')), findsOneWidget);
    // The month and the repeat switch sit under More.
    await tapKey(tester, 'income-more');
    expect(
      find.descendant(
        of: find.byKey(const Key('income-sheet')),
        matching: find.text('January 2027'),
      ),
      findsOneWidget,
    );
    final repeat = tester.widget<Switch>(
      find.descendant(
        of: find.byKey(const Key('income-repeat')),
        matching: find.byType(Switch),
      ),
    );
    expect(repeat.value, isTrue);
    await tester.enterText(find.byKey(const Key('income-amount')), '300');
    await tester.enterText(find.byKey(const Key('income-source')), 'Tuition');
    await tapKey(tester, 'income-save');
    final t = rows(st, 'income').singleWhere((r) => r['name'] == 'Tuition');
    expect(t['month'], '2027-01');
    expect(t['repeatNext'], true);
    expect(inside('income-card', 'Tuition'), findsOneWidget);
  });

  testWidgets('Edit changes a bill in place', (tester) async {
    final st = await pumpMonthly(tester);
    await rowAction(tester, 'bill-unifi', 'edit');
    expect(find.byKey(const Key('flow-edit-sheet')), findsOneWidget);
    expect(find.text('Edit expense'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('flow-edit-amount')),
      '100000001',
    );
    await tapKey(tester, 'flow-edit-save');
    expect(find.text('That’s too large. Up to 100,000,000.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('flow-edit-amount')), '139');
    await tapKey(tester, 'flow-edit-save');
    expect(find.byKey(const Key('flow-edit-sheet')), findsNothing);
    final unifi = rows(
      st,
      'expenses',
    ).singleWhere((r) => r['id'] == 'bill-unifi');
    expect(unifi['amount'], 139);
    expect(
      inside('bill-total', flowTotal(st.raw, FlowKind.bill, '2026-12')),
      findsOneWidget,
    );
  });

  testWidgets('Delete says so, and Undo puts the row back', (tester) async {
    final st = await pumpMonthly(tester);
    await rowAction(tester, 'inc-salary', 'delete');
    expect(find.text('Deleted Salary'), findsOneWidget);
    expect(rows(st, 'income'), isEmpty);
    expect(inside('income-card', 'Salary'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(rows(st, 'income').single['id'], 'inc-salary');
    expect(inside('income-card', 'Salary'), findsOneWidget);
  });

  testWidgets('Split this bill is only on bills, and opens the split', (
    tester,
  ) async {
    await pumpMonthly(tester);
    await tapKey(tester, 'row-menu-inc-salary');
    expect(find.byKey(const Key('row-split')), findsNothing);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    await rowAction(tester, 'bill-rent', 'split');
    expect(find.byKey(const Key('split-sheet')), findsOneWidget);
    expect(
      find.text(
        'Linked to the spending you already logged. It stays at the full amount you paid.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a tap on a day opens its panel; a second tap closes it', (
    tester,
  ) async {
    await pumpMonthly(tester);
    expect(find.byKey(const Key('cal-panel')), findsNothing);
    await tapKey(tester, 'cal-2026-12-10');
    expect(inside('cal-panel', 'Today'), findsOneWidget);
    await tapKey(tester, 'cal-2026-12-02');
    expect(inside('cal-panel', 'Wed, 2 Dec'), findsOneWidget);
    await tapKey(tester, 'cal-2026-12-02');
    expect(find.byKey(const Key('cal-panel')), findsNothing);
    // A new month starts with no day picked.
    await tapKey(tester, 'cal-2026-12-02');
    await tapKey(tester, 'month-next');
    expect(find.byKey(const Key('cal-panel')), findsNothing);
  });

  testWidgets('a new month copies repeating rows on open and says so', (
    tester,
  ) async {
    final st = await pumpMonthly(
      tester,
      edit: (raw) {
        raw['lastOpenedMonth'] = '2026-11';
        raw['income'] = <dynamic>[
          {
            'id': 'i-nov',
            'name': 'Salary',
            'amount': 5000,
            'month': '2026-11',
            'day': 25,
            'repeatNext': true,
          },
        ];
        raw['expenses'] = <dynamic>[
          {
            'id': 'x-nov',
            'name': 'Gym',
            'amount': 120,
            'month': '2026-11',
            'day': 3,
            'repeatNext': false,
          },
          {
            'id': 'x-tnb',
            'name': 'TNB',
            'amount': 140,
            'month': '2026-11',
            'day': 18,
            'repeatNext': true,
          },
        ];
      },
    );
    expect(st.raw['lastOpenedMonth'], '2026-12');
    expect(find.text('Copied 2 entries from November 2026.'), findsOneWidget);
    expect(inside('income-card', 'Salary'), findsOneWidget);
    expect(inside('bill-card', 'TNB'), findsOneWidget);
    expect(inside('bill-card', 'Gym'), findsNothing);
  });

  for (final width in [320.0, 412.0]) {
    testWidgets('fits at ${width.toInt()}px', (tester) async {
      await pumpMonthly(tester, width: width);
      await tapKey(tester, 'month-next');
      await tapKey(tester, 'copy-prev');
      await tapKey(tester, 'cal-2027-01-10');
      expect(tester.takeException(), isNull);
    });
  }
}
