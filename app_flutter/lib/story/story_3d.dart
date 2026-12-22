/// A small 3D kit for Kira's story, drawn in code with the canvas: a camera,
/// and [Solids], which turns blocks, coins and wedges into lit triangles and
/// paints a whole scene in one call. No package, no image files, no shaders.
///
/// World: x to the right, y up, z towards you; the floor is y = 0.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

@immutable
class V3 {
  const V3(this.x, this.y, this.z);
  static const zero = V3(0, 0, 0);

  final double x, y, z;

  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double k) => V3(x * k, y * k, z * k);

  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);

  V3 get unit {
    final l = math.sqrt(x * x + y * y + z * z);
    return l == 0 ? this : V3(x / l, y / l, z / l);
  }
}

/// Where a thing stands and how it is turned: rolled about z, tipped about
/// x, turned about y, in that order.
class Pose {
  Pose(
    this.at, {
    double turn = 0,
    double tip = 0,
    double roll = 0,
    double scale = 1,
    double? scaleY,
  }) {
    final cy = math.cos(turn), sy = math.sin(turn);
    final cx = math.cos(tip), sx = math.sin(tip);
    final cz = math.cos(roll), sz = math.sin(roll);
    ax = V3(cy * cz + sy * sx * sz, cx * sz, -sy * cz + cy * sx * sz) * scale;
    ay =
        V3(-cy * sz + sy * sx * cz, cx * cz, sy * sz + cy * sx * cz) *
        (scaleY ?? scale);
    az = V3(sy * cx, -sx, cy * cx) * scale;
  }

  final V3 at;

  /// The thing's own axes in the world.
  late final V3 ax, ay, az;

  V3 call(double x, double y, double z) => V3(
    at.x + ax.x * x + ay.x * y + az.x * z,
    at.y + ax.y * x + ay.y * y + az.y * z,
    at.z + ax.z * x + ay.z * y + az.z * z,
  );

  V3 dir(double x, double y, double z) => ax * x + ay * y + az * z;
}

/// Looks at [look] from [distance] away, turned by [turn] and looking down
/// by [pitch]. One world unit at [look] is [unit] pixels.
class Cam {
  Cam({
    required this.centre,
    required this.unit,
    this.look = V3.zero,
    double turn = 0,
    double pitch = 0,
    this.distance = 16,
  }) : _cy = math.cos(turn),
       _sy = math.sin(turn),
       _cp = math.cos(pitch),
       _sp = math.sin(pitch);

  final Offset centre;
  final double unit, distance;
  final V3 look;
  final double _cy, _sy, _cp, _sp;

  /// World direction → camera direction (z towards you).
  V3 view(V3 d) {
    final x = d.x * _cy - d.z * _sy;
    final z = d.x * _sy + d.z * _cy;
    return V3(x, d.y * _cp - z * _sp, d.y * _sp + z * _cp);
  }

  /// How far in front of the camera [p] is.
  double depth(V3 p) => distance - view(p - look).z;

  Offset point(V3 p) {
    final v = view(p - look);
    final s = unit * distance / math.max(0.4, distance - v.z);
    return Offset(centre.dx + v.x * s, centre.dy - v.y * s);
  }

  /// Pixels per world unit at [p].
  double scaleAt(V3 p) => unit * distance / math.max(0.4, depth(p));

  /// Maps a flat drawing (x right, y down, in its own units) onto the plane
  /// at [origin] whose unit steps are [right] and [down].
  Matrix4 plane(V3 origin, V3 right, V3 down) {
    final o = view(origin - look), r = view(right), d = view(down);
    final f = unit * distance;
    // screen = centre + f * (x, -y) / (distance - z)
    final w0 = distance - o.z;
    return Matrix4(
      centre.dx * -r.z + f * r.x,
      centre.dy * -r.z - f * r.y,
      0,
      -r.z, //
      centre.dx * -d.z + f * d.x,
      centre.dy * -d.z - f * d.y,
      0,
      -d.z, //
      0,
      0,
      1,
      0, //
      centre.dx * w0 + f * o.x,
      centre.dy * w0 - f * o.y,
      0,
      w0, //
    );
  }

  /// [plane] for the front of a posed thing, [k] world units per drawing
  /// unit, with the drawing's ([cx], [cy]) on the thing's own (0, 0, [z]).
  Matrix4 front(
    Pose p,
    double k, {
    double cx = 0,
    double cy = 0,
    double z = 0,
  }) {
    final r = p.ax * k, d = p.ay * -k;
    return plane(p(0, 0, z) - r * cx - d * cy, r, d);
  }
}

/// Lit faces, sorted far to near and painted as one batch of triangles.
class Solids {
  Solids(this.cam, {V3 light = const V3(-0.45, 0.85, 0.6), Color? shade})
    : _light = light.unit,
      _shade = shade ?? const Color(0xFF1A1024);

  final Cam cam;
  final V3 _light;

  /// What the dark side leans to.
  final Color _shade;

  final _keys = <double>[];
  final _starts = <int>[];
  var _xy = Float32List(1536);
  var _argb = Int32List(768);

  /// Corners written so far.
  int _n = 0;

  /// While set, every face sorts as one thing at this depth, then by its
  /// own depth inside it.
  double? _group;

  /// Draws a whole thing at one depth, so its faces never mix with a
  /// neighbour's.
  void thing(V3 middle, void Function() draw) {
    final was = _group;
    _group = cam.depth(middle);
    draw();
    _group = was;
  }

  /// A flat face, corners in order round it (anticlockwise from outside).
  /// Faces turned away are left out unless [both].
  void face(
    List<V3> p,
    Color color, {
    bool both = false,
    double light = 0,
    double alpha = 1,
  }) {
    final n0 = (p[1] - p[0]).cross(p[2] - p[0]).unit;
    final s = [for (final q in p) cam.point(q)];
    var area = 0.0;
    for (var i = 0; i < s.length; i++) {
      final a = s[i], b = s[(i + 1) % s.length];
      area += a.dx * b.dy - b.dx * a.dy;
    }
    // Screen y runs down, so anticlockwise in the world is negative here.
    final away = area >= 0;
    if (away && !both) return;
    final n = away ? n0 * -1 : n0;
    var mid = V3.zero;
    for (final q in p) {
      mid += q;
    }
    final depth = cam.depth(mid * (1 / p.length));
    final lit = _light.x * n.x + _light.y * n.y + _light.z * n.z;
    final c = tone(color, 0.34 + 0.72 * math.max(0, lit) + light);
    _add(depth, s, c.withValues(alpha: c.a * alpha).toARGB32());
  }

  /// [color] under [l]: 1 is as it is, less leans to the shade, more to
  /// white.
  Color tone(Color color, double l) => l < 1
      ? Color.lerp(color, _shade, (1 - l) * 0.62)!
      : Color.lerp(color, const Color(0xFFFFFFFF), math.min(1, (l - 1) * 1.6))!;

  void _add(double depth, List<Offset> s, int argb) {
    _key(_group == null ? depth : _group! + (depth - _group!) * 1e-4);
    for (var i = 1; i < s.length - 1; i++) {
      _corner(s[0].dx, s[0].dy, argb);
      _corner(s[i].dx, s[i].dy, argb);
      _corner(s[i + 1].dx, s[i + 1].dy, argb);
    }
  }

  void _key(double k) {
    _keys.add(k);
    _starts.add(_n);
  }

  void _corner(double x, double y, int argb) {
    if (_n == _argb.length) {
      _xy = Float32List(_n * 4)..setAll(0, _xy);
      _argb = Int32List(_n * 2)..setAll(0, _argb);
    }
    _xy[_n * 2] = x;
    _xy[_n * 2 + 1] = y;
    _argb[_n++] = argb;
  }

  void paint(Canvas canvas) {
    if (_n == 0) return;
    final order = List.generate(_keys.length, (i) => i)
      ..sort((a, b) => _keys[b].compareTo(_keys[a]));
    final xy = Float32List(_n * 2), argb = Int32List(_n);
    var o = 0;
    for (final i in order) {
      final from = _starts[i];
      final to = i + 1 < _starts.length ? _starts[i + 1] : _n;
      xy.setRange(o * 2, (o + to - from) * 2, _xy, from * 2);
      argb.setRange(o, o + to - from, _argb, from);
      o += to - from;
    }
    final v = ui.Vertices.raw(ui.VertexMode.triangles, xy, colors: argb);
    canvas.drawVertices(v, BlendMode.dst, Paint());
    v.dispose();
  }

  /// A block with its middle at [p]'s origin; [edge] planes its edges off.
  void block(
    Pose p,
    double w,
    double h,
    double d,
    Color color, {
    double edge = 0,
    Color? top,
    double light = 0,
    double alpha = 1,
  }) => thing(p.at, () {
    final x = w / 2, y = h / 2, z = d / 2, e = edge;
    void quad(List<V3> q, [double more = 0, Color? c]) =>
        face(q, c ?? color, light: light + more, alpha: alpha);
    // Six sides, drawn in by the planed edge.
    final a = x - e, b = y - e, c = z - e;
    quad([p(-a, -b, z), p(a, -b, z), p(a, b, z), p(-a, b, z)]);
    quad([p(a, -b, -z), p(-a, -b, -z), p(-a, b, -z), p(a, b, -z)]);
    quad([p(x, -b, c), p(x, -b, -c), p(x, b, -c), p(x, b, c)]);
    quad([p(-x, -b, -c), p(-x, -b, c), p(-x, b, c), p(-x, b, -c)]);
    quad([p(-a, y, c), p(a, y, c), p(a, y, -c), p(-a, y, -c)], 0, top);
    quad([p(-a, -y, -c), p(a, -y, -c), p(a, -y, c), p(-a, -y, c)]);
    if (e <= 0) return;
    const g = 0.1; // edges catch the light
    // Round the top and the bottom.
    quad([p(-a, b, z), p(a, b, z), p(a, y, c), p(-a, y, c)], g);
    quad([p(a, b, -z), p(-a, b, -z), p(-a, y, -c), p(a, y, -c)], g);
    quad([p(x, b, c), p(x, b, -c), p(a, y, -c), p(a, y, c)], g);
    quad([p(-x, b, -c), p(-x, b, c), p(-a, y, c), p(-a, y, -c)], g);
    quad([p(-a, -y, c), p(a, -y, c), p(a, -b, z), p(-a, -b, z)]);
    quad([p(a, -y, -c), p(-a, -y, -c), p(-a, -b, -z), p(a, -b, -z)]);
    quad([p(a, -y, c), p(a, -y, -c), p(x, -b, -c), p(x, -b, c)]);
    quad([p(-a, -y, -c), p(-a, -y, c), p(-x, -b, c), p(-x, -b, -c)]);
    // Upright edges.
    quad([p(a, -b, z), p(x, -b, c), p(x, b, c), p(a, b, z)], g);
    quad([p(-x, -b, c), p(-a, -b, z), p(-a, b, z), p(-x, b, c)], g);
    quad([p(x, -b, -c), p(a, -b, -z), p(a, b, -z), p(x, b, -c)], g);
    quad([p(-a, -b, -z), p(-x, -b, -c), p(-x, b, -c), p(-a, b, -z)], g);
    // Corners.
    quad([p(a, b, z), p(x, b, c), p(a, y, c)], g);
    quad([p(-x, b, c), p(-a, b, z), p(-a, y, c)], g);
    quad([p(x, b, -c), p(a, b, -z), p(a, y, -c)], g);
    quad([p(-a, b, -z), p(-x, b, -c), p(-a, y, -c)], g);
  });

  static const _ways = [(0.0, 1.0), (1.0, 0.0), (0.0, -1.0), (-1.0, 0.0)];
  late final _toLight = [
    0.34 + 0.72 * math.max(0.0, _light.y),
    for (final (x, z) in _ways)
      0.34 + 0.72 * math.max(0.0, _light.x * x + _light.z * z),
  ];
  final _px = Float64List(12), _py = Float64List(12);

  /// A square block standing on the floor at ([x], [z]), [h] tall. Hundreds
  /// go in a frame (a year of days), so it skips what [block] works out: the
  /// normals are known and it sorts as one piece.
  void tile(
    double x,
    double z,
    double size,
    double h,
    Color color, {
    double light = 0,
  }) {
    final a = size / 2, e = math.min(size * 0.12, h * 0.5), c = a - e;
    final k = cam.unit * cam.distance;
    final lx = cam.look.x, ly = cam.look.y, lz = cam.look.z;
    // Its corners on screen: the foot, the shoulder, the top.
    for (var i = 0; i < 12; i++) {
      final r = i < 8 ? a : c;
      final y =
          (i < 4
              ? 0
              : i < 8
              ? h - e
              : h) -
          ly;
      final (sx, sz) = switch (i & 3) {
        0 => (-1.0, 1.0),
        1 => (1.0, 1.0),
        2 => (1.0, -1.0),
        _ => (-1.0, -1.0),
      };
      final wx = x + sx * r - lx, wz = z + sz * r - lz;
      final vx = wx * cam._cy - wz * cam._sy, v = wx * cam._sy + wz * cam._cy;
      final vy = y * cam._cp - v * cam._sp, vz = y * cam._sp + v * cam._cp;
      final s = k / math.max(0.4, cam.distance - vz);
      _px[i] = cam.centre.dx + vx * s;
      _py[i] = cam.centre.dy - vy * s;
    }
    _key(cam.depth(V3(x, 0, z)));
    void quad(int p, int q, int r, int s, int argb) {
      final area =
          (_px[r] - _px[p]) * (_py[s] - _py[q]) -
          (_px[s] - _px[q]) * (_py[r] - _py[p]);
      if (area >= 0) return;
      _corner(_px[p], _py[p], argb);
      _corner(_px[q], _py[q], argb);
      _corner(_px[r], _py[r], argb);
      _corner(_px[p], _py[p], argb);
      _corner(_px[r], _py[r], argb);
      _corner(_px[s], _py[s], argb);
    }

    for (var i = 0; i < 4; i++) {
      final j = (i + 1) & 3, l = _toLight[i + 1] + light;
      quad(i, j, j + 4, i + 4, tone(color, l).toARGB32());
      quad(i + 4, j + 4, j + 8, i + 8, tone(color, l + 0.16).toARGB32());
    }
    quad(8, 9, 10, 11, tone(color, _toLight[0] + light).toARGB32());
  }

  /// A round slab, faces towards its own ±z: a coin with a raised rim, or a
  /// medal.
  void coin(
    Pose p,
    double r,
    double thick,
    Color color, {
    int sides = 22,
    Color? face_,
    double light = 0,
    double alpha = 1,
    void Function(double z)? emblem,
  }) => thing(p.at, () {
    final z = thick / 2, ri = r * 0.8;
    final cs = [
      for (var i = 0; i < sides; i++)
        (math.cos(i * 2 * math.pi / sides), math.sin(i * 2 * math.pi / sides)),
    ];
    void f(List<V3> q, [double more = 0, Color? c]) =>
        face(q, c ?? color, light: light + more, alpha: alpha);
    for (final s in const [1.0, -1.0]) {
      final ring = [
        for (var i = 0; i < sides; i++)
          p(
            cs[s > 0 ? i : sides - 1 - i].$1 * ri,
            cs[s > 0 ? i : sides - 1 - i].$2 * ri,
            z * s * 0.72,
          ),
      ];
      f(ring, -0.06, face_);
      for (var i = 0; i < sides; i++) {
        final (a, b) = s > 0 ? (i, (i + 1) % sides) : ((i + 1) % sides, i);
        f([
          p(cs[a].$1 * ri, cs[a].$2 * ri, z * s),
          p(cs[a].$1 * r, cs[a].$2 * r, z * s),
          p(cs[b].$1 * r, cs[b].$2 * r, z * s),
          p(cs[b].$1 * ri, cs[b].$2 * ri, z * s),
        ], 0.06);
      }
    }
    for (var i = 0; i < sides; i++) {
      final a = cs[i], b = cs[(i + 1) % sides];
      f([
        p(a.$1 * r, a.$2 * r, -z),
        p(b.$1 * r, b.$2 * r, -z),
        p(b.$1 * r, b.$2 * r, z),
        p(a.$1 * r, a.$2 * r, z),
      ], i.isEven ? 0.05 : -0.05); // a milled edge
    }
    emblem?.call(z);
  });

  /// A slice of a thick ring lying flat, from [from] to [to] (radians, going
  /// round its own y).
  void wedge(
    Pose p,
    double inner,
    double outer,
    double h,
    double from,
    double to,
    Color color, {
    double light = 0,
  }) {
    final span = to - from;
    if (span <= 0.001) return;
    final n = math.max(1, (span / 0.13).ceil());
    V3 at(double a, double r, double y) =>
        p(math.sin(a) * r, y, math.cos(a) * r);
    void f(List<V3> q, [double more = 0]) =>
        face(q, color, light: light + more);
    for (var i = 0; i < n; i++) {
      final a = from + span * i / n, b = from + span * (i + 1) / n;
      final e = h * 0.18, o = outer - e;
      f([at(a, inner, h), at(a, o, h), at(b, o, h), at(b, inner, h)]);
      f([
        at(a, o, h),
        at(a, outer, h - e),
        at(b, outer, h - e),
        at(b, o, h),
      ], 0.14);
      f([
        at(a, outer, 0),
        at(b, outer, 0),
        at(b, outer, h - e),
        at(a, outer, h - e),
      ]);
      f([at(b, inner, 0), at(a, inner, 0), at(a, inner, h), at(b, inner, h)]);
    }
    f([
      at(from, inner, 0),
      at(from, outer, 0),
      at(from, outer, h),
      at(from, inner, h),
    ]);
    f([at(to, outer, 0), at(to, inner, 0), at(to, inner, h), at(to, outer, h)]);
  }

  /// A cut-out standing up: [outline] (star-shaped round its middle) pushed
  /// out [depth] thick.
  void cutout(
    Pose p,
    List<Offset> outline,
    double depth,
    Color color, {
    double light = 0,
    double alpha = 1,
  }) => thing(p.at, () {
    final z = depth / 2, n = outline.length;
    for (var i = 0; i < n; i++) {
      final a = outline[i], b = outline[(i + 1) % n];
      face(
        [p(0, 0, z), p(a.dx, a.dy, z), p(b.dx, b.dy, z)],
        color,
        light: light,
        alpha: alpha,
      );
      face(
        [p(0, 0, -z), p(b.dx, b.dy, -z), p(a.dx, a.dy, -z)],
        color,
        light: light,
        alpha: alpha,
      );
      face(
        [
          p(a.dx, a.dy, -z),
          p(b.dx, b.dy, -z),
          p(b.dx, b.dy, z),
          p(a.dx, a.dy, z),
        ],
        color,
        light: light + 0.05,
        alpha: alpha,
      );
    }
  });
}

/// A five-pointed star's outline.
List<Offset> star3d(double r, {double inner = 0.48}) => [
  for (var i = 0; i < 10; i++)
    Offset(-math.sin(i * math.pi / 5), math.cos(i * math.pi / 5)) *
        (i.isEven ? r : r * inner),
];

/// A soft round shadow on the floor (or at [at]'s height).
void floorShadow(
  Canvas canvas,
  Cam cam,
  V3 at,
  double radius,
  Color color, {
  double strength = 0.3,
  double wide = 1,
}) {
  if (strength <= 0 || radius <= 0) return;
  canvas
    ..save()
    ..transform(
      cam.plane(at, V3(radius * wide, 0, 0), V3(0, 0, radius)).storage,
    )
    ..drawCircle(
      Offset.zero,
      1,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            color.withValues(alpha: strength),
            color.withValues(alpha: strength * 0.55),
            color.withValues(alpha: 0),
          ],
          const [0, 0.55, 1],
        ),
    )
    ..restore();
}

/// 0..1 as [t] goes from [a] to [b], eased.
double seg(double t, double a, double b, [Curve curve = Curves.linear]) =>
    curve.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

double mix(double a, double b, double t) => a + (b - a) * t;

V3 mix3(V3 a, V3 b, double t) => a + (b - a) * t;

/// A steady random number for the [i]th thing, 0..1.
double rnd(int i, [int salt = 0]) {
  var h = (i * 374761393 + salt * 668265263) & 0x7fffffff;
  h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff;
  return ((h ^ (h >> 16)) & 0xffffff) / 0xffffff;
}
