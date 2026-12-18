// The four-bubble radial (2.0, #radial-dialog in app/index.html): what the
// middle bubble opens. Left to right: Scan, Money out, Income, and Kira
// (paid) or Docs (Free). Laid out by radialArc exactly as the web app does,
// over a see-through blurred scrim; the items bud out of the bubble and a
// backdrop / X / Escape / Back flows them back in.
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../haptics.dart';

import 'package:flutter/services.dart';

import '../data/tier.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/glyphs.dart';
import 'bottom_bar.dart';
import 'side_nav.dart';
import '../i18n.dart';

enum RadialAction { scan, outflow, income, kira }

/// radialArc in app/kira-bubble.js: n points spread evenly by length along
/// the upper half of an ellipse, from 166° round to 14°. x to the right of
/// the bubble, y up from it.
List<Offset> radialArc(int n, double rx, double ry) {
  const a0 = 166 * math.pi / 180;
  const a1 = 14 * math.pi / 180;
  const steps = 280;
  final pts = <({double x, double y, double at})>[];
  var len = 0.0;
  ({double x, double y})? prev;
  for (var k = 0; k <= steps; k++) {
    final a = a0 + (a1 - a0) * (k / steps);
    final p = (x: rx * math.cos(a), y: ry * math.sin(a));
    if (prev != null) {
      final dx = p.x - prev.x, dy = p.y - prev.y;
      len += math.sqrt(dx * dx + dy * dy);
    }
    pts.add((x: p.x, y: p.y, at: len));
    prev = p;
  }
  final out = <Offset>[];
  for (var i = 0; i < n; i++) {
    final want = n > 1 ? (len * i) / (n - 1) : len / 2;
    final hit = pts.firstWhere(
      (p) => p.at >= want - 0.01,
      orElse: () => pts.last,
    );
    out.add(Offset(hit.x, hit.y));
  }
  return out;
}

/// The phone layout of radialLayout: where each item's dot centre sits,
/// for a bubble centred at [bubble] on a [screen]-sized view.
List<Offset> radialPositions(int n, Offset bubble, Size screen) {
  final cx = bubble.dx, cy = bubble.dy;
  final rx = math.max(
    114.0,
    math.min(138.0, math.min(cx - 42, screen.width - cx - 42)),
  );
  final ry = math.max(126.0, math.min(156.0, cy - 84));
  return [for (final p in radialArc(n, rx, ry)) Offset(cx + p.dx, cy - p.dy)];
}

/// The side layout of radialLayout (rail and sidebar): the items run down
/// a column under the bubble, bulging out a little in the middle, a second
/// column when the screen is too short. Dot centres.
List<Offset> radialSidePositions(int n, Rect bubble, Size screen) {
  const step = 64.0;
  final cx = bubble.center.dx;
  final top = bubble.center.dy + bubble.height / 2 + 44;
  final perCol = math.max(
    3,
    math.min(n, ((screen.height - top - 24) / step).floor() + 1),
  );
  return [
    for (var i = 0; i < n; i++)
      () {
        final col = i ~/ perCol;
        final row = i % perCol;
        final inCol = math.min(perCol, n - col * perCol);
        final bulge = inCol > 1
            ? math.sin(math.pi * row / (inCol - 1)) * 26
            : 0.0;
        return Offset(cx + 34 + col * 200 + bulge, top + row * step);
      }(),
  ];
}

/// Opens the radial over everything. Resolves with the item chosen, or
/// null when it was put away.
Future<RadialAction?> showRadialMenu(
  BuildContext context, {
  required Rect bubble,
  required KiraTier tier,
  KiraQuota? quota,
}) {
  return Navigator.of(context).push<RadialAction>(
    PageRouteBuilder<RadialAction>(
      opaque: false,
      barrierDismissible: false,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      // Material gives the labels a text style: without it Flutter draws
      // its yellow double underline under every Text in the overlay.
      pageBuilder: (_, _, _) => Material(
        type: MaterialType.transparency,
        child: RadialMenu(bubble: bubble, tier: tier, quota: quota),
      ),
    ),
  );
}

class _Item {
  const _Item(this.action, this.label, this.glyph, {this.stroke = 1.9});
  final RadialAction action;
  final String label;
  final Glyph glyph;
  final double stroke;
}

class RadialMenu extends StatefulWidget {
  const RadialMenu({
    super.key,
    required this.bubble,
    required this.tier,
    this.quota,
  });

  /// The bubble's rect on screen, so the items come out of it.
  final Rect bubble;
  final KiraTier tier;
  final KiraQuota? quota;

  @override
  State<RadialMenu> createState() => _RadialMenuState();
}

/// 0.6s bud + the widest stagger (1.5 × 45 ms) + the label's fade.
const _inMs = 760;

/// radialCloseBack: 260 ms.
const _outMs = 260;

class _RadialMenuState extends State<RadialMenu>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _inMs),
    reverseDuration: const Duration(milliseconds: _outMs),
  );
  late final List<_Item> _items = [
    _Item(RadialAction.scan, tr('Scan'), Glyph.scan),
    _Item(RadialAction.outflow, tr('Money out'), Glyph.moneyOut, stroke: 2),
    _Item(RadialAction.income, tr('Income'), Glyph.moneyIn, stroke: 2),
    widget.tier.paid
        ? const _Item(RadialAction.kira, 'Kira', Glyph.sparkle)
        : _Item(RadialAction.kira, tr('Docs'), Glyph.docs),
  ];
  late final List<FocusNode> _focus = [
    for (final it in _items) FocusNode(debugLabel: 'radial-${it.action.name}'),
  ];
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _anim.forward();
    // Money out is focused first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus[1].requestFocus();
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    for (final f in _focus) {
      f.dispose();
    }
    super.dispose();
  }

  /// A chosen item closes at once (its sheet takes over).
  void _pick(RadialAction a) {
    if (_closing) return;
    _closing = true;
    Haptics.selection();
    Navigator.of(context).pop(a);
  }

  /// Backdrop, X, Escape, Back: the items flow back into the bubble.
  Future<void> _closeBack() async {
    if (_closing) return;
    setState(() => _closing = true);
    await _anim.reverse();
    if (mounted) Navigator.of(context).pop();
  }

  void _move(int by, {int? to}) {
    final at = _focus.indexWhere((f) => f.hasFocus);
    final n = _focus.length;
    final k = to ?? (((at < 0 ? 1 : at) + by) % n + n) % n;
    _focus[k].requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final still = MediaQuery.disableAnimationsOf(context);
    final screen = MediaQuery.sizeOf(context);
    final center = widget.bubble.center;
    // Beside a rail or sidebar the items run down from the bubble.
    final side = navModeOf(context) != NavMode.bottom;
    final spots = side
        ? radialSidePositions(_items.length, widget.bubble, screen)
        : radialPositions(_items.length, center, screen);
    final n = _items.length;
    final scrim = dark
        ? const Color(0xA8060504) // rgba(6, 5, 4, 0.66)
        : DuitfulColors.tint(c.text, 0.44);

    final labelStyle = DuitfulType.label(
      c,
      size: 11.52,
      weight: FontWeight.w600,
      color: c.text,
    ).copyWith(height: 1.25);

    double itemWidth(String label) {
      final tp = TextPainter(
        text: TextSpan(text: label, style: labelStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      return math.max(56, math.min(104, tp.width + 17.6));
    }

    final children = <Widget>[
      // The see-through scrim: a tap anywhere outside an item puts it away.
      Positioned.fill(
        child: GestureDetector(
          key: const Key('radial-backdrop'),
          behavior: HitTestBehavior.opaque,
          onTap: _closeBack,
          child: AnimatedBuilder(
            animation: _anim,
            builder: (_, child) =>
                Opacity(opacity: _closing ? _anim.value : 1, child: child),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
              child: ColoredBox(color: scrim),
            ),
          ),
        ),
      ),
    ];

    // The meter sits above the arc while there is a real figure.
    final q = widget.quota;
    if (q != null) {
      final topY = spots.map((p) => p.dy).reduce(math.min);
      final meter = Container(
        key: const Key('radial-meter'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4.8),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: DuitfulRadii.pillAll,
        ),
        child: Text(
          q.meterText,
          style: DuitfulType.label(c, size: 12.48, color: c.muted),
        ),
      );
      children.add(
        side
            ? Positioned(
                top: math.max(12, widget.bubble.top),
                left: center.dx + 44,
                child: meter,
              )
            : Positioned(
                top: math.max(12, topY - 80),
                left: 0,
                right: 0,
                child: Center(child: meter),
              ),
      );
    }

    for (var i = 0; i < n; i++) {
      final it = _items[i];
      final w = itemWidth(it.label);
      final spot = spots[i];
      // Keep the whole item (dot and label) on screen.
      final x = side
          ? spot.dx
          : math.min(screen.width - w / 2 - 6, math.max(w / 2 + 6, spot.dx));
      final y = spot.dy;
      final stagger = side ? i.toDouble() : (i - (n - 1) / 2).abs();
      children.add(
        Positioned(
          left: side ? x - 28 : x - w / 2,
          top: y - 28,
          width: side ? null : w,
          child: _RadialItem(
            side: side,
            anim: _anim,
            item: it,
            from: Offset(center.dx - x, center.dy - y),
            stagger: stagger,
            still: still,
            closing: _closing,
            dot: _dotDecoration(c, dark, it.action),
            ink: _ink(c, dark, it.action),
            labelStyle: labelStyle,
            focusNode: _focus[i],
            onTap: () => _pick(it.action),
          ),
        ),
      );
    }

    // The X sits where the bubble is, the size of its disc.
    final disc = math.min(kBubbleSize, widget.bubble.shortestSide - 8);
    children.add(
      Positioned(
        left: center.dx - disc / 2,
        top: center.dy - disc / 2,
        width: disc,
        height: disc,
        child: Semantics(
          button: true,
          label: tr('Close'),
          onTap: _closeBack,
          excludeSemantics: true,
          child: Pressable(
            key: const Key('radial-close'),
            onTap: _closeBack,
            scale: 0.94,
            child: DecoratedBox(
              decoration: _dotDecoration(c, dark, null),
              child: Center(
                child: AnimatedBuilder(
                  animation: _anim,
                  builder: (_, child) => Transform.rotate(
                    angle: still
                        ? 0
                        : -math.pi /
                              4 *
                              (1 -
                                  Curves.easeOut.transform(
                                    math.min(1, _anim.value * _inMs / 300),
                                  )),
                    child: child,
                  ),
                  child: GlyphIcon(
                    Glyph.close,
                    size: 24,
                    color: c.text,
                    stroke: 2.2,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeBack();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _closeBack,
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _move(1),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _move(-1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
          const SingleActivator(LogicalKeyboardKey.home): () => _move(0, to: 0),
          const SingleActivator(LogicalKeyboardKey.end): () =>
              _move(0, to: n - 1),
        },
        child: FocusScope(
          autofocus: true,
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: tr('Add or ask'),
            child: Stack(children: children),
          ),
        ),
      ),
    );
  }
}

/// 2.0: solid discs. Money out is the ink disc, Income a soft green
/// paper, the rest plain card. One hard offset shadow; no glow, no gloss.
BoxDecoration _dotDecoration(DuitfulColors c, bool dark, RadialAction? a) {
  if (c.classic) return _classicDot(c, dark, a);
  final fill = switch (a) {
    RadialAction.outflow => c.primary,
    RadialAction.income => DuitfulColors.mix(c.gain, 0.14, c.card),
    _ => c.card,
  };
  return BoxDecoration(
    shape: BoxShape.circle,
    color: fill,
    border: a == RadialAction.outflow
        ? null
        : Border.all(color: c.border, width: 1),
    boxShadow: [
      BoxShadow(
        color: DuitfulColors.tint(
          dark ? const Color(0xFF000000) : c.text,
          0.18,
        ),
        offset: const Offset(0, 2),
      ),
    ],
  );
}

/// --jelly-a / --jelly-b / --jelly-gain-b and the dark jelly of Money out.
BoxDecoration _classicDot(DuitfulColors c, bool dark, RadialAction? a) {
  const white = Color(0xFFFFFFFF);
  const black = Color(0xFF000000);
  final jellyA = dark
      ? Color.lerp(white, c.cardSoft, 0.84 / 0.94)!.withValues(alpha: 0.94)
      : DuitfulColors.mix(white, 0.86, c.card);
  final jellyB = dark
      ? DuitfulColors.mix(c.card, 0.86, black)
      : Color.lerp(c.stage, c.brand, 12 / 84)!.withValues(alpha: 0.84);
  final border = dark
      ? DuitfulColors.tint(c.text, 0.32)
      : DuitfulColors.mix(white, 0.78, c.border);
  final glow = DuitfulColors.tint(c.brand, dark ? 0.38 : 0.28);
  List<Color> colors;
  switch (a) {
    case RadialAction.outflow:
      final base = dark ? c.brand : c.primary;
      colors = [
        DuitfulColors.mix(base, 0.86, white),
        DuitfulColors.mix(base, dark ? 0.83 : 0.94, black),
      ];
    case RadialAction.income:
      final gainB = DuitfulColors.mix(c.gain, dark ? 0.28 : 0.22, c.card);
      colors = [jellyA, gainB];
    default:
      colors = [jellyA, jellyB];
  }
  return BoxDecoration(
    shape: BoxShape.circle,
    gradient: RadialGradient(
      center: const Alignment(0, 0.08),
      radius: 0.75,
      colors: colors,
    ),
    border: Border.all(color: border, width: 1.5),
    boxShadow: [
      BoxShadow(color: glow, blurRadius: 22, offset: const Offset(0, 8)),
    ],
  );
}

Color _ink(DuitfulColors c, bool dark, RadialAction a) => switch (a) {
  // --jelly-dark-ink: the same ink as the bubble's +.
  RadialAction.outflow when !c.classic => dark ? c.bg : c.card,
  RadialAction.outflow => dark ? c.text : c.cardStrong,
  RadialAction.income => c.gain,
  _ => c.text,
};

class _RadialItem extends StatelessWidget {
  const _RadialItem({
    required this.anim,
    required this.item,
    required this.from,
    required this.stagger,
    required this.still,
    required this.closing,
    required this.dot,
    required this.ink,
    required this.labelStyle,
    required this.focusNode,
    required this.onTap,
    this.side = false,
  });

  /// Rail and sidebar: the dot with its name to the right.
  final bool side;

  final AnimationController anim;
  final _Item item;
  final Offset from;
  final double stagger;
  final bool still;
  final bool closing;
  final BoxDecoration dot;
  final Color ink;
  final TextStyle labelStyle;
  final FocusNode focusNode;
  final VoidCallback onTap;

  /// Progress 0..1 of a step that starts [delayMs] in and lasts [ms].
  double _step(double t, double delayMs, double ms) =>
      ((t * _inMs - delayMs) / ms).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final ang = math.atan2(-from.dy, -from.dx);
    final delay = stagger * 45;
    return Semantics(
      button: true,
      label: item.label,
      onTap: onTap,
      excludeSemantics: true,
      child: Focus(
        focusNode: focusNode,
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent &&
              (e.logicalKey == LogicalKeyboardKey.enter ||
                  e.logicalKey == LogicalKeyboardKey.space)) {
            onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          key: Key('radial-${item.action.name}'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedBuilder(
            animation: Listenable.merge([anim, focusNode]),
            builder: (context, _) {
              final t = anim.value;
              double travel, opacity, label;
              Matrix4 squash = Matrix4.identity();
              if (still) {
                // Reduced motion: opacity only.
                travel = 1;
                opacity = closing ? t : _step(t, 0, 150);
                label = opacity;
              } else if (closing) {
                // Flowing back: the reverse runs t from 1 to 0 in 260 ms.
                travel = const Cubic(0.5, 0, 0.75, 0.4).flipped.transform(t);
                opacity = t;
                label = t;
              } else {
                final move = _step(t, delay, 520);
                travel = const Cubic(0.3, 1.32, 0.5, 1).transform(move);
                opacity = _step(t, delay, 140);
                label = _step(t, 260 + delay, 200);
                // radial-bud: stretch along the way it travels, squash on
                // landing, wobble round.
                final b = const Cubic(
                  0.33,
                  0.8,
                  0.4,
                  1,
                ).transform(_step(t, delay, 600));
                final (sx, sy) = _bud(b);
                squash = Matrix4.rotationZ(ang)
                  ..scaleByDouble(sx, sy, 1, 1)
                  ..rotateZ(-ang);
              }
              final scale = still ? 1.0 : 0.25 + 0.75 * travel;
              final focused = focusNode.hasFocus;
              return Opacity(
                opacity: opacity.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: from * (1 - travel),
                  child: Transform.scale(
                    scale: scale,
                    alignment: side
                        ? Alignment.centerLeft
                        : Alignment.topCenter,
                    child: Flex(
                      direction: side ? Axis.horizontal : Axis.vertical,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform(
                          alignment: Alignment.center,
                          transform: squash,
                          child: Container(
                            width: 56,
                            height: 56,
                            decoration: dot.copyWith(
                              border: focused
                                  ? Border.all(color: c.brand, width: 3)
                                  : dot.border,
                            ),
                            alignment: Alignment.center,
                            child: GlyphIcon(
                              item.glyph,
                              size: 23,
                              color: ink,
                              stroke: item.stroke,
                            ),
                          ),
                        ),
                        side
                            ? const SizedBox(width: 8.8)
                            : const SizedBox(height: DuitfulSpace.s4),
                        Opacity(
                          opacity: label,
                          child: Container(
                            padding: side
                                ? const EdgeInsets.symmetric(
                                    horizontal: 10.4,
                                    vertical: 3.2,
                                  )
                                : const EdgeInsets.symmetric(
                                    horizontal: 8.8,
                                    vertical: 2.24,
                                  ),
                            decoration: BoxDecoration(
                              color: c.card,
                              borderRadius: DuitfulRadii.pillAll,
                              boxShadow: [
                                BoxShadow(
                                  color: DuitfulColors.tint(c.text, 0.32),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                  spreadRadius: -2,
                                ),
                              ],
                            ),
                            child: Text(
                              item.label,
                              textAlign: TextAlign.center,
                              maxLines: side ? 1 : 2,
                              softWrap: !side,
                              style: side
                                  ? labelStyle.copyWith(fontSize: 12.8)
                                  : labelStyle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The radial-bud keyframes: (0) 0.45 → (38%) 1.38 × 0.7 → (62%) 0.86 ×
/// 1.14 → (82%) 1.05 × 0.96 → (100%) 1.
(double, double) _bud(double p) {
  const stops = [0.0, 0.38, 0.62, 0.82, 1.0];
  const xs = [0.45, 1.38, 0.86, 1.05, 1.0];
  const ys = [0.45, 0.7, 1.14, 0.96, 1.0];
  for (var k = 1; k < stops.length; k++) {
    if (p <= stops[k]) {
      final f = (p - stops[k - 1]) / (stops[k] - stops[k - 1]);
      return (
        xs[k - 1] + (xs[k] - xs[k - 1]) * f,
        ys[k - 1] + (ys[k] - ys[k - 1]) * f,
      );
    }
  }
  return (1, 1);
}
