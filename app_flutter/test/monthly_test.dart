import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/glance.dart' show monthYearOf;
import 'package:duitful/data/js.dart';
import 'package:duitful/data/money_out.dart';
import 'package:duitful/data/monthly.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/wallets.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the web app's own Monthly tab did (tool/web_monthly_golden.mjs).
final golden = jsonDecode(
  File('test/golden/entries/monthly.json').readAsStringSync(),
) as Json;
final bases = golden['base'] as Json;
final now = DateTime(2026, 12, 10, 9);
const today = '2026-12-10';
const thisMonth = '2026-12';

List<Json> cases(String k) => (golden[k] as List).cast<Json>();

Json base(Json c) =>
    jsonCopy(bases[c['base'] == 'empty' ? 'empty' : 'rich']) as Json;

/// The ids the web app gave to rows it added, in the order it added them
/// (income first, then bills), so the port can hand out the same ones.
String Function() idsFrom(Json before, Json changed) {
  final ids = <String>[];
  for (final k in ['income', 'expenses']) {
    final had = {for (final x in (before[k] as List)) (x as Map)['id']};
    for (final x in (changed[k] as List? ?? const [])) {
      if (!had.contains((x as Map)['id'])) ids.add(x['id'] as String);
    }
  }
  var i = 0;
  return () => ids[i++];
}

/// The web's copy result with the fields the port keeps on purpose: each
/// added row gets its source row's repeat switch, pool, currency and wallet.
Json keptOnCopy(Json before, Json changed, String month) {
  final prev = shiftMonth(month, -1);
  final out = jsonCopy(changed) as Json;
  for (final k in FlowKind.values) {
    final had = {for (final x in (before[k.key] as List)) (x as Map)['id']};
    final rows = out[k.key];
    if (rows is! List) continue;
    for (final x in rows.cast<Json>()) {
      if (had.contains(x['id'])) continue;
      final from = (before[k.key] as List).cast<Json>().firstWhere(
        (y) => y['month'] == prev && y['name'] == x['name'],
      );
      x['repeatNext'] = from['repeatNext'] != false;
      if (from['fx'] != null) x['fx'] = jsonCopy(from['fx']);
      if (from['budgetPoolId'] != null) {
        x['budgetPoolId'] = from['budgetPoolId'];
        x['budgetPoolName'] = from['budgetPoolName'];
      }
      if (from['walletId'] != null) x['walletId'] = from['walletId'];
    }
  }
  return out;
}

FlowKind kindOf(Json c) =>
    c['kind'] == 'income' ? FlowKind.income : FlowKind.bill;

void main() {
  group('add a bill', () {
    for (final c in cases('bills')) {
      test(c['name'], () {
        final st = base(c);
        final before = base(c);
        final shown = c['shown'] as Json;
        final pool = c.containsKey('pool')
            ? c['pool'] as String
            : moneyOutSuggestPool(st, '');
        final wallet = c.containsKey('wallet')
            ? c['wallet'] as String
            : moneyOutDefaultWallet(st);
        expect(pool, shown['pool']);
        expect(wallet, shown['wallet']);
        expect(
          moneyOutShowsPools(st, MoneyOutType.expense),
          shown['poolShown'],
        );
        final month = (c['month'] ?? thisMonth) as String;
        expect(month, shown['month']);
        expect(flowAddLabel(FlowKind.bill, month, now), shown['submit']);
        final changed = c['changed'] as Json;
        final added = changed['expenses'] is List
            ? (changed['expenses'] as List).last as Map
            : null;
        final r = addBill(
          st,
          BillForm(
            name: c['item'] as String,
            amount: c['amount'] as String,
            month: month,
            day: (c['day'] ?? '') as String,
            repeatNext: c['repeatNext'] != false,
            pool: pool,
            wallet: wallet,
          ),
          id: added == null ? 'unused' : added['id'] as String,
          today: today,
          selectedMonth: thisMonth,
        );
        expect(st, equals({...before, ...changed}));
        if (added == null) {
          expect(r, isA<FlowRefused>());
          expect(c['toast'], isNull);
        } else {
          expect((r as FlowSaved).toast, c['toast']);
        }
      });
    }
  });

  group('edit', () {
    for (final c in cases('edits')) {
      test(c['name'], () {
        final st = base(c);
        final before = base(c);
        final k = kindOf(c);
        final id = c['id'] as String;
        final row = flowRow(st, k, id)!;
        final shown = c['shown'] as Json;
        final form = FlowEditForm.of(row);
        expect(k.editTitle, shown['title']);
        expect(form.name, shown['name']);
        expect(form.amount, shown['amount']);
        expect(form.month, shown['month']);
        expect(form.day, shown['day']);
        expect(form.repeatNext, shown['repeatNext']);
        if (k == FlowKind.bill) {
          final has = row['budgetPoolId'] != null;
          expect(
            'Budget pool: ${flowPoolLine(st, row)} ${has ? 'Change…' : 'Add'}',
            shown['poolLine'],
          );
        } else {
          expect(shown['poolLine'], isNull);
        }
        final hint = flowFxHint(row);
        expect(hint == null ? <String>[] : [hint], shown['fxHint']);

        final f = c['fields'] as Json;
        final r = editFlowRow(
          st,
          k,
          id,
          FlowEditForm(
            name: (f['name'] ?? form.name) as String,
            amount: (f['amount'] ?? form.amount) as String,
            month: (f['month'] ?? form.month) as String,
            day: (f['day'] ?? form.day) as String,
            repeatNext: (f['repeatNext'] ?? form.repeatNext) as bool,
            pool: f['pool'] as String?,
          ),
        );
        expect(st, equals({...before, ...c['changed'] as Json}));
        expect(r is FlowRefused, c['open'], reason: 'refused keeps it open');
      });
    }
  });

  group('delete', () {
    for (final c in cases('deletes')) {
      test(c['name'], () {
        final st = base(c);
        final before = base(c);
        final d = deleteFlowRow(st, kindOf(c), c['id'] as String)!;
        expect(st, equals({...before, ...c['changed'] as Json}));
        expect(d.toast, c['toast']);
        expect(c['actions'], ['Undo']);
        d.undo(st);
        expect(st, equals(before));
      });
    }
  });

  group('copy from the previous month', () {
    for (final c in cases('copies')) {
      test(c['name'], () {
        final st = base(c);
        final month = c['month'] as String;
        if (c['twice'] == true) {
          var n = 0;
          copyFromPrevious(st, month, () => 'first-${n++}');
        }
        final before = jsonCopy(st) as Json;
        final changed = c['changed'] as Json;
        final pending = copyPrevCount(st, month);
        final done = copyFromPrevious(st, month, idsFrom(before, changed));
        expect(done.count, pending);
        // The web's rows, plus what the port keeps on purpose: the repeat
        // switch, the pool, the currency and the wallet of the row copied.
        expect(st, equals({...before, ...keptOnCopy(before, changed, month)}));
        expect(
          done.count == 0 ? copyPrevNothing(month) : copyPrevHint(month),
          c['hint'],
        );
        done.undo(st);
        expect(st, equals(before));
      });
    }

    test('the toast counts what was copied and Undo takes it back', () {
      final st = base({'base': 'rich'});
      final before = jsonCopy(st) as Json;
      var n = 0;
      final done = copyFromPrevious(st, '2027-01', () => 'j${n++}');
      expect(done.count, greaterThan(1));
      expect(done.toast, 'Copied ${done.count} entries from December 2026.');
      expect(copyPrevCount(st, '2027-01'), 0);
      done.undo(st);
      expect(st, equals(before));
    });
  });

  group('a new month copies last month\'s repeating rows', () {
    for (final c in cases('recur')) {
      test(c['name'], () {
        final st = base(c)..['lastOpenedMonth'] = c['last'];
        final before = jsonCopy(st) as Json;
        final changed = c['changed'] as Json;
        final r = autoRecurFromLastMonth(st, now, idsFrom(before, changed));
        expect(st, equals({...before, ...changed}));
        expect(r.copied, c['copied']);
        expect(r.fromMonth, c['fromMonth']);
        expect(r.toast, c['toast']);
      });
    }
  });

  group('better than the web app', () {
    Json vault(String last) => {
      'lastOpenedMonth': last,
      'income': <dynamic>[
        {
          'id': 'sal',
          'name': 'Salary',
          'amount': 5000,
          'month': last,
          'day': 25,
          'repeatNext': true,
        },
      ],
      'expenses': <dynamic>[
        {
          'id': 'rent',
          'name': 'Rent',
          'amount': 1200,
          'month': last,
          'day': 1,
          'repeatNext': true,
          'budgetPoolId': 'p-house',
          'budgetPoolName': 'House',
        },
        {
          'id': 'once',
          'name': 'Repairs',
          'amount': 300,
          'month': last,
          'repeatNext': false,
        },
      ],
    };

    List<String> monthsOf(Json st, String name) => [
      for (final k in FlowKind.values)
        for (final x in (st[k.key] as List).cast<Json>())
          if (x['name'] == name) x['month'] as String,
    ];

    test('a month away still brings the rent: the gap is filled', () {
      // Last opened in October; November was never opened.
      final st = vault('2026-10');
      var n = 0;
      final r = autoRecurFromLastMonth(st, now, () => 'r${n++}');
      expect(monthsOf(st, 'Rent'), ['2026-10', '2026-11', '2026-12']);
      expect(monthsOf(st, 'Salary'), ['2026-10', '2026-11', '2026-12']);
      expect(monthsOf(st, 'Repairs'), ['2026-10']);
      expect(r.copied, 4);
      expect(r.into, ['2026-11', '2026-12']);
      expect(r.toast, 'Copied 4 entries into November 2026 and December 2026.');
      final dec = (st['expenses'] as List).cast<Json>().firstWhere(
        (x) => x['name'] == 'Rent' && x['month'] == '2026-12',
      );
      expect(dec['budgetPoolId'], 'p-house');
      expect(st['lastOpenedMonth'], '2026-12');
      // Never twice.
      expect(autoRecurFromLastMonth(st, now, () => 'again').copied, 0);
    });

    test('a long time away fills at most a year', () {
      final st = vault('2024-06');
      // Rows two years back don't reach; a year's months are filled from
      // the month before the first one, which is empty.
      final r = autoRecurFromLastMonth(st, now, () => 'x');
      expect(r.copied, 0);
      expect(r.toast, isNull);
      expect(st['lastOpenedMonth'], '2026-12');
    });

    test('a clock that went back copies only into this month', () {
      final st = vault('2026-11')..['lastOpenedMonth'] = '2027-03';
      var n = 0;
      final r = autoRecurFromLastMonth(st, now, () => 'c${n++}');
      expect(r.into, ['2026-12']);
      expect(r.toast, 'Copied 2 entries from November 2026.');
    });

    test('Copy from previous month keeps pool, repeat switch, currency', () {
      final st = vault('2026-11');
      (st['income'] as List).add({
        'id': 'fx',
        'name': 'Upwork',
        'amount': 420,
        'month': '2026-11',
        'fx': {'currency': 'USD', 'amount': 100, 'rate': 4.2},
      });
      var n = 0;
      final done = copyFromPrevious(st, '2026-12', () => 'k${n++}');
      expect(done.count, 4);
      Json copied(String name) => [
        for (final k in FlowKind.values)
          ...(st[k.key] as List).cast<Json>().where(
            (x) => x['name'] == name && x['month'] == '2026-12',
          ),
      ].single;
      expect(copied('Rent')['budgetPoolId'], 'p-house');
      expect(copied('Rent')['budgetPoolName'], 'House');
      expect(copied('Rent')['repeatNext'], true);
      // A one-off stays a one-off: it won't come back next month.
      expect(copied('Repairs')['repeatNext'], false);
      expect(copied('Upwork')['fx'], {
        'currency': 'USD',
        'amount': 100,
        'rate': 4.2,
      });
    });

    group('a repeating row keeps its wallet', () {
      Json walletVault(String last) {
        final st = vault(last);
        st['wallets'] = <dynamic>[
          for (final (id, name, archived) in const [
            ('w-bank', 'Maybank', false),
            ('w-tng', "Touch 'n Go", false),
            ('w-old', 'Closed bank', true),
          ])
            {
              'id': id,
              'name': name,
              'type': 'bank',
              'opening': 100,
              'openingDate': '2026-09-01',
              'archived': archived,
            },
        ];
        st['walletMoves'] = <dynamic>[];
        st['walletLast'] = 'w-tng';
        flowRow(st, FlowKind.income, 'sal')!['walletId'] = 'w-bank';
        flowRow(st, FlowKind.bill, 'rent')!['walletId'] = 'w-tng';
        return st;
      }

      Json rowIn(Json st, FlowKind k, String name, String month) =>
          (st[k.key] as List).cast<Json>().singleWhere(
            (x) => x['name'] == name && x['month'] == month,
          );
      double balance(Json st, String id, String day) =>
          walletBalance(st, walletById(st, id)!, day);

      test('into a new month: the salary lands on its pay day', () {
        final st = walletVault('2026-11');
        var n = 0;
        autoRecurFromLastMonth(st, now, () => 'n${n++}');
        final salary = rowIn(st, FlowKind.income, 'Salary', '2026-12');
        final rent = rowIn(st, FlowKind.bill, 'Rent', '2026-12');
        expect(salary['walletId'], 'w-bank');
        expect(rent['walletId'], 'w-tng');
        // Day 25: not in the wallet the day before, there on the day.
        expect(balance(st, 'w-bank', '2026-12-24'), 5100);
        expect(balance(st, 'w-bank', '2026-12-25'), 10100);
        // Rent, day 1, out of its wallet for both months.
        expect(balance(st, 'w-tng', '2026-12-10'), 100 - 2400);
        // A copy isn't a pick: the next new entry's default stays.
        expect(st['walletLast'], 'w-tng');
      });

      test('through a month the app was not opened in', () {
        final st = walletVault('2026-10');
        var n = 0;
        autoRecurFromLastMonth(st, now, () => 'n${n++}');
        for (final m in ['2026-11', '2026-12']) {
          expect(
            rowIn(st, FlowKind.income, 'Salary', m)['walletId'],
            'w-bank',
            reason: m,
          );
          expect(
            rowIn(st, FlowKind.bill, 'Rent', m)['walletId'],
            'w-tng',
            reason: m,
          );
        }
      });

      test('Copy from previous month, and Undo', () {
        final st = walletVault('2026-11');
        final before = jsonCopy(st) as Json;
        var n = 0;
        final done = copyFromPrevious(st, '2026-12', () => 'k${n++}');
        expect(
          rowIn(st, FlowKind.income, 'Salary', '2026-12')['walletId'],
          'w-bank',
        );
        expect(
          rowIn(st, FlowKind.bill, 'Rent', '2026-12')['walletId'],
          'w-tng',
        );
        done.undo(st);
        expect(st, equals(before));
      });

      test('not an archived wallet, nor one that is gone', () {
        final st = walletVault('2026-11');
        flowRow(st, FlowKind.income, 'sal')!['walletId'] = 'w-old';
        flowRow(st, FlowKind.bill, 'rent')!['walletId'] = 'w-gone';
        var n = 0;
        autoRecurFromLastMonth(st, now, () => 'n${n++}');
        expect(
          rowIn(st, FlowKind.income, 'Salary', '2026-12'),
          isNot(contains('walletId')),
        );
        expect(
          rowIn(st, FlowKind.bill, 'Rent', '2026-12'),
          isNot(contains('walletId')),
        );
      });

      test('a copy made before the fix stays as it is', () {
        final st = walletVault('2026-11');
        (st['income'] as List).add({
          'id': 'old-copy',
          'name': 'Salary',
          'amount': 5000,
          'month': '2026-12',
          'day': 25,
          'repeatNext': true,
        });
        st['lastOpenedMonth'] = '2026-12';
        final before = jsonCopy(st) as Json;
        autoRecurFromLastMonth(st, now, () => 'none');
        expect(st, equals(before));
        // Its next copy has no wallet either, until one is picked for it.
        var n = 0;
        autoRecurFromLastMonth(st, DateTime(2027, 1, 2), () => 'j${n++}');
        expect(
          rowIn(st, FlowKind.income, 'Salary', '2027-01'),
          isNot(contains('walletId')),
        );
        final row = flowRow(st, FlowKind.income, 'old-copy')!;
        editFlowRow(
          st,
          FlowKind.income,
          'old-copy',
          FlowEditForm.of(row).copyWith(wallet: 'w-bank'),
        );
        (st['income'] as List).removeWhere(
          (x) => (x as Map)['month'] == '2027-01',
        );
        copyFromPrevious(st, '2027-01', () => 'k${n++}');
        expect(
          rowIn(st, FlowKind.income, 'Salary', '2027-01')['walletId'],
          'w-bank',
        );
      });
    });

    test('an edited amount has the same cap as a new one', () {
      final st = vault('2026-12');
      final before = jsonCopy(st) as Json;
      final r = editFlowRow(
        st,
        FlowKind.bill,
        'rent',
        FlowEditForm.of(flowRow(st, FlowKind.bill, 'rent')!)
            .copyWith(amount: '100000001'),
      );
      expect(r, isA<FlowRefused>());
      expect((r as FlowRefused).field, 'amount');
      expect(r.message, 'That’s too large. Up to 100,000,000.');
      expect(st, equals(before));
    });
  });

  group('what the tab shows', () {
    final months = golden['months'] as Json;
    final st = bases['rich'] as Json;
    List<Json> rowsOf(FlowKind k, String m) => [
      for (final r in flowRows(st, k, m, now))
        {
          'id': r.id,
          'day': r.day,
          'dayClass': r.dayClass,
          'name': r.name,
          'paid': r.paidOn == null ? null : '✓ Paid',
          'paidTitle': r.paidOn == null ? null : 'Paid on ${r.paidOn}',
          'amount': r.amount,
          'fx': r.fx,
          'actions': k == FlowKind.income
              ? ['Edit', 'Delete']
              : ['Edit', 'Split this bill', 'Delete'],
        },
    ];
    Object listOf(FlowKind k, String m, Json s) {
      final rows = flowRows(s, k, m, now);
      if (rows.isEmpty) {
        return [
          {'empty': flowEmpty(k)},
        ];
      }
      return rowsOf(k, m);
    }

    for (final m in ['2026-12', '2026-11', '2027-01', '2026-10']) {
      test(m, () {
        final v = months[m] as Json;
        expect(monthYearOf(m), v['label']);
        final web = [
          for (final r in (v['income'] as List).cast<Json>())
            r.containsKey('name')
                ? {...r, 'name': (r['name'] as String).trim()}
                : r,
        ];
        expect(listOf(FlowKind.income, m, st), web);
        final bills = [
          for (final r in (v['bills'] as List).cast<Json>())
            r.containsKey('name')
                ? {...r, 'name': (r['name'] as String).trim()}
                : r,
        ];
        expect(listOf(FlowKind.bill, m, st), bills);
        expect(flowTotal(st, FlowKind.income, m), v['totalIncome']);
        expect(flowTotal(st, FlowKind.bill, m), v['totalBills']);
        expect(flowCanCopy(st, m), v['copyShown']);
        expect(flowCanCopy(st, m) ? copyPrevHint(m) : null, v['copyHint']);
        expect(flowAddLabel(FlowKind.income, m, now), v['addIncome']);
        expect(flowAddLabel(FlowKind.bill, m, now), v['addBill']);

        final cal = spendCalendar(st, m, now);
        expect(cal.totalText, v['calTotal']);
        expect(cal.offset, v['calOffset']);
        expect([
          for (final d in cal.days)
            {
              'date': d.date,
              'heat': d.heat == 0 ? '' : 'heat-${d.heat}',
              'today': d.today,
              'aria': d.semantics,
              'amt': d.compact,
            },
        ], v['calDays']);
        for (final e in (v['panels'] as Json).entries) {
          final p = calPanel(st, e.key, now);
          final w = e.value as Json;
          expect(p.title, w['title'], reason: e.key);
          expect(p.total, w['total'], reason: e.key);
          expect(
            [
              for (final r in p.rows) [r.$1, r.$2],
            ],
            w['rows'],
            reason: e.key,
          );
          expect(p.rows.isEmpty ? 'No entries on this day.' : null, w['empty']);
        }
      });
    }

    test('an empty vault', () {
      final e = bases['empty'] as Json;
      final v = months['empty'] as Json;
      expect(listOf(FlowKind.income, thisMonth, e), v['income']);
      expect(listOf(FlowKind.bill, thisMonth, e), v['bills']);
      expect(flowCanCopy(e, thisMonth), v['copyShown']);
      expect(spendCalendar(e, thisMonth, now).totalText, v['calTotal']);
    });
  });

  test('toFixed the way JavaScript rounds', () {
    expect(jsToFixed(1.25, 1), '1.3');
    expect(jsToFixed(1.35, 1), '1.4'); // 1.35 is a touch above in binary
    expect(jsToFixed(1.45, 1), '1.4'); // a touch below
    expect(jsToFixed(0.5, 0), '1');
    expect(jsToFixed(2.5, 0), '3');
    expect(jsToFixed(-2.5, 0), '-3');
    expect(jsToFixed(2.675, 2), '2.67');
    expect(jsToFixed(4.2, 4), '4.2000');
    expect(jsToFixed(0.03125, 4), '0.0313');
    expect(jsToFixed(12.0, 0), '12');
  });

  test('day titles in another year carry the year', () {
    expect(dayTitle('2025-11-28', now), 'Fri, 28 Nov 2025');
    expect(dayTitle('2026-12-09', now), 'Yesterday');
  });
}
