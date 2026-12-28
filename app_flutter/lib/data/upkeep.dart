// What the web app's renderAll() changes in the vault on every render, ported
// so far: last month's repeating income and bills on a new month
// (autoRecurFromLastMonth), the system Debt pool (ensureDebtPool) and this
// month's minimum payments (snapshotCurrentMinSum). The app runs it when the
// vault opens and after each change, before saving; later parts add their
// own steps (the streak, milestones).
import '../split/split_mine.dart' show syncAllMine;
import 'csv.dart' show systemDebtPoolColor, systemDebtPoolId;
import 'monthly.dart';
import 'payoff.dart';
import 'state.dart';
import 'streak.dart' show streakSync, streakIso;

/// ensureDebtPool: exactly one system Debt pool, its limit the debts'
/// minimum payments. Extra copies (a bad import) are dropped.
Json ensureDebtPool(DuitfulState s, DateTime now) {
  final raw = s.raw;
  if (raw['budgetPools'] is! List) raw['budgetPools'] = <dynamic>[];
  var pools = raw['budgetPools'] as List;
  final debtPools = [
    for (final p in pools)
      if (p is Map && p['system'] == 'debt') p,
  ];
  if (debtPools.length > 1) {
    final keeper = debtPools.first;
    pools = raw['budgetPools'] = [
      for (final p in pools)
        if (!(p is Map && p['system'] == 'debt') || identical(p, keeper)) p,
    ];
  }
  Map? pool = debtPools.isEmpty ? null : debtPools.first;
  if (pool == null) {
    pool = <String, dynamic>{
      'id': systemDebtPoolId,
      'name': 'Debt',
      'limit': 0,
      'color': systemDebtPoolColor,
      'active': false,
      'rollover': false,
      'monthlyLimits': <String, dynamic>{},
      'system': 'debt',
      'createdAt': now.millisecondsSinceEpoch,
    };
    pools.add(pool);
  }
  final min = debtTotals(s.debts).minSum;
  pool['limit'] = min == min.truncateToDouble() ? min.toInt() : min;
  pool['color'] = systemDebtPoolColor;
  pool['name'] = 'Debt';
  pool['id'] = systemDebtPoolId;
  return pool.cast<String, dynamic>();
}

/// The render-time upkeep, in renderAll's order. Returns what the new-month
/// copy did, so the app can say "Copied 2 entries from November 2026."
RecurResult renderUpkeep(
  DuitfulState s,
  DateTime now, {
  String Function()? newId,
}) {
  // First, so a spend edited or deleted since carries its split along.
  syncAllMine(s.raw, now);
  final recur = autoRecurFromLastMonth(s.raw, now, newId ?? uid);
  ensureDebtPool(s, now);
  snapshotCurrentMinSum(s, now);
  // renderStreak: reconciled freezes and longest streak saved back.
  streakSync(s.raw, streakIso(now));
  return recur;
}
