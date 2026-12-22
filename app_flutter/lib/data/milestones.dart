// Milestones (MILESTONES / checkMilestones / milestoneProgress in
// app/script.js): a few badges for real money progress, kept in the vault
// as `state.milestones` ({ id: ISO date | "" }). The first check on a vault
// records what is already true without a word, so an update or a restore
// never floods anyone; after that each new one gets one celebration. Paying
// off a debt has its own sheet, so those two are recorded quietly. Sharing
// never includes an amount.
import '../i18n.dart';
import '../money.dart';
import 'js.dart';
import 'pools.dart' show poolLimit, poolUsage;
import 'state.dart';
import 'streak.dart';

class Milestone {
  const Milestone({
    required this.id,
    required this.icon,
    this.title = '',
    required this.sub,
    required this.share,
    this.paid,
    this.streak,
    this.quiet = false,
  });
  final String id;

  /// check, flag, down, calendar, target, pen or flame.
  final String icon;
  final String title;
  final String sub;

  /// The share line, never with an amount (English key for tr).
  final String share;
  final double? paid;
  final int? streak;

  /// Recorded without its own sheet (the paid-off sheet already shows).
  final bool quiet;
}

const kMilestones = <Milestone>[
  Milestone(
    id: 'first-payoff',
    icon: 'check',
    title: 'First debt paid off',
    sub: 'One down. The rest get easier.',
    share: 'Paid off my first debt.',
    quiet: true,
  ),
  Milestone(
    id: 'debt-free',
    icon: 'flag',
    title: 'Debt-free',
    sub: 'Every debt you tracked is at zero.',
    share: "I'm debt-free.",
    quiet: true,
  ),
  Milestone(
    id: 'paid-1k',
    icon: 'down',
    paid: 1000,
    sub: 'Logged one payment at a time.',
    share: 'Hit a debt payoff milestone.',
  ),
  Milestone(
    id: 'paid-5k',
    icon: 'down',
    paid: 5000,
    sub: 'That is real progress.',
    share: 'Hit a big debt payoff milestone.',
  ),
  Milestone(
    id: 'paid-10k',
    icon: 'down',
    paid: 10000,
    sub: 'Five figures. Keep going.',
    share: 'Hit a five-figure debt payoff milestone.',
  ),
  Milestone(
    id: 'budget-3',
    icon: 'calendar',
    title: 'Three months on budget',
    sub: 'Every pool, three months running.',
    share: 'Three months in a row on budget.',
  ),
  Milestone(
    id: 'goal-first',
    icon: 'target',
    title: 'First savings goal reached',
    sub: 'Pick the next one while it feels good.',
    share: 'Reached my first savings goal.',
  ),
  Milestone(
    id: 'logged-30',
    icon: 'pen',
    title: '30 days logged',
    sub: "That's a habit now.",
    share: '30 days of tracking every ringgit.',
  ),
  Milestone(
    id: 'streak-7',
    icon: 'flame',
    streak: 7,
    title: '7-day streak',
    sub: 'One full week of checking in.',
    share: '7 days in a row tracking my money.',
  ),
  Milestone(
    id: 'streak-14',
    icon: 'flame',
    streak: 14,
    title: '14-day streak',
    sub: 'Two weeks steady. Keep the rhythm.',
    share: '14 days in a row tracking my money.',
  ),
  Milestone(
    id: 'streak-30',
    icon: 'flame',
    streak: 30,
    title: '30-day streak',
    sub: 'A full month of daily check-ins.',
    share: '30-day money check-in streak.',
  ),
  Milestone(
    id: 'streak-60',
    icon: 'flame',
    streak: 60,
    title: '60-day streak',
    sub: 'Two months strong. This is second nature.',
    share: '60-day money check-in streak.',
  ),
  Milestone(
    id: 'streak-100',
    icon: 'flame',
    streak: 100,
    title: '100-day streak',
    sub: 'Triple digits. Quiet consistency wins.',
    share: '100-day money check-in streak.',
  ),
  Milestone(
    id: 'streak-365',
    icon: 'flame',
    streak: 365,
    title: '365-day streak',
    sub: 'A whole year, one day at a time.',
    share: '365-day money check-in streak.',
  ),
];

Milestone? milestoneById(String id) {
  for (final m in kMilestones) {
    if (m.id == id) return m;
  }
  return null;
}

/// The title on screen. Money milestones name their figure here (on the
/// person's own screen only); shares never do.
String milestoneTitle(Milestone m) {
  if (m.paid != null) {
    final whole = formatRmShort((m.paid! * 100).round());
    return tr('{a} of debt paid down', {'a': whole});
  }
  return tr(m.title);
}

/// A title for anything shared: never an amount.
String milestoneShareTitle(Milestone m) =>
    m.paid != null ? tr('Debt payoff milestone') : tr(m.title);

List<Json> _list(Json st, String k) => [
  for (final x in (st[k] is List ? st[k] as List : const []))
    if (x is Map) Map<String, Object?>.from(x),
];

double _n(Object? v) {
  final x = jsNumber(v);
  return x.isFinite ? x : 0;
}

double debtPaidTotal(Json st) => _list(
  st,
  'dailyExpenses',
).where((e) => e['kind'] == 'debt').fold(0.0, (s, e) => s + _n(e['amount']));

/// Every pool inside its limit that month, with something spent.
bool monthWithinBudget(Json st, String month) {
  final pools = [
    for (final p in _list(st, 'budgetPools'))
      if (p['system'] != 'debt' && poolLimit(st, p, month) > 0) p,
  ];
  if (pools.isEmpty) return false;
  final spent = _list(st, 'dailyExpenses').any(
    (e) =>
        e['kind'] != 'debt' &&
        e['kind'] != 'saving' &&
        jsString(e['date']).startsWith(month),
  );
  if (!spent) return false;
  return pools.every(
    (p) => poolUsage(st, jsString(p['id']), month) <= poolLimit(st, p, month),
  );
}

/// Every day with something logged or checked in (yyyy-mm-dd).
Set<String> loggedDates(Json st) {
  final dates = <String>{
    for (final e in _list(st, 'dailyExpenses'))
      if (jsTruthy(e['date'])) jsString(e['date']),
  };
  final s = st['streak'];
  if (s is Map) {
    for (final k in const ['noSpendDates', 'activityDates']) {
      final l = s[k];
      if (l is List) {
        for (final d in l) {
          if (d is String && d.isNotEmpty) dates.add(d);
        }
      }
    }
  }
  return dates;
}

int _loggedDays(Json st) => loggedDates(st).length;

bool _streakOff(Json st) =>
    st['streak'] is Map && (st['streak'] as Map)['enabled'] == false;

List<Milestone> activeMilestones(Json st) => [
  for (final m in kMilestones)
    if (m.streak == null || !_streakOff(st)) m,
];

/// Where a milestone stands: done, and for counted ones have / need.
typedef MilestoneProgress = ({bool done, double have, double need, bool money});

MilestoneProgress milestoneProgress(Json st, Milestone m, String today) {
  if (m.streak != null) {
    if (_streakOff(st)) {
      return (done: false, have: 0, need: m.streak!.toDouble(), money: false);
    }
    final info = computeStreak(st, today);
    final best = info.best > info.current ? info.best : info.current;
    return (
      done: best >= m.streak!,
      have: (best < m.streak! ? best : m.streak!).toDouble(),
      need: m.streak!.toDouble(),
      money: false,
    );
  }
  final debts = _list(st, 'debts');
  switch (m.id) {
    case 'first-payoff':
      return (
        done: debts.any((d) => _n(d['balance']) <= 0),
        have: 0,
        need: 0,
        money: false,
      );
    case 'debt-free':
      return (
        done:
            debts.isNotEmpty &&
            debts.every((d) => _n(d['balance']) <= 0) &&
            debtPaidTotal(st) > 0,
        have: 0,
        need: 0,
        money: false,
      );
    case 'paid-1k' || 'paid-5k' || 'paid-10k':
      final have = debtPaidTotal(st);
      return (done: have >= m.paid!, have: have, need: m.paid!, money: true);
    case 'budget-3':
      var run = 0;
      for (var i = 1; i <= 3; i++) {
        if (monthWithinBudget(st, shiftMonth(today.substring(0, 7), -i))) {
          run++;
        } else {
          break;
        }
      }
      return (done: run >= 3, have: run.toDouble(), need: 3, money: false);
    case 'goal-first':
      return (
        done: _list(st, 'savings').any(
          (g) => _n(g['target']) > 0 && _n(g['current']) >= _n(g['target']),
        ),
        have: 0,
        need: 0,
        money: false,
      );
    case 'logged-30':
      final have = _loggedDays(st).toDouble();
      return (done: have >= 30, have: have, need: 30, money: false);
  }
  return (done: false, have: 0, need: 0, money: false);
}

/// checkMilestones: records what's newly true in `st['milestones']` and
/// returns the ids that deserve a celebration (none on the first check).
/// [changed] is set when the vault needs saving.
({List<String> fresh, bool changed}) checkMilestones(Json st, String today) {
  final first = st['milestones'] is! Map;
  final got = first
      ? <String, Object?>{}
      : Map<String, Object?>.from(st['milestones'] as Map);
  var changed = first;
  // Carry over 1.66.0's streak celebrations quietly.
  final s = st['streak'];
  if (s is Map && s['celebrated'] is List) {
    for (final n in s['celebrated'] as List) {
      final id = 'streak-$n';
      if (!got.containsKey(id)) {
        got[id] = '';
        changed = true;
      }
    }
  }
  final fresh = <String>[];
  for (final m in activeMilestones(st)) {
    if (got.containsKey(m.id)) continue;
    if (!milestoneProgress(st, m, today).done) continue;
    got[m.id] = first ? '' : today;
    changed = true;
    if (!first && !m.quiet) fresh.add(m.id);
  }
  if (changed) st['milestones'] = got;
  return (fresh: fresh, changed: changed);
}

/// The Reports card: what's earned, then the next [next] to aim for.
typedef MilestoneRow = ({
  Milestone m,
  bool earned,
  String date,
  MilestoneProgress p,
});

List<MilestoneRow> milestoneRows(
  Json st,
  String today, {
  int next = 2,
  bool all = false,
}) {
  final got = st['milestones'] is Map ? st['milestones'] as Map : const {};
  final rows = <MilestoneRow>[];
  var upcoming = 0;
  for (final m in activeMilestones(st)) {
    final earned = got.containsKey(m.id);
    if (!earned && !all && upcoming >= next) continue;
    if (!earned) upcoming++;
    rows.add((
      m: m,
      earned: earned,
      date: earned ? jsString(got[m.id]) : '',
      p: milestoneProgress(st, m, today),
    ));
  }
  return rows;
}

int milestonesEarned(Json st) {
  final got = st['milestones'] is Map ? st['milestones'] as Map : const {};
  return activeMilestones(st).where((m) => got.containsKey(m.id)).length;
}
