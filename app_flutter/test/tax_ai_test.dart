// Kira AI+ tax relief finder (tax-match, web 1.108.0 batch A (4)). Only a
// spend's own words go out, never an amount; the answer must be one of that
// year's relief names; nothing is claimed without Yes. Made-up spends only.
import 'dart:convert';

import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/pro/ai_plus.dart';
import 'package:duitful/tax/tax_ai.dart';
import 'package:duitful/tax/tax_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 11, 12);

Json sample({bool ai = true, bool previewed = true}) => {
  'dailyExpenses': [
    {
      'id': 'e1',
      'date': '2026-11-02',
      'amount': 88,
      'kind': 'expense',
      'category': 'Others',
      'note': 'Kedai contoh ubat',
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
      'date': '2026-12-01',
      'amount': 50,
      'kind': 'expense',
      'category': 'Shopping',
      'note': 'Buku sekolah',
    },
  ],
  'guideSeen': true,
  'tax': <String, dynamic>{
    'enabled': true,
    'reviews': <String, dynamic>{'2026-nov': 1},
  },
  if (ai) ...{
    'aiSub': {
      'active': true,
      'expiresAt': now.millisecondsSinceEpoch + 864e5 * 20,
      'subToken': 'tok-1',
      'periodKey': '2026-12',
      'textLimit': 1000,
      'textUsed': 60,
    },
    'aiPlusEnabled': true,
    if (previewed) 'aiPlusPreviewedKinds': {'tax': true},
  },
};

AiPlusApi mockApi(List<Json> sent, Json Function(Json input) answer) =>
    AiPlusApi(
      client: MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final input = (body['input'] as Map).cast<String, dynamic>();
        sent.add(input);
        return http.Response(
          jsonEncode({'ok': true, 'result': answer(input)}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

void main() {
  group('candidates and checks', () {
    test('keyword misses only, newest first, no amounts in the text', () {
      final st = DuitfulState.coerce(sample(), now: now).raw;
      final rules = taxRulesFor(st);
      final list = taxAiCandidates(rules, st, now);
      // Buku sekolah is a keyword match; Petrol and the medicine shop are not.
      expect(list.map((e) => e['id']), ['e2', 'e1']);
      expect(taxAiCloudOn(rules, st, now), isTrue);
      expect(
        taxAiCloudOn(
          rules,
          DuitfulState.coerce(sample(ai: false), now: now).raw,
          now,
        ),
        isFalse,
      );
    });

    test('only sent ids, once each, a listed relief or none', () {
      final input = {
        'items': [
          {'id': 'e1', 'text': 'a'},
          {'id': 'e2', 'text': 'b'},
        ],
        'choices': ['Medical, clinic, pharmacy, dental', 'Sports and gym'],
      };
      expect(
        taxMatchCheck({
          'matches': [
            {'id': 'e1', 'relief': 'medical, clinic, pharmacy, dental'},
            {'id': 'e1', 'relief': 'Sports and gym'},
            {'id': 'e2', 'relief': 'Lottery'},
            {'id': 'e9', 'relief': 'Sports and gym'},
          ],
        }, input),
        {
          'matches': [
            {'id': 'e1', 'relief': 'Medical, clinic, pharmacy, dental'},
            {'id': 'e2', 'relief': ''},
          ],
        },
      );
      expect(taxMatchCheck({'matches': 'x'}, input), isNull);
    });
  });

  testWidgets('a match is cached and shows as Suggested by Kira AI+', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 2400 * 3);
    addTearDown(tester.view.reset);
    final sent = <Json>[];
    final api = mockApi(sent, (input) {
      return {
        'matches': [
          for (final it in input['items'] as List<dynamic>)
            {
              'id': (it as Map)['id'],
              'relief': it['id'] == 'e1'
                  ? 'Medical, clinic, pharmacy, dental'
                  : '',
            },
        ],
      };
    });
    final keep = taxAiApi;
    taxAiApi = () => api;
    addTearDown(() => taxAiApi = keep);
    final st = DuitfulState.coerce(sample(), now: now);
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: now),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-tax')));
    await tester.pumpAndSettle();

    expect(sent, hasLength(1));
    final text = jsonEncode(sent.single);
    expect(text, isNot(contains('88')));
    expect(text, contains('Kedai contoh ubat (category: Others)'));
    final m = (st.raw['tax'] as Map)['aiMatch'] as Map;
    expect(m['e1'], {
      'r': 'medical',
      'k': 'kedai contoh ubat|others',
      's': 'cloud',
    });
    expect(m['e2']['r'], '');
    expect(find.text('Suggested by Kira AI+'), findsWidgets);
    // Nothing claimed without Yes.
    expect((st.raw['tax'] as Map)['claims'] ?? const [], isEmpty);

    // Asked once: opening again sends nothing new.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-tax')));
    await tester.pumpAndSettle();
    expect(sent, hasLength(1));
  });

  testWidgets('before the preview nothing is sent on its own', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 2400 * 3);
    addTearDown(tester.view.reset);
    final sent = <Json>[];
    final keep = taxAiApi;
    taxAiApi = () => mockApi(sent, (_) => {'matches': []});
    addTearDown(() => taxAiApi = keep);
    final st = DuitfulState.coerce(sample(previewed: false), now: now);
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: now),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-tax')));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
  });
}
