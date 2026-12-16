import 'package:material_ui/material_ui.dart';

import 'package:duitful/i18n.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import 'glyphs.dart';

/// A tab's title. Soft themes: big and friendly with a short line under
/// it. Classic: the original plain title.
class TabTitle extends StatelessWidget {
  const TabTitle({super.key, required this.title, this.subtitle = ''});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    if (c.classic) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(2, 12, 2, 12),
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: DuitfulType.title(c).copyWith(fontSize: 22),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: DuitfulType.title(c)
                  .copyWith(fontSize: 28, height: 1.15, letterSpacing: -0.6),
            ),
          ),
          if (subtitle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(subtitle, style: DuitfulType.label(c, size: 14)),
            ),
        ],
      ),
    );
  }
}

/// The "Add" button on a card's head. Soft themes: a filled pill with the
/// plus glyph. Classic: the original text button.
class AddButton extends StatelessWidget {
  const AddButton({super.key, required this.onPressed, this.label = 'Add'});

  final VoidCallback? onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    if (c.classic) {
      return TextButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.add, size: 18),
        label: Text(tr(label)),
      );
    }
    return TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: c.cardStrong,
        foregroundColor: c.primary,
        shape: const StadiumBorder(),
        minimumSize: const Size(44, 36),
        padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
        textStyle: DuitfulType.label(c, size: 14, weight: FontWeight.w600),
      ),
      icon: GlyphIcon(Glyph.plus, size: 16, color: c.primary, stroke: 2.4),
      label: Text(tr(label)),
    );
  }
}

/// The "more" (⋯) icon for a row's menu: the glyph in soft themes.
Widget moreIcon(DuitfulColors c) => c.classic
    ? Icon(Icons.more_horiz, color: c.muted)
    : GlyphIcon(Glyph.more, size: 22, color: c.muted);

/// One icon in either look: the hand-drawn glyph in soft themes, the
/// Material icon in Classic.
Widget uiIcon(
  DuitfulColors c,
  Glyph glyph,
  IconData classic, {
  double size = 24,
  Color? color,
}) => c.classic
    ? Icon(classic, size: size, color: color)
    : GlyphIcon(glyph, size: size, color: color, stroke: 2);
