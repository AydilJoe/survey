// Sharing a slide of Kira's story as a short video (lib/story/story_video.dart):
// the frames and the sound the phone's encoder is given, what the person sees
// while it is made, and the picture that goes instead when there is no video.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:duitful/sound/sounds.dart';
import 'package:duitful/story/story_facts.dart';
import 'package:duitful/story/story_page.dart';
import 'package:duitful/story/story_sounds.dart';
import 'package:duitful/story/story_video.dart';
import 'package:duitful/theme/theme.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Maker implements VideoMaker {
  _Maker({this.failAt, this.hangAt});
  final int? failAt, hangAt;
  final log = <String>[];
  int width = 0, height = 0, frames = 0;
  Uint8List? sound;

  /// The corner of each frame, to tell them apart.
  final sums = <int>[];

  @override
  Future<void> begin(String path, int w, int h, Uint8List? pcm) async {
    log.add('begin ${path.split('/').last}');
    width = w;
    height = h;
    sound = pcm;
  }

  @override
  Future<void> frame(Uint8List rgba, int stride, int offset) async {
    if (frames == failAt) throw StateError('the encoder stopped');
    if (frames == hangAt) return Completer<void>().future;
    // The last row still fits.
    expect(
      offset + (height - 1) * stride + width * 4,
      lessThanOrEqualTo(rgba.length),
    );
    var sum = 0;
    for (var k = 0; k < rgba.length; k += 4003) {
      sum += rgba[k];
    }
    sums.add(sum);
    frames++;
  }

  @override
  Future<void> finish() async => log.add('finish');
  @override
  Future<void> cancel() async => log.add('cancel');
}

void main() {
  const kept = StorySlide(
    kind: StorySlideKind.kept,
    kicker: 'You kept',
    count: 38,
    suffix: '%',
    line: 'of what came in',
    mood: 'proud',
  );
  late Directory dir;
  late List<String> sent;
  late List<int> sizes;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('story');
    sent = [];
    sizes = [];
    storyTempDir = () async => dir;
    storySharer = (path, _) async {
      // The made-up encoder here writes no file; the picture is real.
      final f = File(path);
      sizes.add(f.existsSync() ? f.lengthSync() : 0);
      sent.add(path);
    };
    StorySounds.mixer = (job) async => mixCues(job);
    Sounds.scenePlayer = (_) async {};
    Sounds.sceneStopper = () async {};
    Sounds.tunePlayer = (_, _) async {};
    Sounds.tuneStopper = () async {};
    soundOn = true;
  });
  tearDown(() {
    storyVideoMaker = const PhoneVideoMaker();
    storyVideoPatience = const Duration(seconds: 40);
    storyVideoStall = const Duration(seconds: 15);
    Sounds.scenePlayer = Sounds.nativeScenePlayer;
    Sounds.sceneStopper = Sounds.nativeSceneStopper;
    Sounds.tunePlayer = Sounds.nativeTunePlayer;
    Sounds.tuneStopper = Sounds.nativeTuneStopper;
    soundOn = true;
    dir.deleteSync(recursive: true);
  });

  Future<void> open(WidgetTester tester, {bool still = false}) async {
    // Small, so two hundred frames draw quickly.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    storyVideoPatience = const Duration(hours: 1);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDuitfulTheme(Brightness.light, colors: DuitfulColors.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: const StoryPage(slides: [kept, kept], shareText: 'x'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Taps Share and lets it work until [done].
  Future<void> share(
    WidgetTester tester,
    bool Function() done, {
    void Function()? each,
  }) => tester.runAsync(() async {
    await tester.tap(find.byKey(const Key('story-share')));
    for (var i = 0; i < 6000 && !done(); i++) {
      await tester.pump();
      each?.call();
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  });

  final whole =
      kVideoHold + (kStorySlideTime.inMilliseconds * kVideoFps / 1000).round();

  testWidgets('Share sends the whole slide as a video, with its sounds', (
    tester,
  ) async {
    final maker = _Maker();
    storyVideoMaker = maker;
    await open(tester);
    final said = <String>{};
    await share(
      tester,
      () => sent.isNotEmpty,
      each: () => said.addAll([
        for (final e in find.textContaining('Video ').evaluate())
          (e.widget as Text).data!,
      ]),
    );
    expect(sent.single, endsWith('duitful-story-1.mp4'));
    expect(maker.log, ['begin duitful-story-1.mp4', 'finish']);
    expect(maker.frames, whole);
    expect((maker.width, maker.height), (720, 1552));
    // It opens on the finished slide, and then the scene moves.
    expect(maker.sums.take(kVideoHold).toSet(), hasLength(1));
    expect(maker.sums.skip(kVideoHold).toSet().length, greaterThan(60));
    // As long as the picture, and not silent.
    final pcm = Int16List.sublistView(maker.sound!);
    expect(pcm.length / 2 / kSceneRate, closeTo(whole / kVideoFps, 0.01));
    expect(pcm.any((v) => v.abs() > 3000), isTrue);
    // The person sees how far it is, and then Share again.
    expect(said.length, greaterThan(10));
    await tester.pump();
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('38%'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the speaker off: a video with no sound', (tester) async {
    final maker = _Maker(failAt: 3);
    storyVideoMaker = maker;
    soundOn = false;
    await open(tester);
    await share(tester, () => sent.isNotEmpty);
    expect(maker.log.first, startsWith('begin'));
    expect(maker.sound, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an encoder that stops: the picture goes instead', (
    tester,
  ) async {
    final maker = _Maker(failAt: 20);
    storyVideoMaker = maker;
    await open(tester);
    await share(tester, () => sent.isNotEmpty);
    expect(maker.log.last, 'cancel');
    expect(sent.single, endsWith('duitful-story-1.png'));
    expect(sizes.single, greaterThan(1000));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an encoder that never answers: the picture, not a wait', (
    tester,
  ) async {
    final maker = _Maker(hangAt: 6);
    storyVideoMaker = maker;
    await open(tester);
    storyVideoStall = const Duration(milliseconds: 300);
    await share(tester, () => sent.isNotEmpty);
    expect(maker.log.last, 'cancel');
    expect(sent.single, endsWith('.png'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the phone turned halfway: the picture goes instead', (
    tester,
  ) async {
    final maker = _Maker();
    storyVideoMaker = maker;
    await open(tester);
    await share(
      tester,
      () => sent.isNotEmpty,
      each: () {
        if (maker.frames == 12) {
          tester.view.physicalSize = const Size(844, 390);
        }
      },
    );
    expect(maker.log.last, 'cancel');
    expect(sent.single, endsWith('.png'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a phone too slow for a video sends the picture', (tester) async {
    final maker = _Maker();
    storyVideoMaker = maker;
    await open(tester);
    storyVideoPatience = Duration.zero;
    await share(tester, () => sent.isNotEmpty);
    expect(maker.log.last, 'cancel');
    expect(maker.frames, lessThan(whole ~/ 2));
    expect(sent.single, endsWith('.png'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('closed halfway: nothing is sent', (tester) async {
    final maker = _Maker();
    storyVideoMaker = maker;
    await open(tester);
    await share(tester, () => maker.frames > 10);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && !maker.log.contains('cancel'); i++) {
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    expect(maker.log.last, 'cancel');
    expect(sent, isEmpty);
  });

  testWidgets('taps wait while a video is made', (tester) async {
    final maker = _Maker();
    storyVideoMaker = maker;
    await open(tester);
    await share(tester, () => maker.frames > 10);
    await tester.tapAt(const Offset(300, 300));
    await tester.pump();
    expect(find.byKey(const ValueKey('story-slide-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('story-slide-1')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && !maker.log.contains('cancel'); i++) {
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
  });

  testWidgets('reduced motion: the picture, and no video is tried', (
    tester,
  ) async {
    final maker = _Maker();
    storyVideoMaker = maker;
    await open(tester, still: true);
    await share(tester, () => sent.isNotEmpty);
    expect(maker.log, isEmpty);
    expect(sent.single, endsWith('.png'));
    await tester.pumpWidget(const SizedBox());
  });

  test('the size: 720 on the short side, never past 1920 on the long', () {
    for (final (size, w, h) in [
      (const Size(390, 844), 720, 1558),
      (const Size(1180, 820), 1036, 720),
      (const Size(300, 1200), 480, 1920),
    ]) {
      final r = videoRatio(size);
      expect((size.width * r).round(), w);
      expect((size.height * r).round(), h);
    }
  });

  group('the sound of a video', () {
    test("a scene's sounds start with the scene, after the held slide", () {
      final one = Int16List(4)..fillRange(0, 4, 8000);
      final pcm = Int16List.sublistView(
        videoSound(
          seconds: 1,
          surface: one,
          surfaceAt: videoAt(0.25),
          surfaceVolume: 0.5,
        )!,
      );
      final at = (videoAt(0.25) * kSceneRate).round() * 2;
      expect(pcm.length, kSceneRate * 2);
      expect(pcm.sublist(0, at).every((v) => v == 0), isTrue);
      expect(pcm.sublist(at, at + 8), everyElement(closeTo(4000, 2)));
      expect(pcm[at + 8], 0);
    });

    test('nothing to hear is no sound at all', () {
      expect(videoSound(seconds: 1), isNull);
    });

    testWidgets("Kira's own is the same length as the one the app plays", (
      tester,
    ) async {
      final pcm = await tester.runAsync(StorySounds.surface);
      expect(
        pcm!.length / kSceneRate,
        closeTo(Sounds.surfaceLength.inMilliseconds / 1000, 0.05),
      );
      // Its hit is the loudest moment, where the app counts on it.
      var loud = 0;
      for (var k = 0; k < pcm.length; k++) {
        if (pcm[k].abs() > pcm[loud].abs()) loud = k;
      }
      expect(loud / kSceneRate, closeTo(1.2, 0.25));
    });
  });
}
