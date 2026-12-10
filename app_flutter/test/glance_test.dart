import 'package:duitful/data/glance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final glance = HomeGlance.sample(DateTime(2026, 12, 10, 9));

  test('balance is income minus bills and spending', () {
    expect(glance.balanceSen, 520000 - 185000 - 124350);
    expect(glance.daysInMonth, 31);
    expect(glance.daysLeft, 22); // today included
    expect(glance.perDaySen, glance.balanceSen ~/ 22);
    expect(glance.todaySen, 2530);
  });

  test('Upcoming shows three: coming up first, then late, in date order', () {
    const late = UpcomingItem(
      name: 'TNB',
      kind: UpcomingKind.bill,
      sen: 1,
      delta: -2,
    );
    const today = UpcomingItem(
      name: 'Unifi',
      kind: UpcomingKind.bill,
      sen: 1,
      delta: 0,
    );
    const soon = UpcomingItem(
      name: 'PTPTN',
      kind: UpcomingKind.debt,
      sen: 1,
      delta: 2,
    );
    // Two coming up: the late one fills the third place and sorts first.
    expect(pickUpcoming([soon, late, today]), [late, today, soon]);
    // Three coming up: the late one waits.
    const pay = UpcomingItem(
      name: 'Salary',
      kind: UpcomingKind.income,
      sen: 1,
      delta: 1,
    );
    expect(pickUpcoming([late, today, pay, soon]), [today, pay, soon]);
  });

  test('day chips read like the web app', () {
    String label(int d) => UpcomingItem(
      name: 'x',
      kind: UpcomingKind.bill,
      sen: 1,
      delta: d,
    ).dayLabel;
    expect(
      [label(-1), label(0), label(1), label(4)],
      ['Late', 'Today', 'Tmrw', '4d'],
    );
  });

  test('a month with no money in does not divide by zero', () {
    final empty = HomeGlance(
      today: DateTime(2026, 2, 28),
      incomeSen: 0,
      billsSen: 0,
      spentSen: 500,
      debtSen: 0,
      debtCount: 0,
      debtFree: DateTime(2026, 2),
      todayEntries: const [],
      upcoming: const [],
    );
    expect(empty.spentShare, 0);
    expect(empty.perDaySen, 0);
    expect(empty.daysLeft, 1);
  });
}
