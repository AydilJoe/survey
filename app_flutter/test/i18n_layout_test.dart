import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/sample.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/i18n.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The web's e2e check: nothing sticks out at 360px in any language. A
/// RenderFlex overflow fails the test by itself.
void main() {
  final now = DateTime(2026, 12, 10, 9);
  tearDown(() => debugSetLanguage('en', const {}));

  for (final code in ['ms', 'zh']) {
    testWidgets('every tab fits at 360px in $code', (tester) async {
      debugSetLanguage(
        code,
        (jsonDecode(File('assets/i18n/$code.json').readAsStringSync()) as Map)
            .cast<String, String>(),
      );
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        DuitfulApp(
          vault: VaultController.unlocked(sampleState(now)),
          now: now,
          themeMode: ThemeMode.light,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(tr('Balance left this month')), findsOneWidget);
      for (final tab in ['monthly', 'debts', 'savings', 'home']) {
        await tester.tap(find.byKey(Key('tab-$tab')));
        await tester.pumpAndSettle();
        // Scroll the whole page so every card is laid out.
        final list = find.byType(Scrollable).first;
        for (var i = 0; i < 8; i++) {
          await tester.drag(list, const Offset(0, -500));
          await tester.pumpAndSettle();
        }
      }
    });
  }
}
