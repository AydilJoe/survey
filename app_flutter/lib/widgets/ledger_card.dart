import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import 'bubbles.dart';
import 'glyphs.dart';

/// A card on the page. Soft (2.0): a rounded, filled card with no border
/// or shadow. Classic: the original sheet: `card` fill, hairline border,
/// r-md and only the Contact shadow (DESIGN.md, "The Flat Sheet Rule").
/// [color] fills it with a tint instead (a note that must stand apart).
class LedgerCard extends StatelessWidget {
  const LedgerCard({
    super.key,
    required this.child,
    this.color,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    if (!c.classic) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: padding,
        decoration: BoxDecoration(
          color: color ?? c.card,
          borderRadius: DuitfulRadii.lgAll,
        ),
        child: child,
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: DuitfulSpace.s12),
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? c.card,
        borderRadius: DuitfulRadii.mdAll,
        border: Border.all(color: c.border, width: hairline),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D000000),
            offset: Offset(0, 1),
            blurRadius: 2,
          ),
        ],
      ),
      child: child,
    );
  }
}

/// A card's heading row: title on the left, an optional quiet figure
/// on the right (`.card-head`).
class CardHead extends StatelessWidget {
  const CardHead({
    super.key,
    required this.title,
    this.trailing,
    this.glyph,
    this.after,
  });

  final String title;
  final Widget? trailing;

  /// Sits right after the title (Today's streak chip).
  final Widget? after;

  /// Soft themes put this glyph in a round badge before the title.
  final Glyph? glyph;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: (glyph != null && !c.classic) || after != null
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          if (glyph != null && !c.classic) ...[
            GlyphBubble(
              glyph: glyph!,
              fill: bubbleFillFor(c, title),
              ink: c.text,
              size: 34,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: after == null
                ? Semantics(
                    header: true,
                    child: Text(title, style: DuitfulType.title(c)),
                  )
                : Row(
                    children: [
                      Flexible(
                        child: Semantics(
                          header: true,
                          child: Text(title, style: DuitfulType.title(c)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      after!,
                    ],
                  ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
