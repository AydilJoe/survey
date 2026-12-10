import 'package:duitful/theme/theme.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('light tokens match app/styles.css', () {
    const c = DuitfulColors.light;
    expect(
      [
        c.bg,
        c.card,
        c.cardSoft,
        c.text,
        c.muted,
        c.primary,
        c.brand,
        c.brandInk,
        c.accent,
        c.accent3,
        c.gain,
        c.danger,
      ],
      const [
        Color(0xFFEFE9DD),
        Color(0xFFF9F5ED),
        Color(0xFFF2ECE0),
        Color(0xFF241F1A),
        Color(0xFF6E6458),
        Color(0xFF1C2B38),
        Color(0xFFC8704B),
        Color(0xFFA65533),
        Color(0xFF6F9457),
        Color(0xFFC99A68),
        Color(0xFF3D6F45),
        Color(0xFFBD3A42),
      ],
    );
  });

  test('dark tokens match app/styles.css', () {
    const c = DuitfulColors.dark;
    expect(
      [
        c.bg,
        c.card,
        c.cardSoft,
        c.text,
        c.muted,
        c.primary,
        c.brand,
        c.accent,
        c.accent3,
        c.gain,
        c.danger,
      ],
      const [
        Color(0xFF191614),
        Color(0xFF221E1A),
        Color(0xFF2B2622),
        Color(0xFFF3EDE1),
        Color(0xFFA8A097),
        Color(0xFFE8D5B9),
        Color(0xFFDD8A63),
        Color(0xFF8FB277),
        Color(0xFFE4C089),
        Color(0xFF7EAA7E),
        Color(0xFFE07277),
      ],
    );
  });

  test('four radii only', () {
    expect(DuitfulRadii.all, [3, 8, 14, 999]);
  });

  test(
    'themes carry the tokens, Inter for text and Fraunces for the balance',
    () {
      final light = buildDuitfulTheme(Brightness.light);
      final dark = buildDuitfulTheme(Brightness.dark);
      expect(light.extension<DuitfulColors>(), DuitfulColors.light);
      expect(dark.extension<DuitfulColors>(), DuitfulColors.dark);
      expect(light.scaffoldBackgroundColor, DuitfulColors.light.bg);
      expect(dark.scaffoldBackgroundColor, DuitfulColors.dark.bg);
      expect(light.textTheme.bodyLarge!.fontFamily, 'Inter');
      expect(light.textTheme.displayLarge!.fontFamily, 'Fraunces');
    },
  );
}
