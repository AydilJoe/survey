import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 11, 12);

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
  ],
  'debts': [
    {
      'id': 'd1',
      'name': 'Car loan',
      'balance': 9000,
      'apr': 3,
      'minPayment': 500,
      'type': 'conventional',
    },
  ],
  'savings': [
    {'id': 'g1', 'name': 'Emergency fund', 'target': 5000, 'current': 800},
  ],
  'guideSeen': true,
};

Future<DuitfulState> pumpApp(WidgetTester tester) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 2400 * 3);
  addTearDown(tester.view.reset);
  final st = DuitfulState.coerce(sample(), now: now);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  return st;
}

Future<void> openSearch(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('btn-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('menu-search')));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String q) async {
  await tester.enterText(find.byKey(const Key('search-input')), q);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpAndSettle();
}

/// Rich text and money (with its no-break space) read plainly.
Finder shows(String text) => find.byWidgetPredicate(
  (w) =>
      w is RichText && w.text.toPlainText().replaceAll('\u00a0', ' ') == text,
);

void main() {
  testWidgets('☰ lists Search, All entries and Wallets', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('btn-menu')));
    await tester.pumpAndSettle();
    for (final k in ['menu-search', 'menu-all-entries', 'menu-wallets']) {
      expect(find.byKey(Key(k)), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('menu-wallets')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu-search')), findsNothing);
    expect(find.byKey(const Key('home-hero')), findsNothing);
  });

  testWidgets('search finds an entry and opens its edit sheet', (tester) async {
    final st = await pumpApp(tester);
    await openSearch(tester);
    // Before typing: the Try group.
    expect(shows("This month's spending"), findsOneWidget);
    await type(tester, 'nasi');
    expect(shows('Entries · 1'), findsOneWidget);
    expect(shows('RM 12.50 spent'), findsOneWidget);
    expect(shows('Nasi lemak'), findsOneWidget);
    await tester.tap(find.byKey(const Key('search-opt-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search-input')), findsNothing);
    expect(find.text('Edit entry'), findsOneWidget);
    // The pick is remembered in the vault.
    expect(st.raw['recentSearches'], ['nasi']);
  });

  testWidgets('scopes narrow what shows', (tester) async {
    await pumpApp(tester);
    await openSearch(tester);
    await type(tester, 'car');
    expect(shows('Car loan'), findsOneWidget);
    await tester.tap(find.byKey(const Key('search-scope-entries')));
    await tester.pumpAndSettle();
    expect(shows('Car loan'), findsNothing);
    expect(find.byKey(const Key('search-empty')), findsOneWidget);
    await tester.tap(find.byKey(const Key('search-scope-debts')));
    await tester.pumpAndSettle();
    expect(shows('Car loan'), findsOneWidget);
  });

  testWidgets('a debt result opens it on the Debts tab', (tester) async {
    await pumpApp(tester);
    await openSearch(tester);
    await type(tester, 'car loan');
    await tester.tap(find.byKey(const Key('search-opt-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search-input')), findsNothing);
    expect(find.widgetWithText(TextField, 'Car loan'), findsOneWidget);
  });

  testWidgets('Recent: a tap puts it back, Clear forgets them all', (
    tester,
  ) async {
    final st = await pumpApp(tester);
    st.raw['recentSearches'] = ['petrol'];
    await openSearch(tester);
    expect(shows('Recent'), findsOneWidget);
    await tester.tap(find.byKey(const Key('search-opt-0')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('search-input')))
          .controller!
          .text,
      'petrol',
    );
    expect(shows('Petrol'), findsOneWidget);
    await tester.tap(find.byKey(const Key('search-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('search-forget')));
    await tester.pumpAndSettle();
    expect(shows('Recent'), findsNothing);
    expect(st.raw['recentSearches'], isEmpty);
  });

  testWidgets('a bare amount offers Money out with it filled in', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSearch(tester);
    await type(tester, 'RM 18');
    expect(shows('Add RM 18.00 as a spend'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('money-out-amount')))
          .controller!
          .text,
      '18',
    );
  });
}
