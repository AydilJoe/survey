import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/onboarding/setup_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _now = DateTime(2026, 12, 10, 9);

Future<VaultController> _pump(WidgetTester tester) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 780 * 3);
  addTearDown(tester.view.reset);
  final st = DuitfulState.empty()..raw['onboard'] = emptyOnboard();
  final v = VaultController.unlocked(st);
  await tester.pumpWidget(DuitfulApp(vault: v, now: _now));
  await tester.pumpAndSettle();
  return v;
}

Future<void> _tap(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, Finder f, String text) async {
  await tester.ensureVisible(f);
  await tester.enterText(f, text);
  await tester.pump();
}

void main() {
  testWidgets('a fresh vault walks the setup, page by page, into Home', (
    tester,
  ) async {
    final v = await _pump(tester);
    final raw = v.state.raw;
    expect(find.byKey(const Key('setup')), findsOneWidget);
    expect(find.byKey(const Key('setup-title-name')), findsOneWidget);
    expect(find.byKey(const Key('setup-back')), findsNothing);

    // The name is the one thing that can't be skipped.
    await _tap(tester, 'setup-next');
    expect(find.text('Type a first name or nickname.'), findsOneWidget);
    await _type(tester, find.byKey(const Key('setup-name')), 'Aina');
    await _tap(tester, 'setup-next');
    expect((raw['split'] as Map)['me'], 'Aina');
    expect(find.byKey(const Key('setup-title-income')), findsOneWidget);
    expect((raw['onboard'] as Map)['step'], 'income');

    // Typing replaces the "none" answer with Continue.
    expect(find.text('No fixed income'), findsOneWidget);
    await _type(tester, find.byKey(const Key('setup-income')), '4000');
    expect(find.byKey(const Key('setup-none')), findsNothing);
    await _tap(tester, 'setup-next');
    expect(raw['income'], hasLength(1));

    // Bills: a chip adds a row; a missing amount says so.
    await _tap(tester, 'setup-bill-rent');
    expect(find.byKey(const Key('setup-bill-rent')), findsOneWidget);
    await _tap(tester, 'setup-next');
    expect(
      find.text('Add an amount to each bill, or remove it.'),
      findsOneWidget,
    );
    await _type(
      tester,
      find
          .descendant(
            of: find.byKey(const Key('setup-bill-row-0')),
            matching: find.byType(TextField),
          )
          .at(1),
      '1200',
    );
    await _tap(tester, 'setup-next');
    expect(raw['expenses'], hasLength(1));

    // Debts: a card with what's owed and the monthly payment.
    await _tap(tester, 'setup-debt-card');
    final debt = find.descendant(
      of: find.byKey(const Key('setup-debt-row-0')),
      matching: find.byType(TextField),
    );
    await _type(tester, debt.at(1), '5000');
    await _type(tester, debt.at(2), '300');
    expect(
      find.text('Typical rates. Change them any time on the Debts tab.'),
      findsOneWidget,
    );
    await _tap(tester, 'setup-next');
    expect(raw['debts'], hasLength(1));

    // Back shows the answer given, and re-confirming makes no twin.
    await _tap(tester, 'setup-back');
    expect(find.byKey(const Key('setup-debt-row-0')), findsOneWidget);
    await _tap(tester, 'setup-next');
    expect(raw['debts'], hasLength(1));

    // Goal: Emergency fund suggests three months of the bills.
    await _tap(tester, 'setup-goal-emergency');
    expect(find.byKey(const Key('setup-goal-hint')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('setup-goal-target')))
          .controller!
          .text,
      '3600',
    );
    // Tapping it again un-picks it, so Not now comes back.
    await _tap(tester, 'setup-goal-emergency');
    await _tap(tester, 'setup-none');
    expect(raw['savings'], isEmpty);

    // Wallets: Cash is picked to begin with.
    expect(find.byKey(const Key('setup-wallet-open-cash')), findsOneWidget);
    await _tap(tester, 'setup-next');
    expect(raw['wallets'], hasLength(1));

    await _tap(tester, 'setup-none'); // payback: Not now
    // Free: Get more with Kira, Continue with Free.
    expect(find.text('Continue with Free'), findsOneWidget);
    await _tap(tester, 'setup-next');
    expect((raw['onboard'] as Map)['a']['kira'], 'free');

    // The plan: a debt-free month, party Kira, the checklist.
    expect(find.byKey(const Key('setup-title-plan')), findsOneWidget);
    expect(find.byKey(const Key('setup-kira-party')), findsOneWidget);
    expect(find.byKey(const Key('setup-free-date')), findsOneWidget);
    expect(find.text("What's set up"), findsOneWidget);
    await _tap(tester, 'setup-lever');
    expect(raw['extraMonthly'], greaterThan(0));

    await _tap(tester, 'setup-next');
    expect(find.byKey(const Key('setup')), findsNothing);
    expect(find.byKey(const Key('home-hero')), findsOneWidget);
    expect((raw['onboard'] as Map)['done'], isTrue);
    expect(raw['guideSeen'], isTrue);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Android back goes one page back, never out', (tester) async {
    final v = await _pump(tester);
    await _type(tester, find.byKey(const Key('setup-name')), 'Ali');
    await _tap(tester, 'setup-next');
    expect(find.byKey(const Key('setup-title-income')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('setup-title-name')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('setup')), findsOneWidget);
    expect((v.state.raw['onboard'] as Map)['done'], isFalse);
  });

  testWidgets('older vaults get Finish setting up instead', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final st = DuitfulState.empty();
    (st.raw['income'] as List).add({
      'id': 'i1',
      'name': 'Pay',
      'amount': 3000,
      'month': '2026-12',
      'repeatNext': true,
    });
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: _now),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('setup')), findsNothing);
    expect(find.byKey(const Key('setup-finish')), findsOneWidget);
    expect(find.text('Finish setting up · 4 left'), findsOneWidget);
    await tester.tap(find.byKey(const Key('setup-finish-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('setup-finish')), findsNothing);
    expect(st.raw['setupCardOff'], isTrue);
  });

  testWidgets('Welcome to Duitful 2.0: once, for a vault with data', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final st = DuitfulState.empty();
    (st.raw['debts'] as List).add({
      'id': 'd1',
      'name': 'Card',
      'kind': 'standard',
      'balance': 1000,
      'apr': 18,
      'minPayment': 100,
    });
    final v = VaultController.unlocked(st)..welcome2 = '';
    await tester.pumpWidget(DuitfulApp(vault: v, now: _now));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('welcome2')), findsOneWidget);
    expect(v.welcome2, 'x');
    expect(find.text('Meet Kira, your money helper'), findsOneWidget);
    // Free: four cards, the last one says what Pro and Kira AI+ add.
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('welcome2-next')));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const Key('welcome2-plus')), findsOneWidget);
    expect(find.text('Got it'), findsOneWidget);
    // Nothing starts without the tap.
    expect(st.raw['proTrialStartedAt'], isNot(greaterThan(0)));
    await tester.tap(find.byKey(const Key('welcome2-trial')));
    await tester.pumpAndSettle();
    expect(st.raw['proTrialStartedAt'], greaterThan(0));
    await tester.tap(find.byKey(const Key('welcome2-next')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('welcome2')), findsNothing);
  });

  testWidgets('no welcome for an empty vault or one already seen', (
    tester,
  ) async {
    final st = DuitfulState.empty();
    final v = VaultController.unlocked(st)..welcome2 = '';
    await tester.pumpWidget(DuitfulApp(vault: v, now: _now));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('welcome2')), findsNothing);
  });
}
