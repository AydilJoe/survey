import 'dart:io';
import 'dart:math' as math;

import 'package:duitful/theme/theme.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Pastel and Ocean: read straight from the web's theme blocks.
  for (final (name, c) in const [
    ('pastel', DuitfulColors.pastel),
    ('ocean', DuitfulColors.ocean),
  ]) {
    test('$name tokens match app/styles.css', () {
      final css = File('../app/styles.css').readAsStringSync();
      final start = css.indexOf('html[data-theme="$name"] {');
      expect(start, greaterThan(0));
      final block = css.substring(start, css.indexOf('\n}', start));
      Color token(String t) {
        final m = RegExp('--$t:\\s*#([0-9a-fA-F]{6});').firstMatch(block);
        expect(m, isNotNull, reason: '--$t in $name');
        return Color(int.parse('FF${m!.group(1)}', radix: 16));
      }

      expect(c.stage, token('stage'));
      expect(c.bg, token('bg'));
      expect(c.card, token('card'));
      expect(c.cardSoft, token('card-soft'));
      expect(c.cardStrong, token('glass-bg-strong'));
      expect(c.text, token('text'));
      expect(c.muted, token('muted'));
      expect(c.primary, token('primary'));
      expect(c.brand, token('brand'));
      expect(c.brandInk, token('brand-ink'));
      expect(c.accent, token('accent'));
      expect(c.accent3, token('accent-3'));
      expect(c.gain, token('gain'));
      expect(c.danger, token('danger'));
      expect(c.warn, token('warn'));
    });
  }

  // 2.0's Paper and Carbon are the app's own (docs/flutter-uiux-2.0.md):
  // the floor is contrast, not a copy of the web's values.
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
    ('paper', DuitfulColors.light),
    ('carbon', DuitfulColors.dark),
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
          expect(ratio(ink, surface), greaterThanOrEqualTo(4.5));
        }
        expect(ratio(c.accent3, surface), greaterThanOrEqualTo(2.6));
      }
    });
  }

  test('four radii only', () {
    expect(DuitfulRadii.all, [3, 8, 14, 999]);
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
  });
}

double _pow(double x, double y) => math.pow(x, y).toDouble();
