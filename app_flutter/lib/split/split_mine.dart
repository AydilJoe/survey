// "Count only my share": the one exception to rule 2 at the top of
// split_core.dart, and only where the person switched it on for that bill.
//
//   Off (the default): the whole bill is your spending, and each repayment
//   is income on the day it lands.
//   On: the spending entry holds your own share. The others' part is money
//   you moved, not spending: it leaves the wallet that paid, and comes back
//   to the wallet each repayment lands in. No income row is made. A request
//   you cancel, or the last sen you let go, goes back into your spending.
//
// What a bill keeps for it is rec['onlyMine'] = {full, share}: the whole
// bill, and the share last written on the spending entry (so an amount
// edited by hand is seen, and moves the whole bill by the same difference).
// The wallet side is ordinary "move" rows whose ids start with
// `split-mine:`; [syncMine] makes them from the bill each time, so nothing
// else has to keep them right. A vault opened by an app that doesn't know
// the switch still adds up: the entry, the moves and the balances are all
// plain records.
import 'dart:math' as math;

import '../data/js.dart';
import '../data/state.dart';
import '../i18n.dart';

const kMinePrefix = 'split-mine:';
const _outNote = 'Paid for others · ';
const _backNote = 'Paid back · ';

double _r2(num x) => jsRound(x * 100) / 100;
num _n(double x) => x == x.roundToDouble() ? x.toInt() : x;

List<Map> _maps(Object? v) => [
  if (v is List)
    for (final x in v)
      if (x is Map) x,
];

Json _json(Map m) => m is Json ? m : Map<String, dynamic>.from(m);

List<Map> _bills(Json st) =>
    _maps(st['split'] is Map ? (st['split'] as Map)['out'] : null);

Map? _entry(Json st, Object? id) => id is! String || id.isEmpty
    ? null
    : _maps(st['dailyExpenses']).where((e) => e['id'] == id).firstOrNull;

/// The switch as a bill stores it, repaired, or null when it's off.
Json? coerceOnlyMine(Object? raw) {
  if (raw is! Map) return null;
  final full = jsNumber(raw['full']), share = jsNumber(raw['share']);
  if (!full.isFinite || !share.isFinite || full <= 0 || share < 0) return null;
  return {'full': _n(_r2(full)), 'share': _n(_r2(share))};
}

bool isMine(Map rec) => rec['onlyMine'] is Map;

double _paid(Map person) =>
    _maps(person['repayments']).fold(0.0, (a, r) => a + finiteOr0(r['amount']));

/// The part of the bill that is the others': what is still asked for, and
/// what a settled or cancelled person really paid.
double mineOthers(Map rec) => _r2(
  _maps(rec['people']).fold<double>(
    0,
    (a, p) => a + (p['status'] == 'open' ? finiteOr0(p['amount']) : _paid(p)),
  ),
);

/// The bill that counts only your share behind this spending entry.
Map? mineOfEntry(Json st, Object? entryId) =>
    entryId is! String || entryId.isEmpty
    ? null
    : _bills(st)
          .where((r) => r['expenseId'] == entryId && isMine(r))
          .firstOrNull;

/// What an entry's whole bill came to, when the entry holds only your
/// share of it; null for every other entry.
double? mineFull(Json st, Map entry) {
  final rec = mineOfEntry(st, entry['id']);
  if (rec == null) return null;
  final m = rec['onlyMine'] as Map;
  final full = _r2(
    finiteOr0(m['full']) + finiteOr0(entry['amount']) - finiteOr0(m['share']),
  );
  return full - finiteOr0(entry['amount']) > 0.005 ? full : null;
}

/// Whether a bill can count only your share: a split (not a loan or a
/// request) of a spending entry nothing else already counts that way.
bool mineAllowed(Json st, Map rec) {
  if (rec['kind'] != 'split') return false;
  if (isMine(rec)) return true;
  final e = _entry(st, rec['expenseId']);
  if (e == null || (jsTruthy(e['kind']) && e['kind'] != 'expense')) {
    return false;
  }
  return mineOfEntry(st, rec['expenseId']) == null;
}

String _cut(String s) => s.length > 80 ? s.substring(0, 80) : s;

/// Brings the entry and the wallet moves in line with the bill.
void syncMine(Json st, Map rec, int nowMs) {
  final m = rec['onlyMine'];
  if (m is! Map) return;
  final e = _entry(st, rec['expenseId']);
  final prefix = '$kMinePrefix${rec['id']}:';
  final title = jsString(rec['title']);
  final want = <Json>[];
  if (e != null) {
    var full = finiteOr0(m['full']);
    // Edited by hand since: the bill was that much more, or less.
    full = _r2(
      math.max(0, full + finiteOr0(e['amount']) - finiteOr0(m['share'])),
    );
    final others = math.min(full, mineOthers(rec));
    final share = _r2(full - others);
    m['full'] = _n(full);
    m['share'] = _n(share);
    e['amount'] = _n(share);
    final from = jsString(e['walletId'] ?? '');
    if (from.isNotEmpty && others > 0) {
      want.add({
        'id': '${prefix}out',
        'kind': 'move',
        'date': e['date'],
        'amount': _n(others),
        'from': from,
        'to': '',
        'note': _cut('$_outNote$title'),
        'createdAt': finiteOr0(e['createdAt']) > 0 ? e['createdAt'] : nowMs,
      });
    }
  }
  for (final p in _maps(rec['people'])) {
    for (final (i, r) in _maps(p['repayments']).indexed) {
      final to = jsString(r['walletId'] ?? '');
      final amount = _r2(finiteOr0(r['amount']));
      if (to.isEmpty || amount <= 0) continue;
      want.add({
        'id': '$prefix${p['id']}:$i',
        'kind': 'move',
        'date': r['date'],
        'amount': _n(amount),
        'from': '',
        'to': to,
        'note': _cut('$_backNote${p['name']} · $title'),
        'createdAt': nowMs,
      });
    }
  }
  final had = _maps(st['walletMoves']);
  bool same(Map a, Map b) =>
      a['date'] == b['date'] &&
      jsString(a['from'] ?? '') == b['from'] &&
      jsString(a['to'] ?? '') == b['to'] &&
      jsString(a['note'] ?? '') == b['note'] &&
      (finiteOr0(a['amount']) - finiteOr0(b['amount'])).abs() < 0.005;
  final used = <Map>{};
  for (final w in want) {
    // A CSV gives moves new ids: the same move is taken back, not doubled.
    final old =
        had.where((x) => x['id'] == w['id']).firstOrNull ??
        had
            .where(
              (x) =>
                  !used.contains(x) &&
                  !jsString(x['id']).startsWith(kMinePrefix) &&
                  same(x, w),
            )
            .firstOrNull;
    if (old == null) continue;
    used.add(old);
    if (finiteOr0(old['createdAt']) > 0) w['createdAt'] = old['createdAt'];
  }
  if (want.length == used.length &&
      had.every(
        (x) =>
            !jsString(x['id']).startsWith(prefix) ||
            want.any((w) => w['id'] == x['id'] && same(x, w)),
      ) &&
      used.every((x) => jsString(x['id']).startsWith(prefix))) {
    return;
  }
  st['walletMoves'] = <Json>[
    for (final x in had)
      if (!used.contains(x) && !jsString(x['id']).startsWith(prefix)) _json(x),
    ...want,
  ];
}

/// Every bill, and the moves of one that is gone. Part of the upkeep after
/// each change.
void syncAllMine(Json st, DateTime now) {
  final bills = _bills(st);
  for (final rec in bills) {
    syncMine(st, rec, now.millisecondsSinceEpoch);
  }
  final moves = _maps(st['walletMoves']);
  if (moves.every((m) => !jsString(m['id']).startsWith(kMinePrefix))) return;
  final ids = {for (final r in bills) '$kMinePrefix${r['id']}:'};
  bool orphan(Map m) {
    final id = jsString(m['id']);
    return id.startsWith(kMinePrefix) && !ids.any(id.startsWith);
  }

  if (moves.any(orphan)) {
    st['walletMoves'] = <Json>[
      for (final m in moves)
        if (!orphan(m)) _json(m),
    ];
  }
}

/// The income row a repayment makes while the whole bill counts.
Json repaymentIncome(Map rec, Map person, Map repayment, {required String id}) {
  final date = jsString(repayment['date']);
  final wid = jsString(repayment['walletId'] ?? '');
  return {
    'id': id,
    'name': 'Split repayment — ${person['name']} · ${rec['title']}',
    'amount': repayment['amount'],
    'month': date.substring(0, 7),
    'day': int.parse(date.substring(8, 10)),
    'repeatNext': false,
    'category': 'Split repayment',
    'note': '${person['name']} · ${rec['title']}',
    'splitPersonId': person['id'],
    if (wid.isNotEmpty) 'walletId': wid,
  };
}

/// Switches a bill over, either way, with what was already paid back.
void setOnlyMine(
  Json st,
  Map rec,
  bool on, {
  required DateTime now,
  required String Function() newId,
}) {
  if (on == isMine(rec) || (on && !mineAllowed(st, rec))) return;
  final people = _maps(rec['people']);
  final ids = {for (final p in people) p['id']};
  if (on) {
    final e = _entry(st, rec['expenseId'])!;
    final full = _n(_r2(finiteOr0(e['amount'])));
    if (full <= 0) return;
    rec['onlyMine'] = <String, dynamic>{'full': full, 'share': full};
    // The income row knows best where it landed: older bills didn't say.
    for (final p in people) {
      for (final r in _maps(p['repayments'])) {
        final row = _incomeOf(st, jsString(p['id']), r);
        if (row != null) _setWallet(r, jsString(row['walletId'] ?? ''));
      }
    }
    if (st['income'] is List) {
      (st['income'] as List).removeWhere(
        (x) => x is Map && ids.contains(x['splitPersonId']),
      );
    }
    syncMine(st, rec, now.millisecondsSinceEpoch);
    return;
  }
  syncMine(st, rec, now.millisecondsSinceEpoch);
  final e = _entry(st, rec['expenseId']);
  if (e != null) e['amount'] = (rec['onlyMine'] as Map)['full'];
  rec.remove('onlyMine');
  final prefix = '$kMinePrefix${rec['id']}:';
  if (st['walletMoves'] is List) {
    (st['walletMoves'] as List).removeWhere(
      (x) => x is Map && jsString(x['id']).startsWith(prefix),
    );
  }
  if (st['income'] is! List) st['income'] = <Json>[];
  for (final p in people) {
    for (final r in _maps(p['repayments'])) {
      if (!isIsoDay(r['date']) || finiteOr0(r['amount']) <= 0) continue;
      (st['income'] as List).add(repaymentIncome(rec, p, r, id: newId()));
    }
  }
}

/// The label of one of these moves, in the app's language; null for any
/// other move, and for one whose bill no longer has the switch.
String? mineMoveLabel(Json st, Map move) {
  final id = jsString(move['id']);
  if (!id.startsWith(kMinePrefix)) return null;
  final rec = _bills(st)
      .where((r) => id.startsWith('$kMinePrefix${r['id']}:') && isMine(r))
      .firstOrNull;
  if (rec == null) return null;
  final note = jsString(move['note'] ?? '');
  if (note.startsWith(_outNote)) {
    return tr('Paid for others · {what}', {
      'what': note.substring(_outNote.length),
    });
  }
  return tr('Paid back · {what}', {
    'what': note.startsWith(_backNote)
        ? note.substring(_backNote.length)
        : note,
  });
}

// ------------------------------------------------ where a repayment landed

/// One repayment on a bill, for the list under its spending entry.
class Repayment {
  const Repayment(this.recId, this.personId, this.index, this.name, this.row);
  final String recId;
  final String personId;
  final int index;
  final String name;
  final Map row;

  double get amount => finiteOr0(row['amount']);
  String get date => jsString(row['date']);
  String get walletId => jsString(row['walletId'] ?? '');
}

/// What came back on the bills split from this entry, oldest first.
List<Repayment> repaymentsOfEntry(Json st, String entryId) => [
  if (entryId.isNotEmpty)
    for (final rec in _bills(st))
      if (rec['expenseId'] == entryId && rec['kind'] == 'split')
        for (final p in _maps(rec['people']))
          for (final (i, r) in _maps(p['repayments']).indexed)
            Repayment('${rec['id']}', '${p['id']}', i, jsString(p['name']), r),
];

Map? _incomeOf(Json st, String personId, Map r) {
  final date = jsString(r['date']);
  if (!isIsoDay(date)) return null;
  return _maps(st['income'])
      .where(
        (x) =>
            x['splitPersonId'] == personId &&
            date.startsWith(jsString(x['month'])) &&
            finiteOr0(x['day']) == finiteOr0(jsNumber(date.substring(8))) &&
            (finiteOr0(x['amount']) - finiteOr0(r['amount'])).abs() < 0.005,
      )
      .firstOrNull;
}

void _setWallet(Map row, String walletId) {
  if (walletId.isEmpty) {
    row.remove('walletId');
  } else {
    row['walletId'] = walletId;
  }
}

/// A repayment turned out to be in another wallet ('' for none): the bill,
/// its income row or its move, and so both balances.
void setRepaymentWallet(Json st, Repayment r, String walletId, DateTime now) {
  if (r.walletId == walletId) return;
  _setWallet(r.row, walletId);
  final income = _incomeOf(st, r.personId, r.row);
  if (income != null) _setWallet(income, walletId);
  for (final rec in _bills(st)) {
    if ('${rec['id']}' == r.recId) {
      syncMine(st, rec, now.millisecondsSinceEpoch);
    }
  }
}

/// The same from the income row's side: call before the row's own amount or
/// day changes, since those are how its repayment is found.
void setIncomeWallet(Json st, Map income, String walletId) {
  final pid = income['splitPersonId'];
  if (pid is String && pid.isNotEmpty) {
    for (final rec in _bills(st)) {
      for (final p in _maps(rec['people'])) {
        if (p['id'] != pid) continue;
        final r = _maps(p['repayments'])
            .where((r) => _incomeOf(st, pid, r)?['id'] == income['id'])
            .firstOrNull;
        if (r != null) _setWallet(r, walletId);
      }
    }
  }
  _setWallet(income, walletId);
}
