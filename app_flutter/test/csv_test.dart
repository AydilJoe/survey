// CSV backups must match the web app's byte for byte, both ways. The files
// in test/golden/csv come from the web app's own code (app/csv.js), run by
// tool/web_csv_golden.mjs at 9am on 10 Dec 2026 in Kuala Lumpur.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duitful/data/coerce.dart';
import 'package:duitful/data/csv.dart';
import 'package:duitful/data/js.dart';
import 'package:duitful/data/state.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.parse('2026-12-10T09:00:00+08:00');
Coercer coercer() => Coercer(now: now, random: Random(7));

String golden(String name) => File('test/golden/csv/$name').readAsStringSync();
Object? goldenJson(String name) => jsonDecode(golden(name));

final _uuid = RegExp(
  r'^(card-)?[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

/// Fresh ids differ from run to run (and between the apps); what must
/// match is where each one appears. Every UUID becomes "#n" in order of
/// first appearance, walking keys in sorted order.
Object? canon(Object? v, [Map<String, String>? seen]) {
  final ids = seen ?? <String, String>{};
  if (v is String && _uuid.hasMatch(v)) {
    final prefix = v.startsWith('card-') ? 'card-' : '';
    return ids.putIfAbsent(v, () => '$prefix#${ids.length + 1}');
  }
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return {for (final k in keys) k: canon(v[k], ids)};
  }
  if (v is List) return [for (final x in v) canon(x, ids)];
  if (v is num) return v.toDouble();
  return v;
}

/// The first place two JSON values differ, or null.
String? diff(Object? a, Object? b, [String path = r'$']) {
  if (a is Map && b is Map) {
    final keys = {...a.keys, ...b.keys};
    for (final k in keys) {
      if (!a.containsKey(k)) return '$path.$k: missing here, web has ${b[k]}';
      if (!b.containsKey(k)) return '$path.$k: extra here (${a[k]})';
      final d = diff(a[k], b[k], '$path.$k');
      if (d != null) return d;
    }
    return null;
  }
  if (a is List && b is List) {
    if (a.length != b.length) {
      return '$path: ${a.length} items here, ${b.length} on the web';
    }
    for (var i = 0; i < a.length; i++) {
      final d = diff(a[i], b[i], '$path[$i]');
      if (d != null) return d;
    }
    return null;
  }
  if (a is num && b is num) {
    return a == b ? null : '$path: $a here, $b on the web';
  }
  return a == b
      ? null
      : '$path: ${jsonEncode(a)} here, ${jsonEncode(b)} on the web';
}

void expectSameState(Json mine, Object? web) {
  final d = diff(canon(mine), canon(web));
  expect(d, isNull, reason: d);
}

void main() {
  test('a new vault starts as the web one does', () {
    expect(diff(emptyStateJson(), goldenJson('empty_state.json')), isNull);
  });

  test('export writes the web file byte for byte', () {
    final state = goldenJson('rich.state.json') as Json;
    final mine = toCsv(state, coercer: coercer());
    final web = golden('rich.csv');
    final a = const LineSplitter().convert(mine);
    final b = const LineSplitter().convert(web);
    for (var i = 0; i < min(a.length, b.length); i++) {
      expect(a[i], b[i], reason: 'line ${i + 1}');
    }
    expect(mine, web);
  });

  test('import reads the web file into the web vault', () {
    final r = fromCsv(golden('rich.csv'), coercer: coercer());
    final web = goldenJson('rich.import.json') as Map;
    expect(r.legacyCards, web['legacyCards']);
    expectSameState(r.state, web['state']);
  });

  for (final name in const ['legacy', 'odd']) {
    test('import of $name.in.csv matches the web', () {
      final r = fromCsv(golden('$name.in.csv'), coercer: coercer());
      final web = goldenJson('$name.import.json') as Map;
      expect(web['error'], isNull);
      expect(r.legacyCards, web['legacyCards']);
      expectSameState(r.state, web['state']);
    });
  }

  test('export → import → export changes nothing', () {
    // From an imported vault: the rich one holds a Kira correction with an
    // unknown kind on purpose, which any import (the web's too) drops.
    final first = toCsv(
      fromCsv(golden('rich.csv'), coercer: coercer()).state,
      coercer: coercer(),
    );
    final again = toCsv(
      fromCsv(first, coercer: coercer()).state,
      coercer: coercer(),
    );
    expect(again, first);
  });

  test('a file without a type column is refused', () {
    expect(() => fromCsv('name,amount\nx,1\n'), throwsA(isA<CsvFormatError>()));
    expect(() => fromCsv('\n\n'), throwsA(isA<CsvFormatError>()));
  });

  test('quoted cells keep commas, quotes and new lines', () {
    expect(parseCsv('a,"b, ""c""\nd",e\r\nf\n'), [
      ['a', 'b, "c"\nd', 'e'],
      ['f'],
    ]);
    expect(csvEscape('Cash, "petty"'), '"Cash, ""petty"""');
  });

  test('numbers read and print the JavaScript way', () {
    expect(jsNumber(''), 0);
    expect(jsNumber(null).isNaN, isTrue);
    expect(jsNumber(' 12.5 '), 12.5);
    expect(jsNumber('0x10'), 16);
    expect(jsNumber('12abc').isNaN, isTrue);
    expect(jsNumber('1e3'), 1000);
    expect(jsNumStr(5200.0), '5200');
    expect(jsNumStr(1450.5), '1450.5');
    expect(jsNumStr(0.000001), '0.000001');
    expect(jsNumStr(1e-7), '1e-7');
    expect(jsNumStr(1e21), '1e+21');
    expect(jsRound(-2.5), -2);
    expect(jsRound(2.5), 3);
    expect(
      jsStringify({
        'b': 1.0,
        '2026': 2,
        '7': [true, null, 'x'],
      }),
      '{"7":[true,null,"x"],"2026":2,"b":1}',
    );
  });

  test('keeps this device\'s Pro, ids and counters on import', () {
    final current = emptyStateJson()
      ..['pro'] = true
      ..['deviceId'] = 'dev-1'
      ..['ocrUsage'] = {'month': '2026-12', 'scans': 3};
    final imported = fromCsv(golden('rich.csv'), coercer: coercer()).state;
    final merged = keepDeviceFields(imported, current);
    expect(merged['pro'], isTrue);
    expect(merged['deviceId'], 'dev-1');
    expect((merged['ocrUsage'] as Map)['scans'], 3);
    expect((merged['debts'] as List).length, 4);
  });
}
