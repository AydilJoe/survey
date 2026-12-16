import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 11, 12);

// Made-up entries only.
Json sample() => {
  'dailyExpenses': [
    {
      'id': 'e1',
      'date': '2026-12-10',
      'amount': 12.5,
      'kind': 'expense',
      'category': 'Food',
      'note': 'Nasi lemak',
    },
    {
      'id': 'e2',
      'date': '2026-12-09',
      'amount': 30,
      'kind': 'expense',
      'category': 'Transport',
      'note': 'Petrol',
    },
    {
      'id': 'e3',
      'date': '2026-11-20',
      'amount': 40,
      'kind': 'expense',
      'category': 'Food',
      'note': 'Dinner',
    },
  ],
  'guideSeen': true,
};

Future<void> openReports(WidgetTester tester) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 2400 * 3);
  addTearDown(tester.view.reset);
  final st = DuitfulState.coerce(sample(), now: now);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('btn-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('menu-reports')));
  await tester.pumpAndSettle();
}

String plain(WidgetTester tester, String key) {
  final w = tester.widget(find.byKey(Key(key)));
  final s = w is Text
      ? (w.data ?? w.textSpan!.toPlainText())
      : (w as RichText).text.toPlainText();
  return s.replaceAll(' ', ' ');
}

void main() {
  testWidgets('☰ → Reports shows this month', (tester) async {
    await openReports(tester);
    expect(find.text('Reports'), findsWidgets);
    expect(plain(tester, 'reports-total'), 'RM 42.50');
    expect(plain(tester, 'reports-count'), '2');
    expect(find.byKey(const Key('reports-legend-Transport')), findsOneWidget);
    expect(find.byKey(const Key('reports-legend-Food')), findsOneWidget);
    expect(find.byKey(const Key('reports-top-e2')), findsOneWidget);
    expect(find.byKey(const Key('recap-card')), findsOneWidget);
    expect(plain(tester, 'recap-text'), contains('RM 42.50'));
  });

  testWidgets('Last month and Last 3 months', (tester) async {
    await openReports(tester);
    await tester.tap(find.byKey(const Key('reports-preset-lastMonth')));
    await tester.pumpAndSettle();
    expect(plain(tester, 'reports-total'), 'RM 40.00');
    expect(find.byKey(const Key('reports-top-e3')), findsOneWidget);
    await tester.tap(find.byKey(const Key('reports-preset-last3Months')));
    await tester.pumpAndSettle();
    expect(plain(tester, 'reports-total'), 'RM 82.50');
    expect(plain(tester, 'reports-trend-hint'), startsWith('Monthly'));
  });

  testWidgets('Expense off: the kind note; the pie keeps expenses', (
    tester,
  ) async {
    await openReports(tester);
    await tester.tap(find.byKey(const Key('reports-kind-expense')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reports-kind-note')), findsOneWidget);
    expect(find.byKey(const Key('reports-legend-Food')), findsOneWidget);
    expect(plain(tester, 'reports-total'), 'RM 0.00');
  });

  testWidgets('Custom shows From and To', (tester) async {
    await openReports(tester);
    expect(find.byKey(const Key('reports-from')), findsNothing);
    await tester.tap(find.byKey(const Key('reports-preset-custom')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reports-from')), findsOneWidget);
    expect(find.byKey(const Key('reports-to')), findsOneWidget);
  });

  testWidgets('a Top 5 row opens its edit sheet; filters stay', (tester) async {
    await openReports(tester);
    await tester.tap(find.byKey(const Key('reports-preset-lastMonth')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reports-top-e3')));
    await tester.pumpAndSettle();
    expect(find.text('Edit entry'), findsOneWidget);
    await tester.tap(find.byKey(const Key('entry-edit-close')));
    await tester.pumpAndSettle();
    // Back out of Reports and in again: still last month.
    await tester.tap(find.byKey(const Key('sub-page-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-reports')));
    await tester.pumpAndSettle();
    expect(plain(tester, 'reports-total'), 'RM 40.00');
  });
}
