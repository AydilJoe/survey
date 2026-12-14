import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/home/home_layout.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _now = DateTime(2026, 12, 10, 9);

List<String> _keys(Json st) => [
  for (final c in homeLayoutCards(st)) homeCardKey(c),
];

Future<VaultController> _pump(WidgetTester tester, DuitfulState st) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 780 * 3);
  addTearDown(tester.view.reset);
  final v = VaultController.unlocked(st);
  await tester.pumpWidget(DuitfulApp(vault: v, now: _now));
  await tester.pumpAndSettle();
  return v;
}

Future<void> _openEdit(WidgetTester tester) async {
  final btn = find.byKey(const Key('btn-edit-home'));
  await tester.scrollUntilVisible(
    btn,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(btn);
  await tester.pumpAndSettle();
}

void main() {
  group('layout', () {
    test('null is the default glance', () {
      final st = DuitfulState.empty().raw;
      expect(_keys(st), ['hero', 'today', 'upcoming', 'cats']);
      expect(st['homeLayout'], isNull);
    });

    test('up, down, remove, add, reset', () {
      final st = DuitfulState.empty().raw;
      expect(homeEditAct(st, 'up', 'hero'), isNull);
      expect(homeEditAct(st, 'remove', 'hero'), isNull);
      expect(homeEditAct(st, 'up', 'today'), 'Today moved up');
      expect(_keys(st), ['today', 'hero', 'upcoming', 'cats']);
      expect(homeEditAct(st, 'down', 'cats'), isNull);
      expect(homeEditAct(st, 'remove', 'upcoming'), 'Upcoming removed');
      expect(homeEditAdd(st, 'debts'), 'Debts added');
      expect(_keys(st), ['today', 'hero', 'cats', 'debts']);
      expect([
        for (final a in homeAddable(st)) homeCardKey(a),
      ], isNot(contains('debts')));
      expect(homeEditReset(st), 'Home is back to the default.');
      expect(st['homeLayout'], isNull);
    });

    test('one goal card per goal, then none', () {
      final st = DuitfulState.empty().raw;
      st['savings'] = [
        {'id': 'g1', 'name': 'Trip', 'target': 1000, 'current': 100},
        {'id': 'g2', 'name': 'Phone', 'target': 3000, 'current': 0},
      ];
      List<String> goalsAddable() => [
        for (final a in homeAddable(st))
          if (a['id'] == 'goal') homeCardKey(a),
      ];
      expect(goalsAddable(), ['goal:g1']);
      homeEditAdd(st, 'goal', 'g1');
      expect(goalsAddable(), ['goal:g2']);
      homeEditAdd(st, 'goal', 'g2');
      expect(goalsAddable(), isEmpty);
      expect(homeRowName(st, homeLayoutCards(st).last), 'Savings goal: Phone');
    });
  });

  testWidgets('Edit Home adds a card, moves it and resets', (tester) async {
    final v = await _pump(tester, DuitfulState.empty());
    expect(find.byKey(const Key('home-dash-debts')), findsNothing);
    await _openEdit(tester);
    expect(find.byKey(const Key('home-edit')), findsOneWidget);
    expect(find.byKey(const Key('home-edit-reset')), findsNothing);

    final add = find.byKey(const Key('home-edit-add-debts'));
    await tester.scrollUntilVisible(
      add,
      100,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('home-edit')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(_keys(v.state.raw).last, 'debts');
    expect(find.byKey(const Key('home-edit-row-debts')), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('home-edit-row-debts')),
        matching: find.byKey(const Key('home-edit-up')),
      ),
    );
    await tester.pumpAndSettle();
    expect(_keys(v.state.raw), ['hero', 'today', 'upcoming', 'debts', 'cats']);

    await tester.tap(find.byKey(const Key('home-edit-done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-dash-debts')), findsOneWidget);
    expect(find.text('No debts yet'), findsOneWidget);

    // A tap on the card's link opens Debts.
    await tester.tap(
      find
          .descendant(
            of: find.byKey(const Key('home-dash-debts')),
            matching: find.byType(InkWell),
          )
          .last,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-dash-debts')), findsNothing);
  });

  testWidgets('holding a card opens Edit Home; reset brings the default', (
    tester,
  ) async {
    final st = DuitfulState.empty();
    homeEditAct(st.raw, 'remove', 'today');
    final v = await _pump(tester, st);
    expect(find.text('Nothing logged today.'), findsNothing);
    await tester.longPress(find.byKey(const Key('home-card-hero')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-edit')), findsOneWidget);
    // The balance is always on Home.
    expect(
      find.descendant(
        of: find.byKey(const Key('home-edit-row-hero')),
        matching: find.byKey(const Key('home-edit-remove')),
      ),
      findsNothing,
    );
    final reset = find.byKey(const Key('home-edit-reset'));
    await tester.scrollUntilVisible(
      reset,
      100,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('home-edit')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(v.state.raw['homeLayout'], isNull);
    await tester.tap(find.byKey(const Key('home-edit-done')));
    await tester.pumpAndSettle();
    expect(find.text('Nothing logged today.'), findsOneWidget);
  });
}
