/// The receipt photos and documents kept for tax (taxReceiptPut / Get /
/// Delete / Rekey in app/tax.js): one file each in the app's support folder,
/// `<id>.json` = {id, iv, ct, type, at}, sealed with the vault's key exactly
/// as the web app sealed them in IndexedDB, so the photos the old app kept
/// (copied over by lib/data/legacy.dart) open here as they are.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'state.dart' show uid;
import 'vault_crypto.dart';

/// Seals and opens bytes: the vault's key, or a fake in tests.
abstract class ReceiptSealer {
  Future<({String iv, String ct})> seal(List<int> plain);
  Future<Uint8List> open(String iv, String ct);
}

class KeySealer implements ReceiptSealer {
  KeySealer(this.key, [this.random]);
  final VaultKey key;
  final Random? random;
  @override
  Future<({String iv, String ct})> seal(List<int> plain) =>
      key.sealBytes(plain, random);
  @override
  Future<Uint8List> open(String iv, String ct) => key.openBytes(iv, ct);
}

/// One kept file, opened.
typedef ReceiptFile = ({String id, Uint8List bytes, String type, int at});

class ReceiptVault {
  ReceiptVault(this.dir, this.sealer, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Directory dir;
  final ReceiptSealer sealer;
  final DateTime Function() _clock;

  File _file(String id) => File(
    '${dir.path}${Platform.pathSeparator}${Uri.encodeComponent(id)}.json',
  );

  /// Keeps [bytes]; returns the new id.
  Future<String> put(Uint8List bytes, {String type = 'image/jpeg'}) async {
    await dir.create(recursive: true);
    final id = uid();
    final s = await sealer.seal(bytes);
    await _file(id).writeAsString(
      jsonEncode({
        'id': id,
        'iv': s.iv,
        'ct': s.ct,
        'type': type,
        'at': _clock().millisecondsSinceEpoch,
      }),
      flush: true,
    );
    return id;
  }

  /// A kept file, or null when it is missing or won't open.
  Future<ReceiptFile?> get(String id) async {
    if (id.isEmpty) return null;
    try {
      final f = _file(id);
      if (!await f.exists()) return null;
      final rec = jsonDecode(await f.readAsString()) as Map;
      final bytes = await sealer.open('${rec['iv']}', '${rec['ct']}');
      return (
        id: id,
        bytes: bytes,
        type: rec['type'] is String ? rec['type'] as String : 'image/jpeg',
        at: rec['at'] is num ? (rec['at'] as num).toInt() : 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// A copy under a new id (a claim keeps its own copy of a scan).
  Future<String?> copy(String id) async {
    final f = await get(id);
    if (f == null) return null;
    return put(f.bytes, type: f.type);
  }

  Future<void> delete(String id) async {
    if (id.isEmpty) return;
    try {
      final f = _file(id);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<List<String>> ids() async {
    if (!await dir.exists()) return const [];
    final out = <String>[];
    await for (final e in dir.list()) {
      final name = e.uri.pathSegments.last;
      if (e is File && name.endsWith('.json')) {
        out.add(Uri.decodeComponent(name.substring(0, name.length - 5)));
      }
    }
    return out;
  }

  /// taxReceiptsRekey: every file resealed under [next]. One that won't
  /// open stays as it is; it never blocks the change.
  Future<void> rekey(ReceiptSealer next) async {
    for (final id in await ids()) {
      try {
        final f = _file(id);
        final rec = (jsonDecode(await f.readAsString()) as Map)
            .cast<String, dynamic>();
        final plain = await sealer.open('${rec['iv']}', '${rec['ct']}');
        final s = await next.seal(plain);
        await f.writeAsString(
          jsonEncode({...rec, 'iv': s.iv, 'ct': s.ct}),
          flush: true,
        );
      } catch (_) {}
    }
  }

  /// Files nothing points at any more (a deleted claim or spend, once its
  /// Undo is long gone): removed on the next unlock.
  Future<int> sweep(Set<String> keep) async {
    var n = 0;
    for (final id in await ids()) {
      if (keep.contains(id)) continue;
      await delete(id);
      n++;
    }
    return n;
  }

  /// "Reset and wipe data": the photos go with the vault.
  Future<void> wipe() async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}

/// Every receipt id the vault still points at: claims' receipts and
/// documents, and the kept scans.
Set<String> receiptIdsIn(Map st) {
  final out = <String>{};
  final t = st['tax'];
  if (t is! Map) return out;
  for (final c in t['claims'] is List ? t['claims'] as List : const []) {
    if (c is! Map) continue;
    if (c['receiptId'] is String && c['receiptId'] != '') {
      out.add(c['receiptId'] as String);
    }
    for (final d in c['docIds'] is List ? c['docIds'] as List : const []) {
      if (d is String && d.isNotEmpty) out.add(d);
    }
  }
  for (final x in t['scans'] is List ? t['scans'] as List : const []) {
    if (x is Map && x['id'] is String) out.add(x['id'] as String);
  }
  return out;
}
