// Real PDFs (the invented ones from tests/fixtures/statement-pdfs.mjs)
// through pdfium: the rows must be the ones the web parses.
import 'dart:convert';
import 'dart:io';

import 'package:duitful/statement/statement_parse.dart';
import 'package:duitful/statement/statement_read.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';

void main() {
  final golden = jsonDecode(
    File('test/fixtures/statement_golden.json').readAsStringSync(),
  ) as Map;
  final cases = {for (final c in golden['cases'] as List) c['name']: c};

  setUpAll(() async {
    await pdfrxInitialize(tmpPath: '${Directory.systemTemp.path}/pdfrx-test');
    stmtPdfInit = () async {};
  });

  for (final name in [
    'maybankCard',
    'publicBankCard',
    'allianceCard',
    'cimbCard',
    'genericAccount',
  ]) {
    test('pdf $name', () async {
      final read = await readStatementPdf(
        File('test/fixtures/statement_pdfs/$name.pdf').readAsBytesSync(),
      );
      final parsed = parseStatement(read.lines);
      final want = cases[name] as Map;
      expect(parsed.layout, want['parsed']['layout']);
      expect(reconcileStatement(parsed).status, want['recon']['status']);
      expect(
        [
          for (final r in parsed.rows)
            '${r.date} ${r.amount} ${r.dir} ${r.payee}',
        ],
        [
          for (final r in want['parsed']['rows'] as List)
            '${r['date']} ${(r['amount'] as num).toDouble()} ${r['dir']} ${r['payee']}',
        ],
      );
    });
  }

  test('pdf password', () async {
    final bytes = File('test/fixtures/statement_pdfs/maybankCard-locked.pdf')
        .readAsBytesSync();
    await expectLater(
      readStatementPdf(bytes),
      throwsA(isA<StmtReadError>().having((e) => e.code, 'code', 'password')),
    );
    await expectLater(
      readStatementPdf(bytes, password: 'salah'),
      throwsA(
        isA<StmtReadError>().having((e) => e.code, 'code', 'wrong-password'),
      ),
    );
    final read = await readStatementPdf(bytes, password: 'rahsia123');
    expect(parseStatement(read.lines).rows.length, 7);
  });
}
