import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import 'glyphs.dart';

/// The pastel fills a soft theme hands out to category bubbles, from its
/// own tokens so every theme keeps its colours.
List<Color> bubbleFills(DuitfulColors c) => [
  c.cardStrong,
  c.cardSoft,
  DuitfulColors.tint(c.brand, 0.22),
  DuitfulColors.tint(c.primary, 0.16),
  DuitfulColors.tint(c.accent3, 0.28),
  DuitfulColors.tint(c.accent, 0.2),
];

/// The same name always gets the same fill.
Color bubbleFillFor(DuitfulColors c, String name) {
  final fills = bubbleFills(c);
  // FNV-1a: spreads short names (Food, Transport) across the fills.
  var h = 0x811c9dc5;
  for (final u in name.toLowerCase().codeUnits) {
    h = ((h ^ u) * 0x01000193) & 0xffffffff;
  }
  return fills[h % fills.length];
}

/// A round, tinted bubble with a category's first letter: the friendly
/// marker beside a row in the soft themes.
class LetterBubble extends StatelessWidget {
  const LetterBubble({super.key, required this.name, this.size = 38});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final t = name.trim();
    final letter = t.isEmpty ? '•' : t.characters.first.toUpperCase();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bubbleFillFor(c, t),
          shape: BoxShape.circle,
        ),
        child: Text(
          letter,
          style: DuitfulType.label(
            c,
            size: size * 0.42,
            weight: FontWeight.w600,
            color: c.text,
          ).copyWith(height: 1),
        ),
      ),
    );
  }
}

/// A glyph in a round, tinted bubble.
class GlyphBubble extends StatelessWidget {
  const GlyphBubble({
    super.key,
    required this.glyph,
    required this.fill,
    required this.ink,
    this.size = 38,
  });

  final Glyph glyph;
  final Color fill;
  final Color ink;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
      child: GlyphIcon(glyph, size: size * 0.52, color: ink, stroke: 2),
    ),
  );
}

/// A row on a card. Soft themes: a filled pebble with rounded corners.
/// Classic: plain padding, as before.
class Pebble extends StatelessWidget {
  const Pebble({super.key, required this.classicPadding, required this.child});

  final EdgeInsetsGeometry classicPadding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    if (c.classic) return Padding(padding: classicPadding, child: child);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(color: c.bg, borderRadius: DuitfulRadii.mdAll),
      child: child,
    );
  }
}

/// The letter bubble that leads a row in the soft themes; nothing in
/// Classic.
class RowBubble extends StatelessWidget {
  const RowBubble({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    if (c.classic) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: LetterBubble(name: name, size: 34),
    );
  }
}
