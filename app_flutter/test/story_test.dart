// Kira's story (lib/story): the facts are percentages and days only, the
// slides count up in step with their 3D scenes, tap goes on, hold freezes,
// reduced motion shows the end state, and Share sends the settled slide as a
// story-sized picture where the phone can't make a video (there is no encoder
// here; story_video_test.dart has one). Made-up entries only.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/sound/sounds.dart';
import 'package:duitful/story/story_facts.dart';
import 'package:duitful/story/story_page.dart';
import 'package:duitful/story/story_scene.dart';
import 'package:duitful/story/story_scenes.dart';
import 'package:duitful/theme/theme.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 11, 12);
const today = '2026-12-11';

Json sample() => {
  'guideSeen': true,
  'debts': [
    {'id': 'd1', 'name': 'Card', 'balance': 900, 'apr': 18, 'minPayment': 50},
  ],
  'income': [
    {'id': 'i1', 'name': 'Salary', 'amount': 3000, 'month': '2026-11'},
  ],
  'expenses': [
    {'id': 'b1', 'name': 'Rent', 'amount': 1000, 'month': '2026-11', 'day': 1},
  ],
  'dailyExpenses': [
    {
      'id': 'e1',
      'date': '2026-11-01',
      'amount': 300,
      'kind': 'expense',
      'category': 'Food',
    },
    {
      'id': 'e2',
      'date': '2026-11-03',
      'amount': 100,
      'kind': 'expense',
      'category': 'Transport',
    },
    {
      'id': 'e3',
      'date': '2026-11-04',
      'amount': 100,
      'kind': 'expense',
      'category': 'Food',
    },
    {
      'id': 'p1',
      'date': '2026-11-10',
      'amount': 100,
      'kind': 'debt',
      'debtId': 'd1',
    },
    {
      'id': 'e4',
      'date': '2026-12-02',
      'amount': 20,
      'kind': 'expense',
      'category': 'Food',
    },
  ],
};

void main() {
  group('the facts', () {
    test('a month: days, debt cleared, top category, kept, persona', () {
      final f = storyForMonth(sample(), '2026-11', today);
      expect(f.label, 'November 2026');
      expect(f.daysInRange, 30);
      expect(f.daysLogged, 4);
      // 900 owed now + 100 paid since 1 Nov = 1000 at the start; 100 paid.
      expect(f.debtPct, 10);
      expect(f.debtFree, isFalse);
      expect(f.topCategory, 'Food');
      expect(f.topPct, 80);
      // 3000 in, 500 spent, 1000 bills: half kept.
      expect(f.keptPct, 50);
      expect(f.persona.id, 'debt');
      // The days themselves: the 1st, 3rd, 4th and 10th.
      expect(f.dayMarks, hasLength(30));
      expect(
        [
          for (final (i, on) in f.dayMarks!.indexed)
            if (on) i + 1,
        ],
        [1, 3, 4, 10],
      );
      expect(f.slides, [
        StorySlideKind.intro,
        StorySlideKind.logged,
        StorySlideKind.debt,
        StorySlideKind.top,
        StorySlideKind.kept,
        StorySlideKind.persona,
        StorySlideKind.outro,
      ]);
    });

    test('no slide ever carries an amount', () {
      for (final f in [
        storyForMonth(sample(), '2026-11', today),
        storyForYear(sample(), 2026, today),
      ]) {
        for (final line in storyTexts(f)) {
          expect(line, isNot(contains('RM')), reason: line);
          for (final n in [
            '300',
            '900',
            '1000',
            '1,000',
            '3000',
            '3,000',
            '500',
          ]) {
            expect(line, isNot(contains(n)), reason: line);
          }
        }
      }
    });

    test('debt-free when every debt is at zero and something was paid', () {
      final st = sample();
      (st['debts'] as List).first['balance'] = 0;
      final f = storyForMonth(st, '2026-11', today);
      expect(f.debtFree, isTrue);
      expect(f.slides, contains(StorySlideKind.debtFree));
      expect(f.slides, isNot(contains(StorySlideKind.debt)));
      expect(f.persona.id, 'debt');
    });

    test(
      'a year stops at today; the year is on offer in December and January',
      () {
        final f = storyForYear(sample(), 2026, today);
        expect(f.year, isTrue);
        expect(f.end, today);
        expect(f.label, '2026');
        expect(storyYearOnOffer('2026-12-11'), 2026);
        expect(storyYearOnOffer('2027-01-05'), 2026);
        expect(storyYearOnOffer('2026-06-05'), isNull);
        expect(storyLastMonth('2027-01-05'), '2026-12');
        expect(storyLastMonth('2026-12-11'), '2026-11');
      },
    );

    test('an empty month has nothing to tell', () {
      final f = storyForMonth(sample(), '2026-05', today);
      expect(storyHasData(f), isFalse);
      expect(f.persona.id, 'fresh');
    });
  });

  group('the slides', () {
    Future<void> openFromReports(
      WidgetTester tester, {
      bool still = false,
    }) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      addTearDown(tester.view.reset);
      final st = DuitfulState.coerce(sample(), now: now);
      Widget app = DuitfulApp(vault: VaultController.unlocked(st), now: now);
      if (still) {
        app = MediaQuery(
          data: const MediaQueryData(
            disableAnimations: true,
            size: Size(360, 780),
          ),
          child: app,
        );
      }
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('menu-reports')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('story-card')), findsOneWidget);
      expect(find.byKey(const Key('story-open-year')), findsOneWidget);
      await tester.tap(find.byKey(const Key('story-open-month')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    String text(WidgetTester tester, String key) =>
        (tester.widget(find.byKey(Key(key))) as Text).data!;

    testWidgets('open, count up, tap on, close', (tester) async {
      await openFromReports(tester);
      expect(find.byKey(const Key('story-page')), findsOneWidget);
      expect(text(tester, 'story-figure'), 'November 2026');
      expect(find.byKey(const Key('story-tag')), findsOneWidget);

      // Tap the right side: the days slide turns in, counting up to 4.
      await tester.tapAt(const Offset(300, 400));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('story-slide-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('story-slide-1')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 4000));
      await tester.pump();
      expect(find.byKey(const ValueKey('story-slide-0')), findsNothing);
      expect(text(tester, 'story-kicker'), 'You checked in on');
      expect(text(tester, 'story-figure'), '4');

      // The next slide comes by itself.
      await tester.pump(kStorySlideTime);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 4000));
      await tester.pump();
      expect(text(tester, 'story-figure'), '10%');

      // The left side goes back.
      await tester.tapAt(const Offset(30, 400));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 4000));
      await tester.pump();
      expect(text(tester, 'story-figure'), '4');

      await tester.tap(find.byKey(const Key('story-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const Key('story-page')), findsNothing);
    });

    testWidgets('reduced motion shows each end state at once', (tester) async {
      await openFromReports(tester, still: true);
      await tester.tapAt(const Offset(300, 400));
      await tester.pump();
      expect(text(tester, 'story-figure'), '4');
      // No auto-advance.
      await tester.pump(kStorySlideTime * 2);
      expect(text(tester, 'story-figure'), '4');
      await tester.tap(find.byKey(const Key('story-close')));
      await tester.pumpAndSettle();
    });

    testWidgets('Share sends a story-sized picture', (tester) async {
      final dir = Directory.systemTemp.createTempSync('story');
      addTearDown(() => dir.deleteSync(recursive: true));
      storyTempDir = () async => dir;
      String? sent, said;
      var size = 0;
      storySharer = (path, text) async {
        // The file is there while the share is open, and cleared after.
        size = File(path).lengthSync();
        sent = path;
        said = text;
      };
      await openFromReports(tester);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('story-share')));
        for (var i = 0; i < 200 && sent == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      expect(sent, endsWith('.png'));
      expect(size, greaterThan(1000));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(File(sent!).existsSync(), isFalse);
      expect(said, 'My November 2026 with Kira on Duitful');
      expect(said, isNot(contains('RM')));
      await tester.tap(find.byKey(const Key('story-close')));
      await tester.pump(const Duration(milliseconds: 600));
    });
  });

  group('the scenes', () {
    StorySlide one(StorySlideKind k, {int count = 38}) => StorySlide(
      kind: k,
      kicker: 'This year you cleared',
      count: count,
      suffix: '%',
      line: 'of your debt. Keep chipping away.',
      mood: 'proud',
      persona: 'food',
    );

    Future<void> play(
      WidgetTester tester,
      List<StorySlide> slides, {
      Size size = const Size(390, 844),
      double text = 1,
      bool still = false,
      DuitfulColors colors = DuitfulColors.light,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDuitfulTheme(
            colors.bg.computeLuminance() > 0.5
                ? Brightness.light
                : Brightness.dark,
            colors: colors,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(text),
              disableAnimations: still,
            ),
            child: child!,
          ),
          home: StoryPage(slides: slides, shareText: 'x'),
        ),
      );
      await tester.pump();
    }

    String figure(WidgetTester tester) =>
        (tester.widget(find.byKey(const Key('story-figure'))) as Text).data!;

    test('every figure starts at nothing much and is whole by the pose', () {
      for (final k in StorySlideKind.values) {
        for (final n in [1, 2, 3, 7, 38, 99, 100, 366]) {
          final d = SceneData(kind: k, count: n);
          var last = -1.0;
          for (var t = 0.0; t <= kStoryPose; t += 0.05) {
            final p = sceneProgress(d, t);
            expect(p, greaterThanOrEqualTo(last), reason: '$k $n at $t');
            last = p;
          }
          expect(sceneProgress(d, kStoryPose), 1, reason: '$k $n');
        }
        expect(sceneLanding(k), lessThan(kStoryPose));
      }
      expect(kStoryPose, lessThan(kStorySlideTime.inMilliseconds / 1000));
    });

    testWidgets('every scene draws at any moment, small, large and dark', (
      tester,
    ) async {
      for (final (size, text, colors) in [
        (const Size(320, 568), 1.3, DuitfulColors.light),
        (const Size(1180, 820), 1.0, DuitfulColors.dark),
      ]) {
        for (final k in StorySlideKind.values) {
          for (final n in [1, 100]) {
            await play(
              tester,
              [one(k, count: n)],
              size: size,
              text: text,
              colors: colors,
            );
            for (var i = 0; i < 12; i++) {
              await tester.pump(const Duration(milliseconds: 370));
              expect(tester.takeException(), isNull, reason: '$k $n $size');
            }
            expect(figure(tester), '$n%');
            await tester.pumpWidget(const SizedBox());
          }
        }
      }
    });

    testWidgets('hold freezes the slide and its figure; let go plays on', (
      tester,
    ) async {
      await play(tester, [one(StorySlideKind.debt), one(StorySlideKind.outro)]);
      await tester.pump(const Duration(milliseconds: 1000));
      final g = await tester.startGesture(const Offset(300, 400));
      await tester.pump(const Duration(milliseconds: 600));
      final held = figure(tester);
      await tester.pump(kStorySlideTime * 2);
      expect(figure(tester), held);
      expect(find.byKey(const ValueKey('story-slide-0')), findsOneWidget);
      await g.up();
      await tester.pump(const Duration(milliseconds: 2500));
      expect(figure(tester), '38%');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('time away from the app is not story time', (tester) async {
      await play(tester, [one(StorySlideKind.debt), one(StorySlideKind.outro)]);
      await tester.pump(const Duration(milliseconds: 1000));
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      // Back after a good while (a share to another app, a call): the
      // first frame carries all that time. The slide is still the one left.
      await tester.pump(kStorySlideTime * 3);
      expect(find.byKey(const ValueKey('story-slide-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('story-slide-1')), findsNothing);
      // And it plays on from where it was.
      await tester.pump(kStorySlideTime);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('story-slide-1')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('quick taps never leave a slide half turned', (tester) async {
      await play(tester, [
        for (final k in [
          StorySlideKind.intro,
          StorySlideKind.debt,
          StorySlideKind.kept,
          StorySlideKind.outro,
        ])
          one(k),
      ]);
      for (var i = 0; i < 6; i++) {
        await tester.tapAt(const Offset(300, 300));
        await tester.pump(const Duration(milliseconds: 90));
      }
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.byKey(const ValueKey('story-slide-3')), findsOneWidget);
      expect(find.byKey(const ValueKey('story-slide-2')), findsNothing);
      // The last slide stays.
      await tester.pump(kStorySlideTime * 3);
      expect(find.byKey(const ValueKey('story-slide-3')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Share mid-turn sends the settled slide, 1080 wide', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('story');
      addTearDown(() => dir.deleteSync(recursive: true));
      storyTempDir = () async => dir;
      String? sent, shown;
      late final List<int> bytes;
      storySharer = (path, _) async {
        shown = figure(tester);
        bytes = File(path).readAsBytesSync();
        sent = path;
      };
      await play(tester, [one(StorySlideKind.kept), one(StorySlideKind.debt)]);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tapAt(const Offset(300, 300));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('story-share')));
        for (var i = 0; i < 200 && sent == null; i++) {
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(sent, endsWith('duitful-story-2.png'));
        final image = await decodeImageFromList(Uint8List.fromList(bytes));
        expect(image.width, 1080);
        // Square on: its corner is the slide's own colour, not the dark
        // behind a turning cube.
        final px = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final want = storyColor(DuitfulColors.light, 1).toARGB32();
        for (final (at, shift) in [(0, 16), (1, 8), (2, 0)]) {
          expect(px.getUint8(at), closeTo((want >> shift) & 0xff, 12));
        }
        image.dispose();
      });
      expect(shown, '38%');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('reduced motion: the pose at once, and nothing ticking', (
      tester,
    ) async {
      await play(tester, [
        one(StorySlideKind.debt),
        one(StorySlideKind.outro),
      ], still: true);
      expect(figure(tester), '38%');
      expect(tester.hasRunningAnimations, isFalse);
      await tester.tapAt(const Offset(300, 300));
      await tester.pump();
      expect(find.byKey(const ValueKey('story-slide-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('story-slide-0')), findsNothing);
      // Settles: only the close button's own colour change was left.
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group("Kira's sound", () {
    final log = <String>[];
    setUp(() {
      log.clear();
      soundOn = true;
      setSoundOn = setSoundOnHere;
      Sounds.tunePlayer = (_, _) async => log.add('play');
      Sounds.tuneStopper = () async => log.add('stop');
    });
    tearDown(() {
      soundOn = true;
      Sounds.tunePlayer = Sounds.nativeTunePlayer;
      Sounds.tuneStopper = Sounds.nativeTuneStopper;
    });

    StorySlide one(StorySlideKind k) =>
        StorySlide(kind: k, kicker: 'k', big: 'b', line: 'l', mood: 'happy');

    Future<void> play(
      WidgetTester tester,
      List<StorySlideKind> kinds, {
      bool still = false,
    }) async {
      await tester.runAsync(Sounds.warmSurface);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDuitfulTheme(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          home: StoryPage(slides: [for (final k in kinds) one(k)], shareText: ''),
        ),
      );
      await tester.pump();
    }

    /// In small steps, as frames come on a phone.
    Future<void> run(WidgetTester tester, int ms) async {
      for (var t = 0; t < ms; t += 20) {
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    testWidgets('opens the story once, its hit on the landing', (tester) async {
      await play(tester, [StorySlideKind.intro, StorySlideKind.logged]);
      final start =
          sceneLanding(StorySlideKind.intro) * 1000 -
          Sounds.surfaceHit.inMilliseconds;
      expect(start, greaterThan(0));
      await run(tester, start.floor() - 40);
      expect(log, isEmpty);
      await run(tester, 100);
      expect(log, ['play']);
      // On to the next slide: it goes, and nothing plays there.
      await tester.tapAt(const Offset(300, 300));
      await run(tester, 5000);
      expect(log, ['play', 'stop']);
      await tester.pumpWidget(const SizedBox());
      expect(log, ['play', 'stop']);
    });

    testWidgets('every slide that opens a story has room before its landing', (
      tester,
    ) async {
      for (final k in [
        StorySlideKind.intro,
        StorySlideKind.pet,
        StorySlideKind.milestone,
      ]) {
        expect(
          sceneLanding(k),
          greaterThan(Sounds.surfaceHit.inMilliseconds / 1000),
          reason: '$k',
        );
      }
    });

    testWidgets('comes back when every debt is gone', (tester) async {
      await play(tester, [StorySlideKind.intro, StorySlideKind.debtFree]);
      await tester.tapAt(const Offset(300, 300));
      await run(tester, 1500);
      expect(log, ['play']);
      await tester.pumpWidget(const SizedBox());
      expect(log, ['play', 'stop']);
    });

    testWidgets('the speaker mutes, and turning it on plays', (tester) async {
      await play(tester, [StorySlideKind.intro, StorySlideKind.outro]);
      await run(tester, 600);
      expect(log, ['play']);
      final slide = find.byKey(const ValueKey('story-slide-0'));
      await tester.tap(find.byKey(const Key('story-sound')));
      await tester.pump();
      expect(soundOn, isFalse);
      expect(log.last, 'stop');
      expect(find.bySemanticsLabel('Turn sounds on'), findsOneWidget);
      // The tap was the button's, not the slide's.
      expect(slide, findsOneWidget);
      log.clear();
      await tester.tap(find.byKey(const Key('story-sound')));
      await tester.pump();
      expect(soundOn, isTrue);
      expect(log, ['play']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('sounds off, or reduced motion: nothing plays', (tester) async {
      soundOn = false;
      await play(tester, [StorySlideKind.intro]);
      await run(tester, 1500);
      expect(log, isEmpty);
      await tester.pumpWidget(const SizedBox());
      soundOn = true;
      await play(tester, [StorySlideKind.intro], still: true);
      await run(tester, 1500);
      expect(log, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('holding the slide or leaving the app ends it', (tester) async {
      await play(tester, [StorySlideKind.intro, StorySlideKind.outro]);
      await run(tester, 400);
      expect(log, ['play']);
      final g = await tester.startGesture(const Offset(300, 400));
      await tester.pump(const Duration(milliseconds: 600));
      expect(log, ['play', 'stop']);
      await g.up();
      await tester.pumpWidget(const SizedBox());
      log.clear();
      await play(tester, [StorySlideKind.intro, StorySlideKind.outro]);
      await run(tester, 400);
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(log, ['play', 'stop']);
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
