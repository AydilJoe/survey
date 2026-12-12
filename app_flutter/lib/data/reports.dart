// Reports (#tab-reports, app/reports.js): the filters (range presets or a
// custom range, which kinds count, one category), the headline (total,
// average a day, entries, biggest day, the period before), spending by
// category, the trend bars and the top five; the monthly recap card
// (app/recap.js, its template: the phone's AI and Kira AI+ come with their
// own parts); and Home's Top spending card (homeCatsData). Checked against
// the web's own results in test/reports_test.dart.
//
// Where the app does better than the web (docs/flutter-progress.md):
//  - "This month" is compared with the same days of last month (as the
//    recap above it does), "This week" with the same days of last week, a
//    month with the month before and three months with the three before.
//    The web compared with the days just before, so 1–10 December was set
//    against 21–30 November and October lost its 1st;
//  - a custom range whose dates are the wrong way round is read the right
//    way round, instead of showing nothing;
//  - the note "Pie always shows expenses" shows when Expense is unticked
//    (the web checked the wrong thing and never showed it);
//  - with nothing in the range the trend says so instead of drawing a row
//    of empty bars;
//  - the recap says a category once when it both took and rose the most.
import 'package:duitful/i18n.dart';

import '../money.dart';
import 'glance.dart' show kShortMonths, monthYearOf, toSen;
import 'js.dart';
import 'monthly.dart' show dayTitle, jsToFixed;
import 'pools.dart' show poolLimit, poolUsage;
import 'state.dart';

List<Json> _list(Json st, String k) => [
  for (final x in (st[k] is List ? st[k] as List : const []))
    if (x is Map) x.cast<String, dynamic>(),
];

double _amt(Object? v) {
  final n = jsNumber(v);
  return n.isNaN ? 0 : n;
}

String _rm(double x) => formatRm(toSen(x));
String _kind(Json e) => jsTruthy(e['kind']) ? jsString(e['kind']) : 'expense';
String _cat(Json e) =>
    jsTruthy(e['category']) ? jsString(e['category']) : 'Others';
double _round2(double x) => jsRound(x * 100) / 100;

DateTime _day(String iso) {
  final p = iso.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

String _shift(String iso, int days) {
  final d = _day(iso);
  return dayIso(DateTime(d.year, d.month, d.day + days));
}

int _daysBetween(String a, String b) =>
    (_day(b).difference(_day(a)).inHours / 24).round() + 1;

int _monthDays(String month) {
  final p = month.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]) + 1, 0).day;
}

/// "Nov" for "2026-11" (the trend's month labels).
String _shortMonth(String month) =>
    kShortMonths[int.parse(month.split('-')[1]) - 1];

// ---------------------------------------------------------------- filters

List<(String, String)> get kReportsPresets => [
  ('today', 'Today'),
  ('thisWeek', tr('This week')),
  ('thisMonth', tr('This month')),
  ('lastMonth', tr('Last month')),
  ('last3Months', tr('Last 3 months')),
  ('custom', 'Custom'),
];

List<(String, String)> get kReportsKinds => [
  ('expense', 'Expense'),
  ('debt', tr('Debt payment')),
  ('saving', tr('Saving deposit')),
];

/// reportsState: not kept in the vault, as on the web.
class ReportsFilter {
  const ReportsFilter({
    this.preset = 'thisMonth',
    this.customStart,
    this.customEnd,
    this.kinds = const {'expense', 'debt', 'saving'},
    this.category = '',
  });

  final String preset;
  final String? customStart;
  final String? customEnd;
  final Set<String> kinds;

  /// '' for all categories.
  final String category;

  ReportsFilter copyWith({
    String? preset,
    String? customStart,
    String? customEnd,
    Set<String>? kinds,
    String? category,
  }) => ReportsFilter(
    preset: preset ?? this.preset,
    customStart: customStart ?? this.customStart,
    customEnd: customEnd ?? this.customEnd,
    kinds: kinds ?? this.kinds,
    category: category ?? this.category,
  );

  /// Picking Custom for the first time starts it on this month so far.
  ReportsFilter pick(String preset, DateTime now) {
    if (preset == 'custom' && (customStart == null || customEnd == null)) {
      return copyWith(
        preset: preset,
        customStart: dayIso(DateTime(now.year, now.month, 1)),
        customEnd: dayIso(now),
      );
    }
    return copyWith(preset: preset);
  }
}

/// reportsRange: the first and last day the page covers. A custom range
/// given backwards is read forwards.
(String, String) reportsRange(ReportsFilter f, DateTime now) {
  final today = dayIso(now);
  final monthStart = dayIso(DateTime(now.year, now.month, 1));
  switch (f.preset) {
    case 'today':
      return (today, today);
    case 'thisWeek':
      // Back to Monday.
      return (_shift(today, -(now.weekday - 1)), today);
    case 'lastMonth':
      final ref = DateTime(now.year, now.month - 1, 1);
      return (dayIso(ref), dayIso(DateTime(ref.year, ref.month + 1, 0)));
    case 'last3Months':
      return (dayIso(DateTime(now.year, now.month - 2, 1)), today);
    case 'custom':
      final a = f.customStart ?? today, b = f.customEnd ?? today;
      return a.compareTo(b) <= 0 ? (a, b) : (b, a);
    default:
      return (monthStart, today);
  }
}

/// "Tue, 1 Dec – Today", or one day.
String reportsRangeLabel(String start, String end, DateTime now) => start == end
    ? dayTitle(start, now)
    : '${dayTitle(start, now)} – ${dayTitle(end, now)}';

/// The period the headline compares with, and what to call it.
class PriorPeriod {
  const PriorPeriod(this.start, this.end, this.name, this.inName);
  final String start;
  final String end;

  /// "the same days last month"; "prior period" for a custom range, as the
  /// web says it.
  final String name;

  /// The same, after "in": "the prior period" for a custom range.
  final String inName;
}

PriorPeriod reportsPrior(ReportsFilter f, String start, String end) {
  switch (f.preset) {
    case 'today':
      final d = _shift(start, -1);
      return PriorPeriod(d, d, tr('the day before'), tr('the day before'));
    case 'thisWeek':
      return PriorPeriod(
        _shift(start, -7),
        _shift(end, -7),
        tr('the same days last week'),
        tr('the same days last week'),
      );
    case 'thisMonth':
      final prev = shiftMonth(start.substring(0, 7), -1);
      final day = int.parse(end.substring(8, 10));
      final last = day < _monthDays(prev) ? day : _monthDays(prev);
      return PriorPeriod(
        '$prev-01',
        '$prev-${last.toString().padLeft(2, '0')}',
        tr('the same days last month'),
        tr('the same days last month'),
      );
    case 'lastMonth':
      final prev = shiftMonth(start.substring(0, 7), -1);
      return PriorPeriod(
        '$prev-01',
        '$prev-${_monthDays(prev).toString().padLeft(2, '0')}',
        tr('the month before'),
        tr('the month before'),
      );
    case 'last3Months':
      final from = shiftMonth(start.substring(0, 7), -3);
      final to = shiftMonth(end.substring(0, 7), -3);
      final day = int.parse(end.substring(8, 10));
      final last = day < _monthDays(to) ? day : _monthDays(to);
      return PriorPeriod(
        '$from-01',
        '$to-${last.toString().padLeft(2, '0')}',
        tr('the 3 months before'),
        tr('the 3 months before'),
      );
    default:
      final days = _daysBetween(start, end);
      final priorEnd = _shift(start, -1);
      return PriorPeriod(
        _shift(priorEnd, -(days < 1 ? 0 : days - 1)),
        priorEnd,
        tr('prior period'),
        tr('the prior period'),
      );
  }
}

bool _passes(Json e, ReportsFilter f, String start, String end) {
  final kind = _kind(e);
  if (!f.kinds.contains(kind)) return false;
  if (f.category.isNotEmpty && (kind != 'expense' || _cat(e) != f.category)) {
    return false;
  }
  final date = e['date'];
  if (!jsTruthy(date)) return false;
  final d = jsString(date);
  return d.compareTo(start) >= 0 && d.compareTo(end) <= 0;
}

// ------------------------------------------------------------------- view

/// The line under the headline: the period before.
class ReportsVs {
  const ReportsVs(
    this.text, {
    this.change = '',
    this.up = false,
    this.down = false,
    this.title = '',
  });

  /// "vs the same days last month (Sun, 1 Nov – Tue, 10 Nov): RM 734.75 ·"
  /// or the whole "Nothing logged in …" line.
  final String text;

  /// "▲ 201%", "▼ 23%", "▲ 44×", or ''.
  final String change;
  final bool up;
  final bool down;

  /// "4330% increase from prior period" behind a "44×".
  final String title;
}

class PieSlice {
  const PieSlice({
    required this.name,
    required this.amount,
    required this.value,
    required this.pct,
    required this.count,
    required this.colour,
  });
  final String name;

  /// "RM 1,200.00".
  final String amount;
  final double value;

  /// "70%".
  final String pct;

  /// "1 entry".
  final String count;

  /// Index into [kChartColors].
  final int colour;
}

/// CHART_COLORS: the pool colours, then warm grey for "Other".
const kChartColors = [
  0xFFE07A5F,
  0xFF81B29A,
  0xFF5A7BA8,
  0xFF9B7EBD,
  0xFFE08585,
  0xFFE6B85C,
  0xFF9A8E80,
];

class TrendBar {
  const TrendBar({
    required this.key,
    required this.label,
    required this.value,
    required this.height,
    required this.total,
  });

  /// The day or month: "2026-12-02", "2026-11".
  final String key;

  /// "2", "Nov".
  final String label;

  /// "RM 1,200.00", "1.2k" on a dense chart's peaks, or ''.
  final String value;

  /// 0…1 of the tallest bar.
  final double height;

  /// "RM 1,200.00", for the bar's semantics.
  final String total;
}

class TopRow {
  const TopRow(this.id, this.name, this.meta, this.amount);
  final String id;
  final String name;

  /// "Wed, 2 Dec · Entertainment".
  final String meta;
  final String amount;
}

class ReportsView {
  const ReportsView({
    required this.range,
    required this.total,
    required this.avg,
    required this.count,
    required this.countSub,
    required this.biggest,
    required this.vs,
    required this.slices,
    required this.spendTotal,
    required this.kindNote,
    required this.trendHint,
    required this.trend,
    required this.dense,
    required this.top,
    required this.categories,
    required this.category,
  });

  final String range;
  final String total;
  final String avg;
  final int count;

  /// "across 10 days", "nothing logged".
  final String countSub;

  /// "RM 1,200.00 · Wed, 2 Dec", or "—".
  final String biggest;
  final ReportsVs? vs;

  /// Empty: "No categorized spending in this period."
  final List<PieSlice> slices;

  /// "RM 1,709.80 spent · 7 categories".
  final String spendTotal;

  /// Expense is unticked, yet the pie shows spending.
  final bool kindNote;

  /// "Daily · 10 days · peak on Wed, 2 Dec (RM 1,200.00)".
  final String trendHint;

  /// Empty when nothing was logged in the range.
  final List<TrendBar> trend;

  /// More than 14 bars: narrow ones.
  final bool dense;
  final List<TopRow> top;

  /// Every category spending has used, for the picker.
  final List<String> categories;

  /// The category filter as it applies ('' when it went away).
  final String category;
}

/// compactAmount: "1.2k", "15k", "2.5m", "750".
String compactAmount(double n) {
  final a = n.abs();
  final sign = n < 0 ? '-' : '';
  String trim(String s) => s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  if (a >= 1e6) return '$sign${trim(jsToFixed(a / 1e6, a >= 1e7 ? 0 : 1))}m';
  if (a >= 1000) {
    return '$sign${trim(jsToFixed(a / 1000, a >= 10000 ? 0 : 1))}k';
  }
  return '$sign${jsNumStr(jsRound(a))}';
}

/// refreshReportsCategoryOptions: every category spending has used, sorted.
List<String> reportsCategories(Json st) {
  final seen = <String>{};
  for (final e in _list(st, 'dailyExpenses')) {
    if (_kind(e) == 'expense' && jsTruthy(e['category'])) {
      seen.add(jsString(e['category']));
    }
  }
  return seen.toList()..sort();
}

/// reportsCategoryLabel: what a top-five row is, when it has no note.
String _label(Json st, Json e) {
  final kind = _kind(e);
  if (kind == 'debt') {
    for (final d in _list(st, 'debts')) {
      if (d['id'] == e['debtId'] && jsTruthy(d['name'])) {
        return jsString(d['name']);
      }
    }
    return jsTruthy(e['debtName'])
        ? jsString(e['debtName'])
        : tr('Debt payment');
  }
  if (kind == 'saving') {
    for (final g in _list(st, 'savings')) {
      if (g['id'] == e['savingId']) {
        return jsTruthy(g['name']) ? jsString(g['name']) : 'Saving';
      }
    }
    return jsTruthy(e['savingName']) ? jsString(e['savingName']) : 'Saving';
  }
  return _cat(e);
}

ReportsView reportsView(Json st, ReportsFilter filter, DateTime now) {
  final categories = reportsCategories(st);
  final f = filter.category.isEmpty || categories.contains(filter.category)
      ? filter
      : filter.copyWith(category: '');
  final (start, end) = reportsRange(f, now);
  final all = _list(st, 'dailyExpenses');
  final entries = [
    for (final e in all)
      if (_passes(e, f, start, end)) e,
  ];
  final total = entries.fold(0.0, (s, e) => s + _amt(e['amount']));
  final span = _daysBetween(start, end);
  final days = span < 1 ? 1 : span;

  final dayTotals = <String, double>{};
  for (final e in entries) {
    final d = jsString(e['date']);
    dayTotals[d] = (dayTotals[d] ?? 0) + _amt(e['amount']);
  }
  MapEntry<String, double>? biggest;
  for (final x in dayTotals.entries) {
    if (biggest == null || x.value > biggest.value) biggest = x;
  }

  // The period before, with the same kinds and category.
  final prior = reportsPrior(f, start, end);
  final priorTotal = all
      .where((e) => _passes(e, f, prior.start, prior.end))
      .fold(0.0, (s, e) => s + _amt(e['amount']));
  final when = prior.start == prior.end
      ? dayTitle(prior.start, now)
      : '${dayTitle(prior.start, now)} – ${dayTitle(prior.end, now)}';
  ReportsVs? vs;
  if (priorTotal == 0 && total > 0) {
    vs = ReportsVs(
      tr('Nothing logged in {period} ({when}) to compare with.', {
        'period': prior.inName,
        'when': when,
      }),
    );
  } else if (priorTotal > 0 || total > 0) {
    final delta = total - priorTotal;
    var pct = '—';
    var title = '';
    if (priorTotal > 0) {
      final ratio = delta / priorTotal * 100;
      if (ratio.abs() >= 1000) {
        pct = '${jsToFixed(total / priorTotal, 0)}×';
        title = tr('{p}% increase from prior period', {
          'p': jsToFixed(ratio, 0),
        });
      } else {
        pct = '${jsToFixed(ratio.abs(), 0)}%';
      }
    }
    final arrow = delta > 0
        ? '▲'
        : delta < 0
        ? '▼'
        : '▬';
    vs = ReportsVs(
      tr('vs {period} ({when}): {a} ·', {
        'period': prior.name,
        'when': when,
        'a': _rm(priorTotal),
      }),
      change: '$arrow $pct',
      up: delta > 0,
      down: delta < 0,
      title: title,
    );
  }

  // Spending by category: spending only, whichever kinds are ticked.
  final buckets = <String, (double, int)>{};
  for (final e in all) {
    if (_kind(e) != 'expense') continue;
    final d = e['date'];
    if (!jsTruthy(d) ||
        jsString(d).compareTo(start) < 0 ||
        jsString(d).compareTo(end) > 0) {
      continue;
    }
    if (f.category.isNotEmpty && _cat(e) != f.category) continue;
    final b = buckets[_cat(e)] ?? (0.0, 0);
    buckets[_cat(e)] = (b.$1 + _amt(e['amount']), b.$2 + 1);
  }
  final sorted = stableSorted(
    buckets.entries.toList(),
    (a, b) => b.value.$1.compareTo(a.value.$1),
  );
  final top6 = sorted.take(6).toList();
  final rest = sorted.skip(6).toList();
  final raw = <(String, double, int, bool)>[
    for (final x in top6) (x.key, x.value.$1, x.value.$2, false),
    if (rest.isNotEmpty)
      (
        'Other',
        rest.fold(0.0, (s, x) => s + x.value.$1),
        rest.fold(0, (s, x) => s + x.value.$2),
        true,
      ),
  ];
  final visible = raw.where((s) => s.$2 > 0).toList();
  final spent = visible.fold(0.0, (s, x) => s + x.$2);
  final slices = spent <= 0
      ? const <PieSlice>[]
      : [
          for (final (i, s) in visible.indexed)
            PieSlice(
              name: s.$1,
              amount: _rm(s.$2),
              value: s.$2,
              pct: '${jsToFixed(s.$2 / spent * 100, 0)}%',
              count: trn(s.$3, '{n} entry', '{n} entries'),
              colour: s.$4 ? kChartColors.length - 1 : i,
            ),
        ];
  final spendTotal = slices.isEmpty
      ? ''
      : '${tr('{a} spent', {'a': _rm(spent)})} · '
            '${trn(slices.length, '{n} category', '{n} categories')}';

  // Trend: a bar a day up to 62 days, else a bar a month.
  final bars = <(String, String, double)>[];
  String hint;
  if (days <= 62) {
    for (var i = 0; i < days; i++) {
      final iso = _shift(start, i);
      bars.add((iso, '${int.parse(iso.substring(8))}', dayTotals[iso] ?? 0));
    }
    hint = '${tr('Daily')} · ${trn(days, '{n} day', '{n} days')}';
  } else {
    final months = <String, double>{};
    for (final e in entries) {
      final ym = monthOf(e['date']);
      if (ym.isEmpty) continue;
      months[ym] = (months[ym] ?? 0) + _amt(e['amount']);
    }
    var cur = start.substring(0, 7);
    final last = end.substring(0, 7);
    while (cur.compareTo(last) <= 0) {
      bars.add((cur, _shortMonth(cur), months[cur] ?? 0));
      cur = shiftMonth(cur, 1);
    }
    hint = '${tr('Monthly')} · ${trn(bars.length, '{n} month', '{n} months')}';
  }
  var trend = <TrendBar>[];
  if (bars.any((b) => b.$3 > 0)) {
    final max = bars.fold(1.0, (m, b) => b.$3 > m ? b.$3 : m);
    final dense = bars.length > 12;
    final peaks = stableSorted(
      bars,
      (a, b) => b.$3.compareTo(a.$3),
    ).take(3).map((b) => b.$1).toSet();
    trend = [
      for (final b in bars)
        TrendBar(
          key: b.$1,
          label: b.$2,
          value: b.$3 > 0 && (!dense || peaks.contains(b.$1))
              ? (dense ? compactAmount(b.$3) : _rm(b.$3))
              : '',
          height: b.$3 / max,
          total: _rm(b.$3),
        ),
    ];
    // One bar far above the rest makes the others look like missing data:
    // name it.
    final nonZero = [
      for (final b in bars)
        if (b.$3 > 0) b.$3,
    ]..sort();
    if (nonZero.length >= 3) {
      final median = nonZero[nonZero.length ~/ 2];
      var peak = bars.first;
      for (final b in bars) {
        if (b.$3 > peak.$3) peak = b;
      }
      if (median > 0 && peak.$3 > median * 5) {
        final at = days <= 62 ? dayTitle(peak.$1, now) : monthYearOf(peak.$1);
        hint =
            '$hint · ${tr('peak on {when} ({a})', {'when': at, 'a': _rm(peak.$3)})}';
      }
    }
  }

  final top = stableSorted(
    entries,
    (a, b) => _amt(b['amount']).compareTo(_amt(a['amount'])),
  ).take(5);
  return ReportsView(
    range: reportsRangeLabel(start, end, now),
    total: _rm(total),
    avg: _rm(total / days),
    count: entries.length,
    countSub: entries.isEmpty
        ? tr('nothing logged')
        : trn(dayTotals.length, 'across {n} day', 'across {n} days'),
    biggest: biggest == null
        ? '—'
        : '${_rm(biggest.value)} · ${dayTitle(biggest.key, now)}',
    vs: vs,
    slices: slices,
    spendTotal: spendTotal,
    kindNote: !f.kinds.contains('expense'),
    trendHint: hint,
    trend: trend,
    dense: bars.length > 14,
    top: [
      for (final e in top)
        TopRow(
          jsString(e['id']),
          jsTruthy(e['note']) ? jsString(e['note']) : _label(st, e),
          [
            dayTitle(jsString(e['date']), now),
            if (jsTruthy(e['note'])) _label(st, e),
          ].join(' · '),
          _rm(_amt(e['amount'])),
        ),
    ],
    categories: categories,
    category: f.category,
  );
}

// ------------------------------------------------------------------ recap

const _recapSame = 0.05;
const _recapMinMove = 20.0;
const _recapFullUntilDay = 3;

class RecapMove {
  const RecapMove(this.name, this.delta);
  final String name;

  /// The change; for the top category, its amount.
  final double delta;
  double get amount => delta;
}

/// recapFacts: every figure the recap may say.
class RecapFacts {
  const RecapFacts({
    required this.month,
    required this.prev,
    required this.full,
    required this.day,
    required this.spent,
    required this.count,
    required this.prevSpent,
    required this.top,
    required this.rise,
    required this.fall,
    required this.poolsOver,
    required this.billsLeft,
  });

  final String month;
  final String prev;

  /// Last month in full (the 1st–3rd), else this month so far.
  final bool full;
  final int day;
  final double spent;
  final int count;
  final double? prevSpent;
  final RecapMove? top;
  final RecapMove? rise;
  final RecapMove? fall;
  final List<String> poolsOver;
  final int billsLeft;

  /// "December 2026 so far", "November 2026 recap".
  String get title => full
      ? tr('{month} recap', {'month': monthYearOf(month)})
      : tr('{month} so far', {'month': monthYearOf(month)});
}

({Map<String, double> by, double total, int count}) _spendByCat(
  Json st,
  String month,
  int lastDay,
) {
  final by = <String, double>{};
  var total = 0.0;
  var count = 0;
  for (final e in _list(st, 'dailyExpenses')) {
    final d = e['date'];
    if (_kind(e) != 'expense' || !jsTruthy(d) || monthOf(d) != month) continue;
    final dd = jsString(d);
    if (jsNumber(dd.length >= 10 ? dd.substring(8, 10) : dd.substring(8)) >
        lastDay) {
      continue;
    }
    final a = _amt(e['amount']);
    if (!(a > 0)) continue;
    by[_cat(e)] = (by[_cat(e)] ?? 0) + a;
    total += a;
    count++;
  }
  return (by: by, total: _round2(total), count: count);
}

/// The month the card talks about, or null with no spending in it.
RecapFacts? recapFacts(Json st, String today) {
  final day = int.parse(today.substring(8, 10));
  final thisMonth = today.substring(0, 7);
  final lastMonth = shiftMonth(thisMonth, -1);
  final lastHas = _spendByCat(st, lastMonth, 31).count > 0;
  final full = day <= _recapFullUntilDay && lastHas;
  final month = full ? lastMonth : thisMonth;
  final prev = shiftMonth(month, -1);
  final now = _spendByCat(st, month, full ? 31 : day);
  if (now.count == 0) return null;
  final before = _spendByCat(
    st,
    prev,
    full ? 31 : (day < _monthDays(prev) ? day : _monthDays(prev)),
  );

  final cats = stableSorted(
    now.by.entries.toList(),
    (a, b) => b.value.compareTo(a.value),
  );
  RecapMove? rise, fall;
  if (before.count > 0) {
    final names = {...now.by.keys, ...before.by.keys};
    for (final n in names) {
      final d = _round2((now.by[n] ?? 0) - (before.by[n] ?? 0));
      if (d >= _recapMinMove && (rise == null || d > rise.delta)) {
        rise = RecapMove(n, d);
      }
      if (d <= -_recapMinMove && (fall == null || d < fall.delta)) {
        fall = RecapMove(n, d);
      }
    }
  }
  bool over(Json p) {
    final lim = poolLimit(st, p, month);
    return lim > 0 && poolUsage(st, jsString(p['id']), month) > lim + 0.005;
  }

  final poolsOver = [
    for (final p in _list(st, 'budgetPools'))
      if (!jsTruthy(p['system']) && p['active'] != false && over(p))
        jsString(p['name']),
  ];
  final billsLeft = full
      ? 0
      : _list(st, 'expenses')
            .where((x) => x['month'] == thisMonth && jsNumber(x['day']) > day)
            .length;
  return RecapFacts(
    month: month,
    prev: prev,
    full: full,
    day: day,
    spent: now.total,
    count: now.count,
    prevSpent: before.count > 0 ? before.total : null,
    top: cats.isEmpty
        ? null
        : RecapMove(cats.first.key, _round2(cats.first.value)),
    rise: rise,
    fall: fall,
    poolsOver: poolsOver,
    billsLeft: billsLeft,
  );
}

/// recapTemplate: the same facts as sentences.
String recapText(RecapFacts f) {
  final m = monthYearOf(f.month), p = monthYearOf(f.prev);
  final out = <String>[
    f.full
        ? tr('You spent {a} in {month}.', {'a': _rm(f.spent), 'month': m})
        : tr("You've spent {a} so far in {month}.", {
            'a': _rm(f.spent),
            'month': m,
          }),
  ];
  final prevSpent = f.prevSpent;
  if (prevSpent != null) {
    final diff = _round2(f.spent - prevSpent);
    final limit = prevSpent * _recapSame > 10 ? prevSpent * _recapSame : 10;
    if (diff.abs() < limit) {
      out.add(
        tr(
          f.full
              ? 'About the same as {prev}.'
              : 'About the same as the same days of {prev}.',
          {'prev': p},
        ),
      );
    } else if (diff < 0) {
      out.add(
        tr(
          f.full
              ? "That's {b} less than {prev}."
              : "That's {b} less than the same days of {prev}.",
          {'b': _rm(-diff), 'prev': p},
        ),
      );
    } else {
      out.add(
        tr(
          f.full
              ? "That's {b} more than {prev}."
              : "That's {b} more than the same days of {prev}.",
          {'b': _rm(diff), 'prev': p},
        ),
      );
    }
  }
  final top = f.top, rise = f.rise, fall = f.fall;
  if (top != null && rise != null && rise.name == top.name) {
    out.add(
      tr('{cat} took the most: {a}, up {b}.', {
        'cat': top.name,
        'a': _rm(top.amount),
        'b': _rm(rise.delta),
      }),
    );
  } else {
    if (top != null) {
      out.add(
        tr('{cat} took the most: {a}.', {
          'cat': top.name,
          'a': _rm(top.amount),
        }),
      );
    }
    if (rise != null) {
      out.add(
        tr('{cat} rose the most, up {a}.', {
          'cat': rise.name,
          'a': _rm(rise.delta),
        }),
      );
    } else if (fall != null) {
      out.add(
        tr('{cat} fell the most, down {a}.', {
          'cat': fall.name,
          'a': _rm(-fall.delta),
        }),
      );
    }
  }
  if (f.poolsOver.isNotEmpty) {
    out.add(
      trn(
        f.poolsOver.length,
        '{names} is over its budget pool.',
        '{names} are over their budget pools.',
        {'names': f.poolsOver.join(', ')},
      ),
    );
  }
  if (f.billsLeft > 0) {
    out.add(
      trn(
        f.billsLeft,
        '{n} recurring bill is still due this month.',
        '{n} recurring bills are still due this month.',
      ),
    );
  }
  return out.join(' ');
}

// -------------------------------------------------------------- home cats

const kHomeCatsMax = 3;

class HomeCat {
  const HomeCat(this.name, this.amount, this.share);
  final String name;

  /// "RM 1,200.00".
  final String amount;

  /// The bar's width, 0.02…1.
  final double share;
}

class HomeCats {
  const HomeCats(this.sub, this.rows);

  /// "RM 1,734.80 this month".
  final String sub;
  final List<HomeCat> rows;
}

/// homeCatsData / renderHomeCats: the month's three biggest categories, or
/// null with no spending (the card hides).
HomeCats? homeCats(Json st, DateTime now) {
  final m = monthIso(now);
  final by = <String, double>{};
  var total = 0.0;
  for (final e in _list(st, 'dailyExpenses')) {
    if (_kind(e) != 'expense' ||
        !jsTruthy(e['date']) ||
        !jsString(e['date']).startsWith(m)) {
      continue;
    }
    final a = _amt(e['amount']);
    if (a <= 0) continue;
    final c = jsString(e['category'] ?? '').trim();
    final cat = c.isEmpty ? 'Others' : c;
    by[cat] = (by[cat] ?? 0) + a;
    total += a;
  }
  final top =
      (by.entries.toList()..sort((a, b) {
            final c = b.value.compareTo(a.value);
            return c != 0
                ? c
                : a.key.toLowerCase().compareTo(b.key.toLowerCase());
          }))
          .take(kHomeCatsMax)
          .toList();
  if (top.isEmpty || total <= 0) return null;
  return HomeCats(tr('{a} this month', {'a': _rm(total)}), [
    for (final x in top)
      HomeCat(
        x.key,
        _rm(x.value),
        (jsRound(x.value / total * 100).clamp(2, 100)) / 100,
      ),
  ]);
}
