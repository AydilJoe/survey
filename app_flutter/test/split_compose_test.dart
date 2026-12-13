import 'dart:math';

import 'package:duitful/data/state.dart';
import 'package:duitful/split/split_compose.dart';
import 'package:duitful/split/split_core.dart';
import 'package:flutter_test/flutter_test.dart';

SplitBook book() => SplitBook(
  DuitfulState.coerce({}),
  now: DateTime(2026, 12, 13, 10),
  random: Random(3),
);

void main() {
  test('by item matches split.js to the sen, SST and service shown', () {
    // Expected figures from app/split.js splitComputeItems.
    final calc = splitComputeItems(
      people: [
        (key: 'you', name: 'You'),
        (key: 'a', name: 'Siti'),
        (key: 'b', name: 'Ah Kow'),
      ],
      items: [
        DraftItem('i1', name: 'Tomyam', price: 18.5, who: ['you', 'a', 'b']),
        DraftItem('i2', name: 'Ayam goreng', price: 12, who: ['a']),
        DraftItem('i3', name: 'Teh ais', price: 3.2),
      ],
      charges: 4.07,
      proportional: true,
      sst: 2.01,
      service: 1.5,
    );
    expect(calc.total, 37.77);
    expect([for (final p in calc.people) p.amount], [10.53, 20.35, 6.89]);
    expect(
      calc.people[1].note,
      '⅓ Tomyam 6.17 · Ayam goreng 12.00 · SST 1.08 · service 0.80 · charges 0.30',
    );
    expect(calc.people[0].note, contains('Teh ais 3.20'));
    expect(calc.people[2].sst, 0.36);

    final even = splitComputeItems(
      people: [(key: 'you', name: 'You'), (key: 'a', name: 'A')],
      items: [
        DraftItem('x', name: 'X', price: 10, who: ['you', 'a']),
      ],
      charges: 1.01,
    );
    expect([for (final p in even.people) p.amount], [5.51, 5.5]);
    expect(even.people[1].note, '½ X 5.00 · charges 0.50');
  });

  test('equal split re-divides among everyone plus you', () {
    final d = SplitDraft(date: '2026-12-13', total: 94);
    d.people.addAll([d.newPerson(), d.newPerson()]);
    d.applyAutoEqual();
    expect(d.people.map((p) => p.amount), [23.5, 23.5, 23.5]);
    expect(d.share().yours, 23.5);
  });

  test('save a split books the whole bill and one request each', () {
    final b = book();
    final d = SplitDraft(date: '2026-12-13', total: 60, category: 'Food')
      ..title = 'Dinner';
    d.people.add(d.newPerson());
    d.people[0].name = 'Siti';
    d.people[1].name = 'Raj';
    d.applyAutoEqual();
    final res = splitSaveDraft(b, d, random: Random(1)) as SplitSaved;
    expect(SplitBook.peopleOf(res.record).map((p) => p['amount']), [20, 20]);
    expect(res.paid!['amount'], 60);
    expect(res.record['expenseId'], res.paid!['id']);
    expect(b.s.dailyExpenses, hasLength(1));
    expect(res.toast, contains('added to your spending'));
    expect(b.totals().owedToYou, 40);
  });

  test('refuses a nameless person and a zero share', () {
    final b = book();
    final d = SplitDraft(date: '2026-12-13', total: 30);
    d.people[0].amount = 10;
    expect(splitSaveDraft(b, d), isA<SplitSaveRefused>());
    d.people[0]
      ..name = 'Siti'
      ..amount = 0;
    expect(
      (splitSaveDraft(b, d) as SplitSaveRefused).message,
      'Every person needs an amount above zero.',
    );
  });

  test('a loan logs the money that left you, a request does not', () {
    final b = book();
    final d = SplitDraft(mode: SplitMode.loan, date: '2026-12-13');
    d.people[0]
      ..name = 'Ali'
      ..amount = 200;
    final res = splitSaveDraft(b, d) as SplitSaved;
    expect(res.record['kind'], 'loan');
    expect(res.record['title'], 'Money lent');
    expect(res.lent!['category'], 'Money lent');
    expect(res.lent!['note'], 'Lent Ali');
    final r = SplitDraft(mode: SplitMode.request, date: '2026-12-13')
      ..title = 'Concert ticket';
    r.people[0]
      ..name = 'Mei'
      ..amount = 150;
    final res2 = splitSaveDraft(b, r) as SplitSaved;
    expect(res2.paid, isNull);
    expect(b.s.dailyExpenses, hasLength(1));
  });

  test('by item saves only the people who owe, with their breakdown', () {
    final b = book();
    final d = SplitDraft(method: SplitMethod.item, date: '2026-12-13');
    d.people[0].name = 'Siti';
    final ghost = d.newPerson()..name = 'Nobody';
    d.people.add(ghost);
    d.items = [
      DraftItem('i1', name: 'Laksa', price: 12, who: ['you', d.people[0].key]),
      DraftItem('i2', name: 'Kopi', price: 3, who: ['you']),
    ];
    final res = splitSaveDraft(b, d) as SplitSaved;
    final people = SplitBook.peopleOf(res.record);
    expect(people, hasLength(1));
    expect(people[0]['amount'], 6);
    expect(people[0]['note'], '½ Laksa 6.00');
    expect(res.record['total'], 15);
  });

  test('switching to a request parks the crowd and brings it back', () {
    final d = SplitDraft(date: '2026-12-13', total: 150);
    d.people.add(d.newPerson());
    d.setMode(SplitMode.request);
    expect(d.people, hasLength(1));
    d.setMode(SplitMode.split);
    expect(d.people, hasLength(2));
    expect(d.total, 150);
  });

  test('the once-only name box turns DuitNow on', () {
    final b = book();
    final d = SplitDraft(date: '2026-12-13')
      ..me = 'Dil'
      ..duitnow = '0123456789';
    splitSaveMeOnce(b, d);
    expect(b.me, 'Dil');
    expect(b.payToEnabled, isTrue);
    expect(b.payTo.single['label'], 'DuitNow');
  });
}
