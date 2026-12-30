// The Monthly tab's data side (#tab-flow in app/index.html; renderFlow,
// renderSpendCalendar, the form-expense submit, openEditDialog / editForm
// for income and bills, deleteWithUndo, #btn-copy-prev and
// autoRecurFromLastMonth in app/script.js). Checked against the web app by
// test/monthly_test.dart (tool/web_monthly_golden.mjs).
//
// Where the web app has a bug the port does better, on purpose (listed in
// docs/flutter-progress.md, "Better than the web app"):
// - Copy from previous month keeps a row's repeat switch, budget pool and
//   foreign currency; the web dropped them, so a copied rent left its pool.
// - Both copies keep the wallet; the web dropped it, so a repeating salary
//   counted as income but never reached its wallet's balance.
// - The new-month copy fills every month the app wasn't opened in (up to a
//   year); the web copied only from the calendar month before, so a month
//   away lost every repeating bill.
// - An edited amount has the same cap as a new one.
import '../dates.dart';

import 'package:duitful/i18n.dart';

import 'csv.dart' show parseDay;
import 'glance.dart' show monthYearOf, shortMonthYear, toSen;
import 'income_entry.dart' show streakTouchToday;
import 'js.dart';
import 'money_out.dart' show jsonNum, kMaxAmount, walletTagEntry;
import '../split/split_mine.dart' show setIncomeWallet;
import 'state.dart';
import 'wallets.dart' show carriedWallet;
import '../money.dart';

/// Which list a row lives in: `income` or `expenses` (Recurring expenses,
/// the Monthly bills).
enum FlowKind {
  income('income', 'Edit income'),
  bill('expenses', 'Edit expense');

  const FlowKind(this.key, this._editTitle);
  final String key;
  final String _editTitle;
  String get editTitle => tr(_editTitle);
}

List<Json> _list(Json st, FlowKind k) {
  final l = st[k.key];
  if (l is List) {
    return l.whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
  }
  return const [];
}

List<dynamic> _rawList(Json st, FlowKind k) {
  final l = st[k.key];
  if (l is List) return l;
  return st[k.key] = <dynamic>[];
}

double _num(Object? v) {
  final n = jsNumber(v);
  return n.isNaN ? 0 : n;
}

/// `${x.name}|${x.amount}`: the key both copies use to skip a row the month
/// already has.
String _key(Object? name, Object? amount) =>
    '${_jsText(name)}|${_jsText(amount)}';

String _jsText(Object? v) => switch (v) {
  null => 'null',
  num n => jsNumStr(n),
  _ => '$v',
};

/// What a copied bill costs: its planned amount when it has one (a bill paid
/// at a different figure keeps its usual one for next month).
Object? _template(Json x) {
  if (x.containsKey('plannedAmount')) {
    final p = x['plannedAmount'];
    final n = p == null ? 0.0 : jsNumber(p);
    if (n.isFinite) return jsonNum(n);
  }
  return x['amount'];
}

// ---------------------------------------------------------------- add a bill

/// The "Recurring expenses" add form. Repeat starts ticked.
class BillForm {
  const BillForm({
    required this.name,
    required this.amount,
    required this.month,
    this.day = '',
    this.repeatNext = true,
    this.pool = '',
    this.wallet = '',
  });

  final String name;
  final String amount;
  final String month;
  final String day;
  final bool repeatNext;

  /// A budget pool id, or '' for none.
  final String pool;
  final String wallet;
}

sealed class FlowResult {
  const FlowResult();
}

/// Nothing saved. [field] is the box that needs fixing: name, amount, day.
class FlowRefused extends FlowResult {
  const FlowRefused(this.field, this.message);
  final String field;
  final String message;
}

class FlowSaved extends FlowResult {
  const FlowSaved(this.entry);
  final Json entry;

  /// "Expense added: Rent".
  String get toast => tr('Expense added: {name}', {'name': entry['name']});
}

final _dayRe = RegExp(r'^\d{1,2}$');
final _monthRe = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');

FlowRefused? _check(String name, String amountText, String dayText) {
  final n = name.trim();
  if (n.isEmpty) return FlowRefused('name', tr('Give it a name.'));
  final raw = amountText.trim();
  final amount = jsNumber(raw);
  if (raw.isEmpty || !amount.isFinite || amount < 0) {
    return FlowRefused('amount', tr('Enter an amount.'));
  }
  if (amount > kMaxAmount) {
    return FlowRefused('amount', tr('That’s too large. Up to 100,000,000.'));
  }
  final d = dayText.trim();
  if (d.isNotEmpty && (!_dayRe.hasMatch(d) || parseDay(d) == null)) {
    return FlowRefused('day', tr('A day from 1 to 31.'));
  }
  return null;
}

/// Save a bill: one `expenses` row like the web app, tagged to the pool
/// picked (never the Debt pool) and the wallet; the day counts as logged.
FlowResult addBill(
  Json st,
  BillForm f, {
  required String id,
  required String today,
  required String selectedMonth,
}) {
  final refused = _check(f.name, f.amount, f.day);
  if (refused != null) return refused;
  final entry = <String, dynamic>{
    'id': id,
    'name': f.name.trim(),
    'amount': jsonNum(jsNumber(f.amount.trim())),
    'month': _monthRe.hasMatch(f.month) ? f.month : selectedMonth,
    'day': parseDay(f.day.trim()),
    'repeatNext': f.repeatNext,
  };
  if (f.pool.isNotEmpty) {
    final pool = _pool(st, f.pool);
    if (pool != null && pool['system'] != 'debt') {
      entry['budgetPoolId'] = pool['id'];
      entry['budgetPoolName'] = pool['name'];
    }
  }
  walletTagEntry(st, entry, f.wallet);
  _rawList(st, FlowKind.bill).add(entry);
  streakTouchToday(st, today);
  return FlowSaved(entry);
}

Json? _pool(Json st, String id) {
  final pools = st['budgetPools'];
  if (pools is! List) return null;
  for (final p in pools) {
    if (p is Map && p['id'] == id) return p.cast<String, dynamic>();
  }
  return null;
}

// ---------------------------------------------------------------- edit

/// The edit sheet's fields as the web app fills them in.
class FlowEditForm {
  const FlowEditForm({
    required this.name,
    required this.amount,
    required this.month,
    required this.day,
    required this.repeatNext,
    this.pool,
    this.wallet,
  });

  /// What the sheet starts with for [row].
  factory FlowEditForm.of(Json row) => FlowEditForm(
    name: '${row['name'] ?? ''}',
    amount: _jsText(row['amount']) == 'null' ? '' : _jsText(row['amount']),
    month: row['month'] is String ? row['month'] as String : '',
    day: row['day'] is num ? jsNumStr(row['day'] as num) : '',
    repeatNext: row['repeatNext'] != false,
  );

  final String name;
  final String amount;
  final String month;
  final String day;
  final bool repeatNext;

  /// Bills only: null while the pool picker was never opened (the row keeps
  /// its pool); '' for none; else a pool id.
  final String? pool;

  /// Income only: null while the wallet wasn't changed; '' for none.
  final String? wallet;

  FlowEditForm copyWith({
    String? name,
    String? amount,
    String? month,
    String? day,
    bool? repeatNext,
    String? pool,
    String? wallet,
  }) => FlowEditForm(
    name: name ?? this.name,
    amount: amount ?? this.amount,
    month: month ?? this.month,
    day: day ?? this.day,
    repeatNext: repeatNext ?? this.repeatNext,
    pool: pool ?? this.pool,
    wallet: wallet ?? this.wallet,
  );
}

Json? flowRow(Json st, FlowKind k, String id) {
  for (final x in _list(st, k)) {
    if (x['id'] == id) return x;
  }
  return null;
}

/// "Budget pool: Housing" / "(none)" and whether the pool was deleted, as
/// the edit sheet's pool line says.
String flowPoolLine(Json st, Json row) {
  final id = row['budgetPoolId'];
  if (id == null || id == '') return '(none)';
  final pool = _pool(st, '$id');
  if (pool != null) return '${pool['name']}';
  return '${row['budgetPoolName'] ?? '(unknown)'} (deleted)';
}

/// "Originally USD 100.00 @ rate 4.2000 on 2026-11-02. …" for a row entered
/// in another currency, else null.
String? flowFxHint(Json row) {
  final fx = row['fx'];
  if (fx is! Map) return null;
  final at = fx['fetched_at'];
  final date = at is String && at.isNotEmpty
      ? (at.length > 10 ? at.substring(0, 10) : at)
      : tr('entry day');
  return tr(
    'Originally {orig} @ rate {rate} on {date}. Editing the amount overrides '
    'the converted value but does not change the original.',
    {
      'orig': '${fx['code']} ${jsToFixed(jsNumber(fx['amount']), 2)}',
      'rate': jsToFixed(jsNumber(fx['rate']), 4),
      'date': date,
    },
  );
}

/// Save the edit sheet. Its fx block is kept as it was.
FlowResult editFlowRow(Json st, FlowKind k, String id, FlowEditForm f) {
  final it = flowRow(st, k, id);
  if (it == null) return FlowRefused('gone', tr('That row is gone.'));
  final refused = _check(f.name, f.amount, f.day);
  if (refused != null) return refused;
  // First: a split repayment is found by its amount and day.
  if (k == FlowKind.income && f.wallet != null) {
    setIncomeWallet(st, it, f.wallet!);
    it.remove('walletNext');
  }
  it['name'] = f.name.trim();
  it['amount'] = jsonNum(jsNumber(f.amount.trim()));
  if (_monthRe.hasMatch(f.month)) it['month'] = f.month;
  it['day'] = parseDay(f.day.trim());
  it['repeatNext'] = f.repeatNext;
  if (k == FlowKind.bill && f.pool != null) {
    if (f.pool!.isEmpty) {
      it.remove('budgetPoolId');
      it.remove('budgetPoolName');
    } else {
      final pool = _pool(st, f.pool!);
      if (pool != null) {
        it['budgetPoolId'] = pool['id'];
        it['budgetPoolName'] = pool['name'];
      }
    }
  }
  return FlowSaved(it);
}

// ---------------------------------------------------------------- delete

/// A deleted row and where it sat, so Undo puts it back.
class FlowDeleted {
  const FlowDeleted(this.kind, this.index, this.row);
  final FlowKind kind;
  final int index;
  final Json row;

  /// "Deleted Rent".
  String get toast => tr('Deleted {name}', {'name': row['name']});

  void undo(Json st) {
    final l = _rawList(st, kind);
    l.insert(index.clamp(0, l.length), row);
  }
}

FlowDeleted? deleteFlowRow(Json st, FlowKind k, String id) {
  final l = _rawList(st, k);
  final i = l.indexWhere((x) => x is Map && x['id'] == id);
  if (i < 0) return null;
  final row = (l.removeAt(i) as Map).cast<String, dynamic>();
  return FlowDeleted(k, i, row);
}

// ------------------------------------------------------------------- paid

/// A bill just marked paid, or put back to unpaid, with its row as it was.
class BillMarked {
  const BillMarked(this.id, this.before, this.toast);
  final String id;
  final Json before;
  final String toast;

  void undo(Json st) {
    final it = flowRow(st, FlowKind.bill, id);
    if (it == null) return;
    it
      ..clear()
      ..addAll(before);
  }
}

/// Marks this month's bill paid on [date] (ISO). A different figure becomes
/// the month's amount and the planned one is kept for the next copy, as a
/// statement import does. Nothing is added to daily spending: the bill is
/// already in the month's total.
BillMarked? markBillPaid(Json st, String id, double amount, String date) {
  final it = flowRow(st, FlowKind.bill, id);
  if (it == null || !amount.isFinite || amount <= 0) return null;
  if (amount > kMaxAmount) return null;
  final before = Json.from(it);
  final planned = jsNumber(it['plannedAmount'] ?? it['amount']);
  if (planned.isFinite && (planned - amount).abs() >= 0.01) {
    it['plannedAmount'] = planned;
  }
  it['amount'] = amount;
  it['paidDate'] = date;
  return BillMarked(
    id,
    before,
    tr('{name} marked as paid', {'name': it['name'] ?? ''}),
  );
}

/// Takes the paid mark off again; the amount stays.
BillMarked? markBillUnpaid(Json st, String id) {
  final it = flowRow(st, FlowKind.bill, id);
  if (it == null || !it.containsKey('paidDate')) return null;
  final before = Json.from(it);
  it.remove('paidDate');
  return BillMarked(
    id,
    before,
    tr('{name} marked as not paid', {'name': it['name'] ?? ''}),
  );
}

// ---------------------------------------------------------------- copying

/// The rows "Copy from previous month" would add to [month]: every income
/// and bill of the month before that [month] doesn't already have (same name
/// and amount), keeping its repeat switch, pool, foreign currency and wallet.
List<(FlowKind, Json)> _copyPlan(Json st, String month) {
  final prev = shiftMonth(month, -1);
  final plan = <(FlowKind, Json)>[];
  for (final k in FlowKind.values) {
    final rows = _list(st, k);
    final have = {
      for (final x in rows)
        if (x['month'] == month) _key(x['name'], x['amount']),
    };
    for (final x in rows.where((x) => x['month'] == prev)) {
      final amount = k == FlowKind.bill ? _template(x) : x['amount'];
      final key = _key(x['name'], amount);
      if (have.contains(key)) continue;
      plan.add((
        k,
        _carried(st, x, amount, month, repeat: x['repeatNext'] != false),
      ));
      have.add(key);
    }
  }
  return plan;
}

/// A copy of [x] for [month]: what both copies carry across.
Json _carried(
  Json st,
  Json x,
  Object? amount,
  String month, {
  required bool repeat,
}) {
  final fx = x['fx'];
  final pool = x['budgetPoolId'];
  return <String, dynamic>{
    'name': x['name'],
    'amount': amount,
    'month': month,
    'day': x['day'],
    'repeatNext': repeat,
    if (fx != null && fx != false && fx != '' && fx != 0)
      'fx': fx is Map ? Map<String, dynamic>.from(fx) : fx,
    if (pool != null && pool != false && pool != '' && pool != 0) ...{
      'budgetPoolId': pool,
      'budgetPoolName': x['budgetPoolName'],
    },
    ...carriedWallet(st, x),
  };
}

/// How many rows Copy from previous month would add: the button shows only
/// when it would do something.
int copyPrevCount(Json st, String month) => _copyPlan(st, month).length;

/// What a copy added, so its toast can offer Undo.
class FlowCopied {
  const FlowCopied(this.from, this.ids);

  /// The month copied from.
  final String from;
  final List<String> ids;

  int get count => ids.length;

  /// "Copied 3 entries from November 2026."
  String get toast => trn(
    count,
    'Copied {n} entry from {month}.',
    'Copied {n} entries from {month}.',
    {'month': monthYearOf(from)},
  );

  void undo(Json st) {
    for (final k in FlowKind.values) {
      _rawList(st, k).removeWhere((x) => x is Map && ids.contains(x['id']));
    }
  }
}

/// "Copy from previous month": adds [_copyPlan]'s rows, ids from [newId].
FlowCopied copyFromPrevious(Json st, String month, String Function() newId) {
  final ids = <String>[];
  for (final (k, row) in _copyPlan(st, month)) {
    final id = newId();
    _rawList(st, k).add(<String, dynamic>{'id': id, ...row});
    ids.add(id);
  }
  return FlowCopied(shiftMonth(month, -1), ids);
}

/// The hint under the copy button.
String copyPrevHint(String month) => tr(
  'Copies entries from {from} that aren\'t already in {to}.',
  {'from': monthYearOf(shiftMonth(month, -1)), 'to': monthYearOf(month)},
);

String copyPrevNothing(String month) => tr(
  'Nothing to copy — {m} already has those entries.',
  {'m': monthYearOf(month)},
);

class RecurResult {
  const RecurResult(this.copied, this.fromMonth, [this.into = const []]);
  final int copied;

  /// The calendar month before this one (the web's "from").
  final String? fromMonth;

  /// The months that got rows, oldest first: more than one after a month or
  /// more away.
  final List<String> into;

  /// "Copied 2 entries from November 2026.", or "Copied 4 entries into
  /// November 2026 and December 2026." after a month away; null when nothing
  /// was copied.
  String? get toast {
    if (copied == 0) return null;
    if (into.length < 2) {
      return trn(
        copied,
        'Copied {n} entry from {month}.',
        'Copied {n} entries from {month}.',
        {'month': monthYearOf(fromMonth!)},
      );
    }
    final vars = {
      'first': monthYearOf(into.first),
      'last': monthYearOf(into.last),
    };
    return into.length == 2
        ? trn(
            copied,
            'Copied {n} entry into {first} and {last}.',
            'Copied {n} entries into {first} and {last}.',
            vars,
          )
        : trn(
            copied,
            'Copied {n} entry into {first} to {last}.',
            'Copied {n} entries into {first} to {last}.',
            vars,
          );
  }
}

/// How far back a new-month copy fills months the app wasn't opened in.
const kRecurMaxMonths = 12;

final _monthIsoRe = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');

/// autoRecurFromLastMonth: the first time the app opens in a new month, the
/// repeating income and bills come across (never twice: the pointer moves
/// first). The very first open only records the month. Every month since the
/// last open is filled in turn (up to [kRecurMaxMonths]), each from the one
/// before it, so a month away doesn't drop the rent.
RecurResult autoRecurFromLastMonth(
  Json st,
  DateTime now,
  String Function() newId,
) {
  final cur = monthIso(now);
  final last = st['lastOpenedMonth'];
  if (last == null || last == '') {
    st['lastOpenedMonth'] = cur;
    return const RecurResult(0, null);
  }
  if (last == cur) return const RecurResult(0, null);
  st['lastOpenedMonth'] = cur;
  final prev = shiftMonth(cur, -1);
  // The months to fill: after the last open, at most a year, always this one.
  var start = last is String && _monthIsoRe.hasMatch(last)
      ? shiftMonth(last, 1)
      : cur;
  final earliest = shiftMonth(cur, 1 - kRecurMaxMonths);
  if (start.compareTo(earliest) < 0) start = earliest;
  if (start.compareTo(cur) > 0) start = cur;
  var copied = 0;
  final into = <String>[];
  for (var m = start; m.compareTo(cur) <= 0; m = shiftMonth(m, 1)) {
    final n = _recurInto(st, m, newId);
    if (n > 0) into.add(m);
    copied += n;
  }
  return RecurResult(copied, prev, into);
}

/// One month of the new-month copy: the repeating rows of the month before
/// [month] that [month] doesn't have yet.
int _recurInto(Json st, String month, String Function() newId) {
  final from = shiftMonth(month, -1);
  var copied = 0;
  for (final k in FlowKind.values) {
    final rows = _list(st, k);
    final have = {
      for (final x in rows)
        if (x['month'] == month) _key(x['name'], x['amount']),
    };
    for (final x in rows.where(
      (x) => x['month'] == from && x['repeatNext'] != false,
    )) {
      final amount = k == FlowKind.bill ? _template(x) : x['amount'];
      final key = _key(x['name'], amount);
      if (have.contains(key)) continue;
      _rawList(st, k).add(<String, dynamic>{
        'id': newId(),
        ..._carried(st, x, amount, month, repeat: true),
      });
      have.add(key);
      copied++;
    }
  }
  return copied;
}

// ---------------------------------------------------------------- the lists

/// One row of the Income or Recurring expenses list.
class FlowRow {
  const FlowRow({
    required this.id,
    required this.day,
    required this.dayClass,
    required this.name,
    required this.amount,
    this.paidOn,
    this.fx,
  });

  final String id;

  /// The day chip: "8", or '' for none.
  final String day;

  /// past / today / soon (this month only), '' otherwise, `day-chip-empty`
  /// with no day.
  final String dayClass;
  final String name;

  /// "RM 1,200.00".
  final String amount;

  /// A bill marked paid: the date it was paid.
  final String? paidOn;

  /// "USD 100 @ 4.2000" for a row entered in another currency.
  final String? fx;
}

/// dayClass: how close a pay / due day is, this month only.
String flowDayClass(num day, String month, DateTime now) {
  if (month != monthIso(now)) return '';
  final today = now.day;
  if (day == today) return 'today';
  if (day < today) return 'past';
  if (day - today <= 3) return 'soon';
  return '';
}

/// A month's rows, by day (no day last), in the order added otherwise.
List<FlowRow> flowRows(Json st, FlowKind k, String month, DateTime now) {
  final rows = [
    for (final x in _list(st, k))
      if (x['month'] == month) x,
  ];
  num dayOf(Json x) =>
      x['day'] is num && (x['day'] as num).isFinite ? x['day'] as num : 999;
  final order = [for (var i = 0; i < rows.length; i++) i]
    ..sort((a, b) {
      final c = dayOf(rows[a]).compareTo(dayOf(rows[b]));
      return c != 0 ? c : a.compareTo(b);
    });
  return [
    for (final i in order)
      () {
        final x = rows[i];
        final day =
            x['day'] is num && (x['day'] as num).isFinite && x['day'] != 0
            ? x['day'] as num
            : null;
        final fx = x['fx'];
        return FlowRow(
          id: '${x['id']}',
          day: day == null ? '' : jsNumStr(day),
          dayClass: day == null
              ? 'day-chip-empty'
              : flowDayClass(day, month, now),
          name: '${x['name']}',
          amount: formatRm(toSen(_num(x['amount']))),
          paidOn:
              k == FlowKind.bill &&
                  x['paidDate'] is String &&
                  (x['paidDate'] as String).isNotEmpty
              ? x['paidDate'] as String
              : null,
          fx: fx is Map && fx['code'] != null && fx['code'] != ''
              ? '${fx['code']} ${jsToFixed(jsNumber(fx['amount']), 2).replaceFirst(RegExp(r'\.00$'), '')} @ ${jsToFixed(jsNumber(fx['rate']), 4)}'
              : null,
        );
      }(),
  ];
}

/// The list's Total line.
String flowTotal(Json st, FlowKind k, String month) {
  var sum = 0.0;
  for (final x in _list(st, k)) {
    if (x['month'] == month) sum += _num(x['amount']);
  }
  return formatRm(toSen(sum));
}

/// Whether "Copy from previous month" shows: the month before has rows.
bool flowCanCopy(Json st, String month) {
  final prev = shiftMonth(month, -1);
  return FlowKind.values.any(
    (k) => _list(st, k).any((x) => x['month'] == prev),
  );
}

/// The add buttons: "Add income", or "Add income to Nov 2026" for another
/// month.
String flowAddLabel(FlowKind k, String month, DateTime now) {
  final what = k == FlowKind.income ? tr('Add income') : tr('Add expense');
  if (month == monthIso(now)) return what;
  final p = month.split('-');
  final m = shortMonthYear(DateTime(int.parse(p[0]), int.parse(p[1])));
  return k == FlowKind.income
      ? tr('Add income to {month}', {'month': m})
      : tr('Add expense to {month}', {'month': m});
}

String flowEmpty(FlowKind k) => k == FlowKind.income
    ? tr('No income entries for this month.')
    : tr('No expense entries for this month.');

// ---------------------------------------------------------------- calendar

class CalDay {
  const CalDay({
    required this.date,
    required this.day,
    required this.amount,
    required this.heat,
    required this.today,
  });

  final String date;
  final int day;

  /// Everything paid out that day: spends, debt payments, savings.
  final double amount;

  /// 0 for a quiet day, else 1–4 against the month's heaviest day.
  final int heat;
  final bool today;

  /// The figure in the cell: whole units, thousands as "1.2k"; null on a
  /// day with nothing.
  String? get compact {
    if (amount <= 0) return null;
    if (amount >= 1000) {
      final k = jsToFixed(amount / 1000, amount >= 10000 ? 0 : 1);
      return '${k.endsWith('.0') ? k.substring(0, k.length - 2) : k}k';
    }
    return jsNumStr(_jsRound(amount));
  }

  /// "2026-12-03, spent RM 1,500.00" / "…, no spending".
  String get semantics => amount > 0
      ? tr('{date}, spent {a}', {'date': date, 'a': formatRm(toSen(amount))})
      : tr('{date}, no spending', {'date': date});
}

/// Math.round: halves go up (towards +∞).
int _jsRound(double x) => (x + 0.5).floor();

class SpendCalendar {
  const SpendCalendar(this.offset, this.days, this.total);

  /// Blank cells before the 1st (weeks start on Monday).
  final int offset;
  final List<CalDay> days;
  final double total;

  /// "RM 17,086.50 this month", or '' with nothing spent.
  String get totalText =>
      total > 0 ? tr('{a} this month', {'a': formatRm(toSen(total))}) : '';
}

SpendCalendar spendCalendar(Json st, String month, DateTime now) {
  final p = month.split('-');
  final y = int.parse(p[0]), m = int.parse(p[1]);
  final daysIn = DateTime(y, m + 1, 0).day;
  final offset = (DateTime(y, m).weekday + 6) % 7;
  final byDay = <String, double>{};
  for (final e in _entries(st)) {
    final d = e['date'];
    if (d is! String || d.isEmpty || !d.startsWith(month)) continue;
    byDay[d] = (byDay[d] ?? 0) + _num(e['amount']);
  }
  final total = byDay.values.fold(0.0, (a, b) => a + b);
  final maxDay = byDay.values.fold(0.0, (a, b) => b > a ? b : a);
  final today = dayIso(now);
  return SpendCalendar(offset, [
    for (var d = 1; d <= daysIn; d++)
      () {
        final iso = '$month-${'$d'.padLeft(2, '0')}';
        final amt = byDay[iso] ?? 0;
        var heat = 0;
        if (amt > 0 && maxDay > 0) {
          final r = amt / maxDay;
          heat = r > 0.75
              ? 4
              : r > 0.5
              ? 3
              : r > 0.25
              ? 2
              : 1;
        }
        return CalDay(
          date: iso,
          day: d,
          amount: amt,
          heat: heat,
          today: iso == today,
        );
      }(),
  ], total);
}

List<Json> _entries(Json st) {
  final l = st['dailyExpenses'];
  if (l is! List) return const [];
  return l.whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
}

/// The panel under the calendar for a tapped day.
class CalPanel {
  const CalPanel(this.title, this.total, this.rows);

  /// "Today", "Yesterday", "Wed, 2 Dec" (the year added for another year).
  final String title;

  /// "RM 62.00", or '' on a day with nothing.
  final String total;

  /// (what, how much), newest first.
  final List<(String, String)> rows;
}

/// formatDayLabel.
String dayTitle(String iso, DateTime now) {
  final p = iso.split('-').map(int.tryParse).toList();
  if (p.length != 3 || p.any((x) => x == null || x == 0)) return iso;
  final d = DateTime(p[0]!, p[1]!, p[2]!);
  final today = DateTime(now.year, now.month, now.day);
  final diff = (today.difference(d).inHours / 24).round();
  if (diff == 0) return tr('Today');
  if (diff == 1) return tr('Yesterday');
  return d.year != now.year
      ? weekdayDayMonthYear(d)
      : weekdayDayMonth(d, comma: true);
}

CalPanel calPanel(Json st, String iso, DateTime now) {
  final all = _entries(st);
  final picked = [
    for (var i = 0; i < all.length; i++)
      if (all[i]['date'] == iso) i,
  ];
  num created(Json e) => e['createdAt'] is num ? e['createdAt'] as num : 0;
  picked.sort((a, b) {
    final c = created(all[b]).compareTo(created(all[a]));
    return c != 0 ? c : a.compareTo(b);
  });
  final debts = st['debts'] is List ? st['debts'] as List : const [];
  final goals = st['savings'] is List ? st['savings'] as List : const [];
  String? nameIn(List l, Object? id) {
    for (final x in l) {
      if (x is Map && x['id'] == id) {
        return x['name'] == null ? null : '${x['name']}';
      }
    }
    return null;
  }

  String? text(Object? v) => v == null || v == '' ? null : '$v';
  var sum = 0.0;
  final rows = <(String, String)>[];
  for (final i in picked) {
    final e = all[i];
    String label;
    if (e['kind'] == 'debt') {
      label =
          '↓ ${text(nameIn(debts, e['debtId'])) ?? text(e['debtName']) ?? 'Debt payment'}';
    } else if (e['kind'] == 'saving') {
      label =
          '↑ ${text(nameIn(goals, e['savingId'])) ?? text(e['savingName']) ?? 'Savings'}';
    } else {
      label = text(e['category']) ?? 'Others';
    }
    final note = text(e['note']);
    if (note != null) label += ' · $note';
    final amount = _num(e['amount']);
    sum += amount;
    rows.add((label, formatRm(toSen(amount))));
  }
  return CalPanel(
    dayTitle(iso, now),
    rows.isEmpty ? '' : formatRm(toSen(sum)),
    rows,
  );
}

// ---------------------------------------------------------------- numbers

/// Number.prototype.toFixed: the nearer of the two, the larger (in size) on
/// an exact tie. toStringAsFixed rounds the exact binary value too; the two
/// can only part on an exact tie, which needs x × 2^(digits+1) to be an odd
/// whole number (multiplying by a power of two is exact).
String jsToFixed(double x, int digits) {
  if (!x.isFinite) return jsNumStr(x);
  final k = x * (1 << (digits + 1));
  if (k == k.truncateToDouble() && k.abs() < 9e15 && k.abs().toInt().isOdd) {
    var scale = 1;
    for (var i = 0; i < digits; i++) {
      scale *= 10;
    }
    final up = ((x.abs() * scale).floor() + 1) / scale;
    return (x < 0 ? -up : up).toStringAsFixed(digits);
  }
  return x.toStringAsFixed(digits);
}
