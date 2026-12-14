// Kira AI+ recap (recap-write, web 1.108.0 batch B (9)): only the recap's
// fact lines go out; a text with advice or a number not in the facts is
// dropped; once a day per month and language. Made-up entries only.
import 'dart:convert';

import 'package:duitful/data/reports.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/pro/ai_plus.dart';
import 'package:duitful/pro/recap_ai.dart';
import 'package:duitful/reports/reports_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 11, 12);

Json sample() => {
  'dailyExpenses': [
    {
      'id': 'e1',
      'date': '2026-12-10',
      'amount': 12.5,
      'kind': 'expense',
      'category': 'Food',
      'note': 'Nasi lemak',
    },
    {
      'id': 'e2',
      'date': '2026-12-09',
      'amount': 30,
      'kind': 'expense',
      'category': 'Transport',
      'note': 'Petrol',
    },
    {
      'id': 'e3',
      'date': '2026-11-05',
      'amount': 40,
      'kind': 'expense',
      'category': 'Food',
      'note': 'Dinner',
    },
  ],
  'guideSeen': true,
};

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
  group('facts and the text check', () {
    final st = DuitfulState.coerce(sample(), now: now).raw;
    final f = recapFacts(st, '2026-12-11')!;
    final lines = recapFactLines(f).replaceAll('\u00a0', ' ');

    test('fact lines carry only totals, never a note', () {
      expect(
        lines,
        contains('Month: 2026-12, day 11; previous month: 2026-11'),
      );
      expect(lines, contains('Spent: RM 42.50'));
      expect(lines, contains('Biggest category: Transport, RM 30.00'));
      expect(lines.contains('Nasi'), isFalse);
      expect(lines.contains('Petrol'), isFalse);
    });

    test('numbers only from the facts; no advice in any language', () {
      expect(recapTextOk('You spent RM 42.50 so far, day 11.', lines), isTrue);
      expect(
        recapTextOk('Anda berbelanja RM 42.50 setakat 12月.', lines),
        isTrue,
      );
      expect(recapTextOk('You spent RM 43.00.', lines), isFalse);
      expect(recapTextOk('You should spend less.', lines), isFalse);
      expect(recapTextOk('Anda patut berjimat.', lines), isFalse);
      expect(recapTextOk('你应该少花钱。', lines), isFalse);
      expect(recapTextOk('See https://x.example', lines), isFalse);
      expect(recapTextOk('**Bold**', lines), isFalse);
      expect(recapTextOk('a' * 421, lines), isFalse);
      expect(recapWriteCheck({'text': '  Quiet   month. '}, {'facts': lines}), {
        'text': 'Quiet month.',
      });
    });
  });

  group('the Reports card', () {
    late List<Map<String, dynamic>> sent;
    late DuitfulState st;
    late String reply;
    final toasts = <String>[];

    Future<void> open(WidgetTester tester, {bool previewed = false}) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
      addTearDown(tester.view.reset);
      sent = [];
      toasts.clear();
      st = DuitfulState.coerce(sample(), now: now);
      aiOn(st.raw);
      if (previewed) st.raw['aiPlusPreviewedKinds'] = {'recap': true};
      await tester.pumpWidget(
        DuitfulApp(vault: VaultController.unlocked(st), now: now),
      );
      await tester.pumpAndSettle();
      final api = AiPlusApi(
        client: MockClient((r) async {
          sent.add(jsonDecode(r.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'ok': true,
              'result': {'text': reply},
            }),
            200,
          );
        }),
      );
      Navigator.of(tester.element(find.byType(Scaffold).first)).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              ReportsPage(state: st, now: now, api: api, say: toasts.add),
        ),
      );
      await tester.pumpAndSettle();
    }

    String text(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const Key('recap-text')))
        .data!
        .replaceAll('\u00a0', ' ');

    testWidgets('before the preview: one quiet button, then Kira writes it', (
      tester,
    ) async {
      reply = 'So far this month: RM 42.50, mostly Transport.';
      await open(tester);
      expect(sent, isEmpty);
      expect(text(tester), startsWith("You've spent RM 42.50"));
      await tester.tap(find.byKey(const Key('recap-ai-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-preview-send')));
      await tester.pumpAndSettle();
      expect(sent.single['task'], 'recap-write');
      final input = sent.single['input'] as Map;
      expect(input['lang'], 'en');
      expect(
        '${input['facts']}'.replaceAll('\u00a0', ' '),
        contains('Spent: RM 42.50'),
      );
      expect(text(tester), reply);
      expect(find.byKey(const Key('recap-tag-cloud')), findsOneWidget);
      expect(find.byKey(const Key('recap-ai-btn')), findsNothing);
      expect((st.raw['recapAi'] as Map)['slot'], '2026-12|en');
    });

    testWidgets('a text with advice is dropped; the template stays', (
      tester,
    ) async {
      reply = 'You should cut back on Transport.';
      await open(tester);
      await tester.tap(find.byKey(const Key('recap-ai-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-preview-send')));
      await tester.pumpAndSettle();
      expect(text(tester), startsWith("You've spent RM 42.50"));
      expect(toasts, [
        "Kira AI+ couldn't write it this time. Your recap is unchanged.",
      ]);
    });

    testWidgets('after the preview: automatic, once a day', (tester) async {
      reply = 'A quiet start to the month.';
      await open(tester, previewed: true);
      expect(sent.length, 1);
      expect(text(tester), reply);
      // New facts the same day: the template, and no second call.
      (st.raw['dailyExpenses'] as List).add({
        'id': 'e4',
        'date': '2026-12-11',
        'amount': 5,
        'kind': 'expense',
        'category': 'Food',
        'note': 'Kopi',
      });
      await tester.pageBack();
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(Scaffold).first)).push(
        MaterialPageRoute<void>(
          builder: (_) => ReportsPage(state: st, now: now),
        ),
      );
      await tester.pumpAndSettle();
      expect(sent.length, 1);
      expect(text(tester), startsWith("You've spent RM 47.50"));
    });
  });
}
