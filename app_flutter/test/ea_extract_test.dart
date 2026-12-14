// Borang EA reading, checked against app/ea-extract.js on the synthetic
// forms in tests/fixtures/ea-forms.mjs (tool/tax/gen_ea_golden.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:duitful/statement/statement_parse.dart';
import 'package:duitful/tax/ea_extract.dart';
import 'package:flutter_test/flutter_test.dart';

Object? norm(Object? v) => switch (v) {
  num n => n.toDouble(),
  Map m => {
    for (final e in m.entries)
      if (e.value != null) '${e.key}': norm(e.value),
  },
  List l => [for (final x in l) norm(x)],
  _ => v,
};

void main() {
  final golden = jsonDecode(
    File('test/fixtures/ea_golden.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  for (final c in (golden['cases'] as List).cast<Map<String, dynamic>>()) {
    test('EA ${c['name']}', () {
      final List<StmtLine> lines;
      if (c['points'] != null) {
        lines = [];
        final pages = c['points'] as List;
        for (var i = 0; i < pages.length; i++) {
          lines.addAll(
            stmtLinesFromPoints(
              [
                for (final p in pages[i] as List)
                  StmtPoint(
                    (p['x'] as num).toDouble(),
                    (p['y'] as num).toDouble(),
                    (p['w'] as num).toDouble(),
                    p['s'] as String,
                  ),
              ],
              i + 1,
              2.5,
            ),
          );
        }
      } else {
        lines = stmtLinesFromWords(
          [
            for (final w in c['words'] as List)
              StmtWord(
                w['text'] as String,
                (w['x0'] as num).toDouble(),
                (w['y0'] as num).toDouble(),
                (w['x1'] as num).toDouble(),
                (w['y1'] as num).toDouble(),
              ),
          ],
          1,
          1190,
        );
      }
      final texts = [for (final l in lines) l.text];
      expect(texts, c['lines']);
      expect(norm(eaExtract(texts).toJson()), norm(c['res']));
    });
  }

  test('EA lines as text, and money figures', () {
    for (final t in golden['texts'] as List) {
      final lines = (t[0] as List).cast<String>();
      expect(norm(eaExtract(lines).toJson()), norm(t[1]), reason: '$lines');
    }
    for (final m in golden['money'] as List) {
      expect(norm(eaMoneyIn(m[0] as String)), norm(m[1]), reason: '${m[0]}');
    }
    expect(kEaIncomeParts, golden['incomeParts']);
  });
}
