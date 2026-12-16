import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:duitful/data/state.dart';
import 'package:duitful/split/split_core.dart';
import 'package:duitful/split/split_relay.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

// Sealed by app/split.js (splitRelaySeal) in node with this mailbox, so the
// Flutter side opens exactly what the web and /split page write.
const webRelay = {'id': 'AAAAAAAAAAAAAAAA', 'key': 'BBBBBBBBBBBBBBBBBBBBBB'};
const webEvent =
    'ghfxRL6ynucVU-kzTxdpts9kol-FrsBa47qWknJ8ulDakZEYgyBJMQvyO4_HK9NdmWgXtJE1Jfv9-ftCfDbn0Rbyg7ITnw38B67BB499CsJeGummWGSakk7b9Cvt6s4m6A';

SplitBook book(DuitfulState s) =>
    SplitBook(s, now: DateTime(2026, 12, 13, 10), random: Random(3));

Json addBill(SplitBook b) {
  final rec = <String, dynamic>{
    'id': 'bill1',
    'kind': 'split',
    'title': 'Dinner',
    'date': '2026-12-10',
    'note': '',
    'total': 50.0,
    'dueDate': '',
    'expenseId': '',
    'people': [
      for (var i = 0; i < 2; i++)
        {
          'id': 'p$i',
          'name': i == 0 ? 'Siti' : 'Ah Kow',
          'amount': 20.0,
          'note': '',
          'status': 'open',
          'repayments': <Json>[],
          'pk': '',
        },
    ],
  };
  b.outList.add(rec);
  return rec;
}

void main() {
  test('opens an event sealed by the web app', () async {
    final o = await relayOpen(Map.of(webRelay), 'event', webEvent);
    expect(o, isNotNull);
    expect(o!['t'], 'paid');
    expect(o['id'], 'p0');
    expect(o['a'], 20);
    expect(o['fr'], 'Siti');
    // Same bytes under another kind (associated data) or mailbox: noise.
    expect(await relayOpen(Map.of(webRelay), 'box', webEvent), isNull);
    expect(
      await relayOpen(
        {'id': 'CCCCCCCCCCCCCCCC', 'key': webRelay['key']},
        'event',
        webEvent,
      ),
      isNull,
    );
    expect(await relayOpen(Map.of(webRelay), 'event', 'garbage'), isNull);
  });

  test('seal and open round-trip; hash matches split.js', () async {
    final sealed = await relaySeal(Map.of(webRelay), 'box', {'v': 1, 'x': 'é'});
    expect(await relayOpen(Map.of(webRelay), 'box', sealed), {
      'v': 1,
      'x': 'é',
    });
    expect(relayHash('{"v":1,"x":"é"}'), '10wl0uw.g');
  });

  test('a link makes the mailbox once; relayOff means none', () {
    final s = DuitfulState.coerce({});
    final b = book(s);
    final rec = addBill(b);
    final code = b.requestCode(rec, (rec['people'] as List).first as Json);
    final relay = rec['relay'] as Json;
    expect(relay['token'], hasLength(22));
    expect(code, endsWith('~${relay['id']}${relay['key']}'));
    expect(splitRelayParse(code).relay, {
      'id': relay['id'],
      'key': relay['key'],
    });
    b.requestCode(rec, (rec['people'] as List).first as Json);
    expect(rec['relay'], same(relay));

    final s2 = DuitfulState.coerce({});
    final b2 = book(s2);
    b2.split['relayOff'] = true;
    final rec2 = addBill(b2);
    expect(
      b2.requestCode(rec2, (rec2['people'] as List).first as Json),
      isNot(contains('~')),
    );
    expect(rec2['relay'], isNull);
  });

  test(
    'sync uploads a changed box once; poll turns "I\'ve paid" into a claim',
    () async {
      final s = DuitfulState.coerce({});
      final b = book(s);
      final rec = addBill(b);
      rec['relay'] = {
        ...webRelay,
        'token': 'TTTTTTTTTTTTTTTTTTTTTT',
        'h': '',
        'seen': <String>[],
        'claims': <String, dynamic>{},
        'rem': '',
        'photo': false,
      };
      final puts = <Json>[];
      final relay = SplitRelay(
        MockClient((req) async {
          final op = req.url.queryParameters['op'];
          if (op == 'put') {
            puts.add(jsonDecode(req.body) as Json);
            return http.Response('{"ok":true}', 200);
          }
          if (op == 'get') {
            return http.Response(
              jsonEncode({
                'events': [webEvent, webEvent],
              }),
              200,
            );
          }
          return http.Response('', 400);
        }),
      );

      expect(await relay.sync(b), isTrue);
      expect(puts, hasLength(1));
      expect(puts.first['token'], 'TTTTTTTTTTTTTTTTTTTTTT');
      final box = await relayOpen(
        rec['relay'] as Json,
        'box',
        '${puts.first['box']}',
      );
      expect(box!['ti'], 'Dinner');
      expect((box['p'] as List).map((p) => p['n']), ['Siti', 'Ah Kow']);
      expect(await relay.sync(b), isFalse, reason: 'unchanged box');

      final r = await relay.poll(b, force: true);
      expect(r.fresh, 'p0');
      final claims = (rec['relay'] as Json)['claims'] as Map;
      expect(claims['p0'], {'a': 20.0, 'd': '2026-12-12', 'fr': 'Siti'});
      expect((rec['relay'] as Json)['seen'], ['evt1']);
      // The same event again is not a new claim.
      claims.clear();
      final again = await relay.poll(b, force: true);
      expect(again.fresh, isNull);
      expect(claims, isEmpty);
    },
  );

  test('postPaid sends a sealed event the owner can open', () async {
    late Json sent;
    final relay = SplitRelay(
      MockClient((req) async {
        sent = jsonDecode(req.body) as Json;
        return http.Response('{"ok":true}', 200);
      }),
    );
    final ok = await relay.postPaid(
      Map.of(webRelay),
      id: 'p1',
      amount: 12.345,
      date: '2026-12-13',
      from: 'Aina',
    );
    expect(ok, isTrue);
    expect(sent['id'], webRelay['id']);
    final o = await relayOpen(Map.of(webRelay), 'event', '${sent['event']}');
    expect(o!['a'], 12.35);
    expect(o['fr'], 'Aina');
    expect(o['id'], 'p1');
  });
  test('the receipt photo: box first, sealed JPEG, 1400px long side', () async {
    final s = DuitfulState.coerce({});
    final b = book(s);
    final rec = addBill(b);
    final ops = <String>[];
    final bodies = <Json>[];
    final relay = SplitRelay(
      MockClient((req) async {
        ops.add('${req.url.queryParameters['op']}');
        bodies.add(jsonDecode(req.body) as Json);
        return http.Response('{"ok":true}', 200);
      }),
    );
    final png = img.encodePng(img.Image(width: 2000, height: 1000));
    expect(await relay.attachPhoto(b, rec, png), isTrue);
    expect(ops, ['put', 'photo', 'put']);
    final r = rec['relay'] as Json;
    expect(r['photo'], isTrue);
    final bytes = await relayOpenBytes(r, 'photo', '${bodies[1]['photo']}');
    final jpeg = img.decodeJpg(Uint8List.fromList(bytes!))!;
    expect([jpeg.width, jpeg.height], [1400, 700]);
    final box = await relayOpen(r, 'box', '${bodies[2]['box']}');
    expect(box!['ph'], isTrue);
    expect(relayJpeg([1, 2, 3]), isNull, reason: 'not a picture');
  });
}
