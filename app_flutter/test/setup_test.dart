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

    // The plan comes right after: a debt-free month, party Kira, the
    // checklist of what was asked, and nothing that wasn't.
    expect(find.byKey(const Key('setup-title-plan')), findsOneWidget);
    expect(find.byKey(const Key('setup-kira-party')), findsOneWidget);
    expect(find.byKey(const Key('setup-free-date')), findsOneWidget);
    expect(find.text("What's set up"), findsOneWidget);
    expect(find.text('Savings goal'), findsNothing);
    expect(find.text('Wallets'), findsNothing);
    await _tap(tester, 'setup-lever');
    expect(raw['extraMonthly'], greaterThan(0));
    await _tap(tester, 'setup-next');

    // Last, for Free: Get more with Kira, Continue with Free, into Home.
    expect(find.byKey(const Key('setup-title-kira')), findsOneWidget);
    expect(find.text('Continue with Free'), findsOneWidget);
    await _tap(tester, 'setup-next');
    expect(find.byKey(const Key('setup')), findsNothing);
    expect(find.byKey(const Key('home-hero')), findsOneWidget);
    expect((raw['onboard'] as Map)['done'], isTrue);
    expect(raw['guideSeen'], isTrue);
    expect((raw['onboard'] as Map)['a']['kira'], 'free');
    expect(raw['savings'], isEmpty);
    expect(raw['wallets'], isEmpty);
    // What wasn't asked waits on Home, optional.
    await tester.scrollUntilVisible(
      find.byKey(const Key('setup-finish')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Finish setting up · 3 left'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the trial starts from the last page and goes into the app', (
    tester,
  ) async {
    final v = await _pump(tester);
    final raw = v.state.raw;
    await _type(tester, find.byKey(const Key('setup-name')), 'Ali');
    await _tap(tester, 'setup-next');
    for (var i = 0; i < 3; i++) {
      await _tap(tester, 'setup-none'); // income, bills, debts
    }
    expect(find.byKey(const Key('setup-left')), findsOneWidget);
    await _tap(tester, 'setup-next');
    await _tap(tester, 'setup-kira-trial');
    expect(find.byKey(const Key('setup')), findsNothing);
    expect((raw['onboard'] as Map)['done'], isTrue);
    expect((raw['onboard'] as Map)['a']['kira'], 'trial');
    expect(raw['proTrialStartedAt'], greaterThan(0));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a vault left on a page that moved resumes on the plan', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final st = DuitfulState.empty()
      ..raw['onboard'] = (emptyOnboard()..['step'] = 'wallets');
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: _now),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('setup-title-plan')), findsOneWidget);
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
