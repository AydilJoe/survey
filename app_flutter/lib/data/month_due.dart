/// "Left to pay in December": the gentle figure that opens Home. What each
/// debt still needs this month is worked out the way "Pay this month's
/// minimums" does it (bulk_pay.dart), so the two never disagree; money owed
/// to a friend counts once its pay-back day is this month or has passed.
library;

import 'dart:math' as math;

import '../i18n.dart';
import '../split/split_core.dart' show SplitBook;
import 'debts_view.dart' show paidThisMonth;
import 'glance.dart' show monthYearOf, toSen;
import 'js.dart';
import 'payoff.dart';
import 'state.dart';

class MonthDue {
  const MonthDue({
    required this.month,
    required this.leftSen,
    required this.paidSen,
    required this.count,
    required this.done,
    required this.debtCount,
    required this.debtSen,
    required this.friendsSen,
    required this.debtFreeBy,
  });

  /// The month as a date (its first day).
  final DateTime month;

  /// Still to pay this month, and what went towards it already.
  final int leftSen;
  final int paidSen;

  /// How many things need paying this month, and how many are.
  final int count;
  final int done;

  /// The whole of it, for "See the total": debts as the Debts tab adds them,
  /// and money owed to people beside it.
  final int debtCount;
  final int debtSen;
  final int friendsSen;

  /// "March 2029", or '' when the plan never gets there.
  final String debtFreeBy;

  bool get allPaid => done == count;
  double get share {
    final all = leftSen + paidSen;
    return all <= 0 ? 0 : paidSen / all;
  }

  /// Null when nothing has a payment this month (Home keeps its total).
  static MonthDue? of(DuitfulState s, DateTime now) {
    final month = monthIso(now);
    var left = 0.0, paid = 0.0;
    var count = 0, done = 0;
    void add(double due, double got) {
      count++;
      if (due <= 0) done++;
      left += due;
      paid += got;
    }

    for (final d in s.debts) {
      final monthly = numOf(d['minPayment']);
      final got = paidThisMonth(s.raw, jsString(d['id']), month);
      final balance = math.max(0.0, numOf(d['balance']));
      // Cleared before this month, or no monthly amount: nothing to show.
      if (monthly <= 0 || (balance <= 0 && got <= 0)) continue;
      final need = math.max(0.0, monthly - got);
      add(math.min(need, balance), math.min(got, monthly));
    }

    final book = SplitBook(s, now: now);
    for (final r in book.inList) {
      final due = r['dueDate'];
      if (!isIsoDay(due)) continue;
      final amount = numOf(r['amount']);
      if (amount <= 0) continue;
      if (r['status'] == 'open') {
        if ((due as String).substring(0, 7).compareTo(month) <= 0) {
          add(amount, 0);
        }
      } else if (r['status'] == 'settled' &&
          '${r['settledDate']}'.startsWith('$month-')) {
        add(0, amount);
      }
    }
    if (count == 0) return null;

    return MonthDue(
      month: DateTime(now.year, now.month),
      leftSen: toSen(left),
      paidSen: toSen(paid),
      count: count,
      done: done,
      debtCount: s.debts.length,
      debtSen: toSen(debtTotals(s.debts).total),
      friendsSen: toSen(book.totals().youOwe),
      debtFreeBy: _debtFreeBy(s, now),
    );
  }
}

String _debtFreeBy(DuitfulState s, DateTime now) {
  final sim = simulatePayoff(s.debts, s.extraMonthly, s.payoffStrategy);
  if (sim.infeasible || sim.months <= 0) return '';
  return monthYearOf(shiftMonth(monthIso(now), sim.months - 1));
}

/// "1 of 3 paid this month · debt-free by March 2029".
String monthDueLine(MonthDue m) => [
  tr('{a} of {n} paid this month', {'a': m.done, 'n': m.count}),
  if (m.debtFreeBy.isNotEmpty) tr('debt-free by {m}', {'m': m.debtFreeBy}),
].join(' · ');
