import 'dart:math';

import 'package:duitful/data/state.dart';
import 'package:duitful/split/split_core.dart';
import 'package:flutter_test/flutter_test.dart';

// Codes made by app/split.js (splitEncodePayload) and a DFS1 link deflated
// by node's zlib, so the formats stay byte-compatible.
const webReq =
    'DFS2.ch9hYmMtMTIzH05hc2kgbGVtYWsg8J-Nmx8xeTYfMXRhH0FsaR8xeXAfwr0gdGVoHx9EdWl0Tm93HjAxMjMfQmFuax45OR9zZw';
const webPaid = 'DFS2.cB94MR9MdW5jaB8xcDAfcnMfH216';
const webDfs1 =
    'DFS1.FcgxCoAwDEDRu_w5lSTFJZfwDEIcCoWiFBfx7uIb38NNmDAJruNEaEkwehrCbARbT4R_XX0tWotWhJ0wX-r7AQ';

DuitfulState fresh() => DuitfulState.coerce({});

SplitBook book(DuitfulState s) =>
    SplitBook(s, now: DateTime(2026, 12, 13, 10), random: Random(7));

Json addBill(
  SplitBook b, {
  String due = '',
  List<double> owed = const [20, 15],
}) {
  final rec = <String, dynamic>{
    'id': 'bill1',
    'kind': 'split',
    'title': 'Dinner',
    'date': '2026-12-10',
    'note': '',
    'total': 50.0,
    'dueDate': due,
    'expenseId': '',
    'people': [
      for (var i = 0; i < owed.length; i++)
        {
          'id': 'p$i',
          'name': i == 0 ? 'Siti Aminah' : 'Ah Kow',
          'amount': owed[i],
          'note': '',
          'status': 'open',
          'settledDate': '',
          'repayments': <Json>[],
          'pk': '',
        },
    ],
    'relay': null,
    'pick': null,
  };
  b.outList.add(rec);
  return rec;
}

void main() {
  test('encodes a request exactly as split.js does', () {
    final code = splitEncodePayload({
      'v': 1,
      't': 'req',
      'id': 'abc-123',
      'ti': 'Nasi lemak 🍛',
      'd': '2026-12-01',
      'a': 23.5,
      'fr': 'Ali',
      'dd': '2026-12-20',
      'n': '½ teh',
      'pay': [
        ['DuitNow', '0123'],
        ['Bank', '99'],
      ],
    });
    expect(code, webReq);
    expect(
      splitEncodePayload({
        'v': 1,
        't': 'paid',
        'id': 'x1',
        'ti': 'Lunch',
        'd': '2026-01-05',
        'a': 10,
      }),
      webPaid,
    );
  });

  test('decodes DFS2, DFS1 and the relay tail', () {
    final o = splitDecodePayload(
      '$webReq~AAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBB',
    );
    expect(o['t'], 'req');
    expect(o['ti'], 'Nasi lemak 🍛');
    expect(o['a'], 23.5);
    expect(o['dd'], '2026-12-20');
    expect(o['pay'], [
      ['DuitNow', '0123'],
      ['Bank', '99'],
    ]);
    expect(o['relay'], {
      'id': 'AAAAAAAAAAAAAAAA',
      'key': 'BBBBBBBBBBBBBBBBBBBBBB',
    });
    final old = splitDecodePayload(webDfs1);
    expect(old['ti'], 'Old');
    expect(old['a'], 12.3);
  });

  test('refuses damaged, foreign and future codes', () {
    Matcher code(String c) =>
        throwsA(isA<SplitError>().having((e) => e.code, 'code', c));
    expect(() => splitDecodePayload('hello'), code('not-duitful'));
    expect(() => splitDecodePayload('DFS3.abc'), code('version'));
    // One character changed: the check catches it.
    final bad = webReq.replaceFirst('YmMt', 'YmNt');
    expect(() => splitDecodePayload(bad), code('damaged'));
    final sgd = splitEncodePayload({
      't': 'req',
      'id': 'z',
      'ti': 'x',
      'd': '2026-01-01',
      'a': 1,
      'c': 'SGD',
    });
    expect(() => splitDecodePayload(sgd), code('currency'));
  });

  test('ingests a request once and refuses your own', () {
    final s = fresh();
    final b = book(s);
    final first = b.ingestCode(splitShareLink(webReq).split('#').last);
    expect(first, isA<SplitIngestedRequest>());
    final rec = (first as SplitIngestedRequest).record;
    expect(rec['from'], 'Ali');
    expect(rec['amount'], 23.5);
    expect(rec['pay'], hasLength(2));
    expect(b.names, ['Ali']);
    final again = b.ingestCode(webReq) as SplitIngestedRequest;
    expect(again.duplicate, isTrue);
    expect(b.inList, hasLength(1));

    addBill(b);
    final own = splitEncodePayload(
      b.requestPayload(b.outList[0], b.outList[0]['people'][0]),
    );
    expect(
      () => b.ingestCode(own),
      throwsA(isA<SplitError>().having((e) => e.code, 'code', 'own')),
    );
  });

  test('request payload carries what is left and pay rows only when on', () {
    final s = fresh();
    final b = book(s);
    final rec = addBill(b);
    b.split['me'] = 'Dil';
    b.split['payTo'] = [
      {'label': 'DuitNow', 'value': '0123'},
    ];
    final p = rec['people'][0] as Json;
    b.recordRepayment('p0', 5, '2026-12-11');
    var pl = b.requestPayload(rec, p);
    expect(pl['a'], 15);
    expect(pl['fr'], 'Dil');
    expect(pl.containsKey('pay'), isFalse);
    b.split['payToEnabled'] = true;
    pl = b.requestPayload(rec, p);
    expect(pl['pay'], [
      ['DuitNow', '0123'],
    ]);
  });

  test('a repayment books income and settles at zero', () {
    final s = fresh();
    final b = book(s);
    addBill(b);
    final r1 = b.recordRepayment('p0', 50, '2026-12-12')!;
    expect(r1.amount, 20); // capped at what was owed
    expect(r1.settled, isTrue);
    expect(s.income.single['category'], 'Split repayment');
    expect(s.income.single['repeatNext'], false);
    expect(s.income.single['splitPersonId'], 'p0');
    expect(b.totals().owedToYou, 15);
    // A rounded transfer closes a sub-RM 1 remainder without booking it.
    final r2 = b.settleFromPayment('p1', 14.5, '2026-12-12')!;
    expect(r2.settled, isTrue);
    expect(r2.writtenOff, 0.5);
    expect(s.income.last['amount'], 14.5);
  });

  test('a receipt becomes a claim, never a settlement', () {
    final s = fresh();
    final b = book(s);
    addBill(b);
    final code = splitEncodePayload({
      't': 'paid',
      'id': 'p0',
      'ti': 'Dinner',
      'd': '2026-12-12',
      'a': 20,
      'fr': 'Siti',
    });
    final res = b.ingestCode(code) as SplitIngestedPaid;
    expect(res.claim!.amount, 20);
    expect(res.claim!.from, 'Siti');
    expect(s.income, isEmpty);
    b.recordRepayment('p0', 20, '2026-12-12');
    expect((b.ingestCode(code) as SplitIngestedPaid).duplicate, isTrue);
    expect(
      () => b.ingestCode(
        splitEncodePayload({
          't': 'paid',
          'id': 'nope',
          'ti': 'x',
          'd': '2026-12-12',
          'a': 1,
        }),
      ),
      throwsA(isA<SplitError>().having((e) => e.code, 'code', 'paid-unknown')),
    );
  });

  test('upcoming: due soon, overdue and quietly stale', () {
    final s = fresh();
    final b = book(s);
    final rec = addBill(b, due: '2026-12-15', owed: [10]);
    expect(b.upcoming(3).single.delta, 2);
    rec['dueDate'] = '2026-12-01';
    expect(b.upcoming(3).single.overdueDays, 12);
    rec['dueDate'] = '';
    rec['date'] = '2026-11-20';
    expect(b.upcoming(3).single.stale, isTrue);
    s.raw['reminders'] = {'splitOverdue': false};
    expect(b.upcoming(3), isEmpty);
  });

  test('match: exact, near, by name, ambiguous', () {
    final list = [
      {'personId': 'a', 'name': 'Siti Aminah', 'remaining': 20.0, 'month': ''},
      {'personId': 'b', 'name': 'Ah Kow', 'remaining': 20.0, 'month': ''},
      {'personId': 'c', 'name': 'Raj', 'remaining': 33.0, 'month': ''},
    ];
    expect(SplitBook.matchIncoming(33, list).status, 'exact');
    expect(SplitBook.matchIncoming(32.5, list).status, 'near');
    final named = SplitBook.matchIncoming(20, list, sender: 'SITI AMINAH BT X');
    expect(named.matches.single['personId'], 'a');
    expect(SplitBook.matchIncoming(20, list).status, 'ambiguous');
    expect(SplitBook.matchIncoming(5, list).status, 'none');
    expect(SplitBook.matchIncoming(33, list, currency: 'SGD').status, 'none');
  });

  test('settling a request you owe can log the spend', () {
    final s = fresh();
    final b = book(s);
    final rec = (b.ingestCode(webReq) as SplitIngestedRequest).record;
    final res = b.settleIncoming('${rec['id']}', logExpense: true)!;
    expect(res.expense!['amount'], 23.5);
    expect(res.expense!['note'], 'Paid Ali · Nasi lemak 🍛');
    expect(rec['status'], 'settled');
    expect(b.totals().youOwe, 0);
  });
}
