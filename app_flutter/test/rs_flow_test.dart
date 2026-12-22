// Recurring splits on screen: set one up from Debts, send the month from
// Home, see it in the who-paid grid; a changing amount; Free's limit.
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/split/split_share_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

Future<DuitfulState> pump(
  WidgetTester tester, {
  void Function(Json raw)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 3200 * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(now);
  edit?.call(st.raw);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  return st;
}

/// Text as read, with the money's no-break space as a plain one.
Finder text(String t) => find.byWidgetPredicate(
  (w) =>
      (w is Text &&
      (w.data ?? w.textSpan?.toPlainText() ?? '').replaceAll('\u00a0', ' ') ==
          t),
);

Finder textHas(String t) => find.byWidgetPredicate(
  (w) =>
      (w is Text &&
      (w.data ?? w.textSpan?.toPlainText() ?? '')
          .replaceAll('\u00a0', ' ')
          .contains(t)),
);

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

Future<void> tab(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(Key('tab-$name')));
  await tester.pumpAndSettle();
}

Json rentPlan({bool variable = false}) => {
  'id': 'rs1',
  'name': 'Rent',
  'variable': variable,
  'dueDay': 15,
  'startMonth': '2026-12',
  'plans': [
    {
      'from': '2026-12',
      'total': variable ? 0 : 900,
      'mode': 'equal',
      'people': [
        {'id': 'a1', 'name': 'Siti'},
        {'id': 'a2', 'name': 'Raj'},
      ],
    },
  ],
};

void main() {
  setUp(() => textSharer = (text, subject) async => true);

  testWidgets('set up from Debts: preview, save, then the grid', (
    tester,
  ) async {
    final st = await pump(tester);
    await tab(tester, 'debts');
    await tapKey(tester, 'debts-side-lent');
    await tapKey(tester, 'rs-new');
    expect(find.byKey(const Key('rs-sheet')), findsOneWidget);
    expect(find.text('0 of 1 free recurring split used'), findsOneWidget);
    await tapKey(tester, 'rs-save');
    expect(find.text('Give it a name, like Rent.'), findsOneWidget);
    await type(tester, 'rs-name', 'Internet');
    await type(tester, 'rs-total', '150');
    await type(tester, 'rs-person-name-0', 'Siti');
    await tapKey(tester, 'rs-person-add');
    await type(tester, 'rs-person-name-1', 'Raj');
    expect(text('You RM 50.00 · Siti RM 50.00 · Raj RM 50.00'), findsOneWidget);
    await tapKey(tester, 'rs-mode-weight');
    await type(tester, 'rs-person-val-0', '2');
    expect(text('You RM 37.50 · Siti RM 75.00 · Raj RM 37.50'), findsOneWidget);
    await tapKey(tester, 'rs-save');
    expect(find.byKey(const Key('rs-sheet')), findsNothing);
    expect(
      find.textContaining("Internet added · it shows on Home when it's due"),
      findsOneWidget,
    );
    final rs = (st.raw['split']['recurring'] as List).single as Map;
    expect(rs['startMonth'], '2027-01', reason: 'after the 1st: next month');
    expect(find.byKey(Key('rs-item-${rs['id']}')), findsOneWidget);
    expect(find.text('1 of 1 free recurring split used'), findsOneWidget);
  });

  testWidgets('Free runs one: the second opens the paywall', (tester) async {
    await pump(
      tester,
      edit: (raw) {
        raw['split'] = <String, dynamic>{
          'recurring': [rentPlan()],
        };
      },
    );
    await tab(tester, 'debts');
    await tapKey(tester, 'debts-side-lent');
    await tapKey(tester, 'rs-new');
    expect(find.byKey(const Key('rs-sheet')), findsNothing);
    // The paywall needs the store (absent in tests); the sheet stays shut.
    expect(find.text('1 of 1 free recurring split used'), findsOneWidget);
  });

  testWidgets('Home sends the month: request, your share, the grid', (
    tester,
  ) async {
    final st = await pump(
      tester,
      edit: (raw) {
        raw['split'] = <String, dynamic>{
          'recurring': [rentPlan()],
        };
      },
    );
    expect(find.byKey(const Key('rs-home')), findsOneWidget);
    expect(text('Your share RM 300.00 · due 15 Dec'), findsOneWidget);
    final bills = st.expenses.length;
    await tapKey(tester, 'rs-send-rs1');
    expect(find.byKey(const Key('split-share-sheet')), findsOneWidget);
    await tapKey(tester, 'split-share-done');
    expect(find.byKey(const Key('rs-home')), findsNothing);
    expect(st.expenses.length, bills + 1);
    expect(st.expenses.last['amount'], 300);
    expect(st.expenses.last['splitRecurringId'], 'rs1');
    final rec = (st.raw['split']['out'] as List).last as Map;
    expect(rec['title'], 'Rent · Dec');
    await tab(tester, 'debts');
    await tapKey(tester, 'debts-side-lent');
    expect(find.byKey(const Key('rs-grid-rs1')), findsOneWidget);
    expect(find.text('Waiting'), findsNWidgets(2));
  });

  testWidgets('a changing amount: typed, or Skip with Undo', (tester) async {
    final st = await pump(
      tester,
      edit: (raw) {
        raw['split'] = <String, dynamic>{
          'recurring': [rentPlan(variable: true)],
        };
      },
    );
    await tapKey(tester, 'rs-send-rs1');
    expect(find.text('Enter a positive amount'), findsOneWidget);
    await tapKey(tester, 'rs-skip-rs1');
    expect(find.byKey(const Key('rs-home')), findsNothing);
    final months = (st.raw['split']['recurring'] as List).first['months'];
    expect(months['2026-12']['s'], 'skipped');
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rs-home')), findsOneWidget);
    await type(tester, 'rs-amount-rs1', '120');
    await tapKey(tester, 'rs-send-rs1');
    await tapKey(tester, 'split-share-done');
    expect(st.expenses.last['amount'], 40);
  });
}
