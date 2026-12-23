// Draws the closet's shapes (kira_wear.g.dart) on a canvas, and says where
// the bits on the water and in the sky go: hearts, leaves, rain, a real
// forecast's clouds. The same places are sent to the iPhone's widget, which
// draws them itself, so there is one list for all of them.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'kira_look.dart';
import 'kira_wear.g.dart';

final _paths = <String, Path>{};
final _token = RegExp(r'[MLQCZ]|-?\d+(?:\.\d+)?');

/// A path in absolute M L Q C Z.
Path kiraPath(String d) => _paths[d] ??= _read(d);

Path _read(String d) {
  final path = Path();
  final t = _token.allMatches(d).map((m) => m[0]!).toList();
  var i = 0;
  double n() => double.parse(t[i++]);
  while (i < t.length) {
    switch (t[i++]) {
      case 'M':
        path.moveTo(n(), n());
      case 'L':
        path.lineTo(n(), n());
      case 'Q':
        path.quadraticBezierTo(n(), n(), n(), n());
      case 'C':
        path.cubicTo(n(), n(), n(), n(), n(), n());
      case 'Z':
        path.close();
    }
  }
  return path;
}

Color _tone(int argb, double alpha) {
  final c = Color(argb);
  return alpha >= 1 ? c : c.withValues(alpha: c.a * alpha);
}

void paintKiraShapes(
  Canvas canvas,
  List<KiraShape>? shapes, {
  double alpha = 1,
}) {
  if (shapes == null || alpha <= 0) return;
  for (final (d, fill, line, w) in shapes) {
    final path = kiraPath(d);
    if (fill != 0) canvas.drawPath(path, Paint()..color = _tone(fill, alpha));
    if (line != 0) {
      canvas.drawPath(
        path,
        Paint()
          ..color = _tone(line, alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }
}

/// One bit in the picture. [x] is a share of the picture's width; [y] is in
/// drawing units, from the water's line down (or from the top of the picture
/// when [sky]).
@immutable
class KiraMark {
  const KiraMark(
    this.bit,
    this.x,
    this.y, {
    this.sky = false,
    this.scale = 1,
    this.turn = 0,
    this.alpha = 1,
  });

  final String bit;
  final double x, y, scale, turn, alpha;
  final bool sky;

  List<Object> toJson() => [
    bit, _r(x), _r(y), sky ? 1 : 0, _r(scale), _r(turn), _r(alpha), //
  ];
  static double _r(double v) => (v * 1000).round() / 1000;
}

/// Bits that lie on the water, so they stop where the sand starts.
const kKiraAfloat = {'ripple', 'neonA', 'neonB', 'goldA', 'goldB'};

void paintKiraMarks(
  Canvas canvas,
  List<KiraMark> marks, {
  required double width,
  required double water,
  bool Function(double x, double y)? wet,
}) {
  for (final m in marks) {
    if (kKiraAfloat.contains(m.bit) &&
        !(wet?.call(m.x * width, water + m.y) ?? true)) {
      continue;
    }
    canvas
      ..save()
      ..translate(m.x * width, m.sky ? m.y : water + m.y)
      ..rotate(m.turn)
      ..scale(m.scale);
    paintKiraShapes(canvas, kKiraBits[m.bit], alpha: m.alpha);
    canvas.restore();
  }
}

/// What the sky is doing, from a forecast or from an effect.
enum KiraSky { clear, cloudy, rain, storm, fog, snow }

@immutable
class KiraWeather {
  const KiraWeather(this.sky, {this.night = false});

  final KiraSky sky;
  final bool night;

  static const fine = KiraWeather(KiraSky.clear);

  /// The scene as it always was.
  bool get isFine => sky == KiraSky.clear && !night;

  @override
  bool operator ==(Object other) =>
      other is KiraWeather && other.sky == sky && other.night == night;
  @override
  int get hashCode => Object.hash(sky, night);
}

/// Everything round the boat that isn't the boat: what is behind it, what is
/// in front, and the colour laid over the sky (0 for none).
typedef KiraAir = ({
  int tint,
  bool night,
  List<KiraMark> behind,
  List<KiraMark> front,
});

double _rnd(int i, int salt) {
  final x = math.sin((i + salt) * 127.1 + 311.7) * 43758.5453;
  return x - x.floorToDouble();
}

double _part(double v) => v - v.floorToDouble();

/// Fades in and out over a trip from 0 to 1.
double _inOut(double t) => math.min(1, math.min(t, 1 - t) * 6);

KiraAir kiraAir(
  KiraLook look, {
  double clock = 0,
  KiraWeather weather = KiraWeather.fine,
}) {
  final fx = look['fx'];
  final behind = <KiraMark>[], front = <KiraMark>[];
  var tint = 0;
  final wet =
      weather.sky == KiraSky.rain ||
      weather.sky == KiraSky.storm ||
      (fx == 'fx-rain' && weather.isFine);
  final night = weather.night || fx == 'fx-fireworks';

  void clouds(String bit, int n, double top) {
    for (var i = 0; i < n; i++) {
      final drift = math.sin(clock / 9 + i) * 0.03;
      behind.add(
        KiraMark(
          bit,
          (i + 0.5) / n + (_rnd(i, 5) - 0.5) * 0.1 + drift,
          top + _rnd(i, 11) * 20,
          sky: true,
          scale: 0.9 + _rnd(i, 17) * 0.5,
        ),
      );
    }
  }

  if (night) {
    tint = 0xD91B1F4B;
    for (var i = 0; i < 22; i++) {
      behind.add(
        KiraMark(
          'starlet',
          _rnd(i, 1),
          28 + _rnd(i, 31) * 70,
          sky: true,
          scale: 0.7 + _rnd(i, 71),
          alpha: 0.55 + 0.45 * math.sin(clock * 1.6 + i * 1.7).abs(),
        ),
      );
    }
    if (weather.sky == KiraSky.clear && fx != 'fx-fireworks') {
      behind.add(const KiraMark('moon', 0.8, 54, sky: true));
    }
  }
  switch (weather.sky) {
    case KiraSky.clear:
      if (wet) tint = 0x4D5E7F96;
    case KiraSky.cloudy:
      if (!night) tint = 0x668FA9BA;
      clouds('cloud', 3, 40);
    case KiraSky.rain:
      if (!night) tint = 0x8C6F8CA3;
      clouds('greycloud', 4, 36);
    case KiraSky.storm:
      if (!night) tint = 0xC7475A73;
      clouds('greycloud', 5, 34);
      // Two flashes every few seconds; one stands still.
      final t = _part(clock / 4.5);
      behind.add(
        KiraMark(
          'bolt',
          0.74,
          80,
          sky: true,
          alpha: clock == 0 || t < 0.05 || (t > 0.09 && t < 0.16) ? 1 : 0,
        ),
      );
    case KiraSky.fog:
      if (!night) tint = 0x73A3AEBB;
    case KiraSky.snow:
      if (!night) tint = 0x668FA9BA;
      clouds('greycloud', 3, 36);
      for (var i = 0; i < 34; i++) {
        final t = _part(_rnd(i, 3) + clock * 0.09);
        front.add(
          KiraMark(
            'flake',
            _rnd(i, 31) + math.sin(clock + i) * 0.012,
            24 + t * 200,
            sky: true,
            scale: 0.9 + _rnd(i, 71) * 0.8,
            alpha: _inOut(t),
          ),
        );
      }
  }
  if (wet) {
    final n = weather.sky == KiraSky.storm ? 34 : 24;
    for (var i = 0; i < n; i++) {
      final t = _part(_rnd(i, 31) + clock * 0.95);
      front.add(
        KiraMark(
          'drop',
          _rnd(i, 1) + (1 - t) * 0.05,
          26 + t * 190,
          sky: true,
          alpha: 0.85 * _inOut(t),
        ),
      );
    }
    for (var i = 0; i < 6; i++) {
      final t = _part(_rnd(i, 7) + clock * 0.7);
      front.add(
        KiraMark(
          'ripple',
          0.06 + _rnd(i, 13) * 0.6,
          10 + _rnd(i, 41) * 30,
          scale: 0.4 + t * 0.8,
          alpha: 1 - t,
        ),
      );
    }
  }
  switch (fx) {
    case 'fx-neon':
      for (var row = 0; row < 4; row++) {
        for (var i = 0; i < 5; i++) {
          front.add(
            KiraMark(
              row.isEven ? 'neonA' : 'neonB',
              0.04 + i * 0.23 + (row.isOdd ? 0.09 : 0) +
                  math.sin(clock * 0.7 + row) * 0.015,
              8 + row * 11,
              scale: 0.7 + row * 0.12,
              alpha: 0.65 + 0.35 * math.sin(clock * 2.4 + i + row).abs(),
            ),
          );
        }
      }
    case 'fx-hearts':
      for (var i = 0; i < 9; i++) {
        final t = _part(_rnd(i, 1) + clock * 0.13);
        // Behind Kira, so none crosses its face.
        behind.add(
          KiraMark(
            i.isOdd ? 'heartA' : 'heartB',
            0.05 + (i + _rnd(i, 31) * 0.7) / 10,
            -34 - t * 84,
            scale: 0.8 + _rnd(i, 71) * 0.8,
            turn: math.sin(clock * 1.3 + i) * 0.25,
            alpha: _inOut(t),
          ),
        );
      }
    case 'fx-leaves':
      for (var i = 0; i < 6; i++) {
        behind.add(
          KiraMark(
            'firefly',
            0.08 + _rnd(i, 1) * 0.84,
            60 + _rnd(i, 31) * 70,
            sky: true,
            alpha: 0.35 + 0.65 * math.sin(clock * 1.9 + i * 2).abs(),
          ),
        );
      }
      for (var i = 0; i < 8; i++) {
        final t = _part(_rnd(i, 7) + clock * 0.11);
        front.add(
          KiraMark(
            i.isOdd ? 'leafA' : 'leafB',
            _rnd(i, 13) + math.sin(clock * 0.9 + i) * 0.03,
            30 + t * 160,
            sky: true,
            turn: _rnd(i, 71) * 3 + clock * 0.6,
            alpha: _inOut(t),
          ),
        );
      }
    case 'fx-gold':
      for (var i = 0; i < 22; i++) {
        front.add(
          KiraMark(
            i % 3 == 0 ? 'goldB' : 'goldA',
            0.03 + _rnd(i, 1) * 0.8,
            4 + _rnd(i, 31) * 42,
            scale: 0.6 + _rnd(i, 71) * 0.8,
            alpha: 0.35 + 0.65 * math.sin(clock * 2.2 + i * 1.9).abs(),
          ),
        );
      }
    case 'fx-fireworks':
      for (final (i, bit, x, y) in const [
        (0, 'burstA', 0.18, 66.0),
        (1, 'burstB', 0.78, 70.0),
        (2, 'burstC', 0.5, 52.0),
      ]) {
        final t = clock == 0 ? 0.7 : _part(clock * 0.4 + i * 0.33);
        behind.add(
          KiraMark(
            bit,
            x,
            y,
            sky: true,
            scale: 0.3 + t * 0.8,
            alpha: t < 0.6 ? 1 : (1 - t) / 0.4 * (clock == 0 ? 1.3 : 1),
          ),
        );
      }
  }
  return (tint: tint, night: night, behind: behind, front: front);
}
