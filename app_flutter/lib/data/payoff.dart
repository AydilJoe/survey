// Debt maths, ported line for line from app/script.js (isIslamic …
// simulatePayoff). Keep the two in step: the parity tests in
// test/payoff_test.dart carry figures the web code produced.
import 'package:duitful/i18n.dart';

import 'state.dart';

const int maxMonths = 600; // 50 years cap for simulation (MAX_MONTHS)

bool isIslamic(Json d) => d['kind'] == 'islamic';

double islamicMonthlyProfit(Json d) {
  final tenure = numOf(d['tenureMonths']);
  if (tenure <= 0) return 0;
  return numOf(d['totalProfit']) / tenure;
}

/// Scheduled instalment = (principal + contracted profit) / tenure.
double islamicInstalment(Json d) {
  final tenure = numOf(d['tenureMonths']);
  if (tenure <= 0) return 0;
  return (numOf(d['principal']) + numOf(d['totalProfit'])) / tenure;
}

double effectiveProfitRate(Json d) {
  final principal = numOf(d['principal']);
  final tenure = numOf(d['tenureMonths']);
  if (principal <= 0 || tenure <= 0) return 0;
  final flatAnnual =
      (numOf(d['totalProfit']) / principal) * (12 / tenure) * 100;
  return flatAnnual * ((2 * tenure) / (tenure + 1));
}

/// The single number the payoff queue sorts on, whatever the contract type.
double costRate(Json d) =>
    isIslamic(d) ? effectiveProfitRate(d) : numOf(d['apr']);

String debtExtraEffect(Json d) {
  final e = d['extraEffect'];
  if (debtExtraEffects.contains(e)) return e as String;
  if (d['kind'] == 'installment') return 'no_savings';
  if (isIslamic(d)) {
    return d['contract'] == 'aitab'
        ? 'full_settlement_only'
        : 'reduces_interest';
  }
  return costRate(d) <= 0 ? 'no_savings' : 'reduces_interest';
}

class DebtTotals {
  const DebtTotals(this.total, this.weighted, this.minSum);
  final double total;
  final double weighted;
  final double minSum;
}

DebtTotals debtTotals(List<Json> debts) {
  final total = debts.fold<double>(0, (s, d) => s + numOf(d['balance']));
  final weighted = total > 0
      ? debts.fold<double>(0, (s, d) => s + numOf(d['balance']) * costRate(d)) /
            total
      : 0.0;
  final minSum = debts.fold<double>(0, (s, d) => s + numOf(d['minPayment']));
  return DebtTotals(total, weighted, minSum);
}

class _W {
  _W(Json d)
    : id = '${d['id'] ?? ''}',
      name = '${d['name'] ?? ''}',
      balance = numOf(d['balance']),
      apr = numOf(d['apr']),
      rate = costRate(d),
      fixedMonthlyProfit = isIslamic(d) ? islamicMonthlyProfit(d) : 0,
      profitRemaining = isIslamic(d)
          ? numOf(d['totalProfit'])
          : double.infinity,
      islamic = isIslamic(d),
      minPayment = isIslamic(d) ? islamicInstalment(d) : numOf(d['minPayment']),
      extraEffect = debtExtraEffect(d),
      lockInPenaltyPct = debtLockInPenaltyPct(d);

  final String id;
  final String name;
  double balance;
  final double apr;
  final double rate;
  final double fixedMonthlyProfit;
  double profitRemaining;
  final bool islamic;
  final double minPayment;
  final String extraEffect;
  final double lockInPenaltyPct;
  double sinkingFund = 0;
  bool settledBySinkingFund = false;
  double sinkingTargetAmount = 0;
  double penaltyPaid = 0;
  int? paidAtMonth;
}

double _cfiScore(_W d) =>
    d.minPayment > 0 ? d.balance / d.minPayment : double.infinity;

int _cmp(double a, double b) => a < b ? -1 : (a > b ? 1 : 0);

List<_W> _avalancheSort(List<_W> list) {
  final out = list.where((d) => d.extraEffect != 'no_savings').toList();
  _stableSort(out, (a, b) {
    final ta = a.extraEffect == 'full_settlement_only' ? 1 : 0;
    final tb = b.extraEffect == 'full_settlement_only' ? 1 : 0;
    if (ta != tb) return ta - tb;
    final r = _cmp(b.rate, a.rate);
    if (r != 0) return r;
    return _cmp(a.balance, b.balance);
  });
  return out;
}

/// JS Array.prototype.sort is stable; Dart's List.sort isn't guaranteed to be.
void _stableSort<T>(List<T> list, int Function(T, T) cmp) {
  final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
  indexed.sort((a, b) {
    final c = cmp(a.$2, b.$2);
    return c != 0 ? c : a.$1 - b.$1;
  });
  for (var i = 0; i < list.length; i++) {
    list[i] = indexed[i].$2;
  }
}

List<_W> _rankForExtra(List<_W> active, String strategy, double extraMonthly) {
  final strat = normalizePayoffStrategy(strategy);
  if (strat == 'snowball') {
    final out = active.toList();
    _stableSort(out, (a, b) {
      final c = _cmp(a.balance, b.balance);
      return c != 0 ? c : _cmp(b.rate, a.rate);
    });
    return out;
  }
  if (strat == 'cfi') {
    final out = active.toList();
    _stableSort(out, (a, b) {
      var c = _cmp(_cfiScore(a), _cfiScore(b));
      if (c != 0) return c;
      c = _cmp(a.balance, b.balance);
      return c != 0 ? c : _cmp(b.rate, a.rate);
    });
    return out;
  }
  if (strat == 'hybrid') {
    final budget = extraMonthly > 0 ? extraMonthly : 0.0;
    if (active.length > 1 && budget > 0) {
      final quick = active
          .where(
            (d) =>
                d.extraEffect != 'full_settlement_only' &&
                d.balance <= (d.minPayment + budget) * 2 + 0.005,
          )
          .toList();
      _stableSort(quick, (a, b) {
        final c = _cmp(a.balance, b.balance);
        return c != 0 ? c : _cmp(b.rate, a.rate);
      });
      if (quick.isNotEmpty) {
        final ids = quick.toSet();
        return [
          ...quick,
          ..._avalancheSort(active.where((d) => !ids.contains(d)).toList()),
        ];
      }
    }
    return _avalancheSort(active);
  }
  return _avalancheSort(active);
}

class PayoffStep {
  const PayoffStep({
    required this.id,
    required this.name,
    required this.rate,
    required this.paidAtMonth,
    required this.settledBySinkingFund,
    this.islamic = false,
    this.extraEffect = 'reduces_interest',
    this.sinkingTargetAmount = 0,
    this.penaltyPaid = 0,
  });
  final String id;
  final String name;
  final double rate;
  final int? paidAtMonth;
  final bool settledBySinkingFund;
  final bool islamic;
  final String extraEffect;

  /// What the settlement fund had to reach (balance + lock-in penalty).
  final double sinkingTargetAmount;
  final double penaltyPaid;
}

/// The debt extra cash goes to first, as it stood before the plan ran. (The
/// web returned the same object after the run, so its balance read RM 0.00
/// and its cash-flow index 0.0; the port keeps the starting figures.)
class PayoffTarget {
  const PayoffTarget({
    required this.id,
    required this.name,
    required this.rate,
    required this.islamic,
    required this.extraEffect,
    required this.balance,
    required this.minPayment,
  });
  final String id;
  final String name;
  final double rate;
  final bool islamic;
  final String extraEffect;
  final double balance;
  final double minPayment;

  /// payoffCfiScore: balance ÷ minimum, the smaller the sooner it frees cash.
  double get cfiScore =>
      minPayment > 0 ? balance / minPayment : double.infinity;
}

class PayoffResult {
  const PayoffResult({
    required this.strategy,
    required this.months,
    required this.totalInterest,
    required this.totalPenalty,
    required this.order,
    required this.infeasible,
    this.target,
  });
  final String strategy;
  final int months;
  final double totalInterest;
  final double totalPenalty;
  final List<PayoffStep> order;
  final bool infeasible;
  final PayoffTarget? target;

  String? get targetId => target?.id;

  /// The first debt the plan clears (the order's head).
  PayoffStep? get firstCleared => order.isEmpty ? null : order.first;

  /// Debts cleared in one go from a settlement fund, in clearing order.
  List<PayoffStep> get sinkingTargets => [
    for (final d in order)
      if (d.settledBySinkingFund) d,
  ];
}

PayoffResult simulatePayoff(
  List<Json> debts,
  double extraMonthly,
  String strategy,
) {
  final strat = normalizePayoffStrategy(strategy);
  final extra = extraMonthly > 0 ? extraMonthly : 0.0;
  final working = [for (final d in debts) _W(d)]
      .where((d) => d.balance > 0)
      .toList();

  if (working.isEmpty) {
    return PayoffResult(
      strategy: strat,
      months: 0,
      totalInterest: 0,
      totalPenalty: 0,
      order: const [],
      infeasible: false,
    );
  }

  final first = _rankForExtra(working, strat, extra).firstOrNull;
  final initialTarget = first == null
      ? null
      : PayoffTarget(
          id: first.id,
          name: first.name,
          rate: first.rate,
          islamic: first.islamic,
          extraEffect: first.extraEffect,
          balance: first.balance,
          minPayment: first.minPayment,
        );
  final initialMinSum = working.fold<double>(0, (s, d) => s + d.minPayment);
  var month = 0;
  var totalInterest = 0.0;
  var totalPenalty = 0.0;
  var infeasible = false;
  var carriedCash = 0.0;

  while (working.any((d) => d.balance > 0.005)) {
    month += 1;
    if (month > maxMonths) {
      infeasible = true;
      break;
    }

    // 1. Accrue this month's interest / contracted profit on active balances.
    for (final d in working) {
      if (d.balance <= 0) continue;
      final charge = d.islamic
          ? (d.fixedMonthlyProfit < d.profitRemaining
                ? d.fixedMonthlyProfit
                : d.profitRemaining)
          : d.balance * (d.apr / 100 / 12);
      if (d.islamic) d.profitRemaining -= charge;
      d.balance += charge;
      totalInterest += charge;
    }

    final monthlyBudget = initialMinSum + extra;
    if (monthlyBudget <= 0) {
      infeasible = true;
      break;
    }

    var pool = monthlyBudget + carriedCash;
    carriedCash = 0;

    // 2. Pay scheduled minimum on every active debt first.
    for (final d in working) {
      if (d.balance <= 0) continue;
      var pay = d.minPayment;
      if (d.balance < pay) pay = d.balance;
      if (pool < pay) pay = pool;
      d.balance -= pay;
      pool -= pay;
      if (d.balance <= 0.005) {
        d.balance = 0;
        d.paidAtMonth = month;
        if (d.sinkingFund > 0) {
          pool += d.sinkingFund;
          d.sinkingFund = 0;
        }
      }
    }

    // 3. Allocate surplus according to the strategy and extraEffect rules.
    var guard = 0;
    while (pool > 0.005 && guard++ < working.length + 4) {
      final active = working.where((d) => d.balance > 0.005).toList();
      if (active.isEmpty) break;
      final target = _rankForExtra(active, strat, extra).firstOrNull;
      if (target == null) break;

      if (target.extraEffect == 'full_settlement_only') {
        target.sinkingFund += pool;
        pool = 0;
        final penalty = target.balance * (target.lockInPenaltyPct / 100);
        final settlementCost = target.balance + penalty;
        if (target.sinkingFund >= settlementCost - 0.005) {
          final leftover = target.sinkingFund - settlementCost;
          target.sinkingTargetAmount = double.parse(
            settlementCost.toStringAsFixed(2),
          );
          target.penaltyPaid += penalty;
          totalPenalty += penalty;
          totalInterest += penalty;
          target.sinkingFund = 0;
          target.balance = 0;
          target.paidAtMonth = month;
          target.settledBySinkingFund = true;
          pool += leftover > 0 ? leftover : 0;
        } else {
          break; // keep accumulating in the sinking fund next month
        }
      } else {
        final pay = pool < target.balance ? pool : target.balance;
        target.balance -= pay;
        pool -= pay;
        if (target.balance <= 0.005) {
          target.balance = 0;
          target.paidAtMonth = month;
        }
      }
    }
  }

  final ordered = working.toList();
  _stableSort(
    ordered,
    (a, b) => _cmp(
      (a.paidAtMonth ?? double.maxFinite).toDouble(),
      (b.paidAtMonth ?? double.maxFinite).toDouble(),
    ),
  );
  return PayoffResult(
    strategy: strat,
    months: month,
    totalInterest: totalInterest,
    totalPenalty: totalPenalty,
    infeasible: infeasible,
    target: initialTarget,
    order: [
      for (final d in ordered)
        PayoffStep(
          id: d.id,
          name: d.name,
          rate: d.rate,
          paidAtMonth: d.paidAtMonth,
          settledBySinkingFund: d.settledBySinkingFund,
          islamic: d.islamic,
          extraEffect: d.extraEffect,
          sinkingTargetAmount: d.sinkingTargetAmount,
          penaltyPaid: double.parse(d.penaltyPaid.toStringAsFixed(2)),
        ),
    ],
  );
}

/// Which vocabulary portfolio-level figures use (portfolioVoice): decided by
/// what the person holds. Pay-later plans carry no charge and get no vote.
String portfolioVoice(List<Json> debts) {
  var islamic = 0, conventional = 0;
  for (final d in debts) {
    if (isIslamic(d)) {
      islamic++;
    } else if (d['kind'] != 'installment') {
      conventional++;
    }
  }
  if (islamic > 0 && conventional > 0) return 'mixed';
  if (islamic > 0) return 'islamic';
  return 'conventional';
}

/// TERMS in script.js: interest words for conventional debts, profit words
/// for Islamic financing, both for a mix.
Map<String, Map<String, String>> get debtTerms => {
  'conventional': {
    'rateField': tr('APR (%)'),
    'rateShort': 'APR',
    'weightedRate': tr('weighted APR'),
    'totalInterest': tr('Total interest'),
    'stallNoun': tr('interest'),
    'belowRate': tr('payments below interest — debt growing'),
    'unreachable': tr(
      'Payments too low to cover interest — debt-free date unreachable.',
    ),
  },
  'islamic': {
    'rateField': tr('Profit rate (%)'),
    'rateShort': tr('Profit rate'),
    'weightedRate': tr('weighted profit rate'),
    'totalInterest': tr('Total profit charged'),
    'stallNoun': tr('profit charges'),
    'belowRate': tr('payments below profit charges — debt growing'),
    'unreachable': tr(
      'Payments too low to cover profit charges — debt-free date unreachable.',
    ),
  },
  'mixed': {
    'rateField': tr('Rate (%)'),
    'rateShort': tr('Rate'),
    'weightedRate': tr('weighted rate'),
    'totalInterest': tr('Total interest + profit'),
    'stallNoun': tr('interest and profit charges'),
    'belowRate': tr('payments below interest and profit — debt growing'),
    'unreachable': tr(
      'Payments too low to cover interest and profit charges — debt-free date unreachable.',
    ),
  },
};

/// A portfolio-level label (T(key) in script.js).
String portfolioTerm(List<Json> debts, String key) =>
    debtTerms[portfolioVoice(debts)]![key] ??
    debtTerms['conventional']![key] ??
    '';

/// snapshotCurrentMinSum (script.js, run on every render): keep this month's
/// minimum payments in `monthlyMinSums`, so paying a debt off later in the
/// month doesn't rewrite what the month owed. A zero never overwrites an
/// earlier figure. The next save keeps it.
void snapshotCurrentMinSum(DuitfulState s, DateTime now) {
  final m = monthIso(now);
  final cur = debtTotals(s.debts).minSum;
  final mins = s.monthlyMinSums;
  if (cur > 0 || mins[m] == null) {
    mins[m] = cur == cur.truncateToDouble() ? cur.toInt() : cur;
  }
}

/// One debt's row in "What if I pay a lump sum?" (simulateWindfall).
class WindfallOption {
  const WindfallOption({
    required this.id,
    required this.name,
    required this.extraEffect,
    required this.eligible,
    required this.reason,
    this.shortfall = 0,
    this.settlementCost = 0,
    this.applied = 0,
    this.clearedNow = false,
    this.interestSaved = 0,
    this.penalty = 0,
    this.netSaved = 0,
    this.monthsSaved = 0,
    this.freedMonthly = 0,
  });
  final String id;
  final String name;
  final String extraEffect;
  final bool eligible;

  /// needs_full_settlement, no_savings, penalty_exceeds_savings or ok.
  final String reason;
  final double shortfall;
  final double settlementCost;
  final double applied;
  final bool clearedNow;
  final double interestSaved;
  final double penalty;
  final double netSaved;
  final int monthsSaved;
  final double freedMonthly;

  bool get penaltyExceedsSavings => penalty > 0 && netSaved <= 0;
}

class WindfallResult {
  const WindfallResult(this.baseline, this.lumpSum, this.options, this.best);
  final PayoffResult baseline;
  final double lumpSum;

  /// Best first: eligible rows by net saving, then months, then cash freed.
  final List<WindfallOption> options;
  final WindfallOption? best;
}

double _fixed2(double x) => double.parse(x.toStringAsFixed(2));

/// simulateWindfall: a one-off lump sum tried on each active debt, keeping
/// to how extra payments work on it (a full-settlement-only loan needs the
/// whole balance plus its lock-in penalty; a no-savings plan saves nothing
/// but can still free its monthly bill).
WindfallResult simulateWindfall(
  List<Json> debts,
  double extraMonthly,
  double lumpSum,
  String strategy,
) {
  final strat = normalizePayoffStrategy(strategy);
  final lump = lumpSum > 0 ? lumpSum : 0.0;
  final active = [
    for (final d in debts)
      if (numOf(d['balance']) > 0) d,
  ];
  final baseline = simulatePayoff(active, extraMonthly, strat);
  if (lump <= 0 || active.isEmpty || baseline.infeasible) {
    return WindfallResult(baseline, lump, const [], null);
  }
  final options = <WindfallOption>[];
  for (final d in active) {
    final effect = debtExtraEffect(d);
    final penaltyPct = debtLockInPenaltyPct(d);
    final bal = numOf(d['balance']);
    final settlementCost = bal * (1 + penaltyPct / 100);
    final id = '${d['id'] ?? ''}';
    final name = '${d['name'] ?? ''}';
    if (effect == 'full_settlement_only' && lump + 0.005 < settlementCost) {
      options.add(
        WindfallOption(
          id: id,
          name: name,
          extraEffect: effect,
          eligible: false,
          reason: 'needs_full_settlement',
          shortfall: _fixed2(settlementCost - lump),
          settlementCost: _fixed2(settlementCost),
        ),
      );
      continue;
    }
    final applied = effect == 'full_settlement_only'
        ? bal
        : (lump < bal ? lump : bal);
    final penalty = applied * (penaltyPct / 100);
    final clearedNow = applied >= bal - 0.005;
    final next = [
      for (final x in active)
        if (identical(x, d))
          {...x, 'balance': _fixed2(bal - applied < 0 ? 0 : bal - applied)}
        else
          x,
    ];
    final after = simulatePayoff(next, extraMonthly, strat);
    final saved = baseline.totalInterest - after.totalInterest;
    final interestSaved = saved > 0 ? saved : 0.0;
    final netSaved = _fixed2(interestSaved - penalty);
    final months = baseline.months - after.months;
    final freed = clearedNow
        ? _fixed2(isIslamic(d) ? islamicInstalment(d) : numOf(d['minPayment']))
        : 0.0;
    options.add(
      WindfallOption(
        id: id,
        name: name,
        extraEffect: effect,
        eligible: effect != 'no_savings' || clearedNow,
        reason: effect == 'no_savings'
            ? 'no_savings'
            : (netSaved < 0 ? 'penalty_exceeds_savings' : 'ok'),
        applied: _fixed2(applied),
        clearedNow: clearedNow,
        interestSaved: _fixed2(interestSaved),
        penalty: _fixed2(penalty),
        netSaved: netSaved,
        monthsSaved: months > 0 ? months : 0,
        freedMonthly: freed,
      ),
    );
  }
  int rank(WindfallOption o) => o.eligible && !o.penaltyExceedsSavings ? 0 : 1;
  _stableSort(options, (a, b) {
    var c = rank(a) - rank(b);
    if (c != 0) return c;
    c = _cmp(b.netSaved, a.netSaved);
    if (c != 0) return c;
    c = b.monthsSaved - a.monthsSaved;
    if (c != 0) return c;
    return _cmp(b.freedMonthly, a.freedMonthly);
  });
  WindfallOption? best;
  for (final o in options) {
    if (o.eligible &&
        !o.penaltyExceedsSavings &&
        (o.netSaved > 0 || o.monthsSaved > 0 || o.freedMonthly > 0)) {
      best = o;
      break;
    }
  }
  return WindfallResult(baseline, lump, options, best);
}
