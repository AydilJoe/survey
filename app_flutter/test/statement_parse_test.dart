// The statement parser against the web's own app/statement.js, run over
// invented statements (tool/statement/gen_statement_golden.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/state.dart' show Json;
import 'package:duitful/statement/statement_match.dart';
import 'package:duitful/statement/statement_parse.dart';
import 'package:flutter_test/flutter_test.dart';

/// JSON with numbers as doubles and nulls dropped, so 45 == 45.0 and a
/// missing key == a null one.
Object? norm(Object? v) {
  if (v is num) return v.toDouble();
  if (v is Map) {
    return {
      for (final e in v.entries)
        if (e.value != null) '${e.key}': norm(e.value),
    };
  }
  if (v is List) return [for (final x in v) norm(x)];
  return v;
}

void same(Object? actual, Object? expected, String what) =>
    expect(norm(actual), norm(expected), reason: what);

Map<String, Object?> rowJson(StmtRow r) => r.toJson();

void main() {
  final golden = jsonDecode(
    File('test/fixtures/statement_golden.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final small = golden['small'] as Map<String, dynamic>;

  for (final c in (golden['cases'] as List).cast<Map<String, dynamic>>()) {
    test('statement ${c['name']}', () {
      final lines = <StmtLine>[];
      final pages = c['points'] as List;
      for (var i = 0; i < pages.length; i++) {
        final pts = [
          for (final p in pages[i] as List)
            StmtPoint(
              (p['x'] as num).toDouble(),
              (p['y'] as num).toDouble(),
              (p['w'] as num).toDouble(),
              p['s'] as String,
            ),
        ];
        lines.addAll(stmtLinesFromPoints(pts, i + 1, 2.5));
      }
      same(
        [
          for (final l in lines) {'page': l.page, 'y': l.y, 'text': l.text},
        ],
        c['lines'],
        'lines',
      );
      final parsed = parseStatement(lines);
      final gp = c['parsed'] as Map<String, dynamic>;
      ix(StmtRow r) => parsed.rows.indexOf(r);
      same(
        {
          'layout': parsed.layout,
          'bank': parsed.bank,
          'kind': parsed.kind,
          'provider': parsed.provider,
          'walletKind': parsed.walletKind,
          'headerKeywords': parsed.headerKeywords,
          'stmt': parsed.stmt?.toJson(),
          'scanned': parsed.scanned,
          'rows': [for (final r in parsed.rows) rowJson(r)],
          'sections': [
            for (final s in parsed.sections)
              {
                'opening': s.opening,
                'closing': s.closing,
                'totalDebit': s.totalDebit,
                'totalCredit': s.totalCredit,
                'rows': [for (final r in s.rows) ix(r)],
                'page': s.page,
              },
          ],
        },
        gp,
        'parsed',
      );
      final recon = reconcileStatement(parsed);
      same(
        {
          'status': recon.status,
          'problems': [
            for (final p in recon.problems)
              {
                'page': p.page,
                'what': p.what,
                'printed': p.printed,
                'found': p.found,
                if (p.row != null) 'row': ix(p.row!),
              },
          ],
          'bad': [for (final r in recon.badRows) ix(r)],
        },
        c['recon'],
        'recon',
      );
      final st = baseState();
      final items = statementItems(parsed, recon, st);
      same(
        [
          for (final it in items)
            {
              'id': it.id,
              'row': ix(it.row),
              'date': it.date,
              'payee': it.payee,
              'amount': it.amount,
              'kind': it.kind,
              'label': it.label,
              'category': it.category,
              'note': it.note,
              'dup': it.dup,
              'flagged': it.flagged,
              'debtId': it.debtId,
              'billId': it.billId,
              'billName': it.billName,
              'billPlanned': it.billPlanned,
              'autoMatched': it.autoMatched,
              'on': it.on,
            },
        ],
        c['items'],
        'items',
      );
      final subs = stmtSubscriptions(
        items,
        (st['dailyExpenses'] as List).cast<Json>(),
        (st['expenses'] as List).cast<Json>(),
        c['name'] == 'genericAccount' ? ['UTILITI CONTOH'] : [],
      );
      same(
        [
          for (final s in subs)
            {
              'key': s.key,
              'name': s.name,
              'amount': s.amount,
              'day': s.day,
              'date': s.date,
              'count': s.count,
              'ids': s.ids,
            },
        ],
        c['subs'],
        'subs',
      );
      final auto = stmtAutoMatchWallet(
        parsed,
        (st['wallets'] as List).cast<Json>(),
      );
      same(
        auto == null
            ? null
            : {'id': auto.id, 'bank': auto.bank, 'score': auto.score},
        c['auto'],
        'auto',
      );
      final toImport = [for (final it in items) it.copy()];
      for (final it in toImport) {
        if (it.dup && it.kind == 'spend') it.on = true;
      }
      var n = 0;
      final counts = importStatementItems(
        st,
        toImport,
        parsed.bank,
        'w2',
        newId: () => 'id${++n}',
        nowMs: DateTime.utc(2026, 10, 25, 4).millisecondsSinceEpoch,
      );
      rememberStatement(st, parsed, 'w2');
      same(
        {
          'spends': counts.spends,
          'incomes': counts.incomes,
          'debts': counts.debts,
          'bills': counts.bills,
        },
        c['counts'],
        'counts',
      );
      final after = c['after'] as Map<String, dynamic>;
      for (final k in after.keys) {
        same(st[k], after[k], 'after.$k');
      }
    });
  }

  group('a bill the statement copies into its month', () {
    Json paid(String? picked, {bool archived = false}) {
      final st = <String, dynamic>{
        'wallets': <dynamic>[
          {'id': 'w1', 'name': 'Maybank', 'archived': archived},
          {'id': 'w2', 'name': 'CIMB', 'archived': false},
        ],
        'expenses': <dynamic>[
          {
            'id': 'rent',
            'name': 'Rent',
            'amount': 1200,
            'month': '2026-11',
            'day': 1,
            'repeatNext': true,
            'walletId': 'w1',
          },
        ],
      };
      final item = StmtItem(
        id: 's1',
        row: StmtRow(
          date: '2026-12-01',
          desc: 'RENT',
          payee: 'Rent',
          amount: 1200,
          dir: 'out',
          page: 1,
        ),
        date: '2026-12-01',
        payee: 'Rent',
        amount: 1200,
        kind: 'bill',
        label: '',
        category: '',
        note: '',
        dup: false,
        flagged: false,
        debtId: '',
        billId: 'rent',
        billName: 'Rent',
        billPlanned: 1200,
        autoMatched: '',
        on: true,
      );
      importStatementItems(
        st,
        [item],
        'Bank',
        picked,
        newId: () => 'new',
        nowMs: 0,
      );
      return ((st['expenses'] as List).last as Map).cast<String, dynamic>();
    }

    test('keeps its wallet when the statement has none', () {
      expect(paid(null)['walletId'], 'w1');
      expect(paid(null, archived: true), isNot(contains('walletId')));
    });

    test("takes the statement's wallet when one was picked", () {
      expect(paid('w2')['walletId'], 'w2');
    });
  });

  test('statement small pieces', () {
    final pairs = (small['pairs'] as List).cast<List>();
    same(
      [for (final p in pairs) stmtNameMatch(p[0], p[1])],
      small['nameMatch'],
      'nameMatch',
    );
    same(
      [for (final p in pairs) stmtSimilar(p[0], p[1])],
      small['similar'],
      'similar',
    );
    final words = [
      for (final w in small['words'] as List)
        () {
          final b = (w['bbox'] ?? w) as Map;
          double d(Object? v) => v is num ? v.toDouble() : double.nan;
          return StmtWord(
            w['text'] as String,
            d(b['x0']),
            d(b['y0']),
            d(b['x1']),
            d(b['y1']),
          );
        }(),
    ];
    same(
      [
        for (final l in stmtLinesFromWords(words, 2, 1488))
          {'page': l.page, 'y': l.y, 'text': l.text},
      ],
      small['wordLines'],
      'wordLines',
    );
    for (final p in (small['subKeys'] as List).cast<List>()) {
      expect(stmtSubKey(p[0]), p[1], reason: 'subKey ${p[0]}');
    }
    for (final g in (small['guesses'] as List).cast<List>()) {
      expect(
        scanGuessCategory(g[0] as String, g[1] as String),
        g[2],
        reason: 'guess $g',
      );
    }
    final lastIn = small['lastIn'] as List;
    final lastOut = small['lastOut'] as List;
    for (var i = 0; i < lastIn.length; i++) {
      same(coerceStatementLast(lastIn[i]), lastOut[i], 'last $i');
    }
    final st = <String, dynamic>{
      'statementLast': coerceStatementLast(lastIn[0]),
    };
    for (final d in (small['due'] as List).cast<List>()) {
      same(statementDue(st, d[0] as String), d[1], 'due ${d[0]}');
    }
    final rem = statementNativeReminders(
      st,
      DateTime.fromMillisecondsSinceEpoch(
        DateTime.utc(2026, 10, 25, 4).millisecondsSinceEpoch,
      ),
    );
    same(
      [
        for (final r in rem)
          {
            'at': [r.at.year, r.at.month, r.at.day, r.at.hour],
            'title': r.title,
            'body': r.body,
          },
      ],
      small['reminders'],
      'reminders',
    );
    for (final s in (small['subsOff'] as List).cast<List>()) {
      same(coerceStmtSubsOff(s[0]), s[1], 'subsOff');
    }
    for (final s in (small['stmtDates'] as List).cast<List>()) {
      same(
        stmtFindStatementDate((s[0] as List).cast<String>())?.toJson(),
        s[1],
        'date ${s[0]}',
      );
    }
    same(
      stmtKeywordsIn(
        'Maybank Visa Platinum\nAmerican Express SAVINGS simpanan e-wallet master',
      ),
      small['headerKw'],
      'headerKw',
    );
  });
}

Json baseState() => jsonDecode(
  jsonEncode({
    'ownAccounts': ['ALI BIN ABU'],
    'dailyExpenses': [
      {
        'id': 'e1',
        'kind': 'expense',
        'date': '2026-10-03',
        'amount': 45.2,
        'category': 'Groceries',
        'note': 'Kedai runcit',
      },
      {
        'id': 'e2',
        'kind': 'expense',
        'date': '2026-09-09',
        'amount': 45,
        'category': 'Entertainment',
        'note': 'STREAMING CONTOH',
      },
      {
        'id': 'e3',
        'kind': 'expense',
        'date': '2026-08-09',
        'amount': 44,
        'category': 'Entertainment',
        'note': 'Streaming contoh',
      },
      {
        'id': 'e4',
        'kind': 'debt',
        'date': '2026-10-20',
        'amount': 420,
        'debtId': 'd2',
      },
      {
        'id': 'e5',
        'kind': 'expense',
        'date': '2026-09-14',
        'amount': 8.5,
        'category': 'Food',
        'note': 'Sarapan',
      },
      {
        'id': 'e6',
        'kind': 'expense',
        'date': '2026-08-14',
        'amount': 8.5,
        'category': 'Food',
        'note': 'Nasi lemak contoh',
      },
    ],
    'pendingTxns': [
      {
        'id': 'p1',
        'amount': 87.15,
        'createdAt': DateTime.utc(2026, 9, 17, 3).millisecondsSinceEpoch,
      },
      {
        'id': 'p2',
        'kind': 'income',
        'amount': 1.2,
        'createdAt': DateTime.utc(2026, 9, 11, 3).millisecondsSinceEpoch,
      },
    ],
    'income': [
      {
        'id': 'i1',
        'name': 'Salary',
        'amount': 3000,
        'month': '2026-10',
        'day': 1,
      },
    ],
    'debts': [
      {
        'id': 'd1',
        'name': 'EBANK BALANCE TRANSFER',
        'kind': 'installment',
        'balance': 2400,
        'installment': 400,
        'minPayment': 400,
        'dueDay': 21,
      },
      {
        'id': 'd2',
        'name': 'Contoh Finance Kereta',
        'kind': 'standard',
        'balance': 30000,
        'minPayment': 420,
        'dueDay': 20,
      },
      {
        'id': 'd3',
        'name': 'Rumah',
        'kind': 'islamic',
        'balance': 200000,
        'principal': 240000,
        'totalProfit': 120000,
        'tenureMonths': 360,
        'dueDay': 1,
      },
      {
        'id': 'd4',
        'name': 'Kad lama',
        'kind': 'standard',
        'balance': 0,
        'minPayment': 50,
        'dueDay': 5,
      },
    ],
    'expenses': [
      {
        'id': 'b1',
        'name': 'Utiliti Contoh',
        'amount': 118,
        'month': '2026-10',
        'day': 9,
        'repeatNext': true,
      },
      {
        'id': 'b2',
        'name': 'TNB',
        'amount': 230,
        'month': '2026-10',
        'day': 8,
        'repeatNext': true,
      },
      {
        'id': 'b3',
        'name': 'Internet',
        'amount': 129,
        'plannedAmount': 129,
        'month': '2026-09',
        'day': 24,
        'repeatNext': true,
      },
      {
        'id': 'b4',
        'name': 'Gym',
        'amount': 200,
        'month': '2026-09',
        'day': 24,
        'repeatNext': false,
      },
    ],
    'wallets': [
      {
        'id': 'w1',
        'name': 'Maybank Visa',
        'type': 'card',
        'provider': 'maybank',
      },
      {
        'id': 'w2',
        'name': 'Maybank Savings',
        'type': 'bank',
        'provider': 'maybank',
      },
      {'id': 'w3', 'name': 'Cash', 'type': 'cash'},
      {'id': 'w4', 'name': 'TNG', 'type': 'ewallet', 'provider': 'tng'},
      {'id': 'w5', 'name': 'CIMB card', 'type': 'bank'},
      {'id': 'w6', 'name': 'Public Bank Visa', 'type': 'card', 'provider': ''},
    ],
    'budgetPools': [
      {'id': 'pool-debt', 'name': 'Debt', 'system': 'debt'},
    ],
    'statementLast': [],
  }),
) as Json;
