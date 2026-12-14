// Receipt photos and documents on tax claims (app/tax.js's claim dialog,
// the review's documents step, taxViewReceipt and the scans kept for tax).
// Made-up entries and generated pictures only.
import 'dart:io';
import 'dart:typed_data';

import 'package:duitful/data/receipt_vault.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/tax/receipt_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 11, 12);

class _NoSeal implements ReceiptSealer {
  @override
  Future<({String iv, String ct})> seal(List<int> plain) =>
      throw UnimplementedError();
  @override
  Future<Uint8List> open(String iv, String ct) => throw UnimplementedError();
}

/// The vault in memory, so widget tests need no real file I/O.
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
  Future<String?> copy(String id) async {
    final f = files[id];
    return f == null ? null : put(f.bytes, type: f.type);
  }

  @override
  Future<void> delete(String id) async => files.remove(id);
}

/// A 2000 × 1000 picture: compressed to 1600 px wide JPEG on save.
final photo = Uint8List.fromList(
  img.encodePng(img.Image(width: 2000, height: 1000)),
);
final pdf = Uint8List.fromList('%PDF-1.4 made up'.codeUnits);

Json sample({List<Map>? claims, List<Map>? scans}) => {
  'dailyExpenses': [
    {
      'id': 'e1',
      'date': '2026-11-02',
      'amount': 120,
      'kind': 'expense',
      'category': 'Shopping',
      'note': 'Buku sekolah',
    },
  ],
  'guideSeen': true,
  'tax': <String, dynamic>{
    'enabled': true,
    'reviews': <String, dynamic>{'2026-nov': 1},
    'claims': ?claims,
    'scans': ?scans,
  },
};

Map claim({String receiptId = '', List<String> docIds = const []}) => {
  'id': 'c1',
  'entryId': 'e1',
  'relief': 'lifestyle',
  'sub': '',
  'amount': 120,
  'date': '2026-11-02',
  'note': 'Buku sekolah',
  'receiptId': receiptId,
  'docIds': docIds,
};

Future<(DuitfulState, MemVault)> boot(
  WidgetTester tester,
  Json raw, {
  MemVault? vault,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 2400 * 3);
  addTearDown(tester.view.reset);
  final st = DuitfulState.coerce(raw, now: now);
  final v = vault ?? MemVault();
  final c = VaultController.unlocked(st)..receiptsForTest = v;
  await tester.pumpWidget(DuitfulApp(vault: c, now: now));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('btn-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('menu-tax')));
  await tester.pumpAndSettle();
  return (st, v);
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Map claimOf(DuitfulState st) =>
    ((st.raw['tax'] as Map)['claims'] as List).cast<Map>().single;

void main() {
  setUp(() {
    receiptCompressor = (b, t) async => compressReceiptSync(b, t);
    receiptFilePicker = ({bool pdf = false}) async =>
        (bytes: photo, type: 'image/png', name: 'resit.png');
    receiptCamera = () async =>
        (bytes: photo, type: 'image/png', name: 'scan.png');
  });

  testWidgets('a claim keeps a photo, shrunk to 1600 px, and can drop it', (
    tester,
  ) async {
    final (st, v) = await boot(tester, sample());
    await tapKey(tester, 'tax-claim-add');
    expect(find.byKey(const Key('tax-claim-receipt-none')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('tax-claim-amount')), '250');
    await tapKey(tester, 'tax-claim-file');
    expect(find.byKey(const Key('tax-claim-receipt-img')), findsOneWidget);
    await tapKey(tester, 'tax-claim-save');
    final id = claimOf(st)['receiptId'] as String;
    final f = v.files[id]!;
    expect(f.type, 'image/jpeg');
    expect(img.decodeJpg(f.bytes)!.width, 1600);

    // Remove, then Save: the photo leaves the vault with the claim's link.
    // The row's words open the claim (its chip opens the files).
    final row = find.byKey(Key('tax-claim-${claimOf(st)['id']}'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getTopLeft(row) + const Offset(20, 12));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tax-claim-receipt-img')), findsOneWidget);
    await tapKey(tester, 'tax-claim-receipt-remove');
    expect(find.byKey(const Key('tax-claim-receipt-none')), findsOneWidget);
    await tapKey(tester, 'tax-claim-save');
    expect(claimOf(st)['receiptId'], '');
    expect(v.files, isEmpty);
  });

  testWidgets('a failed seal keeps the claim and says so', (tester) async {
    receiptCompressor = (b, t) async => throw StateError('disk full');
    final (st, v) = await boot(tester, sample());
    await tapKey(tester, 'tax-claim-add');
    await tester.enterText(find.byKey(const Key('tax-claim-amount')), '80');
    await tapKey(tester, 'tax-claim-photo');
    await tapKey(tester, 'tax-claim-save');
    expect(claimOf(st)['amount'], 80);
    expect(claimOf(st)['receiptId'], '');
    expect(
      find.text(
        "Couldn't save the receipt photo — the claim was saved without it",
      ),
      findsOneWidget,
    );
  });

  testWidgets('Add receipt, then view it and add a PDF document', (
    tester,
  ) async {
    final (st, v) = await boot(tester, sample(claims: [claim()]));
    await tapKey(tester, 'tax-docs-c1');
    expect(find.byKey(const Key('tax-review-sheet')), findsOneWidget);
    expect(find.text('Add later'), findsOneWidget);
    await tapKey(tester, 'tax-review-receipt-file');
    expect(find.byKey(const Key('tax-review-staged-receipt')), findsOneWidget);
    await tapKey(tester, 'tax-review-save');
    expect(find.byKey(const Key('tax-review-sheet')), findsNothing);
    final rid = claimOf(st)['receiptId'] as String;
    expect(v.files[rid]!.type, 'image/jpeg');

    // The chip now opens the files.
    await tapKey(tester, 'tax-view-c1');
    expect(find.byKey(const Key('tax-receipt-sheet')), findsOneWidget);
    expect(find.byKey(const Key('tax-receipt-img-0')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('tax-receipt-caption'))).data,
      contains('Buku sekolah'),
    );

    receiptFilePicker = ({bool pdf = false}) async => (
      bytes: Uint8List.fromList('%PDF-1.4'.codeUnits),
      type: 'application/pdf',
      name: 'surat.pdf',
    );
    String? shared;
    receiptShareFile = (b, name) async => shared = name;
    await tapKey(tester, 'tax-receipt-share-0');
    expect(shared, '2026-11-02-lifestyle-receipt.jpg');
    await tapKey(tester, 'tax-receipt-add');
    expect(find.byKey(const Key('tax-review-has-receipt')), findsOneWidget);
    expect(find.byKey(const Key('tax-review-receipt-file')), findsNothing);
    await tapKey(tester, 'tax-review-doc-file');
    expect(find.text('surat.pdf'), findsOneWidget);
    await tapKey(tester, 'tax-review-save');
    final docs = (claimOf(st)['docIds'] as List).cast<String>();
    expect(docs, hasLength(1));
    expect(v.files[docs.single]!.type, 'application/pdf');

    await tapKey(tester, 'tax-view-c1');
    expect(find.text('Receipt + 1'), findsOneWidget);
    await tapKey(tester, 'tax-receipt-pdf-1');
    expect(shared, '2026-11-02-lifestyle-document-1.pdf');
  });

  testWidgets("a missing file says it can't be opened", (tester) async {
    await boot(tester, sample(claims: [claim(receiptId: 'gone')]));
    await tapKey(tester, 'tax-view-c1');
    expect(
      find.text("Receipt: can't be opened on this device."),
      findsOneWidget,
    );
  });

  testWidgets('the scan of a spend is offered as its receipt', (tester) async {
    final v = MemVault();
    final sid = await v.put(photo, type: 'image/png');
    final (st, _) = await boot(
      tester,
      sample(
        claims: [claim()],
        scans: [
          {'id': sid, 'e': 'e1', 'at': 1},
        ],
      ),
      vault: v,
    );
    // Opening Tax copied the scan onto the claim that had none.
    final rid = claimOf(st)['receiptId'] as String;
    expect(rid, isNot(''));
    expect(rid, isNot(sid));
    expect(v.files[rid]!.bytes, photo);
    expect(find.byKey(const Key('tax-view-c1')), findsOneWidget);
  });

  test('taxKeepScanReceipt keeps one photo per spend, capped', () async {
    final dir = Directory.systemTemp.createTempSync('scan');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/scan.png';
    File(path).writeAsBytesSync(photo);
    final v = MemVault();
    final st = DuitfulState.coerce(sample(claims: [claim()]), now: now).raw;
    var saves = 0;
    final id = await taxKeepScanReceipt(
      st,
      v,
      {'id': 'e1', 'kind': 'expense'},
      path,
      now: now,
      save: () => saves++,
    );
    expect(id, isNot(''));
    expect(taxScanFor(st, 'e1')!['id'], id);
    // The claim on that spend got its own copy.
    final c = ((st['tax'] as Map)['claims'] as List).single as Map;
    expect(c['receiptId'], isNot(id));
    expect(v.files, hasLength(2));
    expect(saves, 2);
    // Once per spend; never for a debt payment.
    expect(await taxKeepScanReceipt(st, v, {'id': 'e1'}, path, now: now), '');
    expect(
      await taxKeepScanReceipt(
        st,
        v,
        {'id': 'd1', 'kind': 'debt'},
        path,
        now: now,
      ),
      '',
    );
    // Past the cap the oldest goes, file and all.
    (st['tax'] as Map)['scans'] = <Object?>[
      for (var i = 0; i < kTaxScanKeepMax; i++)
        {'id': await v.put(photo), 'e': 'x$i', 'at': i},
    ];
    final first = ((st['tax'] as Map)['scans'] as List).first['id'];
    await taxKeepScanReceipt(st, v, {'id': 'e9'}, path, now: now);
    expect((st['tax'] as Map)['scans'], hasLength(kTaxScanKeepMax));
    expect(v.files.containsKey(first), isFalse);
  });
}
