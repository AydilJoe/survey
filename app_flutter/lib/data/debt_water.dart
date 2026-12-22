// Kira in the water: the person's own numbers as one picture. Pure: the
// scene (lib/debts/water_scene.dart) draws, this decides.
//
//   Water depth  = money left each month (income minus bills, usual
//                  spending and debt payments).
//   The current  = this month's payments against interest or profit.
//   The beach    = how much of the debt is cleared (the pet's own percent).
//   The castle   = savings goals filled.
//
// Computed from the vault each time, so nothing new is stored. When a
// number is missing the picture says so (mist, or "Add your income …")
// instead of guessing. Only trouble the numbers show raises the water,
// never silence. The thresholds in [WaterRule] are proposals.
import 'dart:convert';

import '../i18n.dart';
import '../money.dart';
import 'debt_pet.dart';
import 'debts_view.dart' show debtNeedsSetup;
import 'goals.dart' show savingsTotals;
import 'payoff.dart';
import 'state.dart';

abstract final class WaterRule {
  /// Feet touch the ground once this share of the income is left over.
  static const room = 0.10;

  /// Shallowest at this share left over.
  static const plenty = 0.30;

  /// Short by this share of the income is as deep as a shrinking debt gets.
  static const short = -0.10;

  /// Days without a logged payment before the balance is in doubt.
  static const staleDays = 35;

  /// Full months whose spending makes the "usual" one.
  static const usualMonths = 3;
}

enum WaterState {
  /// The debt grows, or never clears at this pace.
  deep,

  /// Shrinking, but the month is short.
  tread,

  /// Shrinking, and the month is covered.
  swim,

  /// Shrinking, with room to spare.
  shallow,

  /// Room to spare and paying extra.
  killing,

  /// No payment logged for a while: mist.
  stale,

  /// A debt has no monthly payment yet: mist.
  setup,

  /// Every debt cleared.
  beach,

  /// No debts at all.
  dry,
}

class DebtWaterView {
  const DebtWaterView({
    required this.state,
    required this.level,
    required this.drift,
    required this.cleared,
    required this.goals,
    required this.buoys,
    required this.payments,
    required this.paidToday,
    required this.kicking,
    required this.title,
    required this.line,
    required this.mood,
    required this.beachIn,
    required this.charge,
  });

  final WaterState state;

  /// 0 = dry sand, 1 = over Kira's head (never reached: 0.92 at most).
  final double level;

  /// -1 (carried out to sea) .. 1 (carried to the beach).
  final double drift;

  /// Whole percent of the debt cleared; it fills Kira's ring.
  final int cleared;

  /// 0..1, how full the savings goals are together.
  final double goals;

  /// One buoy per open debt, four at most.
  final int buoys;

  /// Debt payments logged so far: one more makes a splash.
  final int payments;
  final bool paidToday;

  /// Paying extra: Kira kicks harder.
  final bool kicking;
  final String title;
  final String line;
  final String mood;

  /// Months until the last debt clears; null when there is no date.
  final int? beachIn;

  /// What the debts are charged, mid-sentence: "interest", "profit charges".
  final String charge;

  bool get mist => state == WaterState.stale || state == WaterState.setup;
  bool get owes => state != WaterState.beach && state != WaterState.dry;
}

double _mix(double a, double b, double t) => a + (b - a) * t;

String _rm(double x) => formatRm((x * 100).round());

/// This month's income, else the average of the last three months that had
/// some; null when none was ever typed.
double? waterIncome(DuitfulState s, String month) {
  double of(String m) => s.income
      .where((x) => x['month'] == m)
      .fold(0.0, (a, x) => a + numOf(x['amount']));
  final now = of(month);
  if (now > 0) return now;
  final past = [
    for (var i = 1; i <= WaterRule.usualMonths; i++) of(shiftMonth(month, -i)),
  ].where((x) => x > 0).toList();
  if (past.isEmpty) return null;
  return past.fold(0.0, (a, b) => a + b) / past.length;
}

/// Cash spending in [m], as Home counts it: no debt payments, no savings,
/// nothing charged to a card that is already a debt here.
double _spent(DuitfulState s, String m) => s.dailyExpenses
    .where(
      (e) =>
          monthOf(e['date']) == m &&
          e['kind'] != 'debt' &&
          e['kind'] != 'saving' &&
          '${e['cardDebtId'] ?? ''}'.isEmpty,
    )
    .fold(0.0, (a, e) => a + numOf(e['amount']));

/// A usual month's spending: the average of the last three full months that
/// have any. This month counts instead once it has gone past that.
double waterSpending(DuitfulState s, String month) {
  final past = [
    for (var i = 1; i <= WaterRule.usualMonths; i++)
      _spent(s, shiftMonth(month, -i)),
  ].where((x) => x > 0).toList();
  final now = _spent(s, month);
  if (past.isEmpty) return now;
  final usual = past.fold(0.0, (a, b) => a + b) / past.length;
  return usual > now ? usual : now;
}

/// The last answer, kept because a screen asks on every repaint and each
/// one takes a few dozen payoff runs.
(String, double)? _turn;

/// The smallest extra a month, in tens, that gives the debts an end date;
/// 0 when even RM 80,000 a month wouldn't.
double waterTurn(DuitfulState s) {
  final key = jsonEncode([s.debts, s.extraMonthly, s.payoffStrategy]);
  final was = _turn;
  if (was != null && was.$1 == key) return was.$2;
  final v = _findTurn(s);
  _turn = (key, v);
  return v;
}

double _findTurn(DuitfulState s) {
  bool clears(int tens) => !simulatePayoff(
    s.debts,
    s.extraMonthly + tens * 10.0,
    s.payoffStrategy,
  ).infeasible;
  var hi = 1;
  while (!clears(hi)) {
    hi *= 2;
    if (hi > 10000) return 0;
  }
  var lo = hi ~/ 2;
  while (hi - lo > 1) {
    final mid = (lo + hi) ~/ 2;
    if (clears(mid)) {
      hi = mid;
    } else {
      lo = mid;
    }
  }
  return hi * 10.0;
}

int _daysBetween(String a, String b) =>
    DateTime.parse('${b}T00:00:00Z')
        .difference(DateTime.parse('${a}T00:00:00Z'))
        .inDays;

final _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');

DebtWaterView debtWaterView(DuitfulState s, DateTime now) {
  final today = dayIso(now);
  final month = monthIso(now);
  final open = [
    for (final d in s.debts)
      if (numOf(d['balance']) > 0.005) d,
  ];
  final pays = [
    for (final e in s.dailyExpenses)
      if (e['kind'] == 'debt' && numOf(e['amount']) > 0) e,
  ];
  final paidToday = pays.any((e) => e['date'] == today);
  final saved = savingsTotals(s.raw);
  final goals = saved.target > 0
      ? (saved.current / saved.target).clamp(0.0, 1.0)
      : 0.0;
  final cleared = open.isEmpty
      ? (s.debts.isEmpty ? 0 : 100)
      : (debtPetView(s.raw, today)?.pct ?? 0);

  DebtWaterView view(
    WaterState state, {
    required double level,
    required String title,
    required String line,
    required String mood,
    double drift = 0,
    bool kicking = false,
    int? beachIn,
  }) => DebtWaterView(
    state: state,
    level: level,
    drift: drift,
    cleared: cleared,
    goals: goals,
    buoys: open.length > 4 ? 4 : open.length,
    payments: pays.length,
    paidToday: paidToday,
    kicking: kicking,
    title: title,
    line: line,
    mood: mood,
    beachIn: beachIn,
    charge: portfolioTerm(s.debts, 'stallNoun'),
  );

  if (open.isEmpty) {
    return s.debts.isEmpty
        ? view(
            WaterState.dry,
            level: 0.06,
            mood: 'happy',
            title: tr('On dry land'),
            line: tr(
              'Nothing owed. Kira is building the sandcastle with your savings goals.',
            ),
          )
        : view(
            WaterState.beach,
            level: 0.06,
            mood: 'party',
            title: tr('On the beach'),
            line: tr('No debts left. Kira made it to shore.'),
          );
  }

  // The payoff plan's own figures: what goes in, and this month's charge.
  final extra = s.extraMonthly > 0 ? s.extraMonthly : 0.0;
  double due(Json d) =>
      isIslamic(d) ? islamicInstalment(d) : numOf(d['minPayment']);
  final pay = open.fold(0.0, (a, d) => a + due(d)) + extra;
  final charge = open.fold(
    0.0,
    (a, d) =>
        a +
        (isIslamic(d)
            ? islamicMonthlyProfit(d)
            : numOf(d['balance']) * numOf(d['apr']) / 1200),
  );

  if (pay <= 0 ||
      open.any(debtNeedsSetup) ||
      (extra <= 0 && open.any((d) => due(d) <= 0))) {
    return view(
      WaterState.setup,
      level: 0.5,
      mood: 'happy',
      title: tr("Can't see the water yet"),
      line: tr(
        'One debt has no monthly payment. Add it and the mist clears.',
      ),
    );
  }

  final last = pays
      .map((e) => '${e['date'] ?? ''}')
      .where(_day.hasMatch)
      .fold('', (a, b) => b.compareTo(a) > 0 ? b : a);
  if (last.isNotEmpty && _daysBetween(last, today) > WaterRule.staleDays) {
    return view(
      WaterState.stale,
      level: 0.5,
      mood: 'sleepy',
      title: tr("Can't see the water yet"),
      line: tr(
        'No payment logged for a while. Is this balance still right?',
      ),
    );
  }

  final sim = simulatePayoff(s.debts, extra, s.payoffStrategy);
  final growing = sim.infeasible;
  final share = (pay - charge) / pay;
  final drift = growing
      ? -(0.35 - share).clamp(0.35, 1.0)
      : share.clamp(0.15, 1.0);

  final income = waterIncome(s, month);
  final bills = s.expenses
      .where((x) => x['month'] == month)
      .fold(0.0, (a, x) => a + numOf(x['amount']));
  final room = income == null
      ? null
      : income - bills - waterSpending(s, month) - pay;
  final rp = room == null ? null : room / income!;

  double level;
  if (rp == null) {
    level = growing
        ? 0.78
        : extra > 0
        ? 0.34
        : 0.48;
  } else {
    if (rp >= WaterRule.plenty) {
      level = 0.2;
    } else if (rp >= WaterRule.room) {
      level = _mix(
        0.36,
        0.2,
        (rp - WaterRule.room) / (WaterRule.plenty - WaterRule.room),
      );
    } else if (rp >= 0) {
      level = _mix(0.55, 0.42, rp / WaterRule.room);
    } else {
      level = _mix(0.62, 0.76, (rp / WaterRule.short).clamp(0.0, 1.0));
    }
    if (growing) {
      level = (level + 0.18).clamp(0.74, 0.92);
    } else if (extra > 0) {
      level = level - 0.05 < 0.16 ? 0.16 : level - 0.05;
    }
  }

  String withIncome(String line) => rp == null
      ? '$line ${tr('Add your income to see how much room you have.')}'
      : line;

  if (growing) {
    final turn = waterTurn(s);
    final why = charge > pay
        ? tr('{what} is adding more than you pay.', {
            'what': _chargeName(s.debts),
          })
        : tr('At this pace the debt never clears.');
    return view(
      WaterState.deep,
      level: level,
      drift: drift,
      kicking: extra > 0,
      mood: 'worried',
      title: tr("Kira's ring is holding"),
      line: withIncome(
        turn > 0
            ? '$why ${tr('{a} more a month turns the current.', {'a': _rm(turn)})}'
            : why,
      ),
    );
  }

  final WaterState state;
  final String title, line, mood;
  if (rp == null && extra > 0) {
    state = WaterState.shallow;
    mood = 'happy';
    title = tr('In the shallows');
    line = tr("You're paying extra and it shows.");
  } else if (rp == null) {
    state = WaterState.swim;
    mood = 'happy';
    title = tr('Swimming steady');
    line = tr('Your debt is shrinking.');
  } else if (rp < 0) {
    state = WaterState.tread;
    mood = 'happy';
    title = tr('Treading water');
    line = tr(
      'Your debt is shrinking, and this month is {a} short. It happens.',
      {'a': _rm(-room!)},
    );
  } else if (rp < WaterRule.room) {
    state = WaterState.swim;
    mood = 'happy';
    title = tr('Swimming steady');
    line = tr('Your debt is shrinking and the month is covered.');
  } else if (extra > 0) {
    state = WaterState.killing;
    mood = 'proud';
    title = tr('Killing it');
    line = tr('Paying extra, with {a} still left each month.', {
      'a': _rm(room!),
    });
  } else {
    state = WaterState.shallow;
    mood = 'happy';
    title = tr('In the shallows');
    line = tr('Feet on the ground, with room to spare each month.');
  }
  return view(
    state,
    level: level,
    drift: drift,
    kicking: extra > 0,
    mood: paidToday ? 'proud' : mood,
    title: title,
    line: withIncome(line),
    beachIn: sim.months,
  );
}

/// Interest, profit, or both: whatever the person's debts are charged.
String _chargeName(List<Json> debts) => switch (portfolioVoice(debts)) {
  'islamic' => tr('Profit'),
  'mixed' => tr('Interest and profit'),
  _ => tr('Interest'),
};
