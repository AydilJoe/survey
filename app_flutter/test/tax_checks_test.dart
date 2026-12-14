// The automatic tax check-ins (tax.js taxRunChecks / taxAfterExpense): new
// matching spending asked about once, then the seasonal check that is due,
// once; someone not tracking gets one quiet hint. Made-up entries only.
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/tax/tax_checks.dart';
import 'package:duitful/tax/tax_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 11, 12);
final since = DateTime(2026, 12, 1).millisecondsSinceEpoch;

Json book({int? createdAt}) => {
  'id': 'b1',
  'date': '2026-12-09',
  'amount': 45,
  'kind': 'expense',
  'category': 'Shopping',
  'note': 'Buku sekolah',
  'createdAt': ?createdAt,
};

void main() {
  test('new spending first, then the November check, each once', () {
    final st = DuitfulState.coerce({
      'dailyExpenses': [book(createdAt: since + 1000)],
      'tax': {'enabled': true, 'deltaSince': since},
    }, now: now).raw;
    final rules = taxRulesFor(st);
    final a = taxDueCheck(rules, st, now, vaultCurrency: 'MYR')!;
    expect(a.source, 'delta');
    expect(a.items.single['entryId'], 'b1');
    expect((st['tax'] as Map)['prompted'], ['b1']);
    final b = taxDueCheck(rules, st, now, vaultCurrency: 'MYR')!;
    expect(b.source, 'nov');
    expect(b.year, 2026);
    expect(((st['tax'] as Map)['reviews'] as Map).keys, contains('2026-nov'));
    expect(taxDueCheck(rules, st, now, vaultCurrency: 'MYR'), isNull);
    // Never in another currency, never while tracking is off.
    final off = DuitfulState.coerce({
      'dailyExpenses': [book(createdAt: since + 1000)],
      'tax': {'enabled': false},
    }, now: now).raw;
    expect(taxDueCheck(rules, off, now, vaultCurrency: 'MYR'), isNull);
    expect(taxDueCheck(rules, st, now, vaultCurrency: 'SGD'), isNull);
  });

  test('one quiet hint for someone not tracking, the first time only', () {
    final st = DuitfulState.coerce({'dailyExpenses': []}, now: now).raw;
    final rules = taxRulesFor(st);
    final label = taxHintFor(rules, st, book(), vaultCurrency: 'MYR');
    expect(label, isNotNull);
    expect((st['tax'] as Map)['hintSeen'], isTrue);
    expect(taxHintFor(rules, st, book(), vaultCurrency: 'MYR'), isNull);
    final plain = {...book(), 'note': 'Kopi', 'category': 'Food'};
    final st2 = DuitfulState.coerce({'dailyExpenses': []}, now: now).raw;
    expect(taxHintFor(rules, st2, plain, vaultCurrency: 'MYR'), isNull);
  });

  testWidgets('opening Tax in December shows the November check once', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 2400 * 3);
    addTearDown(tester.view.reset);
    final st = DuitfulState.coerce({
      'dailyExpenses': [book()],
      'guideSeen': true,
      'tax': <String, dynamic>{'enabled': true},
    }, now: now);
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: now),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-tax')));
    await tester.pumpAndSettle();
    expect(find.textContaining('November check'), findsOneWidget);
    expect(
      ((st.raw['tax'] as Map)['reviews'] as Map).keys,
      contains('2026-nov'),
    );
  });

  testWidgets('a spend that looks like a relief hints once when not tracking', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 1200 * 3);
    addTearDown(tester.view.reset);
    final st = sampleState(now);
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: now),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('kira-bubble')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('radial-outflow')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('money-out-amount')), '45');
    await tester.tap(find.byKey(const Key('money-out-more')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('money-out-category')),
      'Buku sekolah',
    );
    await tester.ensureVisible(find.byKey(const Key('money-out-save')));
    await tester.tap(find.byKey(const Key('money-out-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('may count as'), findsOneWidget);
    expect(find.text('Track it'), findsOneWidget);
    expect((st.raw['tax'] as Map)['hintSeen'], isTrue);
  });
}
