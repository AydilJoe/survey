// The sounds of the story's 3D scenes (lib/story/story_sounds.dart): each is
// timed to what moves, they are mixed into one track, and that track stops
// and picks up with the slide.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:duitful/sound/sounds.dart';
import 'package:duitful/story/story_facts.dart';
import 'package:duitful/story/story_page.dart';
import 'package:duitful/story/story_scene.dart';
import 'package:duitful/story/story_scenes.dart';
import 'package:duitful/story/story_sounds.dart';
import 'package:duitful/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

List<SceneCue> cues(StorySlideKind k, int n, {int? total}) =>
    sceneCues(SceneData(kind: k, count: n, total: total));

/// Coins landing, without their little bounces.
List<SceneCue> coins(int kept) => [
  for (final c in cues(StorySlideKind.kept, kept))
    if (c.sound.startsWith('coin') && c.pitch != 1.15) c,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every sound is there: short, 16-bit, one channel, 44.1 kHz', () {
    for (final name in kSceneSounds) {
      final b = File('assets/sound/story/$name.wav').readAsBytesSync();
      final d = ByteData.sublistView(b);
      expect(String.fromCharCodes(b.sublist(36, 40)), 'data', reason: name);
      expect(d.getUint16(22, Endian.little), 1, reason: name);
      expect(d.getUint32(24, Endian.little), 44100, reason: name);
      expect(d.getUint16(34, Endian.little), 16, reason: name);
      expect(b.length, lessThan(200000), reason: name);
    }
  });

  test('every scene but the book and the burst has sounds, in its time', () {
    for (final k in StorySlideKind.values) {
      for (final (n, total) in [(0, 30), (1, 30), (20, 30), (100, 366)]) {
        final all = cues(k, n, total: total);
        final only = k == StorySlideKind.intro || k == StorySlideKind.debtFree;
        expect(all.isEmpty, only, reason: '$k $n');
        for (final c in all) {
          expect(c.at, inInclusiveRange(0, 5.5), reason: '$k $n ${c.sound}');
          expect(kSceneSounds, contains(c.sound));
          expect(c.gain, inInclusiveRange(0, 1));
          expect(c.pitch, inInclusiveRange(0.5, 6));
        }
      }
    }
  });

  test('a clink for every coin, each a little different', () {
    expect(coins(50), hasLength(24));
    expect(coins(100), hasLength(48));
    final all = coins(100);
    for (var k = 1; k < all.length; k++) {
      expect(all[k].at, greaterThan(all[k - 1].at));
      expect(all[k].sound, isNot(all[k - 1].sound));
      expect(all[k].pitch, isNot(all[k - 1].pitch));
    }
    // The last coin lands as the figure is whole.
    expect(all.last.at, closeTo(sceneLanding(StorySlideKind.kept), 1e-9));
  });

  test('a note for every step of the stair, climbing', () {
    final notes = [
      for (final c in cues(StorySlideKind.streak, 8))
        if (c.sound == 'tok') c,
    ];
    expect(notes, hasLength(7));
    for (var k = 1; k < notes.length; k++) {
      expect(notes[k].at, greaterThan(notes[k - 1].at));
      expect(notes[k].pitch, greaterThan(notes[k - 1].pitch));
    }
    expect(notes.last.at, lessThan(sceneLanding(StorySlideKind.streak)));
  });

  test('knocks fall on the knocks you see and feel', () {
    final knocks = [
      for (final c in cues(StorySlideKind.debt, 38))
        if (c.sound == 'knock') c.at,
    ];
    expect(knocks, [
      ...sceneBeats(StorySlideKind.debt),
      sceneLanding(StorySlideKind.debt),
    ]);
  });

  test('one track: loud enough, never clipped, and it can start midway', () async {
    StorySounds.mixer = (job) async => mixCues(job);
    for (final (k, n) in [
      (StorySlideKind.kept, 100),
      (StorySlideKind.debt, 100),
      (StorySlideKind.logged, 366),
      (StorySlideKind.milestone, 0),
    ]) {
      final all = cues(k, n);
      final track = (await StorySounds.track(all))!;
      expect(track.seconds, inInclusiveRange(2, 6.4), reason: '$k');
      final wav = track.from(0)!, d = ByteData.sublistView(wav);
      expect(d.getUint32(4, Endian.little), wav.length - 8);
      expect(d.getUint16(22, Endian.little), 2);
      var peak = 0;
      for (var o = 44; o < wav.length; o += 2) {
        peak = math.max(peak, d.getInt16(o, Endian.little).abs());
      }
      expect(peak, inInclusiveRange(6000, 32000), reason: '$k');
      final rest = track.from(1.5)!;
      expect((wav.length - rest.length) / 4, closeTo(1.5 * 44100, 1));
      expect(ByteData.sublistView(rest).getInt16(44, Endian.little), 0);
      expect(track.from(track.last + 0.01), isNull);
    }
    expect(await StorySounds.track(const []), isNull);
  });

  group('on the page', () {
    final log = <String>[];
    final sent = <Uint8List>[];
    setUp(() {
      log.clear();
      sent.clear();
      soundOn = true;
      setSoundOn = setSoundOnHere;
      StorySounds.mixer = (job) async => mixCues(job);
      Sounds.tunePlayer = (_, _) async => log.add('kira');
      Sounds.tuneStopper = () async => log.add('kira off');
      Sounds.scenePlayer = (wav) async {
        log.add('scene');
        sent.add(wav);
      };
      Sounds.sceneStopper = () async => log.add('scene off');
    });
    tearDown(() {
      soundOn = true;
      Sounds.tunePlayer = Sounds.nativeTunePlayer;
      Sounds.tuneStopper = Sounds.nativeTuneStopper;
      Sounds.scenePlayer = Sounds.nativeScenePlayer;
      Sounds.sceneStopper = Sounds.nativeSceneStopper;
    });

    /// Opens the book, then goes to a jar half full.
    Future<void> jar(WidgetTester tester, {bool still = false}) async {
      await tester.runAsync(() async {
        await Sounds.warmSurface();
        await StorySounds.warm();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.reset);
      StorySlide one(StorySlideKind k) => StorySlide(
        kind: k,
        kicker: 'k',
        big: 'b',
        scene: 50,
        line: 'l',
        mood: 'happy',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDuitfulTheme(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!,
          ),
          home: StoryPage(
            slides: [
              one(StorySlideKind.intro),
              one(StorySlideKind.kept),
              one(StorySlideKind.outro),
            ],
            shareText: '',
          ),
        ),
      );
      await tester.pump();
      await tester.tapAt(const Offset(300, 300));
      await tester.pump();
      log.clear();
    }

    Future<void> run(WidgetTester tester, int ms) async {
      for (var t = 0; t < ms; t += 20) {
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    testWidgets('plays once as the slide comes round, and leaves with it', (
      tester,
    ) async {
      await jar(tester);
      await run(tester, 200);
      expect(log, isEmpty);
      await run(tester, 3000);
      expect(log, ['scene']);
      await tester.tapAt(const Offset(300, 300));
      await run(tester, 1000);
      expect(log, ['scene', 'scene off', 'scene']);
      await tester.pumpWidget(const SizedBox());
      expect(log, ['scene', 'scene off', 'scene', 'scene off']);
    });

    testWidgets('hold stops it; letting go picks up where it was', (
      tester,
    ) async {
      await jar(tester);
      await run(tester, 1600);
      expect(log, ['scene']);
      final g = await tester.startGesture(const Offset(300, 400));
      await run(tester, 900);
      expect(log, ['scene', 'scene off']);
      await g.up();
      await run(tester, 60);
      expect(log, ['scene', 'scene off', 'scene']);
      expect(sent.last.length, lessThan(sent.first.length));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the speaker mutes it and brings the rest of it back', (
      tester,
    ) async {
      await jar(tester);
      await run(tester, 1200);
      await tester.tap(find.byKey(const Key('story-sound')));
      await run(tester, 300);
      expect(soundOn, isFalse);
      expect(log, ['scene', 'scene off', 'kira off']);
      log.clear();
      await tester.tap(find.byKey(const Key('story-sound')));
      await run(tester, 100);
      expect(log, ['scene']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('quiet with sounds off, reduced motion, or the app away', (
      tester,
    ) async {
      soundOn = false;
      await jar(tester);
      await run(tester, 2000);
      expect(log, isEmpty);
      await tester.pumpWidget(const SizedBox());
      soundOn = true;
      await jar(tester, still: true);
      await run(tester, 2000);
      expect(log, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await jar(tester);
      await run(tester, 1200);
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(log, ['scene', 'scene off']);
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
