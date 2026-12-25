import 'dart:convert';
import 'dart:io';

import 'package:duitful/capture/alert_templates.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every example and made-up trick from alert-templates/, read here as the
/// library's own reader reads them.
void main() {
  final rows = (jsonDecode(
    File('test/fixtures/alert_readings.json').readAsStringSync(),
  ) as List).cast<Map<String, dynamic>>();

  test('the app reads every alert like the library', () {
    for (final x in rows) {
      final why = '${x['title']} | ${x['text']}';
      final got = readAlertTemplate(
        x['package'] as String,
        x['title'] as String,
        x['text'] as String,
      );
      final want = x['read'] as Map<String, dynamic>?;
      expect(got == null, want == null, reason: why);
      if (got == null || want == null) continue;
      expect(got.id, want['id'], reason: why);
      expect(got.dir, want['direction'], reason: why);
      expect(got.kind, want['kind'], reason: why);
      if (got.dir == 'none') continue;
      expect(got.amount, (want['amount'] as num).toDouble(), reason: why);
      expect(got.currency, want['currency'], reason: why);
      expect(got.party, want['party'], reason: why);
      expect(got.label, want['label'], reason: why);
    }
  });

  test('reading is quick, also on a long odd text', () {
    final long =
        'You have paid RM1.00 to ${'KEDAI RM2.00 on 12 '.length} '
        '${List.filled(60, 'KEDAI RM2.00 on 12').join(' ')}';
    final sw = Stopwatch()..start();
    for (final b in kAlertBooks) {
      readAlertTemplate(b.packages.first, long, long);
    }
    expect(sw.elapsedMilliseconds, lessThan(8000));
  });
}
