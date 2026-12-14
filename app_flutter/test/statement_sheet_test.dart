// The statement import sheet with fake files: the golden's synthetic
// statements stand in for PDFs, so no pdfium and no disk.
import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/reminders.dart';
import 'package:duitful/main.dart';
import 'package:duitful/statement/statement_parse.dart';
import 'package:duitful/statement/statement_read.dart';
import 'package:duitful/statement/statement_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

final cases =
    ((jsonDecode(File('test/fixtures/statement_golden.json').readAsStringSync())
                as Map<String, dynamic>)['cases']
            as List)
        .cast<Map<String, dynamic>>();

List<StmtLine> linesOf(Map<String, dynamic> c) {
  final out = <StmtLine>[];
  final pages = c['points'] as List;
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

int caseIndex(String name) => cases.indexWhere((c) => c['name'] == name);

/// "file-3.pdf" is case 3; "locked-3.pdf" needs the password "rahsia123".
void fakeFiles(List<String> picked) {
  stmtFilePicker = () async => [for (final p in picked) (path: p, pdf: true)];
  stmtReadBytes = (p) async => Uint8List.fromList(utf8.encode(p));
  stmtReadPdf = (data, {password}) async {
    final name = utf8.decode(data);
    final i = int.parse(RegExp(r'\d+').firstMatch(name)!.group(0)!);
    if (name.startsWith('locked')) {
      if (password == null) throw const StmtReadError('password');
      if (password != 'rahsia123') throw const StmtReadError('wrong-password');
    }
    return StmtRead(linesOf(cases[i]));
  };
}

Future<DuitfulState> pumpSettings(WidgetTester tester, {Json? extra}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(390 * 3, 2600 * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(now);
  if (extra != null) st.raw.addAll(extra);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  await tapKey(tester, 'btn-menu');
  await tapKey(tester, 'menu-settings');
  return st;
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)).first);
  await tester.tap(find.byKey(Key(key)).first);
  await tester.pumpAndSettle();
}

int fromStatement(DuitfulState st) => [
  ...(st.raw['dailyExpenses'] as List),
  ...(st.raw['income'] as List),
].where((e) => e is Map && e['source'] == 'statement').length;

void main() {
  tearDown(() {
    stmtFilePicker = () async => const [];
  });

  testWidgets('Settings → import a card statement, reviewed then booked', (
    tester,
  ) async {
    fakeFiles(['file-${caseIndex('maybankCard')}.pdf']);
    final st = await pumpSettings(tester);
    await tapKey(tester, 'btn-stmt-import');
    expect(find.byKey(const Key('stmt-sheet')), findsOneWidget);
    await tapKey(tester, 'stmt-choose');
    expect(find.byKey(const Key('stmt-summary')), findsOneWidget);
    expect(find.byKey(const Key('stmt-check')), findsOneWidget);
    // Untick all, then the count says nothing to import.
    await tapKey(tester, 'stmt-all');
    final rows = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('stmt-row-'),
    );
    expect(rows, findsWidgets);
    await tapKey(tester, 'stmt-all');
    await tapKey(tester, 'stmt-import');
    expect(find.byKey(const Key('stmt-sheet')), findsNothing);
    expect(fromStatement(st), greaterThan(0));
    final last = st.raw['statementLast'] as List;
    expect(last, hasLength(1));
    // A month on, Home asks for the next one, and a reminder is set.
    final end = DateTime.parse('${(last.first as Map)['end']}');
    final at = buildReminders(st, now: end.add(const Duration(days: 1)));
    expect(
      at.where((r) => r.title.contains('statement should be out')),
      hasLength(1),
    );
  });

  testWidgets('a locked PDF asks for its password', (tester) async {
    fakeFiles(['locked-${caseIndex('cimbCard')}.pdf']);
    await pumpSettings(tester);
    await tapKey(tester, 'btn-stmt-import');
    await tapKey(tester, 'stmt-choose');
    expect(find.byKey(const Key('stmt-pw')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('stmt-pw')), 'salah');
    await tapKey(tester, 'stmt-pw-open');
    expect(find.text("That password didn't open it."), findsOneWidget);
    await tester.enterText(find.byKey(const Key('stmt-pw')), 'rahsia123');
    await tapKey(tester, 'stmt-pw-open');
    expect(find.byKey(const Key('stmt-summary')), findsOneWidget);
  });

  testWidgets('two PDFs: oldest first, one at a time, skip goes on', (
    tester,
  ) async {
    fakeFiles([
      'file-${caseIndex('maybankCard')}.pdf',
      'file-${caseIndex('genericAccount')}.pdf',
    ]);
    await pumpSettings(tester);
    await tapKey(tester, 'btn-stmt-import');
    await tapKey(tester, 'stmt-choose');
    expect(find.byKey(const Key('stmt-queue')), findsOneWidget);
    expect(find.textContaining('1'), findsWidgets);
    await tapKey(tester, 'stmt-skip');
    expect(find.byKey(const Key('stmt-summary')), findsOneWidget);
    expect(find.byKey(const Key('stmt-skip')), findsNothing);
  });

  testWidgets('Home nudges once the next statement should be out', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(390 * 3, 2600 * 3);
    addTearDown(tester.view.reset);
    final st = sampleState(now);
    st.raw['statementLast'] = [
      {
        'key': 'maybank|card',
        'bank': 'Maybank',
        'kind': 'card',
        'end': '2026-10-31',
        'skipped': '',
      },
    ];
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: now),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stmt-nudge')), findsOneWidget);
    await tapKey(tester, 'stmt-nudge-later');
    expect(find.byKey(const Key('stmt-nudge')), findsNothing);
    expect((st.raw['statementLast'] as List).first['skipped'], '2026-10-31');
  });
}
