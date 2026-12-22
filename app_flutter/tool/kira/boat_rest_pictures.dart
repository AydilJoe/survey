// Draws the pictures the Android boat widget carries in the app: the misty
// one it shows with nothing sent yet or old numbers (three layers in three
// shapes) and the widget list's preview. Run after changing
// lib/debts/water_scene.dart:
//   flutter test tool/kira/boat_rest_pictures.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:duitful/data/debt_water.dart';
import 'package:duitful/debts/water_scene.dart';
import 'package:duitful/widget/boat_widget.dart';
import 'package:flutter_test/flutter_test.dart';

/// Nobody's numbers.
DebtWaterView _made(
  WaterState state, {
  required double level,
  required String mood,
  double drift = 0,
  int cleared = 0,
  double goals = 0,
  int buoys = 0,
}) => DebtWaterView(
  state: state,
  level: level,
  drift: drift,
  cleared: cleared,
  goals: goals,
  buoys: buoys,
  payments: 0,
  paidToday: false,
  kicking: false,
  title: '',
  line: '',
  mood: mood,
  beachIn: null,
  charge: '',
);

const _out = 'android/app/src/main/res/drawable-nodpi';

void main() {
  testWidgets('boat widget pictures', (tester) async {
    await tester.runAsync(() async {
      Directory(_out).createSync(recursive: true);
      final rest = _made(WaterState.stale, level: 0.5, mood: 'sleepy');
      for (final MapEntry(key: name, value: (w, h)) in kBoatShapes.entries) {
        for (final layer in WaterLayer.values) {
          File('$_out/kira_boat_rest_${name}_${layer.name}.png')
              .writeAsBytesSync(
                await waterLayerPng(rest, layer, width: w, height: h),
              );
        }
      }
      final preview = _made(
        WaterState.swim,
        level: 0.3,
        mood: 'happy',
        drift: 0.6,
        cleared: 45,
        goals: 0.6,
        buoys: 2,
      );
      const w = 736, h = 320;
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      for (final layer in WaterLayer.values) {
        final codec = await ui.instantiateImageCodec(
          await waterLayerPng(preview, layer, width: w, height: h),
        );
        canvas.drawImage(
          (await codec.getNextFrame()).image,
          ui.Offset.zero,
          ui.Paint(),
        );
      }
      final image = await recorder.endRecording().toImage(w, h);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/kira_boat_preview.png').writeAsBytesSync(
        png!.buffer.asUint8List(),
      );
    });
  });
}
