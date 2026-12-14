// Kira AI+ batch A / B readers (1.108.0): payment screenshot (transfer-read)
// and pay-later plan (bnpl-read). Only printed figures, nothing saved before
// the person confirms. Made-up screenshots and plans only.
import 'dart:convert';
import 'dart:typed_data';

import 'package:duitful/capture/transfer_read.dart';
import 'package:duitful/capture/transfer_sheet.dart';
import 'package:duitful/data/debt_form.dart' show DebtKind;
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/debts/debt_letter.dart';
import 'package:duitful/debts/debt_sheet.dart';
import 'package:duitful/main.dart';
import 'package:duitful/pro/ai_plus.dart';
import 'package:duitful/statement/statement_parse.dart' show StmtLine;
import 'package:duitful/statement/statement_read.dart';
import 'package:duitful/statement/statement_sheet.dart';
import 'package:duitful/savings/fund_read.dart';
import 'package:duitful/savings/fund_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

const fundText = '''
KUMPULAN WANG SIMPANAN PEKERJA
Penyata Ahli Tahunan 2025
Baki pada 31/12/2025 RM 54,321.00
Dividen 2025 RM 2,100.50 Kadar 6.15%
Caruman tahunan RM 9,600.00
''';

const plan = '''
CONTOH PAYLATER
SPayLater instalment plan
Plan: Kedai Contoh phone 12 months
Monthly instalment RM 125.50
Instalments left 7 of 12
Outstanding RM 878.50
Next due date 05/01/2027
''';

void aiOn(Json raw) {
  raw['aiSub'] = {
    'active': true,
    'expiresAt': now.millisecondsSinceEpoch + 864e5 * 20,
    'subToken': 'tok-1',
    'periodKey': '2026-12',
    'textLimit': 1000,
    'textUsed': 60,
  };
  raw['aiPlusEnabled'] = true;
}

Uint8List png(int w, int h) =>
    Uint8List.fromList(img.encodePng(img.Image(width: w, height: h)));

void main() {
  group('payment screenshot: checks', () {
    test('a picture is downscaled to 1280 on its long side', () {
      final shot = aiCloudImage(png(2000, 1000))!;
      final back = img.decodeJpg(base64Decode(shot.image))!;
      expect(back.width, 1280);
      expect(back.height, 640);
      expect(shot.imageMime, 'image/jpeg');
      expect(aiCloudImage([1, 2, 3]), isNull);
    });

    test('shapes, lists and the account-number strip', () {
      final input = {
        'providers': ['Maybank', 'Touch n Go'],
        'categories': ['Food', 'Transport'],
      };
      final out = transferReadCheck({
        'amount': '42.5',
        'direction': 'out',
        'counterparty': 'Kedai Contoh ****1234 ref 99887766',
        'date': '2026-12-09',
        'provider': 'maybank',
        'category': 'Gadgets',
      }, input)!;
      expect(out['amount'], 42.5);
      expect(out['direction'], 'out');
      expect(out['counterparty'], 'Kedai Contoh ref');
      expect(out['provider'], 'Maybank');
      expect(out.containsKey('category'), isFalse);
      expect(transferReadCheck({'amount': 0}, input), isNull);
      expect(
        transferReadCheck({
          'amount': 5,
          'counterparty': 'www.example.com',
          'date': '9/12/26',
        }, input),
        {'amount': 5.0},
      );
    });

    test('books money in as one-off income, money out as a spend', () {
      final st = <String, dynamic>{
        'wallets': [
          {
            'id': 'w1',
            'name': 'Maybank',
            'type': 'bank',
            'provider': 'maybank',
          },
        ],
      };
      final ms = now.millisecondsSinceEpoch;
      expect(
        transferBook(
          st,
          moneyIn: true,
          amount: 100,
          date: '2026-12-08',
          who: 'Ali',
          walletId: 'w1',
          category: '',
          nowMs: ms,
        ),
        'income',
      );
      final inc = (st['income'] as List).single as Map;
      expect(inc['name'], 'Ali');
      expect(inc['month'], '2026-12');
      expect(inc['day'], 8);
      expect(inc['repeatNext'], false);
      expect(inc['note'], 'Payment screenshot');
      expect(inc['walletId'], 'w1');
      expect(st['walletLast'], 'w1');

      expect(
        transferBook(
          st,
          moneyIn: false,
          amount: 12.3,
          date: 'bad',
          who: '',
          walletId: 'gone',
          category: '',
          nowMs: ms,
        ),
        'expense',
      );
      final sp = (st['dailyExpenses'] as List).single as Map;
      expect(sp['date'], '2026-12-10');
      expect(sp['category'], 'Others');
      expect(sp.containsKey('walletId'), isFalse);
      expect(
        transferBook(
          st,
          moneyIn: false,
          amount: 0,
          date: '',
          who: '',
          walletId: '',
          category: '',
          nowMs: ms,
        ),
        isNull,
      );
    });
  });

  group('payment screenshot: the sheet', () {
    late List<Map<String, dynamic>> sent;
    late Map<String, Object?> reply;
    late DuitfulState st;
    String? toast;

    setUp(() {
      sent = [];
      toast = null;
      reply = {
        'amount': 42.5,
        'direction': 'out',
        'counterparty': 'Kedai Contoh',
        'date': '2026-12-09',
      };
      transferImagePicker = () async => 'shot.png';
      stmtReadBytes = (p) async => png(40, 80);
    });

    Future<void> open(WidgetTester tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      st = sampleState(now);
      aiOn(st.raw);
      await tester.pumpWidget(
        DuitfulApp(vault: VaultController.unlocked(st), now: now),
      );
      await tester.pumpAndSettle();
      final api = AiPlusApi(
        client: MockClient((r) async {
          sent.add(jsonDecode(r.body) as Map<String, dynamic>);
          return http.Response(jsonEncode({'ok': true, 'result': reply}), 200);
        }),
      );
      showTransferSheet(
        tester.element(find.byType(Scaffold).first),
        state: st,
        now: now,
        api: api,
        save: () {},
      ).then((t) => toast = t);
      await tester.pumpAndSettle();
    }

    testWidgets('reads, shows one card, saves only on Save', (tester) async {
      await open(tester);
      final spends = (st.raw['dailyExpenses'] as List).length;
      await tester.tap(find.byKey(const Key('transfer-choose')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-preview-send')));
      await tester.pumpAndSettle();
      final input = sent.single['input'] as Map;
      expect(sent.single['task'], 'transfer-read');
      expect(input['imageMime'], 'image/jpeg');
      expect((input['image'] as String).isNotEmpty, isTrue);
      expect(st.raw['aiPlusPreviewedKinds'], {'screenshot': true});

      String box(String k) => tester
          .widget<TextField>(find.byKey(Key('transfer-$k')))
          .controller!
          .text;
      expect(box('amount'), '42.50');
      expect(box('who'), 'Kedai Contoh');
      expect(find.text('2026-12-09'), findsOneWidget);
      expect((st.raw['dailyExpenses'] as List).length, spends);

      await tester.tap(find.byKey(const Key('transfer-save')));
      await tester.pumpAndSettle();
      expect(toast, 'Spending saved');
      final e = (st.raw['dailyExpenses'] as List).last as Map;
      expect(e['amount'], 42.5);
      expect(e['note'], 'Kedai Contoh');
      expect(e['date'], '2026-12-09');
    });

    testWidgets('money in goes to Income; nothing readable saves nothing', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('transfer-choose')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-preview-send')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('transfer-dir-in')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('transfer-cat')), findsNothing);
      final incomes = (st.raw['income'] as List).length;
      await tester.tap(find.byKey(const Key('transfer-save')));
      await tester.pumpAndSettle();
      expect(toast, 'Income saved');
      expect((st.raw['income'] as List).length, incomes + 1);
      expect(((st.raw['income'] as List).last as Map)['name'], 'Kedai Contoh');
    });

    testWidgets('an unreadable answer says so', (tester) async {
      reply = {'amount': 0};
      await open(tester);
      await tester.tap(find.byKey(const Key('transfer-choose')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-preview-send')));
      await tester.pumpAndSettle();
      expect(
        find.text("Kira AI+ couldn't read this one. Nothing was saved."),
        findsOneWidget,
      );
      expect(find.byKey(const Key('transfer-save')), findsNothing);
    });
  });

  group('pay-later plan', () {
    test('only printed figures, counts and whole dates', () {
      final input = {'text': plan, 'providers': kBnplProviders};
      final out = bnplReadCheck({
        'provider': 'spaylater',
        'plan': 'Kedai Contoh phone 12 months',
        'outstanding': 878.5,
        'monthly': 125.5,
        'monthsLeft': 7,
        'totalMonths': 12,
        'nextDue': '2027-01-05',
      }, input)!;
      expect(out, {
        'provider': 'SPayLater',
        'plan': 'Kedai Contoh phone 12 months',
        'outstanding': 878.5,
        'monthly': 125.5,
        'monthsLeft': 7,
        'totalMonths': 12,
        'nextDue': '2027-01-05',
      });
      // Not printed, more left than the tenure, a date not in full.
      expect(
        bnplReadCheck({
          'monthly': 99,
          'monthsLeft': 9,
          'nextDue': '2027-02-05',
          'provider': 'Atome',
        }, input),
        isNull,
      );
      final odd = bnplReadCheck({
        'monthly': 125.5,
        'monthsLeft': 12,
        'totalMonths': 7,
      }, input)!;
      expect(odd.containsKey('monthsLeft'), isFalse);
    });

    test('fills empty boxes; the outstanding is only a check', () {
      final ai = {
        'provider': 'SPayLater',
        'plan': 'Kedai Contoh phone 12 months',
        'monthly': 125.5,
        'monthsLeft': 7,
        'totalMonths': 12,
        'outstanding': 878.5,
        'nextDue': '2027-01-05',
      };
      var f = bnplApply(ai, values: const {});
      expect(f.fields, {
        'name': 'SPayLater — Kedai Contoh phone 12 months',
        'installment': '125.50',
        'monthsLeft': '7',
        'termMonths': '12',
        'dueDay': '5',
      });
      expect(f.outstanding, 878.5);
      expect(f.mismatch, isFalse);
      f = bnplApply({...ai, 'outstanding': 500.0}, values: const {'name': 'x'});
      expect(f.fields.containsKey('name'), isFalse);
      expect(f.mismatch, isTrue);
    });

    testWidgets('the Add debt sheet reads a plan into a pay-later debt', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      stmtReadPhotos = (paths, {say}) async => StmtRead([
        for (final (i, l) in plan.trim().split('\n').indexed)
          StmtLine(800.0 - i * 12, 1)..text = l,
      ]);
      addTearDown(() => stmtReadPhotos = readStatementPhotos);
      final st = sampleState(now);
      aiOn(st.raw);
      final sent = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        DuitfulApp(vault: VaultController.unlocked(st), now: now),
      );
      await tester.pumpAndSettle();
      final debts = (st.raw['debts'] as List).length;
      showDebtSheet(
        tester.element(find.byType(Scaffold).first),
        state: st,
        now: now,
        readPlan: true,
        planFiles: const [(path: 'plan.jpg', pdf: false)],
        api: AiPlusApi(
          client: MockClient((r) async {
            sent.add(jsonDecode(r.body) as Map<String, dynamic>);
            return http.Response(
              jsonEncode({
                'ok': true,
                'result': {
                  'provider': 'SPayLater',
                  'monthly': 125.5,
                  'monthsLeft': 7,
                  'outstanding': 878.5,
                },
              }),
              200,
            );
          }),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-preview-send')));
      await tester.pumpAndSettle();
      expect(sent.single['task'], 'bnpl-read');
      expect(st.raw['aiPlusPreviewedKinds'], {'bnpl': true});
      String box(String k) =>
          tester.widget<TextField>(find.byKey(Key('debt-$k'))).controller!.text;
      expect(box('name'), 'SPayLater');
      expect(box('installment'), '125.50');
      expect(box('monthsLeft'), '7');
      expect(find.byKey(const Key('debt-ai-installment')), findsOneWidget);
      expect(find.textContaining('Filled in from your plan.'), findsOneWidget);
      expect(
        find.textContaining('Outstanding on the statement'),
        findsOneWidget,
      );
      expect((st.raw['debts'] as List).length, debts);
      expect(DebtKind.installment.name, 'installment');
    });
  });

  group('EPF / ASB / Tabung Haji', () {
    test('the fund must be named, figures printed', () {
      final input = {'text': fundText};
      expect(
        fundReadCheck({
          'fund': 'epf',
          'balance': 54321,
          'dividend': 2100.5,
          'rate': 6.15,
          'year': 2025,
          'contributions': 9600,
          'asOf': '2025-12-31',
        }, input),
        {
          'fund': 'EPF',
          'balance': 54321.0,
          'dividend': 2100.5,
          'contributions': 9600.0,
          'rate': 6.15,
          'year': 2025,
          'asOf': '2025-12-31',
        },
      );
      // ASB isn't named in the text; the figures aren't printed.
      expect(fundReadCheck({'fund': 'ASB', 'balance': 1000}, input), isNull);
      expect(
        fundReadCheck({'fund': 'ASB', 'balance': 54321}, input)!['fund'],
        'other',
      );
    });

    test('a holding gets the printed balance and the dividend once', () {
      final st = <String, dynamic>{
        'investments': [
          {
            'id': 'h1',
            'name': 'EPF',
            'kind': 'balance',
            'account': 'EPF',
            'balance': 50000,
            'flows': [],
            'valuations': [],
            'dividends': [],
          },
        ],
      };
      expect(fundHoldingFor(st, 'EPF'), 'h1');
      expect(fundHoldingFor(st, 'other'), '');
      for (var i = 0; i < 2; i++) {
        final r = fundSave(
          st,
          fund: 'EPF',
          balanceText: '54,321.00',
          date: '2025-12-31',
          dividendText: '2100.50',
          holdingId: 'h1',
          pro: false,
          now: now,
        );
        expect(r, isA<FundSaved>());
      }
      final h = (st['investments'] as List).single as Map;
      expect(h['balance'], 54321);
      expect((h['dividends'] as List).single, {
        'date': '2025-12-31',
        'amount': 2100.5,
        'reinvested': true,
      });
      expect((h['valuations'] as List).single, {
        'date': '2025-12-31',
        'value': 54321,
      });
    });

    test('a new holding counts against the free limit; a goal is set', () {
      final st = <String, dynamic>{
        'investments': <Object?>[
          for (var i = 0; i < 3; i++)
            {'id': 'h\$i', 'name': 'X', 'kind': 'balance', 'balance': 1},
        ],
        'savings': [
          {'id': 'g1', 'name': 'Haji', 'current': 10},
        ],
      };
      final gated = fundSave(
        st,
        fund: 'TH',
        balanceText: '5000',
        date: '',
        dividendText: '',
        holdingId: '',
        pro: false,
        now: now,
      );
      expect(gated, isA<FundGated>());
      final pro = fundSave(
        st,
        fund: 'TH',
        balanceText: '5000',
        date: '2030-01-01',
        dividendText: '',
        holdingId: '',
        pro: true,
        now: now,
      );
      expect(pro, isA<FundSaved>());
      final h = (st['investments'] as List).last as Map;
      expect(h['name'], 'Tabung Haji');
      expect(h['account'], 'Tabung Haji');
      // A date in the future becomes today.
      expect((h['flows'] as List).single, {
        'date': '2026-12-10',
        'amount': 5000,
      });
      final g = fundSave(
        st,
        fund: 'TH',
        balanceText: '7000',
        date: '',
        dividendText: '',
        holdingId: '',
        goalId: 'g1',
        pro: false,
        now: now,
      );
      expect((g as FundSaved).toast, contains('Haji'));
      expect(((st['savings'] as List).single as Map)['current'], 7000);
      expect(
        fundSave(
          st,
          fund: 'TH',
          balanceText: '',
          date: '',
          dividendText: '',
          holdingId: '',
          pro: true,
          now: now,
        ),
        isA<FundRefused>(),
      );
    });

    testWidgets('the sheet reads a statement into a new holding', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      stmtFilePicker = () async => [(path: 'kwsp.jpg', pdf: false)];
      stmtReadPhotos = (paths, {say}) async => StmtRead([
        for (final (i, l) in fundText.trim().split('\n').indexed)
          StmtLine(800.0 - i * 12, 1)..text = l,
      ]);
      addTearDown(() {
        stmtFilePicker = () async => const [];
        stmtReadPhotos = readStatementPhotos;
      });
      final st = sampleState(now);
      aiOn(st.raw);
      st.raw['investments'] = <Object?>[];
      final sent = <Map<String, dynamic>>[];
      String? toast;
      await tester.pumpWidget(
        DuitfulApp(vault: VaultController.unlocked(st), now: now),
      );
      await tester.pumpAndSettle();
      showFundSheet(
        tester.element(find.byType(Scaffold).first),
        state: st,
        now: now,
        save: () {},
        api: AiPlusApi(
          client: MockClient((r) async {
            sent.add(jsonDecode(r.body) as Map<String, dynamic>);
            return http.Response(
              jsonEncode({
                'ok': true,
                'result': {
                  'fund': 'EPF',
                  'balance': 54321,
                  'dividend': 2100.5,
                  'rate': 6.15,
                  'year': 2025,
                  'asOf': '2025-12-31',
                },
              }),
              200,
            );
          }),
        ),
      ).then((t) => toast = t);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fund-choose')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-preview-send')));
      await tester.pumpAndSettle();
      expect(sent.single['task'], 'fund-read');
      expect(st.raw['aiPlusPreviewedKinds'], {'fund': true});
      expect(find.text('Dividend rate 6.15% · for 2025'), findsOneWidget);
      // No holdings yet: no free count (freeCountText says nothing at 0).
      expect(find.byKey(const Key('fund-free')), findsNothing);
      await tester.tap(find.byKey(const Key('fund-save')));
      await tester.pumpAndSettle();
      expect(toast, startsWith('EPF updated: '));
      final h = (st.raw['investments'] as List).single as Map;
      expect(h['balance'], 54321);
      expect((h['dividends'] as List).length, 1);
    });
  });
}
