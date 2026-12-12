// Zakat on wealth: the Savings tab's Zakat card (app/script.js: zakatNisab,
// zakatBasis, zakatHaul, zakatSummary, renderZakat, the settings dialog and
// "Mark zakat paid"). Checked against the web's own results in
// test/zakat_test.dart. An estimate, not a fatwa.
//
// Where the web went wrong, the app says it plainly (docs/flutter-progress.md,
// "Better than the web app"): once paid, the card says so and offers no
// second payment for the same haul (the web kept "Mark zakat paid" and the
// same figure, so a second tap paid twice); with nothing due there's no pay
// button (the web said "you're below nisab" even with no nisab set); a
// payment has Undo; the settings sheet names a bad figure or a haul in the
// future instead of saving 0 or the date; dates read "1 May 2025".
import 'dart:math' as math;

import '../money.dart';
import 'glance.dart' show toSen;
import 'goals.dart' show savingsTotals;
import 'investments.dart' show investmentsTotals;
import 'js.dart';
import 'money_out.dart' show jsonNum, kMaxAmount;
import 'monthly.dart' show jsToFixed;
import 'state.dart';
import '../i18n.dart';

const kNisabGoldG = 85;
const kNisabSilverG = 595;
const kZakatRate = 2.5;

/// A lunar year.
const kHaulDays = 354;

({String title, String body, String action}) get kZakatOptin => (
  title: tr('Zakat on wealth'),
  body: tr('Nisab, haul and the 2.5%, worked out on this phone.'),
  action: tr('Set it up'),
);

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// "21 May 2027".
String zakatDay(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

String zakatIsoDay(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : zakatDay(d);
}

double _nonNeg(Object? v) {
  final n = v is num ? v.toDouble() : jsNumber(v);
  return n.isFinite && n >= 0 ? n : 0;
}

/// The stored settings, read as the web reads them.
Json shariahOf(Json st) {
  final s = st['shariah'] is Map
      ? (st['shariah'] as Map).cast<String, Object?>()
      : const <String, Object?>{};
  return {
    'enabled': jsTruthy(s['enabled']),
    'zakatEnabled': jsTruthy(s['zakatEnabled']),
    'nisabBasis': const ['gold', 'silver', 'custom'].contains(s['nisabBasis'])
        ? s['nisabBasis']
        : 'gold',
    'goldPrice': jsonNum(_nonNeg(s['goldPrice'])),
    'silverPrice': jsonNum(_nonNeg(s['silverPrice'])),
    'customNisab': jsonNum(_nonNeg(s['customNisab'])),
    'otherAssets': jsonNum(_nonNeg(s['otherAssets'])),
    'deductibles': jsonNum(_nonNeg(s['deductibles'])),
    'includeSavings': s['includeSavings'] != false,
    'haulStart': isIsoDay(s['haulStart']) ? s['haulStart'] : '',
    'history': [
      for (final h in (s['history'] is List ? s['history'] as List : const []))
        if (h is Map && isIsoDay(h['date']) && jsNumber(h['amount']).isFinite)
          {
            'id': h['id'] is String ? h['id'] : '',
            'date': h['date'],
            'amount': jsonNum(jsNumber(h['amount'])),
          },
    ],
  };
}

double _d(Object? v) => (v as num).toDouble();

bool zakatOn(Json st) => shariahOf(st)['zakatEnabled'] == true;

double zakatNisab(Json s) => switch (s['nisabBasis']) {
  'custom' => _d(s['customNisab']),
  'silver' => _d(s['silverPrice']) * kNisabSilverG,
  _ => _d(s['goldPrice']) * kNisabGoldG,
};

typedef ZakatHaul = ({
  DateTime start,
  DateTime due,
  int daysLeft,
  bool complete,
});

/// The lunar year from the day the haul started. The app can't know the
/// wealth stayed above nisab all year; it only counts the days.
ZakatHaul? zakatHaul(Json s, DateTime now) {
  final iso = s['haulStart'] as String;
  if (iso.isEmpty) return null;
  final start = DateTime.tryParse(iso);
  if (start == null) return null;
  final due = DateTime(start.year, start.month, start.day + kHaulDays);
  final daysLeft = DateTime.utc(
    due.year,
    due.month,
    due.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return (start: start, due: due, daysLeft: daysLeft, complete: daysLeft <= 0);
}

class ZakatSummary {
  const ZakatSummary({
    required this.nisab,
    required this.savings,
    required this.investments,
    required this.other,
    required this.deductibles,
    required this.includeSavings,
    required this.haul,
  });

  final double nisab;
  final double savings;
  final double investments;
  final double other;
  final double deductibles;
  final bool includeSavings;
  final ZakatHaul? haul;

  double get gross => savings + investments + other;
  double get net => math.max(0, gross - deductibles);
  bool get liable => nisab > 0 && net >= nisab;

  /// 2.5% of the whole base once nisab is met, not of the excess.
  double get due =>
      liable ? double.parse(jsToFixed(net * (kZakatRate / 100), 2)) : 0;
  double get pctOfNisab => nisab > 0 ? math.min(100, net / nisab * 100) : 0;

  Json toJson() => {
    'nisab': jsonNum(nisab),
    'savings': jsonNum(savings),
    'investments': jsonNum(investments),
    'other': jsonNum(other),
    'deductibles': jsonNum(deductibles),
    'gross': jsonNum(gross),
    'net': jsonNum(net),
    'liable': liable,
    'due': jsonNum(due),
    'pctOfNisab': jsonNum(pctOfNisab),
  };
}

ZakatSummary zakatSummary(Json st, DateTime now) {
  final s = shariahOf(st);
  final include = s['includeSavings'] == true;
  return ZakatSummary(
    nisab: zakatNisab(s),
    savings: include ? savingsTotals(st).current : 0,
    // Each holding's own flag (EPF sits out unless you say otherwise).
    investments: investmentsTotals(st, now).zakatable,
    other: _d(s['otherAssets']),
    deductibles: _d(s['deductibles']),
    includeSavings: include,
    haul: zakatHaul(s, now),
  );
}

String _rm(double x) => formatRm(toSen(x));

class ZakatCardView {
  const ZakatCardView({
    required this.pill,
    required this.pillTone,
    required this.due,
    required this.note,
    required this.fill,
    required this.nisabLine,
    required this.breakdown,
    required this.total,
    required this.haulLine,
    required this.history,
    required this.canPay,
  });

  /// "Set nisab", "Above nisab" or "Below nisab".
  final String pill;

  /// "warn", "due" or "below".
  final String pillTone;
  final String due;
  final String note;

  /// The bar: how far to nisab, 0–1.
  final double fill;
  final String nisabLine;

  /// What makes up the base: label, amount ("− RM …" for debts).
  final List<(String, String)> breakdown;

  /// "Zakatable wealth" and its figure.
  final String total;
  final String haulLine;

  /// The last five payments, newest first.
  final List<(String, String)> history;

  /// "Mark zakat paid" shows: something is due and it isn't paid yet.
  final bool canPay;
}

/// The latest payment, when it started the haul that's running now.
({String date, double amount})? _paidThisHaul(Json s, ZakatHaul? haul) {
  if (haul == null || haul.complete) return null;
  final start = s['haulStart'] as String;
  for (final h in (s['history'] as List).cast<Json>().reversed) {
    if (h['date'] == start) {
      return (date: start, amount: _d(h['amount']));
    }
  }
  return null;
}

/// The card, or null while zakat is off (the opt-in row shows instead).
ZakatCardView? zakatCard(Json st, DateTime now) {
  final s = shariahOf(st);
  if (s['zakatEnabled'] != true) return null;
  final z = zakatSummary(st, now);
  final basis = s['nisabBasis'];
  final paid = _paidThisHaul(s, z.haul);
  final history = stableSorted(
    (s['history'] as List).cast<Json>().toList(),
    (a, b) => (b['date'] as String).compareTo(a['date'] as String),
  ).take(5);
  return ZakatCardView(
    pill: z.nisab <= 0
        ? tr('Set nisab')
        : z.liable
        ? tr('Above nisab')
        : tr('Below nisab'),
    pillTone: z.nisab <= 0
        ? 'warn'
        : z.liable
        ? 'due'
        : 'below',
    due: _rm(z.due),
    note: z.nisab <= 0
        ? tr('Nisab not set yet.')
        : !z.liable
        ? tr('{a} below nisab — nothing owed.', {'a': _rm(z.nisab - z.net)})
        : paid != null
        ? trn(
            z.haul!.daysLeft,
            'Paid {a} on {date}. The next is due when this haul completes in {n} day.',
            'Paid {a} on {date}. The next is due when this haul completes in {n} days.',
            {'a': _rm(paid.amount), 'date': zakatIsoDay(paid.date)},
          )
        : z.haul != null && !z.haul!.complete
        ? trn(
            z.haul!.daysLeft,
            'Payable when your haul completes in {n} day.',
            'Payable when your haul completes in {n} days.',
          )
        : tr('2.5% of your zakatable wealth.'),
    fill: z.pctOfNisab / 100,
    nisabLine: z.nisab <= 0
        ? switch (basis) {
            'custom' => tr(
              'Tap Edit and enter your state authority\'s nisab amount.',
            ),
            'silver' => tr(
              'Tap Edit and enter today\'s silver price to work out your nisab.',
            ),
            _ => tr(
              'Tap Edit and enter today\'s gold price to work out your nisab.',
            ),
          }
        : tr('Nisab {a} ({basis}) · your zakatable wealth {b}.', {
            'a': _rm(z.nisab),
            'basis': switch (basis) {
              'custom' => tr('custom nisab'),
              'silver' => tr('{g} g silver', {'g': kNisabSilverG}),
              _ => tr('{g} g gold', {'g': kNisabGoldG}),
            },
            'b': _rm(z.net),
          }),
    breakdown: [
      if (z.includeSavings) (tr('Savings goals'), _rm(z.savings)),
      if (z.investments > 0) (tr('Investments'), _rm(z.investments)),
      (tr('Other zakatable wealth'), _rm(z.other)),
      if (z.deductibles > 0) (tr('Immediate debts'), '− ${_rm(z.deductibles)}'),
    ],
    total: _rm(z.net),
    haulLine: z.haul == null
        ? tr('Tap Edit and set when your haul started to track the lunar year.')
        : z.haul!.complete
        ? tr('Haul complete since {date}.', {'date': zakatDay(z.haul!.due)})
        : trn(
            z.haul!.daysLeft,
            'Haul completes {date} — {n} day to go (354-day lunar year).',
            'Haul completes {date} — {n} days to go (354-day lunar year).',
            {'date': zakatDay(z.haul!.due)},
          ),
    history: [
      for (final h in history)
        (
          tr('Paid {date}', {'date': zakatIsoDay(h['date'] as String)}),
          _rm(_d(h['amount'])),
        ),
    ],
    canPay: z.due > 0 && paid == null,
  );
}

// ------------------------------------------------------------ changes

/// Set it up / Stop tracking. Stopping keeps every figure for next time.
void setZakatEnabled(Json st, bool on) {
  st['shariah'] = shariahOf(st)..['zakatEnabled'] = on;
}

/// Set it up goes straight to the settings while there's no nisab.
bool zakatNeedsSettings(Json st) => zakatNisab(shariahOf(st)) <= 0;

class ZakatPaid {
  ZakatPaid(this.toast, this._before, this._entryId);
  final String toast;
  final Object? _before;
  final String _entryId;

  /// Takes the payment back: the history, the haul and the entry.
  void undo(Json st) {
    st['shariah'] = _before;
    final list = st['dailyExpenses'];
    if (list is List) list.removeWhere((e) => e is Map && e['id'] == _entryId);
  }
}

/// Mark zakat paid: the payment goes in the history, the next haul starts
/// today, and it's booked as a Zakat spend so the month's figures show it.
/// Null when there's nothing to pay (the button doesn't show then).
ZakatPaid? markZakatPaid(
  Json st,
  DateTime now,
  String Function() uid, {
  int? createdAt,
}) {
  final card = zakatCard(st, now);
  if (card == null || !card.canPay) return null;
  final due = zakatSummary(st, now).due;
  final s = shariahOf(st);
  final before = jsonCopy(st['shariah']);
  final date = dayIso(now);
  s['history'] = [
    ...(s['history'] as List),
    {'id': uid(), 'date': date, 'amount': jsonNum(due)},
  ];
  s['haulStart'] = date;
  st['shariah'] = s;
  final id = uid();
  ((st['dailyExpenses'] ??= <Object?>[]) as List).add(<String, Object?>{
    'id': id,
    'createdAt': createdAt ?? now.millisecondsSinceEpoch,
    'kind': 'expense',
    'date': date,
    'amount': jsonNum(due),
    'category': 'Zakat',
    'note': 'Zakat on wealth (2.5%)',
  });
  return ZakatPaid(tr('Zakat recorded: {a}', {'a': _rm(due)}), before, id);
}

// ------------------------------------------------------------ the sheet

/// The settings sheet as typed. Empty figures are 0; the fields for the
/// other two nisab bases keep what they had.
class ZakatDraft {
  ZakatDraft({
    this.basis = 'gold',
    this.goldPrice = '',
    this.silverPrice = '',
    this.customNisab = '',
    this.haulStart = '',
    this.otherAssets = '',
    this.deductibles = '',
    this.includeSavings = true,
  });

  factory ZakatDraft.of(Json st) {
    final s = shariahOf(st);
    String box(String k) {
      final v = _d(s[k]);
      return v > 0 ? jsNumStr(v) : '';
    }

    return ZakatDraft(
      basis: s['nisabBasis'] as String,
      goldPrice: box('goldPrice'),
      silverPrice: box('silverPrice'),
      customNisab: box('customNisab'),
      haulStart: s['haulStart'] as String,
      otherAssets: box('otherAssets'),
      deductibles: box('deductibles'),
      includeSavings: s['includeSavings'] == true,
    );
  }

  String basis;
  String goldPrice;
  String silverPrice;
  String customNisab;
  String haulStart;
  String otherAssets;
  String deductibles;
  bool includeSavings;
}

double? _num(String s) {
  final t = s.trim();
  if (t.isEmpty) return 0;
  final v = jsNumber(t);
  return v.isFinite ? v : null;
}

Map<String, String> zakatDraftErrors(ZakatDraft f, DateTime now) {
  final e = <String, String>{};
  void money(String key, String typed, String ask) {
    final v = _num(typed);
    if (v == null || v < 0) {
      e[key] = ask;
    } else if (v > kMaxAmount) {
      e[key] = tr('That’s too large. Up to 100,000,000.');
    }
  }

  // Only the nisab field on show is checked; the other two keep what
  // they had when what's typed there doesn't read.
  final price = tr('Enter a price, or leave it empty for now.');
  switch (f.basis) {
    case 'silver':
      money('silverPrice', f.silverPrice, price);
    case 'custom':
      money(
        'customNisab',
        f.customNisab,
        tr('Enter an amount, or leave it empty.'),
      );
    default:
      money('goldPrice', f.goldPrice, price);
  }
  money(
    'otherAssets',
    f.otherAssets,
    tr('Enter an amount, or leave it empty.'),
  );
  money(
    'deductibles',
    f.deductibles,
    tr('Enter an amount, or leave it empty.'),
  );
  if (f.haulStart.isNotEmpty) {
    if (!isIsoDay(f.haulStart)) {
      e['haulStart'] = tr('Pick a day.');
    } else if (f.haulStart.compareTo(dayIso(now)) > 0) {
      e['haulStart'] = tr('Pick a day up to today.');
    }
  }
  return e;
}

/// Done: saves the settings, or says what's wrong.
Map<String, String> saveZakatSettings(Json st, ZakatDraft f, DateTime now) {
  final errors = zakatDraftErrors(f, now);
  if (errors.isNotEmpty) return errors;
  final s = shariahOf(st);
  num keep(String key, String typed) {
    final v = _num(typed);
    return v == null || v < 0 || v > kMaxAmount ? s[key] as num : jsonNum(v);
  }

  s
    ..['nisabBasis'] = const ['gold', 'silver', 'custom'].contains(f.basis)
        ? f.basis
        : 'gold'
    ..['goldPrice'] = keep('goldPrice', f.goldPrice)
    ..['silverPrice'] = keep('silverPrice', f.silverPrice)
    ..['customNisab'] = keep('customNisab', f.customNisab)
    ..['haulStart'] = f.haulStart
    ..['otherAssets'] = jsonNum(_num(f.otherAssets)!)
    ..['deductibles'] = jsonNum(_num(f.deductibles)!)
    ..['includeSavings'] = f.includeSavings;
  st['shariah'] = s;
  return const {};
}
