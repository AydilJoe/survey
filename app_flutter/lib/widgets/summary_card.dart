import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import 'bubbles.dart';
import 'glyphs.dart';
import 'motion.dart';

/// The coloured card that opens a tab in the soft themes: one big figure
/// and a line under it. Nothing in Classic, which never had one.
class SummaryCard extends StatelessWidget {
  const SummaryCard({
    super.key,
    required this.glyph,
    required this.label,
    required this.sen,
    this.sub = '',
  });

  final Glyph glyph;
  final String label;

  /// The figure, in sen; it rolls when it changes.
  final int sen;
  final String sub;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    if (c.classic) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: c.cardStrong,
        borderRadius: DuitfulRadii.lgAll,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GlyphBubble(
            glyph: glyph,
            fill: DuitfulColors.tint(c.card, 0.75),
            ink: c.primary,
            size: 44,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: DuitfulType.label(
                    c,
                    size: 13,
                    weight: FontWeight.w500,
                    color: c.ink2,
                  ),
                ),
                const SizedBox(height: 2),
                RollingMoney(
                  sen: sen,
                  wait: true,
                  style: DuitfulType.figure(
                    c,
                    size: 28,
                    weight: FontWeight.w600,
                  ),
                ),
                if (sub.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(sub, style: DuitfulType.label(c, size: 12.5)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
