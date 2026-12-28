// "Count only my share" (split_mine.dart) and where a repayment landed: the
// spending, the wallets and the income after every step that touches a bill.
import 'dart:convert';
import 'dart:math';

import 'package:duitful/data/coerce.dart';
import 'package:duitful/data/csv.dart';
import 'package:duitful/data/entries.dart';
import 'package:duitful/data/monthly.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/upkeep.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/wallets.dart';
import 'package:duitful/entries/entry_edit_sheet.dart';
import 'package:duitful/main.dart';
import 'package:duitful/scan/scan_data.dart' show scanDuplicateOf;
import 'package:duitful/split/split_compose.dart';
import 'package:duitful/split/split_core.dart';
import 'package:duitful/split/split_mine.dart';
import 'package:duitful/split/split_share_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);
const today = '2026-12-10';

Json _wallet(String id, String name, num opening) => {
  'id': id,
  'name': name,
  'type': 'bank',
  'opening': opening,
  'openingDate': '2026-12-01',
};

DuitfulState _state() => DuitfulState.empty()
  ..raw['wallets'] = [_wallet('w1', 'Maybank', 500), _wallet('w2', 'TNG', 20)]
  ..raw['income'] = <Json>[]
  ..raw['dailyExpenses'] = <Json>[];

double _bal(DuitfulState s, String id) =>
    walletBalance(s.raw, walletById(s.raw, id)!, '2026-12-31');

/// RM 90 dinner from w1, thirds with Siti and Raj.
Json _dinner(DuitfulState s, {bool mine = true}) {
  final b = SplitBook(s, now: now);
  final d = SplitDraft(date: today, title: 'Dinner', total: 90, walletId: 'w1')
    ..onlyMine = mine;
  d.people.first.name = 'Siti';
  d.people.add(d.newPerson()..name = 'Raj');
  d.applyAutoEqual();
  return (splitSaveDraft(b, d) as SplitSaved).record;
}

String _pid(Json rec, int i) => '${SplitBook.peopleOf(rec)[i]['id']}';

void main() {
  test('off is today: the whole bill, and repayments as income', () {
    final s = _state();
    final rec = _dinner(s, mine: false);
    expect(rec.containsKey('onlyMine'), isFalse);
    expect(s.dailyExpenses.single['amount'], 90);
    SplitBook(s, now: now).recordRepayment(_pid(rec, 0), 30, today);
    renderUpkeep(s, now);
    expect(s.income, hasLength(1));
    expect(s.raw['walletMoves'], isEmpty);
    expect(_bal(s, 'w1'), 440);
  });

  test('on: spending is the share, the wallet still paid it all', () {
    final s = _state();
    final rec = _dinner(s);
    expect(s.dailyExpenses.single['amount'], 30);
    expect(_bal(s, 'w1'), 410);
    final b = SplitBook(s, now: now);

    // Part, into the other wallet, next month.
    final part = b.recordRepayment(
      _pid(rec, 0),
      10,
      '2026-12-28',
      walletId: 'w2',
    )!;
    expect(part.onlyMine, isTrue);
    expect(part.income, isNull);
    expect(s.income, isEmpty);
    expect(s.dailyExpenses.single['amount'], 30);
    expect(_bal(s, 'w2'), 30);
    expect(_bal(s, 'w1'), 410);

    // The rest, by the default: the wallet that paid.
    b.recordRepayment(_pid(rec, 0), 20, today);
    b.recordRepayment(_pid(rec, 1), 30, today);
    expect(_bal(s, 'w1'), 460);
    expect(_bal(s, 'w1') + _bal(s, 'w2'), 500 + 20 - 30);
    expect(s.income, isEmpty);

    // Nothing drifts, however often it is checked.
    final before = jsonEncode(s.raw);
    renderUpkeep(s, now);
    final once = jsonEncode(s.raw['walletMoves']);
    renderUpkeep(s, now);
    expect(jsonEncode(s.raw['walletMoves']), once);
    expect(jsonDecode(before)['walletMoves'], jsonDecode(once));
  });

  test('what they never pay comes back into spending', () {
    final s = _state();
    final rec = _dinner(s);
    final b = SplitBook(s, now: now);
    b.recordRepayment(_pid(rec, 0), 10, today);
    b.cancelPerson(_pid(rec, 0));
    expect(s.dailyExpenses.single['amount'], 50);
    expect(_bal(s, 'w1'), 420);
    // Sen let go when settling count too.
    b.settleFromPayment(_pid(rec, 1), 29.5, today);
    expect(s.dailyExpenses.single['amount'], 50.5);
    expect(_bal(s, 'w1'), 449.5);
  });

  test('switching a bill over, and back, loses nothing', () {
    final s = _state();
    final rec = _dinner(s, mine: false);
    final b = SplitBook(s, now: now);
    b.recordRepayment(_pid(rec, 0), 30, today, walletId: 'w2');
    s.raw['income'].add({'id': 'pay', 'name': 'Salary', 'amount': 1000});
    expect(mineAllowed(s.raw, rec), isTrue);
    b.countOnlyMine(rec, true);
    expect(s.dailyExpenses.single['amount'], 30);
    expect([for (final i in s.income) i['id']], ['pay']);
    expect(_bal(s, 'w1'), 410);
    expect(_bal(s, 'w2'), 50);
    b.countOnlyMine(rec, false);
    expect(rec.containsKey('onlyMine'), isFalse);
    expect(s.dailyExpenses.single['amount'], 90);
    expect(s.raw['walletMoves'], isEmpty);
    final back = s.income.last;
    expect(back['category'], 'Split repayment');
    expect(back['amount'], 30);
    expect(back['walletId'], 'w2');
    expect(_bal(s, 'w1'), 410);
    expect(_bal(s, 'w2'), 50);
  });

  test('a spend edited, moved, deleted and put back carries the split', () {
    final s = _state();
    final rec = _dinner(s);
    final id = '${s.dailyExpenses.single['id']}';
    final f = EntryEditForm.of(s.raw, s.dailyExpenses.single, now);
    // The bill was RM 99: the share typed is 39.
    expect(
      saveEntryEdit(s.raw, id, f.copyWith(amount: '39', wallet: 'w2')),
      isNull,
    );
    renderUpkeep(s, now);
    expect((rec['onlyMine'] as Map)['full'], 99);
    expect(s.dailyExpenses.single['amount'], 39);
    expect(_bal(s, 'w1'), 500);
    expect(_bal(s, 'w2'), 20 - 99);
    final gone = deleteEntry(s.raw, id)!;
    renderUpkeep(s, now);
    expect(_bal(s, 'w2'), 20);
    gone.undo(s.raw);
    renderUpkeep(s, now);
    expect(_bal(s, 'w2'), 20 - 99);
    expect(s.dailyExpenses.single['amount'], 39);
  });

  test('a card was charged the whole bill, and gets all of it back', () {
    final s = _state()
      ..raw['debts'] = [
        {'id': 'c1', 'name': 'Card', 'kind': 'standard', 'balance': 190},
      ];
    final rec = _dinner(s);
    final e = s.dailyExpenses.single..remove('walletId');
    e['cardDebtId'] = 'c1';
    renderUpkeep(s, now);
    expect((s.raw['debts'] as List).single['balance'], 190);
    expect(mineOthers(rec), 60);
    final gone = deleteEntry(s.raw, '${e['id']}')!;
    expect((s.raw['debts'] as List).single['balance'], 100);
    gone.undo(s.raw);
    expect((s.raw['debts'] as List).single['balance'], 190);
  });

  test('it survives a save, a CSV there and back, and a bill that goes', () {
    final s = _state();
    final rec = _dinner(s);
    final b = SplitBook(s, now: now);
    b.recordRepayment(_pid(rec, 0), 30, today, walletId: 'w2');
    renderUpkeep(s, now);
    final again = Coercer(now: now).coerceSplit(s.raw['split']);
    expect((again['out'] as List).single['onlyMine'], rec['onlyMine']);

    final csv = toCsv(s.raw);
    final t = DuitfulState(fromCsv(csv, coercer: Coercer(now: now)).state);
    renderUpkeep(t, now);
    renderUpkeep(t, now);
    expect(t.dailyExpenses.single['amount'], 30);
    expect(_bal(t, 'w1'), _bal(s, 'w1'));
    expect(_bal(t, 'w2'), _bal(s, 'w2'));
    expect(t.raw['walletMoves'], hasLength(2));

    (SplitBook(s, now: now).split['out'] as List).clear();
    renderUpkeep(s, now);
    expect(s.raw['walletMoves'], isEmpty);
  });

  test('a share of nothing stays an entry, and can be edited', () {
    final s = _state();
    final b = SplitBook(s, now: now);
    final d = SplitDraft(date: today, title: 'Tickets', total: 50)
      ..walletId = 'w1'
      ..onlyMine = true;
    d.people.first
      ..name = 'Siti'
      ..amount = 50;
    splitSaveDraft(b, d);
    expect(s.dailyExpenses.single['amount'], 0);
    expect(_bal(s, 'w1'), 450);
    final e = s.dailyExpenses.single;
    final f = EntryEditForm.of(s.raw, e, now).copyWith(note: 'Concert');
    expect(saveEntryEdit(s.raw, '${e['id']}', f), isNull);
    final t = DuitfulState(
      fromCsv(toCsv(s.raw), coercer: Coercer(now: now)).state,
    );
    renderUpkeep(t, now);
    expect(t.dailyExpenses.single['note'], 'Concert');
    expect(_bal(t, 'w1'), 450);
  });

  test('an app that does not know the switch still adds up', () {
    final s = _state();
    final rec = _dinner(s);
    SplitBook(s, now: now).recordRepayment(_pid(rec, 0), 30, today);
    rec.remove('onlyMine');
    expect(s.dailyExpenses.single['amount'], 30);
    expect(_bal(s, 'w1'), 440);
    // There, the other one paid back too: income, as that app does it.
    final b = SplitBook(s, now: now);
    b.recordRepayment(_pid(rec, 1), 30, today, walletId: 'w2');
    expect(s.income, hasLength(1));
    expect(_bal(s, 'w2'), 50);
    // Back here the switch is taken up again, and nothing is counted twice.
    renderUpkeep(s, now);
    expect(rec['onlyMine'], {'full': 90, 'share': 30});
    expect(s.income, isEmpty);
    expect(s.dailyExpenses.single['amount'], 30);
    expect(_bal(s, 'w1'), 440);
    expect(_bal(s, 'w2'), 50);
    expect(s.raw['walletMoves'], hasLength(3));
    b.countOnlyMine(rec, false);
    expect(s.dailyExpenses.single['amount'], 90);
    expect(_bal(s, 'w1'), 440);
    expect(_bal(s, 'w2'), 50);
  });

  test('a share with nothing to tell its whole by is not switched on', () {
    // No wallet, so no move: an older app leaves only the share.
    final s = _state()..raw['wallets'] = <Json>[];
    final rec = _dinner(s)..remove('onlyMine');
    renderUpkeep(s, now);
    expect(s.dailyExpenses.single['amount'], 30);
    expect(mineAllowed(s.raw, rec), isFalse);
    SplitBook(s, now: now).countOnlyMine(rec, true);
    expect(s.dailyExpenses.single['amount'], 30);
  });

  test('income rows corrected by hand, and two alike, keep their wallets', () {
    final s = _state();
    final rec = _dinner(s, mine: false);
    final b = SplitBook(s, now: now);
    b.recordRepayment(_pid(rec, 0), 10, today, walletId: 'w1');
    b.recordRepayment(_pid(rec, 0), 10, today, walletId: 'w2');
    b.recordRepayment(_pid(rec, 1), 30, today, walletId: 'w1');
    // The last one landed a day before.
    s.income.last['day'] = 9;
    expect([_bal(s, 'w1'), _bal(s, 'w2')], [450, 30]);
    final list = repaymentsOfEntry(s.raw, '${rec['expenseId']}');
    expect(list, hasLength(3));
    setRepaymentWallet(s.raw, list.last, 'w2', now);
    expect([_bal(s, 'w1'), _bal(s, 'w2')], [420, 60]);
    b.countOnlyMine(rec, true);
    expect([_bal(s, 'w1'), _bal(s, 'w2')], [420, 60]);
    setRepaymentWallet(s.raw, list[1], 'w1', now);
    expect([_bal(s, 'w1'), _bal(s, 'w2')], [430, 50]);
    b.countOnlyMine(rec, false);
    expect([_bal(s, 'w1'), _bal(s, 'w2')], [430, 50]);
    // An amount corrected: which figure is right is theirs to say first.
    s.income.last['amount'] = 25;
    expect(mineAllowed(s.raw, rec), isFalse);
    // One deleted is in no wallet, and stays out.
    s.income.removeLast();
    expect(mineAllowed(s.raw, rec), isTrue);
    final was = [_bal(s, 'w1'), _bal(s, 'w2')];
    b.countOnlyMine(rec, true);
    expect([_bal(s, 'w1'), _bal(s, 'w2')], was);
  });

  test('a long name and title come back from a CSV as one move', () {
    for (var n = 0; n < 12; n++) {
      final s = _state();
      final b = SplitBook(s, now: now);
      final d = SplitDraft(
        date: today,
        title: 'Birthday dinner for Kak Long at Village 🎂🎂 Uptown',
        total: 60,
        walletId: 'w1',
      )..onlyMine = true;
      d.people.first.name = 'Siti Nurhaliza Ahmad${'x' * n}';
      d.applyAutoEqual();
      final rec = (splitSaveDraft(b, d) as SplitSaved).record;
      b.recordRepayment(_pid(rec, 0), 30, today, walletId: 'w1');
      final t = DuitfulState(
        fromCsv(toCsv(s.raw), coercer: Coercer(now: now)).state,
      );
      renderUpkeep(t, now);
      expect(t.raw['walletMoves'], hasLength(2), reason: '$n');
      expect(_bal(t, 'w1'), 470, reason: '$n');
    }
  });

  test('any order of steps: both ways of counting leave the same wallets', () {
    final r = Random(7);
    for (var run = 0; run < 400; run++) {
      final on = _state(), off = _state();
      final a = _dinner(on), z = _dinner(off, mine: false);
      final log = <String>[];
      for (var step = 0; step < 14; step++) {
        final who = r.nextInt(2), what = r.nextInt(8);
        final amount = 1 + r.nextInt(2500) / 100;
        final day = '2026-12-${10 + r.nextInt(15)}';
        final wid = ['w1', 'w2', ''][r.nextInt(3)];
        log.add('$what $who $amount $day $wid');
        for (final (s, rec) in [(on, a), (off, z)]) {
          final b = SplitBook(s, now: now);
          final id = '${rec['expenseId']}';
          switch (what) {
            case 0 || 1 || 2:
              b.recordRepayment(_pid(rec, who), amount, day, walletId: wid);
            case 3:
              final list = repaymentsOfEntry(s.raw, id);
              if (list.isNotEmpty) {
                final x = list[(amount * 100).round() % list.length];
                setRepaymentWallet(s.raw, x, wid, now);
              }
            case 4:
              final e = entryById(s.raw, id)!;
              final f = EntryEditForm.of(s.raw, e, now);
              saveEntryEdit(s.raw, id, f.copyWith(date: day, wallet: wid));
            case 5 when step > 9:
              b.cancelPerson(_pid(rec, who));
            case 6:
              final gone = deleteEntry(s.raw, id)!;
              renderUpkeep(s, now);
              gone.undo(s.raw);
            case 7 when s == on:
              b.countOnlyMine(rec, !isMine(rec));
          }
          renderUpkeep(s, now);
        }
        for (final w in ['w1', 'w2']) {
          expect(
            _bal(on, w),
            closeTo(_bal(off, w), 0.001),
            reason: '$run $w ${log.join(' | ')}',
          );
        }
      }
      // Spending less income is the same either way.
      double net(DuitfulState s) =>
          s.dailyExpenses.fold<double>(0, (t, e) => t + numOf(e['amount'])) -
          s.income.fold<double>(0, (t, e) => t + numOf(e['amount']));
      SplitBook(on, now: now).countOnlyMine(a, false);
      renderUpkeep(on, now);
      expect(net(on), closeTo(net(off), 0.001), reason: '$run');
    }
  });

  test('a deleted spend offers no switch, and a scan knows the whole', () {
    final s = _state();
    final rec = _dinner(s);
    expect(scanDuplicateOf(s.raw, 90, today, ''), isNotNull);
    final gone = deleteEntry(s.raw, '${rec['expenseId']}')!;
    expect(mineAllowed(s.raw, rec), isFalse);
    renderUpkeep(s, now);
    gone.undo(s.raw);
    renderUpkeep(s, now);
    expect(_bal(s, 'w1'), 410);
  });

  test('only a split of a spend, and only once for each', () {
    final s = _state();
    final rec = _dinner(s);
    expect(
      mineAllowed(s.raw, {'kind': 'split', 'expenseId': rec['expenseId']}),
      isFalse,
    );
    expect(mineAllowed(s.raw, {'kind': 'split', 'expenseId': ''}), isFalse);
    expect(mineAllowed(s.raw, {'kind': 'loan', 'expenseId': 'x'}), isFalse);
    // The list says what the whole came to.
    final row = allEntriesView(s.raw, now).days.single.rows.single;
    expect(row.fx, 'Your share of RM\u00a090.00');
    // The wallet says what each move was, and they aren't deleted there.
    final flows = walletFlows(s.raw, walletById(s.raw, 'w1')!, today);
    final out = flows.firstWhere((f) => f.kind == 'split');
    expect(out.label, 'Paid for others · Dinner');
    expect(out.amount, -60);
    expect(out.deletable, isFalse);
  });

  group('where a repayment landed', () {
    test('changed on the spend, with income or without', () {
      for (final mine in [false, true]) {
        final s = _state();
        final rec = _dinner(s, mine: mine);
        SplitBook(s, now: now).recordRepayment(_pid(rec, 0), 30, today);
        expect(_bal(s, 'w1'), 440);
        final r = repaymentsOfEntry(s.raw, '${rec['expenseId']}').single;
        expect(r.name, 'Siti');
        setRepaymentWallet(s.raw, r, 'w2', now);
        renderUpkeep(s, now);
        expect(_bal(s, 'w1'), 410, reason: 'only my share: $mine');
        expect(_bal(s, 'w2'), 50);
        setRepaymentWallet(s.raw, r, '', now);
        renderUpkeep(s, now);
        expect(_bal(s, 'w2'), 20);
        expect(s.income, hasLength(mine ? 0 : 1));
      }
    });

    test('changed on its income row, and the bill follows', () {
      final s = _state();
      final rec = _dinner(s, mine: false);
      SplitBook(s, now: now).recordRepayment(_pid(rec, 0), 30, today);
      final row = s.income.single;
      editFlowRow(
        s.raw,
        FlowKind.income,
        '${row['id']}',
        FlowEditForm.of(row).copyWith(wallet: 'w2', amount: '30'),
      );
      expect(row['walletId'], 'w2');
      final p = SplitBook.peopleOf(rec).first;
      expect((p['repayments'] as List).single['walletId'], 'w2');
      expect(_bal(s, 'w1'), 410);
      expect(_bal(s, 'w2'), 50);
      // Left alone, it stays.
      editFlowRow(s.raw, FlowKind.income, '${row['id']}', FlowEditForm.of(row));
      expect(row['walletId'], 'w2');
    });
  });

  group('on the screen', () {
    Future<void> tap(WidgetTester tester, String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    Future<void> pump(WidgetTester tester, DuitfulState s) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 3200 * 3);
      addTearDown(tester.view.reset);
      textSharer = (_, _) async => true;
      (s.raw['split'] as Map?)?['me'] = 'Aina';
      await tester.pumpWidget(
        DuitfulApp(vault: VaultController.unlocked(s), now: now),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('tab-debts')));
      await tester.pumpAndSettle();
      await tap(tester, 'debts-side-lent');
    }

    Future<void> showIt(WidgetTester tester, DuitfulState s, String id) async {
      final ctx = tester.element(find.byKey(const Key('tab-debts')));
      showEntryEditSheet(ctx, state: s, id: id, now: now);
      await tester.pumpAndSettle();
    }

    testWidgets('the switch, then Mark paid into the wallet picked', (
      tester,
    ) async {
      final s = _state()..raw['walletLast'] = 'w1';
      await pump(tester, s);
      await tap(tester, 'split-compose');
      expect(find.textContaining('is income.'), findsOneWidget);
      await tap(tester, 'split-only-mine');
      await tester.enterText(find.byKey(const Key('split-total')), '60');
      await tap(tester, 'split-next');
      await tester.enterText(
        find.byKey(const Key('split-person-name-0')),
        'Siti',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('not into your income'), findsOneWidget);
      await tap(tester, 'split-save');
      expect(s.dailyExpenses.single['amount'], 30);
      expect(s.raw['splitMineOn'], isTrue);
      await tap(tester, 'split-share-done');

      final id = _pid(SplitBook(s, now: now).outList.single, 0);
      await tap(tester, 'split-mark-paid-$id');
      expect(find.text('Where did it land?'), findsOneWidget);
      await tap(tester, 'split-landed-close');
      expect(SplitBook(s, now: now).openPeople(), hasLength(1));
      await tap(tester, 'split-mark-paid-$id');
      await tap(tester, 'split-landed-w2');
      expect(find.textContaining('paid back'), findsWidgets);
      expect(s.income, isEmpty);
      expect(_bal(s, 'w2'), 50);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('changed later, from the spend', (tester) async {
      final s = _state();
      final rec = _dinner(s);
      SplitBook(s, now: now).recordRepayment(_pid(rec, 0), 30, today);
      await pump(tester, s);
      await showIt(tester, s, '${rec['expenseId']}');
      expect(find.byKey(const Key('entry-edit-share')), findsOneWidget);
      expect(
        find.text('Siti paid back RM\u00a030.00 · landed in'),
        findsOneWidget,
      );
      await tap(tester, 'entry-edit-back-0');
      await tester.tap(find.text('TNG').last);
      await tester.pumpAndSettle();
      await tap(tester, 'entry-edit-save');
      expect(_bal(s, 'w2'), 50);
      expect(_bal(s, 'w1'), 410);
      expect(s.dailyExpenses.single['amount'], 30);
    });

    testWidgets('one wallet or none: Mark paid stays one tap', (tester) async {
      final s = _state()..raw['wallets'] = [_wallet('w1', 'Maybank', 500)];
      final rec = _dinner(s, mine: false);
      await pump(tester, s);
      await tap(tester, 'split-mark-paid-${_pid(rec, 0)}');
      expect(find.byKey(const Key('split-landed-sheet')), findsNothing);
      expect(s.income.single['walletId'], 'w1');
      // The bill's own switch, on a bill made before.
      await tap(tester, 'split-mine-${rec['id']}');
      expect(s.dailyExpenses.single['amount'], 30);
      expect(s.income, isEmpty);
      expect(find.text('Count the whole bill'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
