import 'dart:convert';
import 'dart:io';

import 'package:duitful/kira/kira_seasons.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('seasonFor matches kira-seasons.js every day 2025–2034', () {
    final rows = jsonDecode(
      File('test/fixtures/kira_seasons_golden.json').readAsStringSync(),
    ) as List;
    final want = {for (final r in rows) r[0] as String: r};
    var day = DateTime.utc(2025, 7, 1);
    var checked = 0;
    while (day.isBefore(DateTime.utc(2035))) {
      final iso = day.toIso8601String().substring(0, 10);
      final s = kiraSeasonFor(iso);
      final w = want[iso];
      if (w == null) {
        expect(s, isNull, reason: iso);
      } else {
        expect(s, isNotNull, reason: iso);
        expect(
          [
            iso,
            s!.id,
            s.look,
            s.calm,
            s.flag,
            s.strong,
            s.holiday,
            s.names,
            s.key,
            s.start,
            s.expected,
          ],
          w,
          reason: iso,
        );
        checked++;
      }
      day = day.add(const Duration(days: 1));
    }
    expect(checked, rows.length);
  });
}
