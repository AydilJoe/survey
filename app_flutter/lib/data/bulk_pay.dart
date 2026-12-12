// "Pay this month's minimums" (#bulk-debt-pay-dialog, openBulkDebtPayDialog
// and its Confirm in app/script.js): one row per debt with what is still
// due this month, booked as Debt-pool payments in one go. Checked against
// the web's own results in test/bulk_pay_test.dart.
//
// Better than the web: a debt with no monthly payment set says so (the web
// called it "already paid this month"), one already at zero says "Paid
// off", the balance-after line and the total follow the amounts typed and
// count only what is owed (the web showed RM 9,000.00 and booked RM
// 5,000.00), one date covers every row, and Confirm says what it paid, with
// Undo.
import 'package:duitful/i18n.dart';

import '../money.dart';
import 'debts_view.dart' show paidThisMonth;
import 'glance.dart' show toSen;
import 'js.dart';
import 'money_out.dart' show jsonNum;
import 'state.dart';
import 'upkeep.dart' show ensureDebtPool;

String _rm(double x) => formatRm(toSen(x));

class BulkRow {
  const BulkRow({
    required this.id,
    required this.name,
    required this.label,
    required this.amount,
    required this.checked,
    required this.enabled,
    required this.balance,
    required this.plain,
  });
  final String id;
  final String name;

  /// The line under the name.
  final String label;

  /// The amount box as it opens ("0.00" style), or '' for none.
  final String amount;
  final bool checked;

  /// False for a row with nothing to pay (paid this month, paid off).
  final bool enabled;
  final double balance;

  /// The "Balance after" case, whose line follows the amount typed.
  final bool plain;
}

List<Json> _debts(Json st) => [
  for (final d in (st['debts'] as List? ?? const []))
    if (d is Map) d.cast<String, Object?>(),
];

List<BulkRow> bulkPayRows(Json st, DateTime now) {
  final month = monthIso(now);
  return [
    for (final d in _debts(st))
      _row(d, paidThisMonth(st, jsString(d['id']), month)),
  ];
}

BulkRow _row(Json d, double paid) {
  final id = jsString(d['id']);
  final name = jsString(d['name']);
  final balance = numOf(d['balance']);
  final min = numOf(d['minPayment']);
  BulkRow make(
    String label,
    String amount,
    bool checked,
    bool enabled, {
    bool plain = false,
  }) => BulkRow(
    id: id,
    name: name,
    label: label,
    amount: amount,
    checked: checked,
    enabled: enabled,
    balance: balance,
    plain: plain,
  );
  if (balance <= 0) return make(tr('Paid off'), '', false, false);
  if (min <= 0) return make(tr('No monthly payment set'), '', false, true);
  if (paid >= min) {
    return make(tr('✓ already paid this month'), '0.00', false, false);
  }
  final remaining = min - paid;
  final amount = remaining < balance ? remaining : balance;
  if (paid > 0) {
    return make(
      tr('{a} still due (you\'ve paid {b} this month)', {
        'a': _rm(remaining),
        'b': _rm(paid),
      }),
      amount.toStringAsFixed(2),
      true,
      true,
    );
  }
  return make(
    bulkBalanceAfter(balance, amount),
    amount.toStringAsFixed(2),
    true,
    true,
    plain: true,
  );
}

/// "Balance after: RM x" for an amount (never below zero).
String bulkBalanceAfter(double balance, double amount) {
  final a = amount.isFinite && amount > 0 ? amount : 0.0;
  final after = balance - a;
  return tr('Balance after: {a}', {'a': _rm(after > 0 ? after : 0)});
}

/// What a row would book: what was typed, at most what is owed.
double bulkApplied(BulkRow r, String typed) {
  final v = jsNumber(typed);
  if (!v.isFinite || v <= 0) return 0;
  return v < r.balance ? v : r.balance;
}

/// "Total: RM x in n entries" for the ticked rows.
String bulkTotal(List<BulkRow> rows, Map<String, String> ticked) {
  var total = 0.0;
  var n = 0;
  for (final r in rows) {
    final typed = ticked[r.id];
    if (typed == null || !r.enabled) continue;
    final a = bulkApplied(r, typed);
    if (a <= 0) continue;
    total += a;
    n++;
  }
  return trn(n, 'Total: {a} in {n} entry', 'Total: {a} in {n} entries', {
    'a': _rm(total),
  });
}

class BulkPaid {
  BulkPaid(this.count, this.total, this.toast, this._entryIds, this._before);
  final int count;
  final double total;
  final String toast;
  final Set<String> _entryIds;
  final Map<String, Object?> _before;

  void undo(Json st) {
    (st['dailyExpenses'] as List).removeWhere(
      (e) => e is Map && _entryIds.contains(e['id']),
    );
    for (final d in _debts(st)) {
      final id = jsString(d['id']);
      if (_before.containsKey(id)) d['balance'] = _before[id];
    }
  }
}

/// Confirm payments: [ticked] maps a debt id to the amount typed for it.
BulkPaid bulkPay(
  DuitfulState s,
  DateTime now,
  Map<String, String> ticked,
  String date,
  String Function() uid, {
  int? createdAt,
}) {
  final st = s.raw;
  final pool = ensureDebtPool(s, now);
  final rows = {for (final r in bulkPayRows(st, now)) r.id: r};
  final stamp = createdAt ?? DateTime.now().millisecondsSinceEpoch;
  final ids = <String>{};
  final before = <String, Object?>{};
  final names = <String>[];
  var total = 0.0;
  for (final d in _debts(st)) {
    final id = jsString(d['id']);
    final r = rows[id];
    final typed = ticked[id];
    if (r == null || typed == null || !r.enabled) continue;
    final applied = bulkApplied(r, typed);
    if (applied <= 0) continue;
    before[id] = d['balance'];
    final left = numOf(d['balance']) - applied;
    d['balance'] = jsonNum(left > 0 ? left : 0);
    final eid = uid();
    ids.add(eid);
    (st['dailyExpenses'] as List).add({
      'id': eid,
      'createdAt': stamp,
      'kind': 'debt',
      'date': date,
      'amount': jsonNum(applied),
      'debtId': id,
      'debtName': d['name'],
      'budgetPoolId': pool['id'],
      'budgetPoolName': pool['name'],
      'note': '',
    });
    names.add(jsString(d['name']));
    total += applied;
  }
  final toast = switch (names.length) {
    0 => tr('No debts paid (nothing was checked or amounts were 0).'),
    1 => '${tr('Paid {name}', {'name': names.single})} · ${_rm(total)}',
    _ => '${tr('Paid {n} debts', {'n': names.length})} · ${_rm(total)}',
  };
  return BulkPaid(names.length, total, toast, ids, before);
}
