// Kira AI+ and the EA form (ea-read): empty boxes only, tagged AI+; with the
// text, a figure must be printed in it; Read again sends page 1 of a photo.
// The synthetic Borang EA only.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/pro/ai_plus.dart';
import 'package:duitful/scan/receipt_ai.dart' show receiptPhotoBytes;
import 'package:duitful/statement/statement_parse.dart';
import 'package:duitful/statement/statement_read.dart';
import 'package:duitful/statement/statement_sheet.dart';
import 'package:duitful/tax/ea_ai.dart';
import 'package:duitful/tax/ea_extract.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 11, 12);

final malay =
    ((jsonDecode(File('test/fixtures/ea_golden.json').readAsStringSync())
                as Map<String, dynamic>)['cases']
            as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((c) => c['name'] == 'malay');

/// The Malay form with the E1 (KWSP) figure missing from the phone's read.
List<StmtLine> linesWithoutE1() {
  final out = <StmtLine>[];
  final pages = malay['points'] as List;
  for (var i = 0; i < pages.length; i++) {
    out.addAll(
      stmtLinesFromPoints(
        [
          for (final p in pages[i] as List)
            if (p['s'] != '6,996.00')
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

void main() {
  test('only empty boxes; text figures must be printed; never the B total', () {
    final res = EaResult(
      year: 0,
      fields: {'b1a': EaFigure(54000, 'Gaji 54,000.00')},
      sumB: 54000,
      parts: const ['b1a'],
      totalCheck: 'none',
    );
    const text = 'Gaji 54,000.00\nKWSP 6,996.00\nTahun 2025';
    final m = eaMergeAi(res, {
      'b1a': 1,
      'e1': 6996,
      'd1': 1234.5,
      'bTotal': 60000,
      'year': 2025,
    }, text);
    expect(m.ids, {'e1'});
    expect(m.year, 2025);
    expect(res.fields['b1a']!.value, 54000);
    expect(res.fields['e1']!.ai, isTrue);
    expect(res.fields.containsKey('bTotal'), isFalse);
    expect(res.fields.containsKey('d1'), isFalse);
    // A box the person typed in stays theirs; a photo read skips the text test.
    final r2 = EaResult(
      year: 2025,
      fields: {},
      sumB: 0,
      parts: const [],
      totalCheck: 'none',
    );
    final m2 = eaMergeAi(
      r2,
      {'d1': 1234.5, 'e1': 6996},
      '',
      image: true,
      typed: {'e1'},
    );
    expect(m2.ids, {'d1'});
  });

  testWidgets(
    'a photo EA: the text check refuses an unprinted figure; Read again fills it',
    (tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(390 * 3, 2600 * 3);
      addTearDown(tester.view.reset);
      final sent = <Map<String, dynamic>>[];
      final st = DuitfulState.coerce({
        'guideSeen': true,
        'tax': <String, dynamic>{'enabled': true, 'introSeen': true},
        'aiSub': {
          'active': true,
          'expiresAt': now.millisecondsSinceEpoch + 864e5 * 20,
          'subToken': 'tok-1',
          'periodKey': '2026-12',
          'textLimit': 1000,
          'textUsed': 60,
        },
        'aiPlusEnabled': true,
        'aiPlusPreviewedKinds': {'document': true, 'photo': true},
      }, now: now);
      stmtFilePicker = () async => const [(path: 'ea.jpg', pdf: false)];
      stmtReadPhotos = (paths, {say}) async =>
          StmtRead(linesWithoutE1(), scanned: true);
      final png = Uint8List.fromList(
        img.encodePng(img.Image(width: 40, height: 60)),
      );
      receiptPhotoBytes = (_) async => png;
      eaAiApi = () => AiPlusApi(
        client: MockClient((r) async {
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          sent.add(body);
          return http.Response(
            jsonEncode({
              'ok': true,
              'result': {'e1': 6996},
            }),
            200,
          );
        }),
      );
      addTearDown(() {
        stmtFilePicker = () async => const [];
        eaAiApi = () => null;
      });
      await tester.pumpWidget(
        DuitfulApp(vault: VaultController.unlocked(st), now: now),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String key) async {
        final f = find.byKey(Key(key)).first;
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap('btn-menu');
      await tap('menu-tax');
      await tap('tax-details-ea');
      await tap('ea-choose');
      expect(sent, hasLength(1));
      expect((sent.single['input'] as Map).containsKey('image'), isFalse);
      String e1() => tester
          .widget<TextField>(find.byKey(const Key('ea-in-e1')))
          .controller!
          .text;
      expect(e1(), '');
      expect(
        tester.widget<Text>(find.byKey(const Key('ea-privacy'))).data,
        'Read on your phone. Read again sends a smaller copy of page 1 to Kira AI+.',
      );
      await tap('ea-ai-retry');
      expect(sent, hasLength(2));
      expect((sent.last['input'] as Map)['imageMime'], 'image/jpeg');
      expect(e1(), '6996');
      expect(find.textContaining('AI+'), findsWidgets);
      expect(find.byKey(const Key('ea-ai-retry')), findsNothing);
    },
  );
}
