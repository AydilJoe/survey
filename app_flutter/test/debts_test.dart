import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/debts_view.dart';
import 'package:duitful/data/glance.dart' show toSen;
import 'package:duitful/data/monthly.dart' show jsToFixed;
import 'package:duitful/data/payoff.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/money.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the web app's own Debts tab showed (tool/web_debts_golden.mjs).
final golden = jsonDecode(
  File('test/golden/entries/debts.json').readAsStringSync(),
) as Json;
final views = (golden['views'] as Json).cast<String, Json>();
final now = DateTime(2026, 12, 10, 9);

String rm(double x) => formatRm(toSen(x));
String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// The golden collapses every space run (the web's non-breaking space in
/// "RM 1.00" included) into one plain space; compare the port's text the
/// same way.
Object? sq(Object? x) => switch (x) {
  String() => squash(x),
  Iterable() => [for (final e in x) sq(e)],
  _ => x,
};
void same(Object? actual, Object? matcher, {String? reason}) => expect(
  sq(actual),
  matcher is String ? squash(matcher) : matcher,
  reason: reason,
);

List<Json> debtsOf(Json st) => (st['debts'] as List).cast<Json>();

/// The web's words with the port's fixes applied (each is listed in
/// docs/flutter-progress.md, "Better than the web app").
String fixWindfall(String s) => s
    .replaceFirst(
      RegExp(r'^Saves RM 0\.00 interest · clears bill and frees (.*)/mo\.$'),
      'No interest saved · clears it and frees \u0000/mo.',
    )
    .replaceFirst(
      'Saves RM 0.00 interest — better used elsewhere.',
      'No interest to save — better used elsewhere.',
    );

void main() {
  for (final MapEntry(key: name, value: v) in views.entries) {
    group(name, () {
      final st = v['state'] as Json;

      test('the list rows', () {
        final rows = debtRows(st, now);
        final want = (v['rows'] as List).cast<Json>();
        same(rows.map((r) => r.id), want.map((r) => r['id']));
        for (var i = 0; i < rows.length; i++) {
          final r = rows[i];
          final w = want[i];
          final shown = squash(
            '${r.brand?.monogram ?? ''}${r.name}'
            '${r.dup == null ? '' : ' (${r.dup})'}',
          );
          same(shown, w['name'], reason: r.id);
          same(r.dup == null ? null : '(${r.dup})', w['dup']);
          same(r.balance, w['balance']);
          same(r.long, w['long']);
          same(r.balanceNote, w['balanceTitle']);
          final badge = w['badge'] as Json?;
          same(r.badge, badge?['text']);
          if (badge != null) same(r.islamic, badge['islamic']);
          final due = w['due'] as Json?;
          if (due == null) {
            same(r.due, isNull);
          } else if (due['cls'] == 'past') {
            // Fixed: a day that passed says so.
            same(r.due!.text, 'was ${due['text']}');
            same(r.due!.cls, 'past');
          } else {
            same(r.due!.text, due['text']);
            same(r.due!.cls, due['cls']);
          }
          same(r.setup, w['setup']);
          final meta = (w['meta'] as List?)?.cast<String>();
          if (meta == null) {
            same(r.meta, isNull);
          } else {
            final left = badge == null
                ? meta[0]
                : meta[0].substring((badge['text'] as String).length);
            // Fixed: a day that passed says so here too.
            final past = due != null && due['cls'] == 'past';
            same(
              r.meta,
              past
                  ? left.replaceFirst(
                      due['text'] as String,
                      'was ${due['text']}',
                    )
                  : left,
              reason: r.id,
            );
            same(r.metaRight, meta[1]);
          }
          final prog = w['progress'] as Json?;
          same(
            r.progress == null
                ? null
                : '${r.progress!.$1} of ${r.progress!.$2} payments made',
            prog?['title'],
          );
          final ibra = (w['ibra'] as List?)?.cast<String>();
          same(r.ibra == null ? null : [r.ibra!.$1, r.ibra!.$2], ibra);
          same(r.payLabel, w['pay']);
          same(r.moreLabel, w['more']);
        }
      });

      test('the summary', () {
        final s = debtsSummary(st);
        final w = v['summary'] as Json;
        same(s.total, w['total']);
        same(s.apr, w['apr']);
        same(s.bannerSub, w['bannerSub']);
        same(s.count == 0, w['cardHidden']);
        same(s.count == 0, w['payoffHidden']);
        same([
          ['totalInterest', s.totalInterestLabel],
        ], w['terms']);
        if (s.count == 0) {
          same(w['empty'], [
            '${kDebtsEmpty.title} ${kDebtsEmpty.body} ${kDebtsEmpty.action}',
          ]);
        }
      });

      for (final MapEntry(key: strat, value: wp)
          in (v['payoff'] as Json).cast<String, Json>().entries) {
        test('the payoff card: $strat', () {
          final p = payoffView(st, now, strategy: strat);
          same(p.months, wp['months']);
          same(p.interest, wp['interest']);
          same(p.stall, wp['stall']);
          final debts = debtsOf(st);
          if (debts.isEmpty) {
            // The web hides the whole card (its target line is stale).
            same(p.order, isEmpty);
            same(p.target, isNull);
            same(p.compare, isNull);
            return;
          }
          final unset = [
            for (final d in debts)
              if (numOf(d['balance']) > 0 && debtNeedsSetup(d)) d['name'],
          ];
          if (wp['monthsTitle'] == null) {
            same(p.monthsNote, isNull);
          } else if (unset.isEmpty) {
            same(p.monthsNote, wp['monthsTitle']);
          } else {
            // Fixed: the debt missing its monthly payment is named.
            same(p.monthsNote, startsWith('Finish setting up '));
            for (final n in unset) {
              same(p.monthsNote, contains('$n'));
            }
          }
          final wt = wp['target'] as Json?;
          if (wt == null) {
            same(p.target, isNull);
          } else {
            final bold = wt['bold'] as String?;
            final d = bold == null
                ? null
                : debts.firstWhere((x) => x['name'] == bold);
            var text = wt['text'] as String;
            if (d != null && debtNeedsSetup(d)) {
              text =
                  'Finish setting up $bold first: it has no monthly '
                  'payment yet.';
            } else if (d != null && strat == 'snowball') {
              // Fixed: the starting balance, not the one after the plan.
              text = text.replaceFirst(
                RegExp(r'first \(RM [\d,.]+\)'),
                'first (${rm(numOf(d['balance']))})',
              );
            } else if (d != null && strat == 'cfi') {
              final min = isIslamic(d)
                  ? islamicInstalment(d)
                  : numOf(d['minPayment']);
              text = text.replaceFirst(
                RegExp(r'\(index [\d.]+\)'),
                '(index ${jsToFixed(numOf(d['balance']) / min, 1)})',
              );
            }
            same(p.target?.text, text);
            same(p.target?.bold, bold);
          }
          same(p.compare, wp['compare']);
          final order = (wp['order'] as List).cast<Json>();
          same(
            [
              for (final o in p.order) [o.name, o.detail, o.eta],
            ],
            [
              for (final o in order) [o['name'], o['detail'], o['eta']],
            ],
          );
        });
      }
    });
  }

  group('what if I pay a lump sum', () {
    for (final w in (golden['windfall'] as List).cast<Json>()) {
      test('${w['view']} with ${w['lump']}', () {
        final st = views[w['view']]!['state'] as Json;
        final r = windfallView(st, numOf(w['lump']));
        if (w['hidden'] == true) {
          same(r, isNull);
          return;
        }
        same(r!.hint, w['hint']);
        final rows = (w['rows'] as List).cast<Json>();
        same(
          [
            for (final x in r.rows) [x.name, x.best, x.muted, x.detail],
          ],
          [
            for (final x in rows)
              [
                x['name'],
                x['best'],
                x['muted'],
                fixWindfall(x['detail'] as String).replaceFirst(
                  '\u0000',
                  RegExp(r'frees (.*)/mo\.$')
                          .firstMatch(x['detail'] as String)
                          ?.group(1) ??
                      '',
                ),
              ],
          ],
        );
      });
    }
  });

  group('better than the web app', () {
    Json vault(List<Json> debts, {List<Json> spends = const []}) => {
      'debts': debts,
      'dailyExpenses': spends,
      'extraMonthly': 0,
    };
    Json card(String id, int due) => {
      'id': id,
      'name': 'Card $id',
      'kind': 'standard',
      'balance': 1000,
      'apr': 18,
      'minPayment': 50,
      'dueDay': due,
    };

    test('a debt paid this month says so, before or after its day', () {
      final st = vault(
        [card('a', 1), card('b', 12), card('c', 25)],
        spends: [
          {
            'id': 'p1',
            'kind': 'debt',
            'debtId': 'a',
            'date': '2026-12-02',
            'amount': 50,
          },
          {
            'id': 'p2',
            'kind': 'debt',
            'debtId': 'b',
            'date': '2026-12-09',
            'amount': 50,
          },
          // Last month's payment doesn't count for December.
          {
            'id': 'p3',
            'kind': 'debt',
            'debtId': 'c',
            'date': '2026-11-25',
            'amount': 50,
          },
        ],
      );
      final due = {for (final r in debtRows(st, now)) r.id: r.due!.text};
      same(due, {
        'a': 'paid this month',
        'b': 'paid this month',
        'c': 'due 25th',
      });
    });

    test('a debt with no monthly payment is named as the reason', () {
      final st = vault([
        card('a', 5),
        {
          'id': 'p',
          'name': 'Phone plan',
          'kind': 'installment',
          'balance': 500,
          'installment': 0,
          'minPayment': 0,
        },
      ]);
      final p = payoffView(st, now);
      same(p.months, '∞');
      same(
        p.monthsNote,
        'Finish setting up Phone plan to see your debt-free date.',
      );
    });

    test('Snowball names the starting balance', () {
      final st = vault([
        card('a', 5),
        {...card('b', 6), 'balance': 300},
      ]);
      final p = payoffView(st, now, strategy: 'snowball');
      same(p.target!.text, contains('first (RM 300.00)'));
    });
  });
}
