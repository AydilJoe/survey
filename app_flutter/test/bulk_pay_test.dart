import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/bulk_pay.dart';
import 'package:duitful/data/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the web app's "Pay this month's minimums" showed and booked
/// (tool/web_debts_golden.mjs).
final golden = jsonDecode(
  File('test/golden/entries/debts.json').readAsStringSync(),
) as Json;
final views = (golden['views'] as Json).cast<String, Json>();
final now = DateTime(2026, 12, 10, 9);
String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

DuitfulState vault(Json c) {
  final raw = jsonDecode(jsonEncode(views[c['base']]!['state'])) as Json;
  for (final p in (c['payments'] as List? ?? const [])) {
    (raw['dailyExpenses'] as List).add({
      'id': 'p-${p[0]}',
      'kind': 'debt',
      'debtId': p[0],
      'amount': p[1],
      'date': '2026-12-02',
      'note': '',
    });
  }
  return DuitfulState(raw);
}

void main() {
  for (final c in (golden['bulk'] as List).cast<Json>()) {
    test(c['id'], () {
      final s = vault(c);
      final shown = c['shown'] as Json;
      final rows = bulkPayRows(s.raw, now);
      final want = (shown['rows'] as List).cast<Json>();
      expect(rows.map((r) => r.id), want.map((r) => r['id']));
      final ticked = <String, String>{};
      for (final (i, r) in rows.indexed) {
        final w = want[i];
        expect(squash(r.name), w['name']);
        final noMin =
            w['label'] == '✓ already paid this month' &&
            numOf(
                  (s.raw['debts'] as List).cast<Json>().firstWhere(
                    (d) => d['id'] == r.id,
                  )['minPayment'],
                ) ==
                0;
        if (noMin) {
          // Fixed: no monthly payment set isn't "already paid".
          expect(r.label, 'No monthly payment set');
          expect(r.enabled, isTrue);
          expect(r.checked, isFalse);
          continue;
        }
        expect(squash(r.label), w['label']);
        expect(
          r.checked,
          (c['uncheck'] as List? ?? const []).contains(r.id)
              ? isTrue
              : w['checked'],
        );
        expect(r.enabled, !(w['disabled'] as bool));
        final typed = (c['amount'] as Json?)?[r.id] as String?;
        if (typed == null) expect(r.amount, w['amount']);
        if (w['checked'] == true) ticked[r.id] = typed ?? r.amount;
      }

      final changed = c['changed'] as Json;
      final total = bulkTotal(rows, ticked);
      if (c['id'] == 'over') {
        // Fixed: the total counts what is booked (the balance), not the
        // RM 9,000.00 typed.
        expect(squash(total), 'Total: RM 5,000.00 in 1 entry');
        expect(
          squash(bulkBalanceAfter(rows.single.balance, 9000)),
          'Balance after: RM 0.00',
        );
      } else if (shown['total'] != '') {
        expect(squash(total), shown['total']);
      }

      var n = 0;
      final r = bulkPay(s, now, ticked, '2026-12-10', () {
        final added = ((changed['dailyExpenses'] as List?) ?? const [])
            .cast<Json>()
            .where((e) => (e['id'] as String).startsWith('0000'))
            .toList();
        return added[n++]['id'] as String;
      }, createdAt: 1796864400000);
      if (changed.isEmpty) {
        expect(r.count, 0);
        expect(r.toast, c['toast']);
        return;
      }
      // Fixed: a confirm that paid something says so (the web was silent).
      expect(c['toast'], isNull);
      expect(r.toast, startsWith('Paid '));
      expect(s.raw['debts'], changed['debts']);
      final booked = (s.raw['dailyExpenses'] as List)
          .cast<Json>()
          .where((e) => (e['id'] as String).startsWith('0000'))
          .toList();
      final wantBooked = (changed['dailyExpenses'] as List)
          .cast<Json>()
          .where((e) => (e['id'] as String).startsWith('0000'))
          .toList();
      expect(booked, wantBooked);
      if (changed.containsKey('budgetPools')) {
        expect(s.raw['budgetPools'], changed['budgetPools']);
      }

      r.undo(s.raw);
      expect(jsonEncode(s.raw['debts']), jsonEncode(vault(c).raw['debts']));
      expect(
        (s.raw['dailyExpenses'] as List).length,
        (vault(c).raw['dailyExpenses'] as List).length,
      );
    });
  }

  test('one debt paid names it', () {
    final s = vault({'base': 'single'});
    final r = bulkPay(s, now, {'d-one': '200'}, '2026-12-10', () => 'x');
    expect(squash(r.toast), 'Paid Only card · RM 200.00');
  });

  test('a debt already at zero is "Paid off", not a ticked row', () {
    final s = vault({'base': 'single'});
    ((s.raw['debts'] as List).single as Json)['balance'] = 0;
    final r = bulkPayRows(s.raw, now).single;
    expect(r.label, 'Paid off');
    expect(r.enabled, isFalse);
    expect(r.checked, isFalse);
  });
}
