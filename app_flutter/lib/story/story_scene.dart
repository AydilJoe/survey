/// The stage under a story slide's words: a 3D scene (story_scenes.dart) at
/// one moment, with Kira standing in it. Everything on it is worked out from
/// the seconds since the slide began, so hold freezes it, Share can jump to
/// its settled pose, and reduced motion simply shows that pose.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../kira/kira.dart';
import '../theme/tokens.dart';
import 'story_3d.dart';
import 'story_facts.dart';
import 'story_scenes.dart';

/// The moment every scene has finished what it shows: the figure is up and
/// Kira has landed. Share and reduced motion show this one.
const kStoryPose = 4.2;

/// What a scene shows, never an amount: days and whole percentages.
@immutable
class SceneData {
  const SceneData({
    required this.kind,
    this.count = 0,
    this.total,
    this.marks,
    this.start,
    this.persona,
  });

  final StorySlideKind kind;

  /// Days, or a whole percentage.
  final int count;

  /// Days in the period.
  final int? total;

  /// Each day of the period: checked in or not.
  final List<bool>? marks;

  /// The period's first day (ISO).
  final String? start;

  /// The money personality's id.
  final String? persona;

  @override
  bool operator ==(Object other) =>
      other is SceneData &&
      other.kind == kind &&
      other.count == count &&
      other.total == total &&
      other.start == start &&
      other.persona == persona &&
      listEquals(other.marks, marks);

  @override
  int get hashCode => Object.hash(kind, count, total, persona);
}

/// The scene's colours, all from the theme.
@immutable
class SceneInks {
  const SceneInks({
    required this.bg,
    required this.ink,
    required this.paper,
    required this.night,
    required this.a,
    required this.b,
    required this.gold,
    required this.line,
    required this.body,
    required this.calm,
  });

  /// [palette] is the story's colours (story_page.dart), [bg] this slide's,
  /// [kira] the paper and outline of the character picked, if not Kira's own.
  factory SceneInks.of(
    DuitfulColors c,
    List<Color> palette,
    Color bg,
    Color ink, {
    bool calm = false,
    (int, int)? kira,
  }) {
    final light = c.bg.computeLuminance() > c.text.computeLuminance();
    final paper = light ? c.bg : c.text, night = light ? c.text : c.bg;
    double off(Color x) {
      final d = (HSLColor.fromColor(x).hue - HSLColor.fromColor(bg).hue).abs();
      return math.min(d, 360 - d);
    }

    final others = [
      for (final x in palette)
        if (x != bg) x,
    ]..sort((x, y) => off(y).compareTo(off(x)));
    final gold = Color.lerp(c.accent3, const Color(0xFFFFC53D), 0.55)!;
    return SceneInks(
      bg: bg,
      ink: ink,
      paper: paper,
      night: night,
      a: others.isEmpty ? paper : others.first,
      b: others.length < 2 ? paper : others[1],
      // On a gold slide the coins are a paler gold.
      gold: off(gold) < 24
          ? Color.lerp(gold, const Color(0xFFFFF0C2), 0.42)!
          : gold,
      line: kira == null ? c.brand : Color(kira.$2),
      body: kira == null ? c.cardSoft : Color(kira.$1),
      calm: calm,
    );
  }

  final Color bg, ink;

  /// The theme's light and dark ends.
  final Color paper, night;

  /// Two colours that stand off [bg].
  final Color a, b;

  /// Coins and medals.
  final Color gold;

  /// Kira's outline and paper.
  final Color line, body;

  /// A quiet season: no confetti, no food.
  final bool calm;

  /// The floor and the shaded side of things.
  Color get shade => Color.lerp(bg, night, 0.72)!;

  /// [a] or [b], whichever is further from [gold], for beside coins.
  Color get offGold {
    double from(Color x) {
      final p = HSLColor.fromColor(x), g = HSLColor.fromColor(gold);
      final d = (p.hue - g.hue).abs();
      return math.min(d, 360 - d) * (0.3 + p.saturation);
    }

    return from(b) > from(a) + 20 ? b : a;
  }

  /// The thickness of a figure standing off the page: the other way from
  /// its ink, so the edge always shows.
  Color get raised => ink.computeLuminance() > bg.computeLuminance()
      ? shade
      : Color.lerp(bg, paper, 0.55)!;
}

/// Kira on the stage. The pose's origin is the middle of the paper's lower
/// edge.
class KiraPose {
  const KiraPose(
    this.pose, {
    this.size = 2.5,
    this.mood = 'happy',
    this.left = -0.7,
    this.right = -0.7,
    this.prop,
    this.shadow = 1,
    this.floor = 0,
  });

  final Pose pose;

  /// How tall Kira is, in world units.
  final double size;
  final String mood;

  /// The arms: 0 is straight out, 1.2 up in the air, -0.9 resting.
  final double left, right;

  /// A persona's thing, in Kira's right hand.
  final String? prop;

  /// How dark the shadow on the floor is, and the floor's height there.
  final double shadow, floor;

  /// World units per drawing unit (the paper is 60 drawing units tall).
  double get k => size / 60;
}

/// One moment of a scene: painters behind Kira, Kira, painters in front.
class SceneFrame {
  SceneFrame({
    required this.size,
    required this.stage,
    required this.t,
    required this.inks,
    required this.data,
  });

  final Size size;

  /// Where the scene should sit; it may paint past it, to every edge.
  final Rect stage;

  /// Seconds since the slide began.
  final double t;
  final SceneInks inks;
  final SceneData data;

  final back = <void Function(Canvas)>[];
  final front = <void Function(Canvas)>[];
  late Cam cam;
  KiraPose? kira;

  /// Sets the camera so [wide] x [tall] world units fit the stage.
  void look(
    V3 at, {
    double wide = 8,
    double tall = 7,
    double turn = 0,
    double pitch = 0.3,
    double distance = 16,
  }) {
    cam = Cam(
      centre: stage.center,
      unit: math.min(stage.width / wide, stage.height / tall),
      look: at,
      turn: turn,
      pitch: pitch,
      distance: distance,
    );
  }

  /// Lit solids painted behind Kira, or in front.
  void solids(void Function(Solids s) draw, {bool front = false}) {
    final s = Solids(cam, shade: inks.shade);
    draw(s);
    (front ? this.front : back).add(s.paint);
  }

  void shadow(V3 at, double radius, {double strength = 0.34, double wide = 1}) {
    back.add(
      (c) => floorShadow(
        c,
        cam,
        at,
        radius,
        inks.shade,
        strength: strength,
        wide: wide,
      ),
    );
  }
}

class StoryStage extends StatelessWidget {
  const StoryStage({
    super.key,
    required this.time,
    required this.data,
    required this.inks,
    required this.stage,
  });

  final ValueListenable<double> time;
  final SceneData data;
  final SceneInks inks;
  final Rect stage;

  @override
  Widget build(BuildContext context) {
    final moods = sceneMoods(data.kind);
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) => ValueListenableBuilder<double>(
          valueListenable: time,
          // Kept across frames: every face Kira makes here, ready to show.
          child: _Faces(moods: moods),
          builder: (context, t, faces) {
            final f = SceneFrame(
              size: box.biggest,
              stage: stage,
              t: math.max(0, t),
              inks: inks,
              data: data,
            );
            buildScene(f);
            final k = f.kira;
            final facing = k != null && f.cam.view(k.pose.az).z > 0.02;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(child: CustomPaint(painter: _Layer(f, false))),
                if (k != null)
                  Positioned(
                    left: 0,
                    top: 0,
                    width: 64 * _q,
                    height: 96 * _q,
                    child: Visibility.maintain(
                      visible: facing,
                      child: Transform(
                        transform: f.cam.front(
                          k.pose,
                          k.k / _q,
                          cx: 32 * _q,
                          cy: (65 + 14) * _q,
                          z: _thick / 2 * k.k,
                        ),
                        child: _FaceNow(
                          index:
                              moods.indexOf(k.mood).clamp(0, 99) * 2 +
                              (_blinks(t) ? 1 : 0),
                          child: faces!,
                        ),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(painter: _Layer(f, true)),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static bool _blinks(double t) {
    final v = (t + 0.4) % 2.7;
    return v > 1.5 && v < 1.62;
  }
}

/// Pixels per drawing unit Kira is laid out at before the camera.
const double _q = 4;

/// How thick Kira's paper is, in drawing units.
const double _thick = 5;

/// Which face shows, without rebuilding them.
class _FaceNow extends InheritedWidget {
  const _FaceNow({required this.index, required super.child});
  final int index;

  @override
  bool updateShouldNotify(_FaceNow old) => old.index != index;
}

class _Faces extends StatelessWidget {
  const _Faces({required this.moods});
  final List<String> moods;

  @override
  Widget build(BuildContext context) {
    final i =
        context.dependOnInheritedWidgetOfExactType<_FaceNow>()?.index ?? 0;
    return IndexedStack(
      index: i,
      sizing: StackFit.expand,
      children: [
        for (final m in moods)
          for (final shut in const [false, true]) KiraFace(mood: m, shut: shut),
      ],
    );
  }
}

class _Layer extends CustomPainter {
  _Layer(this.f, this.front);
  final SceneFrame f;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    if (!front) {
      _ground(canvas, size);
      for (final p in f.back) {
        p(canvas);
      }
      final k = f.kira;
      if (k != null) _paper(canvas, k);
      return;
    }
    final k = f.kira;
    if (k != null) _arms(canvas, k);
    for (final p in f.front) {
      p(canvas);
    }
  }

  /// The slide's colour with a light over the stage and a darker floor.
  void _ground(Canvas canvas, Size size) {
    final i = f.inks, r = Offset.zero & size;
    canvas
      ..drawRect(r, Paint()..color = i.bg)
      ..drawRect(
        r,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              i.shade.withValues(alpha: 0),
              i.shade.withValues(alpha: 0),
              i.shade.withValues(alpha: 0.34),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(r),
      )
      ..drawRect(
        r,
        Paint()
          ..shader = RadialGradient(
            center: Alignment(
              f.stage.center.dx / size.width * 2 - 1,
              f.stage.center.dy / size.height * 2 - 1,
            ),
            radius: 0.72,
            colors: [
              i.paper.withValues(alpha: 0.24),
              i.paper.withValues(alpha: 0),
            ],
          ).createShader(r),
      );
  }

  static final _body = Path()
    ..moveTo(12, 5)
    ..lineTo(52, 5)
    ..quadraticBezierTo(57, 5, 57, 10)
    ..lineTo(57, 65)
    ..lineTo(51.4, 61.4)
    ..lineTo(45.8, 65)
    ..lineTo(40.2, 61.4)
    ..lineTo(34.6, 65)
    ..lineTo(29, 61.4)
    ..lineTo(23.4, 65)
    ..lineTo(17.8, 61.4)
    ..lineTo(12.2, 65)
    ..lineTo(7, 65)
    ..lineTo(7, 10)
    ..quadraticBezierTo(7, 5, 12, 5)
    ..close();

  /// Kira's shadow and the thickness of the paper; the back of it when
  /// Kira is turned away.
  void _paper(Canvas canvas, KiraPose k) {
    final at = k.pose.at, up = math.max(0.0, at.y - k.floor);
    floorShadow(
      canvas,
      f.cam,
      V3(at.x, k.floor + 0.01, at.z),
      k.size * 0.42 * (1 + up * 0.12),
      f.inks.shade,
      strength: 0.5 * k.shadow / (1 + up * 0.9),
      wide: 1.25,
    );
    final facing = f.cam.view(k.pose.az).z > 0.02;
    final edge = Color.lerp(f.inks.line, f.inks.shade, 0.4)!;
    final fill = Paint()..color = edge;
    final line = Paint()
      ..color = edge
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2.2;
    const n = 7;
    for (var i = 0; i < n; i++) {
      final z = (facing ? -1 + 2 * i / n : 1 - 2 * i / n) * _thick / 2 * k.k;
      canvas
        ..save()
        ..transform(f.cam.front(k.pose, k.k, cx: 32, cy: 65, z: z).storage)
        ..drawPath(_body, fill)
        ..drawPath(_body, line)
        ..restore();
    }
    if (facing) return;
    canvas
      ..save()
      ..transform(
        f.cam.front(k.pose, k.k, cx: 32, cy: 65, z: -_thick / 2 * k.k).storage,
      )
      ..drawPath(_body, Paint()..color = f.inks.body)
      ..drawPath(_body, line..color = f.inks.line)
      ..restore();
  }

  void _arms(Canvas canvas, KiraPose k) {
    if (f.cam.view(k.pose.az).z <= 0.02) return;
    final p = Paint()
      ..color = f.inks.line
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.4;
    canvas
      ..save()
      ..transform(
        f.cam.front(k.pose, k.k, cx: 32, cy: 65, z: _thick * 0.5 * k.k).storage,
      );
    for (final (x, s, a) in [(7.0, -1.0, k.left), (57.0, 1.0, k.right)]) {
      const y = 33.0, len = 13.0;
      final hand = Offset(x + s * math.cos(a) * len, y - math.sin(a) * len);
      final mid = Offset(
        x + s * (math.cos(a) * len * 0.5 + math.sin(a) * 2.6),
        y - math.sin(a) * len * 0.5 + math.cos(a) * 2.6,
      );
      if (s > 0 && k.prop != null) {
        paintKiraProp(canvas, k.prop!, hand, a, f.inks);
      }
      canvas
        ..drawPath(
          Path()
            ..moveTo(x, y)
            ..quadraticBezierTo(mid.dx, mid.dy, hand.dx, hand.dy),
          p,
        )
        ..drawCircle(hand, 2.6, Paint()..color = f.inks.line);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Layer old) => true; // one frame, one painter
}
