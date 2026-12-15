import 'package:duitful/kira/kira_thanks.dart';
import 'package:duitful/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _host(
  WidgetTester tester,
  void Function(BuildContext) open, {
  bool still = false,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 780 * 3);
  addTearDown(tester.view.reset);
  if (still) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: buildDuitfulTheme(Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            key: const Key('open'),
            onPressed: () => open(context),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('open')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// The dance loops, so settle by time, not pumpAndSettle.
Future<void> _run(WidgetTester tester, [int ms = 2000]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('AI+ thanks: Kira dances, says thank you, asks to turn on', (
    tester,
  ) async {
    var on = false;
    await _host(
      tester,
      (c) =>
          showKiraThanks(c, offerTurnOn: true, turnOn: () async => on = true),
    );
    expect(find.byKey(const Key('kira-thanks')), findsOneWidget);
    expect(find.byKey(const Key('kira-dance-bow')), findsOneWidget);
    expect(find.text('Thank you! Terima kasih!'), findsOneWidget);
    expect(find.text('One step left: turn it on below.'), findsOneWidget);
    await _run(tester);
    // Let's go waits for the tick.
    await tester.tap(find.byKey(const Key('kira-thanks-go')));
    await tester.pump();
    expect(find.byKey(const Key('kira-thanks')), findsOneWidget);
    expect(on, isFalse);
    await tester.tap(find.byKey(const Key('kira-thanks-use')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('kira-thanks-go')));
    await _run(tester, 500);
    expect(on, isTrue);
    expect(find.byKey(const Key('kira-thanks')), findsNothing);
  });

  testWidgets('AI+ thanks with AI+ already on: just Let\'s go', (tester) async {
    await _host(tester, (c) => showKiraThanks(c));
    expect(find.text('Duitful AI+ is ready to help.'), findsOneWidget);
    expect(find.byKey(const Key('kira-thanks-use')), findsNothing);
    expect(find.byKey(const Key('kira-thanks-later')), findsNothing);
    await tester.tap(find.byKey(const Key('kira-thanks-go')));
    await _run(tester, 500);
    expect(find.byKey(const Key('kira-thanks')), findsNothing);
  });

  testWidgets('Pro welcome: dancing Kira and what Pro unlocked', (
    tester,
  ) async {
    await _host(tester, showProCelebrate);
    expect(find.byKey(const Key('pro-celebrate')), findsOneWidget);
    expect(find.byKey(const Key('kira-dance-bow')), findsOneWidget);
    expect(find.text('Duitful Pro — yours.'), findsOneWidget);
    expect(find.text('Every debt & pay-later plan'), findsOneWidget);
    await _run(tester);
    await tester.tap(find.byKey(const Key('pro-celebrate-ok')));
    await _run(tester, 500);
    expect(find.byKey(const Key('pro-celebrate')), findsNothing);
  });

  testWidgets('reduced motion: Kira stands still, nothing loops', (
    tester,
  ) async {
    await _host(tester, showProCelebrate, still: true);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('kira-dance-bow')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pro-celebrate-ok')));
    await tester.pumpAndSettle();
  });

  testWidgets('the wait card: a tap changes the line; status updates', (
    tester,
  ) async {
    late KiraWait wait;
    await _host(tester, (c) => wait = KiraWait.show(c));
    expect(find.text('Completing purchase…'), findsOneWidget);
    expect(find.text('Checking with the store…'), findsOneWidget);
    await tester.tap(find.byKey(const Key('kira-wait-stage')));
    await _run(tester, 1500);
    expect(find.text('Almost there…'), findsOneWidget);
    wait.status.value = 'Verifying your subscription…';
    await tester.pump();
    expect(find.text('Verifying your subscription…'), findsOneWidget);
    // Back can't close it; only the purchase ending does.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('kira-wait')), findsOneWidget);
    wait.close();
    await _run(tester, 500);
    expect(find.byKey(const Key('kira-wait')), findsNothing);
  });
}
