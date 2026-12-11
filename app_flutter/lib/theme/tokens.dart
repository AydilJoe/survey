import 'package:material_ui/material_ui.dart';

/// Colour tokens, copied from the `:root` block and the dark block at the top
/// of `app/styles.css`. DESIGN.md says what each colour is allowed to mean:
/// ink for text and actions, terracotta (`brand`) for identity and focus,
/// `gain` for money in, `danger` only for trouble.
@immutable
class DuitfulColors extends ThemeExtension<DuitfulColors> {
  const DuitfulColors({
    required this.stage,
    required this.bg,
    required this.card,
    required this.cardStrong,
    required this.cardSoft,
    required this.text,
    required this.ink2,
    required this.muted,
    required this.primary,
    required this.brand,
    required this.brandInk,
    required this.accent,
    required this.accent3,
    required this.gain,
    required this.danger,
    required this.warn,
    required this.line,
    required this.border,
  });

  /// Behind the page (bottom bar, bubble ring).
  final Color stage;

  /// The page.
  final Color bg;

  /// A sheet laid on the page.
  final Color card;

  /// The balance card (`--glass-bg-strong`).
  final Color cardStrong;

  /// Inputs, inner tiles, progress tracks.
  final Color cardSoft;

  /// Ledger ink: body text and the primary action.
  final Color text;

  /// Second ink: secondary text.
  final Color ink2;

  /// Captions and hints.
  final Color muted;

  /// Ink navy (light) / warm sand (dark): the interactive tint.
  final Color primary;

  /// Terracotta: identity, where you are, focus.
  final Color brand;

  /// Terracotta dark enough to pass contrast as a line or glyph.
  final Color brandInk;

  /// Sage.
  final Color accent;

  /// Tan.
  final Color accent3;

  /// Money in, a positive balance.
  final Color gain;

  /// Trouble: overspent, overdue, negative (`--loss` / `--danger`).
  final Color danger;

  /// Attention without alarm.
  final Color warn;

  /// Row dividers (transparent ink).
  final Color line;

  /// Card and control outlines (transparent ink).
  final Color border;

  static const light = DuitfulColors(
    stage: Color(0xFFE9E1D3),
    bg: Color(0xFFEFE9DD),
    card: Color(0xFFF9F5ED),
    cardStrong: Color(0xFFFBF8F2),
    cardSoft: Color(0xFFF2ECE0),
    text: Color(0xFF241F1A),
    ink2: Color(0xFF574E45),
    muted: Color(0xFF6E6458),
    primary: Color(0xFF1C2B38),
    brand: Color(0xFFC8704B),
    brandInk: Color(0xFFA65533),
    accent: Color(0xFF6F9457),
    accent3: Color(0xFFC99A68),
    gain: Color(0xFF3D6F45),
    danger: Color(0xFFBD3A42),
    warn: Color(0xFFA8631A),
    line: Color(0x17241F1A), // rgba(36, 31, 26, 0.09)
    border: Color(0x26241F1A), // rgba(36, 31, 26, 0.15)
  );

  static const dark = DuitfulColors(
    stage: Color(0xFF131110),
    bg: Color(0xFF191614),
    card: Color(0xFF221E1A),
    cardStrong: Color(0xFF282320),
    cardSoft: Color(0xFF2B2622),
    text: Color(0xFFF3EDE1),
    ink2: Color(0xFFC4BDB0),
    muted: Color(0xFFA8A097),
    primary: Color(0xFFE8D5B9),
    brand: Color(0xFFDD8A63),
    brandInk: Color(0xFFDD8A63),
    accent: Color(0xFF8FB277),
    accent3: Color(0xFFE4C089),
    gain: Color(0xFF7EAA7E),
    danger: Color(0xFFE07277),
    warn: Color(0xFFE0A44F),
    line: Color(0x14FFFFFF), // rgba(255, 255, 255, 0.08)
    border: Color(0x24FFFFFF), // rgba(255, 255, 255, 0.14)
  );

  /// Pastel (`html[data-theme="pastel"]`): peach sheets, cocoa ink, deep
  /// coral. Nunito and the puffy cards come later.
  static const pastel = DuitfulColors(
    stage: Color(0xFFF8E3CF),
    bg: Color(0xFFFCECDC),
    card: Color(0xFFFDE3D1),
    cardStrong: Color(0xFFFCD7BF),
    cardSoft: Color(0xFFFFF2E7),
    text: Color(0xFF3D2B1F),
    ink2: Color(0xFF5E4535),
    muted: Color(0xFF77553F),
    primary: Color(0xFF9C4325),
    brand: Color(0xFFEC8A5E),
    brandInk: Color(0xFFA3461F),
    accent: Color(0xFF7C9F6D),
    accent3: Color(0xFFE2A77A),
    gain: Color(0xFF2C6A3C),
    danger: Color(0xFFB02E3A),
    warn: Color(0xFF8F500C),
    line: Color(0x173D2B1F), // text 9%
    border: Color(0x243D2B1F), // text 14%
  );

  /// Ocean (`html[data-theme="ocean"]`, 1.105.0): soft blues and sea
  /// greens, the palette only.
  static const ocean = DuitfulColors(
    stage: Color(0xFFDCE8F1),
    bg: Color(0xFFEAF2F8),
    card: Color(0xFFFBFDFF),
    cardStrong: Color(0xFFE8F2FA),
    cardSoft: Color(0xFFF0F6FB),
    text: Color(0xFF12263A),
    ink2: Color(0xFF34495E),
    muted: Color(0xFF4F6780),
    primary: Color(0xFF1F5F8B),
    brand: Color(0xFFC8704B),
    brandInk: Color(0xFFA1502F),
    accent: Color(0xFF3F8F84),
    accent3: Color(0xFFD2A76C),
    gain: Color(0xFF226B45),
    danger: Color(0xFFB42F3D),
    warn: Color(0xFF93560F),
    line: Color(0x1712263A), // text 9%
    border: Color(0x2412263A), // text 14%
  );

  static DuitfulColors of(BuildContext context) =>
      Theme.of(context).extension<DuitfulColors>()!;

  /// `color-mix(in srgb, <token> pct%, transparent)`: the Token Tint Rule.
  /// Tints are always made from a token, so they follow the theme.
  static Color tint(Color token, double pct) =>
      token.withValues(alpha: token.a * pct);

  /// `color-mix(in srgb, a pct%, b)`.
  static Color mix(Color a, double pct, Color b) => Color.lerp(b, a, pct)!;

  @override
  DuitfulColors copyWith({
    Color? stage,
    Color? bg,
    Color? card,
    Color? cardStrong,
    Color? cardSoft,
    Color? text,
    Color? ink2,
    Color? muted,
    Color? primary,
    Color? brand,
    Color? brandInk,
    Color? accent,
    Color? accent3,
    Color? gain,
    Color? danger,
    Color? warn,
    Color? line,
    Color? border,
  }) {
    return DuitfulColors(
      stage: stage ?? this.stage,
      bg: bg ?? this.bg,
      card: card ?? this.card,
      cardStrong: cardStrong ?? this.cardStrong,
      cardSoft: cardSoft ?? this.cardSoft,
      text: text ?? this.text,
      ink2: ink2 ?? this.ink2,
      muted: muted ?? this.muted,
      primary: primary ?? this.primary,
      brand: brand ?? this.brand,
      brandInk: brandInk ?? this.brandInk,
      accent: accent ?? this.accent,
      accent3: accent3 ?? this.accent3,
      gain: gain ?? this.gain,
      danger: danger ?? this.danger,
      warn: warn ?? this.warn,
      line: line ?? this.line,
      border: border ?? this.border,
    );
  }

  @override
  DuitfulColors lerp(ThemeExtension<DuitfulColors>? other, double t) {
    if (other is! DuitfulColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return DuitfulColors(
      stage: l(stage, other.stage),
      bg: l(bg, other.bg),
      card: l(card, other.card),
      cardStrong: l(cardStrong, other.cardStrong),
      cardSoft: l(cardSoft, other.cardSoft),
      text: l(text, other.text),
      ink2: l(ink2, other.ink2),
      muted: l(muted, other.muted),
      primary: l(primary, other.primary),
      brand: l(brand, other.brand),
      brandInk: l(brandInk, other.brandInk),
      accent: l(accent, other.accent),
      accent3: l(accent3, other.accent3),
      gain: l(gain, other.gain),
      danger: l(danger, other.danger),
      warn: l(warn, other.warn),
      line: l(line, other.line),
      border: l(border, other.border),
    );
  }
}

/// The four radii (DESIGN.md, "The Four Radii Rule"). A literal radius
/// anywhere else is a bug.
abstract final class DuitfulRadii {
  /// Hairline marks and bars.
  static const double xs = 3;

  /// Things you tap: buttons, tabs, day chips, tiles.
  static const double sm = 8;

  /// Containers: cards, sheets, inputs, list tiles, toasts.
  static const double md = 14;

  /// Pills: chips, badges, the active-tab highlight, progress bars.
  static const double pill = 999;

  static const all = [xs, sm, md, pill];

  static const BorderRadius xsAll = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(pill));
}

/// Hairline width: 0.5px in CSS, one device pixel on most phones.
const double hairline = 0.5;
