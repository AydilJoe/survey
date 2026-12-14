// Kira AI+ and bank statements (statement-read, payee-clean): only the
// redacted text goes out; rows must print their amounts and add up before
// they replace anything; payee names are tidied without touching a row the
// person changed. Made-up statements only.
import 'dart:convert';

import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/pro/ai_plus.dart';
import 'package:duitful/statement/statement_ai.dart';
import 'package:duitful/statement/statement_parse.dart';
import 'package:duitful/statement/statement_read.dart';
import 'package:duitful/statement/statement_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

// A layout nothing on the phone can read into rows.
const text = [
  'BANK CONTOH BERHAD',
  'Penyata akaun',
  'Baki awal 500.00',
  'Dua Nov KEDAI CONTOH SDN BHD bayaran 42.50',
  'Tiga Nov KEDAI PERABOT CONTOH 1,000.00',
  'Baki akhir 1,542.50',
];

StmtRead readOf(List<String> lines) => StmtRead(
  stmtLinesFromPoints(
    [for (final (i, t) in lines.indexed) StmtPoint(40, 800 - i * 16.0, 300, t)],
    1,
    2.5,
  ),
);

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
  raw['aiPlusPreviewedKinds'] = {'statement': true, 'payee': true};
}

void main() {
  final prev = parseStatement(readOf(text).lines);
  final joined = stmtReadText(readOf(text));

  test('rows only with printed amounts, real dates and a direction', () {
    final p = stmtParsedFromCloud(
      {
        'rows': [
          {
            'date': '2026-11-02',
            'desc': 'KEDAI CONTOH',
            'amount': 42.5,
            'dir': 'out',
          },
          {'date': '2026-11-03', 'desc': 'KEDAI PERABOT', 'amount': 1000, 'dir': 'out'},
          {
            'date': '2026-11-04',
            'desc': 'MADE UP',
            'amount': 77.7,
            'dir': 'out',
          },
          {
            'date': '2026-13-40',
            'desc': 'BAD DATE',
            'amount': 42.5,
            'dir': 'out',
          },
          {'date': '2026-11-05', 'desc': 'NO DIR', 'amount': 42.5},
        ],
        'opening': 500,
        'closing': 1542.5,
      },
      joined,
      prev,
    )!;
    expect(p.rows.map((r) => r.desc), ['KEDAI CONTOH', 'KEDAI PERABOT']);
    expect(p.rows.first.dir, 'debit');
    expect(p.aiPlus, isTrue);
    expect(p.sections.single.closing, 1542.5);
    expect(reconcileStatement(p).status, 'ok');
    expect(stmtParsedFromCloud({'rows': []}, joined, prev), isNull);
    expect(
      stmtParsedFromCloud(
        {
          'rows': [
            {'date': '2026-11-02', 'desc': 'X', 'amount': 42.5, 'dir': 'out'},
          ],
          'opening': 9999,
          'closing': 1542.5,
        },
        joined,
        prev,
      )!.sections,
      isEmpty,
    );
  });

  test('a tidy payee only from the words of the row', () {
    expect(
      payeeCleanCheck(
        {'payee': 'Kedai Contoh'},
        {'raw': 'KEDAI CONTOH SDN BHD 123'},
      ),
      {'payee': 'Kedai Contoh'},
    );
    expect(
      payeeCleanCheck({'payee': 'Kedai Lain'}, {'raw': 'KEDAI CONTOH'}),
      isNull,
    );
  });

  testWidgets('Read again with Kira AI+: rows that add up, names tidied', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(390 * 3, 2600 * 3);
    addTearDown(tester.view.reset);
    final sent = <Map<String, dynamic>>[];
    final st = sampleState(now);
    aiOn(st.raw);
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: now),
    );
    await tester.pumpAndSettle();
    stmtFilePicker = () async => const [(path: 'contoh.pdf', pdf: true)];
    stmtReadBytes = (p) async => Uint8List.fromList(utf8.encode(p));
    stmtReadPdf = (data, {password}) async => readOf(text);
    addTearDown(() => stmtFilePicker = () async => const []);
    final api = AiPlusApi(
      client: MockClient((r) async {
        final body = jsonDecode(r.body) as Map<String, dynamic>;
        sent.add(body);
        final result = body['task'] == 'statement-read'
            ? {
                'rows': [
                  {
                    'date': '2026-11-02',
                    'desc': 'KEDAI CONTOH SDN BHD',
                    'amount': 42.5,
                    'dir': 'out',
                  },
                  {
                    'date': '2026-11-03',
                    'desc': 'KEDAI PERABOT CONTOH',
                    'amount': 1000,
                    'dir': 'out',
                  },
                ],
                'opening': 500,
                'closing': 1542.5,
              }
            : (body['input'] as Map)['raw'] == 'KEDAI CONTOH SDN BHD'
            ? {'payee': 'Kedai Contoh'}
            : null;
        return http.Response(jsonEncode({'ok': true, 'result': result}), 200);
      }),
    );
    openStatementImport(
      tester.element(find.byType(Scaffold).first),
      state: st,
      now: () => now,
      save: () {},
      api: api,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stmt-choose')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stmt-summary')), findsNothing);
    final read = find.byKey(const Key('stmt-cloud-read'));
    expect(read, findsOneWidget);
    expect(sent, isEmpty);
    await tester.tap(read);
    await tester.pumpAndSettle();
    expect(sent.first['task'], 'statement-read');
    expect(find.byKey(const Key('stmt-summary')), findsOneWidget);
    expect(find.byKey(const Key('stmt-cloud-read')), findsNothing);
    final tasks = sent.map((s) => s['task']).toList();
    expect(tasks.where((t) => t == 'payee-clean'), isNotEmpty);
    expect(find.text('Kedai Contoh'), findsOneWidget);
    expect(find.textContaining('AI+'), findsWidgets);
  });
}
