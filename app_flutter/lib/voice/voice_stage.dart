/// The look of Talk to Kira (2.0 Stage B, `dialog.voice-stage` in
/// app/styles.css and the waves in app/voice.js): a full-screen stage over
/// the blurred app, Kira (or the mic orb on Free) in the middle, three
/// coloured waves that follow the phone's `speechLevel` (a calm idle motion
/// when there is none), and the slide-to-save layer for a held bubble.
library;

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show ValueListenable;

import 'package:material_ui/material_ui.dart';

import '../haptics.dart';
import '../i18n.dart';
import '../kira/kira.dart' show Kira;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/glyphs.dart';
import 'voice_hold.dart';

/// The stage's backdrop: the app behind, blurred 20px and dimmed
/// (`dialog.voice-stage::backdrop`).
class VoiceBackdrop extends StatelessWidget {
  const VoiceBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shade = dark
        ? DuitfulColors.mix(c.bg, 0.44, const Color(0xFF060504))
        : DuitfulColors.mix(c.bg, 0.52, const Color(0xFF14100D));
    return Positioned.fill(
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: ColoredBox(color: shade.withValues(alpha: dark ? 0.56 : 0.42)),
        ),
      ),
    );
  }
}

/// voiceWavePath: a sine wave tapered to 0 at both ends (Hann window),
/// on a 320 × 120 box with its middle at y = 60.
Path voiceWavePath(double amp, double freq, double phase, Size size) {
  final sx = size.width / 320;
  final sy = size.height / 120;
  final p = Path();
  const steps = 20;
  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    final env = math.sin(math.pi * t);
    final y = 60 + math.sin(t * math.pi * 2 * freq + phase) * amp * env;
    final pt = Offset(t * 320 * sx, y * sy);
    if (i == 0) {
      p.moveTo(pt.dx, pt.dy);
    } else {
      p.lineTo(pt.dx, pt.dy);
    }
  }
  return p;
}

/// The three waves. While listening they follow [level] (0..1), easing
/// toward it each frame; with no level yet they move calmly. Reduced
/// motion: no waves, one ring that grows with the level instead.
class VoiceWaves extends StatefulWidget {
  const VoiceWaves({
    super.key,
    required this.listening,
    required this.level,
    required this.hasLevel,
    this.height = 64,
  });

  final bool listening;
  final ValueListenable<double> level;
  final bool hasLevel;
  final double height;

  @override
  State<VoiceWaves> createState() => _VoiceWavesState();
}

class _VoiceWavesState extends State<VoiceWaves>
    with SingleTickerProviderStateMixin {
  late final _tick = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..addListener(_step);
  double _smooth = 0;
  double _phase = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(VoiceWaves old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final run = widget.listening && !MediaQuery.disableAnimationsOf(context);
    if (run && !_tick.isAnimating) {
      _smooth = 0.12;
      _last = Duration.zero;
      _tick.repeat();
    } else if (!run && _tick.isAnimating) {
      _tick.stop();
      _smooth = 0;
    }
  }

  Duration _last = Duration.zero;

  /// Eases by elapsed time (tuned per 60 Hz frame), so ProMotion's 120 Hz
  /// is as fast as 60 Hz, only smoother.
  void _step() {
    final now = _tick.lastElapsedDuration ?? Duration.zero;
    var f = (now - _last).inMicroseconds / 16667;
    _last = now;
    if (f <= 0) f = 1;
    f = f.clamp(0.0, 4.0);
    final active = widget.hasLevel;
    final target = active
        ? 0.18 + widget.level.value.clamp(0.0, 1.0) * 0.82
        : 0.18;
    final k = active ? 0.24 : 0.06;
    _smooth += (target - _smooth) * (1 - math.pow(1 - k, f));
    _phase += (active ? 0.095 + _smooth * 0.11 : 0.042) * f;
    setState(() {});
  }

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return AnimatedOpacity(
      opacity: widget.listening ? 0.96 : 0.45,
      duration: const Duration(milliseconds: 260),
      child: SizedBox(
        key: const Key('voice-waves'),
        height: widget.height,
        width: double.infinity,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _WavesPainter(
              amp: _smooth,
              phase: _phase,
              colors: [c.brand, c.gain, c.accent3],
            ),
          ),
        ),
      ),
    );
  }
}

class _WavesPainter extends CustomPainter {
  _WavesPainter({required this.amp, required this.phase, required this.colors});

  final double amp;
  final double phase;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    Paint stroke(Color c, double w, double o) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w
      ..color = c.withValues(alpha: o);
    // Back to front: accent, gain, brand.
    canvas.drawPath(
      voiceWavePath(28 * amp, 1.4, phase * 0.75 + 2.5, size),
      stroke(colors[2], 2.2, 0.6),
    );
    canvas.drawPath(
      voiceWavePath(36 * amp, 2.5, -phase * 1.15 + 1.2, size),
      stroke(colors[1], 2.6, 0.68),
    );
    canvas.drawPath(
      voiceWavePath(46 * amp, 1.9, phase, size),
      stroke(colors[0], 3.2, 0.85),
    );
  }

  @override
  bool shouldRepaint(_WavesPainter old) =>
      old.amp != amp || old.phase != phase || old.colors != colors;
}

/// The middle of the stage: large Kira (listening while the mic is open)
/// on any Kira tier, else the mic orb; smaller while a question waits.
/// Reduced motion: a ring behind it grows with the level.
class VoiceFigure extends StatelessWidget {
  const VoiceFigure({
    super.key,
    required this.kira,
    required this.listening,
    required this.level,
    this.small = false,
  });

  final bool kira;
  final bool listening;
  final double level;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final w = small ? 84.0 : 118.0;
    final h = small ? 101.0 : 142.0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      width: w,
      height: h,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (still && listening)
            Transform.scale(
              key: const Key('voice-rm-ring'),
              scale: 1 + level.clamp(0.0, 1.0) * 0.35,
              child: Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: DuitfulColors.tint(c.primary, 0.4),
                    width: 2,
                  ),
                ),
              ),
            ),
          if (kira)
            Kira(
              key: const Key('voice-kira'),
              mood: listening ? 'listening' : 'happy',
              width: small ? 80 : 114,
              idle: !listening,
            )
          else
            AnimatedContainer(
              key: const Key('voice-orb'),
              duration: const Duration(milliseconds: 200),
              width: 78,
              height: 78,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: listening
                    ? DuitfulColors.mix(c.primary, 0.12, c.card)
                    : c.card,
                border: Border.all(
                  color: listening ? c.primary : c.line,
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: DuitfulColors.tint(c.text, 0.16),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Center(
                child: GlyphIcon(Glyph.mic, size: 30, color: c.primary),
              ),
            ),
        ],
      ),
    );
  }
}

/// The slide-to-save layer over the stage while the finger is still down
/// (#voice-hold): the mic where the bubble was, pulsing with the level, and
/// Cancel / Save springing out of it. The targets are hidden from screen
/// readers: the stage's own buttons are the way in.
class VoiceHoldLayer extends StatefulWidget {
  const VoiceHoldLayer({
    super.key,
    required this.hold,
    required this.armed,
    required this.level,
    required this.hint,
    this.side = false,
  });

  final VoiceHold hold;
  final bool armed;
  final ValueListenable<double> level;

  /// The first hold's "Slide to Save · Let go to check".
  final bool hint;

  /// Targets beside the bubble (side rail) instead of above it.
  final bool side;

  @override
  State<VoiceHoldLayer> createState() => _VoiceHoldLayerState();
}

class _VoiceHoldLayerState extends State<VoiceHoldLayer>
    with SingleTickerProviderStateMixin {
  late final _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  )..forward();
  String _over = '';

  @override
  void initState() {
    super.initState();
    widget.hold.addListener(_moved);
  }

  @override
  void dispose() {
    widget.hold.removeListener(_moved);
    _enter.dispose();
    super.dispose();
  }

  ({Offset cancel, Offset save})? _pts;

  void _moved() {
    final f = widget.hold.finger;
    final pts = _pts;
    if (f == null || pts == null || !mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    final local = box == null ? f : box.globalToLocal(f);
    final at = voiceHoldHit(local, pts, armed: widget.armed);
    if (at != _over) {
      if (at.isNotEmpty) Haptics.selection();
      setState(() => _over = at);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final rb = context.findRenderObject() as RenderBox?;
        final origin = rb != null && rb.hasSize
            ? rb.localToGlobal(Offset.zero)
            : Offset.zero;
        final bubble = widget.hold.bubble.shift(-origin);
        final pts = voiceHoldLayout(
          bubble,
          Size(box.maxWidth, box.maxHeight),
          side: widget.side,
        );
        _pts = pts;
        final over = _over == 'save' && !widget.armed ? '' : _over;
        final mic = bubble.center;
        final size = math.max(48.0, bubble.width);
        Widget target(String key, Offset at, String label, Glyph g) {
          final isOver = over == key;
          final dim = key == 'save' && !widget.armed;
          return AnimatedBuilder(
            animation: _enter,
            builder: (context, child) {
              final t = still
                  ? 1.0
                  : Curves.easeOutBack.transform(_enter.value);
              final from = mic - at;
              return Positioned(
                left: at.dx - 32 + from.dx * (1 - t),
                top: at.dy - 32 + from.dy * (1 - t),
                child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
              );
            },
            child: AnimatedScale(
              scale: isOver && !still ? 1.12 : 1,
              duration: const Duration(milliseconds: 140),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    key: Key('voice-hold-$key'),
                    duration: const Duration(milliseconds: 140),
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isOver
                          ? (key == 'save' ? c.primary : c.warn)
                          : c.card,
                      border: Border.all(
                        color: key == 'save'
                            ? DuitfulColors.tint(c.primary, dim ? 0.3 : 1)
                            : c.line,
                        width: 1.5,
                      ),
                    ),
                    child: Opacity(
                      opacity: dim ? 0.45 : 1,
                      child: Center(
                        child: GlyphIcon(
                          g,
                          size: 26,
                          color: isOver
                              ? Theme.of(context).colorScheme.onPrimary
                              : (key == 'save' ? c.primary : c.ink2),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  AnimatedOpacity(
                    opacity: isOver ? 1 : 0,
                    duration: const Duration(milliseconds: 120),
                    child: Text(
                      label,
                      style: DuitfulType.body(
                        c,
                        size: 13,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final hintTop = math.min(pts.cancel.dy, pts.save.dy) - 32 - 44;
        return ExcludeSemantics(
          child: Stack(
            key: const Key('voice-hold'),
            clipBehavior: Clip.none,
            children: [
              if (widget.hint)
                Positioned(
                  left: 0,
                  right: 0,
                  top: hintTop,
                  child: Center(
                    child: Container(
                      key: const Key('voice-hold-hint'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: c.card,
                        borderRadius: DuitfulRadii.pillAll,
                        border: Border.all(color: c.line, width: hairline),
                      ),
                      child: Text(
                        tr('Slide to Save · Let go to check'),
                        style: DuitfulType.body(c, size: 13),
                      ),
                    ),
                  ),
                ),
              target('cancel', pts.cancel, tr('Cancel'), Glyph.close),
              target('save', pts.save, tr('Save'), Glyph.check),
              Positioned(
                left: mic.dx - size / 2,
                top: mic.dy - size / 2,
                child: RepaintBoundary(
                  child: ValueListenableBuilder<double>(
                    valueListenable: widget.level,
                    builder: (context, level, _) => Transform.scale(
                      scale: still ? 1 : 1 + level.clamp(0.0, 1.0) * 0.14,
                      child: Container(
                        key: const Key('voice-hold-mic'),
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.primary,
                          boxShadow: [
                            BoxShadow(
                              color: DuitfulColors.tint(c.primary, 0.35),
                              blurRadius: 10 + level * 18,
                              spreadRadius: level * 6,
                            ),
                          ],
                        ),
                        child: Center(
                          child: GlyphIcon(
                            Glyph.mic,
                            size: 26,
                            color: Theme.of(context).colorScheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
