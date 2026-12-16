/// What Home shows, worked out from the vault the way the web app's Home is
/// (renderDashboard, renderTodayCard, renderUpcoming). Figures arrive in
/// ringgit and are handed to the widgets as whole sen.
library;

import '../dates.dart';

import 'package:duitful/i18n.dart';

import 'ledger.dart';
import 'payoff.dart';
export '../dates.dart'
    show kShortMonths, longMonth, monthYear, shortMonth, shortMonthYear;
import 'state.dart';

export 'ledger.dart' show Upcoming, UpcomingKind, TodayRow;

int toSen(double ringgit) => (ringgit * 100).round();

extension UpcomingText on Upcoming {
  /// The day chip, as `renderUpcoming` labels it.
  String get dayLabel => delta < 0
      ? 'Late'
      : delta == 0
      ? 'Today'
      : delta == 1
      ? 'Tmrw'
      : '${delta}d';

  String get sub => switch (kind) {
    UpcomingKind.debt => tr('Min payment'),
    UpcomingKind.income => tr('Expected pay'),
    UpcomingKind.split => tr('Owed to you'),
    UpcomingKind.bill => tr('Bill due'),
  };

  int get sen => toSen(amount);
}

/// Home shows three at most: what is coming up first, then what is late, in
/// date order (`UPCOMING_HOME_MAX` and the pick in `renderUpcoming`).
const int upcomingHomeMax = 3;

List<Upcoming> pickUpcoming(List<Upcoming> all) {
  final pick = {
    ...all.where((i) => i.delta >= 0),
    ...all.where((i) => i.delta < 0),
  }.take(upcomingHomeMax).toSet();
  return all.where(pick.contains).toList();
}

class HomeGlance {
  HomeGlance({
    required this.today,
    required this.hero,
    required this.debtSen,
    required this.debtCount,
    required this.debtMeta,
    required this.todayEntries,
    required this.upcoming,
    this.upcomingDays = 3,
    this.upcomingEnabled = true,
    this.name = '',
  });

  factory HomeGlance.fromState(DuitfulState s, DateTime now) {
    final hero = HeroFigures.of(s, now);
    final totals = debtTotals(s.debts);
    final prefs = s.raw['reminders'];
    final enabled = !(prefs is Map && prefs['enabled'] == false);
    final daysAhead = prefs is Map && numOf(prefs['daysAhead']) > 0
        ? numOf(prefs['daysAhead']).toInt()
        : 3;
    return HomeGlance(
      today: DateTime(now.year, now.month, now.day),
      hero: hero,
      debtSen: toSen(totals.total),
      debtCount: s.debts.length,
      debtMeta: s.debts.isEmpty ? '' : debtGlanceMeta(s, now),
      todayEntries: todayRows(s, now),
      upcoming: upcomingReminders(s, now, daysAhead: daysAhead),
      upcomingDays: daysAhead,
      name: greetName(s),
      upcomingEnabled: enabled,
    );
  }

  final DateTime today;
  final HeroFigures hero;
  final int debtSen;
  final int debtCount;

  /// "3 debts · debt-free by March 2029 · next: PTPTN in 3 days".
  final String debtMeta;
  final List<TodayRow> todayEntries;
  final List<Upcoming> upcoming;
  final int upcomingDays;
  final bool upcomingEnabled;

  /// The name asked for at setup (`state.split.me`), or '' when none.
  final String name;

  int get incomeSen => toSen(hero.income);
  int get outSen => toSen(hero.totalOut);
  int get balanceSen => toSen(hero.net);
  int get daysInMonth => hero.daysInMonth;
  int get daysLeft => hero.daysLeft;
  int get perDaySen => hero.net <= 0 ? 0 : toSen(hero.net / hero.daysLeft);

  /// Share of income already gone; above 1 means overspent. With no income
  /// the bar shows how far through the month we are instead.
  double get spentShare => hero.income <= 0
      ? hero.day / hero.daysInMonth
      : hero.totalOut / hero.income;
  bool get hasIncome => hero.income > 0;
  bool get over => hasIncome && hero.totalOut > hero.income;

  /// Worried Kira's note on the hero: income this month, balance below zero.
  bool get kiraOver => hasIncome && balanceSen < 0;

  int get todaySen =>
      toSen(todayEntries.fold<double>(0, (s, e) => s + e.amount));
  List<TodayRow> get todayShown => todayEntries.take(todayCardMax).toList();
  int get todayMore => todayEntries.length - todayShown.length;

  List<Upcoming> get upcomingShown =>
      upcomingEnabled ? pickUpcoming(upcoming) : const [];
  int get upcomingMore =>
      upcomingEnabled ? upcoming.length - upcomingShown.length : 0;
}

/// The debt line under the hero: count, debt-free date from the person's own
/// plan (strategy and extra), and the next payment due.
String debtGlanceMeta(DuitfulState s, DateTime now) {
  final n = s.debts.length;
  final sim = simulatePayoff(s.debts, s.extraMonthly, s.payoffStrategy);
  final eta = sim.infeasible
      ? portfolioTerm(s.debts, 'belowRate')
      : sim.months > 0
      ? tr('debt-free by {m}', {
          'm': monthYearOf(shiftMonth(monthIso(now), sim.months - 1)),
        })
      : tr('all paid off');
  Upcoming? next;
  for (final it in upcomingReminders(s, now, daysAhead: 31)) {
    if (it.kind == UpcomingKind.debt && it.delta >= 0) {
      next = it;
      break;
    }
  }
  final nextPart = next == null
      ? ''
      : next.delta == 0
      ? ' · ${tr('next: {name} today', {'name': next.name})}'
      : ' · ${trn(next.delta, 'next: {name} in {n} day', 'next: {name} in {n} days', {'name': next.name})}';
  return '${trn(n, '{n} debt', '{n} debts')} · $eta$nextPart';
}

/// "March 2029" for "2029-03".
String monthYearOf(String iso) {
  final p = iso.split('-');
  return monthYear(DateTime(int.parse(p[0]), int.parse(p[1])));
}

/// "Thu 10 Dec" (Home's date line).
String dayLine(DateTime d) => weekdayDayMonth(d);

/// renderGreeting: "Evening" before 5am, so 1am never reads as accusatory.
/// The person's name as they typed it at setup (`state.split.me`),
/// one line, or '' when they gave none.
String greetName(DuitfulState s) {
  final split = s.raw['split'];
  final me = split is Map ? split['me'] : null;
  if (me is! String) return '';
  return me.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// "Good morning, Aydil" with a name; the plain greeting without one.
String greetingWithName(DateTime t, String name) =>
    name.isEmpty ? greetingFor(t) : '${greetingFor(t)}, $name';

String greetingFor(DateTime t) => t.hour < 5
    ? 'Evening'
    : t.hour < 12
    ? tr('Good morning')
    : t.hour < 18
    ? tr('Good afternoon')
    : tr('Good evening');
