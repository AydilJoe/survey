import 'package:duitful/data/ledger.dart';
import 'package:duitful/data/reminders.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/reminders/reminder_sync.dart';
import 'package:duitful/split/split_core.dart';
import 'package:duitful/split/split_recurring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

DuitfulState vault({
  List<Json> debts = const [],
  List<Json> expenses = const [],
  List<Json> income = const [],
}) {
  final s = DuitfulState.empty();
  // The evening check-in has its own tests (streak_test.dart).
  (s.raw['streak'] as Map)['reminder'] = false;
  s.raw['debts'] = [...debts];
  s.raw['expenses'] = [...expenses];
  s.raw['income'] = [...income];
  return s;
}

void main() {
  group('buildReminders', () {
    test('debts, bills and pay days, as the web words them', () {
      final list = buildReminders(
        vault(
          debts: [
            {'name': 'Car loan', 'dueDay': 7, 'installment': 480},
            {'name': 'Card', 'dueDay': 25, 'minPayment': 231},
            {'name': 'PTPTN', 'dueDay': 13},
            {'name': 'No day', 'minPayment': 50},
          ],
          expenses: [
            {'name': 'Rent', 'amount': 900, 'day': 1, 'month': '2026-12'},
          ],
          income: [
            {'name': 'Salary', 'amount': 5200, 'day': 25, 'month': '2026-12'},
          ],
        ),
      );
      expect(list.map((r) => [r.day, r.title, r.body]).toList(), [
        [7, 'Car loan — due today', 'Min payment RM 480.00'],
        [25, 'Card — due today', 'Min payment RM 231.00'],
        [13, 'PTPTN — due today', 'Payment due today'],
        [1, 'Rent — bill due', 'RM 900.00'],
        [25, 'Pay day — Salary', 'RM 5,200.00 expected'],
      ]);
      expect(list.map((r) => r.id), [1, 2, 3, 4, 5]);
    });

    test(
      'a bill repeated every month is one reminder, with the newest figure',
      () {
        final list = buildReminders(
          vault(
            expenses: [
              {'name': 'Internet', 'amount': 129, 'day': 8, 'month': '2026-10'},
              {'name': 'Internet', 'amount': 139, 'day': 8, 'month': '2026-12'},
              {'name': 'Internet', 'amount': 129, 'day': 8, 'month': '2026-11'},
              {
                'name': 'Rent share',
                'amount': 450,
                'day': 1,
                'month': '2026-12',
                'splitRecurringId': 'rs1',
              },
            ],
          ),
        );
        expect(list.length, 1);
        expect(list.single.body, 'RM 139.00');
      },
    );

    test('bad days are skipped and the list stops at 60', () {
      final list = buildReminders(
        vault(
          expenses: [
            for (final d in [0, 32, -1, 'x', 2.5, null])
              {'name': 'Odd $d', 'amount': 1, 'day': d, 'month': '2026-12'},
            for (var i = 0; i < 80; i++)
              {
                'name': 'Bill $i',
                'amount': 1,
                'day': 1 + i % 28,
                'month': '2026-12',
              },
          ],
        ),
      );
      expect(list.length, kReminderCap);
      expect(list.any((r) => r.title.startsWith('Odd')), isFalse);
    });

    test('split due dates and unsent recurring months, once at 9am', () {
      final now = DateTime(2026, 12, 10, 12);
      final s = vault();
      s.raw['split'] = {
        'out': [
          {
            'id': 'r1',
            'title': 'Dinner',
            'date': '2026-12-01',
            'dueDate': '2026-12-20',
            'people': [
              {'id': 'p1', 'name': 'Siti', 'amount': 30, 'status': 'open'},
              {'id': 'p2', 'name': 'Raj', 'amount': 30, 'status': 'paid'},
            ],
          },
          {
            'id': 'r2',
            'title': 'Old',
            'date': '2026-11-01',
            'dueDate': '2026-12-01',
            'people': [
              {'id': 'p3', 'name': 'Ali', 'amount': 10, 'status': 'open'},
            ],
          },
        ],
      };
      final rs = RsBook(SplitBook(s, now: now)).save(
        RsInput(
          name: 'Rent',
          total: 900,
          dueDay: 15,
          from: '2026-12',
          people: [RsPersonInput(name: 'Mei')],
        ),
      );
      expect(rs.error, isNull);
      final list = buildReminders(s, now: now);
      final once = list.where((r) => r.at != null).toList();
      expect(once.map((r) => [r.at, r.title, r.body]).toList(), [
        [
          DateTime(2026, 12, 20, 9),
          'Siti — due today',
          'RM\u00a030.00 owed to you · Dinner',
        ],
        [
          DateTime(2026, 12, 15, 9),
          'Rent · Dec — due today',
          'Send 1 request in Duitful',
        ],
        [
          DateTime(2027, 1, 15, 9),
          'Rent · Jan 2027 — due today',
          'Send 1 request in Duitful',
        ],
      ]);
    });

    test('a debt with nothing left never reminds', () {
      final list = buildReminders(
        vault(
          debts: [
            {'id': 'a', 'name': 'Done', 'dueDay': 7, 'balance': 0},
            {'id': 'b', 'name': 'Owed', 'dueDay': 7, 'balance': 10},
          ],
        ),
      );
      expect(list.single.title, 'Owed — due today');
      expect(list.single.open, 'debt:b');
    });

    test('paid this month: the due day still ahead waits for the next', () {
      final now = DateTime(2026, 12, 5, 12);
      final s = vault(
        debts: [
          {'id': 'car', 'name': 'Car', 'dueDay': 7, 'balance': 900},
          {'id': 'card', 'name': 'Card', 'dueDay': 3, 'balance': 900},
          {'id': 'late', 'name': 'Loan', 'dueDay': 31, 'balance': 900},
        ],
        expenses: [
          {
            'id': 'n12',
            'name': 'Netflix',
            'amount': 55,
            'day': 9,
            'month': '2026-12',
            'paidDate': '2026-12-04',
          },
          {
            'id': 'n11',
            'name': 'Netflix',
            'amount': 55,
            'day': 9,
            'month': '2026-11',
          },
        ],
      );
      s.raw['dailyExpenses'] = [
        for (final id in ['car', 'card', 'late'])
          {
            'id': 'p-$id',
            'kind': 'debt',
            'debtId': id,
            'date': '2026-12-02',
            'amount': 50,
          },
      ];
      final list = buildReminders(s, now: now);
      expect(kPaidAheadMonths, 6);
      expect(
        [for (final r in list) (r.title, r.at, r.day)],
        [
          for (var m = 1; m <= 6; m++)
            ('Car — due today', DateTime(2027, m, 7, 9), 0),
          // Its day has passed: the monthly reminder starts next month anyway.
          ('Card — due today', null, 3),
          // The next six months that have a 31st.
          for (final m in [1, 3, 5, 7, 8, 10])
            ('Loan — due today', DateTime(2027, m, 31, 9), 0),
          for (var m = 1; m <= 6; m++)
            ('Netflix — bill due', DateTime(2027, m, 9, 9), 0),
        ],
      );
      expect(list.map((r) => r.id).toSet().length, list.length);
    });

    test('a part payment still reminds on the due day', () {
      final now = DateTime(2026, 12, 5, 12);
      final s = vault(
        debts: [
          {
            'id': 'card',
            'name': 'Card',
            'dueDay': 25,
            'balance': 900,
            'minPayment': 200,
          },
          {
            'id': 'car',
            'name': 'Car',
            'dueDay': 25,
            'balance': 900,
            'minPayment': 200,
          },
          {
            'id': 'last',
            'name': 'Last bit',
            'dueDay': 25,
            'balance': 0,
            'minPayment': 200,
          },
        ],
      );
      s.raw['dailyExpenses'] = [
        {
          'id': 'p1',
          'kind': 'debt',
          'debtId': 'card',
          'date': '2026-12-03',
          'amount': 50,
        },
        {
          'id': 'p2',
          'kind': 'debt',
          'debtId': 'car',
          'date': '2026-12-03',
          'amount': 200,
        },
      ];
      expect(debtStillDue(s.raw, s.debts[0], '2026-12'), isTrue);
      expect(debtStillDue(s.raw, s.debts[1], '2026-12'), isFalse);
      expect(debtStillDue(s.raw, s.debts[2], '2026-12'), isFalse);
      final list = buildReminders(s, now: now);
      // RM 150 of the card's RM 200 is still to pay: its reminder repeats
      // from this month's 25th. The car is paid: it waits for January.
      expect(
        [for (final r in list.where((r) => r.title.startsWith('Card'))) r.at],
        [null],
      );
      expect(
        list.where((r) => r.title.startsWith('Car ')).first.at,
        DateTime(2027, 1, 25, 9),
      );
      expect(list.where((r) => r.title.startsWith('Last')), isEmpty);
      final up = upcomingReminders(s, DateTime(2026, 12, 24, 9));
      expect([for (final u in up) u.id], ['card']);
    });

    test('a long list of bills leaves room for the evening check-ins', () {
      final s = vault(
        expenses: [
          for (var i = 0; i < 80; i++)
            {
              'name': 'Bill $i',
              'amount': 1,
              'day': 1 + i % 28,
              'month': '2026-12',
            },
        ],
      );
      (s.raw['streak'] as Map)['reminder'] = true;
      final list = buildReminders(s, now: DateTime(2026, 12, 10, 9));
      expect(list.length, kReminderCap);
      expect(list.where((r) => r.at?.hour == 20).length, 5);
    });

    test('a tap names a debt or a bill, and nothing else', () {
      expect(reminderTarget('debt:d-1'), (ReminderOpen.debt, 'd-1'));
      expect(reminderTarget('bill:x:y'), (ReminderOpen.bill, 'x:y'));
      for (final bad in [null, '', 'debt:', 'https://x', 'goal:1']) {
        expect(reminderTarget(bad), isNull, reason: '$bad');
      }
    });

    test("an old bill id finds this month's copy by name", () {
      final s = vault(
        expenses: [
          {'id': 'old', 'name': 'Rent', 'amount': 900, 'month': '2026-11'},
          {'id': 'new', 'name': 'Rent', 'amount': 950, 'month': '2026-12'},
          {'id': 'gone', 'name': 'Gym', 'amount': 90, 'month': '2026-11'},
        ],
      );
      final now = DateTime(2026, 12, 10);
      expect(billToPay(s, 'old', now)?['id'], 'new');
      expect(billToPay(s, 'new', now)?['id'], 'new');
      expect(billToPay(s, 'gone', now), isNull);
      expect(billToPay(s, 'nope', now), isNull);
    });

    test('days ahead and the on / off switch', () {
      final s = DuitfulState.empty();
      expect(remindersDaysAhead(s), 3);
      expect(remindersEnabled(s), isTrue);
      s.raw['reminders'] = {'daysAhead': 45, 'enabled': false};
      expect(remindersDaysAhead(s), 31);
      expect(remindersEnabled(s), isFalse);
      s.raw['reminders'] = {'daysAhead': 0};
      expect(remindersDaysAhead(s), 0);
    });
  });

  group('scheduling', () {
    setUpAll(tzdata.initializeTimeZones);

    test('the next 9am on the day, skipping months without it', () {
      final kl = tz.getLocation('Asia/Kuala_Lumpur');
      final now = tz.TZDateTime(kl, 2027, 1, 31, 10);
      expect(nextMonthly(now, 31), tz.TZDateTime(kl, 2027, 3, 31, 9));
      expect(nextMonthly(now, 1), tz.TZDateTime(kl, 2027, 2, 1, 9));
      final early = tz.TZDateTime(kl, 2027, 1, 31, 8);
      expect(nextMonthly(early, 31), tz.TZDateTime(kl, 2027, 1, 31, 9));
    });

    test(
      'never asks by itself; Allow asks; nothing new, nothing redone',
      () async {
        final phone = MemoryReminderScheduler();
        final sync = ReminderSync(phone);
        final s = vault(
          debts: [
            {'name': 'Car loan', 'dueDay': 7, 'installment': 480},
          ],
        );
        expect(await sync.sync(s), isFalse);
        expect(phone.replaced, 0);
        expect(await sync.sync(s, ask: true), isTrue);
        expect(phone.pending.single.title, 'Car loan — due today');
        expect(await sync.sync(s), isTrue);
        expect(phone.replaced, 1);
        s.raw['reminders'] = {'enabled': false};
        await sync.sync(s);
        expect(phone.pending, isEmpty);
      },
    );

    test('a refused ask schedules nothing', () async {
      final phone = MemoryReminderScheduler(answer: false);
      expect(await ReminderSync(phone).sync(vault(), ask: true), isFalse);
      expect(phone.replaced, 0);
    });

    test('changes are batched', () async {
      final phone = MemoryReminderScheduler(allowed: true);
      final sync = ReminderSync(phone, delay: const Duration(milliseconds: 20));
      final s = vault();
      sync.request(s);
      sync.request(s);
      sync.request(s);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(phone.replaced, 1);
    });
  });
}
