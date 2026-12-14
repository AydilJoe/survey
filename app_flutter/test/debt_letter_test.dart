// Read a loan letter with Kira AI+ (debtLetterRead / debtLetterApply in
// app/script.js, task loan-read): only printed figures, only empty boxes,
// nothing added until Add debt. Made-up letters only.
import 'dart:convert';
import 'dart:typed_data';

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
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

const letter = '''
CONTOH BANK BERHAD
Personal Financing-i Statement
Contract: Tawarruq
Outstanding balance RM 12,345.60
Monthly instalment RM 450.00
Profit rate 6.5% p.a.
Final instalment date 15/03/2028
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

void main() {
  group('checks', () {
    test('words and figures must be printed', () {
      expect(aiWordsInText('Contoh Bank', letter), 'Contoh Bank');
      expect(aiWordsInText('Other Bank', letter), isNull);
      final out = loanReadCheck(
        {
          'lender': 'Contoh Bank Berhad',
          'kind': 'ISLAMIC',
          'contract': 'tawarruq',
          'balance': 12345.6,
          'monthly': 450,
          'rate': 6.5,
          'endDate': '2028-03-15',
        },
        {
          'text': letter,
          'kinds': kLoanKinds,
          'contracts': ['tawarruq'],
        },
      )!;
      expect(out['lender'], 'Contoh Bank Berhad');
      expect(out['kind'], 'islamic');
      expect(out['balance'], 12345.6);
      expect(out['rate'], 6.5);

      // A figure the letter doesn't print, or a rate over 100, is dropped.
      final bad = loanReadCheck(
        {'balance': 99999, 'rate': 450, 'kind': 'mortgage'},
        {'text': letter, 'kinds': kLoanKinds},
      );
      expect(bad, isNull);
    });

    test('months left only from a whole printed date', () {
      expect(debtLetterMonthsTo('2028-03-15', now), 16);
      expect(debtLetterMonthsTo('2026-12-01', now), 0);
      expect(debtLetterMonthsTo('2040-01-01', now), 0);
      expect(debtLetterDatePrinted('2028-03-15', letter), isTrue);
      expect(debtLetterDatePrinted('2028-03-15', 'Ends 15 Mac 2028'), isTrue);
      expect(debtLetterDatePrinted('2028-03-15', 'Ends in 2028'), isFalse);
      expect(debtLetterDatePrinted('2028-03-15', '115/03/20281'), isFalse);
    });

    test('fills empty boxes only; the kind only on an untouched form', () {
      final ai = {
        'lender': 'Contoh Bank Berhad',
        'kind': 'installment',
        'monthly': 450.0,
        'endDate': '2028-03-15',
      };
      var f = debtLetterApply(
        ai,
        letter,
        kind: DebtKind.standard,
        contract: 'murabahah',
        values: const {},
        typed: false,
        blocked: (_) => false,
        now: now,
      );
      expect(f.kind, DebtKind.installment);
      expect(f.fields, {
        'name': 'Contoh Bank Berhad',
        'installment': '450',
        'monthsLeft': '16',
      });

      // Typed a name: the kind stays, the name stays.
      f = debtLetterApply(
        ai,
        letter,
        kind: DebtKind.standard,
        contract: 'murabahah',
        values: const {'name': 'My card'},
        typed: true,
        blocked: (_) => false,
        now: now,
      );
      expect(f.kind, isNull);
      expect(f.fields, {'minPayment': '450'});

      // Pay later at the free limit: not switched to.
      f = debtLetterApply(
        ai,
        letter,
        kind: DebtKind.standard,
        contract: 'murabahah',
        values: const {},
        typed: false,
        blocked: (k) => k == DebtKind.installment,
        now: now,
      );
      expect(f.kind, isNull);
    });
  });

  group('the Add debt sheet', () {
    late List<Map<String, dynamic>> sent;
    late Map<String, Object?> reply;
    late DuitfulState st;

    setUp(() {
      sent = [];
      reply = {
        'lender': 'Contoh Bank Berhad',
        'kind': 'islamic',
        'contract': 'tawarruq',
        'balance': 12345.6,
        'monthly': 450,
      };
      stmtFilePicker = () async => [(path: 'letter.pdf', pdf: true)];
      stmtReadBytes = (p) async => Uint8List.fromList(utf8.encode(p));
      stmtReadPdf = (data, {password}) async => StmtRead([
        for (final (i, l) in letter.trim().split('\n').indexed)
          StmtLine(800.0 - i * 12, 1)..text = l,
      ]);
    });
    tearDown(() {
      stmtFilePicker = () async => const [];
      stmtReadPdf = readStatementPdf;
    });

    Future<void> open(WidgetTester tester, {bool on = true}) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
      addTearDown(tester.view.reset);
      st = sampleState(now);
      if (on) aiOn(st.raw);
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
      showDebtSheet(
        tester.element(find.byType(Scaffold).first),
        state: st,
        now: now,
        api: api,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('fills the empty boxes, tagged AI+, nothing added yet', (
      tester,
    ) async {
      await open(tester);
      final debts = (st.raw['debts'] as List).length;
      await tester.tap(find.byKey(const Key('debt-letter-btn')));
      await tester.pumpAndSettle();
      // The first send of a document is shown first.
      await tester.tap(find.byKey(const Key('ai-preview-send')));
      await tester.pumpAndSettle();
      expect(sent.single['task'], 'loan-read');
      expect((sent.single['input'] as Map)['kinds'], kLoanKinds);

      String box(String k) =>
          tester.widget<TextField>(find.byKey(Key('debt-$k'))).controller!.text;
      expect(box('name'), 'Contoh Bank Berhad');
      expect(box('principal'), '12345.60');
      expect(find.byKey(const Key('debt-ai-principal')), findsOneWidget);
      expect(find.byKey(const Key('debt-ai-contract')), findsOneWidget);
      expect(
        find.text(
          'Filled in from your letter. Check each figure before you add it.',
        ),
        findsOneWidget,
      );
      expect((st.raw['debts'] as List).length, debts);

      // Editing a box drops its tag.
      await tester.enterText(find.byKey(const Key('debt-name')), 'Car');
      await tester.pump();
      expect(find.byKey(const Key('debt-ai-name')), findsNothing);
    });

    testWidgets('a figure not on the letter fills nothing', (tester) async {
      reply = {'balance': 77777, 'kind': 'standard'};
      await open(tester);
      await tester.tap(find.byKey(const Key('debt-letter-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-preview-send')));
      await tester.pumpAndSettle();
      expect(find.text('Nothing to fill in from this letter.'), findsOneWidget);
    });

    testWidgets('without Kira AI+ there is no letter button', (tester) async {
      await open(tester, on: false);
      expect(find.byKey(const Key('debt-letter-btn')), findsNothing);
    });
  });
}
