// The encrypted relay (split.js, "the encrypted relay"): each bill gets a
// mailbox on duitful.app that Duitful cannot read. The mailbox id and an
// AES-GCM key ride at the end of every link for that bill, after "~" in the
// fragment, so the server only ever holds ciphertext.
//
//   box     the bill as everyone in it sees it (only its creator writes it)
//   events  "I've paid" from a friend's page or their own Duitful
//
// Sealing is byte-for-byte split.js and /split/index.html: AES-GCM with a
// fresh 12-byte IV, `duitful-relay/1/<kind>/<id>` as associated data, and
// base64url(iv ‖ ciphertext ‖ tag). Change all three together.
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart' show compute;
import 'package:http/testing.dart' show MockClient;
import 'package:image/image.dart' as img;

import '../data/coerce.dart';
import '../data/js.dart';
import '../data/state.dart';
import 'split_core.dart';
import 'split_pick.dart' show pickOf, splitPickApply;

const String kRelayUrl = 'https://duitful.app/api/relay/';
const int kRelaySeenCap = 120;

/// SPLIT_RELAY_PHOTO_PX: the receipt photo's long side, at most.
const int kRelayPhotoPx = 1400;

/// splitRelayPendingPhoto: a bill made from a scan keeps its photo path here
/// (this session only) until its share sheet sends it up once.
final Map<String, String> relayPendingPhoto = {};

/// splitRelayJpeg: downscaled to [kRelayPhotoPx] on the long side, JPEG
/// at 72. Null when the bytes aren't a picture.
List<int>? relayJpeg(List<int> bytes) {
  final im = img.decodeImage(Uint8List.fromList(bytes));
  if (im == null) return null;
  final long = max(im.width, im.height);
  final out = long > kRelayPhotoPx
      ? img.copyResize(
          im,
          width: im.width >= im.height ? kRelayPhotoPx : null,
          height: im.width >= im.height ? null : kRelayPhotoPx,
          interpolation: img.Interpolation.average,
        )
      : im;
  return img.encodeJpg(out, quality: 72);
}

String relayRandom(int bytes, [Random? random]) {
  final r = random ?? Random.secure();
  return splitBytesToB64Url([for (var i = 0; i < bytes; i++) r.nextInt(256)]);
}

List<int> _aad(Json relay, String kind) =>
    utf8.encode('duitful-relay/1/$kind/${relay['id']}');

final _gcm = AesGcm.with128bits();

Future<String> relaySealBytes(
  Json relay,
  String kind,
  List<int> bytes, {
  Random? random,
}) async {
  final iv = [
    for (var i = 0; i < 12; i++) (random ?? Random.secure()).nextInt(256),
  ];
  final box = await _gcm.encrypt(
    bytes,
    secretKey: SecretKey(splitB64UrlToBytes('${relay['key']}')),
    nonce: iv,
    aad: _aad(relay, kind),
  );
  return splitBytesToB64Url([...iv, ...box.cipherText, ...box.mac.bytes]);
}

Future<List<int>?> relayOpenBytes(Json relay, String kind, String text) async {
  try {
    final all = splitB64UrlToBytes(text);
    if (all.length < 12 + 16 + 1) return null;
    return await _gcm.decrypt(
      SecretBox(
        all.sublist(12, all.length - 16),
        nonce: all.sublist(0, 12),
        mac: Mac(all.sublist(all.length - 16)),
      ),
      secretKey: SecretKey(splitB64UrlToBytes('${relay['key']}')),
      aad: _aad(relay, kind),
    );
  } catch (_) {
    return null; // not sealed with this bill's key: noise, ignored
  }
}

Future<String> relaySeal(
  Json relay,
  String kind,
  Object obj, {
  Random? random,
}) =>
    relaySealBytes(relay, kind, utf8.encode(jsStringify(obj)), random: random);

Future<Json?> relayOpen(Json relay, String kind, String text) async {
  final bytes = await relayOpenBytes(relay, kind, text);
  if (bytes == null) return null;
  try {
    final o = jsonDecode(utf8.decode(bytes));
    return o is Map ? Map<String, dynamic>.from(o) : null;
  } catch (_) {
    return null;
  }
}

/// splitRelayHash: whether the box changed since the last upload.
String relayHash(String text) {
  var h = 0x811c9dc5;
  final bytes = utf8.encode(text);
  for (final b in bytes) {
    h ^= b;
    h = (h * 16777619) & 0xffffffff;
  }
  return '${h.toRadixString(36)}.${bytes.length.toRadixString(36)}';
}

Json? relayEnsure(SplitBook b, Json rec) => b.ensureRelay(rec);

/// splitRelayBox: what everyone holding the link sees.
Json relayBox(SplitBook b, Json rec) {
  final r = rec['relay'] as Map;
  return {
    'v': 1,
    'k': rec['kind'],
    'ti': rec['title'],
    'd': rec['date'],
    'dd': '${rec['dueDate'] ?? ''}',
    'fr': b.me,
    'tot': rec['total'],
    'rem': '${r['rem'] ?? ''}',
    'ph': r['photo'] == true,
    'p': [
      for (final p in SplitBook.billPeople(rec))
        {
          'id': p['id'],
          'n': p['name'],
          'a': p['amount'],
          'pd': SplitBook.personPaid(p),
          'st': p['status'],
          'nt': '${p['note'] ?? ''}',
          if ('${p['pk'] ?? ''}'.isNotEmpty) 'pk': p['pk'],
        },
    ],
    // The receipt to tick, and who has ticked what so far, so every friend's
    // page shows the shared dishes and its running share.
    if (rec['pick'] is Map)
      'pk': () {
        final pk = rec['pick'] as Map;
        final picks = pk['picks'];
        return {
          'it': pk['items'],
          'ch': pk['charges'],
          'cm': pk['cm'],
          'me': pk['mine'],
          'by': [
            if (picks is Map)
              for (final e in picks.entries)
                {
                  'k': e.key,
                  'n': (e.value as Map)['n'],
                  'it': (e.value as Map)['it'],
                },
          ],
          'dn': pk['done'] == true,
        };
      }(),
  };
}

class RelayReply {
  const RelayReply(this.ok, this.status, this.json);
  final bool ok;
  final int status;
  final Json? json;
}

/// The relay's three operations, through one client tests can swap.
class SplitRelay {
  SplitRelay(this.client);
  http.Client client;

  bool _syncing = false;
  DateTime? _lastPoll;

  Future<RelayReply> fetch(String op, {String? id, Json? body}) async {
    final uri = Uri.parse(
      '$kRelayUrl?op=$op${id != null ? '&id=${Uri.encodeQueryComponent(id)}' : ''}',
    );
    try {
      final res = body != null
          ? await client
                .post(
                  uri,
                  headers: {'Content-Type': 'application/json'},
                  body: jsonEncode(body),
                )
                .timeout(const Duration(seconds: 15))
          : await client.get(uri).timeout(const Duration(seconds: 15));
      Json? json;
      try {
        final o = jsonDecode(res.body);
        if (o is Map) json = Map<String, dynamic>.from(o);
      } catch (_) {}
      return RelayReply(
        res.statusCode >= 200 && res.statusCode < 300,
        res.statusCode,
        json,
      );
    } catch (_) {
      return const RelayReply(false, 0, null);
    }
  }

  static List<Json> owned(SplitBook b) {
    final out = <Json>[];
    for (final r in b.outList) {
      final relay = r['relay'];
      if (relay is! Map || '${relay['token'] ?? ''}'.isEmpty) continue;
      // Writable maps whatever shape they were loaded in.
      final w = SplitBook.writable(relay);
      if (!identical(w, relay)) r['relay'] = w;
      final c = w['claims'];
      w['claims'] = c is Map ? SplitBook.writable(c) : <String, dynamic>{};
      final seen = w['seen'];
      w['seen'] = [
        if (seen is List)
          for (final x in seen) '$x',
      ];
      out.add(r);
    }
    return out;
  }

  /// splitRelayPrune: claims are for open people only.
  static void prune(Json rec) {
    final claims = (rec['relay'] as Map)['claims'];
    if (claims is! Map) return;
    for (final pid in claims.keys.toList()) {
      final p = SplitBook.peopleOf(rec).where((x) => x['id'] == pid);
      if (p.isEmpty ||
          p.first['status'] != 'open' ||
          SplitBook.personRemaining(p.first) <= 0) {
        claims.remove(pid);
      }
    }
  }

  /// splitRelaySync: uploads each changed box. True when something was
  /// uploaded (the caller saves the new hashes).
  Future<bool> sync(SplitBook b) async {
    if (_syncing) return false;
    _syncing = true;
    var changed = false;
    try {
      for (final rec in owned(b)) {
        prune(rec);
        final relay = rec['relay'] as Json;
        final box = relayBox(b, rec);
        final h = relayHash(jsStringify(box));
        if (relay['h'] == h) continue;
        final res = await fetch(
          'put',
          body: {
            'id': relay['id'],
            'token': relay['token'],
            'box': await relaySeal(relay, 'box', box),
          },
        );
        if (res.ok) {
          relay['h'] = h;
          changed = true;
        } else if (res.status == 503 || res.status == 404 || res.status == 0) {
          break;
        }
      }
    } finally {
      _syncing = false;
    }
    return changed;
  }

  /// splitRelayPoll: "I've paid" from the mailboxes of bills with someone
  /// still open. Each becomes a claim on that person's row. Returns the
  /// first new claim's person (or null) and whether anything changed.
  Future<({String? fresh, bool changed})> poll(
    SplitBook b, {
    bool force = false,
  }) async {
    final last = _lastPoll;
    if (!force && last != null && b.now.difference(last).inSeconds < 60) {
      return (fresh: null, changed: false);
    }
    _lastPoll = b.now;
    String? fresh;
    var changed = false;
    var picked = false;
    final recs = owned(b).where(
      (r) =>
          SplitBook.peopleOf(r).any((p) => p['status'] == 'open') ||
          (r['pick'] is Map && (r['pick'] as Map)['done'] != true),
    );
    for (final rec in recs) {
      final relay = rec['relay'] as Json;
      final res = await fetch('get', id: '${relay['id']}');
      if (res.status == 404 && '${relay['h'] ?? ''}'.isNotEmpty) {
        relay['h'] = '';
        changed = true;
        continue;
      }
      if (!res.ok || res.json == null) {
        if (res.status == 503 || res.status == 0) break;
        continue;
      }
      final events = res.json!['events'];
      if (events is! List) continue;
      final seen = relay['seen'] as List<String>;
      for (final ev in events) {
        if (ev is! String) continue;
        final o = await relayOpen(relay, 'event', ev);
        if (o == null || o['e'] is! String || seen.contains(o['e'])) continue;
        if (o['t'] == 'pick' && pickOf(rec)?['done'] == false) {
          seen.add(o['e'] as String);
          if (splitPickApply(rec, o, nowMs: b.now.millisecondsSinceEpoch)) {
            changed = true;
            picked = true;
          }
          continue;
        }
        if (o['t'] != 'paid') continue;
        seen.add(o['e'] as String);
        changed = true;
        final person = SplitBook.peopleOf(rec).where((p) => p['id'] == o['id']);
        if (person.isEmpty || person.first['status'] != 'open') continue;
        final p = person.first;
        final a = round2(max(0.0, finiteOr0(o['a'])));
        final claims = relay['claims'] as Json;
        claims['${p['id']}'] = {
          'a': a > 0 ? a : SplitBook.personRemaining(p),
          'd': isIsoDay(o['d']) ? o['d'] : b.today,
          'fr': oneLine(o['fr'], kSplitNameMax),
        };
        fresh ??= '${p['id']}';
      }
      if (seen.length > kRelaySeenCap) {
        seen.removeRange(0, seen.length - kRelaySeenCap);
      }
    }
    // New ticks go back out in the box, so the next friend sees them.
    if (picked) await sync(b);
    return (fresh: fresh, changed: changed);
  }

  /// splitRelayAttachPhoto: the receipt photo, sealed like everything else,
  /// hung off the bill's mailbox. The caller saves.
  Future<bool> attachPhoto(SplitBook b, Json rec, List<int> picture) async {
    if (b.ensureRelay(rec) == null) return false;
    final jpeg = await compute(relayJpeg, picture);
    if (jpeg == null) return false;
    // The box has to exist before a photo can hang off it.
    if ('${(rec['relay'] as Map)['h'] ?? ''}'.isEmpty) await sync(b);
    final relay = rec['relay'] as Json;
    final res = await fetch(
      'photo',
      body: {
        'id': relay['id'],
        'token': relay['token'],
        'photo': await relaySealBytes(relay, 'photo', jpeg),
      },
    );
    if (!res.ok) return false;
    relay['photo'] = true;
    await sync(b);
    return true;
  }

  /// splitRelayPostPaid: the friend side, settling a request that came
  /// with a mailbox.
  Future<bool> postPaid(
    Json relay, {
    required String id,
    required double amount,
    required String date,
    required String from,
  }) async {
    final event = await relaySeal(relay, 'event', {
      't': 'paid',
      'e': relayRandom(9),
      'id': id,
      'a': round2(amount),
      'd': date,
      'fr': oneLine(from, kSplitNameMax),
    });
    final res = await fetch('event', body: {'id': relay['id'], 'event': event});
    return res.ok;
  }
}

/// The app's relay. Under `flutter test` it answers 503 (no relay here, the
/// links still carry everything) unless a test swaps in its own client.
SplitRelay splitRelay = SplitRelay(
  Platform.environment.containsKey('FLUTTER_TEST')
      ? MockClient((_) async => http.Response('', 503))
      : http.Client(),
);

/// The claim on a person's row as a receipt to confirm (splitRelayReviewClaim).
SplitPaidClaim? relayClaimFor(SplitBook b, String personId) {
  final found = b.findPerson(personId);
  final relay = found?.rec['relay'];
  final claims = relay is Map ? relay['claims'] : null;
  final c = claims is Map ? claims[personId] : null;
  if (found == null || c is! Map) return null;
  final res = b.ingestPaid({
    't': 'paid',
    'id': personId,
    'a': c['a'],
    'd': c['d'],
    'fr': c['fr'],
  });
  if (res.claim == null) claims!.remove(personId);
  return res.claim;
}

/// splitRelayNoteReminder: the box shows "reminded today" to the friend.
/// The caller saves and syncs.
bool relayNoteReminder(SplitBook b, Json rec) {
  final r = rec['relay'];
  if (r is! Map || r['rem'] == b.today) return false;
  r['rem'] = b.today;
  return true;
}
