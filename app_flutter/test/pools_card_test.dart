import 'package:duitful/data/pools.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);
const month = '2026-12';

Json pool(
  String id,
  String name,
  num limit, {
  bool active = false,
  bool rollover = false,
  Map<String, Object?>? own,
  String color = '#E07A5F',
}) => {
  'id': id,
  'name': name,
  'limit': limit,
  'color': color,
  'active': active,
  'rollover': rollover,
  'monthlyLimits': own ?? <String, Object?>{},
  'createdAt': 1788220800000, // September 2026
};

Json spend(String id, String date, num amount, String poolId) => {
  'id': id,
  'createdAt': 1767225600000,
  'kind': 'expense',
  'date': date,
  'amount': amount,
  'category': 'Shopping',
  'note': '',
  'budgetPoolId': poolId,
  'budgetPoolName': 'Shopping',
};

/// Shopping (active, RM 500) with RM 570 spent this month, and Groceries
/// with its own RM 600 for November.
void twoPools(Json raw) {
  (raw['budgetPools'] as List).addAll(<Json>[
    pool('p-shop', 'Shopping', 500, active: true),
    pool('p-groc', 'Groceries', 800, own: {'2026-11': 600}, color: '#81B29A'),
  ]);
  (raw['dailyExpenses'] as List).addAll(<Json>[
    spend('s1', '2026-12-02', 120, 'p-shop'),
    spend('s2', '2026-12-08', 450, 'p-shop'),
  ]);
}

void pro(Json raw) => raw['pro'] = true;

/// A tall view so the whole tab is built (the page is a lazy ListView).
Future<DuitfulState> pumpMonthly(
  WidgetTester tester, {
  void Function(Json raw)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 2600 * 3);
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

String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// The text of the widget at [key], spaces squashed (money has NBSPs).
String textAt(WidgetTester tester, String key) {
  final t = tester.widget<Text>(
    find
        .descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(Text),
          matchRoot: true,
        )
        .first,
  );
  return squash(t.data ?? t.textSpan!.toPlainText());
}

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

Future<void> menu(WidgetTester tester, String id, String action) async {
  await tapKey(tester, 'pool-menu-$id');
  await tester.tap(find.byKey(Key('pool-$action')));
  await tester.pumpAndSettle();
}

List<Json> pools(DuitfulState st) =>
    (st.raw['budgetPools'] as List).cast<Json>();
Json poolById(DuitfulState st, String id) =>
    pools(st).firstWhere((p) => p['id'] == id);

void main() {
  testWidgets('each pool with its figures, tags and the over note', (
    tester,
  ) async {
    final st = await pumpMonthly(tester, edit: twoPools);
    expect(find.byKey(const Key('pools-card')), findsOneWidget);
    final card = poolsCard(st.raw, month, now);
    expect(card.rows.map((r) => r.id), ['system-debt', 'p-shop', 'p-groc']);
    for (final r in card.rows) {
      expect(textAt(tester, 'pool-meta-${r.id}'), squash(r.meta));
    }
    expect(
      textAt(tester, 'pool-meta-p-shop'),
      'RM 570.00 of RM 500.00 (over by RM 70.00)',
    );
    expect(find.byKey(const Key('pool-over-note')), findsOneWidget);
    // The Debt pool has no switch and no menu.
    expect(find.byKey(const Key('pool-menu-system-debt')), findsNothing);
    expect(find.byKey(const Key('pool-active-system-debt')), findsNothing);
    expect(find.byKey(const Key('pool-template-Shopping')), findsNothing);
  });

  testWidgets('a past month says so and has no over note', (tester) async {
    await pumpMonthly(tester, edit: twoPools);
    await tapKey(tester, 'month-prev');
    expect(
      textAt(tester, 'pool-month-note'),
      'Showing November 2026 — a finished month. Use the arrows above to '
      'come back to December 2026.',
    );
    expect(find.byKey(const Key('pool-over-note')), findsNothing);
    expect(find.text('override'), findsOneWidget);
    // Copying fills today's month, so it isn't offered here.
    expect(find.byKey(const Key('pool-copy')), findsNothing);
  });

  testWidgets('no pools: a "Start with" chip opens the sheet named', (
    tester,
  ) async {
    final st = await pumpMonthly(tester);
    await tapKey(tester, 'pool-template-Groceries');
    expect(find.byKey(const Key('pool-sheet')), findsOneWidget);
    expect(find.text('New pool'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('pool-name')))
          .controller!
          .text,
      'Groceries',
    );
    expect(find.byKey(const Key('pool-gate')), findsNothing);
    await type(tester, 'pool-limit', '600');
    await tapKey(tester, 'pool-color-3');
    await tapKey(tester, 'pool-save');
    expect(find.byKey(const Key('pool-sheet')), findsNothing);
    final p = pools(st).where((p) => p['system'] != 'debt').single;
    expect(p['name'], 'Groceries');
    expect(p['limit'], 600);
    expect(p['color'], '#9B7EBD');
    expect(p['active'], false);
    expect(textAt(tester, 'pool-meta-${p['id']}'), 'RM 0.00 of RM 600.00');
    expect(find.byKey(const Key('pool-template-Groceries')), findsNothing);
  });

  testWidgets('what is wrong shows beside the field', (tester) async {
    final st = await pumpMonthly(tester, edit: twoPools);
    pro(st.raw);
    await tapKey(tester, 'add-pool');
    await type(tester, 'pool-name', ' shopping ');
    await type(tester, 'pool-limit', '0');
    await tapKey(tester, 'pool-save');
    expect(find.byKey(const Key('pool-sheet')), findsOneWidget);
    expect(
      find.text('A pool named "Shopping" already exists.'),
      findsOneWidget,
    );
    expect(find.text('Enter a limit above 0.'), findsOneWidget);
    expect(pools(st).length, 3);
  });

  testWidgets('Free with a pool: the sheet says Pro before any typing', (
    tester,
  ) async {
    await pumpMonthly(tester, edit: twoPools);
    await tapKey(tester, 'add-pool');
    expect(
      textAt(tester, 'pool-gate'),
      'Multi-pool budgeting is a Pro feature.',
    );
  });

  testWidgets('Free: switching rollover on says Pro and changes nothing', (
    tester,
  ) async {
    final st = await pumpMonthly(tester, edit: twoPools);
    await menu(tester, 'p-shop', 'edit');
    expect(find.text('Edit Shopping'), findsOneWidget);
    expect(find.byKey(const Key('pool-rollover')), findsNothing);
    await tapKey(tester, 'pool-more');
    expect(find.text('Limit for December 2026 only'), findsOneWidget);
    expect(find.text('Leave empty to use the monthly limit.'), findsOneWidget);
    await tapKey(tester, 'pool-rollover');
    await tapKey(tester, 'pool-save');
    expect(
      textAt(tester, 'pool-gate'),
      'Rollover is a Pro feature — carry unspent budget into the next month.',
    );
    expect(poolById(st, 'p-shop')['rollover'], false);
  });

  testWidgets("Pro: rename and this month's own limit", (tester) async {
    final st = await pumpMonthly(
      tester,
      edit: (raw) {
        twoPools(raw);
        pro(raw);
      },
    );
    await menu(tester, 'p-shop', 'edit');
    await type(tester, 'pool-name', 'Shopping & fun');
    await tapKey(tester, 'pool-more');
    await type(tester, 'pool-override', '650');
    await tapKey(tester, 'pool-save');
    final p = poolById(st, 'p-shop');
    expect(p['name'], 'Shopping & fun');
    expect((p['monthlyLimits'] as Map)[month], 650);
    final tagged = (st.raw['dailyExpenses'] as List).cast<Json>().where(
      (e) => e['budgetPoolId'] == 'p-shop',
    );
    expect(tagged.map((e) => e['budgetPoolName']).toSet(), {'Shopping & fun'});
    expect(
      textAt(tester, 'pool-meta-p-shop'),
      'Base RM 500.00 · RM 570.00 of RM 650.00',
    );
    expect(find.byKey(const Key('pool-over-note')), findsNothing);
  });

  testWidgets('a limit of 0 for one month is refused, not ignored', (
    tester,
  ) async {
    final st = await pumpMonthly(
      tester,
      edit: (raw) {
        twoPools(raw);
        pro(raw);
        (poolOf(raw, 'p-shop')['monthlyLimits'] as Map)[month] = 700;
      },
    );
    await menu(tester, 'p-shop', 'edit');
    // It holds something, so More is open already.
    await type(tester, 'pool-override', '0');
    await tapKey(tester, 'pool-save');
    expect(
      find.text('Enter a limit above 0, or leave it empty.'),
      findsOneWidget,
    );
    expect((poolById(st, 'p-shop')['monthlyLimits'] as Map)[month], 700);
  });

  testWidgets('one pool is active at a time', (tester) async {
    final st = await pumpMonthly(tester, edit: twoPools);
    await tapKey(tester, 'pool-active-p-groc');
    expect(poolById(st, 'p-groc')['active'], true);
    expect(poolById(st, 'p-shop')['active'], false);
    await tapKey(tester, 'pool-active-p-groc');
    expect(poolById(st, 'p-groc')['active'], false);
  });

  testWidgets('delete, then Undo puts it back', (tester) async {
    final st = await pumpMonthly(tester, edit: twoPools);
    await menu(tester, 'p-shop', 'delete');
    expect(find.text('Deleted Shopping'), findsOneWidget);
    expect(pools(st).any((p) => p['id'] == 'p-shop'), isFalse);
    expect(find.byKey(const Key('pool-p-shop')), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(pools(st).map((p) => p['id']), contains('p-shop'));
    expect(find.byKey(const Key('pool-p-shop')), findsOneWidget);
  });

  testWidgets('copy overrides: Free says Pro; Pro copies with Undo', (
    tester,
  ) async {
    final st = await pumpMonthly(tester, edit: twoPools);
    await tapKey(tester, 'pool-copy');
    expect(
      find.text('Per-month limit overrides are a Pro feature.'),
      findsOneWidget,
    );
    expect((poolById(st, 'p-groc')['monthlyLimits'] as Map)[month], isNull);
    pro(st.raw);
    await tapKey(tester, 'pool-copy');
    expect(find.text('Copied 1 override from last month.'), findsOneWidget);
    expect((poolById(st, 'p-groc')['monthlyLimits'] as Map)[month], 600);
    // Nothing left to copy: the button goes.
    expect(find.byKey(const Key('pool-copy')), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((poolById(st, 'p-groc')['monthlyLimits'] as Map)[month], isNull);
    expect(find.byKey(const Key('pool-copy')), findsOneWidget);
  });

  testWidgets("Money out's pool line follows the amount", (tester) async {
    await pumpMonthly(tester, edit: twoPools);
    await tester.tap(find.byKey(const Key('kira-bubble')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('radial-outflow')));
    await tester.pumpAndSettle();
    if (find.byKey(const Key('money-out-pool')).evaluate().isEmpty) {
      await tapKey(tester, 'money-out-more');
    }
    // The active pool is picked; nothing typed yet.
    expect(
      textAt(tester, 'money-out-pool-line'),
      'This will put Shopping at RM 570.00 / RM 500.00 — over by RM 70.00.',
    );
    await type(tester, 'money-out-amount', '10');
    expect(
      textAt(tester, 'money-out-pool-line'),
      'This will put Shopping at RM 580.00 / RM 500.00 — over by RM 80.00.',
    );
  });

  testWidgets("a bill's pool line counts the bill's month", (tester) async {
    await pumpMonthly(tester, edit: twoPools);
    await tapKey(tester, 'month-prev');
    await tapKey(tester, 'add-bill');
    await type(tester, 'bill-amount', '100');
    // November: nothing tagged to Shopping yet.
    expect(
      textAt(tester, 'bill-pool-line'),
      'Shopping: RM 100.00 of RM 500.00 — RM 400.00 left.',
    );
  });
}

Json poolOf(Json raw, String id) =>
    (raw['budgetPools'] as List).cast<Json>().firstWhere((p) => p['id'] == id);
