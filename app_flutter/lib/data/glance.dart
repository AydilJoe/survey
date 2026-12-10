/// What Home shows, and fake figures for the static first build.
///
/// Amounts are whole sen. The maths mirrors the web app's Home: the balance
/// is income minus the month's bills and minimum debt payments minus what
/// was spent; the per-day figure spreads it over the days left, today
/// included.
library;

enum UpcomingKind { bill, debt, income, split }

class TodayEntry {
  const TodayEntry({
    required this.note,
    required this.category,
    required this.sen,
  });

  final String note;
  final String category;
  final int sen;
}

class UpcomingItem {
  const UpcomingItem({
    required this.name,
    required this.kind,
    required this.sen,
    required this.delta,
  });

  final String name;
  final UpcomingKind kind;
  final int sen;

  /// Days from today: 0 today, 1 tomorrow, negative is late.
  final int delta;

  bool get incoming =>
      kind == UpcomingKind.income || kind == UpcomingKind.split;

  /// The day chip, as `renderUpcoming` labels it.
  String get dayLabel => delta < 0
      ? 'Late'
      : delta == 0
      ? 'Today'
      : delta == 1
      ? 'Tmrw'
      : '${delta}d';

  String get sub => switch (kind) {
    UpcomingKind.debt => 'Min payment',
    UpcomingKind.income => 'Expected pay',
    UpcomingKind.split => 'Owed to you',
    UpcomingKind.bill => 'Bill due',
  };
}

/// Home shows three at most: what is coming up first, then what is late, in
/// date order (`UPCOMING_HOME_MAX` and the pick in `renderUpcoming`).
const int upcomingHomeMax = 3;

List<UpcomingItem> pickUpcoming(List<UpcomingItem> all) {
  final sorted = [...all]..sort((a, b) => a.delta.compareTo(b.delta));
  final pick = {
    ...sorted.where((i) => i.delta >= 0),
    ...sorted.where((i) => i.delta < 0),
  }.take(upcomingHomeMax).toSet();
  return sorted.where(pick.contains).toList();
}

class HomeGlance {
  const HomeGlance({
    required this.today,
    required this.incomeSen,
    required this.billsSen,
    required this.spentSen,
    required this.debtSen,
    required this.debtCount,
    required this.debtFree,
    required this.todayEntries,
    required this.upcoming,
    this.upcomingDays = 3,
  });

  final DateTime today;
  final int incomeSen;

  /// Monthly bills plus minimum debt payments.
  final int billsSen;

  /// Spent day to day this month.
  final int spentSen;
  final int debtSen;
  final int debtCount;
  final DateTime debtFree;
  final List<TodayEntry> todayEntries;
  final List<UpcomingItem> upcoming;
  final int upcomingDays;

  int get outSen => billsSen + spentSen;
  int get balanceSen => incomeSen - outSen;
  int get daysInMonth => DateTime(today.year, today.month + 1, 0).day;
  int get daysLeft => daysInMonth - today.day + 1;
  int get perDaySen => balanceSen <= 0 ? 0 : balanceSen ~/ daysLeft;
  int get todaySen => todayEntries.fold(0, (s, e) => s + e.sen);

  /// Share of income already gone. Above 1 means overspent.
  double get spentShare => incomeSen <= 0 ? 0 : outSen / incomeSen;

  List<UpcomingItem> get upcomingShown => pickUpcoming(upcoming);
  int get upcomingMore => upcoming.length - upcomingShown.length;

  /// Fake figures, the same every day apart from the calendar.
  factory HomeGlance.sample(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return HomeGlance(
      today: today,
      incomeSen: 520000,
      billsSen: 185000,
      spentSen: 124350,
      debtSen: 1842000,
      debtCount: 3,
      debtFree: DateTime(today.year + 2, today.month + 3),
      todayEntries: const [
        TodayEntry(note: 'Nasi lemak', category: 'Food', sen: 850),
        TodayEntry(note: 'Grab to office', category: 'Transport', sen: 1400),
        TodayEntry(note: 'Teh tarik', category: 'Food', sen: 280),
      ],
      upcoming: const [
        UpcomingItem(
          name: 'TNB',
          kind: UpcomingKind.bill,
          sen: 8640,
          delta: -2,
        ),
        UpcomingItem(
          name: 'Unifi',
          kind: UpcomingKind.bill,
          sen: 12900,
          delta: 0,
        ),
        UpcomingItem(
          name: 'Salary',
          kind: UpcomingKind.income,
          sen: 520000,
          delta: 1,
        ),
        UpcomingItem(
          name: 'PTPTN',
          kind: UpcomingKind.debt,
          sen: 20000,
          delta: 3,
        ),
      ],
    );
  }
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String monthYear(DateTime d) => '${_months[d.month - 1]} ${d.year}';
String shortMonthYear(DateTime d) =>
    '${_months[d.month - 1].substring(0, 3)} ${d.year}';
String dayLine(DateTime d) =>
    '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1].substring(0, 3)}';

String greetingFor(DateTime t) => t.hour < 12
    ? 'Good morning'
    : t.hour < 18
    ? 'Good afternoon'
    : 'Good evening';
