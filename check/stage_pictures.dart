import 'dart:io';
import 'package:duitful/widget/boat_kit.dart';
import 'package:duitful/widget/boat_widget.dart';
import 'package:duitful/data/debt_water.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:convert';
import 'boat_widget_test.dart' show FakeBoatKit, everyState;
import 'debt_water_test.dart' show now, see, vault;

void main() {
  testWidgets('stage', (tester) async {
    await tester.runAsync(() async {
      final states = {for (final e in everyState().entries) e.key.name: e.value};
      states['deepest'] = vault(apr: 36, min: 150, bills: 5000);
      states['nearly'] = vault(balance: 500, min: 100, paidOn: '2026-12-01');
      for (final e in states.entries) {
        final kit = FakeBoatKit(wantsLayers: true);
        boatKit = kit;
        await BoatSync().sync(e.value, now, on: true);
        final d = Directory('build/stage/${e.key}')..createSync(recursive: true);
        for (final l in kit.layers.entries) {
          File('${d.path}/${l.key}.png').writeAsBytesSync(l.value);
        }
        File('${d.path}/picture.json').writeAsStringSync(jsonEncode(kit.sent.single));
        // ignore: avoid_print
        print('${e.key}: ${jsonEncode(kit.sent.single)}');
      }
    });
  });
}
