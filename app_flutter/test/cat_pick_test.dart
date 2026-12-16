// Kira AI+ suggests a category (cat-pick, web 1.108.0 batch B (7)). Only
// payee words go out, never amounts; a chosen category is never touched.
// Made-up payees only.
import 'dart:convert';

import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/pro/ai_plus.dart';
import 'package:duitful/pro/cat_pick.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

void aiOn(Json raw, {bool previewed = false}) {
  raw['aiSub'] = {
    'active': true,
    'expiresAt': now.millisecondsSinceEpoch + 864e5 * 20,
    'subToken': 'tok-1',
    'periodKey': '2026-12',
    'textLimit': 1000,
    'textUsed': 60,
  };
  raw['aiPlusEnabled'] = true;
  if (previewed) raw['aiPlusPreviewedKinds'] = {'category': true};
}

void main() {
  group('checks and cache', () {
    final input = {
      'items': [
        {'id': 'c0', 'text': 'kedai contoh'},
        {'id': 'c1', 'text': 'stesen minyak'},
      ],
      'categories': ['Food', 'Transport', 'Others'],
      'wallets': ['Cash'],
    };

    test('only listed ids, categories and wallets; never Others', () {
      final out = catPickCheck({
        'picks': [
          {'id': 'c0', 'category': 'food', 'wallet': 'Cash'},
          {'id': 'c0', 'category': 'Transport'},
          {'id': 'c1', 'category': 'Others'},
          {'id': 'c9', 'category': 'Food'},
        ],
      }, input);
      expect(out, {
        'picks': [
          {'id': 'c0', 'category': 'Food', 'wallet': 'Cash'},
        ],
      });
      expect(
        catPickCheck({
          'picks': [
            {'id': 'c1', 'category': 'Groceries'},
          ],
        }, input),
        isNull,
      );
      expect(catPickCheck('nope', input), isNull);
    });

    test('the cache keeps the 300 newest and drops bad rows', () {
      final raw = {
        for (var i = 0; i < 320; i++) 'p$i': {'c': 'Food', 'at': i},
        '': {'c': 'Food', 'at': 999},
        'bad': {'c': 3},
      };
      final out = coerceCatPick(raw);
      expect(out.length, 300);
      expect(out.containsKey('p319'), isTrue);
      expect(out.containsKey('p0'), isFalse);
      expect(out.containsKey('bad'), isFalse);
    });

    test('a suggestion shows only for a category the person has', () {
      final st = sampleState(now).raw;
      st['catPick'] = {
        catPickKey('KEDAI CONTOH 123'): {'c': 'Food', 'w': 'Cash', 'at': 1},
        catPickKey('Kedai Lain'): {'c': 'Yachts', 'at': 1},
        catPickKey('Kosong'): {'c': '', 'at': 1},
      };
      expect(catPickFor(st, 'kedai contoh'), (
        category: 'Food',
        wallet: 'Cash',
      ));
      expect(catPickFor(st, 'Kedai Lain'), isNull);
      expect(catPickFor(st, 'Kosong'), isNull);
      expect(catPickAsked(st, 'Kosong'), isTrue);
      expect(catPickAsked(st, 'Belum'), isFalse);
    });

    test('Use teaches Talk to Kira', () {
      final st = sampleState(now).raw;
      catPickLearn(st, 'Kedai Contoh', 'Food', now);
      final row = (st['voiceLearn'] as Map)[catPickKey('Kedai Contoh')] as Map;
      expect(row['kind'], 'expense');
      expect(row['category'], 'Food');
    });

    test('automatic only after the category preview', () {
      final st = sampleState(now).raw;
      expect(catPickOn(st, now), isFalse);
      aiOn(st);
      expect(catPickOn(st, now), isTrue);
      expect(catPickAuto(st, now), isFalse);
      st['aiPlusPreviewedKinds'] = {'category': true};
      expect(catPickAuto(st, now), isTrue);
    });
  });

  group('asking', () {
    late List<Map<String, dynamic>> sent;
    late DuitfulState st;
    late AiPlusApi api;

    Future<BuildContext> boot(
      WidgetTester tester, {
      bool previewed = false,
    }) async {
      sent = [];
      st = sampleState(now);
      aiOn(st.raw, previewed: previewed);
      await tester.pumpWidget(
        DuitfulApp(vault: VaultController.unlocked(st), now: now),
      );
      await tester.pumpAndSettle();
      api = AiPlusApi(
        client: MockClient((r) async {
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          sent.add(body);
          final items = (body['input'] as Map)['items'] as List;
          return http.Response(
            jsonEncode({
              'ok': true,
              'result': {
                'picks': [
                  {'id': (items.first as Map)['id'], 'category': 'Food'},
                ],
              },
            }),
            200,
          );
        }),
      );
      return tester.element(find.byType(Scaffold).first);
    }

    testWidgets('a tap shows the preview; only payee words go', (tester) async {
      final ctx = await boot(tester);
      var n = -1;
      catPickAsk(
        ctx,
        state: st,
        api: api,
        texts: [
          'Kedai Contoh RM 12.50',
          'Stesen Minyak',
          '1234',
          'kedai contoh',
        ],
        now: now,
        save: () {},
        tap: true,
      ).then((v) => n = v);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-preview-send')));
      await tester.pumpAndSettle();
      expect(n, 1);
      final input = sent.single['input'] as Map;
      expect(sent.single['task'], 'cat-pick');
      expect(
        [for (final i in input['items'] as List) (i as Map)['text']],
        [catPickKey('Kedai Contoh RM 12.50'), catPickKey('Stesen Minyak')],
      );
      expect(jsonEncode(input).contains('12.50'), isFalse);
      expect((input['categories'] as List).contains('Others'), isFalse);
      expect(catPickFor(st.raw, 'Kedai Contoh'), isNotNull);
      // A miss is remembered too, so it is never asked again.
      expect(catPickAsked(st.raw, 'Stesen Minyak'), isTrue);
    });

    testWidgets('automatic needs the preview first; asked once', (
      tester,
    ) async {
      final ctx = await boot(tester);
      expect(
        await catPickAsk(
          ctx,
          state: st,
          api: api,
          texts: ['Kedai Contoh'],
          now: now,
          save: () {},
        ),
        0,
      );
      expect(sent, isEmpty);
      st.raw['aiPlusPreviewedKinds'] = {'category': true};
      await tester.runAsync(
        () => catPickAsk(
          ctx,
          state: st,
          api: api,
          texts: ['Kedai Contoh'],
          now: now,
          save: () {},
        ),
      );
      await tester.runAsync(
        () => catPickAsk(
          ctx,
          state: st,
          api: api,
          texts: ['kedai contoh'],
          now: now,
          save: () {},
        ),
      );
      expect(sent.length, 1);
    });
  });

  group('bank-alert card', () {
    testWidgets('an Others alert shows the chip; Use sets and learns', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
      addTearDown(tester.view.reset);
      final st = sampleState(now);
      aiOn(st.raw);
      st.raw['catPick'] = {
        catPickKey('KEDAI CONTOH'): {'c': 'Food', 'at': 1},
      };
      st.raw['pendingTxns'] = [
        {
          'id': 'p1',
          'createdAt': now.millisecondsSinceEpoch - 600000,
          'raw': 'RM12.50 charged at KEDAI CONTOH',
          'pkg': 'com.mbb.malaysia.android',
          'amount': 12.5,
          'merchant': 'KEDAI CONTOH',
          'category': 'Others',
          'providerId': 'maybank',
          'providerName': 'Maybank',
          'country': 'MY',
          'currency': 'MYR',
        },
      ];
      await tester.pumpWidget(
        DuitfulApp(vault: VaultController.unlocked(st), now: now),
      );
      await tester.pumpAndSettle();
      final chip = find.byKey(const Key('pending-catpick-p1'));
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      final p = (st.raw['pendingTxns'] as List).first as Map;
      expect(p['category'], 'Food');
      expect(find.byKey(const Key('pending-catpick-p1')), findsNothing);
      expect(
        ((st.raw['voiceLearn'] as Map)[catPickKey('KEDAI CONTOH')]
            as Map)['category'],
        'Food',
      );
    });
  });
}
