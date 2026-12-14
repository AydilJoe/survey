/// What the Tax page shows and what its buttons change (app/tax.js:
/// renderTax and its parts, taxEnable, taxSetFigure, taxSaveClaim,
/// taxReviewYes, taxSetPack, taxApplyRules, taxHomeCard, taxClaimsCSV).
/// Pure: the page draws these, tests read them.
library;

import 'dart:convert';
import 'dart:math' as math;

import '../data/glance.dart' show toSen;
import '../data/js.dart';
import '../data/reminders.dart' show calendarDaysSince;
import '../data/state.dart' show dayIso;
import '../dates.dart';
import '../i18n.dart';
import '../money.dart';
import 'tax_rules.dart';
import 'tax_vault.dart';

String _rm(double x) => formatRm(toSen(x));

/// The rules in force for this vault (taxSyncRules): its own country's rules
/// if they still check out, else the pack picked, else the phone's country's.
TaxRules taxRulesFor(Json st, {String region = 'MY', TaxTr tr = _tr}) {
  final t = taxStateOf(st);
  final own = t['rules'];
  if (own is Map) {
    final checked = taxCheckRules(jsonEncode(own));
    if (checked.ok) {
      return TaxRules.load(
        checked.data,
        custom: true,
        packCode: 'CUSTOM',
        tr: tr,
      );
    }
  }
  final pack = t['pack'];
  final code = pack is String && kTaxPackCodes.contains(pack.toUpperCase())
      ? pack.toUpperCase()
      : taxPackForRegion(region);
  return TaxRules.builtIn(code, tr: tr);
}

String _tr(String s) => tr(s);

/// taxDefaultPackCode: the phone's country decides.
String taxPackForRegion(String region) => switch (region) {
  'MY' => 'MYS',
  'SG' => 'SGP',
  'HK' => 'HKG',
  _ => 'GLOBAL',
};

/// The country whose rules apply (regionCountry): the vault's own money
/// first, so a ringgit vault keeps Malaysia's rules wherever the phone is
/// set, then the phone's country.
String taxRegionOf(String currency, {String? phoneCountry}) =>
    switch (currency) {
      'MYR' => 'MY',
      'SGD' => 'SG',
      'HKD' => 'HK',
      _ => phoneCountry ?? 'MY',
    };

/// Makes sure state.tax exists and returns it (taxState).
Json taxStateMut(Json st) {
  if (st['tax'] is! Map) {
    st['tax'] = <String, dynamic>{
      'enabled': false,
      'pack': '',
      'year': 0,
      'spouse': false,
      'children': 0,
      'childrenPre': 0,
      'childrenTertiary': 0,
      'disabledChildren': 0,
      'disabledSelf': false,
      'disabledSpouse': false,
      'figures': <String, dynamic>{},
      'claims': <dynamic>[],
      'skipped': <dynamic>[],
      'hintSeen': false,
      'introSeen': false,
      'introDays': <dynamic>[],
      'nudges': <String, dynamic>{},
      'deltaSince': 0,
      'prompted': <dynamic>[],
      'aiMatch': <String, dynamic>{},
      'reviews': <String, dynamic>{},
      'rules': null,
    };
  }
  // A map read back typed narrower (a literal, a test) is widened once.
  if (st['tax'] is! Map<String, dynamic>) {
    st['tax'] = Map<String, dynamic>.from(st['tax'] as Map);
  }
  final t = st['tax'] as Map<String, dynamic>;
  for (final k in ['claims', 'skipped', 'prompted', 'introDays']) {
    if (t[k] is! List) t[k] = <dynamic>[];
  }
  for (final k in ['figures', 'nudges', 'reviews', 'aiMatch']) {
    if (t[k] is! Map) t[k] = <String, dynamic>{};
  }
  return t;
}

List<Json> _claims(Json st) => [
  for (final c in (taxStateMut(st)['claims'] as List))
    if (c is Map) c.cast<String, dynamic>(),
];

/* ---------- switching on, the figures ---------- */

/// taxEnable: tracking on; spending from [since] on counts as new.
void taxEnable(Json st, DateTime now, {int? since}) {
  final t = taxStateMut(st);
  t['enabled'] = true;
  t['introSeen'] = true;
  t['deltaSince'] = since ?? now.millisecondsSinceEpoch;
}

void taxDisable(Json st) => taxStateMut(st)['enabled'] = false;

/// taxSetFigure: one yearly figure (income, pcb or epf) for [year].
void taxSetFigure(Json st, String key, double value, int year) {
  final t = taxStateMut(st);
  final f = taxFiguresOf(st, year);
  (t['figures'] as Map)['$year'] = {
    'pcb': f.pcb,
    'epf': f.epf,
    'income': f.income,
    key: value,
  };
}

/// Moves the tax year on screen ([delta] ±1), never past [TaxRules.maxYear].
void taxStepYear(Json st, TaxRules rules, DateTime now, int delta) {
  final y = taxYearOf(rules, st, now) + delta;
  if (delta > 0 && y > rules.maxYear(now)) return;
  taxStateMut(st)['year'] = y == rules.defaultYear(now) ? 0 : y;
}

/* ---------- claims ---------- */

/// A claim as stored (coerceTaxClaim), or null when it isn't one.
Json? taxClaimRecord(
  TaxRules rules, {
  required String id,
  required String entryId,
  required String relief,
  required String sub,
  required double amount,
  required String date,
  String note = '',
  String receiptId = '',
  List<String> docIds = const [],
}) {
  final r = rules.relief(relief);
  if (r == null || !amount.isFinite || amount <= 0) return null;
  return {
    'id': id,
    'entryId': entryId,
    'relief': relief,
    'sub': r.subs.any((x) => x.id == sub) ? sub : '',
    'amount': jsRound(amount * 100) / 100,
    'date': date,
    'note': note.length > 120 ? note.substring(0, 120) : note,
    'receiptId': receiptId,
    'docIds': docIds.take(10).toList(),
  };
}

/// Adds or replaces [claim]; a claimed spend is no longer "not tax".
void taxPutClaim(Json st, Json claim) {
  final t = taxStateMut(st);
  final list = t['claims'] as List;
  final at = list.indexWhere((c) => c is Map && c['id'] == claim['id']);
  if (at >= 0) {
    list[at] = claim;
  } else {
    list.add(claim);
  }
  final e = claim['entryId'];
  if (jsTruthy(e)) (t['skipped'] as List).remove(e);
}

/// Removes a claim; returns it (for Undo), or null.
Json? taxDeleteClaim(Json st, String id) {
  final list = taxStateMut(st)['claims'] as List;
  final at = list.indexWhere((c) => c is Map && c['id'] == id);
  if (at < 0) return null;
  return (list.removeAt(at) as Map).cast<String, dynamic>();
}

/// "Not tax": the spend is left out of every check.
void taxSkip(Json st, String entryId) {
  final s = taxStateMut(st)['skipped'] as List;
  if (!s.contains(entryId)) s.add(entryId);
}

/// Spending deleted: its claims go too (taxOnEntryRemoved). Returns how many.
int taxOnEntryRemoved(Json st, String entryId) {
  final t = st['tax'];
  if (t is! Map || t['claims'] is! List) return 0;
  final list = t['claims'] as List;
  final before = list.length;
  list.removeWhere((c) => c is Map && c['entryId'] == entryId);
  return before - list.length;
}

/// The toast after a claim (taxSaveClaim): the amount, the relief, the tax
/// it saves and "limit reached" when it filled the cap.
String taxClaimToast(
  TaxRules rules,
  Json claim,
  TaxEstimate before,
  TaxEstimate after,
) {
  final relief = claim['relief'] as String;
  final label = rules.relief(relief)?.label ?? relief;
  final amount = jsNumber(claim['amount']);
  if (rules.mode == 'vault_only') {
    return '${tr('Saved {a}', {'a': _rm(amount)})} · $label';
  }
  final year = rules.dateToYear(claim['date'], before.year);
  final gained =
      jsRound((after.savedByClaims - before.savedByClaims) * 100) / 100;
  final cap = rules.reliefFor(year, relief)?.cap ?? double.infinity;
  final capped =
      (after.used[relief] ?? 0) >= cap && (before.used[relief] ?? 0) < cap;
  var msg = '${tr('Claimed {a}', {'a': _rm(amount)})} · $label';
  if (gained > 0 && after.income > 0) {
    msg += ' · ${tr('saves about {a} tax', {'a': _rm(gained)})}';
  }
  if (capped) msg += ' (${tr('limit reached')})';
  return msg;
}

/* ---------- the pack and custom rules ---------- */

/// Claims whose relief the [data] rules don't have (taxClaimsLost).
List<Json> taxClaimsLost(Json st, TaxRules next) => [
  for (final c in _claims(st))
    if (next.relief(jsString(c['relief'])) == null) c,
];

/// Puts [data] (checked rules, or null for the built-in pack) in force and
/// drops the claims they can't hold.
void taxApplyRules(Json st, Json? data, TaxRules next) {
  final t = taxStateMut(st);
  final drop = {for (final c in taxClaimsLost(st, next)) c['id']};
  (t['claims'] as List).removeWhere((c) => c is Map && drop.contains(c['id']));
  t['rules'] = data;
}

/// taxSetPack: '' = the phone's country's; the year goes back to the calendar's.
void taxSetPack(Json st, String code) {
  final t = taxStateMut(st);
  t['pack'] = kTaxPackCodes.contains(code.toUpperCase())
      ? code.toUpperCase()
      : '';
  t['year'] = 0;
}

/* ---------- what the page shows ---------- */

typedef TaxFound = ({
  int n,
  double total,
  List<TaxPending> items,
  List<String> reliefs,
});

/// Spending that looks claimable for a year, with what it adds up to.
TaxFound taxFound(TaxRules rules, Json st, int year, {bool aiOn = false}) {
  final items = taxPendingExpenses(rules, st, year, aiOn: aiOn);
  final total = items.fold(0.0, (a, x) => a + finiteOr0(x.entry['amount']));
  final reliefs = <String>[];
  for (final x in items) {
    final l = taxShort(rules.relief(x.relief)?.label ?? x.relief);
    if (!reliefs.contains(l)) reliefs.add(l);
  }
  return (
    n: items.length,
    total: jsRound(total * 100) / 100,
    items: items,
    reliefs: reliefs,
  );
}

/// "Spouse with no income, 2 children" or "Just me" (taxFamilyText).
String taxFamilyText(Json st) {
  final t = taxStateOf(st);
  final fam = <String>[];
  if (jsTruthy(t['spouse'])) fam.add(tr('spouse with no income'));
  final kids =
      finiteOr0(t['children']) +
      finiteOr0(t['childrenPre']) +
      finiteOr0(t['childrenTertiary']);
  if (kids > 0) fam.add(trn(kids, '{n} child', '{n} children'));
  if (jsTruthy(t['disabledSelf']) ||
      jsTruthy(t['disabledSpouse']) ||
      finiteOr0(t['disabledChildren']) > 0) {
    fam.add(tr('disability relief'));
  }
  if (fam.isEmpty) return tr('Just me');
  final s = fam.join(', ');
  return s[0].toUpperCase() + s.substring(1);
}

/// Days left in [year], or null when it isn't this year.
int? taxDaysLeftInYear(int year, DateTime now) {
  if (now.year != year) return null;
  final end = DateTime(year, 12, 31, 23, 59, 59);
  return math.max(0, (end.difference(now).inMilliseconds / 86400000).ceil());
}

/// One line of "How it's worked out".
typedef TaxStep = ({String sign, String label, double value, String look});

/// The refund card (taxRenderHero).
class TaxHero {
  const TaxHero({
    required this.label,
    required this.figure,
    required this.owe,
    required this.hasIncome,
    required this.paidLabel,
    required this.due,
    required this.paid,
    required this.note,
    required this.noteAction,
    required this.noteField,
    required this.steps,
    required this.checks,
    required this.toReview,
  });
  final String label, figure, paidLabel, note, noteAction, noteField;
  final bool owe, hasIncome;
  final double due, paid;
  final List<TaxStep> steps;

  /// (kind: warn / receipt / calendar, text).
  final List<(String, String)> checks;
  final int toReview;
}

TaxHero taxHero(
  TaxRules rules,
  Json st,
  int year,
  TaxEstimate s,
  List<TaxPending> pending,
  DateTime now,
) {
  final fd = rules.filingFor(year);
  final hasIncome = s.income > 0;
  final owe = hasIncome && s.balance < 0;
  final basis = rules.basisPeriodNote(year, tr: _tr);
  final title = owe
      ? (rules.withholdingMode == 'giro_assessment'
            ? tr('Estimated tax payable')
            : tr('Tax still to pay'))
      : tr('Estimated refund');
  final wh = rules.terms['withholding'] ?? '';
  final paidLabel = switch (rules.withholdingMode) {
    'provisional' => tr('Provisional paid'),
    'giro_assessment' => tr('Tax paid'),
    _ => tr('{wh} paid', {'wh': wh}),
  };
  var note = '', action = '', field = '';
  if (!hasIncome) {
    note = tr('Add your salary to see your refund.');
    action = tr('Add salary');
    field = 'income';
  } else if (s.pcb == 0 && rules.withholdingMode == 'paye') {
    note = tr('Without your {wh} this is your tax bill, not your refund.', {
      'wh': wh,
    });
    action = tr('Add the {wh} from your payslips', {'wh': wh});
    field = 'pcb';
  } else if (s.pcb == 0 && rules.withholdingMode == 'provisional') {
    note = tr('Estimated Salaries Tax before provisional tax paid.');
    action = tr('Add provisional tax paid');
    field = 'pcb';
  } else if (s.pcb == 0 && rules.withholdingMode == 'giro_assessment') {
    note = s.savedByClaims > 0
        ? tr('Your claims are saving you about {a} on your {who} assessment.', {
            'a': _rm(s.savedByClaims),
            'who': rules.terms['authority'],
          })
        : tr('Estimated {who} tax assessment (GIRO / Notice of Assessment).', {
            'who': rules.terms['authority'],
          });
  } else if (s.savedByClaims > 0) {
    note = tr('Your claims are saving you about {a}.', {
      'a': _rm(s.savedByClaims),
    });
  } else {
    note = tr("Claim what you've spent on reliefs and this grows.");
  }
  final steps = <TaxStep>[
    (sign: '', label: tr('Gross income'), value: s.income, look: ''),
    (
      sign: '−',
      label: tr('Automatic reliefs (you, family)'),
      value: s.autoRelief,
      look: '',
    ),
    (
      sign: '−',
      label: tr("Reliefs you've claimed, with {pen}", {
        'pen': rules.terms['pension'],
      }),
      value: s.claimedTotal,
      look: '',
    ),
    (sign: '=', label: tr('Taxable income'), value: s.chargeable, look: 'sum'),
    (
      sign: '',
      label: s.usedStandardRate
          ? tr('Tax at two-tier standard rate (15% / 16%)')
          : tr('Tax on that, at resident rates'),
      value: s.gross,
      look: '',
    ),
    if (s.rebate > 0)
      (
        sign: '−',
        label: '${taxWhole(rules, s.rebate)} ${rules.terms['rebate']}',
        value: s.rebate,
        look: '',
      ),
    if (s.reduction > 0)
      (
        sign: '−',
        label: tr('One-off tax reduction'),
        value: s.reduction,
        look: '',
      ),
    if (s.zakat > 0)
      (sign: '−', label: tr('Zakat paid'), value: s.zakat, look: ''),
    (sign: '=', label: tr('Tax due'), value: s.payable, look: 'sum'),
    (
      sign: '−',
      label: tr('{wh} already paid', {'wh': wh}),
      value: s.pcb,
      look: '',
    ),
    (
      sign: '=',
      label: owe ? tr('Still to pay') : tr('Refund'),
      value: s.balance.abs(),
      look: 'total',
    ),
  ];
  final claims = taxYearClaims(rules, st, year);
  final missing = claims.where((c) => !jsTruthy(c['receiptId'])).length;
  final days = taxDaysLeftInYear(year, now);
  final room = s.opportunities.fold(0.0, (a, o) => a + o.saving);
  final next = [
    fd.novCheck,
    fd.finalCheck,
  ].where((d) => d.isAfter(now)).firstOrNull;
  final checks = <(String, String)>[
    if (days != null && now.month >= 10 && hasIncome && room > 0)
      (
        'warn',
        trn(
          days,
          '{n} day left in {year} — unused relief could still save you up to {a}.',
          '{n} days left in {year} — unused relief could still save you up to {a}.',
          {'year': rules.yearLabel(year), 'a': _rm(room)},
        ),
      ),
    if (missing > 0)
      (
        'receipt',
        trn(
          missing,
          '{n} claim still needs a receipt — add by {date}.',
          '{n} claims still need a receipt — add by {date}.',
          {'date': dayMonthYear(fd.deadline)},
        ),
      ),
    if (next != null)
      (
        'calendar',
        next == fd.finalCheck
            ? tr('Next check-in {date}, before {filing} opens {opens}.', {
                'date': dayMonthYear(next),
                'filing': taxFilingName(rules),
                'opens': dayMonthYear(fd.efilingOpens),
              })
            : tr('Next check-in {date}.', {'date': dayMonthYear(next)}),
      ),
  ];
  return TaxHero(
    label:
        '$title · ${rules.yearLabel(year)}${basis.isNotEmpty ? ' ($basis)' : ''}',
    figure: _rm(s.balance.abs()),
    owe: owe,
    hasIncome: hasIncome,
    paidLabel: paidLabel,
    due: s.payable,
    paid: s.pcb,
    note: note,
    noteAction: action,
    noteField: field,
    steps: steps,
    checks: checks,
    toReview: pending.length + missing,
  );
}

/// What claiming one spend would save at today's figures (taxRenderInbox).
double taxGainFor(
  TaxRules rules,
  Json st,
  int year,
  TaxEstimate s,
  TaxPending p,
) {
  final r = rules.reliefFor(year, p.relief);
  if (r == null) return 0;
  final left = math.max(0.0, r.cap - (s.used[r.id] ?? 0));
  if (left <= 0 || s.income <= 0) return 0;
  final extra = math.min(finiteOr0(p.entry['amount']), left);
  final inp = taxInputs(rules, st, year).input;
  final after = rules.estimate(
    TaxInput(
      year: inp.year,
      income: inp.income,
      spouse: inp.spouse,
      children: inp.children,
      childrenPre: inp.childrenPre,
      childrenTertiary: inp.childrenTertiary,
      disabledChildren: inp.disabledChildren,
      disabledSelf: inp.disabledSelf,
      disabledSpouse: inp.disabledSpouse,
      epfPaid: inp.epfPaid,
      pcb: inp.pcb,
      zakat: inp.zakat,
      claims: [...inp.claims, (relief: p.relief, sub: '', amount: extra)],
    ),
  );
  return jsRound((s.payable - after.payable) * 100) / 100;
}

/// One relief tile (taxRenderReliefs).
typedef TaxTile = ({
  TaxRelief r,
  double used,
  bool full,
  double? saving,
  String capText,
  String note,
  double fill,
});

/// The tiles to show: claimed ones and the best room, kept even; or all.
List<TaxTile> taxTiles(
  TaxRules rules,
  int year,
  TaxEstimate s, {
  required bool all,
}) {
  final live = rules.reliefsFor(year);
  final hasIncome = s.income > 0;
  final top = [
    for (final o in s.opportunities)
      if (o.saving > 0) o.id,
  ].take(3).toList();
  final claimed = stableSorted(
    live.where((r) => (s.used[r.id] ?? 0) > 0),
    (a, b) => (s.used[b.id]! - s.used[a.id]!).sign.toInt(),
  );
  final open = live.where(
    (r) => !((s.used[r.id] ?? 0) > 0) && top.contains(r.id),
  );
  var shown = all ? live : [...claimed, ...open];
  if (!all && shown.length.isOdd) {
    final extra = live.where((r) => r.common && !shown.contains(r)).firstOrNull;
    if (extra != null) shown = [...shown, extra];
  }
  if (shown.isEmpty) shown = live.where((r) => r.common).take(4).toList();
  return [
    for (final r in shown)
      () {
        final used = s.used[r.id] ?? 0;
        final pct = r.pctOfIncomeCap > 0;
        final full = !pct && used >= r.cap;
        final opp = hasIncome && top.contains(r.id)
            ? s.opportunities.where((o) => o.id == r.id).firstOrNull
            : null;
        final pctText = '${(r.pctOfIncomeCap * 100).round()}';
        final multText = '${(r.deductionMultiplier * 100).round()}';
        return (
          r: r,
          used: used,
          full: full,
          saving: opp?.saving,
          capText: pct
              ? tr('up to {pct}% net income', {'pct': pctText})
              : r.deductionMultiplier > 1
              ? tr('{mult}% deduction', {'mult': multText})
              : tr('of {cap}', {'cap': taxWhole(rules, r.cap)}),
          note: full
              ? tr('Limit reached')
              : opp != null
              ? tr('saves about {a}', {'a': _rm(opp.saving)})
              : pct
              ? tr('Up to {pct}% of net income', {'pct': pctText})
              : r.deductionMultiplier > 1
              ? tr('{mult}% tax deduction', {'mult': multText})
              : tr('{a} left', {'a': _rm(r.cap - used)}),
          fill: pct
              ? (used > 0 ? 0.5 : 0.0)
              : (r.cap > 0 ? math.min(1.0, used / r.cap) : 0.0),
        );
      }(),
  ];
}

/// "12 May" — the year is the one the page already shows.
String taxDay(Object? iso) {
  final d = DateTime.tryParse(jsString(iso));
  return d == null ? jsString(iso) : dayMonth(d);
}

/// The relief's short name, with the sub-limit's (taxClaimShortLabel).
String taxClaimShortLabel(TaxRules rules, Map c) {
  final r = rules.relief(jsString(c['relief']));
  if (r == null) return jsString(c['relief']);
  final sub = jsTruthy(c['sub'])
      ? r.subs.where((x) => x.id == c['sub']).firstOrNull
      : null;
  return taxShort(r.label) + (sub != null ? ' · ${sub.label}' : '');
}

/// The claim sheet's hint: what counts, the limit and what's left.
String taxClaimHint(
  TaxRules rules,
  Json st,
  int year,
  String relief,
  String sub,
  String editingId,
) {
  final r = rules.reliefFor(year, relief);
  if (r == null) return '';
  if (rules.mode == 'vault_only') {
    return r.hint.isNotEmpty
        ? r.hint
        : tr('Stored encrypted on this device for {ya}.', {
            'ya': rules.yearLabel(year),
          });
  }
  final others = [
    for (final c in taxYearClaims(rules, st, year))
      if (c['relief'] == r.id && c['id'] != editingId) c,
  ];
  final usedElsewhere =
      others.fold(0.0, (a, c) => a + finiteOr0(c['amount'])) +
      (r.employeeEpf ? taxFiguresOf(st, year).epf : 0);
  var text = r.pctOfIncomeCap > 0
      ? '${r.hint}. ${tr('Capped at {pct}% of net income for {ya}.', {'pct': (r.pctOfIncomeCap * 100).round(), 'ya': rules.yearLabel(year)})}'
      : '${r.hint}. ${tr('Limit {cap} a year · {left} left for {year}.', {'cap': _rm(r.cap), 'left': _rm(math.max(0, r.cap - usedElsewhere)), 'year': rules.yearLabel(year)})}';
  final s = r.subs.where((x) => x.id == sub).firstOrNull;
  if (s != null) {
    final subUsed = others
        .where((c) => c['sub'] == s.id)
        .fold(0.0, (a, c) => a + finiteOr0(c['amount']));
    text +=
        ' ${s.label}: ${tr('{cap} limit, {left} left.', {'cap': _rm(s.cap), 'left': _rm(math.max(0, s.cap - subUsed))})}';
  }
  return text;
}

/// The review's "why" line (taxReviewHint).
String taxReviewWhy(
  TaxRules rules,
  int year,
  TaxEstimate s,
  String relief,
  String sub,
) {
  final r = rules.reliefFor(year, relief);
  if (r == null) return '';
  final left = math.max(0.0, r.cap - (s.used[r.id] ?? 0));
  final x = r.subs.where((y) => y.id == sub).firstOrNull;
  if (x != null) {
    final subLeft = math.min(
      left,
      math.max(0.0, x.cap - (s.usedSub['${r.id}:${x.id}'] ?? 0)),
    );
    return '${x.label}: ${tr('{left} of {cap} left, inside {relief} ({rleft} of {rcap} left) for {ya}.', {'left': _rm(subLeft), 'cap': _rm(x.cap), 'relief': r.label, 'rleft': _rm(left), 'rcap': _rm(r.cap), 'ya': rules.yearLabel(year)})}';
  }
  return '${r.hint}. ${tr('{left} of {cap} left for {ya}.', {'left': _rm(left), 'cap': _rm(r.cap), 'ya': rules.yearLabel(year)})}';
}

/* ---------- Home's card for people not tracking ---------- */

/// A season card is owed once per season (taxNudgeDue).
({String kind, int year, String key})? taxNudgeDue(
  TaxRules rules,
  Json st,
  DateTime now,
) {
  final nudges = taxStateOf(st)['nudges'];
  bool done(String k) => nudges is Map && jsTruthy(nudges[k]);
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

const kTaxIntroMaxDays = 3;

/// Which card, if any, Home shows someone not tracking tax (taxHomeCard).
({String kind, int year, String key})? taxHomeCard(
  TaxRules rules,
  Json st,
  DateTime now, {
  required String vaultCurrency,
}) {
  if (!rules.readyFor(vaultCurrency)) return null;
  final t = taxStateOf(st);
  if (jsTruthy(t['enabled'])) return null;
  int len(String k) => st[k] is List ? (st[k] as List).length : 0;
  if (len('income') + len('dailyExpenses') + len('expenses') == 0) return null;
  final season = taxNudgeDue(rules, st, now);
  if (season != null) {
    return taxFound(rules, st, season.year).n > 0 ? season : null;
  }
  if (jsTruthy(t['introSeen'])) return null;
  final first = jsNumber(st['firstRunAt']);
  if (first > 0 && calendarDaysSince(first, now) < 3) return null;
  final today = dayIso(now);
  final days = t['introDays'] is List ? t['introDays'] as List : const [];
  if (days.length >= kTaxIntroMaxDays && !days.contains(today)) return null;
  return (kind: 'intro', year: now.year, key: 'intro');
}

/// The card's words (taxHomeCopy).
({String title, String body, String go}) taxHomeCopy(
  TaxRules rules,
  Json st,
  ({String kind, int year, String key}) card,
  DateTime now,
) {
  final f = taxFound(rules, st, card.year);
  final money = f.n > 0 ? _rm(f.total) : '';
  final what = f.reliefs.take(3).join(', ');
  if (card.kind == 'nov') {
    final days = taxDaysLeftInYear(card.year, now);
    return (
      title: trn(
        f.n,
        '{n} spend may still count for your {year} tax',
        '{n} spends may still count for your {year} tax',
        {'year': card.year},
      ),
      body:
          '${days != null ? trn(days, "It's the last stretch of {year} — {n} day left.", "It's the last stretch of {year} — {n} days left.", {'year': card.year}) : tr("It's the last stretch of {year}.", {'year': card.year})} '
          '${tr('{a} of your spending looks like tax relief ({what}). Claim it and keep the receipts.', {'a': money, 'what': what})}',
      go: tr('See what I can claim'),
    );
  }
  if (card.kind == 'final') {
    final f2 = rules.filingFor(card.year);
    return (
      title: tr('{filing} for {ya} opens {date}', {
        'filing': taxFilingName(rules, capital: true),
        'ya': rules.yearLabel(card.year),
        'date': dayMonthYear(f2.efilingOpens),
      }),
      body: trn(
        f.n,
        '{n} spend ({a}) from {year} may count as tax relief. Decide now, and add receipts any time before {date}.',
        '{n} spends ({a}) from {year} may count as tax relief. Decide now, and add receipts any time before {date}.',
        {'a': money, 'year': card.year, 'date': dayMonthYear(f2.deadline)},
      ),
      go: tr('See what I can claim'),
    );
  }
  return f.n > 0
      ? (
          title: trn(
            f.n,
            '{n} of your spends may count as tax relief',
            '{n} of your spends may count as tax relief',
          ),
          body: tr('{a} so far this year ({what}).', {
            'a': money,
            'what': what,
          }),
          go: tr('See what I can claim'),
        )
      : (
          title: tr('Find out your likely tax refund'),
          body: tr(
            'Spot {who} tax relief in your spending and keep the receipts.',
            {'who': rules.terms['authority']},
          ),
          go: tr('Take a look'),
        );
}

/// The intro card was on screen today (it retires after a few days).
bool taxHomeSeenToday(Json st, DateTime now) {
  final t = taxStateMut(st);
  final today = dayIso(now);
  final days = t['introDays'] as List;
  if (days.contains(today)) return false;
  days.add(today);
  return true;
}

/// Acted on or waved away, the card is done (taxHomeDone).
void taxHomeDone(
  Json st,
  ({String kind, int year, String key}) card,
  DateTime now,
) {
  final t = taxStateMut(st);
  if (card.kind == 'intro') {
    t['introSeen'] = true;
  } else {
    (t['nudges'] as Map)[card.key] = now.millisecondsSinceEpoch;
  }
}

/* ---------- export ---------- */

String _csvCell(Object? v) {
  final s = jsString(v);
  return RegExp(r'[",\n\r]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// The year's claims as CSV (taxClaimsCSV): English, for an accountant.
String taxClaimsCsv(TaxRules rules, Json st, int year) {
  final vault = rules.mode == 'vault_only';
  final lines = [
    [
      'Date',
      vault ? 'Category' : 'Relief',
      'Amount',
      'Note',
      'Receipt saved',
      'Other documents',
    ].join(','),
  ];
  final claims = stableSorted(
    taxYearClaims(rules, st, year),
    (a, b) => jsString(a['date']).compareTo(jsString(b['date'])) < 0 ? -1 : 1,
  );
  for (final c in claims) {
    lines.add(
      [
        c['date'],
        taxClaimLabel(rules, c),
        jsNumber(c['amount']).toStringAsFixed(2),
        c['note'],
        jsTruthy(c['receiptId']) ? 'Yes' : 'No',
        (c['docIds'] is List ? c['docIds'] as List : const []).length,
      ].map(_csvCell).join(','),
    );
  }
  if (!vault) {
    final s = taxSummary(rules, st, year);
    lines
      ..add('')
      ..add(['Relief', 'Claimed', 'Limit'].join(','));
    for (final r in rules.reliefsFor(year)) {
      final u = s.used[r.id] ?? 0;
      if (u > 0) {
        final cap = r.pctOfIncomeCap > 0
            ? '${(r.pctOfIncomeCap * 100).round()}% net income'
            : jsNumStr(r.cap);
        lines.add([r.label, u.toStringAsFixed(2), cap].map(_csvCell).join(','));
      }
    }
  }
  return lines.join('\n');
}

/* ---------- the details sheet's Monthly / Yearly ---------- */

int taxCents(double n) => jsRound((n.isFinite ? n : 0) * 100).toInt();

/// A yearly figure that is a whole number of sen a month can show as Monthly.
bool taxDividesByTwelve(double yearly) => taxCents(yearly) % 12 == 0;

/// A stored yearly figure as the field shows it.
double taxShown(double yearly, bool monthly) =>
    monthly ? jsRound(taxCents(yearly) / 12) / 100 : taxCents(yearly) / 100;

/// What a typed field saves: Monthly × 12. Null when nothing changed (a
/// yearly figure merely looked at in Monthly keeps its exact value).
double? taxCommitFigure(double typed, double stored, bool monthly) {
  final t = taxCents(typed) / 100;
  if (t == taxShown(stored, monthly)) return null;
  return monthly ? jsRound(t * 1200) / 100 : t;
}
