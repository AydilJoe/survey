/// The scenes of Kira's story, one for each kind of slide, each showing what
/// its figure means:
///
/// - intro: a storybook drops, opens, and Kira pops up out of it.
/// - logged: a block for every day; the days checked in rise.
/// - streak: Kira hops up a stair a day at a time to the flame.
/// - debt, pet: a block of a hundred cubes; Kira knocks off one for every
///   percent cleared.
/// - debt-free: the whole block bursts and Kira leaps out of it.
/// - top: a pie; the top category's slice lifts, with Kira on it.
/// - kept: a jar filled with coins to the share kept.
/// - persona: a card spins round to show who you are.
/// - outro: the road goes on, with Kira hopping along it.
/// - milestone: a medal spins down and lands.
///
/// All of it is a function of the time, so any moment can be drawn alone.
/// Every scene is settled by [kStoryPose].
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'story_3d.dart';
import 'story_facts.dart';
import 'story_scene.dart';
import 'story_sounds.dart';

const _out = Curves.easeOutCubic;
const _inOut = Curves.easeInOutCubic;
const _back = Curves.easeOutBack;

void buildScene(SceneFrame f) => switch (f.data.kind) {
  StorySlideKind.intro => _book(f),
  StorySlideKind.logged => _days(f),
  StorySlideKind.streak => _stair(f),
  StorySlideKind.debt || StorySlideKind.pet => _chip(f),
  StorySlideKind.debtFree => _burst(f),
  StorySlideKind.top => _pie(f),
  StorySlideKind.kept => _jar(f),
  StorySlideKind.persona => _card(f),
  StorySlideKind.outro => _road(f),
  StorySlideKind.milestone => _medal(f),
};

/// Every face Kira makes in a scene, so each is ready before it shows.
List<String> sceneMoods(StorySlideKind k) => switch (k) {
  StorySlideKind.intro ||
  StorySlideKind.logged ||
  StorySlideKind.top => const ['happy', 'proud'],
  StorySlideKind.streak ||
  StorySlideKind.debt ||
  StorySlideKind.pet ||
  StorySlideKind.kept => const ['happy', 'proud'],
  StorySlideKind.debtFree => const ['happy', 'party'],
  StorySlideKind.persona ||
  StorySlideKind.outro ||
  StorySlideKind.milestone => const ['happy', 'party'],
};

/// How much of the figure is up at [t], in step with what the scene shows:
/// the count follows the cubes, the coins, the steps.
double sceneProgress(SceneData d, double t) => switch (d.kind) {
  StorySlideKind.logged => seg(t, 0.5, 2.3, _inOut),
  StorySlideKind.streak => _climb(d, t).$1,
  StorySlideKind.debt || StorySlideKind.pet => _knocked(d.count, t),
  StorySlideKind.kept => seg(t, 0.75, 2.6),
  _ => seg(t, 0.4, 1.6, _out),
};

/// The one big moment of a scene, in seconds: Kira lands, the last knock,
/// the burst, the card facing you. What marks it (a tap you can feel, a
/// sound) hangs on this; see `_landing` in story_page.dart.
double sceneLanding(StorySlideKind k) => switch (k) {
  StorySlideKind.intro => 1.3,
  StorySlideKind.logged => 2.6,
  StorySlideKind.streak => 2.8,
  StorySlideKind.debt || StorySlideKind.pet => _hits.last,
  StorySlideKind.debtFree => 1.0,
  StorySlideKind.top => 2.25,
  StorySlideKind.kept => 2.6,
  StorySlideKind.persona => 1.75,
  StorySlideKind.outro => 1.2,
  StorySlideKind.milestone => 1.3,
};

/// Smaller knocks on the way there, felt only lightly.
List<double> sceneBeats(StorySlideKind k) => switch (k) {
  StorySlideKind.intro => const [0.42],
  StorySlideKind.debt ||
  StorySlideKind.pet => _hits.sublist(0, _hits.length - 1),
  _ => const [],
};

/// What can be heard in a scene, and when: the coins as they land, the cubes
/// as they crack off, each hop on the stair. Worked out from the numbers
/// that move the scene, so what is heard is what is seen. The book and the
/// burst have only Kira's own sound (sounds.dart).
List<SceneCue> sceneCues(SceneData d) => switch (d.kind) {
  StorySlideKind.intro || StorySlideKind.debtFree => const [],
  StorySlideKind.logged => _daysCues(d),
  StorySlideKind.streak => _stairCues(d),
  StorySlideKind.debt || StorySlideKind.pet => _chipCues(d),
  // The ring sweeps round, the slice pops out, Kira lands on it.
  StorySlideKind.top => const [
    SceneCue(0.12, 'whoosh', gain: 0.5),
    SceneCue(1.5, 'pop', gain: 0.6),
    SceneCue(2.25, 'pat', gain: 0.8),
    SceneCue(3.4, 'pat', gain: 0.35, pitch: 1.1),
  ],
  StorySlideKind.kept => _jarCues(d),
  StorySlideKind.persona => _cardCues(),
  StorySlideKind.outro => _roadCues(),
  StorySlideKind.milestone => _medalCues(),
};

/// Five notes to the octave, so any run of them is in tune.
double _note(int k) =>
    math.pow(2, (k ~/ 5) + const [0, 2, 4, 7, 9][k % 5] / 12).toDouble();

/// Keeps the cues at least [gap] apart, for when many things move at once.
List<SceneCue> _thin(List<SceneCue> cues, double gap) {
  cues.sort((a, b) => a.at.compareTo(b.at));
  final out = <SceneCue>[];
  for (final c in cues) {
    if (out.isEmpty || c.at - out.last.at >= gap) out.add(c);
  }
  return out;
}

/// A note for every day that rises, climbing with them; then Kira lands.
List<SceneCue> _daysCues(SceneData d) {
  final marks = _marks(d), n = marks.length;
  return [
    ..._thin([
      for (var k = 0; k < n; k++)
        if (marks[k])
          SceneCue(
            _dayUp(k, n) + 0.06,
            'tok',
            gain: 0.42 + rnd(k, 11) * 0.12,
            pitch: _note(k * 11 ~/ n),
            pan: (k / n - 0.5) * 0.7,
          ),
    ], 0.052),
    const SceneCue(2.6, 'pat', gain: 0.8),
    const SceneCue(3.45, 'pat', gain: 0.35, pitch: 1.1),
  ];
}

/// Each landing on the stair a note higher than the last, then the flame.
List<SceneCue> _stairCues(SceneData d) {
  final steps = math.min(d.count, 13) - 1;
  return [
    for (var k = 0; k < steps; k++)
      SceneCue(
        // [_climb]: a hop is four fifths of a step.
        0.45 + 2.3 * _undo(Curves.easeOutSine, (k + 0.8) / steps),
        'tok',
        gain: 0.62,
        pitch: _note(k),
        pan: k.isEven ? -0.2 : 0.2,
      ),
    const SceneCue(2.72, 'flame', gain: 0.42, pan: 0.2),
    const SceneCue(3.4, 'pat', gain: 0.5),
  ];
}

/// The block drops in, three knocks, and every cube that cracks off, some
/// heard again as they bounce on the floor.
List<SceneCue> _chipCues(SceneData d) {
  final n = d.count.clamp(0, 100);
  // Many together are each a little softer.
  final soft = 1 / math.sqrt(math.max(1, n / 24));
  SceneCue clack(int j, double at, double gain) {
    final k = _order[j];
    return SceneCue(
      at,
      'clack${1 + (rnd(k, 12) * 2.99).floor()}',
      gain: gain * (0.7 + rnd(k, 13) * 0.6),
      pitch: 0.86 + rnd(k, 14) * 0.42,
      pan: rnd(k, 15) * 1.2 - 0.5,
    );
  }

  return [
    const SceneCue(0.36, 'thud', gain: 0.6),
    for (final (k, h) in _hits.indexed)
      SceneCue(h, 'knock', gain: 0.7 + k * 0.08, pitch: 1 - k * 0.05),
    ..._thin([
      for (var j = 0; j < n; j++) clack(j, _flies(j, n) + 0.03, 0.5 * soft),
    ], 0.018),
    ..._thin([
      for (var j = 0; j < n; j++)
        // The numbers in [_fly].
        clack(
          j,
          _flies(j, n) +
              _floorHit(2.6 + rnd(_order[j], 4) * 3.4, _cubeAt(_order[j]).y),
          0.24 * soft,
        ),
    ], 0.03),
    const SceneCue(3.0, 'pat', gain: 0.55),
  ];
}

/// A clink for every coin, never the same one twice running and each a
/// little different, climbing as the jar fills. The first ones ring on the
/// glass.
List<SceneCue> _jarCues(SceneData d) {
  final n = _coins(d);
  final soft = 1 / math.sqrt(math.max(1, n / 16));
  var last = -1;
  final out = <SceneCue>[const SceneCue(0.32, 'glass', gain: 0.35, pan: 0.2)];
  for (var k = 0; k < n; k++) {
    var one = (rnd(k, 16) * 4.99).floor();
    if (one == last) one = (one + 1 + (rnd(k, 17) * 3.99).floor()) % 5;
    last = one;
    final end = k == n - 1;
    final at = _coinLands(k, n);
    final pan = 0.2 + (rnd(k, 6) - 0.5) * 0.7;
    out.add(
      SceneCue(
        at,
        'coin${one + 1}',
        gain: end ? 0.8 : (0.55 + rnd(k, 18) * 0.3) * soft,
        pitch: 0.9 + 0.22 * k / n + (rnd(k, 19) - 0.5) * 0.07,
        pan: pan,
      ),
    );
    if (k < _jarPer) {
      out.add(
        SceneCue(at, 'glass', gain: 0.28, pitch: 1.1 + k * 0.06, pan: pan),
      );
    }
    // Its little bounce.
    if (k.isEven && !end) {
      out.add(
        SceneCue(
          at + 0.26,
          'coin${last + 1}',
          gain: 0.14 * soft,
          pitch: 1.15,
          pan: pan,
        ),
      );
    }
  }
  return out..add(const SceneCue(3.25, 'pat', gain: 0.55, pan: -0.3));
}

/// A flick each time the card's edge goes by, slowing, and a shimmer as it
/// faces you.
List<SceneCue> _cardCues() => [
  for (var k = 0; k < 5; k++)
    SceneCue(
      // Its middle is a tenth of a second in.
      math.max(0, 0.05 + 1.7 * _undo(_out, (k + 0.5) / 5) - 0.1),
      'fwip',
      gain: 0.36 - k * 0.03,
      pitch: 1.15 - k * 0.07,
      pan: k.isEven ? 0.35 : -0.35,
    ),
  const SceneCue(1.66, 'shimmer', gain: 0.55),
  const SceneCue(2.45, 'pat', gain: 0.55),
];

/// Kira's steps along the road, nearer and nearer, to a walking tune.
List<SceneCue> _roadCues() => [
  for (var k = 0; k < 9; k++) ...[
    SceneCue(
      (k + 0.72) / 1.75,
      'pat',
      gain: 0.65 * mix(0.3, 1, seg(k / 1.75, 0, 1.2)) * seg(k.toDouble(), 9, 5),
      pitch: k.isEven ? 1 : 1.12,
      pan: k.isEven ? 0.15 : -0.15,
    ),
    SceneCue(
      (k + 0.72) / 1.75,
      'tok',
      gain: 0.5 * mix(0.3, 1, seg(k / 1.75, 0, 1.2)) * seg(k.toDouble(), 9, 5),
      pitch: _note(const [0, 2, 3, 2, 4, 3, 5, 5, 5][k]),
    ),
  ],
];

/// The medal flutters down and rings as it lands.
List<SceneCue> _medalCues() => [
  for (var k = 0; k < 5; k++)
    SceneCue(
      // Every other half turn; it turns seven times, slowing.
      math.max(0, 0.1 + 1.9 * _undo(_out, (k + 0.5) / 7) - 0.1),
      'fwip',
      gain: 0.3,
      pitch: 1.2 - k * 0.06,
      pan: 0.25,
    ),
  const SceneCue(1.3, 'ring', gain: 0.6, pan: 0.15),
  const SceneCue(1.3, 'coin1', gain: 0.4, pitch: 0.8, pan: 0.15),
  const SceneCue(2.0, 'pat', gain: 0.6, pan: -0.25),
];

/// Up and down again over [a]..[b], [h] high.
double _hop(double t, double a, double b, double h) {
  final u = (t - a) / (b - a);
  return u <= 0 || u >= 1 ? 0 : 4 * h * u * (1 - u);
}

/// A squash that rings out after a landing at [at]: under 1 is flat. It
/// takes two or three frames to go down, so it never snaps.
double _land(double t, double at, [double by = 0.2]) {
  final u = t - at;
  if (u < 0 || u > 0.7) return 1;
  return 1 - by * seg(u, 0, 0.045) * math.exp(-6 * u) * math.cos(u * 22);
}

/// Kira standing at [at] (the paper's lower edge), squashed by [sq].
KiraPose _kira(
  V3 at, {
  double turn = 0,
  double tip = 0,
  double roll = 0,
  double sq = 1,
  double size = 2.5,
  String mood = 'happy',
  double left = -0.8,
  double right = -0.8,
  double floor = 0,
  double shadow = 1,
  String? prop,
}) => KiraPose(
  Pose(
    at,
    turn: turn,
    tip: tip,
    roll: roll,
    scale: 1 / math.sqrt(math.max(0.3, sq)),
    scaleY: sq,
  ),
  size: size,
  mood: mood,
  left: left,
  right: right,
  floor: floor,
  shadow: shadow,
  prop: prop,
);

/// Paper bits tumbling down from above, for ever, from [from] on.
void _confetti(
  SceneFrame f,
  double from, {
  int n = 46,
  double wide = 9,
  double high = 9,
  bool front = true,
}) {
  if (f.inks.calm) return;
  final i = f.inks, t = f.t - from;
  if (t <= 0) return;
  f.solids((s) {
    for (var k = 0; k < n; k++) {
      final speed = 1.3 + rnd(k, 1) * 1.1;
      final start = rnd(k, 2) * 2.4;
      final gone = t - start;
      if (gone < 0) continue;
      final fall = (gone * speed) % (high + 2);
      final y = high - fall;
      final a = t * (1.6 + rnd(k, 3) * 2.4) + k;
      final p = Pose(
        V3(
          (rnd(k, 4) - 0.5) * wide + math.sin(t * 1.3 + k) * 0.4,
          y,
          (rnd(k, 5) - 0.45) * 5,
        ),
        turn: a,
        tip: a * 0.8,
      );
      const w = 0.13, h = 0.2;
      s.face(
        [p(-w, -h, 0), p(w, -h, 0), p(w, h, 0), p(-w, h, 0)],
        [i.a, i.paper, i.gold, i.b][k % 4],
        both: true,
        light: 0.15,
        // Fades in under the words, never across them.
        alpha:
            seg(y, 0, 1) *
            seg(f.cam.point(p.at).dy, f.stage.top - 6, f.stage.top + 46),
      );
    }
  }, front: front);
}

/// A flat drawing standing in the world.
void _cutout(
  SceneFrame f,
  V3 at,
  V3 right,
  V3 down,
  void Function(Canvas c) draw, {
  bool front = false,
}) {
  final m = f.cam.plane(at, right, down).storage;
  (front ? f.front : f.back).add((c) {
    c
      ..save()
      ..transform(m);
    draw(c);
    c.restore();
  });
}

Paint _p(Color c) => Paint()..color = c;

// Intro ----------------------------------------------------------------

void _book(SceneFrame f) {
  final t = f.t, i = f.inks;
  f.look(
    const V3(0, 1.9, 0),
    wide: 6.7,
    tall: 5.9,
    turn: mix(-0.5, 0, seg(t, 0, 1.8, _inOut)) + math.sin(t * 0.7) * 0.1,
    pitch: mix(0.75, 0.42, seg(t, 0.4, 1.8, _inOut)),
  );
  // Drops in, shut, then opens about its spine.
  final drop = seg(t, 0, 0.42, Curves.easeInQuad);
  final y = mix(7, 0, drop);
  final open = seg(t, 0.55, 1.35, _inOut);
  final bounce = (1 - _land(t, 0.42, 0.5)).abs() * 0.4;
  const w = 2.9, d = 3.7, thick = 0.16;
  // While shut the book sits over its own middle.
  final x = mix(-w / 2, 0, open);
  final up = y + bounce;
  f.shadow(
    V3(x + w / 2 * (1 - open), 0, 0),
    mix(2, 3.6, open),
    strength: 0.42 * drop,
    wide: 1.15,
  );
  final leaf = Color.lerp(i.paper, i.gold, 0.12)!;
  f.solids((s) {
    // The back cover and its block of pages, on the right.
    s.block(
      Pose(V3(x + w / 2, up + thick / 2, 0)),
      w,
      thick,
      d,
      i.a,
      edge: 0.05,
    );
    s.block(
      Pose(V3(x + w / 2 - 0.06, up + thick + 0.13, 0)),
      w - 0.22,
      0.26,
      d - 0.26,
      leaf,
    );
  });
  f.solids((s) {
    // The front cover swings over to the left with its half of the pages.
    final a = open * math.pi;
    Pose swing(double along, double lift, double angle) => Pose(
      V3(
        x + math.cos(angle) * along - math.sin(angle) * lift,
        up +
            0.3 * (1 - open) +
            math.sin(angle) * along +
            math.cos(angle) * lift,
        0,
      ),
      roll: angle,
    );
    if (open < 1) {
      s.block(swing(w / 2, 0.1, a), w, thick, d, i.a, edge: 0.05);
    } else {
      s.block(Pose(V3(x - w / 2, thick / 2, 0)), w, thick, d, i.a, edge: 0.05);
    }
    final b = seg(t, 0.62, 1.45, _inOut) * math.pi;
    if (b > 0.02) {
      final flat = b >= math.pi - 0.001;
      s.block(
        flat
            ? Pose(V3(x - w / 2 + 0.06, thick + 0.13, 0))
            : swing(w / 2 - 0.06, -0.13, b),
        w - 0.22,
        0.26,
        d - 0.26,
        leaf,
      );
    }
  });
  // Loose leaves flutter over after it.
  f.solids((s) {
    for (var k = 0; k < 4; k++) {
      final a = seg(t, 0.75 + k * 0.13, 1.4 + k * 0.17, _inOut) * math.pi;
      if (a <= 0.02 || a >= math.pi - 0.02) continue;
      V3 at(double u, double z) {
        final bend = math.sin(a) * 0.5 * u * u;
        final c = a - bend;
        return V3(
          x + math.cos(c) * u * (w - 0.3),
          0.44 + math.sin(c) * u * (w - 0.3),
          z,
        );
      }

      const n = 6, z = 1.7;
      for (var j = 0; j < n; j++) {
        s.face(
          [
            at(j / n, z),
            at((j + 1) / n, z),
            at((j + 1) / n, -z),
            at(j / n, -z),
          ],
          leaf,
          both: true,
          light: 0.1,
        );
      }
    }
  });

  // What pops up: hills at the back, a sun and stars, then Kira.
  double rise(double at) => seg(t, at, at + 0.6, _back);
  void stand(double z, double at, Color c, Path path) {
    final r = rise(at);
    if (r <= 0) return;
    final lean = (1 - r) * math.pi / 2;
    _cutout(
      f,
      V3(0, 0.44, z),
      const V3(1, 0, 0),
      V3(0, -math.cos(lean), math.sin(lean)),
      (canvas) => canvas
        ..drawPath(
          path.shift(const Offset(0.05, 0.05)),
          _p(i.shade.withValues(alpha: 0.35)),
        )
        ..drawPath(path, _p(c)),
    );
  }

  stand(
    -1.35,
    1.2,
    i.gold,
    Path()..addOval(
      Rect.fromCircle(
        center: Offset(1.35, -2.1 + math.sin(t * 0.9) * 0.05),
        radius: 0.62,
      ),
    ),
  );
  stand(
    -1.2,
    1.05,
    Color.lerp(i.b, i.shade, 0.18)!,
    Path()
      ..moveTo(-2.6, 0)
      ..quadraticBezierTo(-1.7, -2.5, -0.7, -1.1)
      ..quadraticBezierTo(0.1, -2.1, 1.1, -0.9)
      ..quadraticBezierTo(1.9, -1.7, 2.6, 0)
      ..close(),
  );
  stand(
    -0.75,
    1.15,
    i.b,
    Path()
      ..moveTo(-2.5, 0)
      ..quadraticBezierTo(-1.9, -1.1, -1.1, -0.7)
      ..quadraticBezierTo(0, -1.3, 1.0, -0.6)
      ..quadraticBezierTo(1.9, -1.2, 2.5, 0)
      ..close(),
  );

  final pop = seg(t, 1.25, 1.85, _back);
  if (pop > 0) {
    final wave = seg(t, 1.8, 2.1);
    f.kira = _kira(
      V3(0, 0.45 + _hop(t, 1.3, 2.0, 1.1), 0.35),
      tip: -(1 - math.min(1, pop)) * 1.4,
      turn: math.sin(t * 0.9) * 0.2,
      sq: mix(0.4, 1, math.min(1, pop)) * _land(t, 2.0),
      size: 2.5,
      mood: t < 2 ? 'happy' : 'proud',
      left: 0.5 - 1.2 * seg(t, 2, 2.4, _inOut),
      right: mix(-0.8, 0.95 + math.sin(t * 9) * 0.35, wave),
      floor: 0.44,
    );
  }
  // Stars fly up out of the fold and hang there, turning.
  f.solids((s) {
    const spots = [
      (-2.5, 3.1, -0.3), (2.75, 3.0, 0.2), (-1.5, 4.25, -0.6), //
      (0.5, 4.55, -0.9), (2.1, 4.2, -0.4), (-3.0, 1.7, 0.6),
    ];
    for (var k = 0; k < spots.length; k++) {
      final u = seg(t, 1.35 + k * 0.07, 2.2 + k * 0.09, _back);
      if (u <= 0) continue;
      final (sx, sy, sz) = spots[k];
      s.cutout(
        Pose(
          V3(sx * u, mix(0.6, sy + math.sin(t * 1.5 + k) * 0.12, u), sz),
          turn: t * 1.1 + k,
          roll: math.sin(t + k) * 0.2,
          scale: math.max(0.01, u),
        ),
        star3d(k.isEven ? 0.34 : 0.24),
        0.14,
        k.isEven ? i.gold : i.paper,
        light: 0.1,
      );
    }
  }, front: true);
}

// Days checked in --------------------------------------------------------

void _days(SceneFrame f) {
  final t = f.t, i = f.inks, d = f.data;
  final marks = _marks(d);
  final n = marks.length;
  // A month in weeks; a year three weeks to a row, so it stays a slab.
  final first = DateTime.tryParse('${d.start ?? ''}T00:00:00Z');
  final cols = n <= 31 ? 7 : 21;
  // A month sits on its weekdays, Monday first.
  final lead = n <= 31 && first != null ? first.weekday - 1 : 0;
  final rows = ((n + lead) / cols).ceil();
  final step = math.min(6.2 / cols, 6.2 / rows);
  final size = step * 0.86;
  f.look(
    V3(n <= 31 ? -0.45 : 0, 0.55, 0),
    wide: n <= 31 ? 9.4 : 8.4,
    tall: 6.7,
    turn: mix(0.05, 0.62, seg(t, 0.2, 2.6, _inOut)) + math.sin(t * 0.5) * 0.05,
    pitch: mix(1.35, 0.66, seg(t, 0.2, 2.4, _inOut)),
    distance: 14,
  );
  final w = cols * step, h = rows * step;
  f.shadow(const V3(0, -0.3, 0), math.max(w, h) * 0.82, strength: 0.5);
  // The first day is at the back on the left, today at the front.
  V3 spot(int k) => V3(
    ((k + lead) % cols + 0.5) * step - w / 2,
    0,
    ((k + lead) ~/ cols + 0.5) * step - h / 2,
  );
  final tall = n <= 31 ? 0.55 : 0.5;
  // Every other month of a year in a second colour.
  final tint = Color.lerp(i.paper, i.b, 0.5)!;
  Color lit(int k) =>
      n > 31 && first != null && first.add(Duration(days: k)).month.isEven
      ? tint
      : i.paper;
  final low = Color.lerp(i.bg, i.shade, 0.42)!;
  // The days go up in order, the way the figure counts.
  double up(int k) {
    final at = _dayUp(k, n);
    return seg(t, at - 0.05, at + 0.5, _back);
  }

  f.solids((s) {
    s.block(
      Pose(const V3(0, -0.16, 0)),
      w + 0.34,
      0.3,
      h + 0.34,
      Color.lerp(i.bg, i.shade, 0.2)!,
      edge: 0.07,
    );
  });
  f.solids((s) {
    for (var k = 0; k < n; k++) {
      final on = marks[k], u = on ? up(k) : 0.0;
      final p = spot(k);
      // A slow ripple runs through the risen days.
      final wave = on && t > 2.2
          ? math.pow(math.max(0, math.sin(t * 1.7 - (p.x - p.z) * 0.8)), 6) *
                0.14 *
                seg(t, 2.4, 3.2)
          : 0.0;
      s.tile(
        p.x,
        p.z,
        size,
        mix(0.05, tall, u) + wave,
        on ? Color.lerp(low, lit(k), math.min(1, u))! : low,
        light: on ? (u > 0 && u < 1 ? 0.25 : 0.04) + wave : -0.05,
      );
    }
  });
  // Kira drops onto the last day in.
  var last = marks.lastIndexOf(true);
  if (last < 0) last = n - 1;
  final drop = seg(t, 2.15, 2.6, Curves.easeInQuad);
  if (drop > 0) {
    final p = spot(last), top = marks[last] ? tall : 0.05;
    f.kira = _kira(
      V3(p.x, top + mix(2.4, 0, drop) + _hop(t, 3.0, 3.45, 0.55), p.z),
      turn: 0.5,
      sq: _land(t, 2.6, 0.3) * _land(t, 3.45),
      // Pops into the air over the day, then lands on it.
      size: (n <= 31 ? 1.9 : 2.2) * mix(0.15, 1, seg(drop, 0, 0.3, _out)),
      mood: t > 2.75 ? 'proud' : 'happy',
      left: mix(-0.6, 0.9, seg(t, 2.6, 2.9, _back)),
      right: mix(-0.6, 1.0 + math.sin(t * 7) * 0.15, seg(t, 2.6, 2.9, _back)),
      floor: top,
      shadow: drop,
    );
  }
}

/// Each day of the period: checked in or not.
List<bool> _marks(SceneData d) =>
    d.marks ??
    [for (var k = 0; k < math.max(d.total ?? d.count, 1); k++) k < d.count];

/// When the [k]th day of [n] starts to rise.
double _dayUp(int k, int n) => 0.5 + 1.8 * _undo(_inOut, (k + 1) / n);

/// Where a rising [curve] reaches [v].
double _undo(Curve curve, double v) {
  var a = 0.0, b = 1.0;
  for (var k = 0; k < 14; k++) {
    final m = (a + b) / 2;
    if (curve.transform(m) < v) {
      a = m;
    } else {
      b = m;
    }
  }
  return (a + b) / 2;
}

// Longest streak ---------------------------------------------------------

/// The share of the streak climbed at [t], and Kira's place on the stair in
/// steps (whole on a step, between them in a hop).
(double, double) _climb(SceneData d, double t) {
  final steps = math.min(d.count, 13) - 1;
  if (steps <= 0) return (seg(t, 0.4, 1), 0);
  // Quick at first, slower to the top.
  final at = seg(t, 0.45, 2.75, Curves.easeOutSine) * steps;
  return ((at + 1) / (steps + 1), at);
}

void _stair(SceneFrame f) {
  final t = f.t, i = f.inks;
  final steps = math.max(1, math.min(f.data.count, 13));
  final (_, at) = _climb(f.data, t);
  final on = at.floor(), part = at - on;
  final inHop = part > 0 && at < steps - 1;
  // Hops: up quickly, then a beat on the step.
  final go = Curves.easeInOut.transform((part / 0.8).clamp(0.0, 1.0));
  final place = on + (inHop ? go : 0.0);
  const rise = 0.46, round = 0.5, radius = 2.3;
  final height = place * rise;
  // The stair turns so Kira always comes round to the front.
  final spin = -place * round - 0.12 + math.sin(t * 0.6) * 0.06;
  // At the top the camera steps back to show the whole climb.
  final whole = seg(t, 2.8, 3.7, _inOut) * math.min(1, (steps - 1) / 8);
  f.look(
    V3(0, height + mix(0.5, -1.35, whole), 0),
    wide: mix(7.4, 8.2, whole),
    tall: mix(6.6, 9.2, whole),
    pitch: mix(0.5, 0.42, whole),
    distance: 14,
  );
  V3 spot(double k, [double r = radius]) {
    final a = k * round + spin;
    return V3(math.sin(a) * r, 0, math.cos(a) * r);
  }

  // A soft light down the middle, so the drop below reads as depth.
  f.shadow(V3(0, height - 3.4, 0), 4.2, strength: 0.4);
  f.solids((s) {
    final from = math.max(-6, (place - 13).floor());
    for (var k = from; k < steps; k++) {
      final done = seg(place, k - 0.25, k + 0.02);
      final ahead = k - place;
      final show = ahead > 0
          ? seg(ahead, 5.5, 3)
          : seg(-ahead, mix(6.5, 11, whole), mix(3, 7.5, whole));
      if (show <= 0) continue;
      final p = spot(k.toDouble());
      final sink = k == on && part < 0.3 && place > 0
          ? math.sin(part / 0.3 * math.pi) * 0.07
          : 0.0;
      final grow = seg(
        t,
        0.02 + (k - from) * 0.02,
        0.4 + (k - from) * 0.02,
        _back,
      );
      s.block(
        Pose(
          V3(p.x, k * rise - 0.24 - sink - (1 - grow) * 1.6, p.z),
          turn: k * round + spin,
        ),
        1.3,
        0.42,
        1.7,
        Color.lerp(
          Color.lerp(i.bg, i.paper, 0.22)!,
          k == steps - 1 ? i.gold : i.paper,
          done,
        )!,
        edge: 0.07,
        light: 0.02,
        alpha: show * math.min(1, grow),
      );
    }
  });
  final top = at >= steps - 1 - 0.001 && t > 0.6;
  final k = spot(place);
  final late = seg(t, 2.8, 3.2, _back);
  // The flame lights at the top.
  if (top || t > 2.7) {
    final p = spot(steps - 0.1, radius - 0.1);
    _flame(
      f,
      V3(p.x + 0.35, (steps - 1) * rise + 0.05, p.z - 0.25),
      seg(t, 2.72, 3.25, _back) * 1.25,
    );
  }
  f.kira = _kira(
    V3(
      k.x - 0.12 * late,
      height + (inHop ? 4 * 0.55 * go * (1 - go) : 0) + _hop(t, 3.0, 3.4, 0.4),
      k.z,
    ),
    turn: 0.25 * (1 - late),
    roll: inHop ? -0.1 * math.sin(go * math.pi) : 0,
    sq: inHop
        ? 1 + 0.12 * math.sin(go * math.pi)
        : t < 2.8
        ? 0.9 + 0.1 * math.min(1, (part - 0.8).abs() / 0.2)
        : _land(t, 3.4),
    size: 1.9,
    mood: top ? 'proud' : 'happy',
    left: inHop ? 0.5 : mix(-0.5, 0.9, late),
    right: inHop ? 0.5 : mix(-0.5, 0.75, late),
    floor: (place.round()) * rise,
  );
}

/// A flame standing at [at], [k] world units tall-ish.
void _flame(SceneFrame f, V3 at, double k, {bool front = false}) {
  if (k <= 0) return;
  final t = f.t, i = f.inks;
  Path lick(double w, double h, double sway) => Path()
    ..moveTo(0, 0)
    ..cubicTo(-w, 0, -w * 1.15, -h * 0.42, -w * 0.45 + sway * 0.3, -h * 0.62)
    ..quadraticBezierTo(-w * 0.1 + sway * 0.5, -h * 0.74, sway, -h)
    ..quadraticBezierTo(w * 0.5 + sway * 0.4, -h * 0.72, w * 0.8, -h * 0.45)
    ..cubicTo(w * 1.2, -h * 0.2, w, 0, 0, 0)
    ..close();
  final s = math.sin(t * 9) * 0.07 + math.sin(t * 5.3) * 0.06;
  final h = 1 + math.sin(t * 11) * 0.04;
  final outer = Color.lerp(i.gold, const Color(0xFFFF6A2B), 0.75)!;
  _cutout(f, at, V3(k, 0, 0), V3(0, -k, 0), front: front, (c) {
    c
      ..drawCircle(
        const Offset(0, -0.6),
        1.5,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  i.gold.withValues(alpha: 0.55),
                  i.gold.withValues(alpha: 0),
                ],
              ).createShader(
                Rect.fromCircle(center: const Offset(0, -0.6), radius: 1.5),
              ),
      )
      ..drawPath(lick(0.52, 1.5 * h, s * 1.6), _p(outer))
      ..drawPath(lick(0.36, 1.02 * h, -s), _p(i.gold))
      ..drawPath(lick(0.2, 0.6 * h, s * 0.6), _p(const Color(0xFFFFF3CF)));
  });
}

// Debt cleared: a hundred cubes --------------------------------------------

const _hits = [0.72, 1.36, 2.0];
const _side = 5, _tall = 5, _deep = 4;
const _cube = 0.76;

/// The order the cubes go in: from the top, the near right corner first, so
/// nothing is ever left hanging.
final List<int> _order = () {
  double rank(int k) {
    final x = k % _side, z = (k ~/ _side) % _deep, y = k ~/ (_side * _deep);
    return (_tall - 1 - y) * 3.4 +
        (_side - 1 - x) * 0.62 +
        (_deep - 1 - z) * 0.5 +
        rnd(k, 9) * 1.3;
  }

  // A cube only goes once the ones above it have.
  final all = List.generate(_side * _tall * _deep, (k) => k)
    ..sort((a, b) => rank(a).compareTo(rank(b)));
  final gone = <int>{}, out = <int>[];
  while (out.length < all.length) {
    for (final k in all) {
      if (gone.contains(k)) continue;
      final above = k + _side * _deep;
      if (above < all.length && !gone.contains(above)) continue;
      gone.add(k);
      out.add(k);
      break;
    }
  }
  return out;
}();

/// When the [j]th of [n] cubes flies: a third goes with each knock.
double _flies(int j, int n) {
  final third = math.min(2, j * 3 ~/ math.max(1, n));
  final first = (third * n / 3).ceil(), last = ((third + 1) * n / 3).ceil();
  final span = math.max(1, last - first);
  return _hits[third] + (j - first) / span * 0.32;
}

double _knocked(int n, double t) {
  if (n <= 0) return 1;
  var c = 0;
  for (var j = 0; j < n; j++) {
    if (_flies(j, n) <= t) c++;
  }
  return c / n;
}

V3 _cubeAt(int k) => V3(
  (k % _side - (_side - 1) / 2) * _cube,
  (k ~/ (_side * _deep) + 0.5) * _cube,
  ((k ~/ _side) % _deep - (_deep - 1) / 2) * _cube,
);

void _chip(SceneFrame f) {
  final t = f.t, i = f.inks;
  final n = f.data.count.clamp(0, 100);
  f.look(
    const V3(0.72, 1.75, 0),
    wide: 8.3,
    tall: 6.6,
    turn: mix(-0.15, 0.42, seg(t, 0, 2.6, _inOut)) + math.sin(t * 0.55) * 0.07,
    pitch: 0.34,
  );
  const at = V3(-0.65, 0, -0.3);
  // Each knock shoves the block and it settles.
  var shove = 0.0;
  for (final h in _hits) {
    final u = t - h;
    if (u > 0 && u < 0.6) {
      shove += math.exp(-7 * u) * math.sin(u * 26) * 0.09;
    }
  }
  final land = seg(t, 0, 0.36, Curves.easeInQuad);
  final drop = (1 - land) * 7;
  f.shadow(
    V3(at.x, 0, at.z),
    3.1,
    strength: 0.5 * land * (1 - n / 100 * 0.75),
    wide: 1.12,
  );
  final base = i.a;
  final flying = <(int, double)>[];
  f.solids((s) {
    final gone = <int>{};
    for (var j = 0; j < n; j++) {
      final u = t - _flies(j, n);
      if (u <= 0) continue;
      gone.add(_order[j]);
      flying.add((_order[j], u));
    }
    for (var k = 0; k < 100; k++) {
      if (gone.contains(k)) continue;
      final p = _cubeAt(k);
      final y = k ~/ (_side * _deep);
      s.block(
        Pose(V3(at.x + p.x - shove * (0.4 + y * 0.35), p.y + drop, at.z + p.z)),
        _cube * 0.95,
        _cube * 0.95,
        _cube * 0.95,
        Color.lerp(base, i.paper, rnd(k, 3) * 0.16)!,
        edge: 0.06,
      );
    }
  });
  // The block as it was, in outline, so what's gone can be seen.
  if (n > 0) _wire(f, at, seg(t, 0.8, 2.2) * 0.75);
  _fly(f, flying, at, base, front: false);

  // Kira takes a run at it each time.
  var lunge = 0.0, wind = 0.0, hop = 0.0;
  for (final h in _hits) {
    lunge += seg(t, h - 0.16, h, Curves.easeIn) - seg(t, h, h + 0.34, _out);
    wind += seg(t, h - 0.42, h - 0.18, _out) - seg(t, h - 0.18, h - 0.08);
    hop += _hop(t, h - 0.17, h + 0.3, 0.34);
  }
  final done = seg(t, 2.45, 2.8, _back);
  f.kira = _kira(
    V3(
      3.05 - lunge * 0.95 + wind * 0.32,
      hop + _hop(t, 2.5, 3.0, 0.8) + (1 - seg(t, 0.05, 0.4, _out)) * 6,
      1.35,
    ),
    turn: mix(-0.38, 0.2, done) + math.sin(t * 0.8) * 0.06 * done,
    roll: lunge * 0.34 - wind * 0.2,
    sq: _land(t, 0.4) * (1 - wind * 0.1) * _land(t, 3.0),
    size: 2.35,
    mood: t < 2.45 ? 'happy' : 'proud',
    left: mix(0.2 + lunge * 0.4, 1.0, done),
    right: mix(-0.5 + wind, 0.9 + math.sin(t * 7) * 0.12, done),
  );
}

/// The edges of the whole block, faint.
void _wire(SceneFrame f, V3 at, double strength) {
  if (strength <= 0) return;
  const x = _side * _cube / 2, y = _tall * _cube, z = _deep * _cube / 2;
  V3 p(int k) => V3(
    at.x + (k & 1 == 0 ? -x : x),
    k & 2 == 0 ? 0 : y,
    at.z + (k & 4 == 0 ? -z : z),
  );
  final path = Path();
  for (var a = 0; a < 8; a++) {
    for (final bit in const [1, 2, 4]) {
      if (a & bit != 0) continue;
      final s = f.cam.point(p(a)), e = f.cam.point(p(a | bit));
      path
        ..moveTo(s.dx, s.dy)
        ..lineTo(e.dx, e.dy);
    }
  }
  f.back.add(
    (c) => c.drawPath(
      path,
      Paint()
        ..color = f.inks.ink.withValues(alpha: 0.5 * strength)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.4,
    ),
  );
}

/// How long a cube thrown up at [up] from height [y] takes to the floor.
double _floorHit(double up, double y) =>
    (up + math.sqrt(up * up + 4 * 6.2 * math.max(0, y - _cube / 2))) / 12.4;

/// Cubes in the air: up and out to the right and the front, a bounce, then
/// away to nothing.
void _fly(
  SceneFrame f,
  List<(int, double)> cubes,
  V3 at,
  Color color, {
  required bool front,
  double force = 1,
  bool round = false,
}) {
  if (cubes.isEmpty) return;
  f.solids((s) {
    for (final (k, u) in cubes) {
      final life = seg(u, 1.5, 0.95);
      if (life <= 0) continue;
      final p = _cubeAt(k);
      // A knock sends them away from Kira's side; a burst, every way.
      final a = round
          ? math.atan2(p.z + (rnd(k, 7) - 0.5), p.x + (rnd(k, 8) - 0.5))
          : math.pi * (0.62 + rnd(k, 1) * 0.72);
      final out = (1.5 + rnd(k, 2) * 2.6) * force;
      final up = (2.6 + rnd(k, 4) * 3.4) * force;
      var y = p.y + up * u - 6.2 * u * u;
      const r = _cube / 2;
      if (y < r) {
        // One bounce on the floor.
        final hit = _floorHit(up, p.y);
        final v = u - hit;
        y = r + math.max(0, 2.2 * v - 6.2 * v * v);
      }
      s.block(
        Pose(
          V3(
            at.x + p.x + math.cos(a) * out * u,
            y,
            at.z + p.z + math.sin(a) * out * u,
          ),
          turn: u * (2 + rnd(k, 5) * 5),
          tip: u * (2 + rnd(k, 6) * 5),
          scale: life,
        ),
        _cube * 0.9,
        _cube * 0.9,
        _cube * 0.9,
        Color.lerp(color, f.inks.paper, 0.1 + rnd(k, 3) * 0.25)!,
        edge: 0.08,
        light: 0.08,
      );
    }
  }, front: front);
}

// Debt-free ----------------------------------------------------------------

void _burst(SceneFrame f) {
  final t = f.t, i = f.inks;
  const boom = 1.0;
  final shake = t < boom ? seg(t, 0.35, boom) : 0.0;
  f.look(
    const V3(0, 2.1, 0),
    wide: 7.4,
    tall: 6.6,
    turn: mix(-0.5, 0, seg(t, 0, 1.6, _inOut)) + math.sin(t * 0.6) * 0.08,
    pitch: 0.26,
  );
  final land = seg(t, 0, 0.3, Curves.easeInQuad);
  if (t < boom) {
    f.shadow(V3.zero, 3.1, strength: 0.5 * land, wide: 1.12);
    f.solids((s) {
      for (var k = 0; k < 100; k++) {
        final p = _cubeAt(k);
        // Swells and rattles before it goes.
        final sw = 1 + shake * shake * 0.14;
        double j(int salt) =>
            math.sin(t * 60 + rnd(k, salt) * 40) * 0.07 * shake;
        s.block(
          Pose(
            V3(
              p.x * sw + j(1),
              p.y * sw + (1 - land) * 7 + j(2).abs(),
              p.z * sw + j(3),
            ),
          ),
          _cube * 0.95,
          _cube * 0.95,
          _cube * 0.95,
          Color.lerp(i.a, i.paper, rnd(k, 3) * 0.16)!,
          edge: 0.06,
          light: shake * 0.2,
        );
      }
    });
    return;
  }
  final u = t - boom;
  // A ring of light runs out along the floor.
  final ring = seg(u, 0, 0.7, _out);
  if (ring < 1) {
    _cutout(f, const V3(0, 0.02, 0), const V3(1, 0, 0), const V3(0, 0, 1), (c) {
      c.drawCircle(
        Offset.zero,
        0.6 + ring * 5,
        Paint()
          ..color = i.paper.withValues(alpha: 0.7 * (1 - ring))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7 * (1 - ring) + 0.05,
      );
    });
  }
  _rays(f, const V3(0, 2.2, -1.6), seg(u, 0.05, 0.6, _out));
  final far = <(int, double)>[], near = <(int, double)>[];
  for (var k = 0; k < 100; k++) {
    ((k ~/ _side) % _deep >= 2 ? near : far).add((k, u * 0.9));
  }
  _fly(f, far, V3.zero, i.a, front: false, force: 1.5, round: true);
  _confetti(f, boom + 0.25, n: 26, front: false);

  // Kira leaps out, turns right round and lands with arms up, then dances.
  final spin = seg(u, 0.1, 0.95, _inOut);
  final beat = seg(t, 2.2, 2.6);
  final bop = math.sin(t * 5.2);
  f.kira = _kira(
    V3(0, _hop(t, boom, 2.1, 2.3) + bop.abs() * 0.24 * beat, 0.4),
    turn: (1 - spin) * -2 * math.pi + math.sin(t * 2.6) * 0.22 * beat,
    roll: bop * 0.09 * beat,
    sq: _land(t, 2.1, 0.3) * (1 - (1 - bop.abs()) * 0.05 * beat),
    size: 2.9,
    mood: 'party',
    left: 1.0 + bop * 0.25,
    right: 1.0 - bop * 0.25,
  );
  _fly(f, near, V3.zero, i.a, front: true, force: 1.5, round: true);
  _confetti(f, boom + 0.1, n: 40);
}

/// Slow beams of light turning behind something worth looking at.
void _rays(SceneFrame f, V3 at, double strength, {double reach = 5.6}) {
  if (strength <= 0) return;
  final c = f.cam.point(at), r = f.cam.scaleAt(at) * reach;
  final i = f.inks;
  f.back.add((canvas) {
    final path = Path();
    for (var k = 0; k < 12; k++) {
      final a = k * math.pi / 6 + f.t * 0.16;
      const w = 0.115;
      path
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + math.cos(a - w) * r, c.dy + math.sin(a - w) * r)
        ..lineTo(c.dx + math.cos(a + w) * r, c.dy + math.sin(a + w) * r)
        ..close();
    }
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          colors: [
            i.paper.withValues(alpha: 0.42 * strength),
            i.paper.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
  });
}

// Top spending -------------------------------------------------------------

void _pie(SceneFrame f) {
  final t = f.t, i = f.inks;
  final share = (f.data.count / 100).clamp(0.02, 1.0);
  f.look(
    const V3(0.22, 0.85, 0),
    wide: 7.2,
    tall: 6.4,
    pitch: mix(1.15, 0.7, seg(t, 0.2, 1.9, _inOut)),
    distance: 14,
  );
  final sweep = seg(t, 0.15, 1.35, _inOut) * 2 * math.pi;
  final arc = share * 2 * math.pi;
  // It turns till the slice comes round to the front, then only sways.
  final turn =
      0.62 * (1 - share) -
      arc / 2 +
      (1 - seg(t, 0.15, 1.9, _out)) * 3.4 +
      math.sin(t * 0.7) * 0.09;
  final whole = share > 0.985;
  final lift = seg(t, 1.45, 1.95, _back);
  final kiraLands = t - 2.25;
  final dip = kiraLands > 0
      ? math.exp(-5 * kiraLands) * math.cos(kiraLands * 13) * -0.28
      : 0.0;
  final bob = math.sin(t * 1.6) * 0.05 * seg(t, 2.6, 3.2);
  final up = whole ? 0.0 : lift * 1.05 + dip + bob;
  final middle = turn + arc / 2;
  final pull = whole ? 0.0 : lift * 0.75;
  const inner = 0.95, outer = 2.75, h = 0.78;
  f.shadow(V3.zero, 3.6, strength: 0.5 * seg(sweep, 1, 5));
  void slice(Solids s) => s.wedge(
    Pose(V3(math.sin(middle) * pull, up, math.cos(middle) * pull), turn: turn),
    inner,
    outer,
    h,
    0,
    math.min(sweep, arc),
    i.gold,
    light: 0.03,
  );
  // The rest of the ring, then the slice, which is always the nearer.
  f.solids((s) {
    s.wedge(
      Pose(V3.zero, turn: turn),
      inner,
      outer,
      h,
      arc,
      math.max(arc, sweep),
      i.offGold,
    );
    if (share > 0.5) slice(s);
  });
  if (share <= 0.5) f.solids(slice);

  final jump = seg(t, 1.8, 2.25);
  if (jump > 0) {
    const r = 1.75;
    final to = V3(
      math.sin(middle) * (r + pull),
      up + h,
      math.cos(middle) * (r + pull),
    );
    final from = V3(to.x - 4.6, to.y + 0.4, to.z - 1);
    final p = mix3(from, to, jump);
    f.kira = _kira(
      V3(p.x, p.y + 4 * 2.2 * jump * (1 - jump) + _hop(t, 3.0, 3.4, 0.4), p.z),
      turn: mix(0.9, 0.05, jump) + math.sin(t * 0.9) * 0.14,
      roll: (1 - jump) * -0.3,
      sq: _land(t, 2.25, 0.3) * _land(t, 3.4),
      size: 1.95,
      mood: t > 2.4 ? 'proud' : 'happy',
      left: mix(1.0, 0.75, jump),
      right: mix(1.0, 0.8 + math.sin(t * 6) * 0.2, jump),
      floor: up + h,
      shadow: jump,
    );
  }
}

// Share kept ---------------------------------------------------------------

const _jarLayers = 12, _jarPer = 4;

/// How many of the jar's forty-eight coins drop in.
int _coins(SceneData d) => math.max(
  1,
  ((d.count / 100).clamp(0.0, 1.0) * _jarLayers * _jarPer).round(),
);

/// When the [k]th of [n] coins lands in the jar.
double _coinLands(int k, int n) => 0.75 + 1.85 * (k + 1) / n;

void _jar(SceneFrame f) {
  final t = f.t, i = f.inks;
  f.look(
    const V3(-0.1, 1.95, 0),
    wide: 7.9,
    tall: 6.3,
    pitch: 0.26,
    turn: math.sin(t * 0.6) * 0.06,
  );
  // Forty-eight coins fill it, four to a layer.
  const layers = _jarLayers, per = _jarPer;
  const deep = 0.325, r = 1.62, at = V3(0.95, 0, 0);
  const tall = layers * deep + 0.55;
  final n = _coins(f.data);
  final pop = seg(t, 0.05, 0.5, _back);
  f.shadow(V3(at.x, 0, at.z), 2.5 * pop, strength: 0.5);
  double lands(int k) => _coinLands(k, n);
  const fall = 0.42;

  final glass = i.paper;
  Path ring(double y, double rad) {
    final p = Path();
    for (var k = 0; k <= 40; k++) {
      final a = k * math.pi / 20;
      final o = f.cam.point(
        V3(at.x + math.cos(a) * rad, y * pop, at.z + math.sin(a) * rad),
      );
      k == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
    }
    return p..close();
  }

  final left = f.cam.point(V3(at.x - r, tall * pop, 0));
  final right = f.cam.point(V3(at.x + r, 0, 0));
  final side = Path()
    ..addPath(ring(0.06, r), Offset.zero)
    ..addRect(Rect.fromLTRB(left.dx, left.dy, right.dx, right.dy));
  f.back.add((c) {
    if (pop <= 0) return;
    c
      ..drawPath(ring(0.02, r), _p(i.shade.withValues(alpha: 0.3)))
      ..drawPath(side, _p(glass.withValues(alpha: 0.13)))
      ..drawPath(ring(tall, r), _p(glass.withValues(alpha: 0.12)));
  });

  void coins(bool airborne, {required bool front}) => f.solids((s) {
    for (var k = 0; k < n; k++) {
      final u = t - (lands(k) - fall);
      if (u <= 0) continue;
      final inAir = u < fall;
      if (inAir != airborne) continue;
      final layer = k ~/ per;
      final a = (k % per) * math.pi / 2 + layer * 0.72 + rnd(k) * 0.3;
      final rad = 0.82 + rnd(k, 1) * 0.1;
      final rest = V3(
        at.x + math.cos(a) * rad,
        0.2 + layer * deep + (k % per) * 0.03,
        at.z + math.sin(a) * rad,
      );
      final ring = u - fall;
      final hop = ring > 0 && ring < 0.3 ? _hop(ring, 0, 0.26, 0.16) : 0.0;
      final d = inAir ? 1 - (u / fall) * (u / fall) : 0.0;
      s.coin(
        Pose(
          V3(
            mix(rest.x, at.x + (rnd(k, 6) - 0.5) * 1.2, d),
            rest.y + d * 6.5 + hop,
            mix(rest.z, 0.2, d),
          ),
          tip: math.pi / 2 + (rnd(k, 2) - 0.5) * 0.42 + d * (5 + rnd(k, 3) * 5),
          turn: rnd(k, 4) * 6 + d * 3,
        ),
        0.72,
        0.2,
        Color.lerp(i.gold, i.paper, rnd(k, 5) * 0.12)!,
        sides: 18,
      );
    }
  }, front: front);
  coins(false, front: false);
  coins(true, front: false);

  // The near glass: a sheen down each side, the rim, and a mark at every
  // quarter.
  f.back.add((c) {
    if (pop <= 0) return;
    final box = Rect.fromLTRB(left.dx, left.dy, right.dx, right.dy);
    c
      ..drawPath(
        side,
        Paint()
          ..shader = LinearGradient(
            colors: [
              glass.withValues(alpha: 0.42),
              glass.withValues(alpha: 0.02),
              glass.withValues(alpha: 0),
              glass.withValues(alpha: 0.26),
            ],
            stops: const [0, 0.24, 0.72, 1],
          ).createShader(box),
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            box.left + box.width * 0.1,
            box.top + box.height * 0.12,
            box.width * 0.055,
            box.height * 0.5,
          ),
          const Radius.circular(20),
        ),
        _p(glass.withValues(alpha: 0.6)),
      );
    final u = f.cam.scaleAt(at);
    for (var q = 1; q <= 3; q++) {
      final y = 0.1 + layers * deep * q / 4;
      final p = Path();
      for (var k = 0; k <= 6; k++) {
        final a = 0.55 + k * 0.09;
        final o = f.cam.point(
          V3(at.x + math.sin(a) * r, y * pop, at.z + math.cos(a) * r),
        );
        k == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
      }
      c.drawPath(
        p,
        Paint()
          ..color = glass.withValues(alpha: 0.75)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = u * 0.055,
      );
    }
    final rim = Paint()
      ..color = glass.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.13;
    c.drawPath(ring(tall, r), rim);
  });

  // Kira watches them drop in, hopping, and cheers at the end.
  final done = seg(t, 2.7, 3.0, _back);
  final busy = seg(t, 0.8, 1.0) * (1 - seg(t, 2.6, 2.7));
  final beat = (t * 2.4) % 1;
  final from = 1 - seg(t, 0.25, 0.7, _out);
  f.kira = _kira(
    V3(
      -2.15 - from * 4,
      _hop(beat, 0, 0.75, 0.32) * busy +
          _hop(t, 2.75, 3.25, 0.7) +
          _hop(from, 0, 1, 0.8),
      1.0,
    ),
    turn: mix(0.5, 0.12, done) + math.sin(t * 0.8) * 0.06,
    roll: -0.05 * busy,
    sq: 1 - (beat > 0.75 ? 0.08 * busy : 0) * 1 - (1 - _land(t, 3.25)),
    size: 2.35,
    mood: done > 0 ? 'proud' : 'happy',
    left: mix(-0.6, 0.9, done),
    right: mix(0.55 + busy * 0.3 * math.sin(t * 8), 1.0, done),
  );
}

// Money personality ----------------------------------------------------------

void _card(SceneFrame f) {
  final t = f.t, i = f.inks;
  f.look(const V3(0, 2.45, 0), wide: 6.0, tall: 6.0, pitch: 0.1, distance: 12);
  const w = 3.3, h = 4.5, thick = 0.14;
  final come = seg(t, 0.05, 1.75, _out);
  final settle = seg(t, 1.6, 2.2);
  final turn =
      (1 - come) * -5 * math.pi + math.sin((t - 1.75) * 1.05) * 0.3 * settle;
  final tip = math.sin(t * 0.8) * 0.06 * settle;
  final y = 2.55 + (1 - come) * 1.2 + math.sin(t * 1.3) * 0.08 * settle;
  final land = seg(t, 1.6, 1.9, _back);
  _rays(f, const V3(0, 2.6, -2), seg(t, 1.5, 2.1), reach: 4.6);
  f.shadow(
    const V3(0, 0, 0),
    2.1,
    strength: 0.42 * come,
    wide: 0.55 + math.cos(turn).abs() * 0.6,
  );
  final p = Pose(
    V3(0, y, 0),
    turn: turn,
    tip: tip,
    scale: mix(0.55, 1, come) * _land(t, 1.75, -0.05),
  );
  final facing = f.cam.view(p.az).z > 0;
  f.back.add((c) {
    // The card's thickness.
    final edge = _p(Color.lerp(i.gold, i.shade, 0.45)!);
    final box = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w, height: h),
      const Radius.circular(0.26),
    );
    for (var k = 0; k <= 5; k++) {
      final z = (facing ? -1 + k / 2.5 : 1 - k / 2.5) * thick / 2;
      c
        ..save()
        ..transform(f.cam.front(p, 1, z: z).storage)
        ..drawRRect(box, k == 5 ? _p(i.gold) : edge)
        ..restore();
    }
    c
      ..save()
      ..transform(
        f.cam
            .front(
              facing ? p : Pose(p.at, turn: turn + math.pi, tip: -tip),
              facing
                  ? 1
                  : p.ax.unit.x == 0
                  ? 1
                  : mix(0.55, 1, come),
              z: thick / 2,
            )
            .storage,
      );
    final inner = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w - 0.26, height: h - 0.26),
      const Radius.circular(0.18),
    );
    c
      ..clipRRect(inner)
      ..drawRRect(
        inner,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(i.a, i.paper, 0.25)!,
              i.a,
              Color.lerp(i.a, i.shade, 0.35)!,
            ],
          ).createShader(inner.outerRect),
      );
    if (facing) {
      _cardFace(c, f, land);
    } else {
      _cardBack(c, f);
    }
    // Foil: a band of light that slides as the card turns.
    final sweep = math.sin(turn + tip * 2 + 0.4) * 2.6;
    c
      ..drawRect(
        inner.outerRect,
        Paint()
          ..shader = LinearGradient(
            begin: const Alignment(-1, -0.6),
            end: const Alignment(1, 0.6),
            colors: [
              i.paper.withValues(alpha: 0),
              i.paper.withValues(alpha: 0.42),
              i.paper.withValues(alpha: 0),
            ],
            stops: const [0.38, 0.5, 0.62],
          ).createShader(inner.outerRect.shift(Offset(sweep, 0))),
      )
      ..restore();
  });

  if (facing && t > 1.1) {
    // Kira stands out in front of the card.
    final out = 0.12 + land * 0.55;
    final at = p(0, -1.6 + _hop(t, 2.0, 2.45, 0.35), out);
    f.kira = KiraPose(
      Pose(
        at,
        turn: turn + math.sin(t * 1.1) * 0.08,
        tip: tip,
        scale: mix(0.55, 1, come),
        scaleY: mix(0.55, 1, come) * _land(t, 2.45),
      ),
      size: 2.3,
      mood: t > 1.75 ? 'party' : 'happy',
      left: mix(-0.5, 0.85 + math.sin(t * 4) * 0.12, land),
      right: mix(-0.5, 0.7 + math.sin(t * 3.2) * 0.14, land),
      prop: f.data.persona == 'food' && i.calm ? null : f.data.persona,
      shadow: 0,
    );
  }
  // Little stars go round it.
  f.solids((s) => _orbit(f, s, y, false, land));
  f.solids((s) => _orbit(f, s, y, true, land), front: true);
}

void _orbit(SceneFrame f, Solids s, double y, bool near, double show) {
  if (show <= 0) return;
  final t = f.t, i = f.inks;
  for (var k = 0; k < 7; k++) {
    final a = t * 0.55 + k * math.pi * 2 / 7;
    final z = math.cos(a) * 2.1;
    if (z > 0 != near) continue;
    s.cutout(
      Pose(
        V3(
          math.sin(a) * 2.75,
          // Low as they pass in front, high behind: never over Kira's face.
          y - math.cos(a) * 1.75 + math.sin(a * 2 + k) * 0.2,
          z,
        ),
        turn: t * 1.6 + k,
        scale: math.max(0.01, show),
      ),
      star3d(0.17 + (k % 3) * 0.05),
      0.09,
      k.isEven ? i.gold : i.paper,
      light: 0.12,
    );
  }
}

void _cardFace(Canvas c, SceneFrame f, double land) {
  final i = f.inks;
  // A disc behind Kira, with rays, and a strip to stand on.
  c.drawCircle(const Offset(0, 0.1), 1.32, _p(i.paper.withValues(alpha: 0.9)));
  final path = Path();
  for (var k = 0; k < 20; k++) {
    final a = k * math.pi / 10 + f.t * 0.1;
    path
      ..moveTo(math.cos(a - 0.05) * 1.42, 0.1 + math.sin(a - 0.05) * 1.42)
      ..lineTo(math.cos(a) * 3.4, 0.1 + math.sin(a) * 3.4)
      ..lineTo(math.cos(a + 0.05) * 1.42, 0.1 + math.sin(a + 0.05) * 1.42);
  }
  c
    ..drawPath(path, _p(i.paper.withValues(alpha: 0.35)))
    ..drawRect(
      const Rect.fromLTRB(-2, 1.5, 2, 3),
      _p(Color.lerp(i.a, i.shade, 0.5)!),
    )
    ..drawOval(
      Rect.fromCenter(center: const Offset(0, 1.68), width: 2.1, height: 0.3),
      _p(i.shade.withValues(alpha: 0.45 * land)),
    );
  for (final (x, y) in const [(-1.28, -1.86), (1.28, -1.86)]) {
    c.drawPath(_star(Offset(x, y), 0.2), _p(i.gold));
  }
}

void _cardBack(Canvas c, SceneFrame f) {
  final i = f.inks;
  for (var y = -4; y <= 4; y++) {
    for (var x = -3; x <= 3; x++) {
      c.drawPath(
        _star(Offset(x * 0.56 + (y.isOdd ? 0.28 : 0), y * 0.52), 0.11),
        _p(i.paper.withValues(alpha: 0.5)),
      );
    }
  }
  c
    ..drawCircle(Offset.zero, 0.8, _p(i.gold))
    ..drawPath(_star(Offset.zero, 0.52), _p(i.paper));
}

Path _star(Offset at, double r) {
  final p = Path();
  for (final (k, o) in star3d(r).indexed) {
    final q = at + Offset(o.dx, -o.dy);
    k == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
  }
  return p..close();
}

/// A persona's thing in Kira's hand, in Kira's drawing units.
void paintKiraProp(
  Canvas c,
  String persona,
  Offset hand,
  double arm,
  SceneInks i,
) {
  final line = Paint()
    ..color = i.night
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 1.4;
  void shape(Path p, Color fill) => c
    ..drawPath(p, _p(fill))
    ..drawPath(p, line);
  c
    ..save()
    ..translate(hand.dx, hand.dy);
  switch (persona) {
    case 'debt':
      // A sword, held up.
      c.rotate(0.42 - (arm - 0.7) * 0.6);
      shape(
        Path()..addPolygon(const [
          Offset(-2.6, -5),
          Offset(-2.6, -29),
          Offset(0, -34),
          Offset(2.6, -29),
          Offset(2.6, -5),
        ], true),
        i.paper,
      );
      c.drawLine(const Offset(0, -8), const Offset(0, -28), line);
      shape(
        Path()..addRRect(
          RRect.fromLTRBR(-7, -6, 7, -2.6, const Radius.circular(1.7)),
        ),
        i.gold,
      );
      shape(
        Path()..addRRect(
          RRect.fromLTRBR(-1.7, -3, 1.7, 6, const Radius.circular(1.7)),
        ),
        i.b,
      );
    case 'saver':
      // A coin, tossed.
      shape(
        Path()
          ..addOval(Rect.fromCircle(center: const Offset(4, -10), radius: 8.5)),
        i.gold,
      );
      c.drawCircle(const Offset(4, -10), 5.6, line);
    case 'steady':
      // A pencil.
      c.rotate(0.35 - (arm - 0.7) * 0.6);
      shape(
        Path()..addPolygon(const [
          Offset(-3, -22),
          Offset(3, -22),
          Offset(3, 2),
          Offset(0, 8),
          Offset(-3, 2),
        ], true),
        i.gold,
      );
      shape(
        Path()..addRRect(
          RRect.fromLTRBR(-3, -27, 3, -21, const Radius.circular(2)),
        ),
        i.line,
      );
    case 'food':
      // A bowl, steaming.
      for (final x in const [-4.0, 4.0]) {
        c.drawPath(
          Path()
            ..moveTo(x, -10)
            ..quadraticBezierTo(x + 3, -14, x, -17)
            ..quadraticBezierTo(x - 3, -20, x, -23),
          Paint()
            ..color = i.paper
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 1.8,
        );
      }
      shape(
        Path()
          ..moveTo(-12, -6)
          ..lineTo(12, -6)
          ..quadraticBezierTo(11, 5, 0, 5)
          ..quadraticBezierTo(-11, 5, -12, -6)
          ..close(),
        i.b,
      );
    case 'weekend':
      // A sunshade.
      c.rotate(0.3 - (arm - 0.7) * 0.5);
      c.drawLine(const Offset(0, 6), const Offset(0, -22), line);
      shape(
        Path()
          ..moveTo(-15, -16)
          ..quadraticBezierTo(-13, -31, 0, -31)
          ..quadraticBezierTo(13, -31, 15, -16)
          ..quadraticBezierTo(10, -20, 5, -16)
          ..quadraticBezierTo(0, -20, -5, -16)
          ..quadraticBezierTo(-10, -20, -15, -16)
          ..close(),
        i.gold,
      );
    default:
      // A seedling in a pot.
      c.drawLine(const Offset(0, -7), const Offset(0, -16), line);
      shape(
        Path()
          ..moveTo(0, -15)
          ..quadraticBezierTo(-10, -14, -10, -23)
          ..quadraticBezierTo(-1, -23, 0, -15)
          ..quadraticBezierTo(1, -26, 10, -26)
          ..quadraticBezierTo(11, -16, 0, -15)
          ..close(),
        Color.lerp(i.paper, const Color(0xFF4CAF6E), 0.75)!,
      );
      shape(
        Path()..addPolygon(const [
          Offset(-7, -7),
          Offset(7, -7),
          Offset(5, 4),
          Offset(-5, 4),
        ], true),
        i.gold,
      );
  }
  c.restore();
}

// Outro ----------------------------------------------------------------------

void _road(SceneFrame f) {
  final t = f.t, i = f.inks;
  f.look(
    const V3(0, 1.55, 0),
    wide: 6.8,
    tall: 6.0,
    pitch: 0.17,
    turn: math.sin(t * 0.5) * 0.05,
    distance: 9,
  );
  final go = t * 2.6 + seg(t, 0, 1.2, _out) * 2;
  final far = f.cam.point(const V3(0, 0, -40));
  final near = f.cam.point(const V3(0, 0, 4));
  final u = f.cam.unit;
  final sunUp = seg(t, 0.1, 1.5, _out);
  final land = Color.lerp(i.bg, i.shade, 0.32)!;
  f.back.add((c) {
    // A low sun with a wide glow, half behind the land.
    final sun = Offset(far.dx + u * 0.9, far.dy - u * (sunUp * 1.7 - 0.9));
    c
      ..drawCircle(
        sun,
        u * 4.2,
        Paint()
          ..shader = RadialGradient(
            colors: [
              i.gold.withValues(alpha: 0.6),
              i.gold.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: sun, radius: u * 4.2)),
      )
      ..drawCircle(sun, u * 1.35, _p(Color.lerp(i.gold, i.paper, 0.3)!));
    // Two rows of hills, the far one slower.
    for (final (k, h, col) in [
      (0, 1.15, Color.lerp(i.bg, i.shade, 0.12)!),
      (1, 0.7, Color.lerp(i.bg, i.shade, 0.22)!),
    ]) {
      final p = Path()..moveTo(-10, far.dy + 2);
      for (var x = -10.0; x <= f.size.width + 20; x += 8) {
        final a = (x - far.dx) / u;
        p.lineTo(
          x,
          far.dy -
              u *
                  h *
                  (0.55 +
                      0.3 * math.sin(a * (0.7 + k * 0.5) + k * 2.1) +
                      0.18 * math.sin(a * 1.9 + k)),
        );
      }
      c.drawPath(
        p
          ..lineTo(f.size.width + 20, far.dy + 2)
          ..close(),
        _p(col),
      );
    }
    c.drawRect(
      Rect.fromLTRB(0, far.dy, f.size.width, f.size.height),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [land, Color.lerp(land, i.shade, 0.3)!],
        ).createShader(Rect.fromLTRB(0, far.dy, 1, near.dy)),
    );
  });

  // The road runs away from you, a slab of paper with day marks on it.
  const half = 1.5;
  double bend(double z) =>
      math.sin((z + go) * 0.1) * 0.02 * z * (z < 0 ? 1 : 0);
  f.solids((s) {
    const step = 1.0;
    for (var k = -34; k < 7; k++) {
      final a = k * step, b = a + step;
      V3 at(double x, double z) => V3(x + bend(z), 0.02, z);
      s.face(
        [at(-half, b), at(half, b), at(half, a), at(-half, a)],
        Color.lerp(i.paper, land, seg(-a, 14, 34) * 0.6)!,
        light: -0.02,
      );
    }
    for (var k = -12; k < 3; k++) {
      final z = k * 2.6 - go % 2.6 + 2.6;
      if (z > 4.4) continue;
      V3 at(double x, double z) => V3(x + bend(z), 0.03, z);
      s.thing(V3(0, 0.6, z), () {
        s.face([
          at(-0.1, z + 0.6),
          at(0.1, z + 0.6),
          at(0.1, z - 0.6),
          at(-0.1, z - 0.6),
        ], i.a);
      });
    }
  });
  // What goes by: trees, coins and blocks of days, both sides.
  void passing(Solids s, bool infront) {
    for (var k = 0; k < 16; k++) {
      const gap = 2.3, span = gap * 16;
      final z = 5 - (k * gap + go) % span;
      if (z > 1.2 != infront) continue;
      final sideways = (k.isEven ? -1 : 1) * (2.35 + rnd(k, 1) * 1.5);
      final x = sideways + bend(z);
      final a = seg(z, -30, -20) * seg(z, 5, 3.4);
      final grow = seg(t, 0.2, 0.9, _back);
      switch (k % 4) {
        case 0 || 1:
          // A little tree: three stacked tiers.
          s.block(
            Pose(V3(x, 0.25, z)),
            0.2,
            0.5,
            0.2,
            Color.lerp(i.gold, i.shade, 0.5)!,
            alpha: a,
          );
          for (var j = 0; j < 3; j++) {
            _cone(
              s,
              V3(x, (0.45 + j * 0.42) * grow, z),
              (0.68 - j * 0.16) * grow,
              0.72 * grow,
              k % 3 == 0 ? i.a : i.b,
              a,
            );
          }
        case 2:
          s.coin(
            Pose(
              V3(x, 0.8 * grow + math.sin(t * 2 + k) * 0.08, z),
              turn: t * 2.2 + k,
            ),
            0.5,
            0.16,
            i.gold,
            alpha: a,
          );
        default:
          for (var j = 0; j < 3; j++) {
            s.block(
              Pose(V3(x, (0.27 + j * 0.52) * grow, z), turn: k + j * 0.35),
              0.5,
              0.5,
              0.5,
              j == 1 ? i.paper : i.a,
              edge: 0.05,
              alpha: a,
            );
          }
      }
    }
  }

  f.solids((s) => passing(s, false));
  f.solids((s) => passing(s, true), front: true);

  // Kira bounces along towards you.
  final beat = (t * 1.75) % 1;
  final come = seg(t, 0.1, 1.2, _out);
  final up = beat < 0.72 ? 4 * 0.5 * (beat / 0.72) * (1 - beat / 0.72) : 0.0;
  final step = ((t * 1.75).floor().isEven ? 1.0 : -1.0);
  final flat = beat >= 0.72 ? math.sin((beat - 0.72) / 0.28 * math.pi) : 0.0;
  final wave = seg(t, 2.2, 2.6);
  f.kira = _kira(
    V3(mix(-0.2, 0, come) + step * 0.05, up, mix(-14, 1.0, come)),
    turn: step * 0.12 * math.sin(beat * math.pi),
    roll: step * 0.07 * math.sin(math.min(1, beat / 0.72) * math.pi),
    sq: 1 - flat * 0.13 + up * 0.1,
    size: 2.5,
    mood: t > 1.2 ? 'party' : 'happy',
    left: mix(0.1 + up * 1.6, 0.35 + up, wave),
    right: mix(0.1 + up * 1.6, 1.0 + math.sin(t * 9) * 0.3, wave),
  );
}

void _cone(Solids s, V3 at, double r, double h, Color c, double alpha) {
  const n = 8;
  s.thing(at + V3(0, h * 0.2, 0), () {
    for (var k = 0; k < n; k++) {
      final a = k * 2 * math.pi / n, b = (k + 1) * 2 * math.pi / n;
      s.face(
        [
          V3(at.x + math.sin(a) * r, at.y, at.z + math.cos(a) * r),
          V3(at.x + math.sin(b) * r, at.y, at.z + math.cos(b) * r),
          V3(at.x, at.y + h, at.z),
        ],
        c,
        alpha: alpha,
      );
    }
  });
}

// Milestones -------------------------------------------------------------------

void _medal(SceneFrame f) {
  final t = f.t, i = f.inks;
  f.look(const V3(0, 2.2, 0), wide: 7.2, tall: 6.4, pitch: 0.16, distance: 13);
  const land = 1.3;
  final down = seg(t, 0.1, land, _out);
  final turn =
      (1 - seg(t, 0.1, 2.0, _out)) * 7 * math.pi +
      math.sin(t * 0.9) * 0.32 * seg(t, 1.8, 2.6);
  final at = V3(0.85, mix(8.5, 2.75, down) + math.sin(t * 1.4) * 0.06, -0.4);
  _rays(f, at + const V3(0, 0, -1), seg(t, 0.9, 1.5, _out));
  f.shadow(V3(at.x, 0, at.z), 2.2, strength: 0.45 * down, wide: 1.1);
  _confetti(f, land - 0.1, n: 22, front: false);
  f.solids((s) {
    final p = Pose(at, turn: turn, tip: 0.04);
    // Two ribbon tails behind it.
    for (final side in const [-1.0, 1.0]) {
      final sway = math.sin(t * 2 + side) * 0.05;
      for (final b in const [false, true]) {
        final z = b ? -0.16 : -0.1;
        s.face(
          [
            p(side * 0.25, -0.9, z),
            p(side * 1.0, -0.8, z),
            p(side * (1.35 + sway), -2.7, z + 0.1),
            p(side * (0.95 + sway), -2.35, z + 0.1),
            p(side * (0.5 + sway), -2.6, z + 0.1),
          ],
          b ? Color.lerp(i.a, i.shade, 0.3)! : i.a,
          both: true,
        );
      }
    }
    s.coin(
      p,
      1.6,
      0.36,
      i.gold,
      sides: 40,
      face_: Color.lerp(i.gold, i.paper, 0.18),
      emblem: (z) {
        for (final side in const [1.0, -1.0]) {
          // Pushed a hair further out, so the star always sits on the face.
          final q = Pose(
            p(0, 0, z * side * 0.9),
            turn: turn + (side < 0 ? math.pi : 0),
            tip: 0.04 * side,
          );
          if (f.cam.view(q.az).z <= 0) continue;
          s.cutout(q, star3d(0.98), 0.2, i.gold, light: 0.12);
        }
      },
    );
  });
  final cheer = seg(t, land, land + 0.4, _back);
  final bop = math.sin(t * 5.2) * seg(t, 2, 2.4);
  f.kira = _kira(
    V3(
      -1.75 - (1 - seg(t, 0.4, 0.9, _out)) * 5,
      _hop(t, 0.4, 0.9, 0.9) +
          _hop(t, land, land + 0.7, 1.1) +
          bop.abs() * 0.16,
      1.1,
    ),
    turn: mix(0.55, 0.15, cheer) + bop * 0.08,
    roll: bop * 0.07,
    sq: _land(t, 0.9) * _land(t, land + 0.7, 0.26),
    size: 2.4,
    mood: cheer > 0 ? 'party' : 'happy',
    left: mix(-0.6, 1.0 + bop * 0.2, cheer),
    right: mix(0.4, 1.0 - bop * 0.2, cheer),
  );
  _confetti(f, land, n: 34);
}
