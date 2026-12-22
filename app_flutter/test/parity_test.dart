// The money maths must agree with the web app's to the sen. Each
// test/golden/<name>.input.json vault was run through the web app's own
// functions by tool/web_golden.mjs; <name>.web.json holds what they returned.
import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/glance.dart';
import 'package:duitful/data/ledger.dart';
import 'package:duitful/data/payoff.dart';
import 'package:duitful/data/state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final dir = Directory('test/golden');
  final inputs =
      dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.input.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  test('there are golden vaults to check', () {
    expect(inputs.length, greaterThanOrEqualTo(4));
  });

  for (final file in inputs) {
    final name = file.uri.pathSegments.last.replaceAll('.input.json', '');
    final input = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final web = jsonDecode(
      File(file.path.replaceAll('.input.json', '.web.json')).readAsStringSync(),
    ) as Map<String, dynamic>;
    final n = (input['now'] as List).cast<int>();
    final now = DateTime(n[0], n[1], n[2], n.length > 3 ? n[3] : 12);
    final s = DuitfulState.coerce(input['state'], now: now);

    group(name, () {
      test('hero figures', () {
        final h = HeroFigures.of(s, now);
        final w = web['hero'] as Map<String, dynamic>;
        expect(h.income, closeTo(w['income'], 1e-9));
        expect(h.bills, closeTo(w['bills'], 1e-9));
        expect(h.minSum, closeTo(w['minSum'], 1e-9));
        expect(h.debtCharge, closeTo(w['debtCharge'], 1e-9));
        expect(h.cashSpend, closeTo(w['cashSpend'], 1e-9));
        expect(h.cashSavings, closeTo(w['cashSavings'], 1e-9));
        expect(h.cardCharged, closeTo(w['cardCharged'], 1e-9));
        expect(h.carryOver, closeTo(w['carryOver'], 1e-9));
        expect(h.totalOut, closeTo(w['totalOut'], 1e-9));
        expect(h.net, closeTo(w['net'], 1e-9));
        expect(h.daysLeft, w['daysLeft']);
        // What the hero prints, to the sen.
        expect(
          HomeGlance.fromState(s, now).balanceSen,
          ((w['net'] as num) * 100).round(),
        );
      });

      test('debt totals and wording', () {
        final t = debtTotals(s.debts);
        final w = web['debts'] as Map<String, dynamic>;
        expect(t.total, closeTo(w['total'], 1e-9));
        expect(t.weighted, closeTo(w['weighted'], 1e-9));
        expect(t.minSum, closeTo(w['minSum'], 1e-9));
        expect(portfolioVoice(s.debts), w['voice']);
      });

      test('upcoming', () {
        final prefs = input['state']['reminders'];
        final days = prefs is Map && prefs['daysAhead'] is num
            ? (prefs['daysAhead'] as num).toInt()
            : 3;
        List<Map<String, Object>> mine(int d) => [
          for (final u in upcomingReminders(s, now, daysAhead: d))
            {
              'kind': switch (u.kind) {
                UpcomingKind.bill => 'expense',
                UpcomingKind.debt => 'debt',
                UpcomingKind.income => 'income',
                UpcomingKind.split => 'split',
              },
              'id': u.id,
              'delta': u.delta,
            },
        ];
        // Better than the web app: a debt paid this month, or with nothing
        // left on it, is not coming up.
        bool shown(Map u) =>
            u['kind'] != 'debt' ||
            debtStillDue(
              s.raw,
              s.debts.firstWhere((d) => d['id'] == u['id']),
              monthIso(now),
            );
        expect(mine(days), [
          for (final u in (web['upcoming'] as List).cast<Map>().where(shown))
            {'kind': u['kind'], 'id': u['id'], 'delta': u['delta']},
        ]);
        expect(mine(31), [
          for (final u in (web['upcoming31'] as List).cast<Map>().where(shown))
            {'kind': u['kind'], 'id': u['id'], 'delta': u['delta']},
        ]);
      });

      for (final strat in payoffStrategies) {
        test('payoff · $strat', () {
          final r = simulatePayoff(s.debts, s.extraMonthly, strat);
          final w = (web['payoff'] as Map)[strat] as Map<String, dynamic>;
          expect(r.months, w['months']);
          expect(r.infeasible, w['infeasible']);
          expect(r.totalInterest, closeTo(w['totalInterest'], 1e-6));
          expect([for (final o in r.order) o.id], w['order']);
          expect(r.targetId, w['target']);
        });
      }
    });
  }
}
