// Kira AI+ and receipts (receipt-read): a text-only check when the phone is
// unsure (shop and date only), and "Read again with Kira AI+" with a smaller
// photo, whose total is only offered to pick. Made-up receipts only.
import 'dart:convert';
import 'dart:typed_data';

import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/pro/ai_plus.dart';
import 'package:duitful/scan/phone_kit.dart';
import 'package:duitful/scan/receipt_ai.dart';
import 'package:duitful/scan/receipt_extract.dart';
import 'package:duitful/scan/receipt_scan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 11, 6, 9);

class FakeKit implements PhoneKit {
  FakeKit(this.text);
  String text;
  @override
  Future<OcrResult?> recognizeText(String path) async =>
      OcrResult(text, const []);
  @override
  Future<ScanOutcome> scanDocument({int pages = 1}) async =>
      const ScanPages(['/nowhere/page.jpg']);
}

// No date, no shop on its own line the phone trusts, two totals that differ.
const unsure =
    'Roti 3.00\nSubtotal 3.00\nTOTAL 4.00\nVISA 5.00\nKEDAI ROTI CONTOH';

void aiOn(Json raw, {bool previewed = true}) {
  raw['aiSub'] = {
    'active': true,
    'expiresAt': now.millisecondsSinceEpoch + 864e5 * 20,
    'subToken': 'tok-1',
    'periodKey': '2026-11',
    'textLimit': 1000,
    'textUsed': 60,
  };
  raw['aiPlusEnabled'] = true;
  if (previewed) raw['aiPlusPreviewedKinds'] = {'receipt': true, 'photo': true};
}

void main() {
  group('checks', () {
    test('a total only when printed; a photo total only as seen', () {
      final input = {
        'ocrText': 'TOTAL 4.00\nKedai Roti',
        'categories': ['Food'],
      };
      expect(
        receiptReadCheck({
          'total': 4,
          'vendor': 'Kedai Roti',
          'category': 'food',
        }, input),
        {'total': 4.0, 'vendor': 'Kedai Roti', 'category': 'Food'},
      );
      expect(receiptReadCheck({'total': 9}, input), isNull);
      expect(
        receiptReadCheck(
          {'total': 9, 'seen': 'image'},
          {...input, 'image': 'x'},
        ),
        {'total': 9.0, 'seen': 'image'},
      );
      expect(receiptReadCheck({'vendor': 'Kedai Lain'}, input), isNull);
    });

    test('the merge fills only an empty shop and a plausible empty date', () {
      final r = receiptExtract(unsure, today: '2026-11-06');
      expect(r.date.value, '');
      final m = receiptMergeCloud(
        r,
        {'vendor': 'Kedai Roti Contoh', 'date': '2026-11-05'},
        unsure,
        now,
      )!;
      expect(m.date.value, '2026-11-05');
      expect(m.total.value, r.total.value);
      expect(receiptMergeCloud(r, {'date': '2020-01-01'}, unsure, now), isNull);
      expect(receiptMergeCloud(r, {'date': '2026-12-25'}, unsure, now), isNull);
    });
  });

  group('the scan sheet', () {
    late List<Map<String, dynamic>> sent;
    late Json reply;

    setUp(() {
      sent = [];
      phoneKit = FakeKit(unsure);
      photoPicker = () async => null;
      final png = Uint8List.fromList(
        img.encodePng(img.Image(width: 40, height: 80)),
      );
      receiptPhotoBytes = (_) async => png;
      receiptAiApi = () => AiPlusApi(
        client: MockClient((r) async {
          sent.add(jsonDecode(r.body) as Map<String, dynamic>);
          return http.Response(jsonEncode({'ok': true, 'result': reply}), 200);
        }),
      );
    });
    tearDown(() {
      phoneKit = const ChannelPhoneKit();
      receiptAiApi = () => null;
    });

    Future<DuitfulState> scan(WidgetTester tester, {bool ai = true}) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
      addTearDown(tester.view.reset);
      final st = sampleState(now);
      if (ai) aiOn(st.raw);
      await tester.pumpWidget(
        DuitfulApp(vault: VaultController.unlocked(st), now: now),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('kira-bubble')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('radial-scan')));
      await tester.pumpAndSettle();
      return st;
    }

    testWidgets('unsure: the text is checked once; the total is never filled', (
      tester,
    ) async {
      reply = {'total': 4, 'date': '2026-11-05', 'vendor': 'Kedai Roti Contoh'};
      await scan(tester);
      expect(sent.single['task'], 'receipt-read');
      expect((sent.single['input'] as Map).containsKey('image'), isFalse);
      expect(find.byKey(const Key('scan-ai-note')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('scan-amount')))
            .controller!
            .text,
        '',
      );
      expect(find.byKey(const Key('scan-dialog')), findsOneWidget);
    });

    testWidgets(
      'Read again sends the photo; its total is offered, not filled',
      (tester) async {
        reply = {};
        await scan(tester);
        expect(find.byKey(const Key('scan-ai-note')), findsNothing);
        reply = {'total': 4.0, 'seen': 'image', 'vendor': 'Kedai Roti Contoh'};
        final btn = find.byKey(const Key('scan-ai-retry'));
        await tester.ensureVisible(btn);
        await tester.tap(btn);
        await tester.pumpAndSettle();
        final input = sent.last['input'] as Map;
        expect(input['imageMime'], 'image/jpeg');
        expect(find.byKey(const Key('scan-ai-retry')), findsNothing);
        final amount = tester.widget<TextField>(
          find.byKey(const Key('scan-amount')),
        );
        expect(amount.controller!.text, '');
        await tester.ensureVisible(find.byKey(const Key('scan-use-ai')));
        await tester.tap(find.byKey(const Key('scan-use-ai')));
        await tester.pump();
        expect(amount.controller!.text, '4.00');
      },
    );

    testWidgets('Free sees nothing new and sends nothing', (tester) async {
      reply = {'total': 4};
      await scan(tester, ai: false);
      expect(sent, isEmpty);
      expect(find.byKey(const Key('scan-ai-retry')), findsNothing);
      expect(find.byKey(const Key('scan-ai-note')), findsNothing);
    });
  });
}
