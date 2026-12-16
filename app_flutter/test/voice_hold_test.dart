// Hold to talk (app/kira-bubble.js, app/voice.js "Slide to Save"): the
// bubble charges with bubbling blips, pops at 480 ms and opens the stage
// with the finger still down; letting go on Save saves, on Cancel closes,
// anywhere else leaves the rows to check.
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/sound/sounds.dart';
import 'package:duitful/sound/tones.dart';
import 'package:duitful/voice/speech_kit.dart';
import 'package:duitful/voice/voice_hold.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'voice_sheet_test.dart' show FakeSpeech;

final now = DateTime(2026, 12, 10, 9);

List<Json> daily(DuitfulState st) =>
    (st.raw['dailyExpenses'] as List).cast<Json>();

final played = <String>[];

Future<(DuitfulState, VaultController)> pumpApp(
  WidgetTester tester, {
  bool fresh = false,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 780 * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(now);
  final v = VaultController.unlocked(st);
  if (fresh) {
    v.holdTalkDone = false;
    v.slideHintShown = false;
    v.voiceNudgeShown = false;
  }
  await tester.pumpWidget(DuitfulApp(vault: v, now: now));
  await tester.pumpAndSettle();
  return (st, v);
}

/// Press the bubble and keep the finger down until it pops.
Future<TestGesture> holdBubble(WidgetTester tester) async {
  final g = await tester.startGesture(
    tester.getCenter(find.byKey(const Key('kira-bubble'))),
  );
  await tester.pump(const Duration(milliseconds: 300));
  expect(find.byKey(const Key('voice-hold')), findsNothing);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
  // The stage fades in and Cancel / Save spring out of the mic.
  await tester.pump(const Duration(milliseconds: 500));
  return g;
}

void main() {
  setUp(() {
    played.clear();
    soundOn = true;
    Sounds.player = (name, _) async => played.add(name);
  });
  tearDown(() => speechKit = ChannelSpeechKit());

  group('sounds', () {
    test('each tone is a short 16-bit mono WAV', () {
      for (final wav in [
        bloopWav(),
        blipWav(3, Random0()),
        popWav(Random0()),
      ]) {
        final b = ByteData.sublistView(wav);
        expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
        expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
        expect(b.getUint16(22, Endian.little), 1);
        expect(b.getUint32(24, Endian.little), kToneRate);
        expect(b.getUint16(34, Endian.little), 16);
        final seconds = (wav.length - 44) / 2 / kToneRate;
        expect(seconds, inInclusiveRange(0.05, 0.2));
      }
    });

    test('Settings off: nothing plays', () {
      soundOn = false;
      Sounds.bloop();
      Sounds.blip(0);
      Sounds.pop();
      expect(played, isEmpty);
    });
  });

  group('slide to save', () {
    test('Cancel up-left, Save up-right, kept on screen', () {
      final bubble = Rect.fromCircle(
        center: const Offset(180, 700),
        radius: 36,
      );
      final pts = voiceHoldLayout(bubble, const Size(360, 780));
      expect(pts.cancel.dx, lessThan(180));
      expect(pts.save.dx, greaterThan(180));
      expect(pts.cancel.dy, lessThan(700));
      expect(pts.save.dy, pts.cancel.dy);
      expect((pts.save - bubble.center).distance, closeTo(102, 2));
      // Near an edge the targets stay 40px inside.
      final edge = voiceHoldLayout(
        Rect.fromCircle(center: const Offset(20, 60), radius: 36),
        const Size(360, 780),
      );
      expect(edge.cancel.dx, 40);
      expect(edge.cancel.dy, 40);
      final side = voiceHoldLayout(bubble, const Size(800, 780), side: true);
      expect(side.cancel.dx, side.save.dx);
      expect(side.cancel.dy, lessThan(side.save.dy));
    });

    test('a target counts within 44px; Save only when armed', () {
      const pts = (cancel: Offset(100, 600), save: Offset(260, 600));
      expect(voiceHoldHit(const Offset(110, 610), pts, armed: true), 'cancel');
      expect(voiceHoldHit(const Offset(260, 640), pts, armed: true), 'save');
      expect(voiceHoldHit(const Offset(260, 650), pts, armed: true), '');
      expect(voiceHoldHit(const Offset(260, 600), pts, armed: false), '');
    });

    test('armed: an amount and no split row', () {
      expect(voiceHoldArmed([]), isFalse);
      expect(
        voiceHoldArmed([
          {'amount': 0},
        ]),
        isFalse,
      );
      expect(
        voiceHoldArmed([
          {'amount': 12},
        ]),
        isTrue,
      );
      expect(
        voiceHoldArmed([
          {'amount': 12},
          {
            'amount': 20,
            'split': {
              'people': [
                {'name': 'Ali', 'amount': 10},
              ],
            },
          },
        ]),
        isFalse,
      );
    });
  });

  testWidgets('a hold bubbles, pops and opens the stage listening', (
    tester,
  ) async {
    final ear = FakeSpeech(['12 ringgit nasi lemak']);
    speechKit = ear;
    await pumpApp(tester);
    final g = await holdBubble(tester);
    expect(played.first, 'bloop');
    expect(played.where((n) => n == 'blip').length, greaterThanOrEqualTo(3));
    expect(played, contains('pop'));
    expect(ear.listens, 1);
    // While the finger is down a pause never ends the listen.
    expect(ear.lastContinuous, isTrue);
    expect(find.byKey(const Key('voice-hold-mic')), findsOneWidget);
    expect(find.byKey(const Key('voice-hold-cancel')), findsOneWidget);
    expect(find.byKey(const Key('voice-hold-save')), findsOneWidget);
    expect(find.byKey(const Key('voice-waves')), findsOneWidget);
    // While held the box and buttons step aside for the targets.
    expect(find.byKey(const Key('voice-input')), findsNothing);
    await g.up();
    await tester.pump(const Duration(milliseconds: 700));
  });

  testWidgets('let go on Save: saved at once, with Undo', (tester) async {
    speechKit = FakeSpeech(['12 ringgit nasi lemak']);
    final (st, _) = await pumpApp(tester);
    final before = daily(st).length;
    final g = await holdBubble(tester);
    await g.moveTo(tester.getCenter(find.byKey(const Key('voice-hold-save'))));
    await tester.pump();
    await g.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(daily(st).length, before + 1);
    expect(daily(st).last['amount'], 12);
    expect(find.byKey(const Key('voice-input')), findsNothing);
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('let go on Cancel: closed, nothing saved', (tester) async {
    speechKit = FakeSpeech(['12 ringgit nasi lemak']);
    final (st, _) = await pumpApp(tester);
    final before = daily(st).length;
    final g = await holdBubble(tester);
    await g.moveTo(
      tester.getCenter(find.byKey(const Key('voice-hold-cancel'))),
    );
    await tester.pump();
    await g.up();
    await tester.pump(const Duration(milliseconds: 700));
    expect(daily(st).length, before);
    expect(find.byKey(const Key('voice-input')), findsNothing);
  });

  testWidgets('let go anywhere else: the rows to check, Cancel and Save', (
    tester,
  ) async {
    speechKit = FakeSpeech(['12 ringgit nasi lemak']);
    final (st, _) = await pumpApp(tester);
    final before = daily(st).length;
    final g = await holdBubble(tester);
    await g.up();
    await tester.pump(const Duration(milliseconds: 700));
    expect(daily(st).length, before);
    expect(find.byKey(const Key('voice-hold')), findsNothing);
    expect(find.byKey(const Key('voice-item-0')), findsOneWidget);
    expect(find.byKey(const Key('voice-cancel')), findsOneWidget);
    await tester.tap(find.byKey(const Key('voice-save')));
    await tester.pump(const Duration(milliseconds: 700));
    expect(daily(st).length, before + 1);
  });

  testWidgets('nothing heard: Save does nothing, the stage stays to check', (
    tester,
  ) async {
    speechKit = FakeSpeech(['']);
    final (st, _) = await pumpApp(tester);
    final before = daily(st).length;
    final g = await holdBubble(tester);
    await g.moveTo(tester.getCenter(find.byKey(const Key('voice-hold-save'))));
    await tester.pump();
    await g.up();
    await tester.pump(const Duration(milliseconds: 700));
    expect(daily(st).length, before);
    expect(find.byKey(const Key('voice-input')), findsOneWidget);
    // The stage is a route by now: Back closes it, the app stays.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('voice-input')), findsNothing);
    expect(find.byKey(const Key('kira-bubble')), findsOneWidget);
  });

  testWidgets('moving away before the pop is neither a hold nor a tap', (
    tester,
  ) async {
    await pumpApp(tester);
    final at = tester.getCenter(find.byKey(const Key('kira-bubble')));
    final g = await tester.startGesture(at);
    await tester.pump(const Duration(milliseconds: 100));
    await g.moveTo(at + const Offset(0, -40));
    await tester.pump(const Duration(milliseconds: 600));
    await g.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(played, isNot(contains('pop')));
    expect(find.byKey(const Key('voice-input')), findsNothing);
    expect(find.byKey(const Key('radial-outflow')), findsNothing);
  });

  testWidgets('a tap still opens the radial, with the bloop', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('kira-bubble')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('radial-outflow')), findsOneWidget);
    expect(played, ['bloop']);
  });

  testWidgets('first time: the pill, then the slide hint once', (tester) async {
    speechKit = FakeSpeech(['', '']);
    final (_, v) = await pumpApp(tester, fresh: true);
    expect(find.byKey(const Key('bubble-hold-hint')), findsOneWidget);
    expect(find.text('Hold to talk'), findsOneWidget);
    var g = await holdBubble(tester);
    expect(find.byKey(const Key('voice-hold-hint')), findsOneWidget);
    expect(find.text('Slide to Save · Let go to check'), findsOneWidget);
    expect(v.holdTalkDone, isTrue);
    await g.moveTo(
      tester.getCenter(find.byKey(const Key('voice-hold-cancel'))),
    );
    await g.up();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byKey(const Key('bubble-hold-hint')), findsNothing);
    g = await holdBubble(tester);
    expect(find.byKey(const Key('voice-hold-hint')), findsNothing);
    await g.up();
    await tester.pump(const Duration(milliseconds: 700));
  });

  testWidgets('a manual save nudges toward talking, once', (tester) async {
    final (_, v) = await pumpApp(tester, fresh: true);
    await tester.tap(find.byKey(const Key('kira-bubble')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('radial-income')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('income-amount')), '50');
    await tester.enterText(find.byKey(const Key('income-source')), 'Gig');
    await tester.ensureVisible(find.byKey(const Key('income-save')));
    await tester.tap(find.byKey(const Key('income-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(played, contains('bloop'));
    expect(find.text('Faster next time — hold + and say it.'), findsOneWidget);
    expect(v.voiceNudgeShown, isTrue);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('Faster next time — hold + and say it.'), findsNothing);
    expect(find.text('Hold to talk'), findsOneWidget);
  });
}

/// A Random that always says 0.5, so tone lengths are fixed.
class Random0 implements Random {
  @override
  bool nextBool() => false;
  @override
  double nextDouble() => 0.5;
  @override
  int nextInt(int max) => 0;
}
