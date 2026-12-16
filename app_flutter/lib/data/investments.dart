// Investments: the Savings tab's Investments card (app/investments.js:
// renderInvestments, investmentsTotals, the money-weighted return, yield on
// cost, the per-account rows, the #form-investment submit with the free
// limit, the Top up / Update value / Dividend panels, the edit dialog and
// Delete). Checked against the web's own results in test/invest_test.dart.
//
// Values are typed in from statements; nothing is fetched. Three records hang
// off a holding and never mix: `flows` (money in or out), `valuations` (what
// it was worth on a day) and `dividends`.
//
// Where the web goes quiet or says something odd, the app says it plainly
// (docs/flutter-progress.md, "Better than the web app"): the forms name the
// field that's wrong instead of doing nothing or saving a blank as 0, a
// withdrawal can't take out more than the holding has, a reinvested dividend
// dated in the past is valued today (the web stamped today's value on the
// past date), a flat return reads 0.00% (not "−0.00%"), a return that can't
// be worked out says so instead of asking for 90 days it already has, unit
// prices keep their four decimals, and dates read "1 Dec 2026".
import '../dates.dart' show dayMonthYear;

import 'package:duitful/i18n.dart';

import 'dart:math' as math;

import '../money.dart';
import 'glance.dart' show toSen;
import 'goals.dart' show savingsTotals;
import 'js.dart';
import 'money_out.dart' show jsonNum, kMaxAmount;
import 'monthly.dart' show jsToFixed;
import 'payoff.dart' show debtTotals;
import 'state.dart';

const kInvestmentAccounts = [
  'ASB',
  'EPF',
  'Tabung Haji',
  'FD',
  'Unit trust',
  'Shares',
  'Gold',
  'PRS',
  'Other',
];
const kFreeInvestmentLimit = 3;
String get kInvestEmpty =>
    tr('No holdings yet — ASB, EPF, unit trusts or shares.');

/// Annualising: a fixed 365.25-day year, as the web does.
const _yearDays = 365.25;

/// Below a quarter an annualised figure says nothing; "—" instead.
const kInvestMinHistoryDays = 90;
const _rateFloor = -0.95;
const _rateCeil = 10.0;

List<Json> _list(Object? v) => [
  for (final x in (v is List ? v : const []))
    if (x is Map) x.cast<String, Object?>(),
];

List<Json> holdingsOf(Json st) => _list(st['investments']);
Json? holdingOf(Json st, String id) =>
    holdingsOf(st).where((h) => h['id'] == id).firstOrNull;

bool _units(Json h) => h['kind'] == 'units';
bool zakatSurfaceOn(Json st) =>
    st['shariah'] is Map && jsTruthy((st['shariah'] as Map)['zakatEnabled']);

String _rm(double x) => formatRm(toSen(x));

/// "1 Dec 2026" for "2026-12-01".
String investDay(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : dayMonthYear(d);
}

double investmentValue(Json h) => _units(h)
    ? finiteOr0(h['units']) * finiteOr0(h['unitPrice'])
    : finiteOr0(h['balance']);

/// What went in: a units holding's cost basis, else its flows.
double investmentContributed(Json h) => _units(h)
    ? finiteOr0(h['costBasis'])
    : _list(h['flows']).fold(0.0, (s, f) => s + finiteOr0(f['amount']));

/// Local date [days] before [now].
String isoDaysAgo(DateTime now, int days) =>
    dayIso(DateTime(now.year, now.month, now.day - days));

double investmentDividends12(Json h, DateTime now) {
  final cutoff = isoDaysAgo(now, 365);
  return _list(h['dividends']).fold(
    0.0,
    (s, d) => jsString(d['date']).compareTo(cutoff) >= 0
        ? s + finiteOr0(d['amount'])
        : s,
  );
}

class InvestTotals {
  const InvestTotals({
    required this.count,
    required this.total,
    required this.zakatable,
    required this.contributed,
    required this.dividends12,
    required this.dividendCount,
  });

  final int count;
  final double total;
  final double zakatable;
  final double contributed;
  final double dividends12;
  final int dividendCount;

  double get yield12 => total > 0 ? dividends12 / total * 100 : 0;

  /// On what was put in; null when nothing was.
  double? get yieldOnCost =>
      contributed > 0 ? dividends12 / contributed * 100 : null;
}

InvestTotals investmentsTotals(Json st, DateTime now) {
  final list = holdingsOf(st);
  final cutoff = isoDaysAgo(now, 365);
  var total = 0.0, zakatable = 0.0, contributed = 0.0, div12 = 0.0;
  var divCount = 0;
  for (final h in list) {
    final v = investmentValue(h);
    total += v;
    if (jsTruthy(h['zakatable'])) zakatable += v;
    contributed += investmentContributed(h);
    for (final d in _list(h['dividends'])) {
      divCount++;
      if (jsString(d['date']).compareTo(cutoff) >= 0) {
        div12 += finiteOr0(d['amount']);
      }
    }
  }
  return InvestTotals(
    count: list.length,
    total: total,
    zakatable: zakatable,
    contributed: contributed,
    dividends12: div12,
    dividendCount: divCount,
  );
}

// ------------------------------------------------------------ the return

/// Whole days between two ISO dates (UTC midnights), or null.
int? investDaysBetween(String from, String to) {
  final a = DateTime.tryParse('${from}T00:00:00Z');
  final b = DateTime.tryParse('${to}T00:00:00Z');
  if (a == null || b == null) return null;
  return (b.difference(a).inMilliseconds / 86400000).round();
}

/// Portfolio value on every date a holding was valued (each holding's latest
/// valuation on or before it), for the Reports chart.
List<({String date, double value})> investmentValuationSeries(
  List<Json> holdings,
) {
  final dates = <String>{
    for (final h in holdings)
      for (final v in _list(h['valuations'])) jsString(v['date']),
  }.toList()..sort();
  return [
    for (final date in dates)
      (
        date: date,
        value: holdings.fold(0.0, (s, h) {
          Json? latest;
          for (final v in _list(h['valuations'])) {
            if (jsString(v['date']).compareTo(date) > 0) break;
            latest = v;
          }
          return latest == null ? s : s + finiteOr0(latest['value']);
        }),
      ),
  ];
}

({List<({String date, double amount})> entries, double terminal}) _cashflows(
  List<Json> holdings,
) {
  final entries = <({String date, double amount})>[];
  var terminal = 0.0;
  for (final h in holdings) {
    for (final f in _list(h['flows'])) {
      final a = finiteOr0(f['amount']);
      if (a != 0) entries.add((date: jsString(f['date']), amount: -a));
    }
    for (final d in _list(h['dividends'])) {
      if (jsTruthy(d['reinvested'])) continue;
      final a = finiteOr0(d['amount']);
      if (a != 0) entries.add((date: jsString(d['date']), amount: a));
    }
    terminal += investmentValue(h);
  }
  return (
    entries: stableSorted(entries, (a, b) => a.date.compareTo(b.date)),
    terminal: terminal,
  );
}

double _npv(
  List<({String date, double amount})> entries,
  double rate,
  String start,
) {
  var npv = 0.0;
  for (final e in entries) {
    final years = (investDaysBetween(start, e.date) ?? 0) / _yearDays;
    npv += e.amount / math.pow(1 + rate, years);
  }
  return npv;
}

/// The money-weighted return since the first flow, annualised (XIRR, by
/// bisection), as a percentage. [young] is true when there's under 90 days
/// of history (or none); then, and when the figures give no answer, [pct]
/// is null.
({double? pct, bool young}) moneyWeightedReturn(
  List<Json> holdings,
  String today,
) {
  const none = (pct: null, young: false);
  final cf = _cashflows(holdings);
  if (cf.entries.isEmpty) return (pct: null, young: true);
  final start = cf.entries.first.date;
  final days = investDaysBetween(start, today);
  if (days == null || days < kInvestMinHistoryDays) {
    return (pct: null, young: true);
  }
  final all = [
    ...cf.entries,
    if (cf.terminal != 0) (date: today, amount: cf.terminal),
  ];
  var lo = _rateFloor, hi = _rateCeil;
  var fLo = _npv(all, lo, start);
  final fHi = _npv(all, hi, start);
  if (!fLo.isFinite || !fHi.isFinite) return none;
  if (fLo == 0) return (pct: lo * 100, young: false);
  if (fHi == 0) return (pct: hi * 100, young: false);
  if ((fLo > 0) == (fHi > 0)) return none;
  for (var i = 0; i < 200 && hi - lo > 1e-9; i++) {
    final mid = (lo + hi) / 2;
    final fMid = _npv(all, mid, start);
    if (!fMid.isFinite) return none;
    if ((fMid > 0) == (fLo > 0)) {
      lo = mid;
      fLo = fMid;
    } else {
      hi = mid;
    }
  }
  if (hi - lo > 1e-6) return none;
  final rate = (lo + hi) / 2;
  return rate.isFinite ? (pct: rate * 100, young: false) : none;
}

/// "+3.02%", "−45.70%", "0.00%" (a flat return has no sign), or "—".
String fmtReturnPct(double? pct) {
  if (pct == null || !pct.isFinite) return '—';
  final fixed = jsToFixed(pct.abs(), 2);
  if (fixed == '0.00') return '0.00%';
  return '${pct < 0 ? '−' : '+'}$fixed%';
}

/// "pos" / "neg", or null for "—" and 0.00%.
String? returnTone(double? pct) {
  final s = fmtReturnPct(pct);
  if (s == '—' || s == '0.00%') return null;
  return pct! < 0 ? 'neg' : 'pos';
}

// ------------------------------------------------------------ the card

String _fmtUnits(double n) {
  final r = (n * 10000).round();
  final whole = _group(r ~/ 10000);
  final frac = (r % 10000)
      .toString()
      .padLeft(4, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return frac.isEmpty ? whole : '$whole.$frac';
}

String _group(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// A unit price to as many as four decimals: "RM 1.2345", "RM 9.12".
String unitPrice(double p) {
  final r = (p * 10000).round();
  if (r % 100 == 0) return formatRm(r ~/ 100);
  final frac = (r % 10000)
      .toString()
      .padLeft(4, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return 'RM ${_group(r ~/ 10000)}.$frac';
}

class InvestRowView {
  const InvestRowView({
    required this.id,
    required this.name,
    required this.account,
    required this.zakat,
    required this.value,
    required this.meta,
    required this.ret,
    required this.retTone,
    required this.retNote,
  });

  final String id;
  final String name;
  final String account;

  /// The dot: counted in the zakat base (only once zakat is on).
  final bool zakat;
  final String value;

  /// "Contributed RM 11,500.00", "Valued 1 Dec 2026"; or units × price, cost.
  final List<String> meta;

  /// "Return +3.02%".
  final String ret;
  final String? retTone;

  /// What the return is, or why there isn't one.
  final String retNote;

  String get editLabel => tr('Edit {name}', {'name': name});
  String get deleteLabel => tr('Delete {name}', {'name': name});
}

String get kReturnNoteOk =>
    tr('Money-weighted return since inception, annualised');
String get kReturnNoteYoung =>
    tr('Not enough history yet — a money-weighted return needs 90+ days');
String get kReturnNoteNone => tr('These figures don’t give a return to show');

class InvestCardView {
  const InvestCardView({
    required this.total,
    required this.networth,
    required this.freeCount,
    required this.perf,
    required this.dividendLine,
    required this.accounts,
    required this.rows,
  });

  final String total;

  /// "Invested RM … · Net worth RM …", once there's a holding.
  final String? networth;
  final String? freeCount;

  /// The two stats; null with no holdings.
  final ({
    String mwr,
    String? mwrTone,
    String mwrSub,
    String yoc,
    String yocSub,
  })?
  perf;
  final String? dividendLine;

  /// Per account (two or more): name, "1 holding", total.
  final List<(String, String, String)>? accounts;
  final List<InvestRowView> rows;
}

/// "{u} of 3 free holdings used", "{u} holdings · Free adds up to 3. Yours
/// stay.", or null on Pro and with nothing added yet.
String? investFreeCount(Json st, {required bool pro}) {
  final u = holdingsOf(st).length;
  if (pro || u == 0) return null;
  return u <= kFreeInvestmentLimit
      ? tr('{u} of {l} free holdings used', {'u': u, 'l': kFreeInvestmentLimit})
      : tr('{u} holdings · Free adds up to {l}. Yours stay.', {
          'u': u,
          'l': kFreeInvestmentLimit,
        });
}

/// Free at the limit: the reason, else null.
String? investGate(Json st, {required bool pro}) =>
    !pro && holdingsOf(st).length >= kFreeInvestmentLimit
    ? tr(
        'You\'ve hit the free limit of {n} investment holdings. Pro tracks unlimited.',
        {'n': kFreeInvestmentLimit},
      )
    : null;

String _sub(({double? pct, bool young}) r) => r.young
    ? tr('needs 90+ days of history')
    : r.pct == null
    ? 'can’t be worked out from these figures'
    : tr('annualised, since inception');

InvestRowView investRow(Json st, Json h, String today) {
  final units = _units(h);
  final r = moneyWeightedReturn([h], today);
  final vals = _list(h['valuations']);
  return InvestRowView(
    id: jsString(h['id']),
    name: jsString(h['name']),
    account: jsString(h['account']),
    zakat: zakatSurfaceOn(st) && jsTruthy(h['zakatable']),
    value: _rm(investmentValue(h)),
    meta: units
        ? [
            tr('{u} units × {p}', {
              'u': _fmtUnits(finiteOr0(h['units'])),
              'p': unitPrice(finiteOr0(h['unitPrice'])),
            }),
            tr('Cost {a}', {'a': _rm(finiteOr0(h['costBasis']))}),
          ]
        : [
            tr('Contributed {a}', {'a': _rm(investmentContributed(h))}),
            if (vals.isNotEmpty)
              tr('Valued {date}', {
                'date': investDay(jsString(vals.last['date'])),
              }),
          ],
    ret: tr('Return {r}', {'r': fmtReturnPct(r.pct)}),
    retTone: returnTone(r.pct),
    retNote: r.young
        ? kReturnNoteYoung
        : r.pct == null
        ? kReturnNoteNone
        : kReturnNoteOk,
  );
}

InvestCardView investCard(Json st, DateTime now, {required bool pro}) {
  final list = holdingsOf(st);
  final t = investmentsTotals(st, now);
  final today = dayIso(now);
  final debts = debtTotals(DuitfulState(st).debts).total;
  final ret = moneyWeightedReturn(list, today);
  final byAccount = <String, (double, int)>{};
  for (final h in list) {
    final a = jsString(h['account']);
    final (sum, n) = byAccount[a] ?? (0.0, 0);
    byAccount[a] = (sum + investmentValue(h), n + 1);
  }
  final accounts = stableSorted(
    byAccount.entries.toList(),
    (a, b) => b.value.$1.compareTo(a.value.$1),
  );
  return InvestCardView(
    total: _rm(t.total),
    networth: list.isEmpty
        ? null
        : tr('Invested {a} · Net worth {b}', {
            'a': _rm(t.total),
            'b': _rm(savingsTotals(st).current + t.total - debts),
          }),
    freeCount: investFreeCount(st, pro: pro),
    perf: list.isEmpty
        ? null
        : (
            mwr: fmtReturnPct(ret.pct),
            mwrTone: returnTone(ret.pct),
            mwrSub: _sub(ret),
            yoc: t.yieldOnCost == null
                ? '—'
                : '${jsToFixed(t.yieldOnCost!, 2)}%',
            yocSub: t.yieldOnCost == null
                ? tr('no contributions recorded')
                : tr('{a} on {b}', {
                    'a': _rm(t.dividends12),
                    'b': _rm(t.contributed),
                  }),
          ),
    dividendLine: t.dividendCount == 0
        ? null
        : t.total > 0
        ? tr('Dividends last 12 months {a} · yield {y}% on current value.', {
            'a': _rm(t.dividends12),
            'y': jsToFixed(t.yield12, 2),
          })
        : tr('Dividends last 12 months {a}.', {'a': _rm(t.dividends12)}),
    accounts: accounts.length < 2
        ? null
        : [
            for (final a in accounts)
              (
                a.key,
                a.value.$2 == 1
                    ? '1 holding'
                    : tr('{n} holdings', {'n': a.value.$2}),
                _rm(a.value.$1),
              ),
          ],
    rows: [for (final h in list) investRow(st, h, today)],
  );
}

// ------------------------------------------------------------ changes

/// One valuation per day: today's figure replaces an earlier one that day.
void snapshotValuation(Json h, String date) {
  final value = jsonNum(investmentValue(h));
  final vals =
      (h['valuations'] is List ? h['valuations'] as List : null) ??
      (h['valuations'] = <Object?>[]) as List;
  final same = vals.whereType<Map>().where((v) => v['date'] == date);
  if (same.isNotEmpty) {
    same.first['value'] = value;
  } else {
    vals.add(<String, Object?>{'date': date, 'value': value});
  }
  _sortByDate(vals);
}

void _sortByDate(List list) {
  final sorted = stableSorted(
    list.toList(),
    (a, b) =>
        jsString((a as Map)['date']).compareTo(jsString((b as Map)['date'])),
  );
  list
    ..clear()
    ..addAll(sorted);
}

/// Money to 2 places (units × price leaves float dust: 1823.9999999999998).
double _sen(double x) => (x * 100).round() / 100;

String get _tooLarge => tr('That’s too large. Up to 100,000,000.');

/// The add form as typed.
class InvestDraft {
  InvestDraft({
    this.kind = 'balance',
    this.name = '',
    this.account = 'ASB',
    this.balance = '',
    this.units = '',
    this.unitPrice = '',
    this.costBasis = '',
  });

  /// "balance" or "units".
  String kind;
  String name;
  String account;
  String balance;
  String units;
  String unitPrice;
  String costBasis;
}

double? _num(String s) {
  final t = s.trim().replaceAll('−', '-');
  if (t.isEmpty) return null;
  final v = jsNumber(t);
  return v.isFinite ? v : null;
}

/// Field → what's wrong; empty when it can be added.
Map<String, String> investDraftErrors(InvestDraft f) {
  final e = <String, String>{};
  if (f.name.trim().isEmpty) e['name'] = tr('Enter a name.');
  if (f.kind == 'units') {
    final u = _num(f.units);
    if (u == null || u <= 0) e['units'] = tr('Enter how many units, above 0.');
    final p = _num(f.unitPrice);
    if (p == null || p <= 0) {
      e['unitPrice'] = tr('Enter the unit price, above 0.');
    }
    if (f.costBasis.trim().isNotEmpty) {
      final c = _num(f.costBasis);
      if (c == null || c < 0) {
        e['costBasis'] = tr('Enter what you paid, or leave it empty.');
      } else if (c > kMaxAmount) {
        e['costBasis'] = _tooLarge;
      }
    }
  } else {
    final b = _num(f.balance);
    if (b == null || b < 0) {
      e['balance'] = tr('Enter its current value, or 0.');
    } else if (b > kMaxAmount) {
      e['balance'] = _tooLarge;
    }
  }
  return e;
}

sealed class InvestSave {
  const InvestSave();
}

class InvestSaved extends InvestSave {
  const InvestSaved(this.id, this.toast);
  final String id;
  final String toast;
}

class InvestRefused extends InvestSave {
  const InvestRefused(this.errors);
  final Map<String, String> errors;
}

class InvestGated extends InvestSave {
  const InvestGated(this.reason);
  final String reason;
}

/// The #form-investment submit. The opening position is the first flow and
/// the first valuation, so the return maths starts from it.
InvestSave addInvestment(
  Json st,
  InvestDraft f,
  String Function() uid, {
  required bool pro,
  required DateTime now,
  int? createdAt,
}) {
  final errors = investDraftErrors(f);
  if (errors.isNotEmpty) return InvestRefused(errors);
  final gate = investGate(st, pro: pro);
  if (gate != null) return InvestGated(gate);
  final units = f.kind == 'units';
  final name = f.name.trim();
  final account = kInvestmentAccounts.contains(f.account) ? f.account : 'Other';
  final today = dayIso(now);
  final Json h = {
    'id': uid(),
    'name': name,
    'kind': units ? 'units' : 'balance',
    'account': account,
    'balance': 0,
    'units': 0,
    'unitPrice': 0,
    'costBasis': 0,
    'zakatable': account != 'EPF',
    'expectedReturn': 0,
    'createdAt': createdAt ?? now.millisecondsSinceEpoch,
    'flows': <Object?>[],
    'valuations': <Object?>[],
    'dividends': <Object?>[],
  };
  if (units) {
    final u = _num(f.units)!, p = _num(f.unitPrice)!;
    final c = _num(f.costBasis);
    h['units'] = jsonNum(u);
    h['unitPrice'] = jsonNum(p);
    h['costBasis'] = jsonNum(c != null && c > 0 ? c : _sen(u * p));
  } else {
    h['balance'] = jsonNum(_num(f.balance)!);
  }
  h['flows'] = <Object?>[
    <String, Object?>{
      'date': today,
      'amount': units ? h['costBasis'] : h['balance'],
    },
  ];
  h['valuations'] = <Object?>[
    <String, Object?>{'date': today, 'value': jsonNum(investmentValue(h))},
  ];
  ((st['investments'] ??= <Object?>[]) as List).add(h);
  return InvestSaved(
    jsString(h['id']),
    tr('Holding added: {name}', {'name': name}),
  );
}

/// What a panel did: the toast, or what's wrong with the box.
sealed class InvestAct {
  const InvestAct();
}

class InvestActed extends InvestAct {
  const InvestActed(this.toast);
  final String toast;
}

class InvestActRefused extends InvestAct {
  const InvestActRefused(this.error);
  final String error;
}

/// Top up (negative to withdraw), dated today. Moves the value and the
/// cost basis, then re-values the holding for today.
InvestAct investTopUp(Json st, String id, String typed, DateTime now) {
  final h = holdingOf(st, id);
  if (h == null) return const InvestActRefused('');
  final amount = _num(typed);
  if (amount == null || amount == 0) {
    return InvestActRefused(tr('Enter an amount (negative to withdraw).'));
  }
  final value = investmentValue(h);
  // The web booked the whole withdrawal and set the value to 0, so the
  // holding read "Contributed -RM 8,500.00".
  if (amount < 0 && -amount > value + 0.005) {
    return InvestActRefused(
      tr('That’s more than it holds ({a}).', {'a': _rm(value)}),
    );
  }
  if (amount > kMaxAmount) return InvestActRefused(_tooLarge);
  final today = dayIso(now);
  final flows =
      (h['flows'] is List ? h['flows'] as List : null) ??
      (h['flows'] = <Object?>[]) as List;
  flows.add(<String, Object?>{'date': today, 'amount': jsonNum(amount)});
  _sortByDate(flows);
  if (_units(h)) {
    final price = finiteOr0(h['unitPrice']);
    if (price > 0) {
      h['units'] = jsonNum(math.max(0, finiteOr0(h['units']) + amount / price));
    }
    h['costBasis'] = jsonNum(math.max(0, finiteOr0(h['costBasis']) + amount));
  } else {
    h['balance'] = jsonNum(math.max(0, finiteOr0(h['balance']) + amount));
  }
  snapshotValuation(h, today);
  return InvestActed(
    amount >= 0
        ? tr('Top-up recorded: {a}', {'a': _rm(amount)})
        : tr('Withdrawal recorded: {a}', {'a': _rm(-amount)}),
  );
}

/// Update value: the new value (or unit price), no money moved.
InvestAct investRevalue(Json st, String id, String typed, DateTime now) {
  final h = holdingOf(st, id);
  if (h == null) return const InvestActRefused('');
  final v = _num(typed);
  if (v == null || v < 0) {
    return InvestActRefused(
      _units(h)
          ? tr('Enter the unit price, or 0.')
          : tr('Enter its value, or 0.'),
    );
  }
  if (v > kMaxAmount) return InvestActRefused(_tooLarge);
  h[_units(h) ? 'unitPrice' : 'balance'] = jsonNum(v);
  snapshotValuation(h, dayIso(now));
  return InvestActed(
    '${jsString(h['name'])} revalued: ${_rm(investmentValue(h))}',
  );
}

/// The Update value box opens on today's figure.
String investRevalueStart(Json h) =>
    jsNumStr(finiteOr0(h[_units(h) ? 'unitPrice' : 'balance']));

/// A dividend on [date]. Reinvested, it adds to the holding (a return, not
/// money put in: no flow, no cost) and the holding is valued today.
InvestAct investDividend(
  Json st,
  String id,
  String typed,
  String date,
  bool reinvested,
  DateTime now,
) {
  final h = holdingOf(st, id);
  if (h == null) return const InvestActRefused('');
  final amount = _num(typed);
  if (amount == null || amount <= 0) {
    return InvestActRefused(tr('Enter a positive amount.'));
  }
  if (amount > kMaxAmount) return InvestActRefused(_tooLarge);
  final today = dayIso(now);
  final day = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ? date : today;
  final divs =
      (h['dividends'] is List ? h['dividends'] as List : null) ??
      (h['dividends'] = <Object?>[]) as List;
  divs.add(<String, Object?>{
    'date': day,
    'amount': jsonNum(amount),
    'reinvested': reinvested,
  });
  _sortByDate(divs);
  if (reinvested) {
    if (_units(h)) {
      final price = finiteOr0(h['unitPrice']);
      if (price > 0) {
        h['units'] = jsonNum(finiteOr0(h['units']) + amount / price);
      }
    } else {
      h['balance'] = jsonNum(finiteOr0(h['balance']) + amount);
    }
    // The web valued it on the dividend's date, stamping today's whole
    // value on a past day.
    snapshotValuation(h, today);
  }
  return InvestActed(
    reinvested
        ? tr('Dividend reinvested: {a}', {'a': _rm(amount)})
        : tr('Dividend recorded: {a}', {'a': _rm(amount)}),
  );
}

// ------------------------------------------------------------ edit

class InvestEditDraft {
  InvestEditDraft({
    required this.units,
    this.name = '',
    this.account = 'Other',
    this.balance = '',
    this.unitCount = '',
    this.unitPrice = '',
    this.costBasis = '',
    this.zakatable = true,
  });

  factory InvestEditDraft.of(Json h) => InvestEditDraft(
    units: _units(h),
    name: jsString(h['name']),
    account: kInvestmentAccounts.contains(h['account'])
        ? h['account'] as String
        : 'Other',
    balance: jsNumStr(finiteOr0(h['balance'])),
    unitCount: jsNumStr(finiteOr0(h['units'])),
    unitPrice: jsNumStr(finiteOr0(h['unitPrice'])),
    costBasis: jsNumStr(finiteOr0(h['costBasis'])),
    zakatable: jsTruthy(h['zakatable']),
  );

  /// A units holding (its kind doesn't change once added).
  final bool units;
  String name;
  String account;
  String balance;
  String unitCount;
  String unitPrice;
  String costBasis;
  bool zakatable;
}

Map<String, String> investEditErrors(InvestEditDraft f) {
  final e = <String, String>{};
  if (f.name.trim().isEmpty) e['name'] = tr('Enter a name.');
  void money(String key, String typed, String ask) {
    final v = _num(typed);
    if (v == null || v < 0) {
      e[key] = ask;
    } else if (v > kMaxAmount) {
      e[key] = _tooLarge;
    }
  }

  if (f.units) {
    money('units', f.unitCount, tr('Enter how many units, or 0.'));
    money('unitPrice', f.unitPrice, tr('Enter the unit price, or 0.'));
    money('costBasis', f.costBasis, tr('Enter what you paid in total, or 0.'));
  } else {
    money('balance', f.balance, tr('Enter its current value, or 0.'));
  }
  return e;
}

/// Save the edit dialog: the figures are re-valued for today (no top-up).
/// Without zakat on there's no switch, so the flag follows the account.
Map<String, String> editInvestment(
  Json st,
  String id,
  InvestEditDraft f,
  DateTime now,
) {
  final h = holdingOf(st, id);
  if (h == null) return const {'name': ''};
  final errors = investEditErrors(f);
  if (errors.isNotEmpty) return errors;
  if (f.units) {
    h['units'] = jsonNum(_num(f.unitCount)!);
    h['unitPrice'] = jsonNum(_num(f.unitPrice)!);
    h['costBasis'] = jsonNum(_num(f.costBasis)!);
  } else {
    h['balance'] = jsonNum(_num(f.balance)!);
  }
  final account = kInvestmentAccounts.contains(f.account)
      ? f.account
      : jsString(h['account']);
  final changed = account != h['account'];
  h['name'] = f.name.trim();
  h['account'] = account;
  if (zakatSurfaceOn(st)) {
    h['zakatable'] = f.zakatable;
  } else if (changed) {
    h['zakatable'] = account != 'EPF';
  }
  snapshotValuation(h, dayIso(now));
  return const {};
}

class InvestDeleted {
  InvestDeleted(this.toast, this._index, this._h);
  final String toast;
  final int _index;
  final Json _h;

  void undo(Json st) {
    final list = (st['investments'] ??= <Object?>[]) as List;
    list.insert(_index > list.length ? list.length : _index, _h);
  }
}

/// Delete with Undo (the web asked first and had no way back).
InvestDeleted? deleteInvestment(Json st, String id) {
  final list = st['investments'];
  if (list is! List) return null;
  final i = list.indexWhere((h) => h is Map && h['id'] == id);
  if (i < 0) return null;
  final h = (list.removeAt(i) as Map).cast<String, Object?>();
  return InvestDeleted(
    tr('Deleted {name}', {'name': jsString(h['name'])}),
    i,
    h,
  );
}
