import 'package:duitful/data/state.dart';
import 'package:duitful/onboarding/setup_core.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 12, 10, 9);
var _n = 0;
String _id() => 'id${++_n}';

const _device = (reminders: true, alerts: false, backup: '');

Json _fresh() {
  final st = DuitfulState.empty().raw;
  st['onboard'] = emptyOnboard();
  return st;
}

void main() {
  test('pages: passcode after Get started, Kira for Free, helpers if any', () {
    final st = _fresh();
    expect(
      setupPages(st, openVault: true, free: true, device: _device),
      kSetupPagesAll,
    );
    expect(
      setupPages(
        st,
        openVault: false,
        free: false,
        device: (reminders: false, alerts: false, backup: ''),
      ),
      ['name', 'income', 'bills', 'debts', 'plan'],
    );
    // A saved page that dropped out resumes on the next one listed.
    (st['onboard'] as Map)['step'] = 'passcode';
    expect(setupResumePage(st, ['name', 'income', 'plan']), 'income');
    // One that moved to Home's card resumes on the plan.
    for (final moved in kSetupPagesMoved) {
      (st['onboard'] as Map)['step'] = moved;
      expect(setupResumePage(st, ['name', 'debts', 'plan']), 'plan');
    }
  });

  test('older and restored vaults never see it', () {
    final st = DuitfulState.empty().raw;
    expect(setupShouldResume(st), isFalse);
    final f = _fresh();
    expect(setupShouldResume(f), isTrue);
    setupMarkRestored(f);
    expect(setupShouldResume(f), isFalse);
  });

  test('each page writes records; Back replaces instead of adding twins', () {
    final st = _fresh();
    expect(setupConfirmName(st, '  '), 'Type a first name or nickname.');
    expect(setupConfirmName(st, 'Aina'), isNull);
    expect((st['split'] as Map)['me'], 'Aina');

    expect(
      setupConfirmIncome(st, none: false, amount: '', now: _now, newId: _id),
      'Type what comes in each month, or tap No fixed income.',
    );
    setupConfirmIncome(
      st,
      none: false,
      amount: '4000',
      day: 25,
      now: _now,
      newId: _id,
    );
    setupConfirmIncome(
      st,
      none: false,
      amount: '4200',
      day: 25,
      now: _now,
      newId: _id,
    );
    expect(st['income'], hasLength(1));
    expect((st['income'] as List).first['amount'], 4200);
    expect((st['income'] as List).first['month'], '2026-12');

    const rent = (type: 'rent', name: 'Rent', amount: '1200', day: '1');
    const tnb = (type: 'tnb', name: 'TNB', amount: '', day: '');
    expect(
      setupConfirmBills(
        st,
        none: false,
        rows: [rent, tnb],
        now: _now,
        newId: _id,
      ),
      (error: 'Add an amount to each bill, or remove it.', row: 1),
    );
    setupConfirmBills(st, none: false, rows: [rent], now: _now, newId: _id);
    setupConfirmBills(st, none: false, rows: [rent], now: _now, newId: _id);
    expect(st['expenses'], hasLength(1));
    expect(setupBillRowsOf(st).single.amount, '1200');
    expect(setupEmergencySuggestion(st), 3600);

    setupConfirmDebts(
      st,
      none: false,
      newId: _id,
      rows: [
        (
          type: 'card',
          name: 'Credit card',
          balance: '5000',
          monthly: '300',
          day: '15',
        ),
        (type: 'bnpl', name: 'Atome', balance: '600', monthly: '200', day: ''),
      ],
    );
    final debts = st['debts'] as List;
    expect(debts, hasLength(2));
    expect(debts[0]['apr'], 18);
    expect(debts[1]['kind'], 'installment');
    expect(debts[1]['monthsLeft'], 3);
    expect(setupDebtRowsOf(st).map((r) => r.type), ['card', 'bnpl']);

    setupConfirmGoal(
      st,
      none: false,
      key: 'emergency',
      name: 'Emergency fund',
      target: '3600',
      now: _now,
      newId: _id,
    );
    expect(setupGoalOf(st).key, 'emergency');
    setupConfirmGoal(st, none: true, now: _now, newId: _id);
    expect(st['savings'], isEmpty);

    setupConfirmWallets(
      st,
      [(key: 'cash', opening: '50')],
      pro: false,
      now: _now,
      newId: _id,
    );
    setupConfirmWallets(
      st,
      [(key: 'cash', opening: '80')],
      pro: false,
      now: _now,
      newId: _id,
    );
    expect(st['wallets'], hasLength(1));
    expect(setupWalletsOf(st).single.opening, '80');

    expect(
      setupConfirmPayback(st, none: false, duitnow: true),
      'Type your DuitNow ID, or tap Not now.',
    );
    setupConfirmPayback(
      st,
      none: false,
      duitnow: true,
      duitnowId: '0123456789',
    );
    expect((st['split'] as Map)['payToEnabled'], isTrue);
    expect(setupPaybackOf(st).id, '0123456789');

    final plan = setupPlan(st, _now);
    expect(plan.hasDebts, isTrue);
    expect(plan.stuck, isFalse);
    expect(plan.party, isTrue);
    // 4200 − 1200 − 500 = 2500 left: RM 250 extra suggested.
    expect(plan.extra, 250);
    expect(plan.lever, contains('250.00 extra a month?'));
    setupToggleExtra(st, _now);
    expect(st['extraMonthly'], 250);
    expect(setupPlan(st, _now).extraOn, isTrue);

    final list = setupChecklist(
      st,
      pages: kSetupPagesAll,
      openVault: true,
      planName: 'Free',
      planFree: true,
      device: _device,
    );
    expect(list.first, (on: true, label: 'Name', value: 'Aina'));
    expect(list.firstWhere((r) => r.label == 'Passcode').value, 'Later');

    setupFinish(st);
    expect(setupShouldResume(st), isFalse);
    expect(st['guideSeen'], isTrue);
  });

  test('a stuck plan says so and keeps Kira proud', () {
    final st = _fresh();
    setupConfirmDebts(
      st,
      none: false,
      newId: _id,
      rows: [
        (type: 'card', name: 'Card', balance: '5000', monthly: '', day: ''),
      ],
    );
    final p = setupPlan(st, _now);
    expect(p.date, 'Not at these payments');
    expect(p.party, isFalse);
  });

  test(
    'Finish setting up: older vaults with data, until nothing is missing',
    () {
      final st = DuitfulState.empty().raw;
      expect(setupFinishItems(st), isEmpty);
      (st['income'] as List).add({
        'id': 'i',
        'name': 'Pay',
        'amount': 1,
        'month': '2026-12',
      });
      expect(setupFinishItems(st), ['name', 'payto', 'wallet', 'goal']);
      st['setupCardOff'] = true;
      expect(setupFinishItems(st), isEmpty);
      expect(setupFinishItems(_fresh()), isEmpty);

      // After the short setup: what it left out. Never during it, and never
      // what the longer one already asked.
      final f = _fresh();
      setupConfirmName(f, 'Aina');
      (f['income'] as List).addAll(st['income'] as List);
      expect(setupFinishItems(f), isEmpty);
      setupFinish(f);
      expect(setupFinishItems(f), ['payto', 'wallet', 'goal']);
      (f['onboard'] as Map)['a'] = {'goal': 'none', 'payback': 'none'};
      expect(setupFinishItems(f), ['wallet']);
    },
  );
}
