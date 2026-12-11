import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/investments.dart';
import 'package:duitful/data/retirement.dart';
import 'package:duitful/data/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the web app's Investments card, add form, Top up / Update value /
/// Dividend panels, edit dialog and Delete did
/// (tool/web_invest_golden.mjs).
final golden = jsonDecode(
  File('test/golden/entries/invest.json').readAsStringSync(),
) as Json;
final vaults = (golden['vaults'] as Json).cast<String, Json>();
final views = (golden['views'] as Json).cast<String, Json>();
List<Json> section(String k) => (golden[k] as List).cast<Json>();

final now = DateTime.fromMillisecondsSinceEpoch(1796864400000);
const today = '2026-12-10';

/// The vault as the web loaded it: `zakat: true` turns the zakat surface on.
Json vault(String name) {
  final st = jsonDecode(jsonEncode(vaults[name])) as Json;
  final zakat = st.remove('zakat') == true;
  st['shariah'] = {'zakatEnabled': zakat};
  return st;
}

Object? plain(Object? x) => jsonDecode(jsonEncode(x));
String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
Json holding(Json st, String id) => holdingOf(st, id)!;

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

/// "Valued 2026-12-01" reads "Valued 1 Dec 2026"; a unit price keeps its
/// four decimals.
String webMeta(String s) => s
    .replaceAllMapped(
      RegExp(r'^Valued (\d{4}-\d{2}-\d{2})$'),
      (m) => 'Valued ${investDay(m[1]!)}',
    )
    .replaceFirst('× RM 1.23', '× RM 1.2345');

/// A flat return reads 0.00% with no tone; a return that can't be worked
/// out says so (the web asked for 90 days the holding already had).
const flat = {'noDividends', 'three', 'four'};
const noAnswer = {'wipe'};

/// Adds the web saved a blank as 0, or ignored without a word.
const addRefused = {
  'balance-blank': {'balance': 'Enter its current value, or 0.'},
  'name-spaces': {'name': 'Enter a name.'},
  'units-zero-price': {'unitPrice': 'Enter the unit price, above 0.'},
  'units-blank': {
    'units': 'Enter how many units, above 0.',
    'unitPrice': 'Enter the unit price, above 0.',
  },
  'balance-negative': {'balance': 'Enter its current value, or 0.'},
  'balance-huge': {'balance': 'That’s too large. Up to 100,000,000.'},
};

InvestDraft draft(Json add) {
  final f = (add['f'] as Json).cast<String, String>();
  return InvestDraft(
    kind: add['kind'] == 'units' || f.containsKey('units')
        ? 'units'
        : 'balance',
    name: f['name'] ?? '',
    account: f['account'] ?? 'ASB',
    balance: f['balance'] ?? '',
    units: f['units'] ?? '',
    unitPrice: f['unitPrice'] ?? '',
    costBasis: f['costBasis'] ?? '',
  );
}

void main() {
  group('the card', () {
    for (final name in views.keys) {
      test(name, () {
        final v = views[name]!;
        final st = vault(name);
        final card = investCard(st, now, pro: false);
        expect(squash(card.total), squash(v['total'] as String));
        expect(
          card.networth?.let(squash),
          (v['networth'] as String?)?.let(squash),
        );
        // Nothing added yet: no "0 of 3 used".
        expect(card.freeCount, name == 'none' ? null : v['freeCount']);
        expect(
          card.dividendLine?.let(squash),
          (v['dividendLine'] as String?)?.let(squash),
        );
        expect(
          card.accounts == null
              ? null
              : [
                  for (final a in card.accounts!) [a.$1, a.$2, squash(a.$3)],
                ],
          v['accounts'] == null
              ? null
              : [
                  for (final a in v['accounts'] as List)
                    [for (final x in a as List) squash(x as String)],
                ],
        );
        final perf = v['perf'] as Json?;
        if (perf == null) {
          expect(card.perf, isNull);
        } else {
          final p = card.perf!;
          if (flat.contains(name)) {
            expect(perf['mwr'], '−0.00%');
            expect(p.mwr, '0.00%');
            expect(p.mwrTone, isNull);
          } else if (noAnswer.contains(name)) {
            expect(perf['mwrSub'], 'needs 90+ days of history');
            expect(p.mwr, '—');
            expect(p.mwrSub, 'can’t be worked out from these figures');
          } else {
            expect(p.mwr, perf['mwr']);
            expect(p.mwrTone, perf['mwrClass']);
            expect(p.mwrSub, perf['mwrSub']);
          }
          expect(p.yoc, perf['yoc']);
          expect(squash(p.yocSub), squash(perf['yocSub'] as String));
        }
        final rows = v['rows'] as List;
        expect(card.rows.map((r) => r.id), rows.map((r) => (r as Json)['id']));
        for (var i = 0; i < rows.length; i++) {
          final w = rows[i] as Json, r = card.rows[i];
          expect(r.name, w['name']);
          expect(r.account, w['account']);
          expect(r.zakat, w['zakat'] == 'Counted in your zakat base');
          expect(squash(r.value), squash(w['value'] as String));
          expect(r.meta.map(squash), [
            for (final m in w['meta'] as List) squash(webMeta(m as String)),
          ]);
          if (flat.contains(name)) {
            expect(w['ret'], 'Return −0.00%');
            expect(r.ret, 'Return 0.00%');
            expect(r.retTone, isNull);
            expect(r.retNote, kReturnNoteOk);
          } else if (noAnswer.contains(name)) {
            expect(r.ret, 'Return —');
            expect(r.retNote, kReturnNoteNone);
          } else {
            expect(r.ret, w['ret']);
            expect(r.retTone, w['retClass']);
            expect(r.retNote, w['retTitle']);
          }
          final actions = w['actions'] as List;
          expect(r.editLabel, actions[3]);
          expect(r.deleteLabel, actions[4]);
        }
      });
    }

    test('Pro has no free count', () {
      expect(investCard(vault('four'), now, pro: true).freeCount, isNull);
    });

    test('unit prices keep their decimals', () {
      expect(squash(unitPrice(1.2345)), 'RM 1.2345');
      expect(squash(unitPrice(9.12)), 'RM 9.12');
      expect(squash(unitPrice(2)), 'RM 2.00');
      expect(squash(unitPrice(1234.5)), 'RM 1,234.50');
    });
  });

  group('add a holding', () {
    for (final a in section('adds')) {
      final id = a['id'] as String;
      test(id, () {
        final st = vault(a['base'] as String);
        final before = (st['investments'] as List?)?.length ?? 0;
        var n = 0;
        final r = addInvestment(
          st,
          draft(a),
          () => '00000000-0000-4000-8000-0000000000${13 + n++}',
          pro: a['pro'] == true,
          now: now,
          createdAt: 1796864400000,
        );
        final refusedHere = addRefused[id];
        if (refusedHere != null) {
          expect(r, isA<InvestRefused>());
          expect((r as InvestRefused).errors, refusedHere);
          expect((st['investments'] as List?)?.length ?? 0, before);
          return;
        }
        if (a['paywall'] != null) {
          expect(r, isA<InvestGated>());
          expect((r as InvestGated).reason, a['paywall']);
          return;
        }
        expect(r, isA<InvestSaved>());
        expect((r as InvestSaved).toast, a['toast']);
        final web = (a['investments'] as List).last as Json;
        final mine = plain((st['investments'] as List).last) as Json;
        if (id == 'units-no-cost') {
          // What was paid, to the sen (the web kept 1823.9999999999998).
          expect(web['costBasis'], 1823.9999999999998);
          web['costBasis'] = 1824;
          (web['flows'] as List).first['amount'] = 1824;
        }
        expect(mine..remove('id'), web..remove('id'));
      });
    }
  });

  group('top up', () {
    for (final t in section('topups')) {
      test('${t['h']} ${t['amount']}', () {
        final st = vault(t['base'] as String);
        final amount = t['amount'] as String;
        final r = investTopUp(st, t['h'] as String, amount, now);
        if (amount == '-20000') {
          // The web booked the whole RM 20,000 out of a RM 12,000 holding.
          expect(
            squash(t['toast'] as String),
            'Withdrawal recorded: RM 20,000.00',
          );
          expect(r, isA<InvestActRefused>());
          expect(
            squash((r as InvestActRefused).error),
            'That’s more than it holds (RM 12,000.00).',
          );
          expect(
            plain(holding(st, 'h-asb')),
            vaults['mixed']!['investments'][0],
          );
          return;
        }
        if (t['toast'] == null) {
          expect(t['placeholder'], 'Enter an amount (negative to withdraw)');
          expect(r, isA<InvestActRefused>());
          expect(
            (r as InvestActRefused).error,
            'Enter an amount (negative to withdraw).',
          );
          return;
        }
        expect(squash((r as InvestActed).toast), squash(t['toast'] as String));
        expect(plain(holding(st, t['h'] as String)), t['holding']);
      });
    }

    test('a withdrawal of everything is fine', () {
      final st = vault('mixed');
      final r = investTopUp(st, 'h-asb', '-12000', now);
      expect(r, isA<InvestActed>());
      expect(holding(st, 'h-asb')['balance'], 0);
    });
  });

  group('update value', () {
    for (final t in section('revalues')) {
      test('${t['h']} ${t['value']}', () {
        final st = vault(t['base'] as String);
        final h = holding(st, t['h'] as String);
        expect(investRevalueStart(h), (t['shown'] as Json)['value']);
        final r = investRevalue(
          st,
          t['h'] as String,
          t['value'] as String,
          now,
        );
        if (t['toast'] == null) {
          expect(r, isA<InvestActRefused>());
          expect((r as InvestActRefused).error, 'Enter its value, or 0.');
          return;
        }
        expect(squash((r as InvestActed).toast), squash(t['toast'] as String));
        expect(plain(holding(st, t['h'] as String)), t['holding']);
      });
    }

    test('a units holding asks for the price', () {
      final r = investRevalue(vault('mixed'), 'h-fund', '', now);
      expect((r as InvestActRefused).error, 'Enter the unit price, or 0.');
    });
  });

  group('dividend', () {
    for (final t in section('dividends')) {
      test('${t['h']} ${t['amount']} ${t['date']} ${t['reinvested']}', () {
        final st = vault(t['base'] as String);
        final id = t['h'] as String;
        final date = t['date'] as String;
        final r = investDividend(
          st,
          id,
          t['amount'] as String,
          date,
          t['reinvested'] as bool,
          now,
        );
        if (t['toast'] == null) {
          expect(t['placeholder'], 'Enter a positive amount');
          expect((r as InvestActRefused).error, 'Enter a positive amount.');
          return;
        }
        expect(squash((r as InvestActed).toast), squash(t['toast'] as String));
        final web = t['holding'] as Json;
        final mine = plain(holding(st, id)) as Json;
        if (t['reinvested'] == true && date.isNotEmpty && date != today) {
          // The web valued the holding on the dividend's past date, with
          // today's figure; the app values it today.
          final vals = (web['valuations'] as List).cast<Json>();
          final stamped = vals.firstWhere((v) => v['date'] == date);
          vals.remove(stamped);
          vals.add({'date': today, 'value': stamped['value']});
        }
        expect(mine, web);
      });
    }
  });

  group('edit', () {
    for (final t in section('edits')) {
      final f = (t['f'] as Json).cast<String, Object?>();
      test('${t['base']} ${t['h']} ${jsonEncode(f)}', () {
        final st = vault(t['base'] as String);
        final id = t['h'] as String;
        final d = InvestEditDraft.of(holding(st, id));
        final shown = (t['shown'] as Json)['fields'] as Json;
        expect(d.name, shown['name']);
        expect(d.account, shown['account']);
        if (d.units) {
          expect(d.unitCount, shown['units']);
          expect(d.unitPrice, shown['unitPrice']);
          expect(d.costBasis, shown['costBasis']);
        } else {
          expect(d.balance, shown['balance']);
        }
        if (shown.containsKey('zakatable')) {
          expect(d.zakatable, shown['zakatable']);
        }
        if (f['name'] != null) d.name = f['name'] as String;
        if (f['account'] != null) d.account = f['account'] as String;
        if (f['balance'] != null) d.balance = f['balance'] as String;
        if (f['units'] != null) d.unitCount = f['units'] as String;
        if (f['unitPrice'] != null) d.unitPrice = f['unitPrice'] as String;
        if (f['costBasis'] != null) d.costBasis = f['costBasis'] as String;
        if (f['zakatable'] != null) d.zakatable = f['zakatable'] as bool;
        final errors = editInvestment(st, id, d, now);
        // The web saved a blank as 0, and stayed open on a blank name with
        // no word.
        if (f['name'] == '  ') {
          expect(t['open'], true);
          expect(errors, {'name': 'Enter a name.'});
          return;
        }
        if (f['balance'] == '' || f['balance'] == '-1') {
          expect(errors, {'balance': 'Enter its current value, or 0.'});
          return;
        }
        if (f['costBasis'] == '') {
          expect(errors, {'costBasis': 'Enter what you paid in total, or 0.'});
          return;
        }
        expect(errors, isEmpty);
        expect(t['open'], false);
        final web = Map.of(t['holding'] as Json);
        expect(plain(holding(st, id)), web);
      });
    }
  });

  group('delete', () {
    for (final t in section('deletes')) {
      test('${t['base']} ${t['h']}', () {
        final st = vault(t['base'] as String);
        final before = plain(st['investments']);
        final gone = deleteInvestment(st, t['h'] as String)!;
        expect([for (final h in st['investments'] as List) h['id']], t['ids']);
        // No question first: the toast has Undo.
        expect(gone.toast, startsWith('Deleted '));
        gone.undo(st);
        expect(plain(st['investments']), before);
      });
    }
  });

  group('the return', () {
    test('young: under 90 days', () {
      final r = moneyWeightedReturn(holdingsOf(vault('young')), today);
      expect(r.young, isTrue);
      expect(r.pct, isNull);
    });
    test('wiped: no answer, and not "too young"', () {
      final r = moneyWeightedReturn(holdingsOf(vault('wipe')), today);
      expect(r.young, isFalse);
      expect(r.pct, isNull);
    });
    test('formats', () {
      expect(fmtReturnPct(-0.0001), '0.00%');
      expect(fmtReturnPct(3.0249), '+3.02%');
      expect(fmtReturnPct(-45.7), '−45.70%');
      expect(fmtReturnPct(null), '—');
      expect(returnTone(-0.0001), isNull);
    });
  });

  group('retirement plan', () {
    for (final t in section('plans')) {
      test(t['id'], () {
        final st = vault(t['base'] as String);
        if (t['plan'] != null) st['investPlan'] = plain(t['plan']);
        expect(investPlanOf(st).toJson(), t['stored']);
        final mine = investPlanSummary(st, now).toJson();
        final web = t['summary'] as Json;
        expect(mine.keys.toSet(), web.keys.toSet());
        for (final k in web.keys) {
          final w = web[k];
          if (w is num && w is! int) {
            expect(mine[k], closeTo(w, 1e-6), reason: k);
          } else {
            expect(mine[k], w, reason: k);
          }
        }
        final card = planCard(st, now);
        if (t['card'] != true) {
          expect(card, isNull);
          expect(
            '${kPlanOptin.title} ${kPlanOptin.body} ${kPlanOptin.action}',
            t['optin'],
          );
          return;
        }
        final w = t['shown'] as Json;
        expect(card!.pill?.let(squash), (w['pill'] as String?)?.let(squash));
        if (w['pill'] != null) {
          expect(card.pillOk, w['pillClass'] == 'ok');
        }
        expect(squash(card.coast), squash(w['coast'] as String));
        expect(squash(card.coastNote), squash(w['coastNote'] as String));
        expect(squash(card.target), squash(w['target'] as String));
        expect(squash(card.targetSub), squash(w['targetSub'] as String));
        expect(squash(card.current), squash(w['current'] as String));
        expect(squash(card.currentSub), squash(w['currentSub'] as String));
        expect(squash(card.projected), squash(w['projected'] as String));
        expect(squash(card.projectedSub), squash(w['projectedSub'] as String));
        expect(squash(card.line), squash(w['line'] as String));
      });
    }

    test('Stop planning keeps the answers', () {
      final st = vault('mixed');
      st['investPlan'] = {'enabled': true, 'targetMonthly': 5000};
      setPlanEnabled(st, false);
      expect(planCard(st, now), isNull);
      expect(investPlanOf(st).targetMonthly, 5000);
      setPlanEnabled(st, true);
      expect(planCard(st, now)!.target, isNot('—'));
    });
  });

  group('plan sheet', () {
    final edits = section('planEdits');
    for (var i = 0; i < edits.length; i++) {
      final t = edits[i];
      test('edit $i', () {
        final st = vault(t['base'] as String);
        setPlanEnabled(st, true);
        final more = t['moreOpen'] as List;
        expect(planMoreOpen(investPlanOf(st)), more[0]);
        final d = PlanDraft.of(investPlanOf(st));
        for (final s in (t['set'] as List).cast<List>()) {
          final v = s[1];
          switch (s[0]) {
            case 'invest-plan-current-age':
              d.currentAge = v as String;
            case 'invest-plan-retire-age':
              d.retireAge = v as String;
            case 'invest-plan-return':
              d.realReturn = v as String;
            case 'invest-plan-target-monthly':
              d.targetMonthly = v as String;
            case 'invest-plan-target-pot':
              d.targetPot = v as String;
            case 'invest-plan-contribution':
              d.monthlyContribution = v as String;
            case 'invest-plan-include-savings':
              d.includeSavings = v as bool;
          }
        }
        final errors = savePlan(st, d);
        if (i == 1) {
          // The web put back 30 for a blank age, and made 200 into 100 and
          // −30% into −10% without a word.
          expect(errors, {
            'currentAge': 'Enter a whole age from 10 to 100.',
            'retireAge': 'Enter a whole age from 10 to 100.',
            'realReturn': 'Enter a return from −10 to 20 (% a year).',
          });
          expect(investPlanOf(st).toJson(), (t['steps'] as List).first);
          return;
        }
        expect(errors, isEmpty);
        expect(investPlanOf(st).toJson(), (t['steps'] as List).last);
        expect(planMoreOpen(investPlanOf(st)), more[1]);
      });
    }

    test('retiring before today is refused', () {
      final d = PlanDraft.of(const InvestPlan())..retireAge = '25';
      expect(planDraftErrors(d), {
        'retireAge': 'Pick an age after your age now (30).',
      });
    });

    test('a typed minus return is fine', () {
      final st = vault('none');
      final d = PlanDraft.of(const InvestPlan())..realReturn = '−2';
      expect(savePlan(st, d), isEmpty);
      expect(investPlanOf(st).realReturn, -2);
    });
  });
}
