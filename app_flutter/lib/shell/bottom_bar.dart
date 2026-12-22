import 'dart:async';
import 'dart:math' as math;

import '../kira/kira.dart' show Kira;

import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../haptics.dart';
import '../sound/sounds.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../voice/voice_hold.dart';
import '../widgets/glyphs.dart';
import '../widgets/motion.dart';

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

/// The bubble in the side rail and sidebar: about a rail tab's width, so
/// the 80dp rail keeps even margins (and room for the hold's grow).
const double kSideBubbleSize = 52;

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
    this.hint,
    this.onHint,
  });

  /// A pill above the bubble: "Hold to talk to Kira" until the first hold
  /// (#bubble-hold-hint), or the once-only nudge after a manual save
  /// (#voice-nudge-chip). A tap puts it away.
  final String? hint;
  final VoidCallback? onHint;

  final AppTab current;
  final ValueChanged<AppTab> onTab;
  final VoidCallback onBubble;

  /// Hold to talk: the bubble pops at [kBubbleHold] and hands over the
  /// finger, still down (Slide to Save).
  final ValueChanged<VoiceHold?>? onBubbleHold;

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
            if (hint != null)
              Positioned(
                left: 0,
                right: 0,
                top: -44,
                child: Center(
                  child: BubbleHint(text: hint!, onTap: onHint),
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
                  onHoldStart: onBubbleHold,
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
        clipBehavior: Clip.none,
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
          if (hint != null)
            Positioned(
              left: 0,
              right: 0,
              top: -44,
              child: Center(
                child: BubbleHint(text: hint!, onTap: onHint),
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
                onHoldStart: onBubbleHold,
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
              PopOn(
                on: selected,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  height: c.classic ? 28 : 32,
                  padding: EdgeInsets.symmetric(
                    horizontal: c.classic ? 14 : 16,
                  ),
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
                    size: c.classic ? 22 : 23,
                    stroke: c.classic ? 1.8 : 2.1,
                    color: selected
                        ? (c.classic ? c.brandInk : c.primary)
                        : c.muted,
                  ),
                ),
              ),
              // Every theme names its tabs under the icon, like the rail.
              const SizedBox(height: 3),
              Text(
                tab.label,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: DuitfulType.label(
                  c,
                  size: c.classic ? 12.5 : 11.5,
                  weight: FontWeight.w600,
                  color: selected ? c.text : c.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return tabWidget;
  }
}

/// BUBBLE_HOLD_MS: how long a press must last to pop the bubble.
const Duration kBubbleHold = Duration(milliseconds: 480);

/// BUBBLE_HOLD_SLOP: a finger that moves further than this is not a hold.
const double kBubbleHoldSlop = 12;

/// The middle Jelly Bubble, Free look: a crisp + in a dark glossy capsule,
/// cut from the bar by a 4px stage ring. The one way to add or ask.
///
/// Tap vs hold (app/kira-bubble.js): a press plays the bloop and a light
/// tap at once; held, the bubble charges (grows and wobbles) while rising
/// bubbling blips and stronger taps follow, then at [kBubbleHold] it pops
/// (pop sound, heavy tap, a ring and 14 droplets) and [onHoldStart] opens
/// Talk to Kira with the finger still down. Moving away or letting go
/// early is neither a tap nor a hold.
class JellyBubble extends StatefulWidget {
  const JellyBubble({
    super.key,
    required this.onTap,
    this.onHoldStart,
    this.label = 'Add',
    this.kira = false,
    this.size = kBubbleSize,
  });

  /// Proud Kira (festive outfit included) instead of the +.
  final bool kira;

  /// The disc's diameter: [kBubbleSize] in the bottom bar, smaller in the
  /// side rail and sidebar ([kSideBubbleSize]). Kira and the + scale with it.
  final double size;

  final VoidCallback onTap;
  final ValueChanged<VoiceHold?>? onHoldStart;
  final String label;

  @override
  State<JellyBubble> createState() => _JellyBubbleState();
}

class _JellyBubbleState extends State<JellyBubble>
    with SingleTickerProviderStateMixin {
  late final _charge = AnimationController(vsync: this, duration: kBubbleHold);
  final _rnd = math.Random();
  Timer? _holdTimer;
  Timer? _bubbling;
  int _pointer = -1;
  Offset _downAt = Offset.zero;
  VoiceHold? _hold;
  DateTime? _firedAt;
  bool _popped = false;

  bool get _still => MediaQuery.disableAnimationsOf(context);

  /// How much smaller than the bottom bar's bubble this one is.
  double get _scale => widget.size / kBubbleSize;

  @override
  void dispose() {
    _stop();
    _charge.dispose();
    super.dispose();
  }

  void _stop() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _bubbling?.cancel();
    _bubbling = null;
  }

  /// Back to rest without a hold (moved away, let go early, cancelled).
  void _reset() {
    _stop();
    _pointer = -1;
    if (_charge.value > 0) _charge.reverse();
  }

  /// startBubbling: blips that climb, with taps that grow stronger.
  void _bubble(int step) {
    _bubbling = Timer(
      Duration(
        milliseconds: step == 0
            ? 65
            : math.max(48, 82 - step * 6) + _rnd.nextInt(14),
      ),
      () {
        if (!mounted || _holdTimer == null) return;
        Sounds.blip(step);
        if (step < 2) {
          Haptics.selection();
        } else if (step < 4) {
          Haptics.light();
        } else if (step < 6) {
          Haptics.medium();
        } else {
          Haptics.heavy();
        }
        _bubble(step + 1);
      },
    );
  }

  void _down(PointerDownEvent e) {
    if (widget.onHoldStart == null || _pointer != -1) return;
    _pointer = e.pointer;
    _downAt = e.position;
    _hold = null;
    Sounds.bloop();
    Haptics.light();
    _bubble(0);
    if (!_still) _charge.forward(from: 0);
    _holdTimer = Timer(kBubbleHold, _fire);
  }

  void _fire() {
    _bubbling?.cancel();
    _bubbling = null;
    _holdTimer = null;
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    final rect = box == null || !box.hasSize
        ? Rect.fromCircle(center: _downAt, radius: widget.size / 2)
        : box.localToGlobal(Offset.zero) & box.size;
    Sounds.pop();
    Haptics.heavy();
    _firedAt = DateTime.now();
    final hold = VoiceHold(rect);
    _hold = hold;
    setState(() => _popped = true);
    _charge.value = 0;
    widget.onHoldStart?.call(hold);
    if (!_still) PopDroplets.show(context, rect.center);
    Future<void>.delayed(const Duration(milliseconds: 340), () {
      if (mounted) setState(() => _popped = false);
    });
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    final h = _hold;
    if (h != null) {
      h.move(e.position);
    } else if ((e.position - _downAt).distance > kBubbleHoldSlop) {
      _reset();
    }
  }

  void _up(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _hold?.up(e.position);
    _hold = null;
    _reset();
  }

  void _cancel(PointerCancelEvent e) {
    if (e.pointer != _pointer) return;
    _hold?.cancel();
    _hold = null;
    _reset();
  }

  void _tap() {
    // The release that ends a hold is not a tap.
    final at = _firedAt;
    if (at != null && DateTime.now().difference(at).inMilliseconds < 900) {
      _firedAt = null;
      return;
    }
    if (widget.onHoldStart == null) {
      Sounds.bloop();
      Haptics.light();
    }
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final glyph = Theme.of(context).colorScheme.onPrimary;

    final disc = Container(
      width: widget.size + 8,
      height: widget.size + 8,
      padding: const EdgeInsets.all(4),
      decoration: c.classic
          ? BoxDecoration(color: c.stage, shape: BoxShape.circle)
          : null,
      child: c.classic ? _classicDisc(context, c, glyph) : _softDisc(c, glyph),
    );

    return Semantics(
      button: true,
      label: widget.label,
      onTap: _tap,
      // A screen reader's long press opens Talk to Kira listening, with no
      // finger to follow (the stage's own buttons save and cancel).
      onLongPress: widget.onHoldStart == null
          ? null
          : () => widget.onHoldStart!(null),
      excludeSemantics: true,
      child: Listener(
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _cancel,
        child: Pressable(
          key: const Key('kira-bubble'),
          onTap: _tap,
          scale: c.classic ? 0.94 : 0.97,
          child: AnimatedBuilder(
            animation: _charge,
            builder: (context, child) {
              // jelly-charge: grow to 1.36 × 1.32 with a small wobble.
              final t = Curves.easeInOut.transform(_charge.value);
              final wob = math.sin(t * math.pi * 4) * 0.04 * t;
              return AnimatedOpacity(
                opacity: _popped && !_still ? 0 : 1,
                duration: Duration(milliseconds: _popped ? 280 : 120),
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..rotateZ(wob)
                    ..scaleByDouble(1 + 0.36 * t, 1 + 0.32 * t, 1, 1),
                  child: child,
                ),
              );
            },
            child: disc,
          ),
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
      child: widget.kira
          ? Kira(
              key: const Key('bubble-kira'),
              mood: 'proud',
              width: 30 * _scale,
              moment: true,
            )
          : GlyphIcon(Glyph.plus, size: 28 * _scale, color: glyph, stroke: 2),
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
          if (widget.kira)
            Kira(
              key: const Key('bubble-kira'),
              mood: 'proud',
              width: 31 * _scale,
              moment: true,
            )
          else
            GlyphIcon(
              Glyph.plus,
              size: 30.4 * _scale,
              color: glyph,
              stroke: 2.2,
            ),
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

/// The pop (spawnPopDroplets): a ring that swells and fades and 14 droplets
/// flying out from the bubble's centre, above whatever just opened.
class PopDroplets extends StatefulWidget {
  const PopDroplets({super.key, required this.at, required this.onDone});

  final Offset at;
  final VoidCallback onDone;

  static void show(BuildContext context, Offset at) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => PopDroplets(at: at, onDone: () => entry.remove()),
    );
    overlay.insert(entry);
  }

  @override
  State<PopDroplets> createState() => _PopDropletsState();
}

class _PopDropletsState extends State<PopDroplets>
    with SingleTickerProviderStateMixin {
  late final _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  )..forward().whenComplete(widget.onDone);

  late final List<Offset> _to = () {
    final rnd = math.Random();
    return [
      for (var i = 0; i < 14; i++)
        () {
          final ang = math.pi * 2 * i / 14 + (rnd.nextDouble() * 0.3 - 0.15);
          final dist = 42 + rnd.nextDouble() * 58;
          return Offset(math.cos(ang) * dist, math.sin(ang) * dist - 18);
        }(),
    ];
  }();

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _t,
        builder: (context, _) => CustomPaint(
          size: Size.infinite,
          painter: _DropletsPainter(
            t: _t.value,
            at: widget.at,
            to: _to,
            brand: c.brand,
          ),
        ),
      ),
    );
  }
}

/// The ring and the droplets in one paint: fading each with its own
/// Opacity layer cost frames at 120 Hz.
class _DropletsPainter extends CustomPainter {
  _DropletsPainter({
    required this.t,
    required this.at,
    required this.to,
    required this.brand,
  });

  final double t;
  final Offset at;
  final List<Offset> to;
  final Color brand;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = (t / 0.52).clamp(0.0, 1.0);
    final fly = const Cubic(0.16, 1, 0.3, 1).transform(t);
    final ringA = (1 - ring).clamp(0.0, 1.0);
    if (ringA > 0) {
      canvas.drawCircle(
        at,
        32 * (1.36 + ring * 0.8),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 * (1.36 + ring * 0.8)
          ..color = DuitfulColors.tint(
            brand,
            0.65,
          ).withValues(alpha: DuitfulColors.tint(brand, 0.65).a * ringA),
      );
    }
    final a = 0.95 * (1 - fly);
    if (a <= 0) return;
    final r = 5 * (1 - 0.85 * fly);
    final light = DuitfulColors.mix(brand, 0.35, const Color(0xFFFFFFFF));
    for (final d in to) {
      final c = at + d * fly;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.4, -0.4),
            colors: [
              light.withValues(alpha: light.a * a),
              brand.withValues(alpha: brand.a * a),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
  }

  @override
  bool shouldRepaint(_DropletsPainter old) => old.t != t;
}

/// The pill above the bubble (.bubble-hold-hint): a mic and a few words.
class BubbleHint extends StatelessWidget {
  const BubbleHint({super.key, required this.text, this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      liveRegion: true,
      button: onTap != null,
      child: GestureDetector(
        key: const Key('bubble-hold-hint'),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: DuitfulRadii.pillAll,
            border: Border.all(color: c.line, width: hairline),
            boxShadow: [
              BoxShadow(
                color: DuitfulColors.tint(c.text, 0.12),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlyphIcon(Glyph.mic, size: 15, color: c.primary),
              const SizedBox(width: 6),
              Text(
                text,
                style: DuitfulType.body(
                  c,
                  size: 13,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
