// The EA form scanner on Tax with fake files: the synthetic Borang EA forms
// (tests/fixtures/ea-forms.mjs via test/fixtures/ea_golden.json) stand in
// for PDFs. The same checks as the web's e2e "EA" block.
import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/statement/statement_parse.dart';
import 'package:duitful/statement/statement_read.dart';
import 'package:duitful/statement/statement_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 11, 12);

final cases = {
  for (final c
      in ((jsonDecode(File('test/fixtures/ea_golden.json').readAsStringSync())
                  as Map<String, dynamic>)['cases']
              as List)
          .cast<Map<String, dynamic>>())
    c['name'] as String: c,
};

List<StmtLine> linesOf(String name) {
  final out = <StmtLine>[];
  final pages = cases[name]!['points'] as List;
  for (var i = 0; i < pages.length; i++) {
    out.addAll(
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
  return out;
}

/// "malay.pdf"; "locked-malay.pdf" opens with "rahsia9".
void fakeFile(String file, {List<StmtLine>? lines}) {
  stmtFilePicker = () async => [(path: file, pdf: true)];
  stmtReadBytes = (p) async => Uint8List.fromList(utf8.encode(p));
  stmtReadPdf = (data, {password}) async {
    final name = utf8.decode(data);
    if (name.startsWith('locked-')) {
      if (password == null) throw const StmtReadError('password');
      if (password != 'rahsia9') throw const StmtReadError('wrong-password');
    }
    return StmtRead(
      lines ?? linesOf(name.replaceFirst('locked-', '').replaceAll('.pdf', '')),
    );
  };
}

Future<DuitfulState> openTax(WidgetTester tester, {Json? figures}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(390 * 3, 2600 * 3);
  addTearDown(tester.view.reset);
  final st = DuitfulState.coerce({
    'guideSeen': true,
    'tax': <String, dynamic>{
      'enabled': true,
      'introSeen': true,
      'figures': ?figures,
    },
  }, now: now);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  await tapKey(tester, 'btn-menu');
  await tapKey(tester, 'menu-tax');
  return st;
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key)).first;
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

String boxText(WidgetTester tester, String id) =>
    tester.widget<TextField>(find.byKey(Key('ea-in-$id'))).controller!.text;

String tagsOf(WidgetTester tester, String id) {
  final f = find.byKey(Key('ea-tags-$id'));
  if (f.evaluate().isEmpty) return '';
  return [
    for (final t in tester.widgetList<Text>(
      find.descendant(of: f, matching: find.byType(Text)),
    ))
      t.data ?? '',
  ].join(' | ').replaceAll('\u00a0', ' ');
}

void main() {
  tearDown(() => stmtFilePicker = () async => const []);

  testWidgets('a locked Malay EA: password, the figures, saved to its year', (
    tester,
  ) async {
    fakeFile('locked-malay.pdf');
    final st = await openTax(tester);
    await tapKey(tester, 'tax-details-ea');
    expect(find.byKey(const Key('ea-sheet')), findsOneWidget);
    await tapKey(tester, 'ea-choose');
    expect(find.byKey(const Key('ea-pw')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('ea-pw')), 'salah');
    await tapKey(tester, 'ea-pw-open');
    expect(find.text("That password didn't open it."), findsOneWidget);
    await tester.enterText(find.byKey(const Key('ea-pw')), 'rahsia9');
    await tapKey(tester, 'ea-pw-open');
    expect(
      find.text('Saves to YA 2025, not YA 2026 on screen.'),
      findsOneWidget,
    );
    expect(boxText(tester, 'b1a'), '54000');
    expect(boxText(tester, 'b2'), '1200');
    expect(boxText(tester, 'bTotal'), '63600');
    expect(boxText(tester, 'd1'), '3180');
    expect(boxText(tester, 'e1'), '6996');
    expect(boxText(tester, 'e2'), '296.25');
    expect(tagsOf(tester, 'e2'), 'Adds a SOCSO / EIS claim');
    expect(tagsOf(tester, 'bTotal'), '');
    // Lines printed as 0.00 take no room; zakat waits under Not used yet.
    expect(find.byKey(const Key('ea-row-b1d')), findsNothing);
    expect(find.byKey(const Key('ea-unused-d3')), findsOneWidget);
    expect(find.byKey(const Key('ea-unused-d2')), findsNothing);
    await tapKey(tester, 'ea-save');
    expect(find.byKey(const Key('ea-sheet')), findsNothing);
    final t = st.raw['tax'] as Map;
    expect(t['figures']['2025'], {'pcb': 3180, 'epf': 6996, 'income': 63600});
    expect(t['year'], 2025);
    expect(
      [
        for (final c in t['claims'] as List)
          [c['relief'], c['amount'], c['note'], c['date']],
      ],
      [
        ['socso', 296.25, 'Borang EA', '2025-12-31'],
      ],
    );
    expect(find.text('EA form saved to YA 2025'), findsOneWidget);
  });

  testWidgets('an English EA over saved figures: Replaces, Check, Not found', (
    tester,
  ) async {
    fakeFile('english.pdf');
    final st = await openTax(
      tester,
      figures: {
        '2026': {'income': 50000, 'pcb': 2000, 'epf': 5000},
      },
    );
    await tapKey(tester, 'btn-tax-ea');
    await tapKey(tester, 'ea-choose');
    final total = tagsOf(tester, 'bTotal');
    expect(total, contains('Check'));
    expect(total, contains('items add up to RM 48,000.00'));
    expect(total, contains('Replaces RM 50,000.00'));
    expect(tagsOf(tester, 'd1'), 'Not found');
    expect(boxText(tester, 'd1'), '');
    expect(tagsOf(tester, 'e1'), 'Replaces RM 5,000.00');
    expect(find.byKey(const Key('ea-year-note')), findsNothing);
    await tapKey(tester, 'ea-save');
    final f = (st.raw['tax'] as Map)['figures']['2026'] as Map;
    expect([f['income'], f['epf'], f['pcb']], [48500, 5280, 2000]);
    expect(find.text('EA form saved'), findsOneWidget);
  });

  testWidgets('not an EA says so; the details sheet has Scan EA form', (
    tester,
  ) async {
    final c = cases['malay']!;
    fakeFile(
      'shop.pdf',
      lines: [
        for (final (i, t) in [
          'Kedai Contoh',
          'Terima kasih',
          'Datang lagi',
        ].indexed)
          ...stmtLinesFromPoints(
            [StmtPoint(40, 800 - i * 14.0, 60, t)],
            1,
            2.5,
          ),
      ],
    );
    expect(c, isNotNull);
    await openTax(tester);
    await tapKey(tester, 'tax-details-add');
    await tapKey(tester, 'tax-wiz-ea');
    expect(find.byKey(const Key('ea-sheet')), findsOneWidget);
    await tapKey(tester, 'ea-choose');
    expect(
      find.text('No EA figures found. Is this a Borang EA?'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('ea-choose')), findsOneWidget);
  });
}
