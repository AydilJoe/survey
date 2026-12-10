// What the web app's renderAll() changes in the vault on every render, ported
// so far: the system Debt pool (ensureDebtPool) and this month's minimum
// payments (snapshotCurrentMinSum). The app runs it when the vault opens and
// after each change, before saving; later parts add their own steps
// (repeating income and bills, the streak, milestones).
import 'csv.dart' show systemDebtPoolColor, systemDebtPoolId;
import 'payoff.dart';
import 'state.dart';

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

/// The render-time upkeep, in renderAll's order.
void renderUpkeep(DuitfulState s, DateTime now) {
  ensureDebtPool(s, now);
  snapshotCurrentMinSum(s, now);
}
