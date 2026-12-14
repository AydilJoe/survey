/// The tax engine (app/tax.js, "LHDN tables" to "the maths"): which rules
/// are in force, the reliefs and caps for a year, the rate bands, the
/// estimate, and which relief a spend looks like. Pure: no vault, no clock.
///
/// The schedules are data (lib/tax/tax_packs.g.dart, made from the web's
/// app/tax-data.js and app/tax-packs.js by tool/tax/gen_packs.mjs); a person
/// elsewhere can bring their own country's rules in the same format
/// ([taxCheckRules]). Everything is an ESTIMATE.
library;

import 'dart:convert';
import 'dart:math' as math;

import '../data/js.dart';
import 'tax_packs.g.dart';

typedef Json = Map<String, dynamic>;
typedef TaxTr = String Function(String en);

String _same(String s) => s;

/// The built-in packs, in the web's order.
const kTaxPackCodes = ['MYS', 'SGP', 'HKG', 'GLOBAL'];

const kTaxAutoKeys = [
  'individual',
  'spouse',
  'disabledSelf',
  'disabledSpouse',
  'child',
  'childPre',
  'childTertiary',
  'disabledChild',
];

const kTaxRulesMaxBytes = 400 * 1024;

const _fiscalDefault = {
  'start_mm_dd': '01-01',
  'end_mm_dd': '12-31',
  'assessment_basis': 'current',
  'label_format': 'single',
};

const _termsMy = {
  'authority': 'LHDN',
  'year': 'YA',
  'withholding': 'PCB',
  'pension': 'EPF',
  'filing': 'e-Filing',
  'rebate': 'rebate',
};

final _limitKey = RegExp(r'^limit_ya_(\d{4})_myr$');

/// The years a `limit_ya_<year>_myr` set names, oldest first.
List<int> taxLimitYears(Object? obj) {
  if (obj is! Map) return const [];
  final ys = <int>[];
  for (final k in obj.keys) {
    final m = _limitKey.firstMatch('$k');
    final y = m == null ? 0 : int.parse(m[1]!);
    if (y != 0) ys.add(y);
  }
  ys.sort();
  return ys;
}

bool _isNum(Object? v) => v is num;
String _subIdFrom(Object? subCategory) =>
    jsString(subCategory)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');

bool _validRegex(Object? source) {
  try {
    RegExp(jsString(source), caseSensitive: false);
    return true;
  } on FormatException {
    return false;
  }
}

/// taxStructureProblems: sentences a person (or their AI) can fix.
List<String> taxStructureProblems(Object? data) {
  final out = <String>[];
  if (data is! Map || data['tax_relief_categories'] is! List) {
    return ['tax_relief_categories is missing'];
  }
  final codes = <String>{}, ids = <String>{};
  for (final cat in data['tax_relief_categories'] as List) {
    final items = cat is Map && cat['items'] is List
        ? cat['items'] as List
        : const [];
    for (final item0 in items) {
      final item = item0 is Map ? item0 : const {};
      final code = item['code'];
      final codeS = code == null ? 'undefined' : jsString(code);
      if (!jsTruthy(code) || codes.contains(codeS)) {
        out.add('item code "$codeS" is missing or duplicated');
      }
      codes.add(codeS);
      final app = item['app'] is Map ? item['app'] as Map : const {};
      final id = jsTruthy(app['id'])
          ? jsString(app['id'])
          : codeS.toLowerCase();
      if (ids.contains(id)) out.add('item $codeS: id "$id" is used twice');
      ids.add(id);
      if (!jsTruthy(item['name'])) out.add('item $codeS: name is missing');
      final years = taxLimitYears(item);
      if (years.isEmpty) out.add('item $codeS: no limit_ya_<year>_myr key');
      for (final y in years) {
        final v = item['limit_ya_${y}_myr'];
        if (v != null && !(v is num && v >= 0)) {
          out.add('item $codeS: limit_ya_${y}_myr must be a number or null');
        }
      }
      if (jsTruthy(app['auto']) && !kTaxAutoKeys.contains(app['auto'])) {
        out.add('item $codeS: unknown app.auto "${jsString(app['auto'])}"');
      }
      if (jsTruthy(app['keywords']) && !_validRegex(app['keywords'])) {
        out.add('item $codeS: app.keywords is not a valid regex');
      }
      final subIds = <String>{};
      final subs = item['sub_limits'] is List
          ? item['sub_limits'] as List
          : const [];
      for (final sub0 in subs) {
        final sub = sub0 is Map ? sub0 : const {};
        final sid = jsTruthy(sub['id'])
            ? jsString(sub['id'])
            : _subIdFrom(sub['sub_category'] ?? '');
        if (sid.isEmpty || subIds.contains(sid)) {
          out.add('item $codeS: sub-limit id "$sid" is missing or duplicated');
        }
        subIds.add(sid);
        final hasYears = taxLimitYears(sub).isNotEmpty;
        if (!hasYears && !(sub['limit_myr'] is num && sub['limit_myr'] >= 0)) {
          out.add('item $codeS: sub-limit "$sid" needs limit_myr');
        }
      }
    }
  }
  final tax = data['income_tax_by_ya'];
  if (tax is! Map || tax.isEmpty) {
    out.add('income_tax_by_ya is missing');
  } else {
    for (final y in jsKeys(tax)) {
      final t = tax[y];
      final bands = t is Map && t['bands'] is List
          ? t['bands'] as List
          : const [];
      if (!RegExp(r'^\d{4}$').hasMatch(y) || bands.isEmpty) {
        out.add('income_tax_by_ya.$y: needs a year and bands');
        continue;
      }
      for (var i = 0; i < bands.length; i++) {
        final b = bands[i] is Map ? bands[i] as Map : const {};
        final last = i == bands.length - 1;
        bool upOk() {
          final u = b['up_to'];
          if (u is! num) return false;
          if (i == 0) return true;
          final prev = bands[i - 1] is Map
              ? (bands[i - 1] as Map)['up_to']
              : null;
          if (prev is num) return u > prev;
          if (prev == null && (bands[i - 1] as Map).containsKey('up_to')) {
            return u > 0;
          }
          return false;
        }

        final bad = last
            ? (!b.containsKey('up_to') || b['up_to'] != null)
            : !upOk();
        if (bad) {
          out.add(
            "income_tax_by_ya.$y: band ${i + 1} out of order (last band's up_to must be null)",
          );
        }
        final r = b['rate'];
        if (!(r is num && r >= 0 && r <= 1)) {
          out.add('income_tax_by_ya.$y: band ${i + 1} rate must be 0–1');
        }
      }
      final rebate = t is Map ? t['rebate'] : null;
      if (rebate is! Map ||
          !_isNum(rebate['amount']) ||
          !_isNum(rebate['chargeable_income_up_to'])) {
        out.add(
          'income_tax_by_ya.$y: rebate needs amount and chargeable_income_up_to',
        );
      }
    }
  }
  final filing = data['filing_by_ya'];
  if (filing is Map) {
    final md = RegExp(r'^(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$');
    for (final y in jsKeys(filing)) {
      if (!RegExp(r'^\d{4}$').hasMatch(y)) {
        out.add('filing_by_ya.$y: key must be a year');
      }
      final f = filing[y];
      for (final k in const [
        'november_check',
        'final_check',
        'efiling_opens',
        'deadline',
      ]) {
        if (f is Map && f.containsKey(k) && !md.hasMatch(jsString(f[k]))) {
          out.add('filing_by_ya.$y.$k must be "MM-DD"');
        }
      }
    }
  }
  return out;
}

/// taxNormaliseRules: plain key twins (`limit_2026`, `limit`, `tax_by_year`,
/// `filing_by_year`) rewritten to the built-in names.
Json taxNormaliseRules(Object? raw) {
  final data = (jsonCopy(raw) as Map).cast<String, dynamic>();
  final yearKey = RegExp(
    r'^limit_(?:ya_)?(\d{4})(?:_[a-z]{3})?$',
    caseSensitive: false,
  );
  void fixLimits(Object? o) {
    if (o is! Map) return;
    for (final k in o.keys.toList()) {
      final m = yearKey.firstMatch('$k');
      if (m != null && k != 'limit_ya_${m[1]}_myr') {
        final v = o.remove(k);
        o['limit_ya_${m[1]}_myr'] = v;
      }
    }
    if (o.containsKey('limit') && !o.containsKey('limit_myr')) {
      o['limit_myr'] = o.remove('limit');
    }
  }

  if (jsTruthy(data['tax_by_year']) && !jsTruthy(data['income_tax_by_ya'])) {
    data['income_tax_by_ya'] = data.remove('tax_by_year');
  }
  if (jsTruthy(data['filing_by_year']) && !jsTruthy(data['filing_by_ya'])) {
    data['filing_by_ya'] = data.remove('filing_by_year');
  }
  final cats = data['tax_relief_categories'];
  for (final cat in cats is List ? cats : const []) {
    final items = cat is Map && cat['items'] is List
        ? cat['items'] as List
        : const [];
    for (final item in items) {
      fixLimits(item);
      final subs = item is Map && item['sub_limits'] is List
          ? item['sub_limits'] as List
          : const [];
      for (final sub in subs) {
        fixLimits(sub);
      }
    }
  }
  if (data['currency'] is String) {
    data['currency'] = (data['currency'] as String).trim().toUpperCase();
  }
  if (data['country_code'] is String) {
    data['country_code'] = (data['country_code'] as String)
        .trim()
        .toUpperCase();
  }
  return data;
}

/// taxCheckRules: parse and check a rules file. A pasted tax-data.js works
/// too (the object after `=`).
({bool ok, Json? data, List<String> problems}) taxCheckRules(Object? text) {
  if (text is! String || text.trim().isEmpty) {
    return (ok: false, data: null, problems: ['The file is empty.']);
  }
  if (text.length > kTaxRulesMaxBytes) {
    return (
      ok: false,
      data: null,
      problems: [
        'The file is over ${(kTaxRulesMaxBytes / 1024).round()} KB. Tax rules are usually under 60 KB.',
      ],
    );
  }
  final body = text
      .trim()
      .replaceFirst(RegExp(r'^[\s\S]*const\s+TAX_DATA\s*=\s*'), '')
      .replaceFirst(RegExp(r';\s*$'), '');
  Object? raw;
  try {
    raw = jsonDecode(body);
  } on FormatException catch (e) {
    return (
      ok: false,
      data: null,
      problems: ["It isn't valid JSON: ${e.message}"],
    );
  }
  if (raw is! Map) {
    return (
      ok: false,
      data: null,
      problems: ['The top level must be an object { … }.'],
    );
  }
  final data = taxNormaliseRules(raw);
  final problems = <String>[];
  final cur = data['currency'];
  if (!RegExp(r'^[A-Z]{3}$').hasMatch(jsTruthy(cur) ? jsString(cur) : '')) {
    problems.add(
      'Add "currency": the 3-letter code the amounts are in, e.g. "SGD" or "GBP".',
    );
  }
  if (data.containsKey('country_code') &&
      !kTaxIso3.contains(data['country_code'])) {
    problems.add(
      '"country_code" must be the ISO 3166-1 three-letter code, e.g. "MYS" or "SGP".',
    );
  }
  if (data.containsKey('terms') &&
      !(data['terms'] == null || data['terms'] is Map)) {
    problems.add(
      '"terms" must be an object of words, e.g. { "withholding": "PAYE" }.',
    );
  }
  problems.addAll(taxStructureProblems(data));
  return problems.isEmpty
      ? (ok: true, data: data, problems: const <String>[])
      : (ok: false, data: null, problems: problems);
}

/// One sub-limit as the catalog has it.
class TaxSubDef {
  const TaxSubDef(this.id, this.label, this.keywords, this.sub);
  final String id;
  final String label;
  final RegExp? keywords;
  final Map sub;
}

/// One relief of the schedule, whatever the year.
class TaxCatalogItem {
  const TaxCatalogItem({
    required this.id,
    required this.code,
    required this.label,
    required this.hint,
    required this.common,
    required this.auto,
    required this.employeeEpf,
    required this.pctOfIncomeCap,
    required this.deductionMultiplier,
    required this.countsTowardOverallCap,
    required this.perUnit,
    required this.keywords,
    required this.item,
    required this.subs,
  });
  final String id, code, label, hint, auto, perUnit;
  final bool common, employeeEpf, countsTowardOverallCap;
  final double pctOfIncomeCap, deductionMultiplier;
  final RegExp? keywords;
  final Map item;
  final List<TaxSubDef> subs;
}

/// A sub-limit in force for a year.
class TaxSub {
  const TaxSub(this.id, this.label, this.keywords, this.cap);
  final String id;
  final String label;
  final RegExp? keywords;
  final double cap;
}

/// A claimable relief in force for a year, with that year's cap.
class TaxRelief {
  const TaxRelief(this.c, this.cap, this.subs);
  final TaxCatalogItem c;
  final double cap;
  final List<TaxSub> subs;
  String get id => c.id;
  String get code => c.code;
  String get label => c.label;
  String get hint => c.hint;
  bool get common => c.common;
  bool get employeeEpf => c.employeeEpf;
  double get pctOfIncomeCap => c.pctOfIncomeCap;
  double get deductionMultiplier => c.deductionMultiplier;
  bool get countsTowardOverallCap => c.countsTowardOverallCap;
  String get perUnit => c.perUnit;
  RegExp? get keywords => c.keywords;
  Map get info => c.item;
}

/// A year's rate bands, rebate and one-off reduction.
class TaxIncomeTax {
  const TaxIncomeTax({
    required this.bands,
    required this.standardBands,
    required this.rebate,
    required this.rebateLimit,
    required this.reduction,
  });

  /// (upper, rate); the top band's upper is infinity.
  final List<(double, double)> bands;
  final List<(double, double)>? standardBands;
  final double rebate, rebateLimit;
  final ({double pct, double cap})? reduction;
}

/// The dates the app works to for a tax year.
class TaxFiling {
  const TaxFiling({
    required this.novCheck,
    required this.finalCheck,
    required this.efilingOpens,
    required this.deadline,
    required this.deadlineNote,
    required this.keepYears,
  });
  final DateTime novCheck, finalCheck, efilingOpens, deadline;
  final String deadlineNote;
  final int keepYears;
}

/// A claim as the estimate reads it.
typedef TaxClaimIn = ({String relief, String sub, double amount});

/// What [TaxRules.estimate] reads (taxEstimate's `inp`).
class TaxInput {
  const TaxInput({
    required this.year,
    this.income = 0,
    this.spouse = false,
    this.children = 0,
    this.childrenPre = 0,
    this.childrenTertiary = 0,
    this.disabledSelf = false,
    this.disabledSpouse = false,
    this.disabledChildren = 0,
    this.epfPaid = 0,
    this.pcb = 0,
    this.zakat = 0,
    this.claims = const [],
  });
  final int year;
  final double income, epfPaid, pcb, zakat;
  final bool spouse, disabledSelf, disabledSpouse;
  final double children, childrenPre, childrenTertiary, disabledChildren;
  final List<TaxClaimIn> claims;
}

class TaxPayable {
  const TaxPayable({
    required this.gross,
    required this.progressiveGross,
    required this.usedStandardRate,
    required this.rebate,
    required this.reduction,
    required this.zakat,
    required this.payable,
  });
  final double gross, progressiveGross, rebate, reduction, zakat, payable;
  final bool usedStandardRate;
}

class TaxOpportunity {
  const TaxOpportunity(this.id, this.label, this.room, this.saving);
  final String id, label;
  final double room, saving;
}

/// taxEstimate's answer.
class TaxEstimate {
  const TaxEstimate({
    required this.year,
    required this.income,
    required this.autoRelief,
    required this.used,
    required this.deductible,
    required this.usedSub,
    required this.claimedTotal,
    required this.chargeable,
    required this.netIncome,
    required this.gross,
    required this.usedStandardRate,
    required this.rebate,
    required this.reduction,
    required this.zakat,
    required this.payable,
    required this.overallCap,
    required this.overallCapRoom,
    required this.overallCapHit,
    required this.pcb,
    required this.balance,
    required this.savedByClaims,
    required this.marginal,
    required this.opportunities,
  });
  final int year;
  final double income, autoRelief, claimedTotal, chargeable, netIncome;
  final Map<String, double> used, deductible, usedSub;
  final double gross, rebate, reduction, zakat, payable, pcb;
  final bool usedStandardRate, overallCapHit;
  final double? overallCap, overallCapRoom;

  /// > 0 a refund, < 0 still owed.
  final double balance;
  final double savedByClaims, marginal;
  final List<TaxOpportunity> opportunities;
}

/// Most specific first: a parent's clinic must reach `medparents` before the
/// plain `medical` rule sees the word "clinic" (TAX_RULES). Malaysian rules only.
final kTaxRulesMy = <(String, RegExp)>[
  ('breastfeeding', RegExp(r'breast\s?pump|breastfeed|pam susu')),
  (
    'ev',
    RegExp(
      r'\bev\s?(charg|wallbox)|chargev|jomcharge|gentari|food waste|composter|\bcctv\b',
    ),
  ),
  (
    'childcare',
    RegExp(
      r'\b(taska|tadika|kindergarten|childcare|child care|nursery|daycare)\b',
    ),
  ),
  ('sspn', RegExp(r'\bsspn\b')),
  ('prs', RegExp(r'\bprs\b|private retirement|deferred annuity')),
  ('epf', RegExp(r'\bkwsp\b|\bepf\b|i-?saraan')),
  ('socso', RegExp(r'\b(socso|perkeso|eis|lindung (24|kendiri))\b')),
  (
    'housing',
    RegExp(
      r'(housing|home|mortgage) (loan )?interest|faedah (pinjaman )?(rumah|perumahan)',
    ),
  ),
  (
    'supporting',
    RegExp(
      r'wheelchair|hearing aid|prosthe|orthop[a]?edic|dialysis machine|kerusi roda',
    ),
  ),
  (
    'learning',
    RegExp(
      r'\b(autism|adhd|dyslexia|down syndrome|speech therapy|occupational therapy|early intervention)\b',
    ),
  ),
  (
    'insurance',
    RegExp(
      r'medical (card|insurance|plan)|education (plan|insurance)|kad perubatan|insurans perubatan',
    ),
  ),
  (
    'lifeins',
    RegExp(
      r'life (insurance|takaful)|insurans hayat|takaful (keluarga|family|hayat)|\b(aia|prudential|great eastern)\b',
    ),
  ),
  (
    'medparents',
    RegExp(
      r'\b(parents?|mother|father|mum|mom|dad|mak|ayah|ibu|bapa)\b.*\b(clinic|klinik|hospital|medical|doctor|doktor|dental|treatment|nursing|carer)\b|\b(clinic|klinik|hospital|medical|doctor|doktor|dental|treatment|nursing|carer)\b.*\b(parents?|mother|father|mum|mom|dad|mak|ayah|ibu|bapa)\b',
    ),
  ),
  (
    'medical',
    RegExp(
      r'\b(hospital|clinic|klinik|medical|doctor|doktor|dental|dentist|check-?up|vaccin\w*|fertility|ivf|specialist|surgery|postnatal|confinement|pantang|psychiatrist|psychologist|counsell?ing)\b',
    ),
  ),
  (
    'education',
    RegExp(
      r'\b(university|universiti|college|diploma|degree|masters?|mba|tvet|tuition fee|course fee|yuran)\b',
    ),
  ),
  (
    'sports',
    RegExp(
      r'\b(gym|fitness|badminton|futsal|yoga|pilates|swimming|decathlon|marathon|sports?|racket|racquet|treadmill|golf|running shoes|kasut sukan)\b',
    ),
  ),
  (
    'tourism',
    RegExp(
      r'\b(museum|muzium|theme park|national park|taman negara|heritage site|tourist attraction|cultural (show|performance))\b',
    ),
  ),
  (
    'lifestyle',
    RegExp(
      r'\b(lifestyle|books?|buku|popular|mph|kinokuniya|laptop|macbook|ipad|tablet|smartphone|iphone|handphone|unifi|time fibre|maxis fibre|internet|broadband|wifi|udemy|coursera|course|kursus|magazine|newspaper|chatgpt|claude|midjourney|copilot|pet adoption|pet shelter|vets?|veterinary)\b',
    ),
  ),
];

/// Within a relief, which sub-limit the wording points at (TAX_SUB_RULES).
final kTaxSubRulesMy = <String, List<(String, RegExp)>>{
  'medical': [
    ('postnatal', RegExp(r'postnatal|confinement|pantang')),
    ('breastfeeding', RegExp(r'breast')),
    ('fertility', RegExp(r'fertility|\bivf\b|\biui\b|\bicsi\b')),
    ('dental', RegExp(r'dental|dentist|\bgigi\b')),
    ('vaccine', RegExp(r'vaccin')),
    ('checkup', RegExp(r'check-?up|screening|mental|psych|counsel|test kit')),
  ],
  'medparents': [('checkup', RegExp(r'check-?up|screening|vaccin'))],
  'lifestyle': [
    ('ai', RegExp(r'chatgpt|claude|midjourney|copilot|\bai\b')),
    ('pet', RegExp(r'\bpet\b|\bvets?\b|veterinar')),
  ],
  'sports': [('shoes', RegExp(r'shoes|kasut'))],
  'education': [
    ('tvet', RegExp(r'tvet')),
    ('upskill', RegExp(r'course|kursus|upskill')),
  ],
  'socso': [('voluntary', RegExp(r'lindung'))],
};

/// The relief names the AI may choose from (TAX_AI_NAMES), English, sent as is.
const kTaxAiNames = {
  'medical': 'Medical, clinic, pharmacy, dental',
  'medparents': "Parents' medical care",
  'lifestyle': 'Books, gadgets, internet',
  'sports': 'Sports and gym',
  'education': 'Own education fees',
  'childcare': 'Childcare, kindergarten',
  'ev': 'EV charging',
  'tourism': 'Tourist attractions',
  'insurance': 'Medical insurance',
  'lifeins': 'Life insurance, takaful',
  'supporting': 'Disability equipment',
  'breastfeeding': 'Breastfeeding equipment',
};

double _r2(double v) => jsRound(v * 100) / 100;
double _num0(Object? v) {
  final n = jsNumber(v);
  return n.isNaN ? 0 : n;
}

/// The rules in force (taxLoadRules' globals, as one value).
class TaxRules {
  TaxRules._({
    required this.schedule,
    required this.custom,
    required this.packCode,
    required this.mode,
    required this.overallCap,
    required this.withholdingMode,
    required this.zakatMode,
    required this.fiscal,
    required this.problems,
    required this.catalog,
    required this.currency,
    required this.terms,
    required this.country,
  }) {
    final years = [for (final c in catalog) ...taxLimitYears(c.item)];
    yearMin = years.fold(9999, math.min);
    yearMax = years.fold(0, math.max);
    tableLabel = ok
        ? (yearMin == yearMax
              ? yearLabel(yearMin)
              : (fiscal['label_format'] == 'split'
                    ? '${yearLabel(yearMin)}–${yearLabel(yearMax)}'
                    : '${terms['year']} $yearMin–$yearMax'.trim()))
        : '';
  }

  /// taxLoadRules. [tr] translates the app's own words (relief labels,
  /// "YA"); custom rules' words are theirs.
  factory TaxRules.load(
    Json? data, {
    bool custom = false,
    String? packCode,
    TaxTr tr = _same,
  }) {
    final builtInNonMys =
        !custom && data != null && packCode != null && packCode != 'MYS';
    final eff = builtInNonMys ? taxNormaliseRules(data) : data;
    final code = custom
        ? 'CUSTOM'
        : (packCode ??
              (eff != null && jsTruthy(eff['country_code'])
                  ? jsString(eff['country_code'])
                  : 'MYS'));
    final mode = eff != null && eff['mode'] == 'vault_only'
        ? 'vault_only'
        : 'pack';
    final cap = eff?['overall_relief_cap'];
    final problems = eff == null
        ? ['tax-data.js did not load']
        : taxStructureProblems(eff);
    final ok = problems.isEmpty;
    final fy = eff?['fiscal_year'];
    final myDefault = !custom && code == 'MYS';
    return TaxRules._(
      schedule: eff,
      custom: custom,
      packCode: code,
      mode: mode,
      overallCap: cap is num && cap > 0 ? cap.toDouble() : null,
      withholdingMode: jsTruthy(eff?['withholding_mode'])
          ? jsString(eff!['withholding_mode'])
          : (mode == 'vault_only' ? 'none' : 'paye'),
      zakatMode: jsTruthy(eff?['zakat_mode'])
          ? jsString(eff!['zakat_mode'])
          : (myDefault || (eff != null && eff['zakat_rebate'] == true)
                ? 'rebate'
                : 'none'),
      fiscal: {
        ..._fiscalDefault,
        if (fy is Map)
          for (final e in fy.entries) '${e.key}': jsString(e.value),
      },
      problems: problems,
      catalog: ok ? _buildCatalog(eff, tr) : const [],
      currency: mode == 'vault_only'
          ? ''
          : (jsTruthy(eff?['currency']) ? jsString(eff!['currency']) : 'MYR'),
      terms: myDefault
          ? {
              ..._termsMy,
              'year': tr('YA'),
              'pension': tr('EPF'),
              'rebate': tr('rebate'),
            }
          : {..._termsMy, ..._customTerms(eff ?? const {}, tr)},
      country: jsTruthy(eff?['country']) ? jsString(eff!['country']) : '',
    );
  }

  /// A built-in pack (taxResolveBuiltIn): [code] if it is one, else [fallback].
  factory TaxRules.builtIn(
    String code, {
    String fallback = 'MYS',
    TaxTr tr = _same,
  }) {
    final c = kTaxPackCodes.contains(code.toUpperCase())
        ? code.toUpperCase()
        : fallback;
    final raw = jsonDecode(kTaxPackJson[c]!) as Json;
    return TaxRules.load(raw, packCode: c, tr: tr);
  }

  final Json? schedule;
  final bool custom;
  final String packCode, mode, withholdingMode, zakatMode, currency, country;
  final double? overallCap;
  final Map<String, String> fiscal;
  final List<String> problems;
  final List<TaxCatalogItem> catalog;
  final Map<String, String> terms;
  late final int yearMin, yearMax;
  late final String tableLabel;
  final _yearCache = <int, List<TaxRelief>>{};

  bool get ok => problems.isEmpty;
  bool get vaultOnly => ok && mode == 'vault_only';

  /// taxReady: an estimate runs when the books are kept in the rules' currency.
  bool readyFor(String vaultCurrency) =>
      ok && mode != 'vault_only' && vaultCurrency == currency;

  /// Malaysia's built-in rules (the keyword lists and the AI finder are theirs).
  bool get isMy => !custom && packCode == 'MYS';

  static List<TaxCatalogItem> _buildCatalog(Json? data, TaxTr tr) {
    final out = <TaxCatalogItem>[];
    for (final cat in data!['tax_relief_categories'] as List) {
      for (final item in (cat as Map)['items'] as List) {
        final i = item as Map;
        final app = i['app'] is Map ? i['app'] as Map : const {};
        final claimable = i['claimable_items'] is List
            ? i['claimable_items'] as List
            : const [];
        final pct = jsNumber(i['pct_of_income_cap']);
        final mult = jsNumber(i['deduction_multiplier']);
        final subs = i['sub_limits'] is List
            ? i['sub_limits'] as List
            : const [];
        out.add(
          TaxCatalogItem(
            id: jsTruthy(app['id'])
                ? jsString(app['id'])
                : jsString(i['code']).toLowerCase(),
            code: jsString(i['code']),
            label: tr(
              jsTruthy(app['label'])
                  ? jsString(app['label'])
                  : jsString(i['name']),
            ),
            hint: tr(
              jsTruthy(app['hint'])
                  ? jsString(app['hint'])
                  : (claimable.isNotEmpty && jsTruthy(claimable[0])
                        ? jsString(claimable[0])
                        : ''),
            ),
            common: jsTruthy(app['common']),
            auto: jsTruthy(app['auto']) ? jsString(app['auto']) : '',
            employeeEpf: jsTruthy(app['employeeEpf']),
            pctOfIncomeCap: pct > 0 ? pct : 0,
            deductionMultiplier: mult > 0 ? mult : 1,
            countsTowardOverallCap: i['counts_toward_overall_cap'] != false,
            perUnit: i['per_unit'] is String ? i['per_unit'] as String : '',
            keywords: jsTruthy(app['keywords'])
                ? RegExp(jsString(app['keywords']), caseSensitive: false)
                : null,
            item: i,
            subs: [
              for (final s0 in subs)
                () {
                  final s = s0 as Map;
                  final subCat = s.containsKey('sub_category')
                      ? s['sub_category']
                      : 'undefined';
                  return TaxSubDef(
                    jsTruthy(s['id'])
                        ? jsString(s['id'])
                        : _subIdFrom(subCat ?? 'null'),
                    tr(
                      jsTruthy(s['label'])
                          ? jsString(s['label'])
                          : jsString(subCat ?? 'null').replaceFirst(
                              RegExp(
                                r'\s*\((new in|integrated in|ya \d{4})[^)]*\)\s*$',
                                caseSensitive: false,
                              ),
                              '',
                            ),
                    ),
                    jsTruthy(s['keywords'])
                        ? RegExp(jsString(s['keywords']), caseSensitive: false)
                        : null,
                    s,
                  );
                }(),
            ],
          ),
        );
      }
    }
    return out;
  }

  static Map<String, String> _customTerms(Map data, TaxTr tr) {
    final t = data['terms'] is Map ? data['terms'] as Map : const {};
    String pick(String k, String d) {
      final v = t[k];
      if (v is! String) return d;
      final s = v.trim().isNotEmpty ? v.trim() : (k == 'year' ? '' : d);
      return s.length > 40 ? s.substring(0, 40) : s;
    }

    final auth = data['tax_authority'];
    final authS = auth is String ? auth.trim() : '';
    return {
      'authority': pick(
        'authority',
        authS.isNotEmpty
            ? (authS.length > 60 ? authS.substring(0, 60) : authS)
            : tr('the tax office'),
      ),
      'year': pick('year', tr('Tax year')),
      'withholding': pick('withholding', tr('Tax withheld')),
      'pension': pick('pension', tr('Pension')),
      'filing': pick('filing', tr('filing')),
      'rebate': pick('rebate', tr('rebate')),
    };
  }

  /* ---------- years ---------- */

  bool get _preceding => fiscal['assessment_basis'] == 'preceding';
  bool get _split => fiscal['label_format'] == 'split';
  int get _startMonth =>
      int.tryParse((fiscal['start_mm_dd'] ?? '04-01').substring(0, 2)) ?? 4;

  String yearLabel(int year) => _split
      ? '$year/${'${year + 1}'.substring('${year + 1}'.length - 2)}'
      : '${terms['year']} $year'.trim();

  /// "2025 income", "Apr 2026 – Mar 2027" or "" (taxBasisPeriodNote).
  String basisPeriodNote(int year, {TaxTr tr = _same}) {
    if (_preceding) return tr('{y} income').replaceAll('{y}', '${year - 1}');
    if (_split) {
      return tr('Apr {y1} – Mar {y2}')
          .replaceAll('{y1}', '$year')
          .replaceAll('{y2}', '${year + 1}');
    }
    return '';
  }

  int defaultYear(DateTime d) {
    final y = d.year;
    if (_preceding) return d.month <= 4 ? y : y + 1;
    if (_split) return d.month < _startMonth ? y - 1 : y;
    return y;
  }

  int maxYear(DateTime d) {
    final y = d.year;
    if (_preceding) return y + 1;
    if (_split) return d.month < _startMonth ? y - 1 : y;
    return y;
  }

  bool dateInYear(Object? isoDate, int year) {
    final s = jsString(isoDate);
    if (_preceding) return s.startsWith('${year - 1}-');
    if (_split) {
      final start = '$year-${fiscal['start_mm_dd'] ?? '04-01'}';
      final end = '${year + 1}-${fiscal['end_mm_dd'] ?? '03-31'}';
      return s.compareTo(start) >= 0 && s.compareTo(end) <= 0;
    }
    return s.startsWith('$year-');
  }

  bool monthInYear(Object? isoMonth, int year) {
    final s = jsString(isoMonth);
    if (_preceding) return s.startsWith('${year - 1}-');
    if (_split) {
      final startM =
          '$year-${(fiscal['start_mm_dd'] ?? '04-01').substring(0, 2)}';
      final endM =
          '${year + 1}-${(fiscal['end_mm_dd'] ?? '03-31').substring(0, 2)}';
      return s.compareTo(startM) >= 0 && s.compareTo(endM) <= 0;
    }
    return s.startsWith('$year-');
  }

  /// The tax year a date falls in; [fallback] when it isn't a date.
  int dateToYear(Object? isoDate, int fallback) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(jsString(isoDate));
    if (m == null) return fallback;
    final y = int.parse(m[1]!);
    final md = '${m[2]}-${m[3]}';
    if (_preceding) return y + 1;
    if (_split && md.compareTo(fiscal['start_mm_dd'] ?? '04-01') < 0) {
      return y - 1;
    }
    return y;
  }

  /* ---------- limits ---------- */

  /// taxResolveLimit: (has years, value). That year's key, else the nearest
  /// earlier year's, else (before the whole schedule) the first; null = none.
  (bool, double?) resolveLimit(Map obj, int year) {
    final ys = taxLimitYears(obj);
    if (ys.isEmpty) return (false, null);
    final earlier = ys.where((y) => y <= year).toList();
    final y = earlier.isNotEmpty
        ? earlier.last
        : (year < yearMin ? ys.first : null);
    if (y == null) return (true, null);
    final v = obj['limit_ya_${y}_myr'];
    return (true, v is num ? v.toDouble() : null);
  }

  double? subCap(Map sub, int year) {
    final (has, v) = resolveLimit(sub, year);
    if (has) return v;
    final since = sub['since_ya'], until = sub['until_ya'];
    if (jsTruthy(since) && year < jsNumber(since)) return null;
    if (jsTruthy(until) && year > jsNumber(until)) return null;
    final l = sub['limit_myr'];
    return l is num ? l.toDouble() : null;
  }

  /// The claimable reliefs in force for [year] (automatic ones aren't claims).
  List<TaxRelief> reliefsFor(int year) => _yearCache.putIfAbsent(year, () {
    final out = <TaxRelief>[];
    for (final c in catalog) {
      if (c.auto.isNotEmpty) continue;
      final cap = resolveLimit(c.item, year).$2;
      if (cap == null || !(cap > 0)) continue;
      out.add(
        TaxRelief(c, cap, [
          for (final x in c.subs)
            if ((subCap(x.sub, year) ?? 0) > 0)
              TaxSub(x.id, x.label, x.keywords, subCap(x.sub, year)!),
        ]),
      );
    }
    return out;
  });

  /// Any year, for labels and for checking a stored claim (taxRelief).
  TaxCatalogItem? relief(String id) {
    for (final c in catalog) {
      if (c.id == id && c.auto.isEmpty) return c;
    }
    return null;
  }

  TaxRelief? reliefFor(int year, String id) {
    for (final r in reliefsFor(year)) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// Reliefs given without a receipt, for [year].
  Map<String, double> autoAmounts(int year) => {
    for (final c in catalog)
      if (c.auto.isNotEmpty)
        c.auto: math.max(0, resolveLimit(c.item, year).$2 ?? 0),
  };

  static List<int> _yearsOf(Map m) =>
      [for (final k in m.keys) int.tryParse('$k') ?? 0]..sort();

  Map _nearest(Map all, int year) {
    final ys = _yearsOf(all);
    final earlier = ys.where((y) => y <= year).toList();
    return all['${earlier.isNotEmpty ? earlier.last : ys.first}'] as Map;
  }

  TaxIncomeTax incomeTaxFor(int year) {
    final t = _nearest(schedule!['income_tax_by_ya'] as Map, year);
    List<(double, double)> bands(List l) => [
      for (final b in l)
        (
          (b as Map)['up_to'] == null ? double.infinity : jsNumber(b['up_to']),
          jsNumber(b['rate']),
        ),
    ];
    final red = t['tax_reduction'];
    final rebate = t['rebate'];
    return TaxIncomeTax(
      bands: bands(t['bands'] as List),
      standardBands: t['standard_rate_bands'] is List
          ? bands(t['standard_rate_bands'] as List)
          : null,
      rebate: rebate is Map ? _num0(rebate['amount']) : 0,
      rebateLimit: rebate is Map ? _num0(rebate['chargeable_income_up_to']) : 0,
      reduction: red is Map
          ? (pct: _num0(red['pct']), cap: _num0(red['cap']))
          : null,
    );
  }

  TaxFiling filingFor(int year) {
    final all = ok && schedule!['filing_by_ya'] is Map
        ? schedule!['filing_by_ya'] as Map
        : const {};
    final f = <String, dynamic>{
      'november_check': '11-15',
      'final_check': '02-20',
      'efiling_opens': '03-01',
      'deadline': '05-15',
      'deadline_note': '',
      'keep_records_years': 7,
      if (all.isNotEmpty)
        for (final e in _nearest(all, year).entries) '${e.key}': e.value,
    };
    DateTime at(int y, Object? md, [int h = 9]) {
      final s = jsString(md);
      return DateTime(
        y,
        int.parse(s.substring(0, 2)),
        int.parse(s.substring(3, 5)),
        h,
      );
    }

    final basisYear = _preceding ? year - 1 : year;
    final filingYear = basisYear + 1;
    final keep = jsNumber(f['keep_records_years']);
    return TaxFiling(
      novCheck: at(_split ? filingYear : basisYear, f['november_check']),
      finalCheck: at(filingYear, f['final_check']),
      efilingOpens: at(filingYear, f['efiling_opens']),
      deadline: at(filingYear, f['deadline'], 23),
      deadlineNote: jsTruthy(f['deadline_note'])
          ? jsString(f['deadline_note'])
          : '',
      keepYears: keep.isFinite && keep != 0 ? keep.toInt() : 7,
    );
  }

  /* ---------- matching ---------- */

  /// taxSuggestRelief: which relief a spend's words point at, for [year].
  String? suggestRelief(Object? category, Object? note, int year) {
    final text = '${jsString(category)} ${jsString(note)}'.toLowerCase();
    if (text.trim().isEmpty || mode == 'vault_only') return null;
    final live = reliefsFor(year);
    bool has(String id) => live.any((r) => r.id == id);
    for (final (id, re) in isMy ? kTaxRulesMy : const <(String, RegExp)>[]) {
      if (!re.hasMatch(text)) continue;
      if (id == 'breastfeeding' && !has(id)) {
        return has('medical') ? 'medical' : null;
      }
      if (has(id)) return id;
    }
    for (final r in live) {
      if (r.keywords != null && r.keywords!.hasMatch(text)) return r.id;
    }
    return null;
  }

  /// taxSuggestSub: "" = none / unsure.
  String suggestSub(String relief, Object? category, Object? note, int year) {
    final text = '${jsString(category)} ${jsString(note)}'.toLowerCase();
    final r = reliefFor(year, relief);
    final valid = [for (final x in r?.subs ?? const <TaxSub>[]) x.id];
    for (final (id, re)
        in (isMy ? kTaxSubRulesMy[relief] : null) ??
            const <(String, RegExp)>[]) {
      if (re.hasMatch(text) && valid.contains(id)) return id;
    }
    for (final x in r?.subs ?? const <TaxSub>[]) {
      if (x.keywords != null && x.keywords!.hasMatch(text)) return x.id;
    }
    return '';
  }

  /// The reliefs the AI may choose from in [year], as name → id.
  Map<String, String> aiChoices(int year) {
    final live = {for (final r in reliefsFor(year)) r.id};
    return {
      for (final e in kTaxAiNames.entries)
        if (live.contains(e.key)) e.value: e.key,
    };
  }

  /* ---------- the maths ---------- */

  static double bandsCalc(double amount, List<(double, double)> bands) {
    final c = math.max(0.0, amount.isNaN ? 0.0 : amount);
    var tax = 0.0, lower = 0.0;
    for (final (upper, rate) in bands) {
      if (c > lower) tax += (math.min(c, upper) - lower) * rate;
      lower = upper;
      if (c <= upper) break;
    }
    return _r2(tax);
  }

  double bandTax(double chargeable, int year) =>
      bandsCalc(chargeable, incomeTaxFor(year).bands);

  double marginalRate(double chargeable, int year) {
    final c = math.max(0.0, chargeable.isNaN ? 0.0 : chargeable);
    final bands = incomeTaxFor(year).bands;
    for (final (upper, rate) in bands) {
      if (c <= upper) return rate;
    }
    return bands.last.$2;
  }

  /// taxPayableFor: bands (or HK's standard rate if lower), less the
  /// rebate, the Budget's one-off reduction and zakat (where it is a rebate).
  TaxPayable payableFor(
    double chargeable,
    double zakat,
    int year, [
    double? netIncomeForStd,
  ]) {
    final t = incomeTaxFor(year);
    final prog = bandsCalc(chargeable, t.bands);
    var gross = prog;
    var usedStd = false;
    if (t.standardBands != null && t.standardBands!.isNotEmpty) {
      final base = netIncomeForStd != null
          ? math.max(0.0, netIncomeForStd.isNaN ? 0.0 : netIncomeForStd)
          : math.max(0.0, chargeable.isNaN ? 0.0 : chargeable);
      final std = bandsCalc(base, t.standardBands!);
      if (std < prog) {
        gross = std;
        usedStd = true;
      }
    }
    final rebate = t.rebate > 0 && chargeable <= t.rebateLimit
        ? math.min(gross, t.rebate)
        : 0.0;
    final afterRebate = math.max(0.0, gross - rebate);
    final red = t.reduction;
    final reduction = red != null && red.pct > 0 && red.cap > 0
        ? math.min(_r2(afterRebate * red.pct), red.cap)
        : 0.0;
    final afterReduction = math.max(0.0, afterRebate - reduction);
    final zakatUsed = zakatMode == 'rebate'
        ? math.min(math.max(0.0, zakat.isNaN ? 0.0 : zakat), afterReduction)
        : 0.0;
    return TaxPayable(
      gross: gross,
      progressiveGross: prog,
      usedStandardRate: usedStd,
      rebate: rebate,
      reduction: reduction,
      zakat: zakatUsed,
      payable: math.max(0, _r2(afterReduction - zakatUsed)),
    );
  }

  /// taxEstimate.
  TaxEstimate estimate(TaxInput inp) {
    final year = inp.year;
    final reliefs = reliefsFor(year);
    final list = inp.claims;
    double n(double v) => math.max(0, jsRound(v.isNaN ? 0 : v));
    final income = math.max(0.0, inp.income.isNaN ? 0.0 : inp.income);
    final a = autoAmounts(year);
    final auto =
        (a['individual'] ?? 0) +
        (inp.spouse ? (a['spouse'] ?? 0) : 0) +
        (inp.disabledSelf ? (a['disabledSelf'] ?? 0) : 0) +
        (inp.disabledSpouse ? (a['disabledSpouse'] ?? 0) : 0) +
        n(inp.children) * (a['child'] ?? 0) +
        n(inp.childrenPre) * (a['childPre'] ?? 0) +
        n(inp.childrenTertiary) * (a['childTertiary'] ?? 0) +
        n(inp.disabledChildren) * (a['disabledChild'] ?? 0);

    final used = <String, double>{};
    final deductible = <String, double>{};
    final usedSub = <String, double>{};
    final raw = <String, double>{};
    var nonPct = 0.0;
    final epf = inp.epfPaid.isNaN ? 0.0 : inp.epfPaid;

    for (final r in reliefs) {
      var general = 0.0;
      final subSum = <String, double>{};
      for (final c in list) {
        if (c.relief != r.id) continue;
        final amt = math.max(0.0, c.amount.isNaN ? 0.0 : c.amount);
        if (c.sub.isNotEmpty && r.subs.any((x) => x.id == c.sub)) {
          subSum[c.sub] = (subSum[c.sub] ?? 0) + amt;
        } else {
          general += amt;
        }
      }
      var amt = general;
      for (final x in r.subs) {
        final k = '${r.id}:${x.id}';
        usedSub[k] = math.min(x.cap, subSum[x.id] ?? 0);
        amt += usedSub[k]!;
      }
      if (r.employeeEpf) amt += epf;
      raw[r.id] = math.max(0, amt);
      if (r.pctOfIncomeCap == 0) {
        final mult = r.deductionMultiplier;
        used[r.id] = mult > 1
            ? math.min(r.cap / mult, raw[r.id]!)
            : math.min(r.cap, raw[r.id]!);
        deductible[r.id] = _r2(math.min(r.cap, raw[r.id]! * mult));
        nonPct += deductible[r.id]!;
      }
    }

    final netBeforePct = math.max(0.0, income - nonPct);
    final effCaps = <String, double>{};
    for (final r in reliefs) {
      if (r.pctOfIncomeCap > 0) {
        final eff = _r2(math.min(r.cap, netBeforePct * r.pctOfIncomeCap));
        effCaps[r.id] = eff;
        used[r.id] = math.min(eff, raw[r.id]!);
        deductible[r.id] = _r2(used[r.id]! * r.deductionMultiplier);
      } else {
        effCaps[r.id] = r.cap;
      }
    }

    var capped = 0.0, uncapped = 0.0;
    for (final r in reliefs) {
      if (r.countsTowardOverallCap == false) {
        uncapped += deductible[r.id] ?? 0;
      } else {
        capped += deductible[r.id] ?? 0;
      }
    }
    final overall = overallCap;
    var claimedTotal = _r2(capped + uncapped);
    var effective = auto + claimedTotal;
    double? room;
    var hit = false;
    if (overall != null && overall > 0) {
      final cappedUsed = auto + capped;
      final cappedEff = math.min(overall, cappedUsed);
      room = math.max(0, _r2(overall - cappedUsed));
      hit = cappedUsed >= overall;
      effective = cappedEff + uncapped;
      claimedTotal = _r2(math.max(0, cappedEff - auto) + uncapped);
    }

    TaxRelief? epfRelief;
    for (final r in reliefs) {
      if (r.employeeEpf) {
        epfRelief = r;
        break;
      }
    }
    final epfOnly = epfRelief != null
        ? math.min(epfRelief.cap, math.max(0.0, epf))
        : 0.0;
    final baseEff = overall != null && overall > 0
        ? math.min(overall, auto + epfOnly)
        : auto + epfOnly;
    final chargeableNoClaims = math.max(0.0, income - baseEff);
    final netNoClaims = math.max(0.0, income - epfOnly);

    final netIncome = math.max(0.0, _r2(income - claimedTotal));
    final chargeable = math.max(0.0, _r2(income - effective));
    final zakat = zakatMode == 'rebate'
        ? (inp.zakat.isNaN ? 0.0 : inp.zakat)
        : 0.0;
    final t = payableFor(chargeable, zakat, year, netIncome);
    final base = payableFor(chargeableNoClaims, zakat, year, netNoClaims);
    final pcb = math.max(0.0, inp.pcb.isNaN ? 0.0 : inp.pcb);

    final opps = <TaxOpportunity>[];
    for (final r in reliefs) {
      final effCap = effCaps[r.id]!;
      final mult = r.deductionMultiplier;
      var roomDed = math.max(0.0, effCap - (deductible[r.id] ?? 0));
      if (overall != null && overall > 0 && r.countsTowardOverallCap) {
        roomDed = math.min(roomDed, room!);
      }
      if (roomDed <= 0) continue;
      if (!(r.common || (used[r.id] ?? 0) > 0)) continue;
      final roomSpend = mult > 1 ? _r2(roomDed / mult) : _r2(roomDed);
      final next = payableFor(
        math.max(0, chargeable - roomDed),
        zakat,
        year,
        math.max(0, netIncome - roomDed),
      ).payable;
      opps.add(TaxOpportunity(r.id, r.label, roomSpend, _r2(t.payable - next)));
    }
    final sorted = stableSorted(opps, (x, y) => y.saving.compareTo(x.saving));

    return TaxEstimate(
      year: year,
      income: income,
      autoRelief: auto,
      used: used,
      deductible: deductible,
      usedSub: usedSub,
      claimedTotal: claimedTotal,
      chargeable: chargeable,
      netIncome: netIncome,
      gross: t.gross,
      usedStandardRate: t.usedStandardRate,
      rebate: t.rebate,
      reduction: t.reduction,
      zakat: t.zakat,
      payable: t.payable,
      overallCap: overall,
      overallCapRoom: room,
      overallCapHit: hit,
      pcb: pcb,
      balance: _r2(pcb - t.payable),
      savedByClaims: math.max(0, _r2(base.payable - t.payable)),
      marginal: marginalRate(chargeable, year),
      opportunities: sorted,
    );
  }
}

/// ISO 3166-1 alpha-3 codes, for a rules file's optional "country_code".
final kTaxIso3 = 'ABW AFG AGO AIA ALA ALB AND ARE ARG ARM ASM ATA ATF ATG AUS AUT AZE BDI BEL BEN BES BFA BGD BGR BHR BHS BIH BLM BLR BLZ BMU BOL BRA BRB BRN BTN BVT BWA CAF CAN CCK CHE CHL CHN CIV CMR COD COG COK COL COM CPV CRI CUB CUW CXR CYM CYP CZE DEU DJI DMA DNK DOM DZA ECU EGY ERI ESH ESP EST ETH FIN FJI FLK FRA FRO FSM GAB GBR GEO GGY GHA GIB GIN GLP GMB GNB GNQ GRC GRD GRL GTM GUF GUM GUY HKG HMD HND HRV HTI HUN IDN IMN IND IOT IRL IRN IRQ ISL ISR ITA JAM JEY JOR JPN KAZ KEN KGZ KHM KIR KNA KOR KWT LAO LBN LBR LBY LCA LIE LKA LSO LTU LUX LVA MAC MAF MAR MCO MDA MDG MDV MEX MHL MKD MLI MLT MMR MNE MNG MNP MOZ MRT MSR MTQ MUS MWI MYS MYT NAM NCL NER NFK NGA NIC NIU NLD NOR NPL NRU NZL OMN PAK PAN PCN PER PHL PLW PNG POL PRI PRK PRT PRY PSE PYF QAT REU ROU RUS RWA SAU SDN SEN SGP SGS SHN SJM SLB SLE SLV SMR SOM SPM SRB SSD STP SUR SVK SVN SWE SWZ SXM SYC SYR TCA TCD TGO THA TJK TKL TKM TLS TON TTO TUN TUR TUV TWN TZA UGA UKR UMI URY USA UZB VAT VCT VEN VGB VIR VNM VUT WLF WSM YEM ZAF ZMB ZWE'
    .split(' ')
    .toSet();
