import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/kira/kira.dart';
import 'package:duitful/kira/kira_moments.dart';
import 'package:duitful/main.dart';
import 'package:duitful/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _now = DateTime(2026, 12, 10, 9);

Future<DuitfulState> _pump(
  WidgetTester tester, {
  void Function(Json raw)? edit,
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
  final st = sampleState(_now);
  edit?.call(st.raw);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: _now),
  );
  await tester.pumpAndSettle();
  return st;
}

Future<void> _logSpend(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('kira-bubble')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('radial-outflow')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('money-out-amount')), '12.5');
  await tester.ensureVisible(find.byKey(const Key('money-out-save')));
  await tester.tap(find.byKey(const Key('money-out-save')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Widget _host(Widget child) => MaterialApp(
  theme: buildDuitfulTheme(Brightness.light),
  home: Scaffold(
    body: Center(child: SizedBox(width: 200, height: 200, child: child)),
  ),
);

void main() {
  testWidgets('a logged spend: Kira hops onto the toast', (tester) async {
    await _pump(tester);
    await _logSpend(tester);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.byKey(const Key('kira-hop')), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion: the toast alone', (tester) async {
    await _pump(tester, still: true);
    await _logSpend(tester);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.byKey(const Key('kira-hop')), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('over for the month: the kind note, Today steps aside', (
    tester,
  ) async {
    await _pump(
      tester,
      edit: (raw) {
        raw['income'] = [
          {'id': 'i1', 'name': 'Salary', 'amount': 100, 'month': '2026-12'},
        ];
      },
    );
    expect(find.byKey(const Key('hero-kira-note')), findsOneWidget);
    expect(find.text('A bit over this month. It happens.'), findsOneWidget);
    expect(find.byKey(const Key('today-kira')), findsNothing);
  });

  testWidgets('the burst draws, then rests; never when still', (tester) async {
    await tester.pumpWidget(_host(const KiraBurst(seed: 1)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.descendant(
        of: find.byType(KiraBurst),
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(KiraBurst),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(_host(const KiraBurst(key: Key('b2'), seed: 1)));
    expect(
      find.descendant(
        of: find.byType(KiraBurst),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );
  });

  testWidgets('a tap on Kira squishes, and the tap still reaches the button', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(GestureDetector(onTap: () => taps++, child: const Kira(width: 60))),
    );
    await tester.tap(find.byType(Kira));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final squished = tester
        .widgetList<Transform>(
          find.descendant(
            of: find.byType(Kira),
            matching: find.byType(Transform),
          ),
        )
        .any((t) => t.transform.getMaxScaleOnAxis() > 1.01);
    expect(squished, isTrue);
    await tester.pumpAndSettle();
    expect(taps, 1);
  });
}
