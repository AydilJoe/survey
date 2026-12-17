// The five 2.0 UI changes: tab names under the icons, a quiet Copy from
// previous month, RM on calendar days, one due chip per debt with a real
// Pay button, and category chips up front in Money out.
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/widgets/buttons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

Future<DuitfulState> pumpApp(
  WidgetTester tester, {
  double height = 2600,
  void Function(Json raw)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = Size(360 * 3, height * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(now);
  edit?.call(st.raw);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  return st;
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the phone tab bar names every tab under its icon', (
    tester,
  ) async {
    await pumpApp(tester, height: 780);
    for (final t in ['home', 'monthly', 'debts', 'savings']) {
      final label = '${t[0].toUpperCase()}${t.substring(1)}';
      expect(
        find.descendant(
          of: find.byKey(Key('tab-$t')),
          matching: find.text(label),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('Copy from previous month is a quiet button', (tester) async {
    await pumpApp(tester);
    await tapKey(tester, 'tab-monthly');
    await tapKey(tester, 'month-next');
    final copy = find.byKey(const Key('copy-prev'));
    expect(copy, findsOneWidget);
    expect(tester.widget<DuitfulButton>(copy).look, ButtonLook.ghost);
  });

  testWidgets('calendar days with spending show RM', (tester) async {
    await pumpApp(tester);
    await tapKey(tester, 'tab-monthly');
    final amts = find.byWidgetPredicate(
      (w) =>
          w is RichText &&
          w.key == null &&
          w.text.toPlainText().startsWith('RM '),
    );
    final cells = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('cal-amt-'),
    );
    expect(cells, findsWidgets);
    expect(
      find.descendant(of: find.byKey(const Key('cal-card')), matching: amts),
      findsWidgets,
    );
  });

  testWidgets('a debt row says when it is due once, beside a Pay button', (
    tester,
  ) async {
    await pumpApp(tester);
    await tapKey(tester, 'tab-debts');
    final rows = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('debt-due-'),
    );
    expect(rows, findsWidgets);
    for (final e in rows.evaluate()) {
      final due = (e.widget as Text).data!;
      final id = (e.widget.key! as ValueKey<String>).value.substring(9);
      final row = find.byKey(Key('debt-$id'));
      expect(
        find.descendant(of: row, matching: find.textContaining(due)),
        findsOneWidget,
        reason: '$id shows "$due" once',
      );
      expect(
        find.descendant(of: row, matching: find.byType(FilledButton)),
        findsOneWidget,
      );
    }
  });

  testWidgets('a category chip files a spend without More details', (
    tester,
  ) async {
    final st = await pumpApp(
      tester,
      height: 1400,
      edit: (raw) => raw['dailyExpenses'] = <Object?>[],
    );
    await tester.tap(find.byKey(const Key('kira-bubble')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('radial-outflow')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('money-out-category')), findsNothing);
    await tester.enterText(find.byKey(const Key('money-out-amount')), '12');
    await tapKey(tester, 'quick-cat-0');
    await tapKey(tester, 'money-out-save');
    final list = st.raw['dailyExpenses'] as List;
    expect((list.last as Map)['category'], 'Food');
  });
}
