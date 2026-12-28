// The setup's "next payment" page and the reminder the morning after.
import 'package:duitful/data/reminders.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/onboarding/setup_core.dart';
import 'package:duitful/onboarding/setup_next.dart';
import 'package:duitful/reminders/reminder_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _now = DateTime(2026, 12, 10, 9, 30);
var _n = 0;
String _id() => 'x${++_n}';

DuitfulState _fresh() => DuitfulState.empty()..raw['onboard'] = emptyOnboard();

void _bill(DuitfulState s, String name, String amount, String day) {
  final rows = [
    ...setupBillRowsOf(s.raw),
    (type: '', name: name, amount: amount, day: day),
  ];
  expect(
    setupConfirmBills(
      s.raw,
      none: false,
      rows: rows,
      now: _now,
      newId: _id,
    ).error,
    isNull,
  );
}

void _debt(DuitfulState s, String balance, String monthly, String day) =>
    setupConfirmDebts(
      s.raw,
      none: false,
      rows: [
        (type: 'card', name: '', balance: balance, monthly: monthly, day: day),
      ],
      newId: _id,
    );

Reminder? _nudge(DuitfulState s, [DateTime? now]) => buildReminders(
  s,
  now: now ?? _now,
).where((r) => r.at == DateTime(2026, 12, 11, 9)).firstOrNull;

Future<VaultController> _pump(
  WidgetTester tester,
  MemoryReminderScheduler phone, {
  bool bill = false,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 780 * 3);
  addTearDown(tester.view.reset);
  final s = _fresh();
  if (bill) _bill(s, 'Rent', '1200', '15');
  (s.raw['onboard'] as Map)['step'] = 'plan';
  final v = VaultController.unlocked(s)..reminders = ReminderSync(phone);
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

void main() {
  test('the page is there only where a reminder can follow', () {
    final s = _fresh();
    List<String> pages(bool reminders) => setupPages(
      s.raw,
      openVault: false,
      free: true,
      device: (reminders: reminders, alerts: false, backup: ''),
    );
    expect(pages(false), isNot(contains('next')));
    expect(pages(true), [
      'name',
      'income',
      'bills',
      'debts',
      'plan',
      'next',
      'perms',
      'kira',
    ]);
    // Answered there: the helpers page has nothing left to ask.
    setupNoNudge(s.raw);
    expect(pages(true), isNot(contains('perms')));
    expect(s.raw['reminderAskDone'], isTrue);
  });

  test('the first due comes first, the ones without a day last', () {
    final s = _fresh();
    _bill(s, 'Rent', '1200', '');
    _bill(s, 'TNB', '90', '2');
    _debt(s, '5000', '300', '20');
    final p = setupPayments(s.raw, _now);
    expect([for (final x in p) x.name], ['Credit card', 'TNB', 'Rent']);
    expect(p[0].due, DateTime(2026, 12, 20));
    expect(p[1].due, DateTime(2027, 1, 2));
    expect(p[2].due, isNull);
    expect(setupDueLine(p[0], _now), 'Due 20 Dec · in 10 days');
  });

  test('the morning after: how long is left, and a tap that ticks it off', () {
    final s = _fresh();
    _bill(s, 'Rent', '1200', '15');
    expect(_nudge(s), isNull);
    final ref = setupPayments(s.raw, _now).single.ref;
    setupSetNudge(s.raw, ref, _now);
    final r = _nudge(s)!;
    expect(r.title, 'Rent is due in 4 days');
    expect(
      r.body,
      'RM\u00a01,200.00 on 15 Dec. Paid already? Tap to tick it off.',
    );
    expect(r.open, ref);
    // The monthly one is still there, once.
    expect(
      buildReminders(s, now: _now).where((r) => r.day == 15),
      hasLength(1),
    );
    // It survives a save, and stops once paid, gone or past.
    s.raw['onboard'] = coerceOnboard(s.raw['onboard']);
    expect(_nudge(s), isNotNull);
    expect(_nudge(s, DateTime(2026, 12, 11, 9, 1)), isNull);
    final bill = (s.raw['expenses'] as List).single as Map;
    bill['paidDate'] = '2026-12-10';
    expect(_nudge(s), isNull);
    bill.remove('paidDate');
    (s.raw['expenses'] as List).clear();
    expect(_nudge(s), isNull);
  });

  test('due tomorrow leaves it to its own reminder; today asks if paid', () {
    final s = _fresh();
    _bill(s, 'Rent', '1200', '11');
    setupSetNudge(s.raw, setupPayments(s.raw, _now).single.ref, _now);
    expect(_nudge(s), isNull);
    final t = _fresh();
    _bill(t, 'Rent', '1200', '10');
    setupSetNudge(t.raw, setupPayments(t.raw, _now).single.ref, _now);
    expect(_nudge(t)!.title, 'Rent was due yesterday');
  });

  test("next month's says when, with nothing to tick off", () {
    final s = _fresh();
    _bill(s, 'Rent', '1200', '1');
    setupSetNudge(s.raw, setupPayments(s.raw, _now).single.ref, _now);
    final r = _nudge(s)!;
    expect(r.title, 'Rent is due in 21 days');
    expect(r.body, 'RM\u00a01,200.00 on 1 Jan.');
    expect(r.open, '');
  });

  test('no day: asks if it is paid; a day typed here is kept', () {
    final s = _fresh();
    _debt(s, '5000', '300', '');
    final ref = setupPayments(s.raw, _now).single.ref;
    setupSetNudge(s.raw, ref, _now);
    expect(_nudge(s)!.title, 'Credit card: paid this month?');
    setupSetNudge(s.raw, ref, _now, day: '25');
    expect((s.raw['debts'] as List).single['dueDay'], 25);
    expect(_nudge(s)!.title, 'Credit card is due in 14 days');
  });

  test('a one-off is a bill once: its month, one reminder', () {
    final s = _fresh();
    expect(
      setupConfirmOneOff(s.raw, none: false, now: _now, newId: _id),
      isNotNull,
    );
    setupConfirmOneOff(
      s.raw,
      none: false,
      name: 'Road tax',
      amount: '90',
      day: '5',
      now: _now,
      newId: _id,
    );
    final bill = (s.raw['expenses'] as List).single as Map;
    expect(bill['month'], '2027-01');
    expect(bill['repeatNext'], isFalse);
    final due = buildReminders(
      s,
      now: _now,
    ).where((r) => r.title.startsWith('Road tax')).single;
    expect(due.at, DateTime(2027, 1, 5, 9));
    expect(due.day, 0);
    // Past its day, it never comes back.
    expect(
      buildReminders(
        s,
        now: DateTime(2027, 1, 6),
      ).where((r) => r.title.startsWith('Road tax')),
      isEmpty,
    );
    setupConfirmOneOff(s.raw, none: true, now: _now, newId: _id);
    expect(s.raw['expenses'], isEmpty);
  });

  test('month ends: a short month, and a new one', () {
    final nov = DateTime(2026, 11, 10, 9);
    final s = _fresh();
    setupConfirmOneOff(
      s.raw,
      none: false,
      name: 'Road tax',
      amount: '90',
      day: '31',
      now: nov,
      newId: _id,
    );
    expect(setupPayments(s.raw, nov).single.due, DateTime(2026, 11, 30));
    final last = DateTime(2026, 12, 31, 20);
    final t = _fresh();
    setupConfirmBills(
      t.raw,
      none: false,
      rows: [(type: '', name: 'Rent', amount: '1200', day: '31')],
      now: last,
      newId: _id,
    );
    setupSetNudge(t.raw, setupPayments(t.raw, last).single.ref, last);
    final n = setupNudge(t.raw, last)!;
    expect(n.title, 'Rent was due yesterday');
    expect(n.open, '');
    (t.raw['expenses'] as List).single['paidDate'] = '2026-12-31';
    expect(setupNudge(t.raw, last), isNull);
  });

  testWidgets('a day typed for a one-off never lands on a bill', (
    tester,
  ) async {
    final v = await _pump(tester, MemoryReminderScheduler());
    await _tap(tester, 'setup-next');
    await _tap(tester, 'setup-once-roadtax');
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('setup-next-day')),
        matching: find.byType(TextField),
      ),
      '20',
    );
    _bill(v.state, 'Rent', '1200', '15');
    await _tap(tester, 'setup-back');
    await _tap(tester, 'setup-next');
    expect(find.text('Your next payment'), findsOneWidget);
    await _tap(tester, 'setup-next');
    expect((v.state.raw['expenses'] as List).single['day'], 15);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a bill from the setup: Remind me, and it is scheduled', (
    tester,
  ) async {
    final phone = MemoryReminderScheduler(allowed: false, answer: true);
    final v = await _pump(tester, phone, bill: true);
    await _tap(tester, 'setup-next');
    expect(find.text('Your next payment'), findsOneWidget);
    expect(find.text('Rent is due in 4 days'), findsOneWidget);
    expect(find.text('Remind me'), findsOneWidget);
    await _tap(tester, 'setup-next');
    final o = v.state.raw['onboard'] as Map;
    expect((o['a'] as Map)['reminders'], 'on');
    expect((o['nudge'] as Map)['day'], '2026-12-10');
    // Nothing else to help with here: straight to Kira's page.
    expect(find.byKey(const Key('setup-title-kira')), findsOneWidget);
    await _tap(tester, 'setup-back');
    expect(find.byKey(const Key('setup-next-later')), findsNothing);
    expect(find.text('Continue'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a phone that says no is told where to turn them on', (
    tester,
  ) async {
    final v = await _pump(
      tester,
      MemoryReminderScheduler(allowed: false, answer: false),
      bill: true,
    );
    await _tap(tester, 'setup-next');
    await _tap(tester, 'setup-next');
    expect(find.textContaining('Notifications are off'), findsOneWidget);
    expect((v.state.raw['onboard'] as Map)['step'], 'next');
    await _tap(tester, 'setup-next');
    expect(find.byKey(const Key('setup-title-kira')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Not now sets nothing', (tester) async {
    final v = await _pump(tester, MemoryReminderScheduler(), bill: true);
    await _tap(tester, 'setup-next');
    await _tap(tester, 'setup-next-later');
    expect((v.state.raw['onboard'] as Map)['nudge'], isNull);
    expect(find.byKey(const Key('setup-title-kira')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('nothing owed: one thing coming up, or nothing right now', (
    tester,
  ) async {
    final v = await _pump(tester, MemoryReminderScheduler());
    await _tap(tester, 'setup-next');
    expect(find.text('Anything coming up to pay?'), findsOneWidget);
    expect(find.text('Nothing right now'), findsOneWidget);
    await _tap(tester, 'setup-next');
    expect(
      find.text('Say what it is, or tap Nothing right now.'),
      findsOneWidget,
    );
    await _tap(tester, 'setup-once-roadtax');
    await tester.enterText(find.byKey(const Key('setup-once-amount')), '90');
    await tester.pumpAndSettle();
    expect(find.text('Nothing right now'), findsNothing);
    await _tap(tester, 'setup-next');
    expect((v.state.raw['expenses'] as List).single['name'], 'Road tax');
    expect(find.byKey(const Key('setup-title-kira')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('nothing right now still leaves reminders to the helpers', (
    tester,
  ) async {
    final v = await _pump(tester, MemoryReminderScheduler());
    await _tap(tester, 'setup-next');
    await _tap(tester, 'setup-none');
    expect(find.byKey(const Key('setup-perm-reminders')), findsOneWidget);
    expect(v.state.raw['expenses'], isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });
}
