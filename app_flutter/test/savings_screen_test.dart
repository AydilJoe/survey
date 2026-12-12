import 'package:duitful/data/goals.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

Json goal(String id, String name, num target, num current) => {
  'id': id,
  'createdAt': 1790000000000,
  'name': name,
  'target': target,
  'current': current,
};

void twoGoals(Json raw) => raw['savings'] = <Object?>[
  goal('g-ef', 'Emergency fund', 10000, 2500),
  goal('g-phone', 'Phone', 3000, 2990),
];

/// A tall view so the whole tab is built (the page is a lazy ListView).
Future<DuitfulState> pumpSavings(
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
  await tester.tap(find.byKey(const Key('tab-savings')));
  await tester.pumpAndSettle();
  return st;
}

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

Future<void> type(WidgetTester tester, String key, String text) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

List<Json> goals(DuitfulState st) => (st.raw['savings'] as List).cast<Json>();

void main() {
  testWidgets('the tab shows each goal with its bar and figures', (
    tester,
  ) async {
    final st = await pumpSavings(tester, edit: twoGoals);
    expect(find.byKey(const Key('savings-screen')), findsOneWidget);
    for (final g in goalCards(st.raw)) {
      expect(inside('goal-pct-${g.id}', g.pct!), findsOneWidget);
      expect(inside('goal-saved-${g.id}', g.saved), findsOneWidget);
      expect(inside('goal-left-${g.id}', g.left), findsOneWidget);
    }
    // Just short of the target: 99%, never 100% beside "to go".
    expect(inside('goal-pct-g-phone', '99%'), findsOneWidget);
    expect(inside('goal-left-g-phone', 'RM 10.00 to go'), findsOneWidget);
    expect(inside('goal-free-count', '2 of 5 free goals used'), findsOneWidget);
  });

  testWidgets('no goals: the empty card opens the sheet', (tester) async {
    await pumpSavings(tester);
    expect(find.byKey(const Key('goals-empty')), findsOneWidget);
    expect(find.byKey(const Key('goal-free-count')), findsNothing);
    await tapKey(tester, 'goals-empty-add');
    expect(find.byKey(const Key('goal-sheet')), findsOneWidget);
    expect(find.text('Add a savings goal'), findsWidgets);
  });

  testWidgets('add a goal: the sheet saves it and says so', (tester) async {
    final st = await pumpSavings(tester);
    await tapKey(tester, 'add-goal');
    await type(tester, 'goal-name', 'Umrah');
    await type(tester, 'goal-target', '15000');
    await type(tester, 'goal-current', '1200');
    await tapKey(tester, 'goal-save');
    expect(find.byKey(const Key('goal-sheet')), findsNothing);
    expect(find.text('Savings goal added: Umrah'), findsOneWidget);
    final g = goals(st).single;
    expect(g['name'], 'Umrah');
    expect(g['target'], 15000);
    expect(g['current'], 1200);
    expect(inside('goal-pct-${g['id']}', '8%'), findsOneWidget);
  });

  testWidgets('a target of 0 says so instead of doing nothing', (tester) async {
    final st = await pumpSavings(tester);
    await tapKey(tester, 'add-goal');
    await type(tester, 'goal-name', '   ');
    await type(tester, 'goal-target', '0');
    await tapKey(tester, 'goal-save');
    expect(find.byKey(const Key('goal-sheet')), findsOneWidget);
    expect(find.text('Enter a name.'), findsOneWidget);
    expect(find.text('Enter a target above 0.'), findsOneWidget);
    expect(goals(st), isEmpty);
  });

  testWidgets('at the free limit the sheet says so before any typing', (
    tester,
  ) async {
    final st = await pumpSavings(
      tester,
      edit: (raw) => raw['savings'] = <Object?>[
        for (var i = 1; i <= 5; i++) goal('g-$i', 'Goal $i', 1000, 100),
      ],
    );
    await tapKey(tester, 'add-goal');
    expect(
      inside(
        'goal-gate',
        "You've hit the free limit of 5 goals. Pro tracks unlimited.",
      ),
      findsOneWidget,
    );
    await type(tester, 'goal-name', 'Sixth');
    await type(tester, 'goal-target', '600');
    await tapKey(tester, 'goal-save');
    expect(find.byKey(const Key('goal-sheet')), findsOneWidget);
    expect(goals(st).length, 5);
  });

  testWidgets('edit to the target: the goal is reached and cheered', (
    tester,
  ) async {
    final st = await pumpSavings(tester, edit: twoGoals);
    await tapKey(tester, 'goal-menu-g-phone');
    await tester.tap(find.byKey(const Key('goal-edit')));
    await tester.pumpAndSettle();
    expect(find.text('Edit savings goal'), findsOneWidget);
    final saved = tester.widget<TextField>(
      find.byKey(const Key('goal-current')),
    );
    expect(saved.controller!.text, '2990');
    await type(tester, 'goal-current', '3000');
    await tapKey(tester, 'goal-save');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(goals(st)[1]['current'], 3000);
    expect(inside('goal-left-g-phone', 'reached'), findsOneWidget);
    expect(find.text('Phone reached. Well done.'), findsOneWidget);
  });

  testWidgets('delete with Undo', (tester) async {
    final st = await pumpSavings(tester, edit: twoGoals);
    await tapKey(tester, 'goal-menu-g-ef');
    await tester.tap(find.byKey(const Key('goal-delete')));
    await tester.pumpAndSettle();
    expect(find.text('Deleted Emergency fund'), findsOneWidget);
    expect(goals(st).map((g) => g['id']), ['g-phone']);
    expect(find.byKey(const Key('goal-g-ef')), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(goals(st).map((g) => g['id']), ['g-ef', 'g-phone']);
    expect(find.byKey(const Key('goal-g-ef')), findsOneWidget);
  });

  testWidgets('Add money books a deposit through Money out', (tester) async {
    final st = await pumpSavings(tester, edit: twoGoals);
    final before = (st.raw['dailyExpenses'] as List).length;
    await tapKey(tester, 'goal-add-g-ef');
    expect(find.byKey(const Key('money-out-sheet')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('money-out-amount')), '500');
    await tapKey(tester, 'money-out-save');
    expect(find.text('Savings added · RM 500.00'), findsOneWidget);
    expect(goals(st).first['current'], 3000);
    final entries = (st.raw['dailyExpenses'] as List).cast<Json>();
    expect(entries.length, before + 1);
    final e = entries.firstWhere((x) => x['savingId'] == 'g-ef');
    expect(e['kind'], 'saving');
    expect(e['amount'], 500);
    expect(inside('goal-pct-g-ef', '30%'), findsOneWidget);
  });

  testWidgets('Money out with no goals: Add a goal opens this tab\'s sheet', (
    tester,
  ) async {
    await pumpSavings(tester);
    await tester.tap(find.byKey(const Key('kira-bubble')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('radial-outflow')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'money-out-saving');
    await tester.enterText(find.byKey(const Key('money-out-amount')), '50');
    await tapKey(tester, 'money-out-save');
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('money-out-need-first')),
        matching: find.text('Add a goal'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('savings-screen')), findsOneWidget);
    expect(find.byKey(const Key('goal-sheet')), findsOneWidget);
  });

  testWidgets('a goal with no target says so', (tester) async {
    await pumpSavings(
      tester,
      edit: (raw) => raw['savings'] = <Object?>[goal('g-x', 'Someday', 0, 300)],
    );
    expect(find.byKey(const Key('goal-pct-g-x')), findsNothing);
    expect(inside('goal-saved-g-x', 'RM 300.00 saved'), findsOneWidget);
    expect(inside('goal-left-g-x', 'No target yet'), findsOneWidget);
  });
}
