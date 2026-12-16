// Recurring splits (split-recurring.js): shares in sen, sending a month,
// skip / end, plan versions, the who-paid grid, the Home window.
import 'package:duitful/data/sample.dart';
import 'package:duitful/split/split_core.dart';
import 'package:duitful/split/split_recurring.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 12, 10, 9);

RsBook book([DateTime? at]) =>
    RsBook(SplitBook(sampleState(at ?? now), now: at ?? now));

RsInput rent({String mode = 'equal'}) => RsInput(
  name: 'Rent',
  total: 1000,
  dueDay: 5,
  mode: mode,
  from: '2026-12',
  people: [
    RsPersonInput(name: 'Siti', w: 1.5, a: 300),
    RsPersonInput(name: 'Raj', w: 1, a: 300),
  ],
);

void main() {
  test('shares: leftover sen stay with you; weights; fixed', () {
    final r = book();
    final rs = r.save(rent()).rs!;
    final eq = rsShares(r.planFor(rs, '2026-12'), 100);
    expect([for (final o in eq.others) o.a], [33.33, 33.33]);
    expect(eq.mine, 33.34);
    final w = book();
    final ws = w.save(rent(mode: 'weight')).rs!;
    // You ×1, Siti ×1.5, Raj ×1 of RM 1,000.
    final sh = rsShares(w.planFor(ws, '2026-12'), 1000);
    expect([for (final o in sh.others) o.a], [428.57, 285.71]);
    expect(sh.mine, 285.72);
    final f = book();
    final fs = f.save(rent(mode: 'fixed')).rs!;
    expect(rsShares(f.planFor(fs, '2026-12'), 1000).mine, 400);
    expect(rsShares(f.planFor(fs, '2026-12'), 500).over, isTrue);
  });

  test('save refuses what the web refuses', () {
    final r = book();
    expect(r.save(RsInput(from: '2026-12')).error, 'name');
    expect(r.save(RsInput(name: 'Rent', from: '2026-12')).error, 'people');
    expect(
      r.save(rent()..total = 0).error,
      'amount',
      reason: 'a fixed amount needs a total',
    );
    expect(r.save(rent()..endMonth = '2026-11').error, 'end');
    expect(r.save(rent()).error, isNull);
    expect(r.save(rent()).error, 'limit', reason: 'Free runs one');
    expect(r.save(rent()..pro = true).error, isNull);
  });

  test('send books only your share and makes one request', () {
    final r = book();
    final rs = r.save(rent()).rs!;
    final res = r.send('${rs['id']}', '2026-12');
    expect(res.error, isNull);
    final rec = res.rec!;
    expect(rec['title'], 'Rent · Dec');
    expect(rec['dueDate'], '2026-12-05');
    expect(
      [for (final p in SplitBook.peopleOf(rec)) p['amount']],
      [333.33, 333.33],
    );
    expect(res.expense!['amount'], 333.34);
    expect(res.expense!['repeatNext'], false);
    expect(res.expense!['splitRecurringId'], rs['id']);
    expect(rec['expenseId'], res.expense!['id']);
    expect(r.b.recurringMonthOf('${rec['id']}')?.month, '2026-12');
    expect(r.send('${rs['id']}', '2026-12').error, 'done');
  });

  test('a changing amount needs this month\'s figure', () {
    final r = book();
    final rs = r
        .save(
          rent()
            ..variable = true
            ..total = 0,
        )
        .rs!;
    expect(r.send('${rs['id']}', '2026-12').error, 'amount');
    expect(r.send('${rs['id']}', '2026-12', total: 90).rec!['total'], 90);
    expect(r.lastTotal(rs, '2027-01'), 90);
  });

  test('Home window: the first month at once, later ones 7 days ahead', () {
    final r = book();
    final rs = r.save(rent()).rs!;
    expect(r.dueMonth(rs), '2026-12');
    r.send('${rs['id']}', '2026-12');
    // Jan's due date is the 5th: it opens on 29 Dec.
    expect(r.dueMonth(rs), '');
    final later = RsBook(SplitBook(r.b.s, now: DateTime(2026, 12, 29)));
    expect(later.dueMonth(rs), '2027-01');
    expect(later.skip('${rs['id']}', '2027-01'), isTrue);
    expect(later.dueMonth(rs), '');
    expect(later.unskip('${rs['id']}', '2027-01'), isTrue);
    later.setPaused('${rs['id']}', true);
    expect(later.dueMonth(rs), '');
  });

  test('the grid: waiting, paid, late; end and edit keep the past', () {
    final r = book();
    final rs = r.save(rent()).rs!;
    final rec = r.send('${rs['id']}', '2026-12').rec!;
    final cols = r.gridPeople(rs, r.gridMonths(rs));
    expect([for (final c in cols) c.name], ['Siti', 'Raj']);
    expect(r.cellFor(rs, '2026-12', cols[0].pid).k, 'late');
    expect(r.cellFor(rs, '2026-12', cols[0].pid).days, 5);
    SplitBook.peopleOf(rec).first['status'] = 'settled';
    expect(r.cellFor(rs, '2026-12', cols[0].pid).k, 'paid');

    // A raise from January keeps December's figures.
    final edit = rent()
      ..id = '${rs['id']}'
      ..total = 1200
      ..from = '2027-01';
    expect(r.save(edit).error, isNull);
    expect(r.planFor(rs, '2026-12')['total'], 1000);
    expect(r.planFor(rs, '2027-01')['total'], 1200);
    expect(r.fromChoices(rs).first, '2027-01');

    r.end('${rs['id']}');
    expect(rs['endMonth'], '2026-12');
    // Ended by hand (rsEnded): no new months; the past stays.
    expect(r.ended(rs), isTrue);
    expect(r.dueMonth(rs), '');
    expect(r.statusLine(rs), contains('due on the 5'));
  });

  test('reminders: 9am on the due day of a month not sent', () {
    final r = book(DateTime(2026, 12, 1));
    r.save(rent());
    final list = r.reminders();
    expect(list.first.at, DateTime(2026, 12, 5, 9));
    expect(list.first.title, 'Rent · Dec — due today');
    expect(list.first.body, 'Send 2 requests in Duitful');
  });
}
