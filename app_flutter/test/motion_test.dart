// Interaction motion (lib/widgets/motion.dart): figures roll, bars glide,
// rows land and fold, and Reduce Motion stops all of it.
import 'package:duitful/data/debt_pet.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/debts/debt_pet_card.dart';
import 'package:duitful/haptics.dart';
import 'package:duitful/kira/kira_moments.dart';
import 'package:duitful/main.dart';
import 'package:duitful/money.dart';
import 'package:duitful/theme/theme.dart';
import 'package:duitful/widgets/motion.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget host(Widget child, {bool still = false}) => MaterialApp(
  theme: buildDuitfulTheme(Brightness.light),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(body: Center(child: child)),
  ),
);

/// Every haptic the app asks for, by its platform name.
List<String> recordHaptics(WidgetTester tester) {
  final out = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') out.add('${call.arguments}');
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return out;
}

const mediumTap = 'HapticFeedbackType.mediumImpact';
const tick = 'HapticFeedbackType.selectionClick';

Widget rows(List<String> ids, {Object? scope}) => SizedBox(
  width: 300,
  child: LandingRows(
    scope: scope,
    rows: [
      for (final id in ids) (id, SizedBox(height: 40, child: Text('row $id'))),
    ],
  ),
);

void main() {
  group('figures', () {
    testWidgets('the first is simply there; a change rolls to it', (
      tester,
    ) async {
      Widget money(int sen) =>
          host(RollingMoney(sen: sen, style: const TextStyle()));
      await tester.pumpWidget(money(10000));
      expect(find.text(formatRm(10000)), findsOneWidget);
      await tester.pumpWidget(money(20000));
      await tester.pump(const Duration(milliseconds: 60));
      final mid = tester.widget<Text>(find.byType(Text));
      expect(mid.data, isNot(formatRm(10000)));
      expect(mid.data, isNot(formatRm(20000)));
      // A screen reader hears only where it ends.
      expect(mid.semanticsLabel, formatRm(20000));
      await tester.pumpAndSettle();
      expect(find.text(formatRm(20000)), findsOneWidget);
    });

    testWidgets('Reduce Motion: there at once', (tester) async {
      Widget money(int sen) =>
          host(RollingMoney(sen: sen, style: const TextStyle()), still: true);
      await tester.pumpWidget(money(10000));
      await tester.pumpWidget(money(20000));
      await tester.pump();
      expect(find.text(formatRm(20000)), findsOneWidget);
    });

    testWidgets('a bar grows once, then glides; over the top stays full', (
      tester,
    ) async {
      Widget bar(double v) => host(
        SizedBox(
          width: 200,
          child: GlideBar(
            value: v,
            grow: true,
            color: Colors.green,
            background: Colors.grey,
          ),
        ),
      );
      double shown() => tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value!;
      await tester.pumpWidget(bar(0.5));
      expect(shown(), 0);
      await tester.pumpAndSettle();
      expect(shown(), 0.5);
      await tester.pumpWidget(bar(1.7));
      await tester.pump(const Duration(milliseconds: 40));
      expect(shown(), inExclusiveRange(0.5, 1));
      await tester.pumpAndSettle();
      expect(shown(), 1);
    });
  });

  group('rows', () {
    testWidgets('a new row opens, a deleted one folds, Undo returns', (
      tester,
    ) async {
      double height() => tester.getSize(find.byType(LandingRows)).height;
      await tester.pumpWidget(host(rows(['a', 'b'])));
      expect(height(), 80);
      await tester.pumpWidget(host(rows(['new', 'a', 'b'])));
      await tester.pump(const Duration(milliseconds: 40));
      expect(height(), inExclusiveRange(80, 120));
      await tester.pumpAndSettle();
      expect(height(), 120);

      await tester.pumpWidget(host(rows(['new', 'b'])));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('row a'), findsOneWidget); // folding where it was
      expect(height(), inExclusiveRange(80, 120));
      await tester.pumpAndSettle();
      expect(find.text('row a'), findsNothing);
      expect(height(), 80);

      await tester.pumpWidget(host(rows(['new', 'a', 'b'])));
      await tester.pumpAndSettle();
      expect(height(), 120);
    });

    testWidgets('Undo in the middle of the fold keeps one row', (tester) async {
      await tester.pumpWidget(host(rows(['a', 'b'])));
      await tester.pumpWidget(host(rows(['b'])));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpWidget(host(rows(['a', 'b'])));
      await tester.pumpAndSettle();
      expect(find.text('row a'), findsOneWidget);
      expect(tester.getSize(find.byType(LandingRows)).height, 80);
    });

    testWidgets('another month, an import and Reduce Motion just show', (
      tester,
    ) async {
      double height() => tester.getSize(find.byType(LandingRows)).height;
      await tester.pumpWidget(host(rows(['a'], scope: 1)));
      await tester.pumpWidget(host(rows(['x', 'y'], scope: 2)));
      await tester.pump();
      expect(find.text('row a'), findsNothing);
      expect(height(), 80);
      await tester.pumpWidget(
        host(rows(['x', 'y', '1', '2', '3', '4'], scope: 2)),
      );
      await tester.pump();
      expect(height(), 240);
      await tester.pumpWidget(host(rows(['a']), still: true));
      await tester.pumpWidget(host(rows(['a', 'b']), still: true));
      await tester.pump();
      expect(height(), 80);
      await tester.pumpWidget(host(rows(['b']), still: true));
      await tester.pump();
      expect(height(), 40);
      await tester.pumpAndSettle();
    });

    testWidgets('rows without an id never clash', (tester) async {
      await tester.pumpWidget(host(rows(['', '', ''])));
      expect(tester.takeException(), isNull);
      expect(find.text('row '), findsNWidgets(3));
    });
  });

  group('Kira grows', () {
    DebtPetView pet(int pct, int level, {String mood = 'proud'}) => DebtPetView(
      pct: pct,
      level: level,
      mood: mood,
      line: 'line',
      debtFree: false,
    );
    Widget card(DebtPetView v, {bool shown = true}) => MaterialApp(
      theme: buildDuitfulTheme(Brightness.light),
      home: Scaffold(
        body: TickerMode(enabled: shown, child: DebtPetCard(view: v)),
      ),
    );

    testWidgets('a level reached by paying bursts once, with one tap', (
      tester,
    ) async {
      final taps = recordHaptics(tester);
      await tester.pumpWidget(card(pet(9, 0)));
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(KiraBurst), findsNothing);
      await tester.pumpWidget(card(pet(11, 1)));
      await tester.pump();
      expect(find.byType(KiraBurst), findsOneWidget);
      expect(taps, [mediumTap]);
      await tester.pumpWidget(card(pet(12, 1)));
      await tester.pump(const Duration(seconds: 2));
      expect(taps, [mediumTap]);
    });

    testWidgets('not for a debt deleted; and it waits for the tab', (
      tester,
    ) async {
      final taps = recordHaptics(tester);
      await tester.pumpWidget(card(pet(9, 0)));
      await tester.pumpWidget(card(pet(30, 2, mood: 'happy')));
      await tester.pump();
      expect(taps, isEmpty);
      await tester.pumpWidget(card(pet(55, 3), shown: false));
      await tester.pump();
      expect(taps, isEmpty);
      await tester.pumpWidget(card(pet(55, 3)));
      await tester.pump();
      expect(taps, [mediumTap]);
      await tester.pump(const Duration(seconds: 2));
    });
  });

  testWidgets('a shake moves and comes back to rest', (tester) async {
    await tester.pumpWidget(
      host(const Shake(count: 0, child: Text('field'))),
    );
    final rest = tester.getTopLeft(find.text('field')).dx;
    await tester.pumpWidget(
      host(const Shake(count: 1, child: Text('field'))),
    );
    await tester.pump(const Duration(milliseconds: 30));
    expect(tester.getTopLeft(find.text('field')).dx, isNot(rest));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('field')).dx, closeTo(rest, 0.01));
  });

  testWidgets('a tab ticks and swaps at once; the same tab does not', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final now = DateTime(2026, 12, 10, 9);
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(sampleState(now)), now: now),
    );
    await tester.pumpAndSettle();
    final taps = recordHaptics(tester);
    await tester.tap(find.byKey(const Key('tab-monthly')));
    await tester.pump();
    expect(
      find.byKey(const Key('monthly-screen')).hitTestable(),
      findsOneWidget,
    );
    expect(taps, [tick]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tab-monthly')));
    await tester.pumpAndSettle();
    expect(taps, [tick]);
    // Another month ticks too.
    await tester.tap(find.byKey(const Key('month-next')));
    await tester.pumpAndSettle();
    expect(taps, [tick, tick]);
  });

  test('a disabled switch stays disabled; a tick needs haptics on', () {
    expect(Haptics.ticked(null), isNull);
    TestWidgetsFlutterBinding.ensureInitialized();
    bool? got;
    hapticsOn = false;
    addTearDown(() => hapticsOn = true);
    Haptics.ticked((on) => got = on)!(true);
    expect(got, isTrue);
  });
}
