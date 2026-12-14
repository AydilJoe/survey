import 'dart:math' as math;

import '../kira/kira.dart' show Kira;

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

/// Where the bubble's centre sits, from the top of the bar's box.
const double kBubbleCentreY = (kBubbleSize + 8) / 2;

/// Soft themes: the space between the bubble and the bar's notch.
const double kNotchGap = 7;

/// Soft themes: the bar starts this far down, so the bubble's centre sits
/// a little above the bar's top edge, floating in the notch.
const double kSoftLift = kBubbleCentreY + 6;

/// Home · Monthly · bubble · Debts · Savings (2.0 nav on a tall phone).
/// Frosted stage colour (88%, 14px blur), icon over label; the active tab's
/// icon sits in a terracotta pill and its label turns full ink.
class DuitfulBottomBar extends StatelessWidget {
  const DuitfulBottomBar({
    super.key,
    required this.current,
    required this.onTab,
    required this.onBubble,
    this.onBubbleHold,
    this.bubbleKey,
    this.bubbleLabel = 'Add',
    this.bubbleKira = false,
  });

  final AppTab current;
  final ValueChanged<AppTab> onTab;
  final VoidCallback onBubble;

  /// Hold to talk (BUBBLE_HOLD_MS in app/kira-bubble.js).
  final VoidCallback? onBubbleHold;

  /// Finds the bubble on screen, so the radial comes out of it.
  final GlobalKey? bubbleKey;

  /// "Kira: add or ask" with Kira, "Add" on Free.
  final String bubbleLabel;

  /// Kira's face on the bubble (any Kira tier); a + on Free.
  final bool bubbleKira;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;

    Widget tab(AppTab t) => Expanded(
      child: _Tab(tab: t, selected: t == current, onTap: () => onTab(t)),
    );

    if (!c.classic) {
      // Soft: a full-width bar with a round notch in the middle; the
      // bubble floats in the notch with a gap all round, never touching.
      return SizedBox(
        height: kSoftLift + kBarHeight + bottom,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              top: kSoftLift,
              left: 0,
              right: 0,
              bottom: 0,
              child: CustomPaint(
                painter: _NotchedBarPainter(
                  fill: c.card,
                  shadow: DuitfulColors.tint(c.text, 0.35),
                  notchCentreY: kBubbleCentreY - kSoftLift,
                  notchRadius: kBubbleSize / 2 + kNotchGap,
                ),
                child: Padding(
                  padding: EdgeInsets.only(bottom: bottom),
                  child: Row(
                    children: [
                      tab(AppTab.home),
                      tab(AppTab.monthly),
                      const SizedBox(width: kBubbleSize + 2 * kNotchGap + 16),
                      tab(AppTab.debts),
                      tab(AppTab.savings),
                    ],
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
                  onHold: onBubbleHold,
                  label: bubbleLabel,
                  kira: bubbleKira,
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
                onHold: onBubbleHold,
                label: bubbleLabel,
                kira: bubbleKira,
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
    final tabWidget = Semantics(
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
                height: c.classic ? 28 : 40,
                padding: EdgeInsets.symmetric(horizontal: c.classic ? 14 : 18),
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
                  size: c.classic ? 22 : 25,
                  stroke: c.classic ? 1.8 : 2.1,
                  color: selected
                      ? (c.classic ? c.brandInk : c.primary)
                      : c.muted,
                ),
              ),
              // Soft themes: icons only, like the reference; the name is
              // still read out (Semantics label) and shown on long press.
              if (c.classic) ...[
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
            ],
          ),
        ),
      ),
    );
    return c.classic
        ? tabWidget
        : Tooltip(
            message: tab.label,
            excludeFromSemantics: true,
            child: tabWidget,
          );
  }
}

/// The middle Jelly Bubble, Free look: a crisp + in a dark glossy capsule,
/// cut from the bar by a 4px stage ring. The one way to add or ask.
class JellyBubble extends StatelessWidget {
  const JellyBubble({
    super.key,
    required this.onTap,
    this.onHold,
    this.label = 'Add',
    this.kira = false,
  });

  /// Proud Kira (festive outfit included) instead of the +.
  final bool kira;

  final VoidCallback onTap;
  final VoidCallback? onHold;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final glyph = Theme.of(context).colorScheme.onPrimary;

    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      onLongPress: onHold,
      excludeSemantics: true,
      child: Pressable(
        key: const Key('kira-bubble'),
        onTap: onTap,
        onLongPress: onHold,
        scale: c.classic ? 0.94 : 0.97,
        child: Container(
          width: kBubbleSize + 8,
          height: kBubbleSize + 8,
          padding: const EdgeInsets.all(4),
          decoration: c.classic
              ? BoxDecoration(color: c.stage, shape: BoxShape.circle)
              : null,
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
      child: kira
          ? const Kira(
              key: Key('bubble-kira'),
              mood: 'proud',
              width: 30,
              moment: true,
            )
          : GlyphIcon(Glyph.plus, size: 28, color: glyph, stroke: 2),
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
          if (kira)
            const Kira(
              key: Key('bubble-kira'),
              mood: 'proud',
              width: 31,
              moment: true,
            )
          else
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
    this.onLongPress,
    this.scale = 0.98,
  });

  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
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
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _set(false);
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _down && !still ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 60 : 220),
        curve: const Cubic(0.22, 1, 0.36, 1),
        child: widget.child,
      ),
    );
  }
}

/// The soft bar: rounded top corners and a round notch with smooth
/// shoulders around the bubble.
class _NotchedBarPainter extends CustomPainter {
  _NotchedBarPainter({
    required this.fill,
    required this.shadow,
    required this.notchCentreY,
    required this.notchRadius,
  });

  final Color fill;
  final Color shadow;
  final double notchCentreY;
  final double notchRadius;

  Path _path(Size size) {
    const corner = 24.0;
    const shoulder = 10.0;
    final cx = size.width / 2;
    final r = notchRadius;
    // Where the notch's circle crosses the bar's top edge.
    final dy = notchCentreY.clamp(-r + 1, r - 1);
    final half = math.sqrt(r * r - dy * dy);
    final p = Path()..moveTo(0, corner);
    p.quadraticBezierTo(0, 0, corner, 0);
    p.lineTo(cx - half - shoulder, 0);
    // Smooth shoulder into the notch.
    p.quadraticBezierTo(cx - half, 0, cx - half + 1.5, 4);
    p.arcToPoint(
      Offset(cx + half - 1.5, 4),
      radius: Radius.circular(r),
      clockwise: false,
      largeArc: dy > 0,
    );
    p.quadraticBezierTo(cx + half, 0, cx + half + shoulder, 0);
    p.lineTo(size.width - corner, 0);
    p.quadraticBezierTo(size.width, 0, size.width, corner);
    p.lineTo(size.width, size.height);
    p.lineTo(0, size.height);
    p.close();
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _path(size);
    canvas.drawShadow(path, shadow, 10, false);
    canvas.drawPath(path, Paint()..color = fill);
  }

  @override
  bool shouldRepaint(_NotchedBarPainter old) =>
      old.fill != fill ||
      old.shadow != shadow ||
      old.notchCentreY != notchCentreY ||
      old.notchRadius != notchRadius;
}
