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
  final e = _entry(st, rec['expenseId']);
  if (e == null || (jsTruthy(e['kind']) && e['kind'] != 'expense')) {
    return false;
  }
  if (isMine(rec)) return true;
  if (mineOfEntry(st, rec['expenseId']) != null) return false;
  // The entry must hold the whole bill, and what came back must be income
  // as it was recorded: otherwise there is no telling what the share is.
  if (finiteOr0(e['amount']) < finiteOr0(rec['total']) - 0.005) return false;
  return _maps(rec['people']).every(
    (p) => _incomeRows(st, p).entries.every(
      (x) =>
          (finiteOr0(x.key['amount']) - finiteOr0(x.value['amount'])).abs() <
          0.005,
    ),
  );
}

/// At most 80 characters, as a stored move's note (and a CSV) keeps them:
/// no space or half an emoji left at the cut.
String _cut(String s) {
  if (s.length <= 80) return s.trim();
  var t = s.substring(0, 80);
  final last = t.codeUnitAt(79);
  if (last >= 0xD800 && last < 0xDC00) t = t.substring(0, 79);
  return t.trim();
}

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
    _takeBack(st, rec, now.millisecondsSinceEpoch);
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

/// An app that doesn't know the switch drops it and leaves the moves, which
/// is how a bill that had it is told apart (switching off removes them). The
/// switch comes back, with whatever that app booked as income since.
void _takeBack(Json st, Map rec, int nowMs) {
  if (isMine(rec)) return;
  final id = '$kMinePrefix${rec['id']}:out';
  final out = _maps(st['walletMoves']).where((m) => m['id'] == id).firstOrNull;
  if (out == null) return;
  final e = _entry(st, rec['expenseId']);
  if (e == null || mineOfEntry(st, rec['expenseId']) != null) {
    (st['walletMoves'] as List).removeWhere((m) => m is Map && m['id'] == id);
    return;
  }
  _switchOn(
    st,
    rec,
    full: _r2(finiteOr0(e['amount']) + finiteOr0(out['amount'])),
    share: finiteOr0(e['amount']),
    nowMs: nowMs,
  );
}

void _switchOn(
  Json st,
  Map rec, {
  required double full,
  required double share,
  required int nowMs,
}) {
  final prefix = '$kMinePrefix${rec['id']}:';
  final moves = {for (final m in _maps(st['walletMoves'])) m['id']};
  rec['onlyMine'] = <String, dynamic>{'full': _n(full), 'share': _n(share)};
  final gone = <Object?>{};
  for (final p in _maps(rec['people'])) {
    final rows = _incomeRows(st, p);
    for (final (i, r) in _maps(p['repayments']).indexed) {
      // The income row knows best where it landed: older bills didn't say.
      // One whose row was deleted is in no wallet now, and stays out.
      final row = rows[r];
      if (row != null) {
        _setWallet(r, jsString(row['walletId'] ?? ''));
      } else if (!moves.contains('$prefix${p['id']}:$i')) {
        _setWallet(r, '');
      }
    }
    gone.add(p['id']);
  }
  if (st['income'] is List) {
    (st['income'] as List).removeWhere(
      (x) => x is Map && gone.contains(x['splitPersonId']),
    );
  }
  syncMine(st, rec, nowMs);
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
  if (on) {
    final full = _r2(finiteOr0(_entry(st, rec['expenseId'])!['amount']));
    if (full <= 0) return;
    _switchOn(
      st,
      rec,
      full: full,
      share: full,
      nowMs: now.millisecondsSinceEpoch,
    );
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
            // Neither a move nor an income row: no balance to follow it.
            if (isMine(rec) || _incomeRows(st, p).containsKey(r))
              Repayment(
                '${rec['id']}',
                '${p['id']}',
                i,
                jsString(p['name']),
                r,
              ),
];

/// Each of a person's repayments and its income row. Same day and amount
/// first, in order (two equal ones are two rows); then, when as many rows
/// as repayments are left, by date: a row corrected by hand since.
Map<Map, Map> _incomeRows(Json st, Map person) {
  final out = Map<Map, Map>.identity();
  final pid = person['id'];
  if (pid is! String || pid.isEmpty) return out;
  final rows = [
    for (final x in _maps(st['income']))
      if (x['splitPersonId'] == pid) x,
  ];
  String day(Map x) =>
      '${x['month']}-${'${finiteOr0(x['day']).toInt()}'.padLeft(2, '0')}';
  final left = <Map>[];
  for (final r in _maps(person['repayments'])) {
    final i = rows.indexWhere(
      (x) =>
          day(x) == r['date'] &&
          (finiteOr0(x['amount']) - finiteOr0(r['amount'])).abs() < 0.005,
    );
    if (i < 0) {
      left.add(r);
    } else {
      out[r] = rows.removeAt(i);
    }
  }
  if (left.length == rows.length) {
    final byDay = stableSorted(rows, (a, b) => day(a).compareTo(day(b)));
    for (final (i, r) in left.indexed) {
      out[r] = byDay[i];
    }
  }
  return out;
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
  for (final rec in _bills(st)) {
    if ('${rec['id']}' != r.recId) continue;
    for (final p in _maps(rec['people'])) {
      final reps = _maps(p['repayments']);
      if (p['id'] != r.personId || r.index >= reps.length) continue;
      final row = reps[r.index];
      final income = _incomeRows(st, p)[row];
      if (income != null) _setWallet(income, walletId);
      _setWallet(row, walletId);
    }
    syncMine(st, rec, now.millisecondsSinceEpoch);
  }
}

/// The same from the income row's side: call before the row's own amount or
/// day changes, since those are how its repayment is found first.
void setIncomeWallet(Json st, Map income, String walletId) {
  final pid = income['splitPersonId'];
  if (pid is String && pid.isNotEmpty) {
    for (final rec in _bills(st)) {
      for (final p in _maps(rec['people'])) {
        if (p['id'] != pid) continue;
        for (final x in _incomeRows(st, p).entries.toList()) {
          if (x.value['id'] == income['id']) _setWallet(x.key, walletId);
        }
      }
    }
  }
  _setWallet(income, walletId);
}
