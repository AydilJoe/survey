// The picture of Kira in a paper boat (debt_water.dart decides what it
// shows). Drawn in code, no image files. Drawing units are the 360 x 236
// frame of the design; a wider card gets more sea, never a bigger Kira.
//
// One palette, sunset over a blue-green sea, in light, dark and every
// theme: the picture is Kira's own, like a mascot's. The card and the words
// around it follow the theme.
//
// What the person dressed Kira in (kira/kira_look.dart) comes along: the
// boat, its sail, who sits in it, and what floats round it. With a city
// picked, the sky is that city's forecast.
//
// Motion: it plays for a few seconds when it comes on screen, when a number
// moves it and when it is tapped, then rests, so an open tab costs no
// battery. Reduced motion shows the end state, still.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../data/debt_pet.dart' show kPetLevels;
import '../data/debt_water.dart';
import '../kira/kira.dart';
import '../kira/kira_look.dart';
import '../kira/kira_paint.dart';
import '../kira/kira_wear.g.dart';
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

  factory _Sea.of(DebtWaterView v, {bool afloat = false}) => _Sea(
    level: v.level,
    cleared: v.cleared / 100,
    drift: v.drift,
    goals: v.goals,
    mist: v.mist ? 0.92 : 0,
    ashore: v.owes || afloat ? 0 : 1,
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
  const WaterScene({
    super.key,
    required this.view,
    this.height = 196,
    this.look,
    this.weather,
    this.afloat = false,
  });

  /// On the water even when nothing is owed (the closet's card).
  final bool afloat;

  /// Kira's look here (else the person's, through [KiraScope]).
  final KiraLook? look;

  /// The sky here (else the picked city's, through [KiraScope]).
  final KiraWeather? weather;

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
  late _Sea _from = _Sea.of(widget.view, afloat: widget.afloat);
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
    final next = _Sea.of(v, afloat: widget.afloat);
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
    final v = widget.view;
    final look = widget.look ?? KiraScope.lookOf(context);
    final weather = widget.weather ?? KiraScope.weatherOf(context);
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          if (w <= 0) return const SizedBox.shrink();
          final h = math.min(widget.height, w * _unitH / 360);
          final unit = h / _unitH;
          final k = waterKiraFit(v, look);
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
                  child: Theme(
                    data: _kiraTheme,
                    child: Kira(
                      key: Key('debt-water-kira-${v.mood}'),
                      mood: v.mood,
                      width: 64 * k * unit,
                      moment: true,
                      look: look,
                      boat: true,
                    ),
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
                      look: look,
                      weather: weather,
                    );
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(painter: _Back(g, unit)),
                        ),
                        // Every mood's drawing ends at the same foot line, 16
                        // units under Kira's anchor.
                        Positioned(
                          left: (g.kx - 32 * k) * unit,
                          bottom: h - (g.ky + 16 * k - _top) * unit,
                          child: Transform.rotate(
                            angle: g.tilt,
                            alignment: Alignment.bottomCenter,
                            origin: Offset(0, -16 * k * unit),
                            child: kira,
                          ),
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(painter: _Front(g, unit)),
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

/// Kira grows a little with each pet level.
double waterKiraScale(int cleared) {
  var level = 0;
  for (var i = 0; i < kPetLevels.length; i++) {
    if (cleared >= kPetLevels[i]) level = i;
  }
  return 1.22 + level * 0.02;
}

/// The same, but never so big that a hat or a sail leaves the picture when
/// the water is high.
double waterKiraFit(DebtWaterView v, KiraLook look) {
  final k = waterKiraScale(v.cleared);
  if (!look.dressed && look['sail'] == null) return k;
  final room = 240 - v.level * 128 - _top - 6;
  return math.min(k, math.max(0.8, room / (66 - kiraTop(look))));
}

/// The still picture in three layers, back to front, for the home-screen
/// widget (lib/widget/boat_widget.dart), which moves the last two.
enum WaterLayer {
  /// Sky, far sea, beach and mist.
  back,

  /// The paper boat with Kira in it.
  boat,

  /// The water in front.
  water,
}

/// One layer as a PNG, with Kira in [look]. No festive clothes: the picture
/// can stay on a home screen for weeks.
Future<Uint8List> waterLayerPng(
  DebtWaterView v,
  WaterLayer layer, {
  required int width,
  required int height,
  KiraLook look = KiraLook.plain,
}) async {
  final unit = height / _unitH;
  final k = waterKiraFit(v, look);
  final g = _Geo(
    width: width / unit,
    sea: _Sea.of(v),
    clock: 0,
    splash: 0,
    still: false,
    kicking: v.kicking,
    buoys: v.buoys,
    debts: v.state != WaterState.dry,
    k: k,
    centred: true,
    look: look,
  );
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final size = Size(width.toDouble(), height.toDouble());
  switch (layer) {
    case WaterLayer.back:
      _Back(g, unit, boat: false).paint(canvas, size);
    case WaterLayer.water:
      _Front(g, unit, boat: false).paint(canvas, size);
    case WaterLayer.boat:
      // The sleepy "z z" is text, so it would depend on the phone's font:
      // drawn below instead.
      final svg = kiraSvgString(
        v.mood,
        c: DuitfulColors.light,
        dark: false,
        look: look,
        boat: true,
      ).replaceAll(RegExp('<text.*?</text>'), '');
      final box = RegExp(r'viewBox="([^"]+)"').firstMatch(svg)![1]!.split(' ');
      final kira = await vg.loadPicture(
        SvgStringLoader(svg),
        null,
        clipViewbox: false,
      );
      _Back(g, unit, scenery: false).paint(canvas, size);
      canvas
        ..save()
        ..scale(unit)
        ..translate(0, -_top);
      _inKira(canvas, g, () {
        canvas
          ..save()
          ..translate(double.parse(box[0]), double.parse(box[1]))
          ..drawPicture(kira.picture)
          ..restore();
        if (v.mood == 'sleepy' && !look.dressed) {
          for (final (x, y, w, h) in const [
            (52.6, 5.2, 3.8, 4.6),
            (58.5, -1.8, 2.9, 3.6),
          ]) {
            canvas.drawPath(
              Path()
                ..moveTo(x, y)
                ..relativeLineTo(w, 0)
                ..relativeLineTo(-w, h)
                ..relativeLineTo(w, 0),
              _stroke(DuitfulColors.light.muted, 1.3),
            );
          }
        }
      });
      canvas.restore();
      _Front(g, unit, sea: false).paint(canvas, size);
      kira.picture.dispose();
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}

/// Kira's own colours in the picture, whatever the app's theme.
final _kiraTheme = ThemeData(
  brightness: Brightness.light,
  extensions: const [DuitfulColors.light],
);

/// The picture's colours. Fixed on purpose: see the top of the file.
abstract final class _Ink {
  static const skyTop = Color(0xFFFDC3B1);
  static const skyLow = Color(0xFFFFE6C4);
  static const sun = Color(0xFFFF9A66);
  static const cloud = Color(0xFFFFF7EE);
  static const far = Color(0xFF8FD0CF);
  static const back = Color(0xFF55B5BC);
  static const front = Color(0xFF1C8A9F);
  static const foam = Color(0xFFFFFFFF);
  static const sand = Color(0xFFF7DDA4);
  static const sandDeep = Color(0xFFDDB06A);
  static const leaf = Color(0xFF3E9B6B);
  static const wood = Color(0xFF9C6B4A);

  /// Kira's outline, and the boat's, the flag's and the buoys'.
  static const line = Color(0xFFE0567A);
  static const mark = Color(0xFFFFFFFF);
  static const hull = Color(0xFFFFFDF6);
  static const fold = Color(0xFFF6D58C);
  static const track = Color(0xFFCDE3D2);
  static const cleared = Color(0xFF1B7F54);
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
    this.centred = false,
    this.look = KiraLook.plain,
    this.weather = KiraWeather.fine,
  });

  final KiraLook look;
  final KiraWeather weather;

  /// The boat's colours: Kira's own paper boat, or the one picked.
  late final (int, int, int, List<KiraShape>)? hull =
      kKiraHulls[look['hull']?.replaceFirst('hull-', '')];
  late final KiraAir air = kiraAir(
    look,
    clock: still ? 0 : clock,
    weather: weather,
  );

  /// A widget's picture is trimmed at the sides, so Kira sits near its
  /// middle.
  final bool centred;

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

  /// A wide card has its middle further right.
  late final double mid = centred
      ? _mix(width * 0.46 - 112, width * 0.5 - 158, sea.ashore)
      : _wide * 0.35;
  late final double kx = _mix(112, 158, sea.ashore) + mid;

  /// The boat's bottom, in the sand.
  late final double _ground = bed(kx) + 2 - 15.4 * k;

  /// Afloat, lower in the water the deeper it gets.
  late final double _float =
      w +
      k * (3 - _mix(12, 3, ((sea.level - 0.55) / 0.3).clamp(0.0, 1.0))) +
      (still ? 0 : math.sin(clock * _pace) * (1 + sea.level * 2.6));

  /// Paying extra: the boat bobs along faster.
  double get _pace => kicking ? 2.6 : 1.6;

  /// Kira's anchor: the paper's lower edge, inside the boat.
  late final double ky =
      math.min(_ground, _float) -
      splash * 9 * math.sin(clock * 9).abs();

  /// The boat's lean, in radians: it rocks afloat, and tips back when the
  /// debt grows.
  late final double tilt =
      ((_ground - _float) / 6).clamp(0.0, 1.0) *
      (-9 * (-sea.drift / 0.35).clamp(0.0, 1.0) +
          (still ? 0 : math.sin(clock * _pace + 0.8) * (1 + sea.level * 2))) *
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
    ..translate(g.kx, g.ky)
    ..rotate(g.tilt)
    ..scale(g.k)
    ..translate(-32, -66);
  draw();
  canvas.restore();
}

/// The folded paper boat, in Kira's frame. Kira sits behind the near side,
/// which covers the paper's zigzag edge.
abstract final class _Boat {
  static const _y = 63.0, _s = 0.92;
  static double _px(double x) => 32 + x * _s;
  static double _py(double y) => _y + y * _s;

  static final hull = Path()
    ..moveTo(_px(-62), _py(-17))
    ..lineTo(_px(-24), _py(-8))
    ..quadraticBezierTo(_px(0), _py(-4), _px(24), _py(-8))
    ..lineTo(_px(62), _py(-17))
    ..lineTo(_px(38), _py(17))
    ..quadraticBezierTo(_px(36), _py(20), _px(32), _py(20))
    ..lineTo(_px(-32), _py(20))
    ..quadraticBezierTo(_px(-36), _py(20), _px(-38), _py(17))
    ..close();

  /// The far side, seen over the near one.
  static final inside = Path()
    ..moveTo(_px(-62), _py(-17))
    ..quadraticBezierTo(_px(0), _py(-32), _px(62), _py(-17))
    ..quadraticBezierTo(_px(0), _py(-2), _px(-62), _py(-17))
    ..close();

  static final creases = Path()
    ..moveTo(_px(-62), _py(-17))
    ..lineTo(_px(-30), _py(20))
    ..moveTo(_px(62), _py(-17))
    ..lineTo(_px(30), _py(20));

  /// The debt cleared fills this, left to right.
  static final band = Rect.fromLTRB(_px(-52), _py(-4), _px(52), _py(5));

  static final _paper = RRect.fromLTRBR(7, 5, 57, 60, const Radius.circular(5));

  /// The soft light outline round Kira and the boat.
  static void glow(Canvas canvas) {
    final p = _stroke(_fade(_Ink.foam, 0.85), 7)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6);
    canvas
      ..drawRRect(_paper, p)
      ..drawPath(hull, p)
      ..drawPath(inside, p);
  }
}

/// One of Kira's boats on its own, for the closet.
void paintKiraHull(Canvas canvas, (int, int, int, List<KiraShape>) hull) {
  final line = _stroke(Color(hull.$3), 2.4);
  canvas
    ..drawPath(_Boat.inside, _fill(Color(hull.$2)))
    ..drawPath(_Boat.inside, line)
    ..drawPath(_Boat.hull, _fill(Color(hull.$1)));
  paintKiraShapes(canvas, hull.$4);
  canvas.drawPath(_Boat.hull, line);
}

/// Sky, sea and beach behind Kira, with the boat's far side.
class _Back extends CustomPainter {
  _Back(this.g, this.unit, {this.scenery = true, this.boat = true});
  final _Geo g;
  final double unit;

  /// Off for one layer of [waterLayerPng].
  final bool scenery, boat;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(unit)
      ..translate(0, -_top);
    if (scenery) _scenery(canvas);
    if (boat) {
      _inKira(canvas, g, () {
        _Boat.glow(canvas);
        paintKiraShapes(canvas, kKiraWear[g.look['sail']]);
        final h = g.hull;
        canvas
          ..drawPath(
            _Boat.inside,
            _fill(h == null ? _Ink.fold : Color(h.$2)),
          )
          ..drawPath(
            _Boat.inside,
            _stroke(h == null ? _Ink.line : Color(h.$3), 2.4),
          );
        paintKiraShapes(canvas, kKiraWear[g.look['bow']]);
      });
    }
    canvas.restore();
  }

  void _scenery(Canvas canvas) {
    final wide = g.width;
    final frame = Rect.fromLTRB(0, 0, wide, 270);
    canvas.drawRect(
      frame,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_Ink.skyTop, _Ink.skyLow],
        ).createShader(frame),
    );
    final air = g.air;
    final open = g.weather.sky == KiraSky.clear;
    if (!air.night && open) {
      canvas.drawCircle(const Offset(44, 58), 17, _fill(_Ink.sun));
    }
    if (air.tint != 0) canvas.drawRect(frame, _fill(Color(air.tint)));
    final cloudX = wide * 0.42 + math.sin(g.clock / 9) * 26;
    if (open && !air.night) {
      for (final (dx, y, rx, ry) in const [
        (0.0, 54.0, 26.0, 8.0),
        (-10.0, 48.0, 13.0, 10.0),
        (8.0, 47.0, 11.0, 8.0),
      ]) {
        _oval(canvas, cloudX + dx, y, rx, ry, _fill(_Ink.cloud));
      }
    }
    paintKiraMarks(canvas, air.behind, width: wide, water: g.w);

    canvas.drawRect(
      Rect.fromLTRB(0, g.w - 30, wide, 270),
      _fill(_Ink.far),
    );
    final sea = Path()..moveTo(0, 270);
    for (var x = 0.0; x < wide + 12; x += 12) {
      sea.lineTo(x, g.w - 6 + g.amp * 0.8 * math.sin(x / 34 - g.phase));
    }
    sea
      ..lineTo(wide + 12, 270)
      ..close();
    canvas.drawPath(sea, _fill(_Ink.back));

    final edge = Path()..moveTo(0, g.bed(0));
    for (var x = 9.0; x < wide + 9; x += 9) {
      edge.lineTo(x, g.bed(x));
    }
    final sand = Path.from(edge)
      ..lineTo(wide + 9, 270)
      ..lineTo(0, 270)
      ..close();
    canvas
      ..drawPath(sand, _fill(_Ink.sand))
      ..drawPath(edge, _stroke(_Ink.sandDeep, 3));

    final free = g.sea.ashore;
    _palm(canvas, g.shore + 100 + free * (180 + g.mid), g.beach + 1);
    final flag = g.shore + 80 + free * (g.mid - 35);
    if (g.debts) _flag(canvas, flag, g.bed(flag));
    _castle(canvas, g.shore + 122 + free * (120 + g.mid), g.beach + 1);
    _found(canvas);
    _post(canvas);
    _buoys(canvas);
    if (air.night) {
      canvas.drawRect(
        Rect.fromLTRB(0, g.w - 30, wide, 270),
        _fill(const Color(0x591B1F4B)),
      );
    }
    _mist(canvas);
  }

  /// The chest or the hut, at the water's edge.
  void _found(Canvas canvas) {
    final it = g.look['shore'];
    if (it == null) return;
    final x = g.shore + 50 + g.sea.ashore * (g.mid - 14);
    canvas
      ..save()
      ..translate(x, g.bed(x) + 2);
    paintKiraShapes(canvas, kKiraBits[it]);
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
        _stroke(_Ink.wood, 5),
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
      ..drawPath(leaves, _stroke(_Ink.leaf, 6))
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
        _stroke(_Ink.wood, 3),
      )
      ..drawPath(
        Path()
          ..moveTo(1, -36)
          ..cubicTo(8, -39 + f, 14, -33 - f, 22, -36 + f)
          ..lineTo(22, -23 + f)
          ..cubicTo(14, -20 - f, 8, -26 + f, 1, -23)
          ..close(),
        _fill(_Ink.line),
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
        _fill(_Ink.sandDeep),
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
        _fill(_Ink.sandDeep),
      );
    }
    if (goals >= 0.99) {
      canvas
        ..drawLine(
          const Offset(0, -24),
          const Offset(0, -34),
          _stroke(_Ink.cleared, 1),
        )
        ..drawPath(
          Path()..addPolygon(const [
            Offset(0, -34),
            Offset(8, -31),
            Offset(0, -28),
          ], true),
          _fill(_Ink.cleared),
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
      _fill(_Ink.wood),
    );
    for (final y in const [140.0, 170.0, 195.0, 214.0]) {
      canvas.drawLine(Offset(16, y), Offset(24, y), _stroke(_Ink.mark, 2));
    }
  }

  void _buoys(Canvas canvas) {
    final first = g.kx + 76;
    final last = g.shore + (g.look['shore'] == null ? 58 : 22);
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
          _fill(_Ink.line),
        )
        ..drawLine(
          const Offset(-5.2, -3),
          const Offset(5.2, -3),
          _stroke(_Ink.mark, 3)..strokeCap = StrokeCap.butt,
        )
        ..drawCircle(const Offset(0, -12), 3, _fill(_Ink.sun))
        ..restore();
    }
  }

  void _mist(Canvas canvas) {
    final mist = math.max(
      g.sea.mist,
      g.weather.sky == KiraSky.fog ? 0.7 : 0.0,
    );
    if (mist <= 0.01) return;
    final p = _fill(_fade(_Ink.cloud, mist * 0.8));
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

/// The boat's near side with its stripe (filled by the debt cleared), then
/// the water, the current's arrows and the splash over Kira.
class _Front extends CustomPainter {
  _Front(this.g, this.unit, {this.boat = true, this.sea = true});
  final _Geo g;
  final double unit;

  /// Off for one layer of [waterLayerPng].
  final bool boat, sea;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(unit)
      ..translate(0, -_top);
    if (boat) _near(canvas);
    if (sea) {
      _water(canvas);
      paintKiraMarks(
        canvas,
        g.air.front,
        width: g.width,
        water: g.w,
        // A neon line is wide: its far end has to be wet too.
        wet: (x, y) => math.min(g.bed(x + 24), 242) > y + 4,
      );
    }
    canvas.restore();
  }

  void _near(Canvas canvas) {
    _inKira(canvas, g, () {
      final look = g.look, h = g.hull;
      _mate(canvas, look);
      canvas.drawPath(
        _Boat.hull,
        _fill(h == null ? _Ink.hull : Color(h.$1)),
      );
      paintKiraShapes(canvas, h?.$4);
      if (g.debts) {
        final b = _Boat.band;
        canvas
          ..save()
          ..clipPath(_Boat.hull)
          ..drawRect(b, _fill(_Ink.track))
          ..drawRect(
            Rect.fromLTWH(b.left, b.top, b.width * g.sea.cleared, b.height),
            _fill(_Ink.cleared),
          )
          ..restore();
      }
      canvas
        ..drawPath(
          _Boat.creases,
          _stroke(_fade(h == null ? _Ink.line : Color(h.$3), 0.35), 1.8),
        )
        ..drawPath(
          _Boat.hull,
          _stroke(h == null ? _Ink.line : Color(h.$3), 2.4),
        );
      paintKiraShapes(canvas, kKiraWear[look['side']]);
      paintKiraShapes(
        canvas,
        kiraBothHands(look, (kKiraPapers[look.paper] ?? _own).$2),
      );
    });
  }

  static const _own = (0, 0xFFE0567A, <KiraShape>[]);

  /// Whoever came along, on the right rim; on the left when Kira's right
  /// hand is full there.
  void _mate(Canvas canvas, KiraLook look) {
    final mate = kKiraWear[look['mate']];
    if (mate == null) return;
    canvas.save();
    if (kiraMateLeft(look)) {
      canvas
        ..translate(62, 0)
        ..scale(-1, 1);
    }
    paintKiraShapes(canvas, mate);
    canvas.restore();
  }

  void _water(Canvas canvas) {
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
              colors: [_fade(_Ink.front, 0.42), _fade(_Ink.front, 0.78)],
            ).createShader(box),
        )
        ..drawPath(crest, _stroke(_fade(_Ink.foam, 0.75), 2));
    }
    _current(canvas);
    _drops(canvas);
  }

  /// Arrows under the surface, the way the debt is going.
  void _current(Canvas canvas) {
    final drift = g.sea.drift;
    if (drift.abs() <= 0.05) return;
    final d = drift > 0 ? 1.0 : -1.0;
    final span = math.max(60.0, g.shore + 40);
    final p = _stroke(_fade(_Ink.foam, 0.7), 2.4);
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
          g.kx + (i < 3 ? -1 : 1) * (56 + (i % 4) * 9 * p + i * 2),
          g.w - math.sin(p * math.pi) * (26 + i * 7 % 19),
        ),
        2.0 + i % 3,
        _fill(_fade(_Ink.foam, g.splash)),
      );
    }
  }

  @override
  bool shouldRepaint(_Front o) => true;
}
