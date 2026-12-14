// The receipt photo store: sealed like the web app's IndexedDB records, so
// the old app's photos open here; resealed on a passcode change; swept and
// wiped with the vault.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:duitful/data/receipt_vault.dart';
import 'package:duitful/data/vault_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

Future<VaultKey> key(String code) =>
    VaultKey.derive(code, 'BwcHBwcHBwcHBwcHBwcHBw==', rounds: 1);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('receipts'));
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('a photo the web app sealed (WebCrypto AES-GCM) opens', () async {
    // Sealed by the web app's taxSeal with PBKDF2("2468", 7×16, 1 round).
    File('${dir.path}/old1.json').writeAsStringSync(
      jsonEncode({
        'id': 'old1',
        'iv': 'AwMDAwMDAwMDAwMD',
        'ct': '2Kfpb5WBsPGLB4OTlxpN5/f4mcdy3w==',
        'type': 'image/jpeg',
        'at': 5,
      }),
    );
    final v = ReceiptVault(dir, KeySealer(await key('2468')));
    final f = await v.get('old1');
    expect(f!.bytes, [255, 216, 255, 1, 2, 3]);
    expect((f.type, f.at), ('image/jpeg', 5));
    expect(
      await ReceiptVault(dir, KeySealer(await key('1357'))).get('old1'),
      isNull,
    );
  });

  test('put, get, copy, delete, rekey, sweep, wipe', () async {
    final v = ReceiptVault(dir, KeySealer(await key('2468')));
    final id = await v.put(Uint8List.fromList([1, 2, 3]), type: 'image/png');
    expect((await v.get(id))!.bytes, [1, 2, 3]);
    final copy = (await v.copy(id))!;
    expect(copy, isNot(id));
    expect((await v.get(copy))!.type, 'image/png');
    // A new passcode: every file resealed, the old key no longer opens it.
    final next = KeySealer(await key('1357'));
    await v.rekey(next);
    final w = ReceiptVault(dir, next);
    expect((await w.get(id))!.bytes, [1, 2, 3]);
    expect(await v.get(id), isNull);
    await w.delete(copy);
    expect(await w.get(copy), isNull);
    final other = await w.put(Uint8List.fromList([9]));
    expect(await w.sweep({id}), 1);
    expect(await w.get(other), isNull);
    expect((await w.ids()), [id]);
    await w.wipe();
    expect(dir.existsSync(), isFalse);
  });

  test('receiptIdsIn: claims, their documents and kept scans', () {
    expect(
      receiptIdsIn({
        'tax': {
          'claims': [
            {
              'receiptId': 'r1',
              'docIds': ['d1', ''],
            },
            {'receiptId': ''},
          ],
          'scans': [
            {'id': 's1', 'e': 'e1'},
          ],
        },
      }),
      {'r1', 'd1', 's1'},
    );
  });
}
