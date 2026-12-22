// Tick what you had: one link, friends' ticks come back through the bill's
// mailbox, Done turns them into one request each.
import 'package:duitful/data/coerce.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/split/split_compose.dart';
import 'package:duitful/split/split_core.dart';
import 'package:duitful/split/split_pick.dart';
import 'package:duitful/split/split_relay.dart';
import 'package:duitful/split/split_share_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

const relay = {
  'id': 'AAAAAAAAAAAAAAAA',
  'key': 'BBBBBBBBBBBBBBBBBBBBBB',
  'token': 'TTTTTTTTTTTTTTTTTTTTTT',
};

Json pickBill() => {
  'id': 'bill1',
  'kind': 'split',
  'title': 'Dinner',
  'date': '2026-12-08',
  'total': 30,
  'people': <Json>[],
  'relay': Map<String, dynamic>.from(relay),
  'pick': {
    'items': [
      {'n': 'Nasi lemak', 'p': 12},
      {'n': 'Teh tarik', 'p': 3},
      {'n': 'Mee goreng', 'p': 15},
    ],
    'charges': 0,
    'cm': 'equal',
    'mine': [2],
    'picks': <String, dynamic>{},
    'done': false,
  },
};

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  group('the maths', () {
    test('ticks apply, latest wins, empty takes them out', () {
      final rec = Coercer(now: now).coerceSplitOut(pickBill());
      expect(
        splitPickApply(rec, {
          'k': 'sitikey1',
          'fr': 'Siti',
          'it': [0, 1],
          'at': 5,
        }, nowMs: 9),
        isTrue,
      );
      // An older submission loses.
      expect(
        splitPickApply(rec, {
          'k': 'sitikey1',
          'fr': 'Siti',
          'it': [1],
          'at': 4,
        }, nowMs: 9),
        isFalse,
      );
      // Out-of-range items are dropped.
      splitPickApply(rec, {
        'k': 'rajkey12',
        'fr': 'Raj',
        'it': [1, 7],
        'at': 6,
      }, nowMs: 9);
      final pc = splitPickCompute(rec);
      expect(pc.ticked, 2);
      expect(pc.unclaimed, isEmpty);
      // Siti: nasi lemak 12 + half the teh 1.50; Raj: the other half.
      final by = {for (final p in pc.calc.people) p.name: p.amount};
      expect(by['Siti'], 13.5);
      expect(by['Raj'], 1.5);
      expect(by['You'], 15);
      splitPickApply(rec, {'k': 'rajkey12', 'it': <int>[], 'at': 7}, nowMs: 9);
      expect(splitPickCompute(rec).ticked, 1);
    });

    test('unclaimed items are yours, or shared on request', () {
      final rec = Coercer(now: now).coerceSplitOut(pickBill());
      splitPickApply(rec, {
        'k': 'sitikey1',
        'fr': 'Siti',
        'it': [0],
        'at': 5,
      }, nowMs: 9);
      final mine = splitPickCompute(rec);
      expect(mine.unclaimed, [1]);
      expect(mine.calc.people.first.amount, 18);
      final shared = splitPickCompute(rec, shareUnclaimed: true);
      expect(shared.calc.people[1].amount, 13.5);
    });

    test('start from a draft, finish into requests with their keys', () {
      final st = sampleState(now);
      final b = SplitBook(st, now: now);
      final d = SplitDraft(date: '2026-12-08', method: SplitMethod.item)
        ..title = 'Lunch';
      d.items = [
        DraftItem('i1', name: 'Roti', price: 4, who: [...d.keys]),
        DraftItem('i2', name: 'Kopi', price: 3, who: [kSplitYouKey]),
      ];
      final spends = st.dailyExpenses.length;
      final r = splitPickStart(b, d);
      final rec = r.record!;
      expect(st.dailyExpenses.length, spends + 1, reason: 'you paid it');
      expect((rec['pick'] as Map)['mine'], [1]);
      expect(rec['relay'], isNotNull);
      final text = splitPickText(b, rec);
      expect(text, contains('Tick what you had'));
      expect(
        splitDecodePayload(text.split('#').last.split('~').first)['t'],
        'pick',
      );
      expect(splitPickFinish(b, rec), isNull, reason: 'nobody ticked yet');
      splitPickApply(rec, {
        'k': 'sitikey1',
        'fr': 'Siti',
        'it': [0],
        'at': 5,
      }, nowMs: 9);
      final done = splitPickFinish(b, rec)!;
      expect(done.n, 1);
      final p = SplitBook.peopleOf(rec).single;
      expect(p['name'], 'Siti');
      expect(p['amount'], 4);
      expect(p['pk'], 'sitikey1');
      expect((rec['pick'] as Map)['done'], isTrue);
      expect(relayBox(b, rec)['pk']['dn'], isTrue);
    });

    test('off when split tracking is off', () {
      final st = sampleState(now);
      final b = SplitBook(st, now: now);
      b.split['relayOff'] = true;
      final d = SplitDraft(date: '2026-12-08', method: SplitMethod.item);
      d.items = [DraftItem('i1', name: 'Roti', price: 4)];
      expect(splitPickStart(b, d).refused, contains('split tracking'));
    });
  });

  testWidgets('ticks arrive, Done asks about the rest and sends requests', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 3200 * 3);
    addTearDown(tester.view.reset);
    final events = <String>[];
    final before = splitRelay;
    splitRelay = SplitRelay(
      MockClient((req) async {
        if (req.url.queryParameters['op'] == 'get') {
          return http.Response(
            '{"events":[${events.map((e) => '"$e"').join(',')}]}',
            200,
          );
        }
        return http.Response('{"ok":true}', 200);
      }),
    );
    addTearDown(() => splitRelay = before);
    final shared = <String>[];
    textSharer = (text, subject) async {
      shared.add(text);
      return true;
    };
    final st = sampleState(now);
    st.raw['split'] = <String, dynamic>{
      'me': 'Aina',
      'out': [pickBill()],
    };
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: now),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tab-debts')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('debts-side-lent')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('split-pick-bill1')), findsOneWidget);
    expect(find.textContaining('Waiting for ticks'), findsOneWidget);

    await tapKey(tester, 'split-pick-share-bill1');
    expect(shared.single, startsWith('Aina paid for Dinner'));
    expect(shared.single, contains('~AAAAAAAAAAAAAAAA'));

    await tester.runAsync(() async {
      events.add(
        await relaySeal(Map<String, dynamic>.from(relay), 'event', {
          't': 'pick',
          'e': 'evtpick1',
          'k': 'sitikey1',
          'fr': 'Siti',
          'it': [0],
          'at': 1765000000000,
        }),
      );
    });
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('split-pick-refresh-bill1')));
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('1 person has ticked'), findsOneWidget);
    expect(find.textContaining('1 item unclaimed'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('split-pick-done-bill1')));
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('nobody ticked'), findsOneWidget);
    // The Done flow started in real async (the relay poll), so its answer
    // resumes there too.
    await tester.runAsync(() async {
      await tester.tap(find.text('Everyone shares'));
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('split-share-sheet')), findsOneWidget);
    final rec = (st.raw['split']['out'] as List).first as Map;
    final siti = (rec['people'] as List).single as Map;
    expect(siti['name'], 'Siti');
    expect(siti['amount'], 13.5);
    expect(siti['pk'], 'sitikey1');
  });

  testWidgets('by item, "Let everyone tick their own" sends one link', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 3200 * 3);
    addTearDown(tester.view.reset);
    final shared = <String>[];
    textSharer = (text, subject) async {
      shared.add(text);
      return true;
    };
    final st = sampleState(now);
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: now),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tab-debts')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('debts-side-lent')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'split-compose');
    await tapKey(tester, 'split-method-item');
    await tester.enterText(find.byKey(const Key('split-title')), 'Supper');
    await tapKey(tester, 'split-next');
    expect(find.byKey(const Key('split-pick-start')), findsNothing);
    await tapKey(tester, 'split-item-add');
    await tester.enterText(find.byKey(const Key('split-item-price-0')), '8');
    await tester.pumpAndSettle();
    await tapKey(tester, 'split-pick-start');
    expect(find.byKey(const Key('split-sheet')), findsNothing);
    expect(shared.single, contains('Tick what you had'));
    expect(
      find.byKey(
        Key('split-pick-${(st.raw['split']['out'] as List).last['id']}'),
      ),
      findsOneWidget,
    );
  });
}
