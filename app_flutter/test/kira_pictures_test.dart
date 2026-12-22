@Tags(['pictures'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:duitful/debts/debt_water_card.dart';
import 'package:duitful/theme/theme.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'debt_water_test.dart' show vault;

void main() {
  testWidgets('pictures', (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(1480, 2600);
    addTearDown(tester.view.reset);
    final states = [
      vault(),
      vault(bills: 3700),
      vault(extra: 400),
      vault(apr: 24, min: 150),
      vault(paidOn: '2026-11-04'),
      vault(balance: 0, paidOn: '2026-12-01'),
      vault(debts: []),
    ];
    final now = DateTime(2026, 12, 10, 9);
    for (final b in Brightness.values) {
      final key = GlobalKey();
      final c = b == Brightness.dark ? DuitfulColors.dark : DuitfulColors.light;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDuitfulTheme(b),
          home: Material(
            child: SingleChildScrollView(
              child: RepaintBoundary(
                key: key,
                child: ColoredBox(
                  color: c.bg,
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final s in states)
                        SizedBox(
                          width: 360,
                          child: DebtWaterCard(state: s, now: now),
                        ),
                      SizedBox(
                        width: 360,
                        child: HomeWater(state: states[0], now: now),
                      ),
                      SizedBox(
                        width: 360,
                        child: HomeWater(state: states[5], now: now),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 2)),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: 1.5);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final f = File('build/kira/${b.name}.png')
          ..parent.createSync(recursive: true);
        f.writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
  });
}
