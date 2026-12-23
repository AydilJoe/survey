// Split bills on the Debts tab, end to end: split a dinner, share, mark
// paid; add a request someone sent you and settle it; a receipt is a claim.
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';

import 'dart:io';

import 'package:duitful/main.dart';
import 'package:duitful/scan/receipt_scan.dart' show photoPicker;
import 'package:duitful/split/split_core.dart';
import 'package:duitful/split/split_links.dart';
import 'package:duitful/split/split_relay.dart';
import 'package:duitful/split/split_share_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

Future<DuitfulState> pumpDebts(
  WidgetTester tester, {
  void Function(Json raw)? edit,
  Future<void> Function()? beforeTab,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 3200 * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(now);
  edit?.call(st.raw);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  await beforeTab?.call();
  await tester.tap(find.byKey(const Key('tab-debts')));
  await tester.pumpAndSettle();
  return st;
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

void main() {
  final shared = <String>[];
  setUp(() {
    shared.clear();
    textSharer = (text, subject) async {
      shared.add(text);
      return true;
    };
  });

  testWidgets('split a dinner three ways, share, mark one paid', (
    tester,
  ) async {
    final st = await pumpDebts(tester);
    final spendsBefore = st.dailyExpenses.length;
    await tapKey(tester, 'debts-side-lent');
    await tapKey(tester, 'split-compose');
    expect(find.byKey(const Key('split-sheet')), findsOneWidget);
    await type(tester, 'split-title', 'Dinner at Naz');
    await type(tester, 'split-total', '90');
    await tapKey(tester, 'split-next');
    await tapKey(tester, 'split-person-add');
    await type(tester, 'split-person-name-0', 'Siti');
    await type(tester, 'split-person-name-1', 'Raj');
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('split-person-amount-0')))
          .controller!
          .text,
      '30.00',
    );
    expect(find.text('Create 2 requests'), findsOneWidget);
    await tapKey(tester, 'split-save');

    // Saved: the whole bill is spending, and the share sheet is up.
    expect(st.dailyExpenses.length, spendsBefore + 1);
    expect(st.dailyExpenses.last['amount'], 90);
    expect(find.byKey(const Key('split-share-sheet')), findsOneWidget);
    expect(find.text("Siti's share · 1 of 2"), findsOneWidget);
    await tapKey(tester, 'split-share-all');
    expect(shared.single, startsWith('Aina split Dinner at Naz:'));
    expect(
      shared.single.replaceAll('\u00a0', ' '),
      contains('• Siti — RM 30.00'),
    );
    expect(shared.single, contains('https://duitful.app/split#DFS2.'));
    await tapKey(tester, 'split-share-qr');
    expect(find.byKey(const Key('split-qr')), findsOneWidget);
    await tapKey(tester, 'split-share-done');

    expect(find.byKey(const Key('split-owed-card')), findsOneWidget);
    expect(find.text('0 of 2 paid'), findsOneWidget);
    final b = SplitBook(st, now: now);
    final siti = b.outList.single['people'][0] as Json;
    await tapKey(tester, 'split-mark-paid-${siti['id']}');
    expect(find.text('1 of 2 paid'), findsOneWidget);
    expect(st.income.last['category'], 'Split repayment');
    expect(st.income.last['amount'], 30);
    expect(find.textContaining('Siti settled'), findsOneWidget);
  });

  testWidgets('add a request you received and settle it as a spend', (
    tester,
  ) async {
    final st = await pumpDebts(tester);
    final code = splitEncodePayload({
      't': 'req',
      'id': 'req-from-ali',
      'ti': 'Concert ticket',
      'd': '2026-12-01',
      'a': 150,
      'fr': 'Ali',
      'pay': [
        ['DuitNow', '0123'],
      ],
    });
    await tapKey(tester, 'split-ingest');
    await type(tester, 'split-ingest-code', splitShareLink(code));
    await tapKey(tester, 'split-ingest-add');
    expect(find.textContaining('Request added: Ali'), findsOneWidget);
    expect(find.byKey(const Key('split-owe-card')), findsOneWidget);
    expect(find.text('DuitNow  0123'), findsOneWidget);

    final before = st.dailyExpenses.length;
    await tapKey(tester, 'split-settle-req-from-ali');
    await tapKey(tester, 'split-settle-log-req-from-ali');
    expect(st.dailyExpenses.length, before + 1);
    expect(st.dailyExpenses.last['note'], 'Paid Ali · Concert ticket');
    expect(find.byKey(const Key('split-owe-card')), findsNothing);
  });

  testWidgets('a damaged code says so; a receipt waits for Confirm', (
    tester,
  ) async {
    final st = await pumpDebts(
      tester,
      edit: (raw) => raw['split'] = <String, dynamic>{
        'me': 'Aina',
        'out': [
          {
            'id': 'bill1',
            'kind': 'split',
            'title': 'Lunch',
            'date': '2026-12-09',
            'total': 40,
            'people': [
              {
                'id': 'p-siti',
                'name': 'Siti',
                'amount': 20,
                'status': 'open',
                'repayments': [],
              },
            ],
          },
        ],
      },
    );
    await tapKey(tester, 'split-ingest');
    await type(tester, 'split-ingest-code', 'DFS2.garbage');
    await tapKey(tester, 'split-ingest-add');
    expect(find.textContaining('looks damaged'), findsOneWidget);

    final receipt = splitEncodePayload({
      't': 'paid',
      'id': 'p-siti',
      'ti': 'Lunch',
      'd': '2026-12-10',
      'a': 20,
      'fr': 'Siti',
    });
    await type(tester, 'split-ingest-code', receipt);
    await tapKey(tester, 'split-ingest-add');
    expect(find.byKey(const Key('split-paid-prompt')), findsOneWidget);
    final incomeBefore = st.income.length;
    await tapKey(tester, 'split-paid-dismiss');
    expect(st.income.length, incomeBefore);

    await tapKey(tester, 'split-ingest');
    await type(tester, 'split-ingest-code', receipt);
    await tapKey(tester, 'split-ingest-add');
    await tapKey(tester, 'split-paid-confirm');
    expect(st.income.length, incomeBefore + 1);
    await tapKey(tester, 'debts-side-lent');
    expect(find.byKey(const Key('split-owed-card')), findsNothing);
  });

  testWidgets('lent money logs the spend and needs no share', (tester) async {
    final st = await pumpDebts(tester);
    await tapKey(tester, 'debts-side-lent');
    await tapKey(tester, 'split-compose');
    await tapKey(tester, 'split-mode-loan');
    await type(tester, 'split-who', 'Ah Kow');
    await type(tester, 'split-amount', '200');
    await tapKey(tester, 'split-save');
    expect(find.byKey(const Key('split-share-sheet')), findsNothing);
    expect(st.dailyExpenses.last['category'], 'Money lent');
    expect(find.text('Ah Kow · Loan'), findsOneWidget);
  });

  testWidgets('"I\'ve paid" from the mailbox shows on the row and confirms', (
    tester,
  ) async {
    // Sealed by app/split.js for this mailbox: p0 paid RM 20 on 12 Dec.
    const event =
        'ghfxRL6ynucVU-kzTxdpts9kol-FrsBa47qWknJ8ulDakZEYgyBJMQvyO4_HK9NdmWgXtJE1Jfv9-ftCfDbn0Rbyg7ITnw38B67BB499CsJeGummWGSakk7b9Cvt6s4m6A';
    final ops = <String>[];
    final before = splitRelay;
    splitRelay = SplitRelay(
      MockClient((req) async {
        final op = req.url.queryParameters['op']!;
        ops.add(op);
        if (op == 'get') {
          return http.Response('{"events":["$event"]}', 200);
        }
        return http.Response('{"ok":true}', 200);
      }),
    );
    addTearDown(() => splitRelay = before);
    final st = await pumpDebts(
      tester,
      beforeTab: () async {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pumpAndSettle();
        expect(ops, containsAll(['put', 'get']));
        // The first new claim opens the same confirm a receipt link does,
        // wherever you are.
        expect(find.byKey(const Key('split-paid-prompt')), findsOneWidget);
        await tapKey(tester, 'split-paid-dismiss');
      },
      edit: (raw) => raw['split'] = <String, dynamic>{
        'me': 'Aina',
        'out': [
          {
            'id': 'bill1',
            'kind': 'split',
            'title': 'Dinner',
            'date': '2026-12-08',
            'total': 40,
            'people': [
              {'id': 'p0', 'name': 'Siti', 'amount': 20, 'status': 'open'},
            ],
            'relay': {
              'id': 'AAAAAAAAAAAAAAAA',
              'key': 'BBBBBBBBBBBBBBBBBBBBBB',
              'token': 'TTTTTTTTTTTTTTTTTTTTTT',
            },
          },
        ],
      },
    );
    await tapKey(tester, 'debts-side-lent');
    expect(find.byKey(const Key('split-claim-p0')), findsOneWidget);
    expect(find.textContaining('Siti says they paid'), findsOneWidget);
    await tapKey(tester, 'split-claim-p0');
    await tapKey(tester, 'split-paid-confirm');
    final p = (st.raw['split']['out'] as List).first['people'].first as Map;
    expect(p['status'], 'settled');
    expect(find.byKey(const Key('split-claim-p0')), findsNothing);
  });

  testWidgets('How to pay me: rows go on the request once included', (
    tester,
  ) async {
    final st = await pumpDebts(tester);
    await tapKey(tester, 'debts-side-lent');
    await tapKey(tester, 'split-compose');
    await type(tester, 'split-title', 'Movie');
    await type(tester, 'split-total', '40');
    await tapKey(tester, 'split-next');
    await type(tester, 'split-person-name-0', 'Siti');
    await tapKey(tester, 'split-save');
    await tapKey(tester, 'split-share-more');
    expect(find.textContaining('no transfer details'), findsOneWidget);
    await tapKey(tester, 'split-payto-open');
    expect(find.byKey(const Key('split-payto-sheet')), findsOneWidget);
    await type(tester, 'split-payto-label-0', 'DuitNow');
    await type(tester, 'split-payto-value-0', '012-0000000');
    await tapKey(tester, 'split-payto-add');
    await type(tester, 'split-payto-label-1', 'Bank');
    await type(tester, 'split-payto-value-1', '1234');
    await tapKey(tester, 'split-payto-enabled');
    await tapKey(tester, 'split-payto-save');
    final split = st.raw['split'] as Map;
    expect(split['payToEnabled'], isTrue);
    expect((split['payTo'] as List).map((r) => r['value']), [
      '012-0000000',
      '1234',
    ]);
    expect(
      find.textContaining('your transfer details (DuitNow, Bank)'),
      findsOneWidget,
    );
    expect(find.text('How to pay me — edit (2 rows)'), findsOneWidget);
    await tapKey(tester, 'split-share-link');
    expect(shared.single, contains('012-0000000'));
    // Off again: the rows stay saved but leave the request.
    await tapKey(tester, 'split-share-payto');
    expect(find.textContaining('no transfer details'), findsOneWidget);
  });

  testWidgets('a duitful.app/split link waits for the vault, then adds', (
    tester,
  ) async {
    // Made by app/split.js: Ali asks RM 23.50 for "Nasi lemak 🍛".
    const code =
        'DFS2.ch9hYmMtMTIzH05hc2kgbGVtYWsg8J-Nmx8xeTYfMXRhH0FsaR8xeXAfwr0gdGVoHx9EdWl0Tm93HjAxMjMfQmFuax45OR9zZw';
    SplitLinks.instance.add(Uri.parse('https://duitful.app/split#$code'));
    final st = await pumpDebts(tester);
    final incoming = (st.raw['split']['in'] as List).cast<Map>();
    expect(incoming.single['from'], 'Ali');
    expect(incoming.single['amount'], 23.5);
    expect(find.byKey(const Key('split-owe-card')), findsOneWidget);
    // The same link again is not a second request; a broken one says so.
    SplitLinks.instance.add(Uri.parse('https://duitful.app/split#$code'));
    await tester.pumpAndSettle();
    expect(find.text('Already added'), findsOneWidget);
    expect((st.raw['split']['in'] as List), hasLength(1));
    SplitLinks.instance.add(Uri.parse('https://duitful.app/split#DFS2.xx'));
    await tester.pumpAndSettle();
    expect((st.raw['split']['in'] as List), hasLength(1));
    // Not a split link at all: ignored.
    SplitLinks.instance.add(Uri.parse('https://duitful.app/guides/'));
    await tester.pumpAndSettle();
  });
  testWidgets('attach a receipt photo to the bill\'s mailbox', (tester) async {
    final dir = Directory.systemTemp.createTempSync('relay-photo');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/r.png')
      ..writeAsBytesSync(img.encodePng(img.Image(width: 40, height: 80)));
    final ops = <String>[];
    final old = splitRelay;
    splitRelay = SplitRelay(
      MockClient((req) async {
        ops.add('${req.url.queryParameters['op']}');
        return http.Response('{"ok":true}', 200);
      }),
    );
    final oldPick = photoPicker;
    photoPicker = () async => file.path;
    addTearDown(() {
      splitRelay = old;
      photoPicker = oldPick;
    });
    final st = await pumpDebts(tester);
    await tapKey(tester, 'debts-side-lent');
    await tapKey(tester, 'split-compose');
    await type(tester, 'split-title', 'Movie');
    await type(tester, 'split-total', '40');
    await tapKey(tester, 'split-next');
    await type(tester, 'split-person-name-0', 'Siti');
    await tapKey(tester, 'split-save');
    await tapKey(tester, 'split-share-more');
    expect(find.text('Attach receipt photo'), findsOneWidget);
    await tester.tap(find.byKey(const Key('split-relay-photo')));
    for (var i = 0; i < 100 && !ops.contains('photo'); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(ops, containsAllInOrder(['photo', 'put']));
    final rec = (st.raw['split']['out'] as List).last as Map;
    expect(rec['relay']['photo'], isTrue);
    expect(find.text('Replace receipt photo'), findsOneWidget);
    expect(find.textContaining('Receipt photo attached.'), findsOneWidget);
  });
}
