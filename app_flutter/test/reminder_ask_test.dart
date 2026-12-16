import 'package:duitful/data/reminders.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/reminders/reminder_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);
final threeDaysAgo = DateTime(2026, 12, 8, 20).millisecondsSinceEpoch;

DuitfulState dueState() {
  final s = sampleState(now);
  s.raw['firstRunAt'] = threeDaysAgo;
  s.raw['reminderAskDone'] = false;
  s.raw['debts'] = [
    {'id': 'd1', 'name': 'Car loan', 'balance': 3800, 'dueDay': 7},
    {'id': 'd2', 'name': 'Phone plan', 'balance': 600},
  ];
  s.raw['expenses'] = [
    {'id': 'e1', 'name': 'Rent', 'amount': 900, 'month': '2026-12'},
    {'id': 'e2', 'name': 'Old bill', 'amount': 50, 'month': '2026-11'},
  ];
  return s;
}

Future<VaultController> pump(
  WidgetTester tester,
  DuitfulState s,
  MemoryReminderScheduler phone,
) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
  addTearDown(tester.view.reset);
  final v = VaultController.unlocked(s)..reminders = ReminderSync(phone);
  await tester.pumpWidget(
    DuitfulApp(vault: v, now: now, themeMode: ThemeMode.light),
  );
  await tester.pumpAndSettle();
  return v;
}

void main() {
  group('when it asks', () {
    test('day 3, with something that could remind, once', () {
      final s = dueState();
      expect(reminderAskDue(s, now), isTrue);
      s.raw['firstRunAt'] = DateTime(2026, 12, 9, 23).millisecondsSinceEpoch;
      expect(reminderAskDue(s, now), isFalse);
      s.raw['firstRunAt'] = threeDaysAgo;
      s.raw['reminderAskDone'] = true;
      expect(reminderAskDue(s, now), isFalse);
      final empty = DuitfulState.empty()..raw['firstRunAt'] = threeDaysAgo;
      expect(reminderAskDue(empty, now), isFalse);
    });

    test('firstRunAt comes from the trial, else today', () {
      final s = DuitfulState.empty()..raw['proTrialStartedAt'] = 1234;
      expect(ensureFirstRun(s, now), isTrue);
      expect(s.raw['firstRunAt'], 1234);
      expect(ensureFirstRun(s, now), isFalse);
      final t = DuitfulState.empty();
      ensureFirstRun(t, now);
      expect(t.raw['firstRunAt'], now.millisecondsSinceEpoch);
    });

    test('the undated rows: debts owed and this month’s bills', () {
      final rows = reminderAskUndated(dueState(), now);
      expect(rows.map((r) => r.name), ['Phone plan', 'Rent']);
    });
  });

  testWidgets('yes → allowed → the missing days → reminders', (tester) async {
    final phone = MemoryReminderScheduler();
    final v = await pump(tester, dueState(), phone);
    expect(
      find.text('Want a nudge on the day payments are due?'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const Key('reminder-ask-yes')));
    await tester.tap(find.byKey(const Key('reminder-ask-yes')));
    await tester.pumpAndSettle();
    expect(phone.allowed, isTrue);
    expect(
      find.text('Reminders are on. When is each one due?'),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const Key('reminder-ask-day-d2')), '18');
    await tester.enterText(find.byKey(const Key('reminder-ask-day-e1')), '40');
    await tester.ensureVisible(find.byKey(const Key('reminder-ask-save')));
    await tester.tap(find.byKey(const Key('reminder-ask-save')));
    await tester.pumpAndSettle();
    expect(find.text('1 reminder set — 9am on the day.'), findsOneWidget);
    expect(find.byKey(const Key('reminder-ask')), findsNothing);
    expect(v.state.debts[1]['dueDay'], 18);
    expect(v.state.expenses[0]['day'], isNull);
    expect(v.state.raw['reminderAskDone'], isTrue);
    await tester.runAsync(() => v.reminders!.sync(v.state));
    expect(
      phone.pending.map((r) => r.title),
      contains('Phone plan — due today'),
    );
  });

  testWidgets('refused by the phone: says how to fix it', (tester) async {
    final phone = MemoryReminderScheduler(answer: false);
    final v = await pump(tester, dueState(), phone);
    await tester.ensureVisible(find.byKey(const Key('reminder-ask-yes')));
    await tester.tap(find.byKey(const Key('reminder-ask-yes')));
    await tester.pumpAndSettle();
    expect(find.text('Reminders can’t reach you yet'), findsOneWidget);
    expect(v.state.raw['reminderAskDone'], isTrue);
    await tester.tap(find.byKey(const Key('reminder-ask-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reminder-ask')), findsNothing);
  });

  testWidgets('Not now', (tester) async {
    final phone = MemoryReminderScheduler();
    final v = await pump(tester, dueState(), phone);
    await tester.ensureVisible(find.byKey(const Key('reminder-ask-no')));
    await tester.tap(find.byKey(const Key('reminder-ask-no')));
    await tester.pumpAndSettle();
    expect(v.state.raw['reminderAskDone'], isTrue);
    expect(
      find.text('No reminders. You can turn them on in Settings → Reminders.'),
      findsOneWidget,
    );
  });

  testWidgets('already allowed: nothing to ask', (tester) async {
    final allowed = MemoryReminderScheduler(allowed: true);
    final w = await pump(tester, dueState(), allowed);
    expect(find.byKey(const Key('reminder-ask')), findsNothing);
    expect(w.state.raw['reminderAskDone'], isTrue);
  });
}
