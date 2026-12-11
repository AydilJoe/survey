import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/js.dart';
import 'package:duitful/data/monthly.dart' show jsToFixed;
import 'package:duitful/data/reports.dart';
import 'package:duitful/data/search.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/upkeep.dart' show ensureDebtPool;
import 'package:flutter_test/flutter_test.dart';

/// What the web app's search sheet, Reports page, monthly recap and Home's
/// Top spending card showed (tool/web_entries_golden.mjs).
final golden = jsonDecode(
  File('test/golden/entries/reports.json').readAsStringSync(),
) as Json;
final vaults = (golden['vaults'] as Json).cast<String, Json>();
List<Json> section(String k) => (golden[k] as List).cast<Json>();

final now = DateTime.fromMillisecondsSinceEpoch(1796864400000);

Json vault(String name) => jsonDecode(jsonEncode(vaults[name])) as Json;
String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

Object? sq(Object? x) => switch (x) {
  String s => squash(s),
  List l => [for (final y in l) sq(y)],
  Map m => {for (final MapEntry(:key, :value) in m.entries) key: sq(value)},
  _ => x,
};

/// The busy vault as the web had it: coerceState adds the system Debt
/// pool, its limit the debts' minimum payments.
Json busy() {
  final st = vault('busy');
  ensureDebtPool(DuitfulState(st), now);
  return st;
}

String? orNull(String s) => s.isEmpty ? null : s;

// ----------------------------------------------------------------- search

List<Object?> sheetOf(SearchView v) => [
  if (v.empty.isNotEmpty) {'text': v.empty},
  for (final g in v.groups)
    {
      'head': g.title,
      'total': orNull(g.total),
      'rows': [
        for (final r in g.rows)
          {
            'main': r.main,
            'sub': orNull(r.sub),
            'amt': orNull(r.amount),
            'in': r.gain,
          },
      ],
    },
];

final _unbuilt = {
  for (final f in kSearchFeatures)
    if (f.target == null) f.title,
};

/// The web's sheet with the app's changes: features this app doesn't have
/// yet are left out (and so the Try suggestions for them), a debt payment
/// is named after its debt, and an entry with no words is "Others".
(List<Object?>, String) expectedSheet(Json st, Json c) {
  final groups = c['groups'] as Json;
  final found = [
    for (final x in (groups['entries'] as List).cast<Json>())
      (jsonDecode(jsonEncode(st['dailyExpenses'])) as List)
          .cast<Json>()
          .firstWhere((e) => e['id'] == x['id']),
  ];
  var dropped = 0;
  final out = <Object?>[];
  for (final g in (c['sheet'] as List).cast<Json>()) {
    if (!g.containsKey('head')) {
      out.add(g);
      continue;
    }
    final head = g['head'] as String;
    var rows = (g['rows'] as List).cast<Json>().toList();
    if (head == 'Try') {
      rows = [
        for (final r in rows)
          if (r['main'] == "This month's spending") r,
      ];
    }
    if (head == 'In the app') {
      // Five at most of the features this app has.
      rows = [
        for (final t in (groups['app'] as List).cast<String>())
          if (!_unbuilt.contains(t))
            {
              'main': t,
              'sub': kSearchFeatures.firstWhere((f) => f.title == t).where,
              'amt': null,
              'in': false,
            },
      ].take(kSearchGroupCap).toList();
    }
    if (head.startsWith('Entries')) {
      rows = [
        for (final (i, r) in rows.indexed)
          if (i < found.length && found[i]['kind'] == 'debt')
            debtRow(r, found[i])
          else if (r['main'] == 'Entry')
            {...r, 'main': 'Others'}
          else
            r,
      ];
    }
    if (rows.isNotEmpty) out.add({...g, 'rows': rows});
  }
  if (out.isEmpty) {
    out.add({
      'text':
          'Nothing for “${(c['q'] as String).trim()}”. Search looks through '
          'your entries, monthly items, debts, goals, pools and app settings.',
    });
  }
  for (final t in (groups['app'] as List).cast<String>()) {
    if (_unbuilt.contains(t)) dropped++;
  }
  final webStatus = c['status'] as String;
  final m = RegExp(r'^(\d+) results?$').firstMatch(webStatus);
  final n = m == null ? 0 : int.parse(m.group(1)!) - dropped;
  final status = m == null
      ? webStatus
      : n == 0
      ? 'No results'
      : n == 1
      ? '1 result'
      : '$n results';
  return (out, status);
}

/// The web's "Debt · Yesterday · PTPTN" row as the app says it.
Json debtRow(Json r, Json e) {
  final parts = (r['sub'] as String).split(' · ');
  final day = parts.first, debt = parts.last;
  final note = jsTruthy(e['note']) ? e['note'] as String : null;
  return {
    ...r,
    'main': note ?? debt,
    'sub': '$day · ${note == null ? 'Debt payment' : debt}',
  };
}

// ---------------------------------------------------------------- reports

ReportsFilter filterOf(Json c) => ReportsFilter(
  preset: (c['preset'] ?? 'thisMonth') as String,
  customStart: c['start'] as String?,
  customEnd: c['end'] as String?,
  kinds: c['kinds'] == null
      ? const {'expense', 'debt', 'saving'}
      : (c['kinds'] as List).cast<String>().toSet(),
  category: (c['category'] ?? '') as String,
);

String rgb(int argb) =>
    'rgb(${(argb >> 16) & 0xff}, ${(argb >> 8) & 0xff}, ${argb & 0xff})';

String pctOf(double h) => '${jsNumStr(jsNumber(jsToFixed(h * 100, 2)))}%';

/// Reports in the shape the web's page was read in.
Json reportsJson(ReportsView v) => {
  'range': v.range,
  'total': v.total,
  'avg': v.avg,
  'count': '${v.count}',
  'countSub': v.countSub,
  'biggest': v.biggest,
  'spendTotal': v.spendTotal.isEmpty
      ? null
      : "${v.spendTotal} (debt payments and savings aren't spending)",
  'pieEmpty': v.slices.isEmpty,
  'legend': [
    for (final s in v.slices)
      {
        'swatch': rgb(kChartColors[s.colour]),
        'name': s.name,
        'amount': s.amount,
        'pct': s.pct,
        'count': s.count,
      },
  ],
  'trendHint': v.trendHint,
  'trendDense': v.dense,
  'trend': [
    for (final b in v.trend)
      {
        'value': b.value,
        'height': pctOf(b.height),
        'label': b.label,
        'title': '${b.key} — ${b.total}',
      },
  ],
  'top': [
    for (final t in v.top) {'name': t.name, 'meta': t.meta, 'amount': t.amount},
  ],
  'categories': ['__all__', ...v.categories],
};

Json webReports(Json web) => {
  for (final k in [
    'range',
    'total',
    'avg',
    'count',
    'countSub',
    'biggest',
    'spendTotal',
    'pieEmpty',
    'legend',
    'trendHint',
    'trendDense',
    'trend',
    'top',
    'categories',
  ])
    k: web[k],
};

String? vsText(ReportsView v) {
  final vs = v.vs;
  if (vs == null) return null;
  return vs.change.isEmpty ? vs.text : '${vs.text} ${vs.change}';
}

void main() {
  group('Search (runSearch / renderSearch)', () {
    test('features are the web\'s, in its order', () {
      expect([
        for (final f in kSearchFeatures)
          {'title': f.title, 'where': f.where, 'kw': f.kw},
      ], golden['features']);
    });

    for (final c in section('search')) {
      final q = c['q'] as String, scope = c['scope'] as String;
      test('"$q" in $scope', () {
        final st = busy();
        final r = runSearch(st, q, scope);
        final g = c['groups'] as Json;
        expect(
          [for (final x in r.entries) x.id],
          [for (final x in (g['entries'] as List).cast<Json>()) x['id']],
        );
        for (final (i, x) in r.entries.indexed) {
          final web = (g['entries'] as List).cast<Json>()[i];
          if (x.entry['kind'] == 'debt') continue; // below
          expect(x.label, web['label'] == 'Entry' ? 'Others' : web['label']);
          expect(x.sub, web['sub']);
        }
        expect([
          for (final x in r.recurring) {'kind': x.kind, 'id': x.row['id']},
        ], g['recurring']);
        expect([for (final d in r.debts) d['id']], g['debts']);
        expect([
          for (final x in r.goals) {'type': x.type, 'id': x.item['id']},
        ], g['goals']);
        expect([for (final f in r.app) f.title], g['app']);

        final v = searchView(st, q, scope, now);
        final (sheet, status) = expectedSheet(st, c);
        expect(sq(sheetOf(v)), sq(sheet));
        expect(v.status, status);
      });
    }

    test('a debt payment is named after its debt', () {
      final r = runSearch(busy(), 'debt');
      expect(
        [for (final x in r.entries) (x.label, x.sub)],
        [('PTPTN', 'Debt payment'), ('Visa card', 'Debt payment')],
      );
      final st = busy();
      ((st['dailyExpenses'] as List).cast<Json>().firstWhere(
        (e) => e['id'] == 'e3',
      ))['note'] = 'Extra';
      final x = runSearch(st, 'ptptn').entries.single;
      expect((x.label, x.sub), ('Extra', 'PTPTN'));
    });

    test('recent searches: newest first, one of each, five at most', () {
      final st = <String, dynamic>{};
      for (final q in ['nasi', 'Visa', 'rent', 'NASI', 'a', 'b', 'c']) {
        rememberSearch(st, q);
      }
      expect(st['recentSearches'], ['c', 'b', 'a', 'NASI', 'rent']);
      rememberSearch(st, '   ');
      expect(st['recentSearches'], hasLength(5));
      rememberSearch(st, 'x' * 80);
      expect((st['recentSearches'] as List).first, hasLength(60));
      final v = searchView(st, '', 'all', now);
      expect(v.groups.first.title, 'Recent');
      expect(v.groups.first.clear, isTrue);
      forgetSearches(st);
      expect(searchView(st, '', 'all', now).groups.map((g) => g.title), [
        'Try',
      ]);
    });

    test('marking: the matched words, accents folded', () {
      expect(searchMark('Nasi lemak', ['lem']), [
        ('Nasi ', false),
        ('lem', true),
        ('ak', false),
      ]);
      expect(searchMark('Café latte', ['cafe']), [
        ('Café', true),
        (' latte', false),
      ]);
      expect(searchMark('Petrol', ['zzz']), [('Petrol', false)]);
    });

    test('the system Debt pool hides with no debts', () {
      final st = busy()..['debts'] = <Object?>[];
      expect(runSearch(st, 'debt').goals, isEmpty);
    });
  });

  group('Reports (renderReports)', () {
    for (final c in section('reports')) {
      final f = filterOf(c);
      final web = c['view'] as Json;
      test('${c['vault']} ${f.preset} ${c['start'] ?? ''}–${c['end'] ?? ''} '
          'kinds=${f.kinds.join(',')} cat=${f.category}', () {
        final st = vault(c['vault'] as String);
        final v = reportsView(st, f, now);
        final reversed =
            f.preset == 'custom' &&
            (c['start'] as String).compareTo(c['end'] as String) > 0;
        if (reversed) {
          // The web showed nothing for a range given backwards; the app
          // reads it forwards: 1–10 December, compared with the 10 days
          // before, as the web did for This month.
          final fwd = section('reports')[1]['view'] as Json;
          expect(sq(reportsJson(v)), sq(webReports(fwd)));
          expect(squash(vsText(v)!), squash((fwd['mom'] as Json)['text']));
          return;
        }
        final want = webReports(web);
        final mine = reportsJson(v);
        if (v.trend.isEmpty) {
          // The web drew a row of empty bars; the app says there's
          // nothing in the range.
          expect(
            (web['trend'] as List).every((b) => (b as Json)['height'] == '0%'),
            isTrue,
          );
          want['trend'] = <Object?>[];
        }
        expect(sq(mine), sq(want));
        // The note that the pie always shows spending: the web never
        // showed it; the app does when Expense is unticked.
        expect(web['kindNote'], isFalse);
        expect(v.kindNote, !f.kinds.contains('expense'));
        // The line under the headline: the same for a custom range;
        // the presets compare with the matching period (below).
        final mom = web['mom'] as Json?;
        if (f.preset == 'custom' || mom == null) {
          expect(
            vsText(v) == null ? null : squash(vsText(v)!),
            mom == null ? null : squash(mom['text'] as String),
          );
        }
      });
    }

    String? vs(ReportsFilter f) {
      final t = vsText(reportsView(vault('busy'), f, now));
      return t == null ? null : squash(t);
    }

    test('each preset compares with its matching period', () {
      const f = ReportsFilter();
      // The same days of last month, as the recap above it says.
      expect(
        vs(f),
        'vs the same days last month (Sun, 1 Nov – Tue, 10 Nov): '
        'RM 734.75 · ▲ 201%',
      );
      expect(
        vs(f.copyWith(preset: 'today')),
        'vs the day before (Yesterday): RM 200.00 · ▼ 71%',
      );
      expect(
        vs(f.copyWith(preset: 'thisWeek')),
        'vs the same days last week (Mon, 30 Nov – Thu, 3 Dec): '
        'RM 1,366.00 · ▼ 49%',
      );
      // The whole month before: October keeps its 1st.
      expect(
        vs(f.copyWith(preset: 'lastMonth')),
        'vs the month before (Thu, 1 Oct – Sat, 31 Oct): RM 165.00 · ▲ 578%',
      );
      expect(
        vs(f.copyWith(preset: 'last3Months')),
        'Nothing logged in the 3 months before (Wed, 1 Jul – Thu, 10 Sept) '
        'to compare with.',
      );
      expect(
        vs(f.copyWith(kinds: {'debt', 'saving'})),
        'vs the same days last month (Sun, 1 Nov – Tue, 10 Nov): '
        'RM 500.00 · ▬ 0%',
      );
      expect(
        vs(f.copyWith(category: 'Food')),
        'vs the same days last month (Sun, 1 Nov – Tue, 10 Nov): '
        'RM 22.40 · ▲ 37%',
      );
    });

    test('a big change says how many times, with the percentage behind', () {
      final v = reportsView(
        vault('busy'),
        const ReportsFilter(
          preset: 'custom',
          customStart: '2026-12-01',
          customEnd: '2026-12-02',
        ),
        now,
      );
      expect(v.vs!.change, '▲ 44×');
      expect(v.vs!.title, '4330% increase from prior period');
      expect(v.vs!.up, isTrue);
    });

    test('a category that went away stops filtering', () {
      final v = reportsView(
        vault('busy'),
        const ReportsFilter(category: 'Nope'),
        now,
      );
      expect(v.category, '');
      expect(v.count, 13);
    });

    test('Custom starts on this month so far', () {
      final f = const ReportsFilter().pick('custom', now);
      expect((f.customStart, f.customEnd), ('2026-12-01', '2026-12-10'));
      expect(f.pick('today', now).customStart, '2026-12-01');
    });

    test('compact amounts on a dense chart', () {
      expect(compactAmount(210.35), '210');
      expect(compactAmount(1200), '1.2k');
      expect(compactAmount(15000), '15k');
      expect(compactAmount(2500000), '2.5m');
      expect(compactAmount(1000), '1k');
    });
  });

  group('Monthly recap (recapFacts / recapTemplate)', () {
    for (final c in section('recap')) {
      test('${c['vault']} on ${c['today']}', () {
        final st = vault(c['vault'] as String);
        final f = recapFacts(st, c['today'] as String);
        final web = c['facts'] as Json?;
        if (web == null) {
          expect(f, isNull);
          return;
        }
        Json? move(RecapMove? m, String k) =>
            m == null ? null : {'name': m.name, k: m.delta};
        expect({
          'month': f!.month,
          'prev': f.prev,
          'full': f.full,
          'day': f.day,
          'spent': f.spent,
          'count': f.count,
          'prevSpent': f.prevSpent,
          'top': move(f.top, 'amount'),
          'rise': move(f.rise, 'delta'),
          'fall': move(f.fall, 'delta'),
          'poolsOver': f.poolsOver,
          'billsLeft': f.billsLeft,
        }, web);
        expect(f.title, c['title']);
        // Typographic apostrophes; and a category that both took and rose
        // the most is said once.
        var want = (c['text'] as String).replaceAll("'", '’');
        final top = web['top'] as Json?, rise = web['rise'] as Json?;
        if (top != null && rise != null && top['name'] == rise['name']) {
          want = want.replaceFirstMapped(
            RegExp(r'(\S+ took the most: [^.]+\.\d\d)\. \S+ rose the most, '),
            (m) => '${m[1]}, ',
          );
        }
        expect(squash(recapText(f)), squash(want));
      });
    }

    test('a category that took and rose the most is said once', () {
      final f = recapFacts(vault('busy'), '2026-12-10')!;
      expect(
        recapText(f),
        contains(
          'Entertainment took the most: RM 1,200.00, '
          'up RM 1,200.00.',
        ),
      );
      expect(recapText(f), isNot(contains('rose the most')));
    });
  });

  group('Home: Top spending (homeCatsData)', () {
    for (final c in section('homeCats')) {
      test(c['vault'] as String, () {
        final h = homeCats(vault(c['vault'] as String), now);
        if (c['shown'] != true) {
          expect(h, isNull);
          return;
        }
        expect(squash(h!.sub), squash(c['sub'] as String));
        expect(
          sq([
            for (final r in h.rows)
              {
                'name': r.name,
                'amount': r.amount,
                'width': '${jsNumStr(jsRound(r.share * 100))}%',
              },
          ]),
          sq(c['rows']),
        );
      });
    }
  });
}
