// Statement rows → things to import, as app/statement.js does it: card
// payments and own-account transfers are moves, debit rows that match an
// active debt or a Monthly bill link to it, rows already in Duitful start
// unticked; then forgotten subscriptions, the import itself, and the
// "every month" memory. Pure over the vault's JSON; golden-tested.
import '../data/js.dart';
import '../data/payoff.dart' show isIslamic, islamicInstalment;
import '../data/state.dart' show Json, numOf;
import '../data/wallets.dart' show carriedWallet, walletBrandById, walletById;
import '../i18n.dart';
import '../split/split_mine.dart' show kMinePrefix, mineFull;
import '../voice/voice_learn.dart' show scanAllCategories;
import 'statement_parse.dart';

final _debtHint = RegExp(
  r'\b(?:LOAN|HIRE PURCHASE|HP\b|FINANCING|PEMBIAYAAN|CARD|KAD|PTPTN|INSTALL?MENT|ANSURAN|AUTO\s*DEBIT|STANDING\s*INSTRUCTION|SI\s+PYMT|BAYARAN|PAYMENT|REPAYMENT)\b',
  caseSensitive: false,
);
const _stopWords = {
  'BANK', 'SDN', 'BHD', 'BERHAD', 'PAYMENT', 'PAY', 'BILL', 'AUTO', 'DEBIT', //
  'TRANSFER', 'DUITNOW', 'JOMPAY', 'ONLINE', 'MYR', 'MALAYSIA', 'CARD',
  'LOAN', 'PLAN', 'MONTHLY',
};

String stmtNorm(Object? s) => '${s ?? ''}'
    .toUpperCase()
    .replaceAll(RegExp(r'[^A-Z0-9 ]+'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

List<String> stmtTokens(Object? s) => [
  for (final w in stmtNorm(s).split(' '))
    if (w.length >= 3 &&
        !_stopWords.contains(w) &&
        !RegExp(r'^\d+$').hasMatch(w))
      w,
];

List<int> _aliasGroups(String s) {
  final n = ' ${stmtNorm(s)} ';
  return [
    for (var g = 0; g < kStmtBillerAliases.length; g++)
      if (kStmtBillerAliases[g].any((a) => n.contains(' $a '))) g,
  ];
}

bool stmtNameMatch(Object? haystack, Object? target) {
  final h = stmtNorm(haystack), t = stmtNorm(target);
  if (h.isEmpty || t.isEmpty) return false;
  if (t.length >= 3 && h.contains(t)) return true;
  if (h.length >= 4 && t.contains(h)) return true;
  final gH = _aliasGroups(h), gT = _aliasGroups(t);
  if (gH.isNotEmpty && gT.any(gH.contains)) return true;
  final tH = stmtTokens(h).toSet();
  return stmtTokens(t).any((w) => w.length >= 3 && tH.contains(w));
}

bool stmtSimilar(Object? a, Object? b) {
  final aa = stmtNorm(a), bb = stmtNorm(b);
  if (aa.isEmpty || bb.isEmpty) return false;
  if (aa.contains(bb) || bb.contains(aa)) return true;
  final tb = bb.split(' ').where((w) => w.length >= 4).toSet();
  return aa.split(' ').any((w) => w.length >= 4 && tb.contains(w));
}

/// `Date.parse` in ms: a bare date is UTC midnight.
double _parseMs(Object? s) {
  if (s is! String || s.isEmpty) return double.nan;
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) {
    final p = s.split('-').map(int.parse).toList();
    return DateTime.utc(p[0], p[1], p[2]).millisecondsSinceEpoch.toDouble();
  }
  final d = DateTime.tryParse(s);
  return d == null ? double.nan : d.millisecondsSinceEpoch.toDouble();
}

double stmtDayDiff(Object? a, Object? b) =>
    ((_parseMs(a) - _parseMs(b)) / 86400000).abs();

double stmtDomDiff(String isoDate, Object? dueDay) {
  final dd = jsNumber(dueDay);
  if (isoDate.length < 10 || !dd.isFinite) return double.infinity;
  final d = jsNumber(isoDate.substring(8, 10));
  if (d == 0 || dd == 0 || d.isNaN) return double.infinity;
  final raw = (d - dd).abs();
  return raw < 30 - raw ? raw : 30 - raw;
}

double stmtDebtExpectedPay(Json d) {
  if (isIslamic(d)) {
    final i = islamicInstalment(d);
    return i != 0 ? i : numOf(d['minPayment']);
  }
  final i = numOf(d['installment']);
  return i != 0 ? i : numOf(d['minPayment']);
}

double _max(double a, double b) => a > b ? a : b;

Json? stmtMatchDebt(StmtRow r, List<Json> debts, Set<String> used) {
  final active = debts.where((d) => numOf(d['balance']) > 0).toList();
  if (active.isEmpty || r.date.isEmpty) return null;
  final ym = r.date.substring(0, 7);
  final text = '${r.payee} ${r.desc}';
  final hasHint = _debtHint.hasMatch(text);
  Json? best;
  var bestScore = 0;
  for (final d in active) {
    final key = '${d['id']}|$ym';
    // Revolving cards take several payments; fixed instalments don't.
    if (used.contains(key) && (d['kind'] == 'installment' || isIslamic(d))) {
      continue;
    }
    final min = stmtDebtExpectedPay(d);
    final bal = numOf(d['balance']);
    final nameHit = stmtNameMatch(text, d['name']);
    final exactMin = min > 0 && (r.amount - min).abs() <= _max(0.5, min * 0.01);
    final closeMin = min > 0 && (r.amount - min).abs() <= _max(5, min * 0.05);
    final exactBal = bal > 0 && (r.amount - bal).abs() <= _max(1, bal * 0.01);
    final nearDue = stmtDomDiff(r.date, d['dueDay']) <= 4;
    var score = 0;
    if (nameHit && (exactMin || exactBal)) {
      score = 100;
    } else if (nameHit && closeMin) {
      score = 88;
    } else if (nameHit && hasHint && r.amount <= bal * 1.15) {
      score = 78;
    } else if (exactMin && nearDue) {
      // A cryptic bank ref: the amount must be unique across active debts.
      final same = active.where((x) {
        final m = stmtDebtExpectedPay(x);
        return m > 0 && (r.amount - m).abs() <= 0.5;
      });
      if (same.length == 1) score = 72;
    }
    if (score > bestScore) {
      bestScore = score;
      best = d;
    }
  }
  return bestScore >= 70 ? best : null;
}

double _planned(Json x) => numOf(x['plannedAmount'] ?? x['amount']);

({List<Json> bills, bool isTemplate}) stmtBillsForMonth(
  List<Json> expenses,
  String ym,
) {
  final inMonth = expenses.where((x) => x['month'] == ym).toList();
  if (inMonth.isNotEmpty) return (bills: inMonth, isTemplate: false);
  // A month not yet rolled over: the latest repeating bills.
  final months = {
    for (final x in expenses)
      if (x['month'] is String && (x['month'] as String).isNotEmpty)
        x['month'] as String,
  }.toList()..sort();
  if (months.isEmpty) return (bills: <Json>[], isTemplate: false);
  final latest = months.last;
  return (
    bills: expenses
        .where((x) => x['month'] == latest && x['repeatNext'] != false)
        .toList(),
    isTemplate: true,
  );
}

({Json ex, bool isTemplate, String ym})? stmtMatchBill(
  StmtRow r,
  List<Json> expenses,
  Set<String> used,
) {
  if (r.date.isEmpty || expenses.isEmpty) return null;
  final ym = r.date.substring(0, 7);
  final (:bills, :isTemplate) = stmtBillsForMonth(expenses, ym);
  if (bills.isEmpty) return null;
  final text = '${r.payee} ${r.desc}';
  ({Json ex, bool isTemplate, String ym})? best;
  var bestScore = 0;
  for (final ex in bills) {
    if (used.contains('${ex['id']}|$ym')) continue;
    final base = _planned(ex);
    final nameHit = stmtNameMatch(text, ex['name']);
    final exactAmt = base > 0 && (r.amount - base).abs() <= 0.5;
    // Utilities vary month to month: ±35% or ±RM 50 on a name match.
    final varAmt = base > 0 && (r.amount - base).abs() <= _max(50, base * 0.35);
    final nearDue = stmtDomDiff(r.date, ex['day']) <= 4;
    var score = 0;
    if (nameHit && exactAmt) {
      score = 96;
    } else if (nameHit && varAmt && nearDue) {
      score = 86;
    } else if (nameHit && varAmt) {
      score = 76;
    } else if (exactAmt && nearDue && !jsTruthy(ex['paidDate'])) {
      final same = bills.where((x) => (r.amount - _planned(x)).abs() <= 0.5);
      if (same.length == 1) score = 72;
    }
    if (score > bestScore) {
      bestScore = score;
      best = (ex: ex, isTemplate: isTemplate, ym: ym);
    }
  }
  return bestScore >= 70 ? best : null;
}

/// One review row.
class StmtItem {
  StmtItem({
    required this.id,
    required this.row,
    required this.date,
    required this.payee,
    required this.amount,
    required this.kind,
    required this.label,
    required this.category,
    required this.note,
    required this.dup,
    required this.flagged,
    required this.debtId,
    required this.billId,
    required this.billName,
    required this.billPlanned,
    required this.autoMatched,
    required this.on,
  });
  final String id;
  final StmtRow row;
  String date;
  String payee;
  double amount;

  /// "spend" | "debt" | "bill" | "income" | "move"
  String kind;
  String label;
  String category;
  String note;
  bool dup;
  bool flagged;
  String debtId;
  String billId;
  String billName;
  double? billPlanned;
  String autoMatched;
  bool on;

  /// Set when the person changed the category / payee (AI never overwrites).
  bool userCat = false;
  bool userPayee = false;
  bool userOn = false;
  bool userKind = false;
  bool userTarget = false;

  /// Filled by the phone's AI.
  bool ai = false;

  /// The phone's AI was asked about this row already.
  bool aiAsked = false;

  /// Read or named by Kira AI+ (statement-read / payee-clean).
  bool aiPlus = false;

  /// payee-clean asked already (answer or not).
  bool cloudAsked = false;

  StmtItem copy() =>
      StmtItem(
          id: id,
          row: row,
          date: date,
          payee: payee,
          amount: amount,
          kind: kind,
          label: label,
          category: category,
          note: note,
          dup: dup,
          flagged: flagged,
          debtId: debtId,
          billId: billId,
          billName: billName,
          billPlanned: billPlanned,
          autoMatched: autoMatched,
          on: on,
        )
        ..userCat = userCat
        ..userPayee = userPayee
        ..ai = ai;
}

List<Json> _jsonList(Object? v) => v is List
    ? [
        for (final x in v)
          if (x is Map) x.cast<String, dynamic>(),
      ]
    : const [];

String _utcDay(Object? ms) {
  final n = jsNumber(ms);
  if (!n.isFinite) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(n.toInt(), isUtc: true);
  return d.toIso8601String().substring(0, 10);
}

/// Each parsed row → a review item.
List<StmtItem> statementItems(StmtParsed parsed, StmtRecon? recon, Json st) {
  final own = [
    for (final n
        in (st['ownAccounts'] is List ? st['ownAccounts'] as List : const []))
      if (n is String && n.isNotEmpty) n,
  ];
  bool isOwn(String desc) =>
      own.any((n) => stmtNorm(desc).contains(stmtNorm(n)));
  final daily = _jsonList(st['dailyExpenses']);
  final spends = daily.where((e) => e['kind'] == 'expense').toList();
  final debtPays = daily.where((e) => e['kind'] == 'debt').toList();
  // Cards in another currency than the app's never match a statement row.
  final home = jsString(st['currency']).isEmpty ? 'MYR' : st['currency'];
  final pend = [
    for (final p in _jsonList(st['pendingTxns']))
      if (jsString(p['currency']).isEmpty || p['currency'] == home) p,
  ];
  final debts = _jsonList(st['debts']);
  final expenses = _jsonList(st['expenses']);
  final incomes = _jsonList(st['income']);
  final backMoves = [
    for (final m in _jsonList(st['walletMoves']))
      if ('${m['id']}'.startsWith(kMinePrefix) && '${m['to'] ?? ''}' != '') m,
  ];
  final cats = scanAllCategories(st);
  final usedDebt = <String>{};
  final usedBill = <String>{};
  bool same(Object? a, double b) => (jsNumber(a) - b).abs() < 0.005;

  final out = <StmtItem>[];
  for (var i = 0; i < parsed.rows.length; i++) {
    final r = parsed.rows[i];
    var kind = 'spend', note = '', label = '';
    var debtId = '', billId = '', billName = '', autoMatched = '';
    double? billPlanned;
    if (parsed.kind == 'card') {
      if (r.dir == 'credit') {
        if (stmtIsCardPayment(r.desc) && !stmtIsRebate(r.desc)) {
          kind = 'move';
          note = tr('Card payment · not counted');
        } else {
          kind = 'income';
          label = stmtIsRebate(r.desc)
              ? (RegExp(
                      'REFUND|REVERSAL',
                      caseSensitive: false,
                    ).hasMatch(r.desc)
                    ? 'Refund'
                    : 'Cashback')
              : '';
        }
      }
    } else if (r.dir == 'credit') {
      kind = 'income';
    }
    if (kind != 'move' && isOwn(r.desc)) {
      kind = 'move';
      note = tr('Between your accounts');
    }
    // Debit rows: an active debt or a recurring bill before a plain spend.
    if (kind == 'spend' && r.date.isNotEmpty) {
      final d = stmtMatchDebt(r, debts, usedDebt);
      if (d != null) {
        kind = 'debt';
        debtId = '${d['id']}';
        autoMatched = 'debt';
        usedDebt.add('${d['id']}|${r.date.substring(0, 7)}');
      } else {
        final b = stmtMatchBill(r, expenses, usedBill);
        if (b != null) {
          kind = 'bill';
          billId = '${b.ex['id']}';
          billName = '${b.ex['name'] ?? ''}';
          billPlanned = _planned(b.ex);
          autoMatched = 'bill';
          usedBill.add('${b.ex['id']}|${b.ym}');
        }
      }
    }
    var dup = false;
    if (kind == 'debt') {
      dup = debtPays.any(
        (e) =>
            e['debtId'] == debtId &&
            same(e['amount'], r.amount) &&
            jsTruthy(e['date']) &&
            stmtDayDiff(e['date'], r.date) <= 2,
      );
    } else if (kind == 'bill') {
      final ym = r.date.substring(0, 7);
      final ex = expenses
          .where((x) => x['id'] == billId && x['month'] == ym)
          .firstOrNull;
      dup =
          ex != null &&
          jsTruthy(ex['paidDate']) &&
          stmtDayDiff(ex['paidDate'], r.date) <= 2 &&
          same(ex['amount'], r.amount);
    } else if (kind == 'spend') {
      dup =
          spends.any(
            (e) =>
                (same(e['amount'], r.amount) ||
                    // The bank took the whole bill, not only your share.
                    same(mineFull(st, e), r.amount)) &&
                jsTruthy(e['date']) &&
                stmtDayDiff(e['date'], r.date) <= 1 &&
                (stmtSimilar(e['note'], r.payee) ||
                    stmtSimilar(e['category'], r.payee) ||
                    stmtDayDiff(e['date'], r.date) == 0),
          ) ||
          pend.any(
            (p) =>
                (!jsTruthy(p['kind']) ||
                    (p['kind'] == 'move' && p['from'] is Map)) &&
                same(p['amount'], r.amount) &&
                stmtDayDiff(_utcDay(p['createdAt']), r.date) <= 1,
          );
    } else if (kind == 'income') {
      final day = jsNumber(r.date.length >= 10 ? r.date.substring(8, 10) : '');
      dup =
          incomes.any(
            (x) =>
                same(x['amount'], r.amount) &&
                x['month'] == monthOfIso(r.date) &&
                (jsNumber(x['day'] ?? 0) - day).abs() <= 1,
          ) ||
          // Paid back on a bill that counts only your share: no income row.
          backMoves.any(
            (m) =>
                same(m['amount'], r.amount) &&
                stmtDayDiff(m['date'], r.date) <= 1,
          ) ||
          pend.any(
            (p) =>
                p['kind'] == 'income' &&
                same(p['amount'], r.amount) &&
                stmtDayDiff(_utcDay(p['createdAt']), r.date) <= 1,
          );
    }
    if (dup) note = tr('Already in Duitful');
    var category = '';
    if (kind == 'spend') {
      category = scanGuessCategory(r.payee, r.desc);
      if (category.isNotEmpty && cats.isNotEmpty && !cats.contains(category)) {
        category = '';
      }
    }
    out.add(
      StmtItem(
        id: 'stmt-$i',
        row: r,
        date: r.date,
        payee: r.payee.isNotEmpty
            ? r.payee
            : (r.desc.length > 40 ? r.desc.substring(0, 40) : r.desc),
        amount: r.amount,
        kind: kind,
        label: label,
        category: category,
        note: note,
        dup: dup,
        flagged: recon?.badRows.contains(r) ?? false,
        debtId: debtId,
        billId: billId,
        billName: billName,
        billPlanned: billPlanned,
        autoMatched: autoMatched,
        on: kind != 'move' && !dup && r.date.isNotEmpty,
      ),
    );
  }
  return out;
}

String monthOfIso(String d) => d.length >= 7 ? d.substring(0, 7) : d;

/* ---------- forgotten subscriptions ---------- */

const kStmtSubTol = 0.15;
const kStmtSubMax = 3;
const kStmtSubsOffMax = 100;
const _subNoise = {
  'PYMT',
  'PMT',
  'POS',
  'PURCHASE',
  'RECURRING',
  'SUBSCRIPTION',
  'COM',
  'WWW', //
  'HTTPS',
  'HELP',
  'BILLING',
  'KUALA',
  'LUMPUR',
  'SGP',
  'SIN',
  'IRL',
  'USA',
  'NLD',
};

/// The payee with the noise gone: digits, card / ref tails, payment words.
String stmtSubKey(Object? s) =>
    stmtTokens('${s ?? ''}'.replaceAll('*', ' '))
        .where((w) => !RegExp(r'\d').hasMatch(w) && !_subNoise.contains(w))
        .take(2)
        .join(' ');

List<String> coerceStmtSubsOff(Object? v) {
  if (v is! List) return [];
  final seen = <String>{};
  for (final k in v) {
    if (k is String && k.trim().isNotEmpty) {
      final t = k.trim();
      seen.add(t.length > 60 ? t.substring(0, 60) : t);
    }
  }
  final l = seen.toList();
  return l.length > kStmtSubsOffMax ? l.sublist(l.length - kStmtSubsOffMax) : l;
}

int _monthGap(String a, String b) {
  final pa = a.split('-').map(int.parse).toList(),
      pb = b.split('-').map(int.parse).toList();
  return (pb[0] - pa[0]) * 12 + (pb[1] - pa[1]);
}

class StmtSub {
  const StmtSub({
    required this.key,
    required this.name,
    required this.amount,
    required this.day,
    required this.date,
    required this.count,
    required this.ids,
  });
  final String key, name, date;
  final double amount;
  final int day, count;
  final List<String> ids;
}

class _Charge {
  _Charge(this.date, this.amount, this.name, this.id, this.kind, this.mine);
  final String date, name, id, kind;
  final double amount;
  final bool mine;
}

List<StmtSub> stmtSubscriptions(
  List<StmtItem> items,
  List<Json> history,
  List<Json> bills,
  List<String> off,
) {
  final skip = off.toSet();
  final groups = <String, List<_Charge>>{};
  for (final it in items) {
    if (it.kind == 'move' ||
        it.kind == 'income' ||
        it.kind == 'debt' ||
        it.date.isEmpty ||
        !(it.amount > 0)) {
      continue;
    }
    final key = stmtSubKey(it.row.desc.isNotEmpty ? it.row.desc : it.payee);
    if (key.isNotEmpty) {
      (groups[key] ??= []).add(
        _Charge(it.date, it.amount, it.payee, it.id, it.kind, true),
      );
    }
  }
  for (final e in history) {
    final kind = jsTruthy(e['kind']) ? e['kind'] : 'expense';
    if (kind != 'expense' ||
        !jsTruthy(e['date']) ||
        !(jsNumber(e['amount']) > 0)) {
      continue;
    }
    final key = stmtSubKey(e['note']);
    if (key.isNotEmpty && groups.containsKey(key)) {
      groups[key]!.add(
        _Charge(
          '${e['date']}',
          jsNumber(e['amount']),
          jsString(e['note']),
          '',
          'spend',
          false,
        ),
      );
    }
  }
  final out = <StmtSub>[];
  for (final MapEntry(:key, value: list0) in groups.entries) {
    if (skip.contains(key) || list0.any((c) => c.kind == 'bill')) continue;
    if (bills.any(
      (b) =>
          jsTruthy(b['name']) &&
          (stmtSubKey(b['name']) == key || stmtNameMatch(key, b['name'])),
    )) {
      continue;
    }
    // One charge a month, latest first; the same charge seen twice counts once.
    final list = stableSorted(list0, (a, b) => b.date.compareTo(a.date));
    final byMonth = <String, _Charge>{};
    for (final c in list) {
      final ym = c.date.substring(0, 7);
      if (!byMonth.containsKey(ym) || (c.mine && !byMonth[ym]!.mine)) {
        byMonth[ym] = c;
      }
    }
    final months = byMonth.keys.toList()..sort((a, b) => b.compareTo(a));
    final last = byMonth[months.first]!;
    if (!last.mine) continue;
    var run = 1;
    for (var k = 1; k < months.length; k++) {
      final c = byMonth[months[k]]!;
      if (_monthGap(months[k], months[k - 1]) != 1 ||
          (c.amount - last.amount).abs() > last.amount * kStmtSubTol) {
        break;
      }
      run++;
    }
    if (run < 2) continue;
    var name = stmtClean(
      last.name
          .replaceAll('*', ' ')
          .replaceAll(
            RegExp(r'\b[A-Z]{0,2}\d{3,}\b', caseSensitive: false),
            '',
          ),
    );
    if (name.isEmpty) name = key;
    out.add(
      StmtSub(
        key: key,
        name: name.length > 40 ? name.substring(0, 40) : name,
        amount: last.amount,
        day: int.tryParse(last.date.substring(8, 10)) ?? 1,
        date: last.date,
        count: run,
        ids: [
          for (final c in list)
            if (c.mine && c.id.isNotEmpty) c.id,
        ],
      ),
    );
  }
  final sorted = stableSorted(out, (a, b) {
    if (a.count != b.count) return b.count - a.count;
    return b.amount.compareTo(a.amount);
  });
  return sorted.take(kStmtSubMax).toList();
}

/* ---------- import ---------- */

typedef StmtCounts = ({int spends, int incomes, int debts, int bills});

/// Books the ticked items into the vault: spends and debt payments in
/// dailyExpenses, a bill paid in its month's Monthly bill, money in as a
/// one-off income. One wallet for the whole statement (or none).
StmtCounts importStatementItems(
  Json st,
  List<StmtItem> items,
  String bankName,
  String? walletId, {
  required String Function() newId,
  required int nowMs,
}) {
  var spends = 0, incomes = 0, debts = 0, bills = 0;
  final w =
      walletId != null &&
          walletId.isNotEmpty &&
          walletById(st, walletId) != null
      ? {'walletId': walletId}
      : const <String, dynamic>{};
  final pools = _jsonList(st['budgetPools']);
  final debtPool = pools.where((p) => p['system'] == 'debt').firstOrNull;
  final daily = (st['dailyExpenses'] ??= <dynamic>[]) as List;
  final income = (st['income'] ??= <dynamic>[]) as List;
  final expenses = (st['expenses'] ??= <dynamic>[]) as List;

  Json spend(StmtItem it) => {
    'id': newId(),
    'createdAt': nowMs,
    'kind': 'expense',
    'date': it.date,
    'amount': it.amount,
    'category': it.category.isNotEmpty ? it.category : 'Others',
    'note': it.payee,
    'source': 'statement',
    ...w,
  };

  for (final it in items) {
    if (!it.on || it.kind == 'move' || it.date.isEmpty || !(it.amount > 0)) {
      continue;
    }
    if (it.kind == 'debt') {
      final debt = _jsonList(st['debts'])
          .where((d) => d['id'] == it.debtId)
          .firstOrNull;
      if (debt != null) {
        final bal = numOf(debt['balance']);
        final applied = it.amount < bal ? it.amount : bal;
        final left = bal - applied;
        debt['balance'] = double.parse(
          (left > 0 ? left : 0).toStringAsFixed(2),
        );
        daily.add({
          'id': newId(),
          'createdAt': nowMs,
          'kind': 'debt',
          'date': it.date,
          'amount': it.amount,
          'debtId': debt['id'],
          'debtName': debt['name'],
          'note': it.payee,
          'source': 'statement',
          ...w,
          if (debtPool != null) 'budgetPoolId': debtPool['id'],
          if (debtPool != null) 'budgetPoolName': debtPool['name'],
        });
        debts++;
        continue;
      }
      // The debt was deleted mid-review: a plain spend.
      daily.add(spend(it));
      spends++;
    } else if (it.kind == 'bill') {
      final ym = it.date.substring(0, 7);
      final list = _jsonList(expenses);
      var target = list
          .where((x) => x['id'] == it.billId && x['month'] == ym)
          .firstOrNull;
      if (target == null) {
        final tmpl = list.where((x) => x['id'] == it.billId).firstOrNull;
        if (tmpl != null) {
          target = list
              .where(
                (x) =>
                    x['month'] == ym &&
                    stmtNorm(x['name']) == stmtNorm(tmpl['name']),
              )
              .firstOrNull;
          if (target == null) {
            final planned = _planned(tmpl);
            target = {
              'id': newId(),
              'name': tmpl['name'],
              'amount': planned != 0 ? planned : it.amount,
              'month': ym,
              'day': tmpl['day'] ?? int.parse(it.date.substring(8, 10)),
              'repeatNext': tmpl['repeatNext'] != false,
              if (tmpl['fx'] is Map) 'fx': {...(tmpl['fx'] as Map)},
              if (jsTruthy(tmpl['budgetPoolId']))
                'budgetPoolId': tmpl['budgetPoolId'],
              if (jsTruthy(tmpl['budgetPoolId']))
                'budgetPoolName': tmpl['budgetPoolName'],
              ...carriedWallet(st, tmpl),
            };
            expenses.add(target);
          }
        }
      }
      if (target != null) {
        final base = jsNumber(target['plannedAmount'] ?? target['amount']);
        if (base.isFinite && (base - it.amount).abs() >= 0.01) {
          target['plannedAmount'] = base;
        }
        target['amount'] = it.amount;
        target['paidDate'] = it.date;
        target['source'] = 'statement';
        if (w.isNotEmpty) target['walletId'] = walletId;
        bills++;
        continue;
      }
      daily.add(spend(it));
      spends++;
    } else if (it.kind == 'spend') {
      daily.add(spend(it));
      spends++;
    } else if (it.kind == 'income') {
      income.add({
        'id': newId(),
        'name': it.label.isNotEmpty
            ? '${it.label} · ${it.payee}'
            : (it.payee.isNotEmpty ? it.payee : 'Money in'),
        'amount': it.amount,
        'month': it.date.substring(0, 7),
        'day': int.parse(it.date.substring(8, 10)),
        'repeatNext': false,
        'category': it.label.isNotEmpty ? it.label : 'Money in',
        'note': bankName.isNotEmpty ? '$bankName statement' : 'Statement',
        'source': 'statement',
        ...w,
      });
      incomes++;
    }
  }
  return (spends: spends, incomes: incomes, debts: debts, bills: bills);
}

/* ---------- every month ---------- */

const kStmtNextDays = 33;
const kStmtLastMax = 6;
final _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

List<Json> coerceStatementLast(Object? v) {
  if (v is! List) return [];
  final kept = [
    for (final x in v)
      if (x is Map && _isoDay.hasMatch(jsString(x['end'] ?? ''))) x,
  ];
  final last = kept.length > kStmtLastMax
      ? kept.sublist(kept.length - kStmtLastMax)
      : kept;
  String cut(String s, int n) => s.length > n ? s.substring(0, n) : s;
  return [
    for (final x in last)
      {
        'key': cut(jsTruthy(x['key']) ? jsString(x['key']) : 'generic', 40),
        'bank': cut(jsTruthy(x['bank']) ? jsString(x['bank']) : '', 40),
        'kind': x['kind'] == 'card'
            ? 'card'
            : x['kind'] == 'account'
            ? 'account'
            : '',
        'end': jsString(x['end']),
        'skipped': _isoDay.hasMatch(jsString(x['skipped'] ?? ''))
            ? jsString(x['skipped'])
            : '',
        'wallet': x['wallet'] is String ? cut(x['wallet'] as String, 40) : '',
      },
  ];
}

String stmtKeyOf(StmtParsed p) => p.layout.isNotEmpty && p.layout != 'generic'
    ? p.layout
    : 'generic${p.bank.isNotEmpty ? ':${p.bank}' : ''}';

String stmtNameOf(Json rec) {
  final bank = '${rec['bank'] ?? ''}';
  return bank.isNotEmpty
      ? tr(rec['kind'] == 'card' ? '{bank} card' : '{bank} account', {
          'bank': bank,
        })
      : tr('bank');
}

String stmtAddDays(String iso, int n) {
  final p = iso.split('-').map(int.parse).toList();
  final d = DateTime(p[0], p[1], p[2] + n);
  return '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
}

void rememberStatement(Json st, StmtParsed parsed, String? walletId) {
  final dates = [
    for (final r in parsed.rows)
      if (r.date.isNotEmpty) r.date,
  ]..sort();
  if (dates.isEmpty) return;
  final end = dates.last;
  final key = stmtKeyOf(parsed);
  final all = _jsonList(st['statementLast']);
  final prev = all.where((x) => x['key'] == key).firstOrNull;
  final latest = prev != null && '${prev['end']}'.compareTo(end) > 0
      ? '${prev['end']}'
      : end;
  final list = [
    ...all.where((x) => x['key'] != key),
    {
      'key': key,
      'bank': parsed.bank,
      'kind': parsed.kind,
      'end': latest,
      'skipped': '',
      'wallet': walletId ?? '',
    },
  ];
  st['statementLast'] = list.length > kStmtLastMax
      ? list.sublist(list.length - kStmtLastMax)
      : list;
}

/// The statement due soonest and not skipped, or null.
Json? statementDue(Json st, String today) {
  final due = _jsonList(st['statementLast'])
      .where(
        (x) =>
            x['skipped'] != x['end'] &&
            stmtAddDays('${x['end']}', kStmtNextDays).compareTo(today) <= 0,
      )
      .toList();
  final sorted = stableSorted(
    due,
    (a, b) => '${a['end']}'.compareTo('${b['end']}'),
  );
  return sorted.firstOrNull;
}

/// One-off 09:00 reminders the morning each statement should be out.
List<({DateTime at, String title, String body})> statementNativeReminders(
  Json st,
  DateTime now,
) {
  final out = <({DateTime at, String title, String body})>[];
  for (final rec in _jsonList(st['statementLast'])) {
    if (rec['skipped'] == rec['end']) continue;
    final p = stmtAddDays(
      '${rec['end']}',
      kStmtNextDays,
    ).split('-').map(int.parse).toList();
    final at = DateTime(p[0], p[1], p[2], 9);
    if (!at.isAfter(now)) continue;
    out.add((
      at: at,
      title: tr('Your {name} statement should be out', {
        'name': stmtNameOf(rec),
      }),
      body: tr('Import it in Duitful to catch every spend.'),
    ));
  }
  return out;
}

/// First-time wallet match: the active wallet of the statement's bank and
/// type (card vs account), or null when unsure. Never a cash wallet, never
/// a card wallet for an account statement (or the other way).
({String id, String bank, int score})? stmtAutoMatchWallet(
  StmtParsed parsed,
  List<Json> wallets,
) {
  if (parsed.bank.isEmpty && parsed.provider.isEmpty) return null;
  if (wallets.isEmpty) return null;
  final meta = kStmtBankDetectors
      .where(
        (d) =>
            (parsed.provider.isNotEmpty &&
                (d.provider == parsed.provider ||
                    d.providers.contains(parsed.provider))) ||
            (parsed.bank.isNotEmpty &&
                d.bank.toLowerCase() == parsed.bank.toLowerCase()),
      )
      .firstOrNull;
  final bankLower = (parsed.bank.isNotEmpty ? parsed.bank : (meta?.bank ?? ''))
      .toLowerCase();
  final providerSet = meta != null
      ? meta.providers.toSet()
      : {if (parsed.provider.isNotEmpty) parsed.provider};
  final isCard = parsed.kind == 'card';
  final isEwallet =
      parsed.walletKind == 'ewallet' || meta?.walletKind == 'ewallet';
  final cardName = RegExp(
    r'\b(?:card|credit|visa|master(?:card)?|amex|kad|cc|ikhwan)\b',
    caseSensitive: false,
  );
  final scored = <({Json w, int score})>[];
  for (final w in wallets) {
    if (jsTruthy(w['archived']) || w['type'] == 'cash') continue;
    final name = jsString(w['name']);
    final nameLower = name.toLowerCase();
    var bankScore = 0;
    final prov = jsString(w['provider']).toLowerCase();
    if (prov.isNotEmpty && providerSet.contains(prov)) {
      bankScore = 100;
    } else if (prov.isNotEmpty) {
      final b = walletBrandById(prov);
      if (b != null &&
          bankLower.isNotEmpty &&
          b.name.toLowerCase() == bankLower) {
        bankScore = 100;
      }
    }
    if (bankScore == 0) {
      if (meta != null && meta.aliases.hasMatch(name)) {
        bankScore = 90;
      } else if (bankLower.length >= 3 && nameLower.contains(bankLower)) {
        bankScore = 90;
      }
    }
    if (bankScore == 0) continue;
    final hasCard = cardName.hasMatch(name);
    var typeScore = 0;
    if (isCard) {
      if (w['type'] == 'card') {
        typeScore += 40;
      } else if (hasCard) {
        typeScore += 25;
      } else {
        continue;
      }
      if (hasCard) typeScore += 15;
    } else {
      if (w['type'] == 'card' || hasCard) continue;
      if (isEwallet) {
        typeScore += w['type'] == 'ewallet' ? 40 : 15;
      } else {
        typeScore += w['type'] == 'bank'
            ? 40
            : (w['type'] == 'ewallet' ? 15 : 0);
      }
    }
    var kwScore = 0;
    for (final kw in parsed.headerKeywords) {
      if (kw.isNotEmpty && nameLower.contains(kw)) kwScore += 18;
    }
    if (jsTruthy(w['alertDefault'])) kwScore += 6;
    scored.add((w: w, score: bankScore + typeScore + kwScore));
  }
  if (scored.isEmpty) return null;
  final s = stableSorted(scored, (a, b) => b.score - a.score);
  if (s.length > 1 && s[0].score == s[1].score) return null;
  return (
    id: '${s[0].w['id']}',
    bank: parsed.bank.isNotEmpty ? parsed.bank : (meta?.bank ?? ''),
    score: s[0].score,
  );
}

/// After the review is worked out again (a subscription became a bill),
/// what the person changed carries over to the same row.
void stmtCarryEdits(List<StmtItem> prev, List<StmtItem> next) {
  final used = <StmtItem>{};
  for (final old in prev) {
    if (!(old.userPayee ||
        old.userCat ||
        old.userOn ||
        old.userKind ||
        old.userTarget)) {
      continue;
    }
    final hit = next
        .where(
          (n) =>
              !used.contains(n) &&
              n.date == old.date &&
              n.row.dir == old.row.dir &&
              (n.amount - old.amount).abs() < 0.005,
        )
        .firstOrNull;
    if (hit == null) continue;
    used.add(hit);
    if (old.userPayee) {
      hit.payee = old.payee;
      hit.userPayee = true;
    }
    if (old.userCat) {
      hit.category = old.category;
      hit.userCat = true;
    }
    if (old.userKind) {
      hit.kind = old.kind;
      hit.userKind = true;
      if (hit.kind == 'move') hit.on = false;
    }
    if (old.userTarget) {
      hit.debtId = old.debtId;
      hit.billId = old.billId;
      hit.billName = old.billName;
      hit.billPlanned = old.billPlanned;
      hit.userTarget = true;
    }
    if (old.userOn) {
      hit.on = hit.kind == 'move' ? false : old.on;
      hit.userOn = true;
    }
  }
}

/// "Add as Monthly bill": a repeating bill in the month of the latest
/// charge, due that day.
void stmtSubAddBill(Json st, StmtSub sub, String id) {
  final list = (st['expenses'] ??= <dynamic>[]) as List;
  list.add({
    'id': id,
    'name': sub.name,
    'amount': sub.amount,
    'month': sub.date.substring(0, 7),
    'day': sub.day,
    'repeatNext': true,
  });
}

/// "Not a bill": remembered on this device's vault, never in the CSV.
void stmtSubTurnOff(Json st, StmtSub sub) {
  st['stmtSubsOff'] = coerceStmtSubsOff([
    ...(st['stmtSubsOff'] is List ? st['stmtSubsOff'] as List : const []),
    sub.key,
  ]);
}

/* ---------- the free limit (pro.js) ---------- */

const kFreeStatementImportsMonthly = 1;

String _monthNow(DateTime now) =>
    '${now.year}-${'${now.month}'.padLeft(2, '0')}';

int statementImportsUsed(Json st, DateTime now) {
  final u = st['statementUsage'];
  if (u is! Map || u['month'] != _monthNow(now)) return 0;
  final n = jsNumber(u['imports']);
  return n.isFinite ? n.toInt() : 0;
}

bool canImportStatement(Json st, DateTime now, {required bool pro}) =>
    pro || statementImportsUsed(st, now) < kFreeStatementImportsMonthly;

/// Counted only once rows are booked: a cancelled import is free.
void trackStatementImport(Json st, DateTime now, {required bool pro}) {
  if (pro) return;
  st['statementUsage'] = {
    'month': _monthNow(now),
    'imports': statementImportsUsed(st, now) + 1,
  };
}

/// freeCountText("statements"), null with Pro.
String? statementFreeCount(Json st, DateTime now, {required bool pro}) {
  if (pro) return null;
  final left = kFreeStatementImportsMonthly - statementImportsUsed(st, now);
  return tr('{n} free statement import a month · {left} left', {
    'n': kFreeStatementImportsMonthly,
    'left': left < 0 ? 0 : left,
  });
}
