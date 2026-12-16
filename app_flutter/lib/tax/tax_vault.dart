/// Tax against the vault (app/tax.js "gathering the inputs" to
/// taxNativeReminders): the year's claims, income and zakat, the estimate's
/// inputs, spending that looks like a relief, and the check-ins. Pure: the
/// vault, the rules and "now" come in.
library;

import 'dart:math' as math;

import '../data/js.dart';
import '../dates.dart';
import '../i18n.dart';
import 'tax_rules.dart';

/// state.tax, or an empty one.
Json taxStateOf(Json st) => st['tax'] is Map
    ? (st['tax'] as Map).cast<String, dynamic>()
    : <String, dynamic>{};

List _list(Object? v) => v is List ? v : const [];

/// The tax year on screen: the one picked, else the calendar's.
int taxYearOf(TaxRules rules, Json st, DateTime now) {
  final y = jsNumber(taxStateOf(st)['year']);
  return y.isFinite && y != 0 ? y.toInt() : rules.defaultYear(now);
}

/// The typed figures for [year] (pcb, epf, income).
({double pcb, double epf, double income}) taxFiguresOf(Json st, int year) {
  final f = taxStateOf(st)['figures'];
  final y = f is Map ? f['$year'] : null;
  if (y is! Map) return (pcb: 0, epf: 0, income: 0);
  return (
    pcb: finiteOr0(y['pcb']),
    epf: finiteOr0(y['epf']),
    income: finiteOr0(y['income']),
  );
}

List<Json> taxYearClaims(TaxRules rules, Json st, int year) => [
  for (final c in _list(taxStateOf(st)['claims']))
    if (c is Map && rules.dateInYear(c['date'], year))
      c.cast<String, dynamic>(),
];

double taxZakatPaid(TaxRules rules, Json st, int year) {
  final sh = st['shariah'];
  var s = 0.0;
  for (final h in _list(sh is Map ? sh['history'] : null)) {
    if (h is Map && rules.dateInYear(h['date'], year)) {
      s += finiteOr0(h['amount']);
    }
  }
  return s;
}

/// Income from the Monthly tab: a full twelve months as is, fewer months
/// averaged ×12 (someone who started in October isn't earning nothing).
({double annual, int months, bool projected}) taxIncomeFromEntries(
  TaxRules rules,
  Json st,
  int year,
) {
  final byMonth = <String, double>{};
  for (final i in _list(st['income'])) {
    if (i is! Map) continue;
    final m = i['month'];
    if (!jsTruthy(m) || !rules.monthInYear(m, year)) continue;
    final k = jsString(m);
    final a = jsNumber(i['amount']);
    byMonth[k] = (byMonth[k] ?? 0) + (a.isNaN || a == 0 ? 0 : a);
  }
  if (byMonth.isEmpty) return (annual: 0, months: 0, projected: false);
  final total = byMonth.values.fold(0.0, (s, v) => s + v);
  if (byMonth.length >= 12) {
    return (annual: total, months: 12, projected: false);
  }
  return (
    annual: total / byMonth.length * 12,
    months: byMonth.length,
    projected: true,
  );
}

/// What the estimate reads for [year], and where the income came from.
({TaxInput input, String incomeSource, bool projected, int months}) taxInputs(
  TaxRules rules,
  Json st,
  int year,
) {
  final t = taxStateOf(st);
  final f = taxFiguresOf(st, year);
  final e = taxIncomeFromEntries(rules, st, year);
  final typed = f.income > 0;
  return (
    input: TaxInput(
      year: year,
      income: typed ? f.income : e.annual,
      spouse: jsTruthy(t['spouse']),
      children: finiteOr0(t['children']),
      childrenPre: finiteOr0(t['childrenPre']),
      childrenTertiary: finiteOr0(t['childrenTertiary']),
      disabledChildren: finiteOr0(t['disabledChildren']),
      disabledSelf: jsTruthy(t['disabledSelf']),
      disabledSpouse: jsTruthy(t['disabledSpouse']),
      epfPaid: f.epf,
      pcb: f.pcb,
      zakat: rules.zakatMode == 'rebate' ? taxZakatPaid(rules, st, year) : 0,
      claims: [
        for (final c in taxYearClaims(rules, st, year))
          (
            relief: jsString(c['relief']),
            sub: jsString(c['sub']),
            amount: jsNumber(c['amount']),
          ),
      ],
    ),
    incomeSource: typed ? 'typed' : 'entries',
    projected: typed ? false : e.projected,
    months: e.months,
  );
}

TaxEstimate taxSummary(TaxRules rules, Json st, int year) =>
    rules.estimate(taxInputs(rules, st, year).input);

/// The words an AI match was asked about (taxAiWords).
String taxAiWords(Map e) {
  final s =
      '${jsString(jsTruthy(e['note']) ? e['note'] : '').trim()}|'
              '${jsString(jsTruthy(e['category']) ? e['category'] : '').trim()}'
          .toLowerCase();
  return s.length > 200 ? s.substring(0, 200) : s;
}

/// A kept AI match for this spend, if it still stands (taxAiRelief).
String? taxAiRelief(
  TaxRules rules,
  Json st,
  Map e,
  int year, {
  required bool aiOn,
}) {
  if (!aiOn) return null;
  final m = taxStateOf(st)['aiMatch'];
  final hit = m is Map ? m[e['id']] : null;
  if (hit is! Map || !jsTruthy(hit['r']) || hit['k'] != taxAiWords(e)) {
    return null;
  }
  return rules.reliefsFor(year).any((r) => r.id == hit['r'])
      ? hit['r'] as String
      : null;
}

/// "cloud" (Kira AI+) or "" (the phone's own AI).
String taxAiSource(Json st, Map? e) {
  final m = taxStateOf(st)['aiMatch'];
  final hit = e != null && m is Map ? m[e['id']] : null;
  return hit is Map && hit['s'] == 'cloud' ? 'cloud' : '';
}

/// The AI finder may run: Malaysian built-in rules only.
bool taxAiAllowed(
  TaxRules rules, {
  required bool deviceAi,
  required bool cloudAi,
}) => rules.isMy && (deviceAi || cloudAi);

typedef TaxPending = ({Json entry, String relief, bool ai});

/// Spending that looks deductible and nobody has decided about yet,
/// biggest first.
List<TaxPending> taxPendingExpenses(
  TaxRules rules,
  Json st,
  int year, {
  bool aiOn = false,
}) {
  if (rules.mode == 'vault_only') return const [];
  final t = taxStateOf(st);
  final claimed = {
    for (final c in _list(t['claims']))
      if (c is Map && jsTruthy(c['entryId'])) c['entryId'],
  };
  final skipped = {..._list(t['skipped'])};
  final out = <TaxPending>[];
  for (final e0 in _list(st['dailyExpenses'])) {
    if (e0 is! Map) continue;
    final e = e0.cast<String, dynamic>();
    final kind = jsTruthy(e['kind']) ? e['kind'] : 'expense';
    if (kind != 'expense' || !rules.dateInYear(e['date'], year)) continue;
    if (claimed.contains(e['id']) || skipped.contains(e['id'])) continue;
    final kw = rules.suggestRelief(
      jsTruthy(e['category']) ? e['category'] : '',
      jsTruthy(e['note']) ? e['note'] : '',
      year,
    );
    final relief = kw ?? taxAiRelief(rules, st, e, year, aiOn: aiOn);
    if (relief != null) out.add((entry: e, relief: relief, ai: kw == null));
  }
  return stableSorted(
    out,
    (a, b) => _cmp(jsNumber(b.entry['amount']) - jsNumber(a.entry['amount'])),
  );
}

int _cmp(double d) => d.isNaN ? 0 : (d < 0 ? -1 : (d > 0 ? 1 : 0));

bool taxHasFiles(Map c) =>
    jsTruthy(c['receiptId']) || _list(c['docIds']).isNotEmpty;

/// What a review of [year] walks through: undecided spending (oldest first),
/// then claims still without a receipt.
List<Json> taxReviewItems(
  TaxRules rules,
  Json st,
  int year, {
  bool aiOn = false,
}) {
  final entries = stableSorted(
    taxPendingExpenses(rules, st, year, aiOn: aiOn),
    (a, b) => jsString(a.entry['date']).compareTo(jsString(b.entry['date'])) < 0
        ? -1
        : 1,
  );
  return [
    for (final p in entries)
      {
        'kind': 'entry',
        'entryId': p.entry['id'],
        'relief': p.relief,
        'year': year,
      },
    for (final c in taxYearClaims(rules, st, year))
      if (!jsTruthy(c['receiptId']))
        {'kind': 'claim', 'claimId': c['id'], 'year': year},
  ];
}

/// Years whose claims can still change: this one, and last year until its
/// deadline.
List<int> taxOpenYears(TaxRules rules, DateTime now) {
  final y = now.year;
  return !now.isAfter(rules.filingFor(y - 1).deadline) ? [y - 1, y] : [y];
}

/// New spending since the last look that matches a relief and hasn't been
/// asked about (at most 10).
List<Json> taxDeltaItems(
  TaxRules rules,
  Json st,
  DateTime now, {
  bool aiOn = false,
}) {
  final t = taxStateOf(st);
  final since = finiteOr0(t['deltaSince']);
  final asked = {..._list(t['prompted'])};
  final out = <Json>[];
  for (final year in taxOpenYears(rules, now)) {
    for (final p in taxPendingExpenses(rules, st, year, aiOn: aiOn)) {
      if (asked.contains(p.entry['id']) ||
          !(jsNumber(p.entry['createdAt']) >= since)) {
        continue;
      }
      out.add({
        'kind': 'entry',
        'entryId': p.entry['id'],
        'relief': p.relief,
        'year': year,
      });
    }
  }
  return out.take(10).toList();
}

/// Which seasonal check is due: November for this year, then the final one
/// before e-Filing for last year. Each runs once.
({String kind, int year, String key})? taxSeasonDue(
  TaxRules rules,
  Json st,
  DateTime now,
) {
  final rv = taxStateOf(st)['reviews'];
  bool done(String k) => rv is Map && jsTruthy(rv[k]);
  final y = now.year;
  if (!now.isBefore(rules.filingFor(y).novCheck) && !done('$y-nov')) {
    return (kind: 'nov', year: y, key: '$y-nov');
  }
  final fin = rules.filingFor(y - 1);
  if (!now.isBefore(fin.finalCheck) &&
      !now.isAfter(fin.deadline) &&
      !done('${y - 1}-final')) {
    return (kind: 'final', year: y - 1, key: '${y - 1}-final');
  }
  return null;
}

/// "e-Filing", capitalised for the start of a title when asked.
String taxFilingName(TaxRules rules, {bool capital = false}) {
  final f = rules.terms['filing'] ?? '';
  return capital && f.isNotEmpty ? f[0].toUpperCase() + f.substring(1) : f;
}

typedef TaxReminder = ({DateTime at, String title, String body});

/// One-off notifications for the reminder builder (taxNativeReminders).
List<TaxReminder> taxNativeReminders(
  TaxRules rules,
  Json st,
  DateTime now, {
  required String vaultCurrency,
  bool aiOn = false,
}) {
  if (st['tax'] is! Map || !rules.readyFor(vaultCurrency)) return const [];
  final t = taxStateOf(st);
  final out = <TaxReminder>[];
  final rv = t['reviews'] is Map ? t['reviews'] as Map : const {};
  final nudges = t['nudges'] is Map ? t['nudges'] as Map : const {};
  String finalTitle(int year, TaxFiling f) =>
      tr('{ya}: {filing} opens {date}', {
        'ya': rules.yearLabel(year),
        'filing': taxFilingName(rules),
        'date': dayMonthYear(f.efilingOpens),
      });
  int byAt(TaxReminder a, TaxReminder b) => a.at.compareTo(b.at);
  if (!jsTruthy(t['enabled'])) {
    for (final year in [now.year - 1, now.year]) {
      if (taxPendingExpenses(rules, st, year, aiOn: aiOn).isEmpty) continue;
      final f = rules.filingFor(year);
      if (f.novCheck.isAfter(now) && !jsTruthy(nudges['$year-nov'])) {
        out.add((
          at: f.novCheck,
          title: tr('November tax check'),
          body: tr(
            'Some of your {year} spending may count as tax relief. See what you can claim before 31 Dec.',
            {'year': year},
          ),
        ));
      }
      if (f.finalCheck.isAfter(now) && !jsTruthy(nudges['$year-final'])) {
        out.add((
          at: f.finalCheck,
          title: finalTitle(year, f),
          body: tr(
            'Some of your {year} spending may count as tax relief. See what you can claim before {date}.',
            {'year': year, 'date': dayMonthYear(f.deadline)},
          ),
        ));
      }
    }
    return stableSorted(out, byAt).take(2).toList();
  }
  for (final year in [now.year - 1, now.year, now.year + 1]) {
    final f = rules.filingFor(year);
    if (f.novCheck.isAfter(now) && !jsTruthy(rv['$year-nov'])) {
      out.add((
        at: f.novCheck,
        title: tr('November tax check'),
        body: tr(
          'Anything you bought in {year} that counts as tax relief? Claim it and add receipts before 31 Dec.',
          {'year': year},
        ),
      ));
    }
    if (f.finalCheck.isAfter(now) && !jsTruthy(rv['$year-final'])) {
      out.add((
        at: f.finalCheck,
        title: finalTitle(year, f),
        body: tr(
          'Review your tax claims and add missing receipts — you have until {date}.',
          {'date': dayMonthYear(f.deadline)},
        ),
      ));
    }
  }
  return stableSorted(out, byAt).take(3).toList();
}

/// Limits are public whole amounts: "RM 10,000", "S$80,000", "HK$145,000".
String taxWhole(TaxRules rules, num n, {String vaultCurrency = 'MYR'}) {
  final v = jsRound(n.toDouble()).toInt();
  final digits = v.abs().toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final sign = v < 0 ? '-' : '';
  final cur = rules.currency.isNotEmpty ? rules.currency : vaultCurrency;
  return switch (cur) {
    'MYR' => 'RM $sign$digits',
    'SGD' => '${sign}S\$$digits',
    'HKD' => '${sign}HK\$$digits',
    'GBP' => '$sign£$digits',
    'USD' => '$sign\$$digits',
    'EUR' => '$sign€$digits',
    _ => '$sign$digits $cur',
  };
}

/// "Medical (incl. …)" → "Medical" (taxShort).
String taxShort(String label) =>
    label.replaceFirst(RegExp(r'\s*\([^)]*\)\s*$'), '');

/// The relief's label, with the sub-limit's when there is one.
String taxClaimLabel(TaxRules rules, Map c) {
  final r = rules.relief(jsString(c['relief']));
  if (r == null) return jsString(c['relief']);
  final sub = jsTruthy(c['sub'])
      ? r.subs.where((x) => x.id == c['sub']).firstOrNull
      : null;
  return r.label + (sub != null ? ' · ${sub.label}' : '');
}

/// How full a cap is, as a whole percent (taxPct).
int taxPct(double v, double cap) =>
    cap > 0 ? math.min(100, jsRound(v / cap * 100).toInt()) : 0;
