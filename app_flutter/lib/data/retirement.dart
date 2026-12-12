// The Retirement card on the Savings tab (app/investments.js:
// coerceInvestPlan, investPlanSummary, renderInvestPlan and the plan
// dialog). Checked against the web's own results in test/invest_test.dart.
//
// Every figure is an estimate in today's money: the return is real (after
// inflation) and the target comes from the 4% rule unless a pot is typed.
// Where the summary has no answer (no target, or retiring before today's
// age) the card says "—" and why, never a confident zero.
//
// The web clamped out-of-range answers without a word (an age of 150 became
// 100, a 50% return became 20%) and saved each box as it changed. The plan
// sheet here checks the whole plan on Done and names what's wrong beside
// the field (docs/flutter-progress.md, "Better than the web app").
import 'dart:math' as math;

import '../money.dart';
import 'glance.dart' show toSen;
import 'goals.dart' show savingsTotals;
import 'investments.dart' show investmentsTotals;
import 'js.dart';
import 'money_out.dart' show jsonNum, kMaxAmount;
import 'state.dart';
import '../i18n.dart';

/// The 4% rule: a pot that can pay 4% of itself a year.
const kSafeWithdrawal = 4;
const kPlanAgeMin = 10, kPlanAgeMax = 100;
const kPlanReturnMin = -10, kPlanReturnMax = 20;

({String title, String body, String action}) get kPlanOptin => (
  title: tr('Retirement'),
  body: tr('How big a pot you need, and whether you\'re on track.'),
  action: tr('Set it up'),
);

class InvestPlan {
  const InvestPlan({
    this.enabled = false,
    this.currentAge = 30,
    this.retireAge = 60,
    this.realReturn = 4,
    this.targetMonthly = 0,
    this.targetPot = 0,
    this.monthlyContribution = 0,
    this.includeSavings = true,
  });

  final bool enabled;
  final int currentAge;
  final int retireAge;

  /// % a year, after inflation.
  final double realReturn;

  /// What you'd spend a month then; the target is 25 × a year of it.
  final double targetMonthly;

  /// Your own target; 0 = use the 4% rule.
  final double targetPot;
  final double monthlyContribution;
  final bool includeSavings;

  Json toJson() => {
    'enabled': enabled,
    'currentAge': currentAge,
    'retireAge': retireAge,
    'realReturn': jsonNum(realReturn),
    'targetMonthly': jsonNum(targetMonthly),
    'targetPot': jsonNum(targetPot),
    'monthlyContribution': jsonNum(monthlyContribution),
    'includeSavings': includeSavings,
  };
}

/// The stored plan, as the web reads it: blanks take the default (a typed
/// 0 does not), ages and the return are held to their ranges.
InvestPlan coerceInvestPlan(Object? raw) {
  final p = raw is Map ? raw : const {};
  const d = InvestPlan();
  double read(Object? v, double dflt) {
    if (v == null || v == '') return dflt;
    final n = v is num ? v.toDouble() : jsNumber('$v');
    return n.isFinite ? n : dflt;
  }

  int age(Object? v, int dflt) => read(
    v,
    dflt.toDouble(),
  ).clamp(kPlanAgeMin.toDouble(), kPlanAgeMax.toDouble()).round();
  double money(Object? v) => math.max(0, read(v, 0));
  return InvestPlan(
    enabled: jsTruthy(p['enabled']),
    currentAge: age(p['currentAge'], d.currentAge),
    retireAge: age(p['retireAge'], d.retireAge),
    realReturn: read(
      p['realReturn'],
      d.realReturn,
    ).clamp(kPlanReturnMin.toDouble(), kPlanReturnMax.toDouble()),
    targetMonthly: money(p['targetMonthly']),
    targetPot: money(p['targetPot']),
    monthlyContribution: money(p['monthlyContribution']),
    includeSavings: p['includeSavings'] != false,
  );
}

InvestPlan investPlanOf(Json st) => coerceInvestPlan(st['investPlan']);

class PlanSummary {
  const PlanSummary({
    required this.years,
    required this.months,
    required this.realReturn,
    required this.monthlyRate,
    required this.targetPot,
    required this.targetSource,
    required this.investments,
    required this.savings,
    required this.includeSavings,
    required this.currentPot,
    required this.coastNumber,
    required this.coasting,
    required this.shortfall,
    required this.contribution,
    required this.projected,
    required this.projectedMonthly,
    required this.gap,
  });

  /// Null when retiring isn't after today's age.
  final int? years;
  final int months;
  bool get horizonValid => years != null;
  final double realReturn;
  final double monthlyRate;
  final double? targetPot;

  /// "override", "spending" or null.
  final String? targetSource;
  final double investments;
  final double savings;
  final bool includeSavings;
  final double currentPot;

  /// What you'd need today for the target with nothing more put in.
  final double? coastNumber;
  final bool? coasting;
  final double? shortfall;
  final double contribution;
  final double? projected;
  final double? projectedMonthly;
  final double? gap;

  Json toJson() => {
    'years': years,
    'months': months,
    'horizonValid': horizonValid,
    'realReturn': jsonNum(realReturn),
    'monthlyRate': jsonNum(monthlyRate),
    'targetPot': targetPot == null ? null : jsonNum(targetPot!),
    'targetSource': targetSource,
    'investments': jsonNum(investments),
    'savings': jsonNum(savings),
    'includeSavings': includeSavings,
    'currentPot': jsonNum(currentPot),
    'coastNumber': coastNumber == null ? null : jsonNum(coastNumber!),
    'coasting': coasting,
    'shortfall': shortfall == null ? null : jsonNum(shortfall!),
    'contribution': jsonNum(contribution),
    'projected': projected == null ? null : jsonNum(projected!),
    'projectedMonthly': projectedMonthly == null
        ? null
        : jsonNum(projectedMonthly!),
    'gap': gap == null ? null : jsonNum(gap!),
  };
}

double? _fin(double v) => v.isFinite ? v : null;

PlanSummary investPlanSummary(Json st, DateTime now) {
  final p = investPlanOf(st);
  final years = p.retireAge - p.currentAge;
  final valid = years > 0;
  final months = valid ? years * 12 : 0;
  final r = p.realReturn / 100;
  // The monthly rate that compounds to exactly the yearly one.
  final monthlyRate = math.pow(1 + r, 1 / 12) - 1;
  final derived = p.targetMonthly * 12 / (kSafeWithdrawal / 100);
  final override = p.targetPot;
  final targetPot = override > 0 ? override : derived;
  final investments = investmentsTotals(st, now).total;
  final savings = p.includeSavings ? savingsTotals(st).current : 0.0;
  final currentPot = investments + savings;
  final growth = valid ? math.pow(1 + r, years).toDouble() : null;
  final coast = valid && targetPot > 0 && growth! > 0
      ? _fin(targetPot / growth)
      : null;
  // An ordinary annuity: paid at the end of each month.
  final c = p.monthlyContribution;
  final annuity = !valid
      ? 0.0
      : monthlyRate.abs() < 1e-12
      ? months * c
      : c * ((math.pow(1 + monthlyRate, months) - 1) / monthlyRate);
  final projected = valid ? _fin(currentPot * growth! + annuity) : null;
  return PlanSummary(
    years: valid ? years : null,
    months: months,
    realReturn: p.realReturn,
    monthlyRate: monthlyRate.toDouble(),
    targetPot: targetPot > 0 ? targetPot : null,
    targetSource: override > 0
        ? 'override'
        : derived > 0
        ? 'spending'
        : null,
    investments: investments,
    savings: savings,
    includeSavings: p.includeSavings,
    currentPot: currentPot,
    coastNumber: coast,
    coasting: coast == null ? null : currentPot >= coast,
    shortfall: coast == null ? null : math.max(0, coast - currentPot),
    contribution: c,
    projected: projected,
    projectedMonthly: projected == null
        ? null
        : projected * (kSafeWithdrawal / 100) / 12,
    gap: projected == null || targetPot <= 0 ? null : projected - targetPot,
  );
}

String _rm(double x) => formatRm(toSen(x));
String _rmOr(double? x) => x == null ? '—' : _rm(x);
String _pct(double r) => jsNumStr(r);

class PlanCardView {
  const PlanCardView({
    required this.line,
    required this.pill,
    required this.pillOk,
    required this.coast,
    required this.coastNote,
    required this.target,
    required this.targetSub,
    required this.current,
    required this.currentSub,
    required this.projected,
    required this.projectedSub,
  });

  /// "Age 30 → 60 · 4% real return · saving RM 1,000.00/month".
  final String line;

  /// "Coasting ✓" or "RM … to go"; null with no coast number.
  final String? pill;
  final bool pillOk;
  final String coast;
  final String coastNote;
  final String target;
  final String targetSub;
  final String current;
  final String currentSub;
  final String projected;
  final String projectedSub;
}

/// The card, or null while planning is off (the opt-in row shows instead).
PlanCardView? planCard(Json st, DateTime now) {
  final p = investPlanOf(st);
  if (!p.enabled) return null;
  final s = investPlanSummary(st, now);
  final r = _pct(s.realReturn);
  final yrs = s.years == 1 ? '1 year' : tr('{n} years', {'n': s.years});
  return PlanCardView(
    line: [
      tr('Age {a} → {b}', {'a': p.currentAge, 'b': p.retireAge}),
      tr('{r}% real return', {'r': _pct(p.realReturn)}),
      if (p.monthlyContribution > 0)
        tr('saving {a}/month', {'a': _rm(p.monthlyContribution)}),
    ].join(' · '),
    pill: s.coastNumber == null
        ? null
        : s.coasting!
        ? tr('Coasting ✓')
        : tr('{a} to go', {'a': _rm(s.shortfall!)}),
    pillOk: s.coasting == true,
    coast: _rmOr(s.coastNumber),
    coastNote: !s.horizonValid
        ? tr(
            'Set a retirement age later than your current age to see the maths.',
          )
        : s.coastNumber == null
        ? tr(
            'Enter what you\'d want to spend each month in retirement (or a target pot) to see your coast number.',
          )
        : s.coasting!
        ? tr(
            'Estimate: even with no further contributions, today\'s pot compounds to your target in {yrs} at {r}% real.',
            {'yrs': yrs, 'r': r},
          )
        : tr(
            'Estimate: the amount that, left alone at {r}% real for {yrs}, would reach your target on its own.',
            {'r': r, 'yrs': yrs},
          ),
    target: _rmOr(s.targetPot),
    targetSub: s.targetSource == 'override'
        ? tr('your own target, overriding the 4% rule')
        : s.targetSource == 'spending'
        ? tr('{a}/month at {p}%', {
            'a': _rm(s.targetPot! * (kSafeWithdrawal / 100) / 12),
            'p': kSafeWithdrawal,
          })
        : tr('no target set yet'),
    current: _rm(s.currentPot),
    currentSub: s.includeSavings
        ? tr('{a} invested + {b} in goals', {
            'a': _rm(s.investments),
            'b': _rm(s.savings),
          })
        : tr('{a} invested · goals excluded', {'a': _rm(s.investments)}),
    projected: _rmOr(s.projected),
    projectedSub: s.projected == null
        ? tr('needs a retirement age above your current age')
        : s.gap == null
        ? tr('estimate — about {a}/month at {p}%', {
            'a': _rm(s.projectedMonthly!),
            'p': kSafeWithdrawal,
          })
        : s.gap! >= 0
        ? tr('estimate — {a} past your target', {'a': _rm(s.gap!)})
        : tr('estimate — {a} short of your target', {'a': _rm(-s.gap!)}),
  );
}

/// Set it up / Stop planning. Stopping keeps every answer for next time.
void setPlanEnabled(Json st, bool on) {
  final p = investPlanOf(st).toJson()..['enabled'] = on;
  st['investPlan'] = p;
}

// ------------------------------------------------------------ the sheet

/// The plan sheet as typed. Money left empty is 0; the optional target pot
/// sits under More (open when one is set).
class PlanDraft {
  PlanDraft({
    this.currentAge = '',
    this.retireAge = '',
    this.realReturn = '',
    this.targetMonthly = '',
    this.targetPot = '',
    this.monthlyContribution = '',
    this.includeSavings = true,
  });

  factory PlanDraft.of(InvestPlan p) => PlanDraft(
    currentAge: '${p.currentAge}',
    retireAge: '${p.retireAge}',
    realReturn: _pct(p.realReturn),
    targetMonthly: p.targetMonthly > 0 ? jsNumStr(p.targetMonthly) : '',
    targetPot: p.targetPot > 0 ? jsNumStr(p.targetPot) : '',
    monthlyContribution: p.monthlyContribution > 0
        ? jsNumStr(p.monthlyContribution)
        : '',
    includeSavings: p.includeSavings,
  );

  String currentAge;
  String retireAge;
  String realReturn;
  String targetMonthly;
  String targetPot;
  String monthlyContribution;
  bool includeSavings;
}

/// More starts open only when there's a target pot to show.
bool planMoreOpen(InvestPlan p) => p.targetPot > 0;

double? _num(String s) {
  final t = s.trim().replaceAll('−', '-');
  if (t.isEmpty) return null;
  final v = jsNumber(t);
  return v.isFinite ? v : null;
}

Map<String, String> planDraftErrors(PlanDraft f) {
  final e = <String, String>{};
  final ageAsk = tr('Enter a whole age from {a} to {b}.', {
    'a': kPlanAgeMin,
    'b': kPlanAgeMax,
  });
  int? age(String key, String typed) {
    final v = _num(typed);
    if (v == null ||
        v != v.roundToDouble() ||
        v < kPlanAgeMin ||
        v > kPlanAgeMax) {
      e[key] = ageAsk;
      return null;
    }
    return v.round();
  }

  final now = age('currentAge', f.currentAge);
  final then = age('retireAge', f.retireAge);
  if (now != null && then != null && then <= now) {
    e['retireAge'] = tr('Pick an age after your age now ({n}).', {'n': now});
  }
  final r = _num(f.realReturn);
  if (r == null || r < kPlanReturnMin || r > kPlanReturnMax) {
    e['realReturn'] = tr('Enter a return from −10 to 20 (% a year).');
  }
  void money(String key, String typed) {
    if (typed.trim().isEmpty) return;
    final v = _num(typed);
    if (v == null || v < 0) {
      e[key] = tr('Enter an amount, or leave it empty.');
    } else if (v > kMaxAmount) {
      e[key] = tr('That’s too large. Up to 100,000,000.');
    }
  }

  money('targetMonthly', f.targetMonthly);
  money('monthlyContribution', f.monthlyContribution);
  money('targetPot', f.targetPot);
  return e;
}

/// Done: saves the plan (planning stays on), or says what's wrong.
Map<String, String> savePlan(Json st, PlanDraft f) {
  final errors = planDraftErrors(f);
  if (errors.isNotEmpty) return errors;
  st['investPlan'] = InvestPlan(
    enabled: true,
    currentAge: _num(f.currentAge)!.round(),
    retireAge: _num(f.retireAge)!.round(),
    realReturn: _num(f.realReturn)!,
    targetMonthly: _num(f.targetMonthly) ?? 0,
    targetPot: _num(f.targetPot) ?? 0,
    monthlyContribution: _num(f.monthlyContribution) ?? 0,
    includeSavings: f.includeSavings,
  ).toJson();
  return const {};
}
