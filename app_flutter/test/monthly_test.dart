import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/glance.dart' show monthYearOf;
import 'package:duitful/data/js.dart';
import 'package:duitful/data/money_out.dart';
import 'package:duitful/data/monthly.dart';
import 'package:duitful/data/state.dart';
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
        final added = copyFromPrevious(st, month, idsFrom(before, changed));
        expect(st, equals({...before, ...changed}));
        expect(
          added == 0 ? copyPrevNothing(month) : copyPrevHint(month),
          c['hint'],
        );
      });
    }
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
