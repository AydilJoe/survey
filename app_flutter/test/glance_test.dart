import 'package:duitful/data/glance.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:flutter_test/flutter_test.dart';

Upcoming item(
  String name,
  int delta, [
  UpcomingKind kind = UpcomingKind.bill,
]) => Upcoming(kind: kind, id: name, name: name, amount: 1, delta: delta);

void main() {
  final now = DateTime(2026, 12, 10, 9);
  final glance = HomeGlance.fromState(sampleState(now), now);

  test('the sample vault gives the web app\'s Home figures', () {
    // test/golden/sample.web.json: net 2716.55, out 2483.45.
    expect(glance.balanceSen, 271655);
    expect(glance.outSen, 248345);
    expect(glance.incomeSen, 520000);
    expect(glance.daysInMonth, 31);
    expect(glance.daysLeft, 22); // today included
    expect(glance.perDaySen, (271655 / 22).round());
    expect(glance.todaySen, 2530);
    expect(glance.debtSen, 1822000);
    expect(glance.debtCount, 3);
  });

  test('Upcoming shows three: coming up first, then late, in date order', () {
    final late = item('TNB', -2);
    final today = item('Unifi', 0);
    final soon = item('PTPTN', 2, UpcomingKind.debt);
    // Two coming up: the late one fills the third place and keeps its order.
    expect(pickUpcoming([late, today, soon]), [late, today, soon]);
    // Three coming up: the late one waits.
    final pay = item('Salary', 1, UpcomingKind.income);
    expect(pickUpcoming([late, today, pay, soon]), [today, pay, soon]);
  });

  test('day chips read like the web app', () {
    String label(int d) => item('x', d).dayLabel;
    expect(
      [label(-1), label(0), label(1), label(4)],
      ['Late', 'Today', 'Tmrw', '4d'],
    );
  });

  test('the sample\'s Upcoming: Unifi today, pay tomorrow, PTPTN in 3d', () {
    expect(glance.upcomingShown.map((u) => (u.name, u.dayLabel)), [
      ('Unifi', 'Today'),
      ('Salary', 'Tmrw'),
      ('PTPTN', '3d'),
    ]);
    expect(glance.upcomingMore, 0);
  });

  test('the debt line names the plan and the next payment', () {
    expect(glance.debtMeta, startsWith('3 debts · debt-free by '));
    expect(glance.debtMeta, endsWith(' · next: PTPTN in 3 days'));
  });

  test('a month with no money in does not divide by zero', () {
    final day = DateTime(2026, 2, 28, 12);
    final empty = HomeGlance.fromState(
      DuitfulState.coerce({
        'dailyExpenses': [
          {'id': 'a', 'date': '2026-02-28', 'kind': 'expense', 'amount': 5},
        ],
      }, now: day),
      day,
    );
    expect(empty.hasIncome, isFalse);
    expect(empty.spentShare, 1); // the bar shows the month gone
    expect(empty.perDaySen, 0);
    expect(empty.daysLeft, 1);
    expect(empty.balanceSen, -500);
    expect(empty.over, isFalse);
    expect(empty.debtMeta, '');
  });

  test('reminders switched off hide Upcoming', () {
    final s = sampleState(now);
    s.raw['reminders'] = {'enabled': false};
    final g = HomeGlance.fromState(s, now);
    expect(g.upcomingShown, isEmpty);
    expect(g.upcomingMore, 0);
  });
}
