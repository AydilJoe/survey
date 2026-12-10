import 'package:duitful/data/glance.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/money.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);
final glance = HomeGlance.fromState(sampleState(now), now);

Future<void> pumpApp(
  WidgetTester tester, {
  double width = 360,
  ThemeMode mode = ThemeMode.light,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = Size(width * 3, 780 * 3);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    DuitfulApp(
      vault: VaultController.unlocked(sampleState(now)),
      now: now,
      themeMode: mode,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Home shows the balance, Today and Upcoming', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester);

    expect(find.text('Duitful'), findsOneWidget);
    expect(find.text('BALANCE LEFT THIS MONTH'), findsOneWidget);
    expect(find.text('December 2026'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Balance left this month ${formatRm(glance.balanceSen)}',
      ),
      findsOneWidget,
    );
    expect(find.text('Total debt'), findsOneWidget);
    expect(find.text(formatRm(glance.debtSen)), findsOneWidget);

    expect(find.text('Today'), findsWidgets); // the card title and a day chip
    expect(find.text(formatRm(glance.todaySen)), findsOneWidget);
    expect(
      find.textContaining('Nasi lemak', findRichText: true),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(
      find.byKey(const Key('upcoming-card')),
      200,
    );
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('Next 3 days'), findsOneWidget);
    expect(find.text('Unifi'), findsOneWidget);
    expect(find.text('Salary'), findsOneWidget);
    expect(find.text('Tmrw'), findsOneWidget);
    expect(find.text('3d'), findsOneWidget);
    // The car's due day (the 7th) has passed and nothing else is due.
    expect(find.textContaining('more coming up'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a positive balance is green, Fraunces', (tester) async {
    await pumpApp(tester);
    final rich = tester.widget<RichText>(
      find
          .descendant(
            of: find.byKey(const Key('hero-balance')),
            matching: find.byType(RichText),
          )
          .first,
    );
    // Text.rich wraps our span in one carrying the default style.
    final figure = (rich.text as TextSpan).children!.single as TextSpan;
    expect(figure.style!.color, DuitfulColors.light.gain);
    expect(figure.style!.fontFamily, 'Fraunces');
    expect(figure.toPlainText(), contains('2,716'));
  });

  testWidgets('the spend bar fills to the share of income gone', (
    tester,
  ) async {
    await pumpApp(tester);
    final bar = find.byWidgetPredicate((w) => w is FractionallySizedBox);
    expect(
      tester.widget<FractionallySizedBox>(bar).widthFactor,
      closeTo(glance.spentShare, 1e-9),
    );
    final fill = tester.getSize(
      find.descendant(of: bar, matching: find.byType(DecoratedBox)),
    );
    expect(fill.height, 6);
    expect(fill.width, greaterThan(100));
  });

  testWidgets('bottom bar: Home · Monthly · bubble · Debts · Savings', (
    tester,
  ) async {
    await pumpApp(tester);
    final xs = [
      for (final k in [
        'tab-home',
        'tab-monthly',
        'kira-bubble',
        'tab-debts',
        'tab-savings',
      ])
        tester.getCenter(find.byKey(Key(k))).dx,
    ];
    expect(xs, orderedEquals([...xs]..sort()));
    // The bubble rises out of the bar.
    expect(
      tester.getTopLeft(find.byKey(const Key('kira-bubble'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('tab-home'))).dy),
    );

    await tester.tap(find.byKey(const Key('tab-debts')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Debts isn’t built yet'), findsOneWidget);
    expect(find.byKey(const Key('home-hero')).hitTestable(), findsNothing);

    await tester.tap(find.byKey(const Key('tab-home')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-hero')).hitTestable(), findsOneWidget);
  });

  testWidgets('the bubble says adding comes next', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('kira-bubble')));
    await tester.pump();
    expect(find.text('Adding entries comes next.'), findsOneWidget);
  });

  testWidgets('tabs and the bubble are labelled for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);
    for (final label in ['Home', 'Monthly', 'Add', 'Debts', 'Savings']) {
      expect(find.bySemanticsLabel(label), findsWidgets, reason: label);
    }
    expect(
      tester.getSemantics(find.byKey(const Key('tab-home'))),
      isSemantics(
        isSelected: true,
        isButton: true,
        hasTapAction: true,
        label: 'Home',
      ),
    );
    handle.dispose();
  });

  testWidgets('dark theme uses the dark tokens', (tester) async {
    await pumpApp(tester, mode: ThemeMode.dark);
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(
      scaffold.backgroundColor ??
          Theme.of(tester.element(find.byType(Scaffold)))
              .scaffoldBackgroundColor,
      DuitfulColors.dark.bg,
    );
  });

  for (final width in [320.0, 412.0, 800.0]) {
    testWidgets('nothing overflows at ${width.toInt()}px', (tester) async {
      await pumpApp(tester, width: width);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const Key('upcoming-card')),
        200,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
