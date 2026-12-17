// Talk to Kira: type a spend and save it, ask a question, run a command.
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/voice/speech_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

Future<DuitfulState> pumpApp(WidgetTester tester) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 780 * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(now);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  return st;
}

/// A hold on the bubble opens the sheet.
Future<void> openVoice(WidgetTester tester) async {
  await tester.longPress(find.byKey(const Key('kira-bubble')));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('voice-input')), findsOneWidget);
}

Future<void> type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('voice-input')), text);
  await tester.pumpAndSettle();
}

List<Json> daily(DuitfulState st) =>
    (st.raw['dailyExpenses'] as List).cast<Json>();

/// A phone that hears [say] (or refuses the mic).
class FakeSpeech implements SpeechKit {
  FakeSpeech(this.say, {this.deny = false, this.hears = true});
  final List<String> say;
  final bool deny;
  final bool hears;
  int listens = 0;
  List<String> lastHints = const [];
  bool? lastContinuous;

  @override
  Future<bool> available(String lang) async => hears;

  @override
  Future<String> listen(
    String lang,
    List<String> hints, {
    bool continuous = false,
    void Function(String text)? onPartial,
    void Function(double level)? onLevel,
  }) async {
    listens++;
    lastHints = hints;
    lastContinuous = continuous;
    if (deny) throw const SpeechDenied();
    final words = say.isEmpty ? '' : say.removeAt(0);
    onLevel?.call(0.6);
    if (words.length > 4) onPartial?.call(words.substring(0, 4));
    return words;
  }

  @override
  Future<void> stop() async {}
}

void main() {
  tearDown(() => speechKit = ChannelSpeechKit());

  testWidgets('a spend: preview, then Save books it with Undo', (tester) async {
    final st = await pumpApp(tester);
    final before = daily(st).length;
    await openVoice(tester);
    await type(tester, 'RM 12 nasi lemak');
    expect(find.byKey(const Key('voice-item-0')), findsOneWidget);
    expect(find.textContaining('nasi lemak'), findsWidgets);
    await tester.tap(find.byKey(const Key('voice-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('voice-input')), findsNothing);
    expect(daily(st).length, before + 1);
    final e = daily(st).last;
    expect(e['amount'], 12);
    expect(e['kind'], 'expense');
    expect(e['category'], 'Food');
    expect(e['date'], '2026-12-10');
    expect((st.raw['kiraStats'] as Map)['voiceLogged'], 1);
    expect(find.textContaining('Saved RM'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(daily(st).length, before);
  });

  testWidgets('several items, one dropped, one flipped to money in', (
    tester,
  ) async {
    final st = await pumpApp(tester);
    final inc = (st.raw['income'] as List).length;
    final before = daily(st).length;
    await openVoice(tester);
    await type(tester, 'RM 5 teh tarik, RM 8 roti canai, RM 50 duit raya');
    expect(find.byKey(const Key('voice-item-2')), findsOneWidget);
    await tester.tap(find.byKey(const Key('voice-drop-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('voice-item-2')), findsNothing);
    // One switch, both sides shown; the row starts on its own type, Spend.
    Set<bool> sel(int i) => tester
        .widget<SegmentedButton<bool>>(find.byKey(Key('voice-kind-$i')))
        .selected;
    expect(sel(0), {false});
    expect(sel(1), {false});
    expect(find.byKey(const Key('voice-kind-1-out')), findsOneWidget);
    await tester.tap(find.byKey(const Key('voice-kind-1-in')));
    await tester.pumpAndSettle();
    expect(sel(1), {true});
    expect(sel(0), {false});
    await tester.tap(find.byKey(const Key('voice-save')));
    await tester.pumpAndSettle();
    expect(daily(st).length, before + 1);
    expect((st.raw['income'] as List).length, inc + 1);
    expect(find.textContaining('Saved 2 entries'), findsOneWidget);
    // The correction is remembered for next time.
    expect((st.raw['voiceLearn'] as Map).containsKey('duit raya'), isTrue);
  });

  testWidgets('a question gets an answer and a Reports chip', (tester) async {
    await pumpApp(tester);
    await openVoice(tester);
    await type(tester, 'how much did I spend this month?');
    expect(find.byKey(const Key('voice-preview')), findsNothing);
    await tester.tap(find.byKey(const Key('voice-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('voice-reply-0')), findsOneWidget);
    expect(
      tester
          .widget<SelectableText>(find.byKey(const Key('voice-reply-0')))
          .data,
      startsWith('This month (December) you spent'),
    );
    await type(tester, 'and last month?');
    await tester.tap(find.byKey(const Key('voice-send')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SelectableText>(find.byKey(const Key('voice-reply-1')))
          .data,
      contains('(November)'),
    );
    await tester.tap(find.byKey(const Key('voice-act-open_reports')).last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reports-preset-lastMonth')), findsOneWidget);
  });

  testWidgets('a command opens its screen at once', (tester) async {
    await pumpApp(tester);
    await openVoice(tester);
    await type(tester, 'buka hutang');
    await tester.tap(find.byKey(const Key('voice-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('voice-input')), findsNothing);
    expect(find.byKey(const Key('tab-debts')), findsWidgets);
  });

  testWidgets('the radial Kira bubble opens Kira & Docs', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('kira-bubble')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('radial-kira')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-voice')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('voice-input')), findsOneWidget);
  });

  group('speech', () {
    testWidgets('no ears: no mic', (tester) async {
      speechKit = FakeSpeech([], hears: false);
      await pumpApp(tester);
      await openVoice(tester);
      expect(find.byKey(const Key('voice-mic-btn')), findsNothing);
    });

    testWidgets('the hold listens at once; heard words are corrected', (
      tester,
    ) async {
      final ear = FakeSpeech(['Nazi lemak 12 ringgit']);
      speechKit = ear;
      final st = await pumpApp(tester);
      await openVoice(tester);
      expect(ear.listens, 1);
      expect(ear.lastHints, contains('nasi lemak'));
      // Opened by a hold: a pause doesn't end it while held.
      expect(ear.lastContinuous, isTrue);
      expect(find.byKey(const Key('voice-mic-btn')), findsOneWidget);
      final box = tester.widget<TextField>(
        find.byKey(const Key('voice-input')),
      );
      expect(box.controller!.text, 'nasi lemak 12 ringgit');
      expect(find.byKey(const Key('voice-item-0')), findsOneWidget);
      // Never saved without a tap.
      final before = daily(st).length;
      await tester.pumpAndSettle();
      expect(daily(st).length, before);
    });

    testWidgets('a spoken question goes to Kira', (tester) async {
      speechKit = FakeSpeech(['how much did I spend this month']);
      await pumpApp(tester);
      await openVoice(tester);
      expect(find.byKey(const Key('voice-reply-0')), findsOneWidget);
    });

    testWidgets('a spoken command opens its screen', (tester) async {
      speechKit = FakeSpeech(['open savings']);
      await pumpApp(tester);
      await tester.longPress(find.byKey(const Key('kira-bubble')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('voice-input')), findsNothing);
    });

    testWidgets('a refused mic says where to allow it; typing still works', (
      tester,
    ) async {
      speechKit = FakeSpeech([], deny: true);
      await pumpApp(tester);
      await openVoice(tester);
      expect(
        find.text('Allow the microphone in Settings to talk to Kira.'),
        findsOneWidget,
      );
      await type(tester, 'RM 3 kopi');
      expect(find.byKey(const Key('voice-item-0')), findsOneWidget);
    });
  });

  testWidgets('Kira asks when a row is unclear; a reply changes that row', (
    tester,
  ) async {
    final st = await pumpApp(tester);
    final before = daily(st).length;
    await openVoice(tester);
    await type(tester, 'RM 15 blah');
    expect(find.byKey(const Key('voice-clarify')), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('voice-clarify-q')), findsOneWidget);
    expect(find.textContaining('money in or out?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('voice-clarify-opt-in')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('voice-clarify')), findsNothing);
    await tester.tap(find.byKey(const Key('voice-save')));
    await tester.pumpAndSettle();
    expect(daily(st).length, before);
    expect(
      (st.raw['voiceLearn'] as Map).values.any(
        (v) => (v as Map)['kind'] == 'income',
      ),
      isTrue,
    );
  });

  testWidgets('Skip puts the question away for the session', (tester) async {
    await pumpApp(tester);
    await openVoice(tester);
    await type(tester, 'RM 15 blah');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('voice-clarify-skip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('voice-clarify')), findsNothing);
    await type(tester, 'RM 15 blah ');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('voice-clarify')), findsNothing);
  });
}
