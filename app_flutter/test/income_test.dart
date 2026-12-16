import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/income_entry.dart';
import 'package:duitful/data/js.dart';
import 'package:duitful/data/money_out.dart';
import 'package:duitful/data/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the web app's own Income sheet did with each case
/// (tool/web_money_out_golden.mjs), from the Money out base vaults.
final golden = jsonDecode(
  File('test/golden/entries/income.json').readAsStringSync(),
) as Json;
final bases =
    (jsonDecode(File('test/golden/entries/money_out.json').readAsStringSync())
            as Json)['base']
        as Json;
const today = '2026-12-10';
const thisMonth = '2026-12';

void main() {
  for (final c in (golden['cases'] as List).cast<Json>()) {
    test(c['name'], () {
      final which = c['base'] == 'empty' ? 'empty' : 'rich';
      final before = jsonCopy(bases[which]) as Json;
      final st = jsonCopy(bases[which]) as Json;
      final shown = c['shown'] as Json;
      final wallet = c.containsKey('wallet')
          ? c['wallet'] as String
          : moneyOutDefaultWallet(st);
      expect(wallet, shown['wallet']);
      final month = (c['month'] ?? thisMonth) as String;
      expect(month, shown['month']);

      final changed = c['changed'] as Json;
      final added = changed['income'] is List
          ? (changed['income'] as List).last as Map
          : null;
      final r = addIncome(
        st,
        IncomeForm(
          amount: c['amount'] as String,
          source: c['source'] as String,
          month: month,
          day: (c['day'] ?? '') as String,
          repeatNext: c['repeatNext'] == true,
          wallet: wallet,
        ),
        id: added == null ? 'unused' : added['id'] as String,
        today: today,
        selectedMonth: thisMonth,
      );
      expect(st, equals({...before, ...changed}));
      if (added == null) {
        expect(r, isA<IncomeRefused>());
        expect(c['toast'], isNull);
      } else {
        expect((r as IncomeSaved).toast, c['toast']);
      }
    });
  }

  test('what the browser itself refuses', () {
    final st = jsonCopy(bases['empty']) as Json;
    IncomeResult add(String amount, {String day = '', String src = 'Pay'}) =>
        addIncome(
          st,
          IncomeForm(amount: amount, source: src, month: thisMonth, day: day),
          id: 'x',
          today: today,
          selectedMonth: thisMonth,
        );
    expect((add('') as IncomeRefused).field, 'amount');
    expect((add('-1') as IncomeRefused).field, 'amount');
    expect((add('100000001') as IncomeRefused).field, 'amount');
    expect((add('5', src: '  ') as IncomeRefused).field, 'source');
    for (final d in ['0', '32', '1.5', 'x']) {
      expect((add('5', day: d) as IncomeRefused).field, 'day', reason: d);
    }
    expect(st['income'], isEmpty);
    final ok = add('5', day: '07') as IncomeSaved;
    expect(ok.entry['day'], 7);
    // A bad month falls back to the month on screen.
    final r = addIncome(
      st,
      const IncomeForm(amount: '1', source: 'A', month: '2026-13'),
      id: 'y',
      today: today,
      selectedMonth: thisMonth,
    ) as IncomeSaved;
    expect(r.entry['month'], thisMonth);
    // Today is logged once.
    expect((st['streak'] as Map)['activityDates'], [today]);
  });
}
