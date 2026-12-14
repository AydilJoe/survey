// Talk to Kira: type a spend and save it, ask a question, run a command.
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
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

void main() {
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
    final kind = find.byKey(const Key('voice-kind-1'));
    final on = tester.widget<FilterChip>(kind).selected;
    if (!on) {
      await tester.tap(kind);
      await tester.pumpAndSettle();
    }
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
}
