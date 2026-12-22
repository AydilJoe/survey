import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'story_test.dart' as s;

void main() {
  testWidgets('pictures at Christmas', (tester) async {
    final day = DateTime(2026, 12, 25, 12);
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(720, 1560);
    addTearDown(tester.view.reset);
    final st = DuitfulState.coerce(s.sample(), now: day);
    await tester.pumpWidget(DuitfulApp(vault: VaultController.unlocked(st), now: day));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byKey(const Key('btn-menu')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const Key('menu-reports')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const Key('story-open-month')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 7; i++) {
      for (var k = 0; k < 6; k++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      await expectLater(find.byType(DuitfulApp), matchesGoldenFile('pics/$i.png'));
      if (i < 6) {
        await tester.tapAt(const Offset(300, 400));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 900));
      }
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
