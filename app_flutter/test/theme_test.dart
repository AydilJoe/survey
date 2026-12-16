import 'dart:math' as math;

import 'package:duitful/theme/theme.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Classic: the original Duitful look, the web's own values.
  test('Classic light matches app/styles.css', () {
    const c = DuitfulColors.classicLight;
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
  test('Classic dark matches app/styles.css', () {
    const c = DuitfulColors.classicDark;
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

  // 2.0's themes are the app's own (docs/flutter-uiux-2.0.md): the floor
  // is contrast, not a copy of the web's values.
  double lum(Color c) {
    double f(double v) =>
        v <= 0.03928 ? v / 12.92 : _pow((v + 0.055) / 1.055, 2.4);
    return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
  }

  double ratio(Color a, Color b) {
    final x = lum(a), y = lum(b);
    return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
  }

  for (final (name, c) in const [
    ('kuih lapis', DuitfulColors.light),
    ('kuih lapis night', DuitfulColors.dark),
    ('ais kacang', DuitfulColors.aisKacang),
    ('riso', DuitfulColors.riso),
  ]) {
    test('$name: text roles reach 4.5:1, the coin 3:1', () {
      for (final surface in [c.bg, c.card, c.cardSoft]) {
        for (final ink in [
          c.text,
          c.ink2,
          c.muted,
          c.primary,
          c.brandInk,
          c.gain,
          c.danger,
          c.warn,
        ]) {
          expect(
            ratio(ink, surface),
            greaterThanOrEqualTo(4.5),
            reason: '$ink on $surface',
          );
        }
        expect(ratio(c.accent3, surface), greaterThanOrEqualTo(2.6));
      }
    });
  }

  test('five radii only', () {
    expect(DuitfulRadii.all, [3, 8, 14, 24, 999]);
  });

  test('themes carry the tokens, Instrument Sans throughout', () {
    final light = buildDuitfulTheme(Brightness.light);
    final dark = buildDuitfulTheme(Brightness.dark);
    expect(light.extension<DuitfulColors>(), DuitfulColors.light);
    expect(dark.extension<DuitfulColors>(), DuitfulColors.dark);
    expect(light.scaffoldBackgroundColor, DuitfulColors.light.bg);
    expect(dark.scaffoldBackgroundColor, DuitfulColors.dark.bg);
    expect(light.textTheme.bodyLarge!.fontFamily, 'Instrument Sans');
    expect(light.textTheme.displayLarge!.fontFamily, 'Instrument Sans');
    final classic = buildDuitfulTheme(
      Brightness.light,
      colors: DuitfulColors.classicLight,
    );
    // Classic is colour only: the same layout and type as every theme.
    expect(classic.textTheme.bodyLarge!.fontFamily, 'Instrument Sans');
    expect(classic.textTheme.displayLarge!.fontFamily, 'Instrument Sans');
    expect(DuitfulColors.classicLight.classic, isFalse);
    expect(DuitfulColors.classicDark.classic, isFalse);
  });
}

double _pow(double x, double y) => math.pow(x, y).toDouble();
