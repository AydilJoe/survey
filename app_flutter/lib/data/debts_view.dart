// What the Debts tab shows (#tab-debts in app/index.html): the list rows
// (renderDebts), the summary and the payoff card (the debt half of
// renderStats) and "What if I pay a lump sum?" (renderWindfallSimulator).
// Checked against the web app by test/debts_test.dart
// (tool/web_debts_golden.mjs).
//
// Where the web app has a bug the port does better, on purpose (listed in
// docs/flutter-progress.md, "Better than the web app"):
// - Snowball and Cash flow name the target's starting balance and index; the
//   web showed "(RM 0.00)" and "(index 0.0)", read after the plan had run.
// - A due day this month says "paid this month" once a payment is logged,
//   and "was due 1st" when it passed without one, not a bare "due 1st".
// - When there's no debt-free date, the reason is on screen (not a hover
//   title phones never show), and a debt still missing its monthly payment
//   is named as the cause instead of "payments too low".
// - A lump sum on a 0% plan says "No interest saved", not "Saves RM 0.00
//   interest".
import 'brands.dart';
import 'glance.dart' show shortMonthYear, toSen;
import 'js.dart';
import 'monthly.dart' show jsToFixed;
import 'payoff.dart';
import 'state.dart';
import '../money.dart';
import '../i18n.dart';

String _money(double x) => formatRm(toSen(x));

/// A web line with <strong> marks, as plain text (BoldLine bolds the name).
String _bold(String key, Map<String, Object?> vars) =>
    trParts(key, vars).map((p) => p.$1).join();

/// fmtPct: "18.00%".
String fmtPct(double n) => '${jsToFixed(n.isFinite ? n : 0, 2)}%';

/// "1st", "22nd", "13th".
String dayOrdinal(int n) {
  final v = n % 100;
  if (v >= 11 && v <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

/// formatMonths: "8 mo", "2 yr", "1 yr 10 mo", "—" for none.
String formatMonths(int months) {
  if (months <= 0) return '—';
  final years = months ~/ 12;
  final rem = months % 12;
  if (years == 0) return tr('{n} mo', {'n': months});
  if (rem == 0) return tr('{n} yr', {'n': years});
  return tr('{y} yr {m} mo', {'y': years, 'm': rem});
}

const kIslamicContracts = {
  'murabahah': 'Murabahah',
  'tawarruq': 'Tawarruq',
  'bba': 'BBA',
  'aitab': 'AITAB',
  'ijarah': 'Ijarah',
  'musharakah': 'Musharakah Mutanaqisah',
};

String contractLabel(Object? id) => kIslamicContracts[id] ?? 'Islamic';

/// The row's own rate word: "APR" or "Profit rate".
String rowRateShort(Json d) =>
    debtTerms[isIslamic(d) ? 'islamic' : 'conventional']!['rateShort']!;

double islamicMonthsLeft(Json d) {
  final per = numOf(d['principal']) / numOf(d['tenureMonths']);
  if (!per.isFinite || per <= 0) return 0;
  final n = (numOf(d['balance']) / per).ceilToDouble();
  return n > 0 ? n : 0;
}

/// The unearned profit a bank rebates on early settlement (an estimate).
double ibraRebate(Json d) {
  if (numOf(d['tenureMonths']) <= 0) return 0;
  return islamicMonthlyProfit(d) * islamicMonthsLeft(d);
}

/// An Islamic row without principal and tenure, or a plan without its
/// monthly amount and months: the row asks to be finished.
bool debtNeedsSetup(Json d) {
  if (isIslamic(d)) {
    return !(numOf(d['principal']) > 0) || !(numOf(d['tenureMonths']) > 0);
  }
  if (d['kind'] == 'installment') {
    final per = _installment(d);
    final stored = jsNumber(d['monthsLeft']);
    return per <= 0 || !stored.isFinite || stored < 0;
  }
  return false;
}

double _installment(Json d) {
  final i = numOf(d['installment']);
  return i != 0 ? i : numOf(d['minPayment']);
}

/// installmentProgress: (paid, term) when the plan's full term is known.
(int, int)? installmentProgress(Json d) {
  if (d['kind'] != 'installment') return null;
  final per = _installment(d);
  if (per <= 0) return null;
  final l = (numOf(d['balance']) / per).ceil();
  final left = l > 0 ? l : 0;
  final t = jsNumber(d['termMonths']);
  if (!t.isFinite) return null;
  final term = t.round();
  if (term < left || term < 1) return null;
  return (term - left, term);
}

/// What was paid towards [debtId] in [month] (paidThisMonth).
double paidThisMonth(Json st, String debtId, String month) {
  var sum = 0.0;
  final list = st['dailyExpenses'];
  if (list is! List) return 0;
  for (final e in list) {
    if (e is! Map || e['kind'] != 'debt' || e['debtId'] != debtId) continue;
    final date = e['date'];
    if (date is String && date.startsWith('$month-')) sum += numOf(e['amount']);
  }
  return sum;
}

class DueWords {
  const DueWords(this.text, this.cls);

  /// "due in 2 days", "due today", "was due 1st", "paid this month".
  final String text;

  /// today, soon, past, paid or ''.
  final String cls;
}

DueWords? dueWords(Json st, Json d, DateTime now) {
  final day = numOf(d['dueDay']).toInt();
  if (day <= 0) return null;
  if (paidThisMonth(st, '${d['id']}', monthIso(now)) > 0) {
    return DueWords(tr('paid this month'), 'paid');
  }
  final today = now.day;
  if (day == today) return DueWords(tr('due today'), 'today');
  if (day < today) {
    return DueWords(tr('was due {date}', {'date': dayOrdinal(day)}), 'past');
  }
  final n = day - today;
  if (n <= 3) {
    return DueWords(trn(n, 'due in {n} day', 'due in {n} days'), 'soon');
  }
  return DueWords(tr('due {date}', {'date': dayOrdinal(day)}), '');
}

/// One row of the debt list.
class DebtRowView {
  const DebtRowView({
    required this.id,
    required this.name,
    required this.balance,
    required this.long,
    this.dup,
    this.brand,
    this.balanceNote,
    this.badge,
    this.islamic = false,
    this.due,
    this.setup,
    this.meta,
    this.metaRight,
    this.progress,
    this.ibra,
  });
  final String id;
  final String name;

  /// "(2)" for the second of two debts with the same name.
  final int? dup;

  /// The tile before an instalment plan's name.
  final BrandLook? brand;
  final String balance;

  /// Seven figures or more: the balance gets its own line.
  final bool long;

  /// Islamic rows: what the bank statement shows instead, and why.
  final String? balanceNote;

  /// "Installment", or the Islamic contract ("Tawarruq").
  final String? badge;
  final bool islamic;
  final DueWords? due;

  /// "Finish setup: …" in place of the meta line.
  final String? setup;

  /// "APR 18.00% · due in 2 days", "3 of 6 paid", "36 of 60 months left".
  final String? meta;

  /// "Min RM 150.00", "RM 99.00/mo".
  final String? metaRight;

  /// (paid, term) for the bar.
  final (int, int)? progress;

  /// ("Settle today ≈ RM 12,000.00", "ibra' ≈ RM 2,400.00 saved").
  final (String, String)? ibra;

  String get payLabel => tr('Record a payment for {name}', {'name': name});
  String get moreLabel => tr('More actions for {name}', {'name': name});
}

List<Json> _debts(Json st) => [
  for (final d in (st['debts'] is List ? st['debts'] as List : const []))
    if (d is Map) d.cast<String, dynamic>(),
];

void _stable<T>(List<T> list, int Function(T, T) cmp) {
  final idx = [for (var i = 0; i < list.length; i++) (i, list[i])];
  idx.sort((a, b) {
    final c = cmp(a.$2, b.$2);
    return c != 0 ? c : a.$1 - b.$1;
  });
  for (var i = 0; i < idx.length; i++) {
    list[i] = idx[i].$2;
  }
}

/// renderDebts: costliest first.
List<DebtRowView> debtRows(Json st, DateTime now) {
  final debts = _debts(st);
  _stable(debts, (a, b) => costRate(b).compareTo(costRate(a)));
  final counts = <String, int>{};
  for (final d in debts) {
    final k = '${d['name'] ?? ''}'.toLowerCase().trim();
    if (k.isNotEmpty) counts[k] = (counts[k] ?? 0) + 1;
  }
  final seen = <String, int>{};
  final out = <DebtRowView>[];
  for (final d in debts) {
    final name = '${d['name'] ?? ''}';
    final key = name.toLowerCase().trim();
    int? dup;
    if (key.isNotEmpty && (counts[key] ?? 0) > 1) {
      dup = seen[key] = (seen[key] ?? 0) + 1;
    }
    final due = dueWords(st, d, now);
    final dueTail = due == null ? '' : ' · ${due.text}';
    final balance = numOf(d['balance']);
    final setup = debtNeedsSetup(d);
    final common = (
      id: '${d['id'] ?? ''}',
      name: name,
      balance: _money(balance),
      long: balance.abs() >= 1e6,
    );
    if (isIslamic(d)) {
      if (setup) {
        out.add(
          DebtRowView(
            id: common.id,
            name: name,
            dup: dup,
            balance: common.balance,
            long: common.long,
            due: due,
            setup: tr('Finish setup: principal, profit and tenure →'),
          ),
        );
        continue;
      }
      final ibra = ibraRebate(d);
      out.add(
        DebtRowView(
          id: common.id,
          name: name,
          dup: dup,
          balance: common.balance,
          long: common.long,
          balanceNote: tr(
            'Outstanding principal. Bank statement shows {a} (sale price incl. unearned profit).',
            {'a': _money(balance + ibra)},
          ),
          badge: contractLabel(d['contract']),
          islamic: true,
          due: due,
          meta:
              tr('{a} of {b} months left', {
                'a': jsNumStr(islamicMonthsLeft(d)),
                'b': jsNumStr(numOf(d['tenureMonths'])),
              }) +
              dueTail,
          metaRight: '${_money(islamicInstalment(d))}${tr('/mo')}',
          ibra: ibra > 0.005
              ? (
                  tr('Settle today ≈ {a}', {'a': common.balance}),
                  tr('ibra\' ≈ {a} saved', {'a': _money(ibra)}),
                )
              : null,
        ),
      );
      continue;
    }
    if (d['kind'] == 'installment') {
      final brand = brandResolve(d);
      if (setup) {
        out.add(
          DebtRowView(
            id: common.id,
            name: name,
            dup: dup,
            brand: brand,
            balance: common.balance,
            long: common.long,
            due: due,
            setup: tr('Finish setup: monthly amount and months →'),
          ),
        );
        continue;
      }
      final per = _installment(d);
      final prog = installmentProgress(d);
      final l = (balance / per).ceil();
      final left = l > 0 ? l : 0;
      out.add(
        DebtRowView(
          id: common.id,
          name: name,
          dup: dup,
          brand: brand,
          balance: common.balance,
          long: common.long,
          badge: tr('Installment'),
          due: due,
          meta:
              (prog != null
                  ? tr('{a} of {b} paid', {'a': prog.$1, 'b': prog.$2})
                  : trn(left, '{n} month left', '{n} months left')) +
              dueTail,
          metaRight: '${_money(per)}${tr('/mo')}',
          progress: prog,
        ),
      );
      continue;
    }
    out.add(
      DebtRowView(
        id: common.id,
        name: name,
        dup: dup,
        balance: common.balance,
        long: common.long,
        due: due,
        meta: '${rowRateShort(d)} ${fmtPct(numOf(d['apr']))}$dueTail',
        metaRight: tr('Min {a}', {'a': _money(numOf(d['minPayment']))}),
      ),
    );
  }
  return out;
}

/// The summary card on the Debts tab.
class DebtsSummary {
  const DebtsSummary({
    required this.count,
    required this.total,
    required this.apr,
    required this.bannerSub,
    required this.totalInterestLabel,
  });
  final int count;
  final String total;
  final String apr;

  /// "4 debts · weighted APR 7.50%", or null with no debts.
  final String? bannerSub;

  /// "Total interest", "Total profit charged" or both, by what is held.
  final String totalInterestLabel;
}

DebtsSummary debtsSummary(Json st) {
  final debts = _debts(st);
  final t = debtTotals(debts);
  final n = debts.length;
  return DebtsSummary(
    count: n,
    total: _money(t.total),
    apr: fmtPct(t.weighted),
    bannerSub: n == 0
        ? null
        : '${trn(n, '{n} debt', '{n} debts')} · '
              '${portfolioTerm(debts, 'weightedRate')} ${fmtPct(t.weighted)}',
    totalInterestLabel: portfolioTerm(debts, 'totalInterest'),
  );
}

/// The empty list's words.
({String title, String body, String action}) get kDebtsEmpty => (
  title: tr('No debts yet'),
  body: tr('Add one to see your debt-free date.'),
  action: tr('Add a debt'),
);

/// A line with one bold run: "Anything extra goes to **Visa** first …".
class BoldLine {
  const BoldLine(this.text, [this.bold]);
  final String text;
  final String? bold;
}

class PayoffOrderRow {
  const PayoffOrderRow(this.name, this.detail, this.eta);
  final String name;

  /// "APR 18.00%", "Profit rate 7.87% eff. · Full settlement".
  final String detail;

  /// "Cleared Oct 2027", "Settled Nov 2029" or "—".
  final String eta;
}

class PayoffView {
  const PayoffView({
    required this.strategy,
    required this.months,
    required this.interest,
    required this.order,
    this.monthsNote,
    this.stall,
    this.target,
    this.compare,
  });
  final String strategy;

  /// "1 yr 10 mo", "∞", "—".
  final String months;

  /// Why there is no date, shown under it.
  final String? monthsNote;
  final String interest;
  final String? stall;
  final BoldLine? target;
  final String? compare;
  final List<PayoffOrderRow> order;
}

List<(String, String)> get kPayoffStrategies => [
  ('avalanche', tr('Avalanche')),
  ('snowball', tr('Snowball')),
  ('cfi', tr('Cash flow')),
  ('hybrid', tr('Quick win')),
];

PayoffView payoffView(Json st, DateTime now, {String? strategy}) {
  final debts = _debts(st);
  final strat = normalizePayoffStrategy(strategy ?? st['payoffStrategy']);
  final extra = numOf(st['extraMonthly']);
  final sim = simulatePayoff(debts, extra, strat);
  final base = monthIso(now);
  String short(int monthsAhead) {
    final p = shiftMonth(base, monthsAhead - 1).split('-');
    return shortMonthYear(DateTime(int.parse(p[0]), int.parse(p[1])));
  }

  if (debts.isEmpty) {
    return PayoffView(
      strategy: strat,
      months: '—',
      interest: _money(0),
      order: const [],
    );
  }
  final active = [
    for (final d in debts)
      if (numOf(d['balance']) > 0) d,
  ];
  final unset = [
    for (final d in active)
      if (debtNeedsSetup(d)) '${d['name'] ?? ''}',
  ];
  String? monthsNote;
  if (sim.infeasible) {
    monthsNote = unset.isNotEmpty
        ? tr('Finish setting up {names} to see your debt-free date.', {
            'names': _and(unset),
          })
        : portfolioTerm(debts, 'unreachable');
  }

  // The stall warning: this month's charges outrun what goes in.
  final firstMonth = debts.fold<double>(
    0,
    (s, d) =>
        s +
        (isIslamic(d)
            ? islamicMonthlyProfit(d)
            : numOf(d['balance']) * (numOf(d['apr']) / 100 / 12)),
  );
  final pool = debtTotals(debts).minSum + extra;
  final stall = pool < firstMonth
      ? '⚠︎ ${tr("Your minimums + extra ({a}/mo) don't cover the current monthly {what} ({b}/mo). Debt will grow — add more to the extra payment.", {'a': _money(pool), 'what': portfolioTerm(debts, 'stallNoun'), 'b': _money(firstMonth)})}'
      : null;

  final target = sim.target;
  BoldLine? targetLine;
  final showTarget =
      active.length >= 2 ||
      target?.extraEffect == 'full_settlement_only' ||
      (target == null && active.isNotEmpty);
  if (showTarget) {
    String rate(PayoffTarget t) =>
        '${fmtPct(t.rate)}${t.islamic ? ' ${tr('eff.')}' : ''}';
    final targetDebt = target == null
        ? null
        : active.where((d) => '${d['id']}' == target.id).firstOrNull;
    if (target == null) {
      targetLine = BoldLine(
        tr(
          'None of these debts save interest from paying early — stick to minimums, or switch to Snowball or Cash flow to free a monthly bill sooner.',
        ),
      );
    } else if (targetDebt != null && debtNeedsSetup(targetDebt)) {
      targetLine = BoldLine(
        tr('Finish setting up {name} first: it has no monthly payment yet.', {
          'name': target.name,
        }),
        target.name,
      );
    } else if (target.extraEffect == 'full_settlement_only') {
      targetLine = BoldLine(
        _bold(
          "Park extra cash in a settlement fund for <strong>{name}</strong> — partial extra payments don't cut its interest, so settle it in full once saved.",
          {'name': target.name},
        ),
        target.name,
      );
    } else if (strat == 'snowball') {
      targetLine = BoldLine(
        _bold(
          'Anything extra goes to <strong>{name}</strong> first ({bal}) — the smallest balance, for the fastest win.',
          {'name': target.name, 'bal': _money(target.balance)},
        ),
        target.name,
      );
    } else if (strat == 'cfi') {
      final score = target.cfiScore;
      targetLine = BoldLine(
        _bold(
          'Anything extra goes to <strong>{name}</strong> first (index {score}) — frees {min}/mo the fastest.',
          {
            'name': target.name,
            'score': score.isFinite ? jsToFixed(score, 1) : '—',
            'min': _money(target.minPayment),
          },
        ),
        target.name,
      );
    } else if (strat == 'hybrid') {
      targetLine = BoldLine(
        _bold(
          'Quick-win first: extra goes to <strong>{name}</strong> ({rate}), then highest rate next.',
          {'name': target.name, 'rate': rate(target)},
        ),
        target.name,
      );
    } else {
      targetLine = BoldLine(
        _bold(
          'Anything extra goes to <strong>{name}</strong> first ({rate}) — the highest rate. Everything else gets its minimum.',
          {'name': target.name, 'rate': rate(target)},
        ),
        target.name,
      );
    }
  }

  final parts = <String>[];
  if (active.length >= 2 && !sim.infeasible && strat != 'avalanche') {
    final av = simulatePayoff(debts, extra, 'avalanche');
    if (!av.infeasible) {
      final diffInt = sim.totalInterest - av.totalInterest;
      final diffMo = sim.months - av.months;
      final firstAt = sim.firstCleared?.paidAtMonth;
      final first = firstAt != null && firstAt > 0
          ? tr('First cleared in {m}', {'m': formatMonths(firstAt)})
          : '';
      String vs;
      if (diffInt.abs() < 1 && diffMo == 0) {
        vs = tr('Same cost and timeline as Avalanche.');
      } else {
        final pieces = <String>[
          if (diffInt >= 1) tr('+{a} more interest', {'a': _money(diffInt)}),
          if (diffInt <= -1)
            tr('{a} less interest', {'a': _money(diffInt.abs())}),
          if (diffMo > 0) tr('+{n} mo', {'n': diffMo}),
          if (diffMo < 0) tr('{n} mo faster', {'n': -diffMo}),
        ];
        vs = 'vs Avalanche: ${pieces.join(', ')}';
      }
      parts.add([first, vs].where((x) => x.isNotEmpty).join(' · '));
    }
  }
  final sinking = sim.sinkingTargets;
  if (sinking.isNotEmpty) {
    final sf = sinking.first;
    parts.add(
      tr('Settlement fund: save {a} to clear {name} in full ({m}).', {
        'a': _money(sf.sinkingTargetAmount),
        'name': sf.name,
        'm': short(sf.paidAtMonth!),
      }),
    );
  }

  return PayoffView(
    strategy: strat,
    months: sim.infeasible ? '∞' : formatMonths(sim.months),
    monthsNote: monthsNote,
    interest: sim.infeasible ? '—' : _money(sim.totalInterest),
    stall: stall,
    target: targetLine,
    compare: parts.isEmpty ? null : parts.join(' '),
    order: [
      for (final d in sim.order)
        PayoffOrderRow(
          d.name,
          '${debtTerms[d.islamic ? 'islamic' : 'conventional']!['rateShort']} '
          '${fmtPct(d.rate)}${d.islamic ? ' ${tr('eff.')}' : ''}'
          '${switch (d.extraEffect) {
            'full_settlement_only' => ' · ${tr('Full settlement')}',
            'no_savings' => ' · ${tr('No early savings')}',
            _ => '',
          }}',
          d.paidAtMonth == null || d.paidAtMonth == 0
              ? '—'
              : d.settledBySinkingFund
              ? tr('Settled {m}', {'m': short(d.paidAtMonth!)})
              : tr('Cleared {m}', {'m': short(d.paidAtMonth!)}),
        ),
    ],
  );
}

String _and(List<String> names) => names.length < 2
    ? names.join()
    : tr('{a} and {b}', {
        'a': names.sublist(0, names.length - 1).join(', '),
        'b': names.last,
      });

/// One row of "What if I pay a lump sum?".
class WindfallRow {
  const WindfallRow(
    this.name,
    this.detail, {
    this.best = false,
    this.muted = false,
  });
  final String name;
  final String detail;

  /// "Best move".
  final bool best;

  /// Can't take it now (needs full settlement, penalty too high, …).
  final bool muted;
}

class WindfallView {
  const WindfallView({this.hint, this.rows = const []});

  /// "Check your monthly minimums first." when no plan can be worked out.
  final String? hint;
  final List<WindfallRow> rows;
}

/// null while there's no lump sum or nothing owed: the card stays empty.
WindfallView? windfallView(Json st, double lump) {
  final debts = _debts(st);
  if (lump <= 0 || !debts.any((d) => numOf(d['balance']) > 0)) return null;
  final strat = normalizePayoffStrategy(st['payoffStrategy']);
  final res = simulateWindfall(debts, numOf(st['extraMonthly']), lump, strat);
  if (res.options.isEmpty) {
    return WindfallView(hint: tr('Check your monthly minimums first.'));
  }
  return WindfallView(
    rows: [
      for (final o in res.options)
        WindfallRow(
          o.name,
          _windfallLine(o),
          best: o.id == res.best?.id,
          muted: !o.eligible || o.penaltyExceedsSavings,
        ),
    ],
  );
}

String _windfallLine(WindfallOption o) {
  if (o.reason == 'needs_full_settlement') {
    return tr(
      'Needs full settlement ({a} — short by {b}). Park it in savings until ready.',
      {'a': _money(o.settlementCost), 'b': _money(o.shortfall)},
    );
  }
  if (o.penaltyExceedsSavings) {
    return tr(
      'Penalty ({p}) outweighs interest saved ({s}) — wait until lock-in ends.',
      {'p': _money(o.penalty), 's': _money(o.interestSaved)},
    );
  }
  if (o.reason == 'no_savings') {
    return o.clearedNow && o.freedMonthly > 0
        ? tr('No interest saved · clears it and frees {a}/mo.', {
            'a': _money(o.freedMonthly),
          })
        : tr('No interest to save — better used elsewhere.');
  }
  final bits = <String>[
    if (o.netSaved > 0) tr('Saves {a}', {'a': _money(o.netSaved)}),
    if (o.monthsSaved > 0) tr('{n} mo sooner', {'n': o.monthsSaved}),
    if (o.clearedNow && o.freedMonthly > 0)
      tr('frees {m}/mo', {'m': _money(o.freedMonthly)}),
    if (o.penalty > 0) tr('after {p} penalty', {'p': _money(o.penalty)}),
  ];
  return bits.isEmpty ? tr('No measurable change.') : bits.join(' · ');
}
