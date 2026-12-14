// Several receipts at once (batch-capture.js, web 1.108.0): read on the phone
// one by one, Ready only for a backed total with a date, "Save {n} ready"
// saves only those, the rest are checked one at a time, Free counts each read
// and stops at the limit. Made-up receipts only.
import 'dart:io';
import 'dart:typed_data';

import 'package:duitful/data/receipt_vault.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/scan/batch_capture.dart';
import 'package:duitful/scan/phone_kit.dart';
import 'package:duitful/scan/receipt_extract.dart';
import 'package:duitful/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

class _NoSeal implements ReceiptSealer {
  @override
  Future<({String iv, String ct})> seal(List<int> plain) =>
      throw UnimplementedError();
  @override
  Future<Uint8List> open(String iv, String ct) => throw UnimplementedError();
}

class MemVault extends ReceiptVault {
  MemVault() : super(Directory('/nonexistent'), _NoSeal());
  final files = <String, ReceiptFile>{};
  var _n = 0;
  @override
  Future<String> put(Uint8List bytes, {String type = 'image/jpeg'}) async {
    final id = 'r${++_n}';
    files[id] = (id: id, bytes: bytes, type: type, at: _n);
    return id;
  }

  @override
  Future<ReceiptFile?> get(String id) async => files[id];
  @override
  Future<void> delete(String id) async => files.remove(id);
}

final now = DateTime(2026, 11, 6, 9);

const backed =
    'KEDAI MAKAN SERI\nDate: 05/11/2026\nNasi lemak 12.00\n'
    'Teh tarik 2.50\nSubtotal 14.50\nTOTAL 14.50\nCASH 20.00\nCHANGE 5.50';
// Two totals that differ and no date: Check.
const unsure = 'KEDAI ROTI\nRoti 3.00\nSubtotal 3.00\nTOTAL 4.00\nVISA 5.00';

class PathKit implements PhoneKit {
  PathKit(this.texts);
  final Map<String, String> texts;
  int reads = 0;
  @override
  Future<OcrResult?> recognizeText(String path) async {
    reads++;
    return OcrResult(texts[path] ?? '', const []);
  }

  @override
  Future<ScanOutcome> scanDocument({int pages = 1}) async =>
      const ScanCancelled();
}

Future<DuitfulState> pumpApp(
  WidgetTester tester, {
  void Function(Json)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 900 * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(now);
  edit?.call(st.raw);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  return st;
}

Future<void> openBatch(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('kira-bubble')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('radial-kira')));
  await tester.pumpAndSettle();
  final row = find.byKey(const Key('hub-doc-receipts'));
  await tester.ensureVisible(row);
  await tester.tap(row);
  await tester.pumpAndSettle();
}

String tag(WidgetTester tester, int i) =>
    tester.widget<Text>(find.byKey(Key('batch-tag-$i'))).data!;

void main() {
  test('Ready needs a backed total and a printed date', () {
    final a = BatchRow('a');
    expect(
      batchFill(a, receiptExtract(backed, today: '2026-11-06'), backed),
      isTrue,
    );
    expect(a.status, BatchStatus.ready);
    expect(a.amount, 14.5);
    expect(a.date, '2026-11-05');
    final b = BatchRow('b');
    expect(
      batchFill(b, receiptExtract(unsure, today: '2026-11-06'), unsure),
      isTrue,
    );
    expect(b.status, BatchStatus.check);
    final c = BatchRow('c');
    expect(batchFill(c, null, ''), isFalse);
    expect(c.status, BatchStatus.fail);
  });

  late PathKit kit;
  setUp(() {
    kit = PathKit({'/p/1.jpg': backed, '/p/2.jpg': unsure, '/p/3.jpg': ''});
    phoneKit = kit;
    photosPicker = () async => ['/p/1.jpg', '/p/2.jpg', '/p/3.jpg'];
  });
  tearDown(() {
    phoneKit = const ChannelPhoneKit();
    photosPicker = pickReceiptPhotos;
  });

  testWidgets('reads each, saves only the Ready ones, refunds a failed read', (
    tester,
  ) async {
    final st = await pumpApp(tester);
    final before = (st.raw['dailyExpenses'] as List).length;
    await openBatch(tester);
    expect(find.byKey(const Key('batch-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('batch-choose')));
    await tester.pumpAndSettle();

    expect(kit.reads, 3);
    expect(tag(tester, 0), 'Ready');
    expect(tag(tester, 1), 'Check');
    expect(tag(tester, 2), "Couldn't read");
    expect(
      tester.widget<Text>(find.byKey(const Key('batch-summary'))).data,
      '3 receipts · 2 need a check',
    );
    // Two reads counted; the one that found nothing gave its scan back.
    expect((st.raw['ocrUsage'] as Map)['scans'], 2);
    expect((st.raw['dailyExpenses'] as List).length, before);

    await tester.tap(find.byKey(const Key('batch-save')));
    await tester.pumpAndSettle();
    final added = (st.raw['dailyExpenses'] as List).last as Map;
    expect((st.raw['dailyExpenses'] as List).length, before + 1);
    expect(added['amount'], 14.5);
    expect(added['date'], '2026-11-05');
    expect(added['note'], 'Kedai Makan Seri');
    expect(tag(tester, 0), 'Saved');
    // Still open for the rows to check.
    expect(find.byKey(const Key('batch-dialog')), findsOneWidget);

    // A row opens the normal confirm sheet, with no second scan counted.
    await tester.tap(find.byKey(const Key('batch-row-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scan-dialog')), findsOneWidget);
    expect((st.raw['ocrUsage'] as Map)['scans'], 2);
  });

  testWidgets('past the free limit a photo is not read and says so', (
    tester,
  ) async {
    final st = await pumpApp(
      tester,
      edit: (raw) => raw['ocrUsage'] = {'month': '2026-11', 'scans': 4},
    );
    await openBatch(tester);
    await tester.tap(find.byKey(const Key('batch-choose')));
    await tester.pumpAndSettle();
    // 4 of 5 used: one more is read, the other two wait for Pro.
    expect(kit.reads, 1);
    expect(tag(tester, 0), 'Ready');
    expect(tag(tester, 1), 'Over the free limit');
    expect(tag(tester, 2), 'Over the free limit');
    expect(
      tester.widget<Text>(find.byKey(const Key('batch-summary'))).data,
      '3 receipts · 2 over the free limit',
    );
    expect((st.raw['ocrUsage'] as Map)['scans'], 5);
  });

  // Better than the web app: its "Save {n} ready" (batchSaveReady) books the
  // spends without keeping the photos for tax, as a single scan does.
  testWidgets('a receipt saved from the list keeps its photo for tax', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('batch');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/1.png';
    File(path)
        .writeAsBytesSync(img.encodePng(img.Image(width: 60, height: 90)));
    phoneKit = PathKit({path: backed, '${dir.path}/2.png': unsure});
    final st = sampleState(now);
    final vault = MemVault();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDuitfulTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              key: const Key('go'),
              onPressed: () => openBatchReceipts(
                ctx,
                state: st,
                now: () => now,
                save: () {},
                receipts: vault,
                photos: [path, '${dir.path}/2.png'],
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('go')));
    await tester.pumpAndSettle();
    expect(tag(tester, 0), 'Ready');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('batch-save')));
      for (var i = 0; i < 50 && vault.files.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();
    final e = (st.raw['dailyExpenses'] as List).last as Map;
    final scans = (st.raw['tax'] as Map)['scans'] as List;
    expect(vault.files, hasLength(1));
    expect(scans.single['e'], e['id']);
  });
}
