import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/js.dart';
import 'package:duitful/data/money_out.dart';
import 'package:duitful/data/upkeep.dart';
import 'package:duitful/data/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the web app's own Money out sheet did with each case
/// (tool/web_money_out_golden.mjs).
final golden = jsonDecode(
  File('test/golden/entries/money_out.json').readAsStringSync(),
) as Json;
const createdAt = 1796864400000; // 2026-12-10 09:00 in Kuala Lumpur
const today = '2026-12-10';
final nowMs = createdAt;

Json base(String which) => jsonCopy((golden['base'] as Json)[which]) as Json;

MoneyOutType typeOf(String t) =>
    MoneyOutType.values.firstWhere((x) => x.name == t);

void main() {
  final derived = golden['derived'] as Json;
  final rich = base('rich');

  group('each Save does what the web app does', () {
    for (final c in (golden['cases'] as List).cast<Json>()) {
      test(c['name'], () {
        final which = c['base'] == 'empty' ? 'empty' : 'rich';
        final st = base(which);
        final before = base(which);
        final type = typeOf(c['type']);
        final shown = c['shown'] as Json;

        // The sheet as it stands before Save.
        expect(moneyOutTitle(st), shown['title']);
        expect(type.submitLabel, shown['submit']);
        final category = (c['category'] ?? '') as String;
        final pool = c.containsKey('pool')
            ? c['pool'] as String
            : moneyOutSuggestPool(st, category);
        expect(pool, shown['pool'], reason: 'pool');
        final wallet = c.containsKey('wallet')
            ? c['wallet'] as String
            : moneyOutDefaultWallet(st);
        expect(wallet, shown['wallet'], reason: 'wallet');
        final date = c.containsKey('date') ? c['date'] as String : today;
        expect(date, shown['date']);
        final target = c.containsKey('target')
            ? c['target'] as String
            : moneyOutTargets(st, type).first.value;

        // The web's own id for the entry it added, if any.
        final beforeIds = {
          for (final e in before['dailyExpenses'] as List) (e as Map)['id'],
        };
        final added = [
          for (final e
              in ((c['changed'] as Json)['dailyExpenses'] ??
                      before['dailyExpenses'])
                  as List)
            if (!beforeIds.contains((e as Map)['id'])) e,
        ];

        final result = addMoneyOut(
          st,
          MoneyOutForm(
            type: type,
            amount: c['amount'] as String,
            date: date,
            target: target,
            category: category,
            card: (c['card'] ?? '') as String,
            wallet: wallet,
            pool: pool,
            note: (c['note'] ?? '') as String,
          ),
          id: added.isEmpty ? 'unused' : added.single['id'] as String,
          createdAt: createdAt,
          today: today,
        );

        // The keys Save changed, and nothing else.
        final changed = c['changed'] as Json;
        final after = {...before, ...changed};
        expect(st, equals(after));
        switch (result) {
          case MoneyOutSaved():
            expect(added, hasLength(1));
            expect(result.toast, c['toast']);
          case MoneyOutNeedFirst():
            expect(added, isEmpty);
            expect(result.message, c['toast']);
            expect([result.actionLabel], c['toastActions']);
          case MoneyOutRefused():
            expect(added, isEmpty);
            expect(c['toast'], isNull);
        }
      });
    }
  });

  group('what the sheet offers, as the web app', () {
    test('recent chips', () {
      final chips = moneyOutRecentChips(rich, nowMs);
      expect([
        for (final c in chips)
          {
            'amount': c.amount,
            'category': c.category,
            'note': c.note,
            'label': c.label,
            'shown': c.shown,
            'title': c.title,
          },
      ], derived['recentChips']);
      expect(chips.first.fill, '13');
      expect(chips[1].fill, '22.50');
    });

    List<Json> asJson(List<Choice> cs) => [
      for (final c in cs) {'value': c.value, 'text': c.text},
    ];

    test('categories, cards, wallets, pools', () {
      expect(moneyOutCategories(rich), derived['categories']);
      expect(asJson(moneyOutCards(rich)), derived['cards']);
      expect(asJson(moneyOutWallets(rich)), derived['wallets']);
      expect(moneyOutDefaultWallet(rich), derived['wallet']);
      expect(asJson(moneyOutPools(rich)), derived['pools']);
      expect(moneyOutTitle(rich), derived['title']);
    });

    test('the pool picked for a category', () {
      (derived['poolFor'] as Json).forEach((cat, want) {
        expect(moneyOutSuggestPool(rich, cat), want, reason: '"$cat"');
      });
    });

    test('debts and goals to pay into', () {
      expect(
        asJson(moneyOutTargets(rich, MoneyOutType.debt)),
        derived['debts'],
      );
      expect(moneyOutTargetLabel(MoneyOutType.debt), derived['debtLabel']);
      expect(
        asJson(moneyOutTargets(rich, MoneyOutType.saving)),
        derived['goals'],
      );
      expect(moneyOutTargetLabel(MoneyOutType.saving), derived['goalLabel']);
      final empty = base('empty');
      expect(
        asJson(moneyOutTargets(empty, MoneyOutType.debt)),
        derived['debtsEmpty'],
      );
      expect(
        asJson(moneyOutTargets(empty, MoneyOutType.saving)),
        derived['goalsEmpty'],
      );
    });

    test('an archived last wallet is not the default', () {
      final st = base('rich')..['walletLast'] = 'w-old';
      expect(moneyOutDefaultWallet(st), derived['walletArchivedLast']);
      // It is still offered while it is the one picked.
      expect(
        moneyOutWallets(st, 'w-old').map((c) => c.value),
        contains('w-old'),
      );
    });
  });

  group('render upkeep', () {
    for (final which in ['rich', 'empty']) {
      test('the Debt pool and this month\'s minimums ($which vault)', () {
        final st = jsonCopy((golden['unrendered'] as Json)[which]) as Json;
        final now = DateTime.fromMillisecondsSinceEpoch(createdAt);
        renderUpkeep(DuitfulState(st), now);
        final want = base(which);
        expect(st['budgetPools'], want['budgetPools']);
        expect(st['monthlyMinSums'], want['monthlyMinSums']);
        // Running it again changes nothing.
        renderUpkeep(DuitfulState(st), now);
        expect(st['budgetPools'], want['budgetPools']);
      });
    }

    test('a second Debt pool is dropped; a zero keeps an earlier figure', () {
      final st = base('rich');
      final pools = st['budgetPools'] as List;
      pools.add({...(pools.last as Map), 'name': 'Old debt'});
      final s = DuitfulState(st);
      final now = DateTime.fromMillisecondsSinceEpoch(createdAt);
      renderUpkeep(s, now);
      expect(
        (st['budgetPools'] as List).where(
          (p) => (p as Map)['system'] == 'debt',
        ),
        hasLength(1),
      );
      final before = s.monthlyMinSums['2026-12'];
      expect(before, greaterThan(0));
      st['debts'] = [];
      renderUpkeep(s, now);
      expect(s.monthlyMinSums['2026-12'], before);
    });
  });

  group('rules the golden file does not reach', () {
    test('details open for Pay debt / To savings unless there is one', () {
      expect(moneyOutOpensDetails(rich, MoneyOutType.expense), isFalse);
      expect(moneyOutOpensDetails(rich, MoneyOutType.debt), isTrue); // 3 debts
      expect(moneyOutOpensDetails(rich, MoneyOutType.saving), isTrue); // 2
      final one = base('rich')..['savings'] = [(rich['savings'] as List).first];
      expect(moneyOutOpensDetails(one, MoneyOutType.saving), isFalse);
      expect(moneyOutOpensDetails(base('empty'), MoneyOutType.debt), isTrue);
    });

    test('a pay-later plan is never "Paid with"', () {
      expect(
        moneyOutCards(rich).map((c) => c.value),
        isNot(contains('d-atome')),
      );
    });

    test('the More label names the wallet', () {
      expect(
        moneyOutMoreLabel(rich, open: false, wallet: 'w-tng'),
        "More details · Touch 'n Go",
      );
      expect(moneyOutMoreLabel(rich, open: false, wallet: ''), 'More details');
      expect(
        moneyOutMoreLabel(rich, open: true, wallet: 'w-tng'),
        'Hide details',
      );
    });

    test('an empty date is today; text amounts read like Number()', () {
      final st = base('empty');
      final r = addMoneyOut(
        st,
        const MoneyOutForm(
          type: MoneyOutType.expense,
          amount: ' 1e2 ',
          date: '',
        ),
        id: 'x',
        createdAt: createdAt,
        today: today,
      );
      expect(r, isA<MoneyOutSaved>());
      expect((r as MoneyOutSaved).entry['date'], today);
      expect(r.entry['amount'], 100);
      for (final bad in ['-1', 'abc', 'Infinity', '0x']) {
        expect(
          addMoneyOut(
            st,
            MoneyOutForm(type: MoneyOutType.expense, amount: bad, date: today),
            id: 'y',
            createdAt: createdAt,
            today: today,
          ),
          isA<MoneyOutRefused>(),
          reason: bad,
        );
      }
    });

    test('toFixed(2) takes the larger figure on an exact tie', () {
      expect(jsToFixed2(13), '13.00');
      expect(jsToFixed2(22.5), '22.50');
      expect(jsToFixed2(0.125), '0.13');
      expect(jsToFixed2(1.005), '1.00'); // 1.00499999… in binary
      expect(jsToFixed2(2.675), '2.67');
      expect(jsToFixed2(-0.375), '-0.38');
      expect(jsToFixed2(1.5), '1.50');
    });
  });

  test('categoryPicks: own categories by use, then the presets', () {
    final st = <String, Object?>{
      'dailyExpenses': [
        {'kind': 'expense', 'category': 'Kopi'},
        {'kind': 'expense', 'category': 'Kopi'},
        {'kind': 'expense', 'category': 'food'},
        {'kind': 'debt', 'category': 'Ignored'},
      ],
    };
    final picks = categoryPicks(st);
    expect(picks.take(2), ['Kopi', 'food']);
    expect(picks, isNot(contains('Food')));
    expect(picks, contains('Groceries'));
    expect(picks, isNot(contains('Ignored')));
    expect(categoryPicks(<String, Object?>{}), kCategoryPresets);
  });
}
