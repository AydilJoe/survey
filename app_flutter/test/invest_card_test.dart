import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/investments.dart';
import 'package:duitful/data/retirement.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);
const today = '2026-12-10';

/// The web golden's three holdings (ASB, KWSP, a unit trust).
final mixed =
    ((jsonDecode(File('test/golden/entries/invest.json').readAsStringSync())
                as Json)['vaults']
            as Json)['mixed']
        as Json;

void threeHoldings(Json raw) =>
    raw['investments'] = jsonDecode(jsonEncode(mixed['investments']));

/// A tall view so the whole tab is built (the page is a lazy ListView).
Future<DuitfulState> pumpSavings(
  WidgetTester tester, {
  void Function(Json raw)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 2600 * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(now);
  edit?.call(st.raw);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('tab-savings')));
  await tester.pumpAndSettle();
  return st;
}

Finder inside(String key, String text) => find.descendant(
  of: find.byKey(Key(key)),
  matching: find.text(text),
  matchRoot: true,
);

String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Every text under [key], squashed, joined by " | ".
String textOf(WidgetTester tester, String key) => [
  for (final t in tester.widgetList<Text>(
    find.descendant(
      of: find.byKey(Key(key)),
      matching: find.byType(Text),
      matchRoot: true,
    ),
  ))
    squash(t.data ?? t.textSpan?.toPlainText() ?? ''),
].join(' | ');

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)).first);
  await tester.tap(find.byKey(Key(key)).first);
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

Future<void> menu(WidgetTester tester, String id, String item) async {
  await tapKey(tester, 'holding-menu-$id');
  await tester.tap(find.byKey(Key(item)));
  await tester.pumpAndSettle();
}

Json h(DuitfulState st, String id) => holdingOf(st.raw, id)!;

void main() {
  testWidgets('the card shows the web figures, made plain', (tester) async {
    final st = await pumpSavings(tester, edit: threeHoldings);
    final card = investCard(st.raw, now, pro: false);
    expect(inside('invest-total', card.total), findsOneWidget);
    expect(inside('invest-networth', card.networth!), findsOneWidget);
    expect(
      inside('invest-free-count', '3 of 3 free holdings used'),
      findsOneWidget,
    );
    expect(textOf(tester, 'invest-mwr'), contains('+3.32%'));
    expect(
      textOf(tester, 'invest-yoc'),
      'Yield on cost | 5.47% | RM 5,200.00 on RM 95,000.00',
    );
    expect(find.byKey(const Key('invest-account-EPF')), findsOneWidget);
    expect(
      textOf(tester, 'holding-meta-h-fund'),
      '5,000 units × RM 1.2345 · Cost RM 5,500.00',
    );
    expect(
      textOf(tester, 'holding-meta-h-asb'),
      'Contributed RM 11,500.00 · Valued 1 Dec 2026',
    );
    // A return explains itself; a missing one says why.
    expect(textOf(tester, 'holding-return-h-asb'), 'Return +3.02%');
    expect(
      textOf(tester, 'holding-return-h-fund'),
      'Return — · $kReturnNoteYoung',
    );
    // Zakat is off: no dots.
    expect(find.byKey(const Key('holding-zakat-h-asb')), findsNothing);
  });

  testWidgets('with zakat on, zakatable holdings carry the dot', (
    tester,
  ) async {
    final sem = tester.ensureSemantics();
    await pumpSavings(
      tester,
      edit: (raw) {
        threeHoldings(raw);
        raw['shariah'] = {'zakatEnabled': true};
      },
    );
    expect(find.byKey(const Key('holding-zakat-h-asb')), findsOneWidget);
    expect(find.byKey(const Key('holding-zakat-h-epf')), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('Counted in your zakat base')),
      findsWidgets,
    );
    sem.dispose();
  });

  testWidgets('no holdings: no free count, and the empty line adds', (
    tester,
  ) async {
    await pumpSavings(tester);
    expect(find.byKey(const Key('invest-empty')), findsOneWidget);
    expect(find.byKey(const Key('invest-free-count')), findsNothing);
    expect(find.byKey(const Key('invest-total')), findsNothing);
    await tapKey(tester, 'invest-empty-add');
    expect(find.byKey(const Key('holding-sheet')), findsOneWidget);
  });

  testWidgets('add a holding: a blank value is asked for, then saved', (
    tester,
  ) async {
    final st = await pumpSavings(tester);
    await tapKey(tester, 'add-holding');
    await type(tester, 'holding-name', ' KWSP ');
    await tester.tap(find.byKey(const Key('holding-account')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('EPF').last);
    await tester.pumpAndSettle();
    await tapKey(tester, 'holding-save');
    expect(find.text('Enter its current value, or 0.'), findsOneWidget);
    expect(holdingsOf(st.raw), isEmpty);
    await type(tester, 'holding-balance', '50000');
    await tapKey(tester, 'holding-save');
    expect(find.byKey(const Key('holding-sheet')), findsNothing);
    expect(find.text('Holding added: KWSP'), findsOneWidget);
    final added = holdingsOf(st.raw).single;
    expect(added['account'], 'EPF');
    expect(added['zakatable'], false);
    expect(added['flows'], [
      {'date': today, 'amount': 50000},
    ]);
  });

  testWidgets('a units holding: price kept to 4 places, cost to the sen', (
    tester,
  ) async {
    final st = await pumpSavings(tester);
    await tapKey(tester, 'add-holding');
    await tapKey(tester, 'holding-kind-units');
    await type(tester, 'holding-name', 'Maybank shares');
    await tapKey(tester, 'holding-save');
    expect(find.text('Enter how many units, above 0.'), findsOneWidget);
    expect(find.text('Enter the unit price, above 0.'), findsOneWidget);
    await type(tester, 'holding-units', '200');
    await type(tester, 'holding-unitPrice', '9.12');
    await tapKey(tester, 'holding-save');
    final added = holdingsOf(st.raw).single;
    expect(added['costBasis'], 1824);
    expect(
      textOf(tester, 'holding-meta-${added['id']}'),
      '200 units × RM 9.12 · Cost RM 1,824.00',
    );
  });

  testWidgets('Free at three: the sheet says so before any typing', (
    tester,
  ) async {
    final st = await pumpSavings(tester, edit: threeHoldings);
    await tapKey(tester, 'add-holding');
    expect(
      inside(
        'holding-gate',
        "You've hit the free limit of 3 investment holdings. Pro tracks "
            'unlimited.',
      ),
      findsOneWidget,
    );
    await type(tester, 'holding-name', 'More gold');
    await type(tester, 'holding-balance', '500');
    await tapKey(tester, 'holding-save');
    expect(holdingsOf(st.raw), hasLength(3));
    expect(find.byKey(const Key('holding-sheet')), findsOneWidget);
  });

  testWidgets('Pro adds a fourth, and sees no free count', (tester) async {
    final st = await pumpSavings(
      tester,
      edit: (raw) {
        threeHoldings(raw);
        raw['pro'] = true;
      },
    );
    expect(find.byKey(const Key('invest-free-count')), findsNothing);
    await tapKey(tester, 'add-holding');
    expect(find.byKey(const Key('holding-gate')), findsNothing);
    await type(tester, 'holding-name', 'More gold');
    await type(tester, 'holding-balance', '500');
    await tapKey(tester, 'holding-save');
    expect(holdingsOf(st.raw), hasLength(4));
  });

  testWidgets('top up: a withdrawal past the value is refused', (tester) async {
    final st = await pumpSavings(tester, edit: threeHoldings);
    await tapKey(tester, 'holding-topup-h-asb');
    expect(find.text('Top up (MYR) — negative to withdraw'), findsOneWidget);
    await type(tester, 'invest-topup-amount', '−20000');
    await tapKey(tester, 'invest-topup-save');
    expect(
      find.text('That’s more than it holds (${formatRmText(12000)}).'),
      findsOneWidget,
    );
    expect(h(st, 'h-asb')['balance'], 12000);
    await type(tester, 'invest-topup-amount', '-200');
    await tapKey(tester, 'invest-topup-save');
    expect(find.byKey(const Key('invest-topup-sheet')), findsNothing);
    expect(
      find.text('Withdrawal recorded: ${formatRmText(200)}'),
      findsOneWidget,
    );
    expect(h(st, 'h-asb')['balance'], 11800);
  });

  testWidgets('update value opens on today\'s figure', (tester) async {
    final st = await pumpSavings(tester, edit: threeHoldings);
    await tapKey(tester, 'holding-revalue-h-fund');
    expect(find.text('New unit price (MYR)'), findsOneWidget);
    expect(find.text('1.2345'), findsOneWidget);
    await type(tester, 'invest-revalue-amount', '');
    await tapKey(tester, 'invest-revalue-save');
    expect(find.text('Enter the unit price, or 0.'), findsOneWidget);
    await type(tester, 'invest-revalue-amount', '1.5');
    await tapKey(tester, 'invest-revalue-save');
    expect(
      find.text('Public Ittikal revalued: ${formatRmText(7500)}'),
      findsOneWidget,
    );
    expect((h(st, 'h-fund')['valuations'] as List).last, {
      'date': today,
      'value': 7500,
    });
  });

  testWidgets('a reinvested dividend is added and valued today', (
    tester,
  ) async {
    final st = await pumpSavings(tester, edit: threeHoldings);
    await tapKey(tester, 'holding-dividend-h-asb');
    await type(tester, 'invest-dividend-amount', '0');
    await tapKey(tester, 'invest-dividend-save');
    expect(find.text('Enter a positive amount.'), findsOneWidget);
    await type(tester, 'invest-dividend-amount', '200');
    await tapKey(tester, 'invest-dividend-reinvested');
    await tapKey(tester, 'invest-dividend-save');
    expect(
      find.text('Dividend reinvested: ${formatRmText(200)}'),
      findsOneWidget,
    );
    expect(h(st, 'h-asb')['balance'], 12200);
    expect((h(st, 'h-asb')['valuations'] as List).last, {
      'date': today,
      'value': 12200,
    });
  });

  testWidgets('edit: a blank name is named, a rename saves', (tester) async {
    final st = await pumpSavings(tester, edit: threeHoldings);
    await menu(tester, 'h-asb', 'holding-edit');
    expect(find.byKey(const Key('holding-sheet')), findsOneWidget);
    expect(find.text('Edit holding'), findsWidgets);
    expect(find.byKey(const Key('holding-zakatable')), findsNothing);
    await type(tester, 'holding-name', '  ');
    await tapKey(tester, 'holding-save');
    expect(find.text('Enter a name.'), findsOneWidget);
    await type(tester, 'holding-name', 'ASB 1');
    await type(tester, 'holding-balance', '12500');
    await tapKey(tester, 'holding-save');
    expect(find.byKey(const Key('holding-sheet')), findsNothing);
    expect(h(st, 'h-asb')['name'], 'ASB 1');
    expect(h(st, 'h-asb')['balance'], 12500);
    expect(inside('holding-name-h-asb', 'ASB 1'), findsOneWidget);
  });

  testWidgets('edit with zakat on: the switch decides', (tester) async {
    final st = await pumpSavings(
      tester,
      edit: (raw) {
        threeHoldings(raw);
        raw['shariah'] = {'zakatEnabled': true};
      },
    );
    await menu(tester, 'h-asb', 'holding-edit');
    await tapKey(tester, 'holding-zakatable');
    await tapKey(tester, 'holding-save');
    expect(h(st, 'h-asb')['zakatable'], false);
    expect(find.byKey(const Key('holding-zakat-h-asb')), findsNothing);
  });

  testWidgets('delete has Undo', (tester) async {
    final st = await pumpSavings(tester, edit: threeHoldings);
    await menu(tester, 'h-fund', 'holding-delete');
    expect(holdingOf(st.raw, 'h-fund'), isNull);
    expect(find.text('Deleted Public Ittikal'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(
      [for (final x in holdingsOf(st.raw)) x['id']],
      ['h-asb', 'h-epf', 'h-fund'],
    );
  });

  testWidgets('retirement: set it up, answer, and the card fills in', (
    tester,
  ) async {
    final st = await pumpSavings(tester, edit: threeHoldings);
    expect(textOf(tester, 'plan-optin'), contains(kPlanOptin.body));
    await tapKey(tester, 'plan-enable');
    expect(find.byKey(const Key('plan-sheet')), findsOneWidget);
    expect(find.text('Your retirement plan'), findsWidgets);
    await type(tester, 'plan-targetMonthly', '5000');
    await type(tester, 'plan-monthlyContribution', '1000');
    await tapKey(tester, 'plan-done');
    expect(find.byKey(const Key('plan-sheet')), findsNothing);
    final card = planCard(st.raw, now)!;
    expect(inside('plan-coast', card.coast), findsOneWidget);
    expect(inside('plan-coast-note', card.coastNote), findsOneWidget);
    expect(inside('plan-pill', card.pill!), findsOneWidget);
    expect(
      squash(card.line),
      'Age 30 → 60 · 4% real return · saving RM 1,000.00/month',
    );
    expect(textOf(tester, 'plan-target'), contains('RM 1,500,000.00'));
  });

  testWidgets('retirement: out-of-range answers are named, not clamped', (
    tester,
  ) async {
    final st = await pumpSavings(
      tester,
      edit: (raw) => raw['investPlan'] = {'enabled': true},
    );
    await tapKey(tester, 'plan-edit');
    await type(tester, 'plan-retireAge', '25');
    await type(tester, 'plan-realReturn', '50');
    await tapKey(tester, 'plan-done');
    expect(find.text('Pick an age after your age now (30).'), findsOneWidget);
    expect(
      find.text('Enter a return from −10 to 20 (% a year).'),
      findsOneWidget,
    );
    expect(investPlanOf(st.raw).retireAge, 60);
    await type(tester, 'plan-retireAge', '65');
    await type(tester, 'plan-realReturn', '−2');
    await tapKey(tester, 'plan-done');
    expect(investPlanOf(st.raw).realReturn, -2);
    expect(investPlanOf(st.raw).retireAge, 65);
  });

  testWidgets('Stop planning keeps the answers', (tester) async {
    final st = await pumpSavings(
      tester,
      edit: (raw) =>
          raw['investPlan'] = {'enabled': true, 'targetMonthly': 3000},
    );
    await tapKey(tester, 'plan-disable');
    expect(find.byKey(const Key('plan-optin')), findsOneWidget);
    expect(investPlanOf(st.raw).targetMonthly, 3000);
  });
}

/// "RM 12,000.00" with the app's own spacing.
String formatRmText(num rm) {
  final card = investCard(
    {
      'investments': [
        {'kind': 'balance', 'balance': rm},
      ],
    },
    now,
    pro: true,
  );
  return card.total;
}
