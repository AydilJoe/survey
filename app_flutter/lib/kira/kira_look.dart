// What Kira is made of and wears. A look is only names of drawings
// (kira_wear.g.dart), never why or when anything was earned and never an
// amount, so it can be kept outside the vault for the lock screen, the
// home-screen widget and the notification.
//
// Wherever Kira is drawn the order is the same: what's behind, the paper,
// arms, wrist, outfit, neck, face, glasses, hat, what's held.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'kira_wear.g.dart';

/// Each character's paper. Kira's own ('kira') is the receipt in the
/// theme's colours, as it always was.
const kKiraCast = {
  'kira': '',
  'gamer': 'arcade',
  'influencer': 'photo',
  'zoo': 'trail',
  'kopitiam': 'news',
  'captain': 'chart',
};

/// Where a thing goes. One thing to a place.
const kKiraSlots = [
  'head', 'eyes', 'neck', 'outfit', 'wrist', 'back', 'hand', //
  'hull', 'sail', 'bow', 'side', 'mate', 'shore', 'fx',
];

const _slotOf = {
  'captain': 'head',
  'headset': 'head',
  'safari': 'head',
  'crown': 'head',
  'hearts': 'eyes',
  'reading': 'eyes',
  'shades': 'eyes',
  'bowtie': 'neck',
  'binos': 'neck',
  'towel': 'neck',
  'scarf': 'neck',
  'hoodie': 'outfit',
  'vest': 'outfit',
  'coat': 'outfit',
  'robe': 'outfit',
  'glowband': 'wrist',
  'ring': 'back',
  'cape': 'back',
  'controller': 'hand',
  'handheld': 'hand',
  'selfie': 'hand',
  'bucket': 'hand',
  'kopi': 'hand',
  'scope': 'hand',
  'mug': 'hand',
  'mic': 'hand',
  'ice': 'hand',
  'hull-neon': 'hull',
  'hull-blush': 'hull',
  'hull-leaf': 'hull',
  'hull-newsp': 'hull',
  'hull-navy': 'hull',
  'sail': 'sail',
  'rig': 'sail',
  'lantern': 'bow',
  'pennant': 'bow',
  'anchor': 'side',
  'wheel': 'side',
  'buoyring': 'side',
  'tapir': 'mate',
  'gull': 'mate',
  'chest': 'shore',
  'hut': 'shore',
  'fx-neon': 'fx',
  'fx-hearts': 'fx',
  'fx-leaves': 'fx',
  'fx-rain': 'fx',
  'fx-gold': 'fx',
  'fx-fireworks': 'fx',
};

/// The place [item] goes, or null for something this version doesn't know.
String? kiraSlotOf(String item) => _slotOf[item];

/// Every item there is.
Iterable<String> get kKiraItemIds => _slotOf.keys;

const _twoHands = {'controller', 'handheld'};

/// On Kira itself, not on the boat, the beach or the water.
const _body = {'head', 'eyes', 'neck', 'outfit', 'wrist', 'back', 'hand'};

@immutable
class KiraLook {
  const KiraLook({this.cast = 'kira', this.wear = const {}});

  /// From a backup, a CSV or the copy outside the vault: anything it
  /// doesn't know is left out.
  factory KiraLook.fromJson(Object? j) {
    if (j is! Map) return plain;
    final cast = j['cast'];
    final wear = j['wear'];
    return KiraLook(
      cast: kKiraCast.containsKey(cast) ? cast as String : 'kira',
      wear: {
        if (wear is Map)
          for (final s in kKiraSlots)
            if (wear[s] is String && _slotOf[wear[s]] == s)
              s: wear[s] as String,
      },
    );
  }

  static KiraLook parse(String? s) {
    if (s == null || s.isEmpty) return plain;
    try {
      return KiraLook.fromJson(jsonDecode(s));
    } on FormatException {
      return plain;
    }
  }

  static const plain = KiraLook();

  final String cast;

  /// slot → item.
  final Map<String, String> wear;

  String? operator [](String slot) => wear[slot];

  Map<String, Object> toJson() => {
    'cast': cast,
    'wear': {for (final s in kKiraSlots) s: ?wear[s]},
  };

  String encode() => jsonEncode(toJson());

  String get paper => kKiraCast[cast] ?? '';

  /// The character's own (fill, outline); null for Kira's receipt.
  (int, int)? get paperColours => switch (kKiraPapers[paper]) {
    final p? => (p.$1, p.$2),
    null => null,
  };

  /// Kira as it always was, on its own boat.
  bool get isPlain => paper.isEmpty && wear.isEmpty;

  /// Something on Kira itself.
  bool get dressed => wear.keys.any(_body.contains);

  /// Kira itself looks different.
  bool get onKira => paper.isNotEmpty || dressed;

  bool get twoHands => _twoHands.contains(wear['hand']);

  KiraLook put(String slot, String? item) => KiraLook(
    cast: cast,
    wear: {
      for (final MapEntry(:key, :value) in wear.entries)
        if (key != slot) key: value,
      slot: ?item,
    },
  );

  /// Only what there is room to see at [width], and only what fits the
  /// place: small Kiras keep the hat, glasses and scarf.
  KiraLook at(KiraRoom room) {
    if (room == KiraRoom.full || wear.isEmpty) return this;
    final keep = switch (room) {
      KiraRoom.tiny => const {'head', 'eyes', 'neck'},
      KiraRoom.small => const {'head', 'eyes', 'neck', 'outfit'},
      KiraRoom.story => const {'head', 'eyes', 'neck', 'outfit'},
      KiraRoom.full => _body,
    };
    return KiraLook(
      cast: cast,
      wear: {
        for (final MapEntry(:key, :value) in wear.entries)
          if (keep.contains(key)) key: value,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KiraLook && other.cast == cast && mapEquals(other.wear, wear);

  @override
  int get hashCode => Object.hash(
    cast,
    Object.hashAll([for (final s in kKiraSlots) wear[s]]),
  );
}

/// How much of a look there is room for.
enum KiraRoom {
  tiny,
  small,
  full,

  /// Kira's story moves the arms and holds its own props.
  story,
}

KiraRoom kiraRoomFor(double width) => width < 32
    ? KiraRoom.tiny
    : width < 60
    ? KiraRoom.small
    : KiraRoom.full;

/// Eyes and mouth on a printed character, in every theme.
const kKiraInk = 0xFF2B1D24;

/// Kira's own receipt in fixed colours (the boat's picture, the pinned
/// notification), the same as the light theme's.
const kKiraReceipt = (0xFFFFF4D6, 0xFFE0567A);

const _paperEdge =
    'M12 5L52 5C54.76 5 57 7.24 57 10L57 65L51.4 61.4L45.8 65L40.2 61.4'
    'L34.6 65L29 61.4L23.4 65L17.8 61.4L12.2 65L7 65L7 10C7 7.24 9.24 5 12 5Z';

/// In the boat: straight and longer, since a dressed Kira stands higher.
const _paperLong =
    'M12 5L52 5C54.76 5 57 7.24 57 10L57 74L7 74L7 10C7 7.24 9.24 5 12 5Z';

/// How much higher a dressed Kira stands in the boat, so the clothes show.
const kKiraLift = 9.0;

int _alpha(int argb, double a) =>
    (((argb >> 24) * a).round() << 24) | (argb & 0xFFFFFF);

/// Kira's arms, bent for a watch or something held.
List<KiraShape> kiraArms(KiraLook k, String mood, int line, {bool wave = false}) {
  KiraShape arm(String d) => (d, 0, line, 2.8);
  final one = k['hand'] != null && !k.twoHands;
  final up = mood == 'party' || mood == 'proud' || wave;
  return [
    if (k['wrist'] != null)
      arm('M7 45Q-2 46 -2 37L-2 31')
    else if (mood == 'party' && !k.twoHands)
      arm('M7 32L0 23'),
    if (one)
      arm('M57 45Q65 46 66 37')
    else if (up && !k.twoHands)
      arm(wave ? 'M57 30Q63 24 61 18' : 'M57 32L64 23'),
  ];
}

/// Both hands round something held over the rim, drawn last.
List<KiraShape> kiraBothHands(KiraLook k, int line) => [
  if (k.twoHands) ...[
    ...kKiraWear[k['hand']!]!,
    ('M6 45Q3 54 11 59', 0, line, 2.8),
    ('M58 45Q61 54 53 59', 0, line, 2.8),
  ],
];

/// Whoever came along sits on the left rim when Kira's right hand is full,
/// unless a sail stands there.
bool kiraMateLeft(KiraLook k) =>
    k['hand'] != null && !k.twoHands && k['sail'] == null;

List<KiraShape> kiraWearing(KiraLook k, List<String> slots) => [
  for (final s in slots) ...?kKiraWear[k[s]],
];

List<KiraShape> kiraMoved(List<KiraShape> shapes, double dx, double dy) => [
  for (final (d, f, l, w) in shapes) (_shift(d, dx, dy), f, l, w),
];

final _pair = RegExp(r'(-?\d+(?:\.\d+)?) (-?\d+(?:\.\d+)?)');
String _n(double v) {
  final s = v.toStringAsFixed(2);
  final t = s.replaceFirst(RegExp(r'\.?0+$'), '');
  return t == '-0' ? '0' : t;
}

String _shift(String d, double dx, double dy) => d.replaceAllMapped(
  _pair,
  (m) => '${_n(double.parse(m[1]!) + dx)} ${_n(double.parse(m[2]!) + dy)}',
);

/// Kira as it sits in the boat, in fixed colours: all but what both hands
/// hold, which goes over the rim ([kiraBothHands]).
List<KiraShape> kiraInBoat(String mood, KiraLook k) {
  final m = kKiraFaces.containsKey(mood) ? mood : 'happy';
  final p = kKiraPapers[k.paper];
  final fill = p?.$1 ?? kKiraReceipt.$1, line = p?.$2 ?? kKiraReceipt.$2;
  final paper = k.dressed ? _paperLong : _paperEdge;
  final all = <KiraShape>[
    ...kiraWearing(k, const ['back']),
    (paper, fill, 0, 0.0),
    if (p != null)
      ...p.$3
    else
      ('M17 16L39 16M17 23L31 23', 0, _alpha(line, 0.45), 2.2),
    (paper, 0, line, 2.2),
    ...kiraArms(k, m, line),
    ...kiraWearing(k, const ['wrist', 'outfit', 'neck']),
    ..._cheeks(_alpha(line, 0.3)),
    ...kKiraFaces[m]!,
    ...kiraWearing(k, const ['eyes', 'head']),
    if (!k.twoHands) ...kiraWearing(k, const ['hand']),
    if (m == 'sleepy') ...const [
      ('M60 1L65 1L60 7L65 7', 0, 0xFF6E5560, 1.6),
      ('M68 -8L72 -8L68 -3L72 -3', 0, 0xFF6E5560, 1.4),
    ],
    if (m == 'worried')
      ('M54 20Q57.5 25 54 27.5Q50.5 25 54 20Z', 0xFF7FA9C9, 0, 0.0),
  ];
  return k.dressed ? kiraMoved(all, 0, -kKiraLift) : all;
}

List<KiraShape> _cheeks(int c) => [
  for (final x in const [19.0, 45.0])
    (
      'M${_n(x + 3)} 45C${_n(x + 3)} 46.66 ${_n(x + 1.66)} 48 ${_n(x)} 48'
          'C${_n(x - 1.66)} 48 ${_n(x - 3)} 46.66 ${_n(x - 3)} 45'
          'C${_n(x - 3)} 43.34 ${_n(x - 1.66)} 42 ${_n(x)} 42'
          'C${_n(x + 1.66)} 42 ${_n(x + 3)} 43.34 ${_n(x + 3)} 45Z',
      c,
      0,
      0.0,
    ),
];

String _hex(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
String _op(int argb) => ((argb >> 24) / 255).toStringAsFixed(3);

/// The same shapes as SVG.
String kiraShapesSvg(List<KiraShape> shapes) {
  final b = StringBuffer();
  for (final (d, fill, line, w) in shapes) {
    b.write('<path d="$d" ');
    b.write(
      fill == 0
          ? 'fill="none"'
          : 'fill="${_hex(fill)}" fill-opacity="${_op(fill)}"',
    );
    if (line != 0) {
      b.write(
        ' stroke="${_hex(line)}" stroke-opacity="${_op(line)}" '
        'stroke-width="$w" stroke-linejoin="round" stroke-linecap="round"',
      );
    }
    b.write('/>');
  }
  return b.toString();
}

/// The highest point of [k] in the boat, in the frame Kira stands in (the
/// paper's own top is 5; smaller is higher).
double kiraTop(KiraLook k) {
  var top = k.dressed ? 5 - kKiraLift : 5.0;
  for (final s in _body) {
    final r = kKiraReach[k[s]];
    if (r != null) top = math.min(top, r.$2 - kKiraLift);
  }
  for (final s in const ['sail', 'bow']) {
    final r = kKiraReach[k[s]];
    if (r != null) top = math.min(top, r.$2);
  }
  return top;
}

/// The frame a dressed Kira is shown in, inside the box the mood's own frame
/// ([x], [y], [w], [h]) would fill: standing on the same line, a little
/// smaller when it holds something wide. Never under three quarters of its
/// size: the rest may reach outside the box.
(double, double, double, double) kiraFrame(
  KiraLook k,
  (double, double, double, double) frame,
) {
  final (_, y, w, h) = frame;
  var side = 32.0, top = y;
  for (final s in _body) {
    final r = kKiraReach[k[s]];
    if (r == null) continue;
    side = math.max(side, math.max(32 - r.$1, r.$3 - 32));
    top = math.min(top, r.$2 - 1);
  }
  final ratio = h / w, foot = y + h;
  final wide = math.min(
    math.max(w, math.max(side * 2, (foot - top) / ratio)),
    w * 1.34,
  );
  return (32 - wide / 2, foot - wide * ratio, wide, wide * ratio);
}
