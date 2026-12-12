// Adding, editing and deleting a debt: the Add debt form (#form-debt) and the
// debt half of the edit dialog (openEditDialog / its submit) in
// app/script.js, plus the "paid off" sheet (showDebtPaidOff). Checked against
// the web's own results in test/debts_test.dart.
//
// One sheet adds and edits here, so both take the same fields, labels and
// checks (the web's edit dialog had other labels, no cap on a balance and
// refused a 1.25% penalty). Where the web's submit silently did nothing (a
// blank name, no months, no financed amount), the field says what is
// missing; an RM 0.00 card isn't added.
import '../money.dart';
import 'brands.dart';
import 'debts_view.dart' show islamicMonthsLeft, contractLabel;
import 'glance.dart' show toSen;
import 'js.dart';
import 'monthly.dart' show jsToFixed;
import 'money_out.dart' show jsonNum, kMaxAmount;
import 'payoff.dart';
import 'state.dart';
import '../i18n.dart';

enum DebtKind {
  standard('Card / loan'),
  installment('Pay later'),
  islamic('Islamic');

  const DebtKind(this._label);
  final String _label;
  String get label => tr(_label);

  static DebtKind of(Json d) => switch (d['kind']) {
    'installment' => DebtKind.installment,
    'islamic' => DebtKind.islamic,
    _ => DebtKind.standard,
  };
}

/// The APR picker ("Not sure of your rate?"): it fills the rate box, and a
/// fixed loan also sets the extra payment rule.
class AprPreset {
  const AprPreset(this.value, this.label, [this.effect]);
  final String value;
  final String label;
  final String? effect;
}

String get kAprPrompt => tr('Pick a typical Malaysian rate…');
List<(String, List<AprPreset>)> get kAprPresets => <(String, List<AprPreset>)>[
  (
    tr('Credit card — BNM tiers it by your payment record'),
    [
      AprPreset('15', tr('15% — paid on time all 12 of the last 12 months')),
      AprPreset('17', tr('17% — paid on time 10 of the last 12')),
      AprPreset('18', tr('18% — anything else (the cap)')),
    ],
  ),
  (
    tr('Loans'),
    [
      AprPreset('4.3', tr('4.3% — housing loan (SBR 2.75% plus spread)')),
      AprPreset(
        '3.5',
        tr('3.5% — car loan / Hire Purchase (flat rate, full settlement only)'),
        'full_settlement_only',
      ),
      AprPreset(
        '10',
        tr('10% — personal loan (fixed rate, 8–15%)'),
        'full_settlement_only',
      ),
      AprPreset('1', tr('1% — PTPTN (ujrah on the outstanding balance)')),
    ],
  ),
];

/// ISLAMIC_CONTRACTS: id, the picker's name, what it is.
List<(String, String, String)> get kContracts => <(String, String, String)>[
  ('murabahah', 'Murabahah', tr('Cost-plus sale (personal financing)')),
  (
    'tawarruq',
    'Tawarruq',
    tr('Commodity murabahah (most MY personal financing)'),
  ),
  ('bba', 'BBA', tr('Bai\' Bithaman Ajil (deferred-payment sale)')),
  ('aitab', 'AITAB', tr('Al-Ijarah Thumma Al-Bai\' (car financing)')),
  ('ijarah', 'Ijarah', tr('Lease financing')),
  (
    'musharakah',
    'Musharakah Mutanaqisah',
    tr('Diminishing partnership (home financing)'),
  ),
];

String contractNote(String id) =>
    kContracts.firstWhere((c) => c.$1 == id, orElse: () => kContracts.first).$3;

/// The extra payment rule (DEBT_EXTRA_EFFECTS with the picker's words).
List<(String, String)> get kExtraEffects => <(String, String)>[
  ('', tr('Auto (based on loan type)')),
  ('reduces_interest', tr('Cuts interest / profit right away')),
  ('full_settlement_only', tr('Full early settlement only (car / fixed loan)')),
  ('no_savings', tr('No interest saved by paying early')),
];

/// Picking a typical rate fills the rate box; a fixed loan's rule comes
/// with it, and a rule picked by hand stays unless the preset has one.
void applyAprPreset(DebtDraft f, AprPreset p) {
  f.apr = p.value;
  if (f.extraEffect.isEmpty || p.effect != null) f.extraEffect = p.effect ?? '';
}

/// What the sheet holds, as typed (the web reads its fields the same way:
/// "" is 0 or "not given", depending on the field).
class DebtDraft {
  DebtDraft({
    this.kind = DebtKind.standard,
    this.name = '',
    this.brand = '',
    this.balance = '',
    this.apr = '',
    this.minPayment = '',
    this.installment = '',
    this.monthsLeft = '',
    this.termMonths = '',
    this.contract = 'murabahah',
    this.principal = '',
    this.totalProfit = '',
    this.tenureMonths = '',
    this.monthsPaid = '',
    this.dueDay = '',
    this.extraEffect = '',
    this.lockInPenaltyPct = '',
  });

  /// What the edit dialog fills in for this debt.
  factory DebtDraft.of(Json d) {
    String n(Object? v) => v == null ? '' : jsString(v);
    final common = (
      dueDay: n(d['dueDay']),
      extra: kExtraEffects.any((e) => e.$1 == d['extraEffect'] && e.$1 != '')
          ? d['extraEffect'] as String
          : '',
      pen: n(d['lockInPenaltyPct']),
    );
    switch (DebtKind.of(d)) {
      case DebtKind.islamic:
        final tenure = numOf(d['tenureMonths']);
        final paid = tenure - islamicMonthsLeft(d);
        return DebtDraft(
          kind: DebtKind.islamic,
          name: n(d['name']),
          contract: kContracts.any((c) => c.$1 == d['contract'])
              ? d['contract'] as String
              : 'murabahah',
          principal: jsNumStr(numOf(d['principal'])),
          totalProfit: jsNumStr(numOf(d['totalProfit'])),
          tenureMonths: jsNumStr(tenure),
          monthsPaid: jsNumStr(paid > 0 ? paid : 0),
          dueDay: common.dueDay,
          extraEffect: common.extra,
          lockInPenaltyPct: common.pen,
        );
      case DebtKind.installment:
        final i = numOf(d['installment']) > 0
            ? numOf(d['installment'])
            : numOf(d['minPayment']);
        final left = i > 0 ? (numOf(d['balance']) / i).ceil() : 0;
        return DebtDraft(
          kind: DebtKind.installment,
          name: n(d['name']),
          brand: n(d['brand']),
          installment: jsNumStr(i),
          monthsLeft: '${left > 0 ? left : 0}',
          termMonths: n(d['termMonths']),
          dueDay: common.dueDay,
          extraEffect: common.extra,
          lockInPenaltyPct: common.pen,
        );
      case DebtKind.standard:
        return DebtDraft(
          name: n(d['name']),
          balance: n(d['balance']),
          apr: n(d['apr']),
          minPayment: n(d['minPayment']),
          dueDay: common.dueDay,
          extraEffect: common.extra,
          lockInPenaltyPct: common.pen,
        );
    }
  }

  DebtKind kind;
  String name;

  /// A brand picked from the suggestions ('' = guess from the name).
  String brand;
  String balance;
  String apr;
  String minPayment;
  String installment;
  String monthsLeft;
  String termMonths;
  String contract;
  String principal;
  String totalProfit;
  String tenureMonths;
  String monthsPaid;
  String dueDay;
  String extraEffect;
  String lockInPenaltyPct;
}

String get _tooLarge => tr('That’s too large. Up to 100,000,000.');

/// Field → what's wrong with it; empty when the draft can be saved.
/// [editing]: an edit may set a balance or months left of 0 (paid off).
Map<String, String> debtDraftErrors(DebtDraft f, {bool editing = false}) {
  final e = <String, String>{};
  double num(String s) => jsNumber(s);
  void money(String key, String text, String missing, {bool needed = true}) {
    final v = num(text);
    if (!v.isFinite || v < 0 || (needed && v == 0 && !editing)) {
      e[key] = missing;
    } else if (v > kMaxAmount) {
      e[key] = _tooLarge;
    }
  }

  void months(String key, String text, String missing, int max, {int min = 1}) {
    final v = num(text);
    if (!v.isFinite || v.round() < min) {
      e[key] = missing;
    } else if (v.round() > max) {
      e[key] = tr('Up to {n} months.', {'n': max});
    }
  }

  if (f.name.trim().isEmpty) e['name'] = tr('Enter a name.');
  switch (f.kind) {
    case DebtKind.standard:
      money('balance', f.balance, tr('Enter the balance.'));
      final apr = num(f.apr);
      if (!apr.isFinite || apr < 0) e['apr'] = tr('Enter a rate, or 0.');
      money(
        'minPayment',
        f.minPayment,
        tr('Enter an amount, or 0.'),
        needed: false,
      );
    case DebtKind.installment:
      final i = num(f.installment);
      if (!i.isFinite || i <= 0) {
        e['installment'] = tr('Enter the monthly amount.');
      } else if (i > kMaxAmount) {
        e['installment'] = _tooLarge;
      }
      months(
        'monthsLeft',
        f.monthsLeft,
        tr('Enter the months left.'),
        120,
        min: editing ? 0 : 1,
      );
      if (f.termMonths.trim().isNotEmpty) {
        final t = num(f.termMonths);
        if (t.isFinite && t.round() > 120) {
          e['termMonths'] = tr('Up to {n} months.', {'n': 120});
        }
      }
    case DebtKind.islamic:
      final p = num(f.principal);
      if (!p.isFinite || p <= 0) {
        e['principal'] = tr('Enter the financed amount.');
      } else if (p > kMaxAmount) {
        e['principal'] = _tooLarge;
      }
      money(
        'totalProfit',
        f.totalProfit,
        tr('Enter the profit, or 0.'),
        needed: false,
      );
      months(
        'tenureMonths',
        f.tenureMonths,
        tr('Enter the tenure in months.'),
        480,
      );
      if (f.monthsPaid.trim().isNotEmpty) {
        months(
          'monthsPaid',
          f.monthsPaid,
          tr('Enter the months paid.'),
          480,
          min: 0,
        );
      }
  }
  if (f.dueDay.trim().isNotEmpty && parseDueDay(f.dueDay) == null) {
    e['dueDay'] = tr('Pick a day from 1 to 31.');
  }
  if (f.lockInPenaltyPct.trim().isNotEmpty) {
    final p = num(f.lockInPenaltyPct);
    if (!p.isFinite || p < 0) {
      e['lockInPenaltyPct'] = tr('Enter a percentage, or leave it empty.');
    } else if (p > 20) {
      e['lockInPenaltyPct'] = tr('Up to {n}%.', {'n': 20});
    }
  }
  return e;
}

/// parseDay: 1–31, else none.
int? parseDueDay(String raw) {
  final n = jsNumber(raw);
  if (!n.isFinite) return null;
  final d = n.round();
  return d < 1 || d > 31 ? null : d;
}

double _fixed2(double x) => double.parse(jsToFixed(x, 2));

/// The Islamic preview under the figures (renderIslamicPreview), or null.
String? islamicPreview(DebtDraft f) {
  final draft = {
    'kind': 'islamic',
    'principal': finiteOr0(jsNumber(f.principal)),
    'totalProfit': finiteOr0(jsNumber(f.totalProfit)),
    'tenureMonths': finiteOr0(jsNumber(f.tenureMonths)).roundToDouble(),
  };
  final p = draft['principal'] as double;
  if (p <= 0 || (draft['tenureMonths'] as double) <= 0) return null;
  final total = p + (draft['totalProfit'] as double);
  return tr(
    'Instalment {a}/mo · total payable {b} · effective rate ≈ {r} p.a. '
    '(comparable to a conventional APR).',
    {
      'a': formatRm(toSen(islamicInstalment(draft))),
      'b': formatRm(toSen(total)),
      'r': '${jsToFixed(effectiveProfitRate(draft), 2)}%',
    },
  );
}

Json _extraFields(DebtDraft f) {
  final out = <String, Object?>{};
  if (kExtraEffects.any((x) => x.$1 == f.extraEffect && x.$1 != '')) {
    out['extraEffect'] = f.extraEffect;
  }
  final pen = jsNumber(f.lockInPenaltyPct);
  if (pen.isFinite && pen > 0) {
    out['lockInPenaltyPct'] = jsonNum(_fixed2(pen > 20 ? 20 : pen));
  }
  return out;
}

/// The installment fields both add and edit write.
({double installment, int monthsLeft, double balance}) _plan(DebtDraft f) {
  final i = jsNumber(f.installment);
  final m = jsNumber(f.monthsLeft).round();
  return (installment: i, monthsLeft: m, balance: _fixed2(i * m));
}

/// debtTermFromForm: blank means tracking from the start (= months left); a
/// term shorter than what's left is raised to it.
int _term(String raw, int monthsLeft) {
  if (raw.trim().isEmpty) return monthsLeft;
  final n = jsNumber(raw).round();
  if (!jsNumber(raw).isFinite || n < 1) return monthsLeft;
  return n > monthsLeft ? n : monthsLeft;
}

({
  double balance,
  double minPayment,
  double principal,
  double profit,
  int tenure,
})
_islamic(DebtDraft f) {
  final principal = jsNumber(f.principal);
  final profit = finiteOr0(jsNumber(f.totalProfit));
  final tenure = jsNumber(f.tenureMonths).round();
  final paidRaw = finiteOr0(jsNumber(f.monthsPaid)).round();
  final paid = paidRaw < 0 ? 0 : (paidRaw > tenure ? tenure : paidRaw);
  final left = tenure - paid;
  return (
    balance: _fixed2(principal * left / tenure),
    minPayment: _fixed2(
      islamicInstalment({
        'kind': 'islamic',
        'principal': principal,
        'totalProfit': profit,
        'tenureMonths': tenure,
      }),
    ),
    principal: principal,
    profit: profit,
    tenure: tenure,
  );
}

// ------------------------------------------------------------ free limits

const kFreeDebtLimit = 3;
const kFreeInstallmentLimit = 1;

int countedDebts(Json st) => _debts(st).where((d) => !isIslamic(d)).length;
int installmentCount(Json st) =>
    _debts(st).where((d) => d['kind'] == 'installment').length;

List<Json> _debts(Json st) => [
  for (final d in (st['debts'] as List? ?? const []))
    if (d is Map) d.cast<String, Object?>(),
];

/// The paywall's reason when Free can't add this kind, else null. Islamic
/// financing is never counted and never gated.
String? debtGate(Json st, DebtKind kind, {required bool pro}) {
  if (pro || kind == DebtKind.islamic) return null;
  if (kind == DebtKind.installment &&
      installmentCount(st) >= kFreeInstallmentLimit) {
    return tr(
      'Free tracks {n} pay-later plan. Pro tracks every Atome, SPayLater '
      'and Grab PayLater plan.',
      {'n': kFreeInstallmentLimit},
    );
  }
  if (countedDebts(st) >= kFreeDebtLimit) {
    return tr('Free tracks {n} debts. Pro tracks every one.', {
      'n': kFreeDebtLimit,
    });
  }
  return null;
}

/// freeCountText("debts"): shown above the list, before the limit bites.
String? debtsFreeCount(Json st, {required bool pro}) {
  if (pro) return null;
  final used = countedDebts(st);
  if (used > kFreeDebtLimit) {
    return tr('{u} debts · Free adds up to {l}. Yours stay.', {
      'u': used,
      'l': kFreeDebtLimit,
    });
  }
  return '${tr('{u} of {l} free debts used', {'u': used, 'l': kFreeDebtLimit})}'
      ' · ${tr("Islamic financing doesn't count")}';
}

// ------------------------------------------------------------ add / edit

sealed class DebtSave {
  const DebtSave();
}

class DebtSaved extends DebtSave {
  const DebtSaved(this.id, this.toast);
  final String id;

  /// "Debt added: {name}" (an edit says nothing, like the web).
  final String? toast;
}

class DebtRefused extends DebtSave {
  const DebtRefused(this.errors);
  final Map<String, String> errors;
}

class DebtGated extends DebtSave {
  const DebtGated(this.reason);
  final String reason;
}

DebtSave addDebt(
  Json st,
  DebtDraft f,
  String Function() uid, {
  required bool pro,
}) {
  final errors = debtDraftErrors(f);
  if (errors.isNotEmpty) return DebtRefused(errors);
  final gate = debtGate(st, f.kind, pro: pro);
  if (gate != null) return DebtGated(gate);
  final name = f.name.trim();
  final dueDay = parseDueDay(f.dueDay);
  final id = uid();
  final Json debt;
  switch (f.kind) {
    case DebtKind.islamic:
      final x = _islamic(f);
      debt = {
        'id': id,
        'name': name,
        'balance': jsonNum(x.balance),
        'apr': 0,
        'minPayment': jsonNum(x.minPayment),
        'dueDay': dueDay,
        'kind': 'islamic',
        'contract': f.contract,
        'principal': jsonNum(x.principal),
        'totalProfit': jsonNum(x.profit),
        'tenureMonths': x.tenure,
        ..._extraFields(f),
      };
      // Older builds gate the Islamic pill on this flag; keep it set.
      final sh = st['shariah'];
      st['shariah'] = {
        if (sh is Map) ...sh.cast<String, Object?>(),
        'enabled': true,
      };
    case DebtKind.installment:
      final p = _plan(f);
      final picked = brandById(f.brand) != null ? f.brand : brandGuess(name);
      debt = {
        'id': id,
        'name': name,
        'balance': jsonNum(p.balance),
        'apr': 0,
        'minPayment': jsonNum(p.installment),
        'dueDay': dueDay,
        'kind': 'installment',
        'installment': jsonNum(p.installment),
        'monthsLeft': p.monthsLeft,
        'termMonths': _term(f.termMonths, p.monthsLeft),
        if (picked.isNotEmpty) 'brand': picked,
        ..._extraFields(f),
      };
    case DebtKind.standard:
      debt = {
        'id': id,
        'name': name,
        'balance': jsonNum(finiteOr0(jsNumber(f.balance))),
        'apr': jsonNum(finiteOr0(jsNumber(f.apr))),
        'minPayment': jsonNum(finiteOr0(jsNumber(f.minPayment))),
        'dueDay': dueDay,
        'kind': 'standard',
        ..._extraFields(f),
      };
  }
  (st['debts'] as List).add(debt);
  return DebtSaved(id, tr('Debt added: {name}', {'name': name}));
}

/// The edit dialog's save. The kind stays what it was.
DebtSave editDebt(Json st, String id, DebtDraft f) {
  final it = _debts(st).where((d) => d['id'] == id).firstOrNull;
  if (it == null) return const DebtRefused({});
  f.kind = DebtKind.of(it);
  final errors = debtDraftErrors(f, editing: true);
  if (errors.isNotEmpty) return DebtRefused(errors);
  final name = f.name.trim();
  final dueDay = parseDueDay(f.dueDay);
  switch (f.kind) {
    case DebtKind.islamic:
      final x = _islamic(f);
      it['name'] = name;
      it['contract'] = kContracts.any((c) => c.$1 == f.contract)
          ? f.contract
          : (it['contract'] ?? 'murabahah');
      it['principal'] = jsonNum(x.principal);
      it['totalProfit'] = jsonNum(x.profit);
      it['tenureMonths'] = x.tenure;
      it['balance'] = jsonNum(x.balance);
      it['minPayment'] = jsonNum(x.minPayment);
      it['apr'] = 0;
      it['dueDay'] = dueDay;
    case DebtKind.installment:
      final p = _plan(f);
      it['name'] = name;
      it['installment'] = jsonNum(p.installment);
      it['monthsLeft'] = p.monthsLeft;
      it['balance'] = jsonNum(p.balance);
      it['minPayment'] = jsonNum(p.installment);
      it['apr'] = 0;
      it['dueDay'] = dueDay;
      // Clearing Total months stops the progress bar rather than guessing.
      if (f.termMonths.trim().isEmpty) {
        it.remove('termMonths');
      } else {
        final t = jsNumber(f.termMonths).round();
        if (t >= 1) it['termMonths'] = t > p.monthsLeft ? t : p.monthsLeft;
      }
      // Renaming can change which brand a row belongs to.
      final guessed = brandGuess(name);
      if (guessed.isNotEmpty) {
        it['brand'] = guessed;
      } else {
        it.remove('brand');
      }
    case DebtKind.standard:
      it['name'] = name;
      it['balance'] = jsonNum(finiteOr0(jsNumber(f.balance)));
      it['apr'] = jsonNum(finiteOr0(jsNumber(f.apr)));
      it['minPayment'] = jsonNum(finiteOr0(jsNumber(f.minPayment)));
      it['dueDay'] = dueDay;
  }
  final extra = _extraFields(f);
  for (final k in ['extraEffect', 'lockInPenaltyPct']) {
    if (extra.containsKey(k)) {
      it[k] = extra[k];
    } else {
      it.remove(k);
    }
  }
  return DebtSaved(id, null);
}

String get _termHint =>
    ' ${tr("Set total months to show progress — how many payments you've already made can't be worked out from the balance alone.")}';

/// What the edit sheet says under the figures (the web's hints).
String? debtEditHint(Json d) => switch (DebtKind.of(d)) {
  DebtKind.islamic => tr(
    'Fixed profit, no compounding. Balance shown is outstanding principal — settling today costs that, with the unearned profit rebated as ibra\'.',
  ),
  DebtKind.installment =>
    tr(
          'Interest-free installment (Atome / SPayLater style). '
          'Balance = monthly × months left.',
        ) +
        (numOf(d['termMonths']) >= 1 ? '' : _termHint),
  DebtKind.standard => null,
};

// ------------------------------------------------------------ delete

class DebtDeleted {
  DebtDeleted(this.toast, this._index, this._debt);
  final String toast;
  final int _index;
  final Json _debt;

  void undo(Json st) {
    final list = st['debts'] as List;
    list.insert(_index > list.length ? list.length : _index, _debt);
  }
}

DebtDeleted? deleteDebt(Json st, String id) {
  final list = st['debts'] as List;
  final i = list.indexWhere((d) => d is Map && d['id'] == id);
  if (i < 0) return null;
  final d = (list.removeAt(i) as Map).cast<String, Object?>();
  return DebtDeleted(tr('Deleted {name}', {'name': jsString(d['name'])}), i, d);
}

// ------------------------------------------------------------ paid off

/// Each debt's balance, to tell later which ones reached zero.
Map<String, double> debtBalances(Json st) => {
  for (final d in _debts(st)) jsString(d['id']): numOf(d['balance']),
};

/// Debts that still owed something in [before] and owe nothing now
/// (checkDebtsPaidOff).
List<Json> debtsClearedSince(Map<String, double> before, Json st) => [
  for (final d in _debts(st))
    if ((before[jsString(d['id'])] ?? 0) > 0 && numOf(d['balance']) <= 0) d,
];

class PaidOffView {
  const PaidOffView({
    required this.title,
    required this.sub,
    required this.stats,
    required this.done,
    required this.debtFree,
  });
  final String title;
  final String sub;
  final List<String> stats;
  final String done;
  final bool debtFree;
}

/// The sheet's words (showDebtPaidOff). Debt-free doesn't say so twice: the
/// title is "Debt-free." and the line under it names what was paid off.
PaidOffView paidOffView(Json st, List<Json> cleared) {
  final left = [
    for (final d in _debts(st))
      if (numOf(d['balance']) > 0) d,
  ];
  final names = [
    for (final d in cleared)
      jsString(d['name']).isEmpty ? tr('A debt') : jsString(d['name']),
  ];
  final title = cleared.length == 1
      ? tr('{name} is paid off.', {'name': names.first})
      : tr('{n} debts paid off.', {'n': cleared.length});
  final ids = {for (final d in cleared) d['id']};
  var paid = 0.0;
  for (final e in (st['dailyExpenses'] as List? ?? const [])) {
    if (e is Map && e['kind'] == 'debt' && ids.contains(e['debtId'])) {
      paid += numOf(e['amount']);
    }
  }
  var freed = 0.0;
  for (final d in cleared) {
    final m = numOf(d['minPayment']);
    freed += m != 0 ? m : numOf(d['installment']);
  }
  final stats = <String>[
    if (cleared.length > 1) names.join(', '),
    if (paid > 0) tr('{a} paid with Duitful', {'a': formatRm(toSen(paid))}),
    if (freed > 0) tr('{a} a month freed up', {'a': formatRm(toSen(freed))}),
  ];
  if (left.isEmpty) {
    return PaidOffView(
      title: tr('Debt-free.'),
      sub: cleared.length == 1
          ? tr('{name} is paid off. That was the last one.', {
              'name': names.first,
            })
          : tr('{n} debts paid off. Those were the last ones.', {
              'n': cleared.length,
            }),
      stats: stats.take(3).toList(),
      done: tr('Celebrate'),
      debtFree: true,
    );
  }
  final next = stableSorted(left, (a, b) {
    final r = costRate(b).compareTo(costRate(a));
    return r != 0 ? r : numOf(a['balance']).compareTo(numOf(b['balance']));
  }).first;
  return PaidOffView(
    title: title,
    sub: tr('{n} to go. Next up: {name}.', {
      'n': left.length,
      'name': jsString(next['name']),
    }),
    stats: stats.take(3).toList(),
    done: tr('Keep going'),
    debtFree: false,
  );
}

/// The contract's name, for the sheet's picker.
String contractName(String id) => contractLabel(id);
