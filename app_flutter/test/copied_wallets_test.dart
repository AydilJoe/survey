// The one question about salaries and bills that versions before 2.2.2
// copied without their wallet: who gets it, what each answer does to the
// balances, and that it never comes twice.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duitful/data/copied_wallets.dart';
import 'package:duitful/data/js.dart';
import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/monthly.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/wallets.dart';
import 'package:duitful/i18n.dart';
import 'package:duitful/main.dart';
import 'package:duitful/money.dart';
import 'package:duitful/onboarding/copied_wallets_sheet.dart';
import 'package:duitful/reminders/reminder_taps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'upgrade_from_live_test.dart' show fastDerive, lost;

final now = DateTime(2026, 12, 28, 13);

Json row(
  String id,
  String month, {
  String name = 'Salary',
  num amount = 5000,
  int day = 25,
  bool repeat = true,
  String? wallet,
}) => {
  'id': id,
  'name': name,
  'amount': amount,
  'month': month,
  'day': day,
  'repeatNext': repeat,
  'walletId': ?wallet,
};

/// October's salary and rent in Maybank; November and December copied
/// without it, as 2.2.1 did.
Json vault({List<Json> moves = const [], bool archived = false}) =>
    DuitfulState.empty().raw..addAll({
      'lastOpenedMonth': '2026-12',
      'wallets': [
        for (final (id, name) in const [('w1', 'Maybank'), ('w2', 'CIMB')])
          <String, dynamic>{
            'id': id,
            'name': name,
            'type': 'bank',
            'opening': 100,
            'openingDate': '2026-09-01',
            'archived': archived,
          },
      ],
      'walletMoves': <Json>[...moves],
      'income': <Json>[
        row('s10', '2026-10', wallet: 'w1'),
        row('s11', '2026-11'),
        row('s12', '2026-12'),
      ],
      'expenses': <Json>[
        row('r10', '2026-10', name: 'Rent', amount: 1200, day: 1, wallet: 'w1'),
        row('r11', '2026-11', name: 'Rent', amount: 1200, day: 1),
        row('r12', '2026-12', name: 'Rent', amount: 1200, day: 1),
      ],
    });

Json adjust(String date, num amount) => {
  'id': 'a$date',
  'kind': 'adjust',
  'date': date,
  'amount': amount,
  'from': '',
  'to': 'w1',
};

double bal(Json st, [DateTime? at]) => walletBalance(
  st,
  walletById(st, 'w1')!,
  (at ?? now).toIso8601String().substring(0, 10),
);

Json at(Json st, String id) =>
    flowRow(st, FlowKind.income, id) ?? flowRow(st, FlowKind.bill, id)!;

List<String> ids(CopiedRow r) => [for (final x in r.missing) x['id'] as String];

final _sheet = find.byKey(const Key('copied-wallets'));

/// The app started again on the same vault.
VaultController _again(VaultController v) =>
    VaultController.unlocked(v.state)..whatsNew = v.whatsNew;

Future<void> _open(WidgetTester tester, VaultController v) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 780 * 3);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(DuitfulApp(key: UniqueKey(), vault: v, now: now));
  await tester.pumpAndSettle();
  await _wait(tester);
}

Future<void> _wait(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pumpAndSettle();
}

void main() {
  group('who is asked, and about what', () {
    test('the copies, back to the row that had the wallet', () {
      final found = findCopiedRows(vault(), now);
      expect([for (final r in found) r.name], ['Salary', 'Rent']);
      expect(ids(found[0]), ['s11', 's12']);
      expect(ids(found[1]), ['r11', 'r12']);
      expect(found[0].months, 'Nov 2026, Dec 2026');
      expect(found[0].wallet['id'], 'w1');
      expect(copiedWalletsDue(vault(), now), isTrue);
    });

    test('nobody else', () {
      final none = vault();
      for (final k in ['income', 'expenses']) {
        for (final x in (none[k] as List).cast<Json>()) {
          x.remove('walletId');
        }
      }
      expect(copiedWalletsDue(none, now), isFalse, reason: 'never a wallet');
      final all = vault();
      for (final k in ['income', 'expenses']) {
        for (final x in (all[k] as List).cast<Json>()) {
          x['walletId'] = 'w1';
        }
      }
      expect(copiedWalletsDue(all, now), isFalse, reason: 'all have one');
      expect(copiedWalletsDue(vault(archived: true), now), isFalse);
      expect(copiedWalletsDue(DuitfulState.empty().raw, now), isFalse);
      final once = vault();
      at(once, 's10')['repeatNext'] = false;
      at(once, 'r10')['repeatNext'] = false;
      expect(copiedWalletsDue(once, now), isFalse, reason: 'not repeating');
    });

    test('a month already counted by an adjustment is left out', () {
      final st = vault(moves: [adjust('2026-12-03', 3800)]);
      final found = findCopiedRows(st, now);
      expect(ids(found[0]), ['s12'], reason: 'November is in the balance');
      expect(ids(found[1]), isEmpty);
      expect(found[1].last!['id'], 'r12', reason: 'January would miss it');
      final before = bal(st);
      answerCopiedRows(st, CopiedAnswer.all, now);
      expect(bal(st) - before, 5000);
    });

    test('nor one from before the opening balance, nor one added by hand', () {
      final st = vault();
      walletById(st, 'w1')!['openingDate'] = '2026-12-10';
      (st['income'] as List).add(row('hand', '2026-12', wallet: 'w1'));
      final found = findCopiedRows(st, now);
      expect(found.map((r) => r.name), ['Rent']);
      expect(ids(found.single), isEmpty);
    });

    test('a changed amount is still the same salary; two are not guessed', () {
      final st = vault();
      at(st, 's12')['amount'] = 5500;
      expect(ids(findCopiedRows(st, now)[0]), ['s11', 's12']);
      (st['income'] as List).add(row('b11', '2026-11', amount: 900));
      // Two in November: only the one with October's figure is sure, and
      // December has nothing to go by.
      expect(ids(findCopiedRows(st, now)[0]), ['s11']);
    });
  });

  group('the answers', () {
    test('count them: the balances shown are the balances booked', () {
      final st = vault();
      final before = jsonCopy(st) as Json;
      final shown = copiedBalances(st, now);
      expect(st, equals(before), reason: 'looking changes nothing');
      final undo = answerCopiedRows(st, CopiedAnswer.all, now);
      expect(shown.single.before, bal(before));
      expect(shown.single.after, bal(st));
      expect(bal(st) - bal(before), 2 * 5000 - 2 * 1200);
      expect(copiedWalletsDue(st, now), isFalse);
      undo(st);
      expect(st, equals({...before, kCopiedWalletsAsked: true}));
    });

    for (final (what, day) in [
      ('in December', now),
      ('in January, once it is copied', DateTime(2027, 1, 2)),
    ]) {
      test('balance is right, $what: only what is to come counts', () {
        final st = vault();
        var n = 0;
        autoRecurFromLastMonth(st, day, () => 'jan${n++}');
        final before = jsonCopy(st) as Json;
        final undo = answerCopiedRows(st, CopiedAnswer.next, day);
        expect(bal(st, day), bal(before, day));
        final answered = jsonCopy(st) as Json;
        undo(st);
        expect(st, equals({...before, kCopiedWalletsAsked: true}));
        // On to the end of February.
        autoRecurFromLastMonth(
          answered,
          DateTime(2027, 1, 31),
          () => 'j${n++}',
        );
        autoRecurFromLastMonth(
          answered,
          DateTime(2027, 2, 28),
          () => 'f${n++}',
        );
        expect(
          bal(answered, DateTime(2027, 2, 28)) - bal(before, day),
          // January's rent was due on the 1st: in the balance on the 2nd.
          2 * 5000 - (day == now ? 2 : 1) * 1200,
        );
      });
    }

    test('leave them: nothing changes but the question', () {
      final st = vault();
      final before = jsonCopy(st) as Json;
      answerCopiedRows(st, CopiedAnswer.none, now);
      expect(st, equals({...before, kCopiedWalletsAsked: true}));
    });

    test('Landed in, changed later, has the last word', () {
      final st = vault();
      answerCopiedRows(st, CopiedAnswer.next, now);
      final f = FlowEditForm.of(at(st, 's12'));
      editFlowRow(st, FlowKind.income, 's12', f.copyWith(wallet: 'w2'));
      expect(carriedWallet(st, at(st, 's12')), {'walletId': 'w2'});
      editFlowRow(st, FlowKind.income, 's12', f.copyWith(wallet: ''));
      expect(carriedWallet(st, at(st, 's12')), isEmpty);
    });
  });

  group('the sheet', () {
    testWidgets('a yes, its Undo, and never again', (tester) async {
      final v = VaultController.unlocked(DuitfulState(vault()))..whatsNew = '';
      final st = v.state.raw;
      final before = bal(st);
      await _open(tester, v);
      expect(_sheet, findsOneWidget);
      expect(find.byKey(const Key('whats-new')), findsNothing);
      expect(find.text('Salary · Maybank'), findsOneWidget);
      expect(find.textContaining('→ ${formatRm(1150000)}'), findsOneWidget);
      expect(bal(st), before, reason: 'nothing before the answer');
      await tester.tap(find.byKey(const Key('copied-wallets-all')));
      await tester.pumpAndSettle();
      expect(bal(st), before + 7600);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(bal(st), before);
      await _open(tester, _again(v));
      expect(_sheet, findsNothing);
      expect(find.byKey(const Key('whats-new')), findsOneWidget);
    });

    final closes = <String, Future<void> Function(WidgetTester)>{
      'X': (t) => t.tap(find.byKey(const Key('copied-wallets-close'))),
      'a tap outside': (t) => t.tapAt(const Offset(180, 20)),
      'a swipe down': (t) => t.fling(
        find.text('Count these in your wallet?'),
        const Offset(0, 500),
        2000,
      ),
      'Back': (t) => t.binding.handlePopRoute(),
    };
    for (final MapEntry(key: how, value: close) in closes.entries) {
      testWidgets('$how is no answer: asked again at the next open', (
        tester,
      ) async {
        final v = VaultController.unlocked(DuitfulState(vault()));
        await _open(tester, v);
        final before = jsonCopy(v.state.raw) as Json;
        expect(_sheet, findsOneWidget);
        await close(tester);
        await _wait(tester);
        expect(_sheet, findsNothing);
        expect(v.state.raw, equals(before), reason: 'nothing is booked');
        // An unlock the same day builds the app again: not twice.
        await _open(tester, v);
        expect(_sheet, findsNothing);
        // The next open asks, and so does one after that.
        for (var i = 0; i < 2; i++) {
          await _open(tester, _again(v));
          expect(_sheet, findsOneWidget);
          await close(tester);
          await _wait(tester);
        }
      });
    }

    testWidgets("closing it every time doesn't keep What's new away", (
      tester,
    ) async {
      final news = find.byKey(const Key('whats-new'));
      var v = VaultController.unlocked(DuitfulState(vault()))..whatsNew = '';
      await _open(tester, v);
      expect(news, findsNothing);
      await tester.tap(find.byKey(const Key('copied-wallets-close')));
      await _wait(tester);
      expect(_sheet, findsNothing);
      expect(news, findsOneWidget);
      await tester.tap(find.byKey(const Key('whats-new-done')));
      await _wait(tester);
      expect(_sheet, findsNothing, reason: 'not twice in one session');
      v = _again(v);
      await _open(tester, v);
      expect(_sheet, findsOneWidget);
      await tester.tap(find.byKey(const Key('copied-wallets-close')));
      await _wait(tester);
      expect(news, findsNothing, reason: 'seen');
    });

    for (final b in ['all', 'next', 'none']) {
      testWidgets('the "$b" button ends it for good', (tester) async {
        final v = VaultController.unlocked(DuitfulState(vault()));
        final before = jsonCopy(v.state.raw) as Json;
        await _open(tester, v);
        await tester.tap(find.byKey(Key('copied-wallets-$b')));
        await tester.pumpAndSettle();
        expect(v.state.raw[kCopiedWalletsAsked], isTrue);
        if (b == 'none') {
          for (final k in ['income', 'expenses', 'walletMoves']) {
            expect(lost(v.state.raw[k], before[k]), isEmpty, reason: k);
          }
        }
        await _open(tester, _again(v));
        expect(_sheet, findsNothing);
      });
    }

    testWidgets('a tapped reminder closes it without an answer', (
      tester,
    ) async {
      final v = VaultController.unlocked(DuitfulState(vault()));
      await _open(tester, v);
      expect(_sheet, findsOneWidget);
      ReminderTaps.instance.add('debt:d1');
      await _wait(tester);
      expect(_sheet, findsNothing);
      expect(v.state.raw[kCopiedWalletsAsked], isNull);
      await _open(tester, v);
      expect(_sheet, findsOneWidget);
    });

    testWidgets('a new vault is never asked', (tester) async {
      final v = VaultController(
        store: MemoryLocalStore(),
        derive: fastDerive,
        clock: () => now,
        random: Random(3),
      );
      await tester.runAsync(v.boot);
      await tester.runAsync(() => v.setup('2580', '2580'));
      expect(v.state.raw[kCopiedWalletsAsked], isTrue);
    });

    for (final lang in ['en', 'ms', 'zh']) {
      testWidgets('fits a small phone with big text ($lang)', (tester) async {
        if (lang != 'en') {
          debugSetLanguage(
            lang,
            (jsonDecode(
              File('assets/i18n/$lang.json').readAsStringSync(),
            ) as Map).cast<String, String>(),
          );
        }
        addTearDown(() => debugSetLanguage('en', const {}));
        final v = VaultController.unlocked(DuitfulState(vault()));
        await _open(tester, v);
        expect(tester.takeException(), isNull);
        final theme = Theme.of(tester.element(_sheet));
        for (final st in [
          vault(),
          vault(moves: [adjust('2026-12-27', 1)]),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: Scaffold(
                body: CopiedWalletsSheet(
                  key: UniqueKey(),
                  rows: findCopiedRows(st, now),
                  balances: copiedBalances(st, now),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const Key('copied-wallets-none')),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      });
    }
  });
}
