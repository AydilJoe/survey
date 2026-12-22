// Kira in the water: what each number moves (lib/data/debt_water.dart), and
// the cards on Debts and Home. Made-up figures only.
import 'package:duitful/data/debt_water.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/debts/debt_water_card.dart';
import 'package:duitful/debts/water_scene.dart';
import 'package:duitful/kira/kira.dart';
import 'package:duitful/main.dart';
import 'package:duitful/money.dart';
import 'package:duitful/theme/theme.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

/// RM 10,000 at 12%, RM 650 a month; RM 5,200 in, RM 1,000 usual spending.
DuitfulState vault({
  double balance = 10000,
  double apr = 12,
  double min = 650,
  double extra = 0,
  double income = 5200,
  double bills = 2000,
  String? paidOn,
  List<Json>? debts,
}) => DuitfulState.coerce({
  'guideSeen': true,
  'extraMonthly': extra,
  'income': [
    if (income > 0)
      {'id': 'i1', 'name': 'Salary', 'amount': income, 'month': '2026-12'},
  ],
  'expenses': [
    {'id': 'b1', 'name': 'Rent', 'amount': bills, 'month': '2026-12'},
  ],
  'debts':
      debts ??
      [
        {
          'id': 'd1',
          'name': 'Card',
          'kind': 'standard',
          'balance': balance,
          'apr': apr,
          'minPayment': min,
        },
      ],
  'dailyExpenses': [
    for (final m in ['09', '10', '11'])
      {
        'id': 's$m',
        'date': '2026-$m-15',
        'amount': 1000,
        'kind': 'expense',
        'category': 'Food',
      },
    if (paidOn != null)
      {
        'id': 'p1',
        'date': paidOn,
        'amount': 500,
        'kind': 'debt',
        'debtId': 'd1',
      },
  ],
}, now: now);

DebtWaterView see(DuitfulState s) => debtWaterView(s, now);

void main() {
  group('the depth is money left each month', () {
    test('room to spare: the shallows', () {
      final v = see(vault());
      expect(v.state, WaterState.shallow);
      expect(v.level, closeTo(0.2015, 0.001));
      expect(v.drift, greaterThan(0));
    });

    test('covered but tight: swimming', () {
      final v = see(vault(bills: 3300));
      expect(v.state, WaterState.swim);
      expect(v.level, inInclusiveRange(0.42, 0.55));
    });

    test('short this month: treading water, with the amount', () {
      final v = see(vault(bills: 3700));
      expect(v.state, WaterState.tread);
      expect(v.level, inInclusiveRange(0.62, 0.76));
      expect(v.line, contains(formatRm(15000)));
      expect(v.mood, isNot('worried'));
    });

    test('paying extra with room left: killing it', () {
      final v = see(vault(extra: 400));
      expect(v.state, WaterState.killing);
      expect(v.kicking, isTrue);
      expect(v.line, contains(formatRm(115000)));
    });

    test('this month counts once it has gone past the usual', () {
      final s = vault();
      s.dailyExpenses.add({
        'id': 'x',
        'date': '2026-12-08',
        'amount': 2500,
        'kind': 'expense',
      });
      expect(waterSpending(s, '2026-12'), 2500);
      expect(see(s).level, greaterThan(see(vault()).level));
    });

    test('what went on a card or into savings is not spent twice', () {
      final s = vault();
      s.dailyExpenses.addAll([
        {
          'id': 'c',
          'date': '2026-12-08',
          'amount': 3000,
          'kind': 'expense',
          'cardDebtId': 'd1',
        },
        {'id': 'g', 'date': '2026-12-08', 'amount': 3000, 'kind': 'saving'},
      ]);
      expect(waterSpending(s, '2026-12'), 1000);
    });

    test('no income: says so, and only the debt decides', () {
      final v = see(vault(income: 0));
      expect(v.state, WaterState.swim);
      expect(v.line, contains('Add your income'));
    });

    test("last months' income stands in while this month has none", () {
      final s = vault(income: 0);
      s.income.addAll([
        {'id': 'a', 'amount': 4000, 'month': '2026-11'},
        {'id': 'b', 'amount': 6000, 'month': '2026-10'},
      ]);
      expect(waterIncome(s, '2026-12'), 5000);
    });
  });

  group('the current is payments against interest', () {
    test('growing: out to sea, high water, and what turns it', () {
      final v = see(vault(apr: 24, min: 150));
      expect(v.state, WaterState.deep);
      expect(v.drift, lessThan(0));
      expect(v.level, inInclusiveRange(0.74, 0.92));
      expect(v.mood, 'worried');
      expect(v.beachIn, isNull);
      // RM 200 of interest a month: RM 200 only holds it, RM 210 clears it.
      expect(waterTurn(vault(apr: 24, min: 150)), 60);
      expect(
        v.line,
        'Interest is adding more than you pay. '
        '${formatRm(6000)} more a month turns the current.',
      );
    });

    test('Islamic financing is never told "interest"', () {
      final v = see(
        vault(
          debts: [
            {
              'id': 'd1',
              'name': 'Financing',
              'kind': 'islamic',
              'balance': 12000,
              'principal': 12000,
              'totalProfit': 2400,
              'tenureMonths': 48,
              'minPayment': 300,
            },
          ],
        ),
      );
      expect(v.charge, isNot(contains('interest')));
    });
  });

  group('the beach is debt cleared', () {
    test('the same percent as the pet, and debt-free is ashore', () {
      final v = see(vault(balance: 500, min: 100, paidOn: '2026-12-01'));
      expect(v.cleared, 50);
      final free = see(vault(balance: 0, paidOn: '2026-12-01'));
      expect(free.state, WaterState.beach);
      expect(free.cleared, 100);
      expect(free.mood, 'party');
      expect(free.owes, isFalse);
    });

    test('no debts: dry land', () {
      expect(see(vault(debts: [])).state, WaterState.dry);
    });

    test('a payment today', () {
      expect(see(vault(paidOn: '2026-12-10')).paidToday, isTrue);
      expect(see(vault(paidOn: '2026-12-10')).mood, 'proud');
      expect(see(vault(paidOn: '2026-12-09')).paidToday, isFalse);
    });
  });

  group('mist, never a guess', () {
    test('no monthly payment', () {
      final v = see(vault(min: 0));
      expect(v.state, WaterState.setup);
      expect(v.mist, isTrue);
    });

    test('no payment logged for over 35 days, never higher water', () {
      expect(see(vault(paidOn: '2026-11-05')).state, WaterState.shallow);
      final v = see(vault(paidOn: '2026-11-04'));
      expect(v.state, WaterState.stale);
      expect(v.level, 0.5);
      expect(v.mood, isNot('worried'));
      // Never logged one: the balance may be kept by hand.
      expect(see(vault()).mist, isFalse);
    });
  });

  test('the beach date is the payoff plan\'s', () {
    // One month left: this month.
    final s = vault(balance: 500, min: 600);
    expect(beachText(see(s), now), 'Beach by Dec 2026');
    expect(
      beachText(see(vault(apr: 24, min: 150)), now),
      'No beach date yet',
    );
    expect(beachText(see(vault(min: 0)), now), isNull);
  });

  group('on screen', () {
    Future<VaultController> open(
      WidgetTester tester,
      DuitfulState st, {
      bool water = true,
      double width = 360,
    }) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = Size(width * 3, 1700 * 3);
      addTearDown(tester.view.reset);
      final v = VaultController.unlocked(st)..kiraWater = water;
      await tester.pumpWidget(DuitfulApp(vault: v, now: now));
      await tester.pumpAndSettle();
      return v;
    }

    String text(WidgetTester tester, String key) =>
        (tester.widget(find.byKey(Key(key))) as Text).data!;

    testWidgets('Home has the small one, Debts the full one', (tester) async {
      await open(tester, vault(paidOn: '2026-12-01'));
      expect(find.byKey(const Key('home-water')), findsOneWidget);
      expect(find.byKey(const Key('month-due-kira')), findsNothing);
      expect(find.byKey(const Key('today-kira')), findsNothing);
      expect(text(tester, 'home-water-title'), 'In the shallows');
      await tester.tap(find.byKey(const Key('tab-debts')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('debt-water')), findsOneWidget);
      expect(find.byKey(const Key('debt-pet')), findsNothing);
      expect(text(tester, 'debt-water-level'), contains('cleared'));
      expect(find.byKey(const Key('debt-water-share')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('off in Settings: the ring and the small Kira are back', (
      tester,
    ) async {
      // Enough left that the balance has no worried Kira of its own.
      final v = await open(tester, vault(income: 20000), water: false);
      expect(find.byKey(const Key('home-water')), findsNothing);
      expect(find.byKey(const Key('month-due-kira')), findsOneWidget);
      await v.setKiraWater(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-water')), findsOneWidget);
    });

    testWidgets('no debts: no water', (tester) async {
      await open(tester, vault(debts: []));
      expect(find.byType(WaterScene), findsNothing);
    });

    testWidgets('every state draws on a narrow and a wide screen', (
      tester,
    ) async {
      final states = [
        vault(),
        vault(bills: 3300),
        vault(bills: 3700),
        vault(extra: 400),
        vault(apr: 24, min: 150),
        vault(min: 0),
        vault(paidOn: '2026-11-04'),
        vault(balance: 0, paidOn: '2026-12-01'),
        vault(debts: []),
      ];
      for (final w in [280.0, 900.0]) {
        for (final s in states) {
          await tester.pumpWidget(
            MaterialApp(
              theme: buildDuitfulTheme(Brightness.light),
              home: Material(
                child: SingleChildScrollView(
                  child: SizedBox(
                    width: w,
                    child: DebtWaterCard(state: s, now: now),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('the picture keeps its colours in dark and other themes', (
      tester,
    ) async {
      for (final (b, c) in [
        (Brightness.light, DuitfulColors.light),
        (Brightness.dark, DuitfulColors.dark),
        (Brightness.light, DuitfulColors.riso),
      ]) {
        final theme = buildDuitfulTheme(b);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme.copyWith(extensions: [c]),
            home: Material(child: WaterScene(view: see(vault()))),
          ),
        );
        await tester.pumpAndSettle();
        final kira = tester.element(find.byType(Kira));
        expect(DuitfulColors.of(kira), same(DuitfulColors.light));
        expect(Theme.of(kira).brightness, Brightness.light);
      }
    });

    testWidgets('it plays, rests, and a payment splashes', (tester) async {
      waterMotion = true;
      addTearDown(() => waterMotion = false);
      Widget host(DuitfulState s) => MaterialApp(
        theme: buildDuitfulTheme(Brightness.light),
        home: Material(
          child: Center(
            child: SizedBox(width: 320, child: WaterScene(view: see(s))),
          ),
        ),
      );
      await tester.pumpWidget(host(vault()));
      await tester.pump(const Duration(seconds: 5));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);

      await tester.pumpWidget(host(vault(paidOn: '2026-12-10')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.hasRunningAnimations, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
    });

    testWidgets('reduced motion: nothing moves', (tester) async {
      waterMotion = true;
      addTearDown(() => waterMotion = false);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await open(tester, vault());
      expect(find.byKey(const Key('home-water')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
