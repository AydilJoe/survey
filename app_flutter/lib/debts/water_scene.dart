// The picture of Kira in the water (debt_water.dart decides what it shows).
// Drawn in code, no image files. Drawing units are the 360 x 236 frame of
// the design; a wider card gets more sea, never a bigger Kira.
//
// Motion: it plays for a few seconds when it comes on screen, when a number
// moves it and when it is tapped, then rests, so an open tab costs no
// battery. Reduced motion shows the end state, still.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/debt_pet.dart' show kPetLevels;
import '../data/debt_water.dart';
import '../kira/kira.dart';
import '../theme/tokens.dart';

/// Tests hold the sea still (flutter_test_config.dart), so waiting for the
/// screen to settle doesn't outlast a toast.
bool waterMotion = true;

const double _unitH = 236;
const double _top = 22;

double _mix(double a, double b, double t) => a + (b - a) * t;

/// What the scene glides between when a number changes.
@immutable
class _Sea {
  const _Sea({
    required this.level,
    required this.cleared,
    required this.drift,
    required this.goals,
    required this.mist,
    required this.ashore,
  });

  factory _Sea.of(DebtWaterView v) => _Sea(
    level: v.level,
    cleared: v.cleared / 100,
    drift: v.drift,
    goals: v.goals,
    mist: v.mist ? 0.92 : 0,
    ashore: v.owes ? 0 : 1,
  );

  final double level, cleared, drift, goals, mist;

  /// 1 once nothing is owed: the sand reaches under Kira.
  final double ashore;

  _Sea to(_Sea o, double t) => _Sea(
    level: _mix(level, o.level, t),
    cleared: _mix(cleared, o.cleared, t),
    drift: _mix(drift, o.drift, t),
    goals: _mix(goals, o.goals, t),
    mist: _mix(mist, o.mist, t),
    ashore: _mix(ashore, o.ashore, t),
  );
}

class WaterScene extends StatefulWidget {
  const WaterScene({super.key, required this.view, this.height = 196});

  final DebtWaterView view;

  /// The tallest it gets; a narrow card keeps the frame's shape.
  final double height;

  @override
  State<WaterScene> createState() => _WaterSceneState();
}

class _WaterSceneState extends State<WaterScene>
    with TickerProviderStateMixin {
  static const _seconds = 9.0;

  late final _play = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
    value: 1,
  );
  late final _glide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    value: 1,
  );
  late final _splash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    value: 1,
  );
  late _Sea _from = _Sea.of(widget.view);
  late _Sea _to = _from;

  /// Seconds of sea already played, so a replay goes on from there.
  double _played = 0;
  bool _still = false;
  bool _onScreen = false;

  /// A payment logged on another tab splashes when this one opens.
  bool _splashDue = false;

  /// The last fifth slows to a stop.
  double get _clock {
    final v = _play.value;
    if (v < 0.8) return _played + v * _seconds;
    final u = (v - 0.8) / 0.2;
    return _played + (0.8 + 0.2 * (u - u * u / 2)) * _seconds;
  }

  _Sea get _sea =>
      _from.to(_to, DuitfulMotion.arrive.transform(_glide.value));

  void _go() {
    if (_still || !_onScreen) return;
    if (_splashDue) {
      _splashDue = false;
      _splash.forward(from: 0);
    }
    _played = _clock;
    _play.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still =
        !waterMotion ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    final was = _onScreen;
    _onScreen =
        TickerMode.valuesOf(context).enabled && Visibility.of(context);
    if (_still) {
      _splashDue = false;
      for (final c in [_play, _glide, _splash]) {
        c.value = 1;
      }
    } else if (_onScreen && !was) {
      _go();
    } else if (!_onScreen && was) {
      _played = _clock;
      _play.value = 0;
      _splash.value = 1;
    }
  }

  @override
  void didUpdateWidget(WaterScene old) {
    super.didUpdateWidget(old);
    final v = widget.view, w = old.view;
    if (v.payments > w.payments && !_still) _splashDue = true;
    final next = _Sea.of(v);
    final moved =
        v.level != w.level ||
        v.cleared != w.cleared ||
        v.drift != w.drift ||
        v.goals != w.goals ||
        v.state != w.state;
    if (moved) {
      _from = _sea;
      _to = next;
      if (_still || !_onScreen) {
        _glide.value = 1;
      } else {
        _glide.forward(from: 0);
      }
    }
    if (moved || _splashDue) _go();
  }

  @override
  void dispose() {
    _play.dispose();
    _glide.dispose();
    _splash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = _Ink.of(c, dark);
    final v = widget.view;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          if (w <= 0) return const SizedBox.shrink();
          final h = math.min(widget.height, w * _unitH / 360);
          final unit = h / _unitH;
          var level = 0;
          for (var i = 0; i < kPetLevels.length; i++) {
            if (v.cleared >= kPetLevels[i]) level = i;
          }
          final k = 1.22 + level * 0.02;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _go,
            child: ClipRRect(
              borderRadius: DuitfulRadii.mdAll,
              child: SizedBox(
                width: w,
                height: h,
                child: AnimatedBuilder(
                  animation: Listenable.merge([_play, _glide, _splash]),
                  child: Kira(
                    key: Key('debt-water-kira-${v.mood}'),
                    mood: v.mood,
                    width: 64 * k * unit,
                    moment: true,
                  ),
                  builder: (context, kira) {
                    final g = _Geo(
                      width: w / unit,
                      sea: _sea,
                      clock: _still ? 0 : _clock,
                      splash: _still ? 0 : 1 - _splash.value,
                      still: _still,
                      kicking: v.kicking,
                      buoys: v.buoys,
                      debts: v.state != WaterState.dry,
                      k: k,
                    );
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(painter: _Back(g, ink, unit)),
                        ),
                        // Every mood's drawing ends at the same foot line, 16
                        // units under Kira's anchor.
                        Positioned(
                          left: (g.kx - 32 * k) * unit,
                          bottom: h - (g.ky + 16 * k - _top) * unit,
                          child: kira!,
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(painter: _Front(g, ink, unit)),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The scene's colours, all from the theme's tokens but the sea, which is
/// the blue of Kira's own water drop (kira.dart).
class _Ink {
  _Ink._({
    required this.skyTop,
    required this.skyLow,
    required this.sun,
    required this.cloud,
    required this.far,
    required this.back,
    required this.front,
    required this.sand,
    required this.sandDeep,
    required this.foam,
    required this.leaf,
    required this.wood,
    required this.ringTrack,
    required this.ringFill,
    required this.ringEdge,
    required this.body,
    required this.mark,
  });

  factory _Ink.of(DuitfulColors c, bool dark) {
    final sea = Color(dark ? 0xFF86A8C6 : 0xFF5B7F9E);
    Color mix(Color a, double p, Color b) => DuitfulColors.mix(a, p, b);
    return _Ink._(
      skyTop: mix(sea, 0.16, c.card),
      skyLow: mix(c.accent3, 0.08, c.cardSoft),
      sun: mix(c.accent3, 0.75, c.card),
      cloud: mix(c.card, 0.86, sea),
      far: mix(sea, dark ? 0.24 : 0.38, c.card),
      back: mix(sea, dark ? 0.36 : 0.62, c.card),
      front: sea,
      sand: mix(c.accent3, dark ? 0.5 : 0.42, c.card),
      sandDeep: mix(c.accent3, dark ? 0.38 : 0.62, c.card),
      foam: dark ? mix(sea, 0.3, c.text) : c.card,
      leaf: mix(c.accent, 0.8, c.card),
      wood: mix(c.accent3, 0.6, c.muted),
      ringTrack: mix(c.gain, dark ? 0.5 : 0.36, c.card),
      ringFill: c.gain,
      ringEdge: mix(c.text, 0.18, c.card),
      body: c.brand,
      mark: c.card,
    );
  }

  final Color skyTop, skyLow, sun, cloud, far, back, front, sand, sandDeep;
  final Color foam, leaf, wood, ringTrack, ringFill, ringEdge, body, mark;
}

/// Where everything is, in drawing units.
class _Geo {
  _Geo({
    required this.width,
    required this.sea,
    required this.clock,
    required this.splash,
    required this.still,
    required this.kicking,
    required this.buoys,
    required this.debts,
    required this.k,
  });

  final double width;
  final _Sea sea;
  final double clock;

  /// 1 the moment a payment lands, down to 0.
  final double splash;
  final bool still, kicking, debts;
  final int buoys;

  /// Kira's scale.
  final double k;

  double get _wide => width > 360 ? width - 360 : 0;

  /// The water's line.
  late final double w =
      240 -
      sea.level * 128 -
      6 * math.sin(splash * math.pi * 2) * splash;

  late final double amp = still ? 1.6 : 1.8 + sea.level * 2.4;

  /// Where the sand starts to rise, and its top.
  late final double shore = _mix(
    245 - sea.cleared * 95 + _wide * 0.88,
    20,
    sea.ashore,
  );
  late final double beach = 240 - sea.level * 128 - 24;

  double bed(double x) {
    final t = ((x - shore) / 90).clamp(0.0, 1.0);
    return _mix(246, beach, t * t * (3 - 2 * t));
  }

  late final double phase =
      clock * (sea.drift >= 0 ? 1 : -1) * (0.7 + sea.drift.abs() * 1.3);

  double wave(double x) => w + amp * math.sin(x / 28 - phase);

  late final double kx = _mix(112, 165, sea.ashore) + _wide * 0.35;

  late final double _stand = bed(kx) - 32 * k;
  late final double _float =
      w +
      9 +
      ((sea.level - 0.6) * 22).clamp(0.0, 6.0) +
      (still ? 0 : math.sin(clock * 1.6) * (1 + sea.level * 2.6));

  bool get floating => _float < _stand;

  /// Kira's anchor: the paper's lower edge.
  late final double ky =
      math.min(_stand, _float) -
      splash * 14 * math.sin(clock * 9).abs();

  /// How far a leg swings, in radians.
  double get swing => still || !floating
      ? 0
      : math.sin(clock * (kicking ? 7.7 : 2.4)) *
            (kicking ? 20 : 11) *
            math.pi /
            180;
}

Paint _fill(Color c) => Paint()..color = c;

Paint _stroke(Color c, double w) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

Color _fade(Color c, double a) => c.withValues(alpha: c.a * a);

/// Kira's own frame: (32, 66) sits on the anchor.
void _inKira(Canvas canvas, _Geo g, void Function() draw) {
  canvas
    ..save()
    ..translate(g.kx - 32 * g.k, g.ky - 66 * g.k)
    ..scale(g.k);
  draw();
  canvas.restore();
}

const _ringBox = Rect.fromLTWH(-5, 48, 74, 18);

/// Sky, sea and beach behind Kira, with the legs and the ring's far side.
class _Back extends CustomPainter {
  _Back(this.g, this.ink, this.unit);
  final _Geo g;
  final _Ink ink;
  final double unit;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(unit)
      ..translate(0, -_top);
    final wide = g.width;
    final frame = Rect.fromLTRB(0, 0, wide, 270);
    canvas.drawRect(
      frame,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [ink.skyTop, ink.skyLow],
        ).createShader(frame),
    );
    canvas.drawCircle(const Offset(44, 58), 17, _fill(ink.sun));
    final cloudX = wide * 0.42 + math.sin(g.clock / 9) * 26;
    for (final (dx, y, rx, ry) in const [
      (0.0, 54.0, 26.0, 8.0),
      (-10.0, 48.0, 13.0, 10.0),
      (8.0, 47.0, 11.0, 8.0),
    ]) {
      _oval(canvas, cloudX + dx, y, rx, ry, _fill(ink.cloud));
    }

    canvas.drawRect(
      Rect.fromLTRB(0, g.w - 30, wide, 270),
      _fill(ink.far),
    );
    final sea = Path()..moveTo(0, 270);
    for (var x = 0.0; x < wide + 12; x += 12) {
      sea.lineTo(x, g.w - 6 + g.amp * 0.8 * math.sin(x / 34 - g.phase));
    }
    sea
      ..lineTo(wide + 12, 270)
      ..close();
    canvas.drawPath(sea, _fill(ink.back));

    final edge = Path()..moveTo(0, g.bed(0));
    for (var x = 9.0; x < wide + 9; x += 9) {
      edge.lineTo(x, g.bed(x));
    }
    final sand = Path.from(edge)
      ..lineTo(wide + 9, 270)
      ..lineTo(0, 270)
      ..close();
    canvas
      ..drawPath(sand, _fill(ink.sand))
      ..drawPath(edge, _stroke(ink.sandDeep, 3));

    final free = g.sea.ashore;
    _palm(canvas, g.shore + 100 + free * 180, g.beach + 1);
    if (g.debts) _flag(canvas, g.shore + 80, g.bed(g.shore + 80));
    _castle(canvas, g.shore + 122 + free * 110, g.beach + 1);
    _post(canvas);
    _buoys(canvas);
    _mist(canvas);

    _inKira(canvas, g, () {
      for (final (x, side) in const [(23.0, -1.0), (41.0, 1.0)]) {
        canvas
          ..save()
          ..translate(x, 62)
          ..rotate(-side * g.swing)
          ..drawPath(
            Path()
              ..moveTo(0, 0)
              ..lineTo(0, 35)
              ..lineTo(5 * side, 35),
            _stroke(ink.body, 2.6),
          )
          ..restore();
      }
      if (g.debts) {
        canvas.drawArc(
          _ringBox,
          math.pi,
          math.pi,
          false,
          _stroke(ink.ringTrack, 10),
        );
      }
    });
    canvas.restore();
  }

  void _oval(Canvas c, double x, double y, double rx, double ry, Paint p) =>
      c.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2),
        p,
      );

  void _palm(Canvas canvas, double x, double y) {
    canvas
      ..save()
      ..translate(x, y)
      ..drawPath(
        Path()
          ..moveTo(0, 2)
          ..cubicTo(-2, -18, 2, -34, 10, -46),
        _stroke(ink.wood, 5),
      );
    final leaves = Path();
    for (final (a, b, c, d, e, f) in const [
      (-10.0, -8.0, -20.0, -6.0, -25.0, 3.0),
      (-5.0, -11.0, -14.0, -14.0, -22.0, -11.0),
      (4.0, -11.0, 13.0, -14.0, 21.0, -10.0),
      (10.0, -7.0, 20.0, -4.0, 24.0, 5.0),
    ]) {
      leaves
        ..moveTo(10, -47)
        ..relativeCubicTo(a, b, c, d, e, f);
    }
    canvas
      ..drawPath(leaves, _stroke(ink.leaf, 6))
      ..restore();
  }

  void _flag(Canvas canvas, double x, double y) {
    final f = math.sin(g.clock * 3.8) * 2;
    canvas
      ..save()
      ..translate(x, y)
      ..drawLine(
        const Offset(0, 2),
        const Offset(0, -36),
        _stroke(ink.wood, 3),
      )
      ..drawPath(
        Path()
          ..moveTo(1, -36)
          ..cubicTo(8, -39 + f, 14, -33 - f, 22, -36 + f)
          ..lineTo(22, -23 + f)
          ..cubicTo(14, -20 - f, 8, -26 + f, 1, -23)
          ..close(),
        _fill(ink.body),
      )
      ..restore();
  }

  /// Taller with the savings goals: walls, a tower at half, a pennant when
  /// they are all full.
  void _castle(Canvas canvas, double x, double y) {
    final goals = g.sea.goals;
    if (goals <= 0.04) return;
    canvas
      ..save()
      ..translate(x, y)
      ..scale(0.7 + goals * 0.4)
      ..drawPath(
        Path()..addPolygon(const [
          Offset(-13, 2),
          Offset(-13, -14),
          Offset(-8, -14),
          Offset(-8, -10),
          Offset(-4, -10),
          Offset(-4, -14),
          Offset(4, -14),
          Offset(4, -10),
          Offset(8, -10),
          Offset(8, -14),
          Offset(13, -14),
          Offset(13, 2),
        ], true),
        _fill(ink.sandDeep),
      );
    if (goals >= 0.5) {
      canvas.drawPath(
        Path()..addPolygon(const [
          Offset(-5, -13),
          Offset(-5, -24),
          Offset(-2, -24),
          Offset(-2, -21),
          Offset(2, -21),
          Offset(2, -24),
          Offset(5, -24),
          Offset(5, -13),
        ], true),
        _fill(ink.sandDeep),
      );
    }
    if (goals >= 0.99) {
      canvas
        ..drawLine(
          const Offset(0, -24),
          const Offset(0, -34),
          _stroke(ink.ringFill, 1),
        )
        ..drawPath(
          Path()..addPolygon(const [
            Offset(0, -34),
            Offset(8, -31),
            Offset(0, -28),
          ], true),
          _fill(ink.ringFill),
        );
    }
    canvas.restore();
  }

  /// The depth post, a tick per step.
  void _post(Canvas canvas) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(16, 98, 8, 150),
        const Radius.circular(DuitfulRadii.xs),
      ),
      _fill(ink.wood),
    );
    for (final y in const [140.0, 170.0, 195.0, 214.0]) {
      canvas.drawLine(Offset(16, y), Offset(24, y), _stroke(ink.mark, 2));
    }
  }

  void _buoys(Canvas canvas) {
    final first = g.kx + 70, last = g.shore + 58;
    final fit = last < first ? 0 : ((last - first) / 26).floor() + 1;
    for (var i = 0; i < math.min(g.buoys, fit); i++) {
      final x = first + i * 26;
      canvas
        ..save()
        ..translate(x, g.w + g.amp * math.sin(x / 34 - g.phase))
        ..rotate(
          g.still ? 0 : math.sin(g.clock * 1.4 + i) * 7 * math.pi / 180,
        )
        ..drawPath(
          Path()..addPolygon(const [
            Offset(-7, 3),
            Offset(-4, -9),
            Offset(4, -9),
            Offset(7, 3),
          ], true),
          _fill(ink.body),
        )
        ..drawLine(
          const Offset(-5.2, -3),
          const Offset(5.2, -3),
          _stroke(ink.mark, 3)..strokeCap = StrokeCap.butt,
        )
        ..drawCircle(const Offset(0, -12), 3, _fill(ink.sun))
        ..restore();
    }
  }

  void _mist(Canvas canvas) {
    if (g.sea.mist <= 0.01) return;
    final p = _fill(_fade(ink.cloud, g.sea.mist * 0.8));
    final s = g.width / 360, drift = math.sin(g.clock / 2.6) * 12;
    for (final (x, y, rx, ry) in const [
      (60.0, 150.0, 120.0, 20.0),
      (250.0, 126.0, 130.0, 18.0),
      (170.0, 184.0, 170.0, 20.0),
      (320.0, 170.0, 110.0, 24.0),
    ]) {
      _oval(canvas, x * s + drift, y, rx * s, ry, p);
    }
  }

  @override
  bool shouldRepaint(_Back o) => true; // built once a frame, only in motion
}

/// The ring's near side (filled by the debt cleared), then the water, the
/// current's arrows and the splash over Kira.
class _Front extends CustomPainter {
  _Front(this.g, this.ink, this.unit);
  final _Geo g;
  final _Ink ink;
  final double unit;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(unit)
      ..translate(0, -_top);
    if (g.debts) {
      _inKira(canvas, g, () {
        // Left to right along the front.
        final near = Path()..addArc(_ringBox, math.pi, -math.pi);
        canvas
          ..drawPath(near, _stroke(ink.ringEdge, 12))
          ..drawPath(near, _stroke(ink.ringTrack, 10));
        if (g.sea.cleared > 0) {
          for (final m in near.computeMetrics()) {
            canvas.drawPath(
              m.extractPath(0, m.length * g.sea.cleared),
              _stroke(ink.ringFill, 10)
                ..strokeCap = g.sea.cleared < 0.03
                    ? StrokeCap.butt
                    : StrokeCap.round,
            );
          }
        }
      });
    }

    // The water stops where the sand rises out of it.
    final crest = Path();
    var end = -1.0;
    for (var x = 0.0; x <= g.width + 6; x += 6) {
      final y = g.wave(x);
      if (g.bed(x) < y) break;
      if (end < 0) {
        crest.moveTo(x, y);
      } else {
        crest.lineTo(x, y);
      }
      end = x;
    }
    if (end >= 0) {
      final body = Path.from(crest);
      for (var x = end + 6; x >= 0; x -= 6) {
        body.lineTo(x, math.max(g.bed(x), g.w - 3));
      }
      body.close();
      final box = Rect.fromLTRB(0, g.w - 6, g.width, 250);
      canvas
        ..drawPath(
          body,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_fade(ink.front, 0.42), _fade(ink.front, 0.78)],
            ).createShader(box),
        )
        ..drawPath(crest, _stroke(_fade(ink.foam, 0.75), 2));
    }
    _current(canvas);
    _drops(canvas);
    canvas.restore();
  }

  /// Arrows under the surface, the way the debt is going.
  void _current(Canvas canvas) {
    final drift = g.sea.drift;
    if (drift.abs() <= 0.05) return;
    final d = drift > 0 ? 1.0 : -1.0;
    final span = math.max(60.0, g.shore + 40);
    final p = _stroke(_fade(ink.foam, 0.7), 2.4);
    for (var i = 0; i < 8; i++) {
      final x = (i * span / 8 + g.clock * drift * 34) % span;
      final y = g.w + 18 + (i * 29 % 4) * 15;
      if (x < 12 || y >= g.bed(x) - 8 || y >= 252) continue;
      canvas.drawPath(
        Path()
          ..moveTo(x - 4 * d, y - 4)
          ..lineTo(x, y)
          ..lineTo(x - 4 * d, y + 4)
          ..moveTo(x - 10 * d, y)
          ..lineTo(x - 2 * d, y),
        p,
      );
    }
  }

  void _drops(Canvas canvas) {
    if (g.splash <= 0) return;
    final p = 1 - g.splash;
    for (var i = 0; i < 7; i++) {
      canvas.drawCircle(
        Offset(
          g.kx + (i < 3 ? -1 : 1) * (46 + (i % 4) * 9 * p + i * 2),
          g.w - math.sin(p * math.pi) * (26 + i * 7 % 19),
        ),
        2.0 + i % 3,
        _fill(_fade(ink.foam, g.splash)),
      );
    }
  }

  @override
  bool shouldRepaint(_Front o) => true;
}
