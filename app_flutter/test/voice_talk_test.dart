// Talk with Kira (1.132.0): the live call over Gemini Live (setup first,
// mic out, Kira's voice in, transcripts, interruptions, per-minute ticks)
// and the phone's own voice when there is no live voice.
import 'dart:async';
import 'dart:convert';

import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/tier.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/pro/ai_plus.dart';
import 'package:duitful/voice/live_audio.dart';
import 'package:duitful/voice/live_call.dart';
import 'package:duitful/voice/speech_kit.dart';
import 'package:duitful/voice/voice_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

class FakeSocket implements LiveSocket {
  final inbox = StreamController<Object?>();
  final sent = <Map>[];
  bool closed = false;
  @override
  Stream<Object?> get stream => inbox.stream;
  @override
  void send(String message) => sent.add(jsonDecode(message) as Map);
  @override
  Future<void> close() async {
    closed = true;
  }

  void server(Map m) => inbox.add(jsonEncode(m));
}

class FakeAudio implements LiveAudio {
  final ev = StreamController<LiveAudioEvent>.broadcast();
  final played = <int>[];
  bool allowed = true;
  bool started = false;
  bool stopped = false;
  int flushes = 0;
  @override
  Future<bool> permission() async => allowed;
  @override
  Future<void> start() async => started = true;
  @override
  void play(Uint8List pcm) => played.add(pcm.length);
  @override
  void flush() => flushes++;
  @override
  Future<void> stop() async => stopped = true;
  @override
  Stream<LiveAudioEvent> get events => ev.stream;
}

class FakeVoice implements PhoneVoice {
  final said = <String>[];
  @override
  Future<void> say(String text, String lang) async => said.add(text);
  @override
  Future<void> stop() async {}
}

class FakeSpeech implements SpeechKit {
  FakeSpeech(this.say);
  final List<String> say;
  int listens = 0;
  @override
  Future<bool> available(String lang) async => true;
  @override
  Future<String> listen(
    String lang,
    List<String> hints, {
    bool continuous = false,
    void Function(String text)? onPartial,
    void Function(double level)? onLevel,
  }) async {
    listens++;
    return say.isEmpty ? '' : say.removeAt(0);
  }

  @override
  Future<void> stop() async {}
}

const start = LiveStart(
  token: 'auth_tokens/t1',
  url: 'wss://example.test/live',
  setup: {'model': 'models/gemini-4-live'},
  maxSeconds: 300,
  voice: {'used': 1, 'limit': 15},
);

void main() {
  late FakeSocket socket;
  late FakeAudio audio;
  late Uri connected;

  setUp(() {
    socket = FakeSocket();
    audio = FakeAudio();
    liveAudio = audio;
    liveConnect = (u) async {
      connected = u;
      return socket;
    };
  });
  tearDown(() {
    liveAudio = ChannelLiveAudio();
    phoneVoice = TtsPhoneVoice();
    speechKit = ChannelSpeechKit();
  });

  test('figures Kira says must be in the summary or the person\'s words', () {
    expect(
      liveFiguresOk('You spent RM 1,240.00 last month.', ['RM 1240.00']),
      true,
    );
    expect(liveFiguresOk('About RM 300 on food.', ['Food RM 250.00']), false);
    expect(liveFiguresOk('Nothing logged yet.', []), true);
  });

  testWidgets(
    'a live call: setup first, mic out, voice in, turns, interrupt, minutes',
    (tester) async {
      final users = <String>[];
      final kiras = <String>[];
      LiveEnd? ended;
      var ticks = 0;
      var connectedCalls = 0;
      final call = KiraLiveCall(
        start: start,
        tick: () async => ++ticks < 2,
        onConnected: () => connectedCalls++,
        onUser: users.add,
        onKira: (t, _) => kiras.add(t),
        onEnd: (w) => ended = w,
      );
      await call.begin();
      await tester.pump();
      expect(connected.queryParameters['access_token'], 'auth_tokens/t1');
      expect(socket.sent.first['setup'], start.setup);
      expect(audio.started, false, reason: 'mic waits for setupComplete');

      socket.server({'setupComplete': {}});
      await tester.pump();
      expect(audio.started, true);
      expect(connectedCalls, 1);

      audio.ev.add(LiveAudioEvent(mic: Uint8List(3200), level: 0.4));
      await tester.pump();
      final out = socket.sent.last['realtimeInput']['audio'] as Map;
      expect(out['mimeType'], 'audio/pcm;rate=16000');
      expect(base64Decode(out['data'] as String).length, 3200);

      socket.server({
        'serverContent': {
          'inputTranscription': {'text': 'How much did I '},
        },
      });
      socket.server({
        'serverContent': {
          'inputTranscription': {'text': 'spend?'},
        },
      });
      socket.server({
        'serverContent': {
          'modelTurn': {
            'parts': [
              {
                'inlineData': {
                  'data': base64Encode(Uint8List(4800)),
                  'mimeType': 'audio/pcm;rate=24000',
                },
              },
            ],
          },
          'outputTranscription': {'text': 'You spent RM 120.00.'},
        },
      });
      socket.server({
        'serverContent': {'turnComplete': true},
      });
      await tester.pump();
      expect(users, ['How much did I spend?']);
      expect(kiras, ['You spent RM 120.00.']);
      expect(audio.played, [4800]);

      socket.server({
        'serverContent': {
          'outputTranscription': {'text': 'Also your'},
        },
      });
      socket.server({
        'serverContent': {'interrupted': true},
      });
      await tester.pump();
      expect(audio.flushes, 1);
      expect(kiras.last, 'Also your');

      // Minute one is paid at the start; the second tick finds none left.
      await tester.pump(const Duration(seconds: 61));
      expect(ended, isNull);
      await tester.pump(const Duration(seconds: 60));
      expect(ended, LiveEnd.minutes);
      expect(audio.stopped, true);
      expect(socket.closed, true);
    },
  );

  testWidgets('no microphone: the call never connects', (tester) async {
    audio.allowed = false;
    LiveEnd? ended;
    final call = KiraLiveCall(
      start: start,
      tick: () async => true,
      onEnd: (w) => ended = w,
    );
    await call.begin();
    expect(ended, LiveEnd.denied);
    expect(socket.sent, isEmpty);
  });

  group('the Talk button', () {
    late DuitfulState st;
    late List<String> ops;
    late http.Response Function(String op) server;

    Future<void> open(
      WidgetTester tester, {
      bool ai = true,
      bool agreed = true,
    }) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      addTearDown(tester.view.reset);
      st = sampleState(now);
      if (ai) {
        st.raw['aiSub'] = {
          'active': true,
          'expiresAt': now.millisecondsSinceEpoch + 864e5 * 20,
          'subToken': 'tok-1',
          'periodKey': '2026-12',
          'textLimit': 1000,
          'textUsed': 60,
        };
        st.raw['aiPlusEnabled'] = true;
        st.raw['aiPlusPreviewedKinds'] = {'voice': true, 'live': agreed};
      }
      await tester.pumpWidget(
        DuitfulApp(vault: VaultController.unlocked(st), now: now),
      );
      await tester.pumpAndSettle();
      final api = AiPlusApi(
        client: MockClient((r) async {
          final op = r.url.queryParameters['op'] ?? '';
          ops.add(op);
          return server(op);
        }),
      );
      showVoiceSheet(
        tester.element(find.byType(Scaffold).first),
        state: st,
        now: now,
        tier: st.tier(now),
        api: api,
      );
      await tester.pumpAndSettle();
    }

    setUp(() {
      ops = [];
      server = (op) => http.Response(
        jsonEncode({
          'ok': true,
          'token': 'auth_tokens/t1',
          'url': 'wss://example.test/live',
          'setup': {'model': 'models/gemini-4-live'},
          'maxSeconds': 300,
          'voice': {'used': 3, 'limit': 15},
        }),
        200,
      );
    });

    testWidgets(
      'AI+: a live call shows the Confirm row for a spend said aloud, End hangs up',
      (tester) async {
        final voice = FakeVoice();
        phoneVoice = voice;
        speechKit = FakeSpeech([]);
        await open(tester);
        await tester.tap(find.byKey(const Key('voice-talk')));
        await tester.pump();
        await tester.pump();
        expect(ops, ['live']);
        socket.server({'setupComplete': {}});
        await tester.pump();
        expect(find.byKey(const Key('voice-talk-end')), findsOneWidget);
        expect(find.textContaining('12 min left'), findsOneWidget);
        socket.server({
          'serverContent': {
            'inputTranscription': {'text': 'RM 12 nasi lemak'},
            'outputTranscription': {'text': 'Got it, tap Confirm to save it.'},
            'turnComplete': true,
          },
        });
        await tester.pump();
        await tester.pump();
        expect(find.byKey(const Key('voice-item-0')), findsOneWidget);
        expect(find.text('Got it, tap Confirm to save it.'), findsOneWidget);
        expect(
          voice.said,
          isEmpty,
          reason: 'the live voice speaks, not the phone',
        );
        await tester.tap(find.byKey(const Key('voice-talk-end')));
        await tester.pump();
        expect(audio.stopped, true);
        expect(socket.closed, true);
        expect(find.byKey(const Key('voice-talk')), findsOneWidget);
        // The spend still waits for Save.
        expect(find.byKey(const Key('voice-item-0')), findsOneWidget);
      },
    );

    testWidgets(
      'the first live call asks by itself, naming Google; no = no call',
      (tester) async {
        phoneVoice = FakeVoice();
        speechKit = FakeSpeech([]);
        await open(tester, agreed: false);
        await tester.tap(find.byKey(const Key('voice-talk')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('your voice is sent to Google'),
          findsOneWidget,
        );
        expect(ops, isEmpty);
        await tester.tap(find.byKey(const Key('ai-live-cancel')));
        await tester.pumpAndSettle();
        expect(ops, isEmpty);
        expect((st.raw['aiPlusPreviewedKinds'] as Map)['live'], isNot(true));
        await tester.tap(find.byKey(const Key('voice-talk')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ai-live-agree')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(ops, ['live']);
        final kinds = st.raw['aiPlusPreviewedKinds'] as Map;
        expect(kinds['live'], true);
        expect(kinds['voice'], true);
        socket.server({'setupComplete': {}});
        await tester.pump();
        await tester.tap(find.byKey(const Key('voice-talk-end')));
        await tester.pump();
      },
    );

    testWidgets(
      'AI+ with no minutes left: Kira goes on with the phone\'s voice',
      (tester) async {
        final voice = FakeVoice();
        phoneVoice = voice;
        speechKit = FakeSpeech(['']);
        server = (op) => http.Response(
          jsonEncode({
            'error': 'quota',
            'reason': 'quota',
            'voice': {'used': 15, 'limit': 15},
          }),
          429,
        );
        await open(tester);
        await tester.tap(find.byKey(const Key('voice-talk')));
        await tester.pumpAndSettle();
        expect(voice.said.first, contains("live voice minutes"));
        expect(socket.sent, isEmpty);
      },
    );

    testWidgets(
      'Free: the phone hears, Kira answers aloud, listens again; quiet ends it',
      (tester) async {
        final voice = FakeVoice();
        phoneVoice = voice;
        final speech = FakeSpeech(['how much did I spend this month']);
        speechKit = speech;
        await open(tester, ai: false);
        await tester.tap(find.byKey(const Key('voice-talk')));
        await tester.pumpAndSettle();
        expect(ops, isEmpty, reason: 'Free never asks for a live call');
        expect(voice.said, hasLength(1));
        expect(find.text(voice.said.first), findsOneWidget);
        // The question, then two quiet listens.
        expect(speech.listens, 3);
        expect(find.byKey(const Key('voice-talk')), findsOneWidget);
      },
    );
  });
}
