// Month maths, ported from app/script.js (endingBalanceFor, renderDashboard,
// upcomingReminders, renderTodayCard). Figures stay in ringgit, as stored,
// and are summed in the same order as the web so totals agree to the sen.
import 'payoff.dart';
import 'state.dart';

double totalOf(Iterable<Json> list) =>
    list.fold<double>(0, (s, x) => s + numOf(x['amount']));

/// The month's running balance carried into the next one. Nothing before
/// the first month with data; past months use their minimum-payment snapshot.
class EndingBalances {
  EndingBalances(this.s);

  final DuitfulState s;
  final _cache = <String, double>{};
  String? _earliest;
  bool _earliestDone = false;

  String? get earliestDataMonth {
    if (_earliestDone) return _earliest;
    String? e;
    for (final x in s.income) {
      final m = x['month'];
      if (m is String && (e == null || m.compareTo(e) < 0)) e = m;
    }
    for (final x in s.expenses) {
      final m = x['month'];
      if (m is String && (e == null || m.compareTo(e) < 0)) e = m;
    }
    for (final x in s.dailyExpenses) {
      final m = monthOf(x['date']);
      if (m.isNotEmpty && (e == null || m.compareTo(e) < 0)) e = m;
    }
    _earliestDone = true;
    return _earliest = e;
  }

  double endingBalanceFor(String month) {
    // Iterate from the first data month forward instead of recursing back:
    // the same sums, without a deep call stack for a long history.
    final first = earliestDataMonth;
    if (first == null || month.compareTo(first) < 0) return 0;
    final hit = _cache[month];
    if (hit != null) return hit;

    var m = first;
    var carry = 0.0;
    while (true) {
      final cached = _cache[m];
      if (cached != null) {
        carry = cached;
      } else {
        carry = _monthNet(m) + carry;
        _cache[m] = carry;
      }
      if (m == month) return carry;
      m = shiftMonth(m, 1);
    }
  }

  double _monthNet(String month) {
    final income = totalOf(s.income.where((x) => x['month'] == month));
    final recurring = totalOf(s.expenses.where((x) => x['month'] == month));
    final snap = s.monthlyMinSums[month];
    final minSum = snap != null ? numOf(snap) : debtTotals(s.debts).minSum;
    final inMonth = s.dailyExpenses.where((e) => monthOf(e['date']) == month);
    final debtPaid = totalOf(inMonth.where((e) => e['kind'] == 'debt'));
    final debtCharge = minSum > debtPaid ? minSum : debtPaid;
    final cashSpend = totalOf(
      inMonth.where((e) => e['kind'] == 'expense' && !_truthy(e['cardDebtId'])),
    );
    final cashSavings = totalOf(inMonth.where((e) => e['kind'] == 'saving'));
    return income - recurring - debtCharge - cashSpend - cashSavings;
  }
}

bool _truthy(Object? v) => v != null && v != false && v != '' && v != 0;

/// The hero card's figures for the month [now] is in (renderDashboard).
class HeroFigures {
  const HeroFigures({
    required this.income,
    required this.bills,
    required this.minSum,
    required this.debtCharge,
    required this.cashSpend,
    required this.cashSavings,
    required this.cardCharged,
    required this.carryOver,
    required this.daysInMonth,
    required this.day,
  });

  final double income;
  final double bills;
  final double minSum;
  final double debtCharge;
  final double cashSpend;
  final double cashSavings;
  final double cardCharged;
  final double carryOver;
  final int daysInMonth;
  final int day;

  double get totalOut => bills + debtCharge + cashSpend + cashSavings;
  double get net => carryOver + income - totalOut;

  /// Today counts: at 9pm on the 30th there is still a day to spend in.
  int get daysLeft {
    final left = daysInMonth - day + 1;
    return left < 1 ? 1 : left;
  }

  factory HeroFigures.of(DuitfulState s, DateTime now, {EndingBalances? eb}) {
    final month = monthIso(now);
    final income = totalOf(s.income.where((x) => x['month'] == month));
    final bills = totalOf(s.expenses.where((x) => x['month'] == month));
    final minSum = debtTotals(s.debts).minSum;
    final inMonth = s.dailyExpenses
        .where((e) => monthOf(e['date']) == month)
        .toList();
    final dailyMonth = totalOf(inMonth);
    final card = totalOf(
      inMonth.where((e) => e['kind'] == 'expense' && _truthy(e['cardDebtId'])),
    );
    final debtPaid = totalOf(inMonth.where((e) => e['kind'] == 'debt'));
    final savings = totalOf(inMonth.where((e) => e['kind'] == 'saving'));
    final cashRaw = dailyMonth - card - debtPaid - savings;
    final extra = s.extraMonthly;
    final planned = minSum + extra;
    final carry = (eb ?? EndingBalances(s)).endingBalanceFor(
      shiftMonth(month, -1),
    );
    return HeroFigures(
      income: income,
      bills: bills,
      minSum: minSum,
      debtCharge: planned > debtPaid ? planned : debtPaid,
      cashSpend: cashRaw > 0 ? cashRaw : 0,
      cashSavings: savings,
      cardCharged: card,
      carryOver: carry,
      daysInMonth: DateTime(now.year, now.month + 1, 0).day,
      day: now.day,
    );
  }
}

enum UpcomingKind { bill, debt, income, split }

class Upcoming {
  const Upcoming({
    required this.kind,
    required this.id,
    required this.name,
    required this.amount,
    required this.delta,
  });

  final UpcomingKind kind;
  final String id;
  final String name;
  final double amount;

  /// Days from today: 0 today, 1 tomorrow, negative is late.
  final int delta;

  bool get incoming =>
      kind == UpcomingKind.income || kind == UpcomingKind.split;
}

/// What was paid towards [debtId] in [month] (paidThisMonth).
double paidThisMonth(Json st, String debtId, String month) {
  var sum = 0.0;
  final list = st['dailyExpenses'];
  if (list is! List) return 0;
  for (final e in list) {
    if (e is! Map || e['kind'] != 'debt' || e['debtId'] != debtId) continue;
    final date = e['date'];
    if (date is String && date.startsWith('$month-')) sum += numOf(e['amount']);
  }
  return sum;
}

/// A debt with nothing left on it (a balance never filled in is still owed).
bool debtCleared(Json d) => d['balance'] != null && numOf(d['balance']) <= 0;

/// Whether [d] still asks for a payment in [month]: something is owed and
/// the month's amount isn't covered yet, the same sum as Home's "Left to
/// pay". A part payment leaves it due; a debt with no monthly amount is
/// done by any payment.
bool debtStillDue(Json st, Json d, String month) {
  if (debtCleared(d)) return false;
  final paid = paidThisMonth(st, '${d['id']}', month);
  final min = numOf(d['minPayment']);
  final inst = numOf(d['installment']);
  final monthly = min.isFinite && min > 0
      ? min
      : (inst.isFinite && inst > 0 ? inst : 0.0);
  if (monthly <= 0) return paid <= 0;
  final left = monthly - paid;
  final owed = d['balance'] == null ? left : numOf(d['balance']);
  return (left < owed ? left : owed) > 0.005;
}

/// upcomingReminders: debt due days, this month's unpaid bills and expected
/// pay, from today to [daysAhead] days on, soonest first. Better than the
/// web app: a debt already paid this month, or with nothing left on it, is
/// not coming up.
List<Upcoming> upcomingReminders(
  DuitfulState s,
  DateTime now, {
  int daysAhead = 3,
}) {
  final items = <Upcoming>[];
  final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
  final today = now.day;
  final cap = daysAhead.clamp(0, 31);
  final month = monthIso(now);

  void pushIf(Object? dayRaw, UpcomingKind kind, Json x, Object? amount) {
    // Number.isFinite(day): a day stored as text is skipped, as on the web.
    if (dayRaw is! num || !dayRaw.isFinite) return;
    final d = dayRaw.ceil();
    if (d < today || d > daysInMonth) return;
    final delta = d - today;
    if (delta > cap) return;
    items.add(
      Upcoming(
        kind: kind,
        id: '${x['id'] ?? ''}',
        name: '${x['name'] ?? ''}',
        amount: numOf(amount),
        delta: delta,
      ),
    );
  }

  for (final d in s.debts) {
    if (!_truthy(d['dueDay']) || !debtStillDue(s.raw, d, month)) continue;
    pushIf(d['dueDay'], UpcomingKind.debt, d, d['minPayment']);
  }
  for (final ex in s.expenses) {
    if (ex['month'] != month) continue;
    if (!_truthy(ex['day']) || _truthy(ex['paidDate'])) continue;
    pushIf(ex['day'], UpcomingKind.bill, ex, ex['amount']);
  }
  for (final inc in s.income) {
    if (inc['month'] != month) continue;
    if (!_truthy(inc['day'])) continue;
    // A recorded split repayment already arrived; it isn't pay to expect.
    if (_truthy(inc['splitPersonId']) || inc['category'] == 'Split repayment') {
      continue;
    }
    pushIf(inc['day'], UpcomingKind.income, inc, inc['amount']);
  }
  items.sort((a, b) {
    final c = a.delta.compareTo(b.delta);
    return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return items;
}

/// One row of the Today card, labelled the way renderTodayCard does.
class TodayRow {
  const TodayRow({
    required this.id,
    required this.label,
    required this.meta,
    required this.amount,
    required this.kind,
  });

  final String id;
  final String label;
  final String meta;
  final double amount;
  final String kind;
}

const int todayCardMax = 5;

List<TodayRow> todayRows(DuitfulState s, DateTime now) {
  final today = dayIso(now);
  final entries = s.dailyExpenses.where((e) => e['date'] == today).toList()
    ..sort((a, b) => numOf(b['createdAt']).compareTo(numOf(a['createdAt'])));
  String debtName(Object? id) {
    for (final d in s.debts) {
      if (d['id'] == id) return '${d['name']}';
    }
    return '';
  }

  String savingName(Object? id) {
    for (final g in s.savings) {
      if (g['id'] == id) return '${g['name']}';
    }
    return '';
  }

  String str(Object? v) => v is String ? v : '';

  return [
    for (final e in entries)
      () {
        final kind = str(e['kind']).isEmpty ? 'expense' : str(e['kind']);
        String label;
        if (kind == 'debt') {
          final n = debtName(e['debtId']);
          label =
              'Paid ${n.isNotEmpty ? n : (str(e['debtName']).isNotEmpty ? str(e['debtName']) : 'a debt')}';
        } else if (kind == 'saving') {
          final n = savingName(e['savingId']);
          label =
              'Saved to ${n.isNotEmpty ? n : (str(e['savingName']).isNotEmpty ? str(e['savingName']) : 'savings')}';
        } else {
          label = str(e['note']).isNotEmpty
              ? str(e['note'])
              : (str(e['category']).isNotEmpty
                    ? str(e['category'])
                    : 'Spending');
        }
        final meta =
            kind == 'expense' &&
                str(e['note']).isNotEmpty &&
                str(e['category']).isNotEmpty
            ? str(e['category'])
            : '';
        return TodayRow(
          id: '${e['id'] ?? ''}',
          label: label,
          meta: meta,
          amount: numOf(e['amount']),
          kind: kind,
        );
      }(),
  ];
}
