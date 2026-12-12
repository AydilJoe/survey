import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/glyphs.dart';

enum AppTab {
  home('Home', Glyph.home),
  monthly('Monthly', Glyph.monthly),
  debts('Debts', Glyph.debts),
  savings('Savings', Glyph.savings);

  const AppTab(this.label, this.glyph);

  final String label;
  final Glyph glyph;
}

const double kBarHeight = 66;

/// 1.4rem: how far the bubble rises out of the bar.
const double kBubbleLift = 22.4;
const double kBubbleSize = 64;

/// Home · Monthly · bubble · Debts · Savings (2.0 nav on a tall phone).
/// Frosted stage colour (88%, 14px blur), icon over label; the active tab's
/// icon sits in a terracotta pill and its label turns full ink.
class DuitfulBottomBar extends StatelessWidget {
  const DuitfulBottomBar({
    super.key,
    required this.current,
    required this.onTab,
    required this.onBubble,
    this.bubbleKey,
    this.bubbleLabel = 'Add',
  });

  final AppTab current;
  final ValueChanged<AppTab> onTab;
  final VoidCallback onBubble;

  /// Finds the bubble on screen, so the radial comes out of it.
  final GlobalKey? bubbleKey;

  /// "Kira: add or ask" with Kira, "Add" on Free.
  final String bubbleLabel;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;

    Widget tab(AppTab t) => Expanded(
      child: _Tab(tab: t, selected: t == current, onTap: () => onTab(t)),
    );

    if (!c.classic) {
      // Soft: a floating rounded bar, inset from the edges, the bubble
      // sitting in its middle.
      return SizedBox(
        height: kBubbleLift + kBarHeight + bottom + 10,
        child: Stack(
          children: [
            Positioned(
              top: kBubbleLift,
              left: 12,
              right: 12,
              bottom: bottom + 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: const BorderRadius.all(Radius.circular(33)),
                  boxShadow: [
                    BoxShadow(
                      color: DuitfulColors.tint(c.text, 0.10),
                      offset: const Offset(0, 4),
                      blurRadius: 16,
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    tab(AppTab.home),
                    tab(AppTab.monthly),
                    const SizedBox(width: kBubbleSize + 8),
                    tab(AppTab.debts),
                    tab(AppTab.savings),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Center(
                child: JellyBubble(
                  key: bubbleKey,
                  onTap: onBubble,
                  label: bubbleLabel,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return SizedBox(
      height: kBubbleLift + kBarHeight + bottom,
      child: Stack(
        children: [
          Positioned(
            top: kBubbleLift,
            left: 0,
            right: 0,
            bottom: 0,
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: DuitfulColors.tint(c.stage, 0.88),
                    border: Border(
                      top: BorderSide(color: c.line, width: hairline),
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.only(bottom: bottom),
                    child: Row(
                      children: [
                        tab(AppTab.home),
                        tab(AppTab.monthly),
                        const SizedBox(width: kBubbleSize + 16),
                        tab(AppTab.debts),
                        tab(AppTab.savings),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Center(
              child: JellyBubble(
                key: bubbleKey,
                onTap: onBubble,
                label: bubbleLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.tab, required this.selected, required this.onTap});

  final AppTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        key: Key('tab-${tab.name}'),
        onTap: onTap,
        scale: 0.95,
        child: SizedBox(
          height: kBarHeight,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: selected
                      ? (c.classic
                            ? DuitfulColors.tint(c.brand, 0.2)
                            : c.cardStrong)
                      : null,
                  borderRadius: DuitfulRadii.pillAll,
                ),
                child: GlyphIcon(
                  tab.glyph,
                  size: 22,
                  stroke: c.classic ? 1.8 : 2.1,
                  color: selected
                      ? (c.classic ? c.brandInk : c.primary)
                      : c.muted,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                tab.label,
                maxLines: 1,
                style: DuitfulType.label(
                  c,
                  size: 12.5,
                  weight: FontWeight.w600,
                  color: selected ? c.text : c.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The middle Jelly Bubble, Free look: a crisp + in a dark glossy capsule,
/// cut from the bar by a 4px stage ring. The one way to add or ask.
class JellyBubble extends StatelessWidget {
  const JellyBubble({super.key, required this.onTap, this.label = 'Add'});

  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final glyph = Theme.of(context).colorScheme.onPrimary;

    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        key: const Key('kira-bubble'),
        onTap: onTap,
        scale: c.classic ? 0.94 : 0.97,
        child: Container(
          width: kBubbleSize + 8,
          height: kBubbleSize + 8,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: c.stage, shape: BoxShape.circle),
          child: c.classic
              ? _classicDisc(context, c, glyph)
              : _softDisc(c, glyph),
        ),
      ),
    );
  }

  /// 2.0: one solid disc, one hard offset shadow, no glow and no gloss.
  Widget _softDisc(DuitfulColors c, Color glyph) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: c.primary,
      boxShadow: [
        BoxShadow(
          color: DuitfulColors.tint(c.text, 0.18),
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: Center(
      child: GlyphIcon(Glyph.plus, size: 28, color: glyph, stroke: 2),
    ),
  );

  /// Classic: the glossy jelly capsule (--jelly-dark-a / -b).
  Widget _classicDisc(BuildContext context, DuitfulColors c, Color glyph) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? c.brand : c.primary;
    final a = DuitfulColors.mix(base, 0.86, const Color(0xFFFFFFFF));
    final b = DuitfulColors.mix(
      base,
      dark ? 0.83 : 0.94,
      const Color(0xFF000000),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 0.95,
          colors: [a, b],
        ),
        border: Border.all(color: DuitfulColors.tint(c.brand, 0.34), width: 1),
        boxShadow: [
          BoxShadow(
            color: DuitfulColors.tint(c.brand, 0.28),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 6,
            child: Container(
              width: 34,
              height: 14,
              decoration: BoxDecoration(
                borderRadius: DuitfulRadii.pillAll,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    const Color(0xFFFFFFFF).withValues(alpha: 0.45),
                    const Color(0xFFFFFFFF).withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          GlyphIcon(Glyph.plus, size: 30.4, color: glyph, stroke: 2.2),
        ],
      ),
    );
  }
}

/// Every tappable control scales in quickly and eases back (DESIGN.md,
/// "Pressed"). Nothing moves when the system asks for reduced motion.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    required this.onTap,
    this.scale = 0.98,
  });

  final Widget child;
  final VoidCallback onTap;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down && !still ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 60 : 220),
        curve: const Cubic(0.22, 1, 0.36, 1),
        child: widget.child,
      ),
    );
  }
}
