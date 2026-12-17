import 'package:duitful/widgets/bento.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cards fill the shortest column and end on one edge', () {
    final p = packBento([300, 250, 200, 220], 2, 0);
    expect(p.used, 2);
    expect([for (final s in p.slots) s.column], [0, 1, 1, 0]);
    expect(p.height, 520);
    // Each column's cards add up to the group's height.
    for (final c in [0, 1]) {
      final sum = p.slots
          .where((s) => s.column == c)
          .fold<double>(0, (a, s) => a + s.height);
      expect(sum, closeTo(520, 0.01));
    }
  });

  test('fewer cards than columns share the row', () {
    expect(packBento([120], 3, 0).used, 1);
    expect(packBento([120, 90], 3, 0).used, 2);
  });
}
