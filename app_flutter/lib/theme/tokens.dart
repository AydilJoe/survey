import 'package:material_ui/material_ui.dart';

/// Colour tokens. Kuih lapis (light / dark), Ais kacang and Riso are the
/// 2.0 themes (`docs/flutter-uiux-2.0.md`); Classic is the original Duitful
/// look, copied from `app/styles.css`. DESIGN.md says what each colour is allowed to mean:
/// ink for text and actions, terracotta (`brand`) for identity and focus,
/// `gain` for money in, `danger` only for trouble.
/// How a theme draws its surfaces. [soft]: 2.0's rounded filled cards and
/// solid discs in Instrument Sans. [classic]: the original Duitful look:
/// bordered sheets, the glossy jelly bubble, Fraunces and Inter.
enum DuitfulLook { soft, classic }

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
    this.look = DuitfulLook.soft,
  });

  /// Surfaces and type: see [DuitfulLook].
  final DuitfulLook look;

  bool get classic => look == DuitfulLook.classic;

  /// Body, labels and figures.
  String get sans => classic ? 'Inter' : 'Instrument Sans';

  /// The balance and the wordmark (Fraunces only in Classic).
  String get serif => classic ? 'Fraunces' : sans;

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

  /// Kuih lapis (2.0 light): rose-milk page, pandan green for actions and
  /// the balance card, kaya yellow for highlights, red only for trouble.
  static const light = DuitfulColors(
    stage: Color(0xFFF6DDE3),
    bg: Color(0xFFFBEEF1),
    card: Color(0xFFFFFFFF),
    cardStrong: Color(0xFFDDF0E3),
    cardSoft: Color(0xFFFFF4D6),
    text: Color(0xFF2B1D24),
    ink2: Color(0xFF4F3A44),
    muted: Color(0xFF6E5560),
    primary: Color(0xFF1E6B4A),
    brand: Color(0xFFE0567A),
    brandInk: Color(0xFF1E6B4A),
    accent: Color(0xFF2F8A5F),
    accent3: Color(0xFFB07A0C),
    gain: Color(0xFF1E6B4A),
    danger: Color(0xFFC0304A),
    warn: Color(0xFF8F500C),
    line: Color(0x172B1D24), // ink 9%
    border: Color(0x242B1D24), // ink 14%
  );

  /// Kuih lapis at night (2.0 dark): plum-black page, a deep pandan
  /// balance card, pale pandan for actions.
  static const dark = DuitfulColors(
    stage: Color(0xFF110E13),
    bg: Color(0xFF17131A),
    card: Color(0xFF221C25),
    cardStrong: Color(0xFF1C3328),
    cardSoft: Color(0xFF2A2330),
    text: Color(0xFFF4EDF0),
    ink2: Color(0xFFD3C7CD),
    muted: Color(0xFFADA0A7),
    primary: Color(0xFF86D6AC),
    brand: Color(0xFFF08AA6),
    brandInk: Color(0xFF8FDDB5),
    accent: Color(0xFF86D6AC),
    accent3: Color(0xFFF2C65A),
    gain: Color(0xFF86D6AC),
    danger: Color(0xFFFF8A9A),
    warn: Color(0xFFF0B060),
    line: Color(0x14FFFFFF), // white 8%
    border: Color(0x24FFFFFF), // white 14%
  );

  /// Ais kacang (2.0 light): lilac page, grape ink, jelly red and mint.
  static const aisKacang = DuitfulColors(
    stage: Color(0xFFE4DEF7),
    bg: Color(0xFFF1EEFB),
    card: Color(0xFFFFFFFF),
    cardStrong: Color(0xFFE3DAFF),
    cardSoft: Color(0xFFDDF4EA),
    text: Color(0xFF221B3A),
    ink2: Color(0xFF443B63),
    muted: Color(0xFF5B5279),
    primary: Color(0xFF5B3FC4),
    brand: Color(0xFFE2475B),
    brandInk: Color(0xFF4A31A8),
    accent: Color(0xFF1E8A66),
    accent3: Color(0xFFB07A0C),
    gain: Color(0xFF16704F),
    danger: Color(0xFFB8283E),
    warn: Color(0xFF8A4B0A),
    line: Color(0x17221B3A), // ink 9%
    border: Color(0x24221B3A), // ink 14%
  );

  /// Riso (2.0 light): mint paper, two spot inks, fluorescent pink and
  /// deep teal, like a two-colour risograph print.
  static const riso = DuitfulColors(
    stage: Color(0xFFD9EFE5),
    bg: Color(0xFFE9F6F0),
    card: Color(0xFFFFFDFB),
    cardStrong: Color(0xFFFFD6E2),
    cardSoft: Color(0xFFD3EEEA),
    text: Color(0xFF13302E),
    ink2: Color(0xFF2F4E4B),
    muted: Color(0xFF445F5C),
    primary: Color(0xFF0F6466),
    brand: Color(0xFFE5457A),
    brandInk: Color(0xFF0F6466),
    accent: Color(0xFFE5457A),
    accent3: Color(0xFFB07A0C),
    gain: Color(0xFF0B5F46),
    danger: Color(0xFFAD1F46),
    warn: Color(0xFF7E4509),
    line: Color(0x1713302E), // ink 9%
    border: Color(0x2413302E), // ink 14%
  );

  /// Classic: the original Duitful colours, light (`:root` in
  /// app/styles.css), on 2.0's layout like every theme: colour only.
  static const classicLight = DuitfulColors(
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

  /// Classic dark (the dark blocks in app/styles.css), colour only.
  static const classicDark = DuitfulColors(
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
      look: look,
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
      look: t < 0.5 ? look : other.look,
    );
  }
}

/// 2.0 spacing scale (docs/flutter-uiux-2.0.md, "Spacing"): 4, 8, 12, 16,
/// 20, 24, 32, 40, 48. The web's rem gaps (9.6, 8.8, 7.2 …) round to the
/// nearest step; a gap inside a group stays smaller than between groups.
abstract final class DuitfulSpace {
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s32 = 32;
  static const double s40 = 40;
  static const double s48 = 48;

  static const all = [s4, s8, s12, s16, s20, s24, s32, s40, s48];
}

/// 2.0 motion (docs/flutter-uiux-2.0.md, "Motion"): one ease-out curve for
/// arrivals; 120–180 ms press and toggles, 160–220 ms menus, 300–420 ms
/// sheets. Under reduced motion a sheet shows its end state at once.
abstract final class DuitfulMotion {
  static const Curve arrive = Curves.easeOutCubic;
  static const Duration press = Duration(milliseconds: 150);
  static const Duration menu = Duration(milliseconds: 200);
  static const Duration sheetIn = Duration(milliseconds: 340);
  static const Duration sheetOut = Duration(milliseconds: 300);

  static AnimationStyle sheet(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          curve: arrive,
          duration: sheetIn,
          reverseDuration: sheetOut,
        );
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

  /// 2.0's soft cards and the balance card.
  static const double lg = 24;

  /// Pills: chips, badges, the active-tab highlight, progress bars.
  static const double pill = 999;

  static const all = [xs, sm, md, lg, pill];

  static const BorderRadius xsAll = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(pill));
}

/// Hairline width: 0.5px in CSS, one device pixel on most phones.
const double hairline = 0.5;
