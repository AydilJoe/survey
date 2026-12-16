// The tax engine against the web's own (test/fixtures/tax_golden.json, made by
// tool/tax/golden_tax.mjs from app/tax.js): every pack's reliefs, caps, bands,
// dates and estimates, keyword matching, custom rules and the check-ins.
import 'dart:convert';
import 'dart:io';

import 'package:duitful/tax/tax_rules.dart';
import 'package:duitful/tax/tax_vault.dart';
import 'package:flutter_test/flutter_test.dart';

Object? _norm(Object? v) {
  if (v is num) return v == double.infinity ? null : v.toDouble();
  if (v is Map) return {for (final e in v.entries) '${e.key}': _norm(e.value)};
  if (v is List) return [for (final x in v) _norm(x)];
  return v;
}

String _iso(DateTime d) =>
    '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}'
    'T${'${d.hour}'.padLeft(2, '0')}:00';

Map<String, Object?> _est(TaxEstimate r) => {
  'year': r.year,
  'income': r.income,
  'autoRelief': r.autoRelief,
  'used': r.used,
  'deductible': r.deductible,
  'usedSub': r.usedSub,
  'claimedTotal': r.claimedTotal,
  'chargeable': r.chargeable,
  'netIncome': r.netIncome,
  'gross': r.gross,
  'usedStandardRate': r.usedStandardRate,
  'rebate': r.rebate,
  'reduction': r.reduction,
  'zakat': r.zakat,
  'payable': r.payable,
  'overallCap': r.overallCap,
  'overallCapRoom': r.overallCapRoom,
  'overallCapHit': r.overallCapHit,
  'pcb': r.pcb,
  'balance': r.balance,
  'savedByClaims': r.savedByClaims,
  'marginal': r.marginal,
  'opportunities': [
    for (final o in r.opportunities)
      {'id': o.id, 'label': o.label, 'room': o.room, 'saving': o.saving},
  ],
};

double _d(Object? v) => v == null ? 0 : (v as num).toDouble();

TaxInput _input(Map e) => TaxInput(
  year: e['year'] as int,
  income: _d(e['income']),
  spouse: e['spouse'] == true,
  children: _d(e['children']),
  childrenPre: _d(e['childrenPre']),
  childrenTertiary: _d(e['childrenTertiary']),
  disabledChildren: _d(e['disabledChildren']),
  disabledSelf: e['disabledSelf'] == true,
  disabledSpouse: e['disabledSpouse'] == true,
  epfPaid: _d(e['epfPaid']),
  pcb: _d(e['pcb']),
  zakat: _d(e['zakat']),
  claims: [
    for (final c in (e['claims'] as List?) ?? const [])
      (
        relief: c['relief'] as String,
        sub: c['sub'] as String,
        amount: _d(c['amount']),
      ),
  ],
);

Map<String, Object?> _packState(TaxRules r, Map g) {
  final out = <String, Object?>{
    'code': r.packCode,
    'ok': r.ok,
    'problems': r.problems,
    'mode': r.mode,
    'currency': r.currency,
    'terms': r.terms,
    'country': r.country,
    'overallCap': r.overallCap,
    'withholding': r.withholdingMode,
    'zakat': r.zakatMode,
    'fiscal': r.fiscal,
    'yearMin': r.yearMin,
    'yearMax': r.yearMax,
    'tableLabel': r.tableLabel,
    'catalog': [
      for (final c in r.catalog)
        {
          'id': c.id,
          'code': c.code,
          'label': c.label,
          'hint': c.hint,
          'common': c.common,
          'auto': c.auto,
          'employeeEpf': c.employeeEpf,
          'pct': c.pctOfIncomeCap,
          'mult': c.deductionMultiplier,
          'counts': c.countsTowardOverallCap,
          'perUnit': c.perUnit,
          'keywords': c.keywords?.pattern,
          'subs': [
            for (final s in c.subs)
              {'id': s.id, 'label': s.label, 'keywords': s.keywords?.pattern},
          ],
        },
    ],
    'years': <String, Object?>{},
    'dates': [
      for (final d in g['dates'] as List)
        () {
          final s = d['d'] as String;
          final at = DateTime.parse('${s}T10:00:00');
          return {
            'd': s,
            'toYear': r.dateToYear(s, -1),
            'defaultYear': r.defaultYear(at),
            'maxYear': r.maxYear(at),
            'inYear': [
              for (final y in [2024, 2025, 2026, 2027, 2028])
                if (r.dateInYear(s, y)) y,
            ],
            'monthInYear': [
              for (final y in [2024, 2025, 2026, 2027, 2028])
                if (r.monthInYear(s.substring(0, 7), y)) y,
            ],
          };
        }(),
    ],
  };
  if (!r.ok) return out;
  for (final y in [2024, 2025, 2026, 2027, 2028]) {
    final t = r.incomeTaxFor(y);
    final f = r.filingFor(y);
    (out['years'] as Map)['$y'] = {
      'label': r.yearLabel(y),
      'basis': r.basisPeriodNote(y),
      'reliefs': [
        for (final x in r.reliefsFor(y))
          {
            'id': x.id,
            'cap': x.cap,
            'subs': [
              for (final s in x.subs) [s.id, s.cap],
            ],
          },
      ],
      'auto': r.autoAmounts(y),
      'tax': {
        'bands': [
          for (final (u, rate) in t.bands) [u, rate],
        ],
        'standardBands': t.standardBands == null
            ? null
            : [
                for (final (u, rate) in t.standardBands!) [u, rate],
              ],
        'rebate': t.rebate,
        'rebateLimit': t.rebateLimit,
        'reduction': t.reduction == null
            ? null
            : {'pct': t.reduction!.pct, 'cap': t.reduction!.cap},
      },
      'filing': {
        'novCheck': _iso(f.novCheck),
        'finalCheck': _iso(f.finalCheck),
        'efilingOpens': _iso(f.efilingOpens),
        'deadline': _iso(f.deadline),
        'deadlineNote': f.deadlineNote,
        'keepYears': f.keepYears,
      },
    };
  }
  if (g['estimates'] != null) {
    out['estimates'] = [
      for (final e in g['estimates'] as List)
        {'in': e['in'], 'out': _est(r.estimate(_input(e['in'] as Map)))},
    ];
    out['payable'] = [
      for (final p in g['payable'] as List)
        () {
          final c = _d(p['c']);
          final x = r.payableFor(c, 300, 2026, c + 10000);
          return {
            'c': p['c'],
            'r': {
              'gross': x.gross,
              'progressiveGross': x.progressiveGross,
              'usedStandardRate': x.usedStandardRate,
              'rebate': x.rebate,
              'reduction': x.reduction,
              'zakat': x.zakat,
              'payable': x.payable,
            },
          };
        }(),
    ];
  }
  return out;
}

void main() {
  final g = jsonDecode(
    File('test/fixtures/tax_golden.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  for (final code in kTaxPackCodes) {
    test('$code pack matches the web', () {
      final want = g['packs'][code] as Map;
      final got = _packState(TaxRules.builtIn(code), want);
      for (final k in want.keys) {
        expect(_norm(got[k]), _norm(want[k]), reason: '$code.$k');
      }
    });
  }

  test('keyword matching (Malaysia) matches the web', () {
    final r = TaxRules.builtIn('MYS');
    for (final s in g['suggest'] as List) {
      final y = s['y'] as int;
      final got = r.suggestRelief(s['c'], s['n'], y);
      expect(got, s['r'], reason: '${s['n']} $y');
      if (got != null) {
        expect(
          r.suggestSub(got, s['c'], s['n'], y),
          s['sub'],
          reason: '${s['n']}',
        );
      }
    }
  });

  test('custom rules: the same problems, and a good file loads', () {
    for (final c in g['rules'] as List) {
      final r = taxCheckRules(c['text']);
      expect(r.ok, c['ok'], reason: c['text'] as String);
      expect(
        [
          for (final p in r.problems)
            p.replaceFirst(RegExp(r"isn't valid JSON: .*"), "isn't valid JSON"),
        ],
        c['problems'],
        reason: c['text'] as String,
      );
    }
    final want = g['custom'] as Map;
    final checked = taxCheckRules((g['rules'] as List).last['text']);
    final rules = TaxRules.load(checked.data, custom: true, packCode: 'CUSTOM');
    final got = _packState(rules, want);
    for (final k in want.keys) {
      if (k == 'suggest') continue;
      expect(_norm(got[k]), _norm(want[k]), reason: 'custom.$k');
    }
    for (final s in want['suggest'] as List) {
      final id = rules.suggestRelief('', s['n'], 2026);
      expect(id, s['r'], reason: s['n'] as String);
      expect(
        id == null ? '' : rules.suggestSub(id, '', s['n'], 2026),
        s['sub'],
      );
    }
  });

  group('a vault', () {
    final s = g['state'] as Map;
    final rules = TaxRules.builtIn('MYS');
    final st = <String, dynamic>{
      'tax': jsonDecode(jsonEncode(s['coerced'])),
      'income': [
        for (final m in ['01', '02', '03'])
          {'month': '2026-$m', 'amount': m == '03' ? 6500 : 6000},
        {'month': '2025-11', 'amount': 5000},
        {'month': '2025-12', 'amount': 5000},
        for (var i = 1; i <= 12; i++)
          {'month': '2024-${'$i'.padLeft(2, '0')}', 'amount': 4000},
      ],
      'dailyExpenses': _expenses,
      'shariah': {
        'history': [
          {'date': '2026-04-01', 'amount': 300},
          {'date': '2025-04-01', 'amount': 200},
        ],
      },
    };
    List pend(int y, {bool ai = false}) => [
      for (final p in taxPendingExpenses(rules, st, y, aiOn: ai))
        {'id': p.entry['id'], 'relief': p.relief, 'ai': p.ai},
    ];

    test('pending, review, income, inputs, zakat', () {
      expect(_norm([pend(2025), pend(2026)]), _norm(s['pending']));
      expect(_norm(pend(2026, ai: true)), _norm(s['pendingAi']));
      expect(
        _norm([
          for (final y in [2025, 2026]) taxReviewItems(rules, st, y),
        ]),
        _norm(s['review']),
      );
      expect(
        _norm([
          for (final y in [2024, 2025, 2026, 2027])
            () {
              final i = taxIncomeFromEntries(rules, st, y);
              return {
                'annual': i.annual,
                'months': i.months,
                'projected': i.projected,
              };
            }(),
        ]),
        _norm(s['income']),
      );
      expect(
        _norm([
          for (final y in [2025, 2026]) taxZakatPaid(rules, st, y),
        ]),
        _norm(s['zakat']),
      );
      for (var i = 0; i < 2; i++) {
        final y = 2025 + i;
        final want = (s['summary'] as List)[i] as Map;
        final got = _est(taxSummary(rules, st, y));
        for (final k in got.keys) {
          expect(_norm(got[k]), _norm(want[k]), reason: '$y.$k');
        }
        final inp = taxInputs(rules, st, y);
        final w = (s['inputs'] as List)[i] as Map;
        expect(inp.input.income, _d(w['income']));
        expect(inp.incomeSource, w['incomeSource']);
        expect(inp.projected, w['projected']);
        expect(inp.months, w['months']);
        expect(inp.input.zakat, _d(w['zakat']));
      }
    });

    test('open years, delta, seasons and reminders', () {
      for (final n in s['nows'] as List) {
        final now = DateTime.parse(n['now'] as String);
        expect(taxOpenYears(rules, now), n['open'], reason: '${n['now']}');
        expect(_norm(taxDeltaItems(rules, st, now)), _norm(n['delta']));
        final season = taxSeasonDue(rules, st, now);
        expect(
          season == null
              ? null
              : {'kind': season.kind, 'year': season.year, 'key': season.key},
          n['season'],
          reason: '${n['now']}',
        );
        expect(
          [
            for (final r in taxNativeReminders(
              rules,
              st,
              now,
              vaultCurrency: 'MYR',
            ))
              {'at': _iso(r.at), 'title': r.title, 'body': r.body},
          ],
          n['reminders'],
          reason: '${n['now']}',
        );
      }
      final off = jsonDecode(jsonEncode(st)) as Map<String, dynamic>;
      off['tax']['enabled'] = false;
      final nows = [for (final n in s['nows'] as List) n['now'] as String];
      for (var i = 0; i < nows.length; i++) {
        expect(
          [
            for (final r in taxNativeReminders(
              rules,
              off,
              DateTime.parse(nows[i]),
              vaultCurrency: 'MYR',
            ))
              {'at': _iso(r.at), 'title': r.title, 'body': r.body},
          ],
          (s['remindersOff'] as List)[i],
          reason: nows[i],
        );
      }
    });
  });
}

Map<String, dynamic> _ex(
  String id,
  String date,
  String note,
  String cat,
  num amount,
  int createdAt, [
  String kind = 'expense',
]) => {
  'id': id,
  'date': date,
  'note': note,
  'category': cat,
  'amount': amount,
  'createdAt': createdAt,
  'kind': kind,
};

final _expenses = [
  _ex('e1', '2026-03-02', 'Klinik Dr Tan', 'Health', 80, 100),
  _ex('e2', '2026-05-09', 'MPH books', 'Shopping', 120, 200),
  _ex('e3', '2026-06-01', 'gym', 'Sports', 150, 5000),
  _ex('e4', '2026-06-02', 'nasi lemak', 'Food', 12, 5001),
  _ex('e5', '2026-07-02', 'iPhone', 'Shopping', 5000, 6000),
  _ex('e6', '2026-07-03', 'dental', 'Health', 300, 6001, 'debt'),
  _ex('e7', '2025-12-20', 'taska', 'Kids', 800, 50),
  _ex('e8', '2025-06-01', 'udemy course', '', 60, 40),
  _ex('e9', '2026-08-08', 'Kedai Rakyat', 'Shopping', 90, 7000),
  _ex('e10', '2026-08-09', 'skipme gym', 'Sports', 99, 7001),
];
