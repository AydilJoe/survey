// Milestones (lib/data/milestones.dart, lib/milestones) and Kira the debt
// pet (lib/data/debt_pet.dart, lib/debts/debt_pet_card.dart). Made-up
// entries only. Nothing shared ever carries an amount.
import 'package:duitful/data/debt_pet.dart';
import 'package:duitful/data/milestones.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/debts/debt_pet_card.dart';
import 'package:duitful/main.dart';
import 'package:duitful/milestones/milestone_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const today = '2026-12-11';

Json vault({double balance = 900, List<Json>? pays}) => {
  'guideSeen': true,
  'debts': [
    {
      'id': 'd1',
      'name': 'Card',
      'balance': balance,
      'apr': 18,
      'minPayment': 50,
      'dueDay': 13,
    },
  ],
  'dailyExpenses':
      pays ??
      [
        {
          'id': 'p1',
          'date': '2026-11-10',
          'amount': 1100,
          'kind': 'debt',
          'debtId': 'd1',
        },
      ],
};

void main() {
  group('milestones', () {
    test('the first check is quiet; later ones are celebrated', () {
      final st = vault();
      final first = checkMilestones(st, today);
      expect(first.fresh, isEmpty);
      expect(first.changed, isTrue);
      expect((st['milestones'] as Map)['paid-1k'], '');

      // Paying more crosses nothing new; a goal reached is new.
      st['savings'] = [
        {'id': 'g1', 'name': 'Trip', 'target': 100, 'current': 100},
      ];
      final next = checkMilestones(st, today);
      expect(next.fresh, ['goal-first']);
      expect((st['milestones'] as Map)['goal-first'], today);
      expect(checkMilestones(st, today).fresh, isEmpty);
    });

    test('paying off is recorded without its own sheet', () {
      final st = vault();
      checkMilestones(st, today);
      (st['debts'] as List).first['balance'] = 0;
      final r = checkMilestones(st, today);
      expect(r.fresh, isEmpty);
      expect(
        (st['milestones'] as Map).keys,
        containsAll(['first-payoff', 'debt-free']),
      );
    });

    test('streak milestones go when the streak is off', () {
      final st = vault()..['streak'] = {'enabled': false};
      expect(activeMilestones(st).any((m) => m.streak != null), isFalse);
    });

    test('shares never carry an amount', () {
      for (final m in kMilestones) {
        final s = milestoneSlide(m);
        for (final text in [
          milestoneShareText(m),
          milestoneShareTitle(m),
          s.kicker,
          s.big ?? '',
          s.line,
        ]) {
          expect(text, isNot(contains('RM')), reason: '${m.id}: $text');
          expect(
            text,
            isNot(matches(RegExp(r'\d,\d{3}'))),
            reason: '${m.id}: $text',
          );
        }
      }
      // The sheet on the person's own screen may name the figure.
      expect(milestoneTitle(milestoneById('paid-1k')!), contains('1,000'));
    });

    test('the Reports rows: earned, then the next two', () {
      final st = vault();
      checkMilestones(st, today);
      final rows = milestoneRows(st, today);
      expect(rows.where((r) => r.earned).map((r) => r.m.id), ['paid-1k']);
      expect(rows.where((r) => !r.earned).length, 2);
      expect(milestonesEarned(st), 1);
    });
  });

  group('the debt pet', () {
    test('grows by the share of debt cleared', () {
      // 1100 paid, 900 left: 55 %.
      final v = debtPetView(vault(), today)!;
      expect(v.pct, 55);
      expect(v.level, 3);
      expect(v.stage, 'Halfway hero');
      expect(debtPetView({'debts': []}, today), isNull);
    });

    test('reacts to today', () {
      // Due on the 13th, two days away, nothing paid this month.
      var v = debtPetView(vault(), today)!;
      expect(v.line, "Card is due in 2 days. Kira's keeping an eye on it.");
      expect(v.mood, 'happy');

      v = debtPetView(
        vault(
          pays: [
            {
              'id': 'p2',
              'date': today,
              'amount': 50,
              'kind': 'debt',
              'debtId': 'd1',
            },
          ],
        ),
        today,
      )!;
      expect(v.mood, 'proud');
      expect(v.line, 'A payment today. Kira grew a little.');

      v = debtPetView(vault(balance: 0), today)!;
      expect(v.debtFree, isTrue);
      expect(v.pct, 100);
      expect(v.level, 5);
      expect(v.mood, 'party');

      // Paid this month, nothing due: a quiet line, never worried.
      v = debtPetView(
        vault(
          pays: [
            {
              'id': 'p3',
              'date': '2026-12-01',
              'amount': 50,
              'kind': 'debt',
              'debtId': 'd1',
            },
          ],
        ),
        today,
      )!;
      expect(v.line, "Every payment this month is in. Kira's proud.");
      for (final d in [
        '2026-12-20',
        '2026-12-21',
        '2026-12-22',
        '2026-12-23',
      ]) {
        expect(debtPetView(vault(pays: []), d)!.mood, isNot('worried'));
      }
    });

    test('the shared slide is a percent only', () {
      final v = debtPetView(vault(), today)!;
      final s = petSlide(v);
      expect('${s.count}${s.suffix}', '55%');
      expect(petShareText(v), isNot(contains('RM')));
      expect(s.line, isNot(contains('900')));
    });
  });

  group('on screen', () {
    Future<void> open(
      WidgetTester tester,
      Json st, {
      bool water = true,
    }) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      final s = DuitfulState.coerce(st, now: DateTime(2026, 12, 11, 12));
      await tester.pumpWidget(
        DuitfulApp(
          vault: VaultController.unlocked(s)..kiraWater = water,
          now: DateTime(2026, 12, 11, 12),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the water off: Kira in the ring; Share plays the slide', (
      tester,
    ) async {
      await open(tester, vault(), water: false);
      await tester.tap(find.byKey(const Key('tab-debts')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('debt-pet')), findsOneWidget);
      expect(
        (tester.widget(find.byKey(const Key('debt-pet-stage'))) as Text).data,
        'Halfway hero',
      );
      await tester.tap(find.byKey(const Key('debt-pet-share')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 1500));
      expect(find.byKey(const Key('story-page')), findsOneWidget);
      expect(
        (tester.widget(find.byKey(const Key('story-figure'))) as Text).data,
        '55%',
      );
      await tester.tap(find.byKey(const Key('story-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('a new milestone gets its sheet, and Share plays it', (
      tester,
    ) async {
      milestoneSheets = true;
      addTearDown(() => milestoneSheets = false);
      final st = vault()..['milestones'] = <String, Object?>{};
      await open(tester, st);
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('milestone-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const Key('milestone-share')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 1500));
      expect(find.byKey(const Key('story-page')), findsOneWidget);
      expect(
        (tester.widget(find.byKey(const Key('story-figure'))) as Text).data,
        'Debt payoff milestone',
      );
      await tester.tap(find.byKey(const Key('story-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byKey(const Key('milestone-done')));
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('Reports lists the milestones', (tester) async {
      await open(tester, vault());
      await tester.tap(find.byKey(const Key('btn-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('menu-reports')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('milestones-card')), findsOneWidget);
      expect(find.byKey(const Key('milestone-share-paid-1k')), findsOneWidget);
    });
  });
}
