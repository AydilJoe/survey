import 'package:duitful/data/reminders.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 11, 12);

// Made-up entries only.
Json sample({bool tracking = false}) => {
  'dailyExpenses': [
    {
      'id': 'e1',
      'date': '2026-11-02',
      'amount': 120,
      'kind': 'expense',
      'category': 'Shopping',
      'note': 'Buku sekolah',
    },
    {
      'id': 'e2',
      'date': '2026-12-09',
      'amount': 30,
      'kind': 'expense',
      'category': 'Transport',
      'note': 'Petrol',
    },
  ],
  'guideSeen': true,
  if (tracking)
    'tax': <String, dynamic>{
      'enabled': true,
      'reviews': <String, dynamic>{'2026-nov': 1},
    },
};

Future<DuitfulState> boot(WidgetTester tester, Json raw) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 2400 * 3);
  addTearDown(tester.view.reset);
  final st = DuitfulState.coerce(raw, now: now);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  return st;
}

Future<void> openFromMenu(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('btn-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('menu-tax')));
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Home offers tax once and opens the welcome page', (
    tester,
  ) async {
    final st = await boot(tester, sample());
    expect(find.byKey(const Key('tax-intro')), findsOneWidget);
    await tapKey(tester, 'tax-intro-go');
    expect(find.byKey(const Key('tax-welcome')), findsOneWidget);
    // December: the November check-in, done once seen through.
    expect(((st.raw['tax'] as Map)['nudges'] as Map).keys, ['2026-nov']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tax-intro')), findsNothing);
  });

  testWidgets('Not now puts the Home card away', (tester) async {
    final st = await boot(tester, sample());
    await tapKey(tester, 'tax-intro-no');
    expect(find.byKey(const Key('tax-intro')), findsNothing);
    expect(((st.raw['tax'] as Map)['nudges'] as Map).keys, ['2026-nov']);
  });

  testWidgets('Start tracking turns tax on and asks about what it found', (
    tester,
  ) async {
    final st = await boot(tester, sample());
    await openFromMenu(tester);
    await tapKey(tester, 'tax-enable');
    expect((st.raw['tax'] as Map)['enabled'], true);
    if (find.byKey(const Key('tax-review-sheet')).evaluate().isNotEmpty) {
      await tapKey(tester, 'tax-review-stop');
    }
    expect(find.byKey(const Key('tax-hero-card')), findsOneWidget);
  });

  testWidgets('A claim added by hand is saved and listed', (tester) async {
    final st = await boot(tester, sample(tracking: true));
    await openFromMenu(tester);
    await tapKey(tester, 'tax-claim-add');
    expect(find.byKey(const Key('tax-claim-sheet')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('tax-claim-amount')), '250');
    await tapKey(tester, 'tax-claim-save');
    final claims = ((st.raw['tax'] as Map)['claims'] as List).cast<Map>();
    expect(claims, hasLength(1));
    expect(claims.single['amount'], 250);
    expect(find.byKey(Key('tax-claim-${claims.single['id']}')), findsOneWidget);
  });

  testWidgets('Stop tracking keeps the claims but turns tax off', (
    tester,
  ) async {
    final st = await boot(tester, sample(tracking: true));
    await openFromMenu(tester);
    await tapKey(tester, 'tax-disable');
    // A confirm may ask first.
    final ok = find.byKey(const Key('confirm-ok'));
    if (ok.evaluate().isNotEmpty) {
      await tester.tap(ok);
      await tester.pumpAndSettle();
    }
    expect((st.raw['tax'] as Map)['enabled'], false);
  });

  test('the November check is a one-off reminder before it is due', () {
    final st = DuitfulState.coerce(sample(), now: now);
    final early = buildReminders(st, now: DateTime(2026, 10, 1));
    final nov = early.where((r) => r.title == 'November tax check').toList();
    expect(nov, hasLength(1));
    expect(nov.single.at!.isAfter(DateTime(2026, 10, 1)), isTrue);
    // Past the check-in, nothing is left to remind.
    expect(
      buildReminders(
        st,
        now: now,
      ).where((r) => r.title == 'November tax check'),
      isEmpty,
    );
  });
}
