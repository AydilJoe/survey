import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// 2.0: one family, Instrument Sans (SIL OFL 1.1), for everything; its
/// tabular figures carry the amounts. Classic keeps Inter and Fraunces
/// (`DuitfulColors.sans` / `serif`).
const String kSans = 'Instrument Sans';

/// Tabular digits for every ringgit amount (DESIGN.md, "Figure").
const List<FontFeature> kTabular = [FontFeature.tabularFigures()];

/// Type roles from DESIGN.md. Sizes are the CSS rem values at 16px.
abstract final class DuitfulType {
  /// The balance on Home: 44, weight 500, -0.02em, tabular.
  static TextStyle display(DuitfulColors c) => TextStyle(
    fontFamily: c.serif,
    fontSize: 44,
    fontWeight: FontWeight.w500,
    height: 1,
    letterSpacing: c.classic ? -1.76 : -0.88,
    fontFeatures: c.classic ? null : kTabular,
    color: c.text,
  );

  /// The wordmark and page titles: 600, 20.
  static TextStyle wordmark(DuitfulColors c) => TextStyle(
    fontFamily: c.serif,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.5,
    letterSpacing: -0.2,
    color: c.text,
  );

  /// Card headings. Instrument Sans 600, 1.15rem, -0.02em.
  static TextStyle title(DuitfulColors c) => TextStyle(
    fontFamily: c.sans,
    fontSize: 18.4,
    fontWeight: FontWeight.w600,
    height: 1.3,
    letterSpacing: -0.37,
    color: c.text,
  );

  /// Row names and prose. Instrument Sans 400.
  static TextStyle body(DuitfulColors c, {double size = 16}) => TextStyle(
    fontFamily: c.sans,
    fontSize: size,
    fontWeight: FontWeight.w400,
    height: 1.5,
    letterSpacing: -0.1,
    color: c.text,
  );

  /// Every ringgit amount. Instrument Sans 500 with tabular digits; weight, not bold.
  static TextStyle figure(
    DuitfulColors c, {
    double size = 15.2,
    FontWeight weight = FontWeight.w500,
    Color? color,
  }) => TextStyle(
    fontFamily: c.sans,
    fontSize: size,
    fontWeight: weight,
    height: 1.4,
    letterSpacing: -0.02 * size,
    fontFeatures: kTabular,
    color: color ?? c.text,
  );

  /// Captions, hints, chips, tab labels. Instrument Sans 0.72 to 0.85rem.
  static TextStyle label(
    DuitfulColors c, {
    double size = 13.1,
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) => TextStyle(
    fontFamily: c.sans,
    fontSize: size,
    fontWeight: weight,
    height: 1.45,
    color: color ?? c.muted,
  );
}

/// [colors] picks a palette other than the default Kuih lapis.
ThemeData buildDuitfulTheme(Brightness brightness, {DuitfulColors? colors}) {
  final c =
      colors ??
      (brightness == Brightness.dark
          ? DuitfulColors.dark
          : DuitfulColors.light);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.primary,
    onPrimary: brightness == Brightness.dark ? c.bg : c.card,
    secondary: c.brand,
    onSecondary: c.card,
    error: c.danger,
    onError: c.card,
    surface: c.card,
    onSurface: c.text,
    onSurfaceVariant: c.ink2,
    outline: c.border,
    outlineVariant: c.line,
    inverseSurface: c.text,
    onInverseSurface: c.bg,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.bg,
    fontFamily: c.sans,
    dividerColor: c.line,
    // The web app gives feedback by scaling, not by ink ripples.
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    textTheme: TextTheme(
      displayLarge: DuitfulType.display(c),
      headlineSmall: DuitfulType.wordmark(c),
      titleMedium: DuitfulType.title(c),
      bodyLarge: DuitfulType.body(c),
      bodyMedium: DuitfulType.body(c, size: 15.2),
      labelMedium: DuitfulType.label(c),
    ),
    // Toast = snackbar: the inverse surface, r-md, floating (DESIGN.md).
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.text,
      contentTextStyle: DuitfulType.body(c, size: 15.2).copyWith(color: c.bg),
      shape: const RoundedRectangleBorder(borderRadius: DuitfulRadii.mdAll),
    ),
    // Soft themes: filled, rounded fields with no outline until focused.
    inputDecorationTheme: c.classic
        ? null
        : InputDecorationThemeData(
            filled: true,
            fillColor: c.bg,
            border: const OutlineInputBorder(
              borderRadius: DuitfulRadii.mdAll,
              borderSide: BorderSide.none,
            ),
            enabledBorder: const OutlineInputBorder(
              borderRadius: DuitfulRadii.mdAll,
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: DuitfulRadii.mdAll,
              borderSide: BorderSide(color: c.primary, width: 2),
            ),
          ),
    // Soft themes: round pills, no outline; the picked one takes the
    // green wash. Classic keeps Material's chips.
    chipTheme: c.classic
        ? null
        : ChipThemeData(
            shape: const StadiumBorder(),
            side: BorderSide.none,
            backgroundColor: c.bg,
            selectedColor: c.cardStrong,
            checkmarkColor: c.primary,
            labelStyle: DuitfulType.body(
              c,
              size: 14.5,
            ).copyWith(fontWeight: FontWeight.w600, color: c.ink2),
            secondaryLabelStyle: DuitfulType.body(
              c,
              size: 14.5,
            ).copyWith(fontWeight: FontWeight.w600, color: c.primary),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          ),
    extensions: [c],
  );
}
