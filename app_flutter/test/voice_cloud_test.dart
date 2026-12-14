// Talk to Kira with Kira AI+ on: the redacted first-send preview, the
// summary and history sent, the checked reply with its quick replies, and
// the fallback at the monthly limit.
import 'dart:convert';

import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/tier.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/pro/ai_plus.dart';
import 'package:duitful/voice/voice_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

void aiOn(Json raw) {
  raw['aiSub'] = {
    'active': true,
    'expiresAt': now.millisecondsSinceEpoch + 864e5 * 20,
    'subToken': 'tok-1',
    'periodKey': '2026-12',
    'textLimit': 1000,
    'textUsed': 60,
  };
  raw['aiPlusEnabled'] = true;
}

void main() {
  late List<Map<String, dynamic>> sent;
  late http.Response Function(Map<String, dynamic> body) server;
  late DuitfulState st;

  Future<void> open(WidgetTester tester, {bool on = true}) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    st = sampleState(now);
    if (on) aiOn(st.raw);
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: now),
    );
    await tester.pumpAndSettle();
    final api = AiPlusApi(
      client: MockClient((r) async {
        final body = jsonDecode(r.body) as Map<String, dynamic>;
        sent.add({...body, 'auth': r.headers['Authorization']});
        return server(body);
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

  Future<void> ask(WidgetTester tester, String q) async {
    await tester.enterText(find.byKey(const Key('voice-input')), q);
    await tester.pump();
    await tester.tap(find.byKey(const Key('voice-send')));
    await tester.pumpAndSettle();
  }

  setUp(() {
    sent = [];
    server = (b) => http.Response(
      jsonEncode({
        'ok': true,
        'result': {
          'reply': 'You spent RM 20.50 on Food this month.',
          'actions': [
            {'kind': 'open_reports', 'label': 'Open Reports'},
            {'kind': 'hack', 'label': 'x'},
          ],
          'ask': {
            'question': 'Compare with last month?',
            'options': ['Yes', 'No'],
          },
        },
        'status': {
          'active': true,
          'periodKey': '2026-12',
          'text': {'used': 61, 'limit': 1000},
        },
      }),
      200,
    );
  });

  testWidgets('first send is previewed, redacted; the reply is checked', (
    tester,
  ) async {
    await open(tester);
    expect(find.byKey(const Key('voice-quality')), findsOneWidget);
    expect(find.text('Kira this month: 940 of 1,000 left'), findsOneWidget);
    await ask(tester, 'how much on food? mail me at a.b@example.com');
    // The preview, with the email already gone.
    final body = tester.widget<SelectableText>(
      find.byKey(const Key('ai-preview-body')),
    );
    expect(body.data, contains('[email]'));
    expect(body.data, isNot(contains('example.com')));
    await tester.tap(find.byKey(const Key('ai-preview-send')));
    await tester.pumpAndSettle();
    expect(sent, hasLength(1));
    expect(sent.single['task'], 'kira-ask');
    expect(sent.single['quality'], 'fast');
    expect(sent.single['auth'], 'Bearer tok-1');
    final input = sent.single['input'] as Map;
    expect(input['question'], isNot(contains('example.com')));
    expect(input['summary'], contains('Month: 2026-12'));
    expect(input['history'], isEmpty);
    expect(
      tester
          .widget<SelectableText>(find.byKey(const Key('voice-reply-0')))
          .data,
      'You spent RM 20.50 on Food this month.',
    );
    expect(find.byKey(const Key('voice-act-open_reports')), findsOneWidget);
    expect(find.byKey(const Key('voice-act-hack')), findsNothing);
    expect(find.text('Compare with last month?'), findsOneWidget);
    expect((st.raw['aiPlusPreviewedKinds'] as Map)['voice'], isTrue);
    expect((st.raw['aiSub'] as Map)['textUsed'], 61);

    // A quick reply is the next turn; no second preview; Kira's question
    // rides in the history.
    await tester.tap(find.byKey(const Key('voice-reply-chip-Yes')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ai-preview-body')), findsNothing);
    expect(sent, hasLength(2));
    final h = (sent.last['input'] as Map)['history'] as List;
    expect(h.first, startsWith('User: how much on food?'));
    expect(
      h.last,
      contains('[Kira asked: Compare with last month? Options: Yes / No]'),
    );
    expect((sent.last['input'] as Map)['question'], 'Yes');
    // Quick replies only on the newest turn.
    expect(find.byKey(const Key('voice-ask-0')), findsNothing);
    expect(find.byKey(const Key('voice-ask-1')), findsOneWidget);
  });

  testWidgets('declining the preview sends nothing; the offline answer', (
    tester,
  ) async {
    await open(tester);
    await ask(tester, 'how much did I spend this month?');
    await tester.tap(find.byKey(const Key('ai-preview-cancel')));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(
      tester
          .widget<SelectableText>(find.byKey(const Key('voice-reply-0')))
          .data,
      startsWith('This month (December) you spent'),
    );
  });

  testWidgets('at the monthly limit: one warning, the offline answer', (
    tester,
  ) async {
    server = (_) => http.Response(jsonEncode({'error': 'quota'}), 429);
    await open(tester);
    await ask(tester, 'how much did I spend this month?');
    await tester.tap(find.byKey(const Key('ai-preview-send')));
    await tester.pumpAndSettle();
    expect(sent, hasLength(1));
    expect(
      find.text('Kira reached the monthly limit — using on-device voice.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<SelectableText>(find.byKey(const Key('voice-reply-0')))
          .data,
      startsWith('This month (December) you spent'),
    );
  });

  testWidgets('AI+ switched off: never calls the server', (tester) async {
    await open(tester, on: false);
    expect(find.byKey(const Key('voice-quality')), findsNothing);
    await ask(tester, 'how much did I spend this month?');
    expect(sent, isEmpty);
    expect(find.byKey(const Key('voice-reply-0')), findsOneWidget);
  });

  testWidgets('AI+ labels a typed spend; the amount stays the phone\'s', (
    tester,
  ) async {
    server = (b) => http.Response(
      jsonEncode({
        'ok': true,
        'result': {
          'items': [
            {'kind': 'spend', 'amount': 99, 'category': 'Food'},
            {'kind': 'income', 'amount': 15, 'note': 'blah'},
          ],
          'clarify': {
            'item': 1,
            'field': 'kind',
            'question': 'Was 15 money in?',
            'options': ['in', 'out'],
          },
        },
      }),
      200,
    );
    await open(tester);
    await tester.enterText(find.byKey(const Key('voice-input')), 'RM 15 blah');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ai-preview-send')));
    await tester.pumpAndSettle();
    expect(sent.single['task'], 'voice-entry');
    expect((sent.single['input'] as Map)['sentence'], 'RM 15 blah');
    // Money in now, still RM 15.00; AI+'s own question shows.
    expect(find.textContaining('+RM'), findsOneWidget);
    expect(find.textContaining('15.00'), findsWidgets);
    expect(find.text('Was 15 money in?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('voice-clarify-opt-out')));
    await tester.pumpAndSettle();
    expect(find.textContaining('+RM'), findsNothing);
    expect(find.byKey(const Key('voice-clarify')), findsNothing);
  });
}
