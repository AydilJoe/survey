import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/tier.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/shell/radial.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);
final nowMs = now.millisecondsSinceEpoch;
const day = 24 * 60 * 60 * 1000;

Future<DuitfulState> pumpApp(
  WidgetTester tester, {
  double width = 360,
  double height = 780,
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
  return st;
}

Future<void> openRadial(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('kira-bubble')));
  await tester.pumpAndSettle();
}

void expectNear(List<Offset> got, List<List<double>> want) {
  expect(got.length, want.length);
  for (var i = 0; i < want.length; i++) {
    expect(got[i].dx, closeTo(want[i][0], 1e-3), reason: 'x $i');
    expect(got[i].dy, closeTo(want[i][1], 1e-3), reason: 'y $i');
  }
}

void main() {
  group('radialArc matches the web app', () {
    test('four items, the widest arc', () {
      expectNear(radialArc(4, 138, 156), [
        [-133.9008, 37.7398],
        [-60.6189, 140.1436],
        [61.7908, 139.4881],
        [133.9008, 37.7398],
      ]);
    });
    test('four items, the smallest arc', () {
      expectNear(radialArc(4, 114, 126), [
        [-110.6137, 30.4822],
        [-50.0765, 113.1929],
        [51.0445, 112.6634],
        [110.6137, 30.4822],
      ]);
    });
    test('three items put the middle one straight up', () {
      expectNear(radialArc(3, 120, 140), [
        [-116.4355, 33.8691],
        [0, 140],
        [116.4355, 33.8691],
      ]);
    });
    test('positions sit over the bubble, left to right', () {
      final ps = radialPositions(
        4,
        const Offset(180, 700),
        const Size(360, 780),
      );
      for (final p in ps) {
        expect(p.dy, lessThan(700));
      }
      expect(
        ps.map((p) => p.dx).toList(),
        orderedEquals(ps.map((p) => p.dx).toList()..sort()),
      );
    });
  });

  group('Kira tier', () {
    Json base() => sampleState(now).raw;

    test('Free by default', () {
      expect(kiraTier(base(), now), KiraTier.free);
      expect(kiraQuota(base(), now), isNull);
    });
    test('Pro is pro_taste', () {
      expect(kiraTier(base()..['pro'] = true, now), KiraTier.proTaste);
    });
    test('the trial runs 14 days from when it was started', () {
      final raw = base()..['proTrialStartedAt'] = nowMs - 13 * day;
      expect(kiraTier(raw, now), KiraTier.trial);
      raw['proTrialStartedAt'] = nowMs - 14 * day;
      expect(kiraTier(raw, now), KiraTier.free);
      // Pro never counts as a trial.
      raw['proTrialStartedAt'] = nowMs - day;
      raw['pro'] = true;
      expect(isTrialActive(raw, nowMs), isFalse);
    });
    test('AI+ beats Pro while active or in grace', () {
      final raw = base()
        ..['pro'] = true
        ..['aiSub'] = {'active': true, 'expiresAt': nowMs + day};
      expect(kiraTier(raw, now), KiraTier.aiplus);
      raw['aiSub'] = {
        'active': true,
        'expiresAt': nowMs - day,
        'graceUntil': nowMs + day,
      };
      expect(kiraTier(raw, now), KiraTier.aiplus);
      raw['aiSub'] = {'active': true, 'expiresAt': nowMs - day};
      expect(kiraTier(raw, now), KiraTier.proTaste);
      raw['aiSub'] = {'active': false, 'expiresAt': nowMs + day};
      expect(kiraTier(raw, now), KiraTier.proTaste);
    });
    test('the meter only shows a real figure for this month', () {
      final raw = base()
        ..['aiSub'] = {
          'active': true,
          'expiresAt': nowMs + day,
          'periodKey': '2026-12',
          'textLimit': 1000,
          'textUsed': 60,
        };
      final q = kiraQuota(raw, now)!;
      expect((q.left, q.limit), (940, 1000));
      expect(q.meterText, 'Kira this month: 940 of 1000 left');
      // The kira-tiers.md shape.
      raw['aiSub'] = {
        'active': true,
        'expiresAt': nowMs + day,
        'periodKey': '2026-12',
        'text': {'used': 1200, 'limit': 1000},
      };
      expect(kiraQuota(raw, now)!.left, 0);
      // Last month's figure is stale.
      (raw['aiSub'] as Map)['periodKey'] = '2026-11';
      expect(kiraQuota(raw, now), isNull);
      // No limit, no meter.
      raw['aiSub'] = {'active': true, 'expiresAt': nowMs + day};
      expect(kiraQuota(raw, now), isNull);
      // Pro taste only with the server's own tag.
      raw['pro'] = true;
      raw['aiSub'] = {'active': false, 'periodKey': '2026-12', 'textLimit': 50};
      expect(kiraQuota(raw, now), isNull);
      (raw['aiSub'] as Map)['tier'] = 'pro_taste';
      expect(kiraQuota(raw, now)!.limit, 50);
    });
  });

  group('the radial', () {
    testWidgets('Free: Scan, Money out, Income, Docs, left to right', (
      tester,
    ) async {
      await pumpApp(tester);
      await openRadial(tester);
      final labels = ['Scan', 'Money out', 'Income', 'Docs'];
      for (final l in labels) {
        expect(find.text(l), findsOneWidget, reason: l);
      }
      expect(find.text('Kira'), findsNothing);
      // Labels sit on a Material: no yellow "missing Material" underline.
      for (final l in labels) {
        final style = tester.widget<DefaultTextStyle>(
          find
              .ancestor(
                of: find.text(l),
                matching: find.byType(DefaultTextStyle),
              )
              .first,
        );
        expect(
          style.style.decoration,
          isNot(TextDecoration.underline),
          reason: l,
        );
        expect(
          find.ancestor(of: find.text(l), matching: find.byType(Material)),
          findsWidgets,
          reason: l,
        );
      }
      final xs = [
        for (final k in ['scan', 'outflow', 'income', 'kira'])
          tester.getCenter(find.byKey(Key('radial-$k'))).dx,
      ];
      expect(xs, orderedEquals([...xs]..sort()));
      // Every item sits above the bubble.
      final bubbleY = tester
          .getCenter(find.byKey(const Key('radial-close')))
          .dy;
      for (final k in ['scan', 'outflow', 'income', 'kira']) {
        expect(
          tester.getCenter(find.byKey(Key('radial-$k'))).dy,
          lessThan(bubbleY),
        );
      }
      expect(find.byKey(const Key('radial-meter')), findsNothing);
    });

    testWidgets('paid tiers get Kira and the bubble says so', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, edit: (raw) => raw['pro'] = true);
      expect(find.bySemanticsLabel('Kira: add or ask'), findsOneWidget);
      await openRadial(tester);
      expect(find.text('Kira'), findsOneWidget);
      expect(find.text('Docs'), findsNothing);
      handle.dispose();
    });

    testWidgets('Free bubble is called Add', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester);
      expect(find.bySemanticsLabel('Add'), findsOneWidget);
      expect(find.bySemanticsLabel('Kira: add or ask'), findsNothing);
      handle.dispose();
    });

    testWidgets('Money out is focused first; arrows wrap round', (
      tester,
    ) async {
      await pumpApp(tester);
      await openRadial(tester);
      FocusNode focused() => FocusManager.instance.primaryFocus!;
      expect(focused().debugLabel, 'radial-outflow');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(focused().debugLabel, 'radial-income');
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      expect(focused().debugLabel, 'radial-kira');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(focused().debugLabel, 'radial-scan');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(focused().debugLabel, 'radial-kira');
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pump();
      expect(focused().debugLabel, 'radial-scan');
      // Enter picks the focused item.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Money out'), findsNothing);
    });

    testWidgets('a tap outside, the X and Escape put it away', (tester) async {
      await pumpApp(tester);
      await openRadial(tester);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.text('Money out'), findsNothing);

      await openRadial(tester);
      await tester.tap(find.byKey(const Key('radial-close')));
      await tester.pumpAndSettle();
      expect(find.text('Money out'), findsNothing);

      await openRadial(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Money out'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('Back flows it in instead of leaving Home', (tester) async {
      await pumpApp(tester);
      await openRadial(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Money out'), findsNothing);
      expect(find.byKey(const Key('home-hero')), findsOneWidget);
    });

    testWidgets('Kira / Docs closes it and opens Kira & Docs', (tester) async {
      await pumpApp(tester);
      await openRadial(tester);
      await tester.tap(find.byKey(const Key('radial-kira')));
      await tester.pumpAndSettle();
      expect(find.text('Money out'), findsNothing);
      expect(find.byKey(const Key('btn-voice')), findsOneWidget);
      await tester.tap(find.byKey(const Key('hub-doc-ea')));
      await tester.pumpAndSettle();
      expect(find.text('Reading documents comes next.'), findsOneWidget);
    });

    testWidgets('the meter shows what is left this month', (tester) async {
      await pumpApp(
        tester,
        edit: (raw) => raw['aiSub'] = {
          'active': true,
          'expiresAt': nowMs + day,
          'periodKey': '2026-12',
          'textLimit': 1000,
          'textUsed': 60,
        },
      );
      await openRadial(tester);
      expect(find.text('Kira this month: 940 of 1000 left'), findsOneWidget);
      expect(
        tester.getBottomLeft(find.byKey(const Key('radial-meter'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('radial-outflow'))).dy),
      );
    });

    for (final width in [320.0, 412.0]) {
      testWidgets('every item stays on screen at ${width.toInt()}px', (
        tester,
      ) async {
        await pumpApp(tester, width: width);
        await openRadial(tester);
        expect(tester.takeException(), isNull);
        for (final k in ['scan', 'outflow', 'income', 'kira']) {
          final r = tester.getRect(find.byKey(Key('radial-$k')));
          expect(r.left, greaterThanOrEqualTo(0), reason: k);
          expect(r.right, lessThanOrEqualTo(width), reason: k);
          expect(r.top, greaterThanOrEqualTo(0), reason: k);
        }
      });
    }

    testWidgets('reduced motion: it still opens and closes', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpApp(tester);
      await openRadial(tester);
      expect(find.text('Money out'), findsOneWidget);
      await tester.tap(find.byKey(const Key('radial-close')));
      await tester.pumpAndSettle();
      expect(find.text('Money out'), findsNothing);
    });
  });
}
