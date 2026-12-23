// Kira, the receipt friend (app/kira.js). The drawings come from the web
// code (kira_art.g.dart); the web's CSS classes are turned into inline
// styles from the theme's tokens, so every theme colours Kira its own way.
// Decorative only: excluded from semantics.
//
// What the person dressed Kira in (kira_look.dart) shows wherever Kira does.
// Clothes they chose win over a season's.
//
// Rules carried over: the sempoa ("counting") means the phone's on-device
// AI and nothing else, so it draws only with ai: true; calm seasons never
// party; Kira never sits on a balance, a debt, a tax figure or a form.
import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';
import 'kira_art.g.dart';
import 'kira_look.dart';
import 'kira_paint.dart' show KiraWeather;
import 'kira_wear.g.dart';
import 'kira_seasons.dart';

/// happy, proud, sleepy, worried, party, counting, listening.
const kKiraMoodNames = [
  'happy',
  'proud',
  'sleepy',
  'worried',
  'party',
  'counting',
  'listening',
];

String _hex(Color c) {
  int ch(double v) => (v * 255).round().clamp(0, 255);
  return '#${[ch(c.r), ch(c.g), ch(c.b)].map((v) => v.toRadixString(16).padLeft(2, '0')).join()}';
}

/// The kf-* festive colours (styles.css "Kira festive"), light and dark.
Map<String, Color> _festive(bool dark) => {
  'red': Color(dark ? 0xFFD8483F : 0xFFC8322B),
  'gold': const Color(0xFFD9A43A),
  'gold-deep': const Color(0xFFA17722),
  'orange': const Color(0xFFEF8A22),
  'orange-hi': const Color(0xFFF8C27C),
  'green': const Color(0xFF2F7D4F),
  'leaf': const Color(0xFF4E8A3C),
  'songkok': Color(dark ? 0xFF2A2622 : 0xFF23201D),
  'songkok-hi': Color(dark ? 0xFF8B8279 : 0xFF5D564E),
  'songkok-edge': Color(dark ? 0xFF776E64 : 0xFF23201D),
  'fur': Color(dark ? 0xFFECE6DC : 0xFFFBF8F2),
  'fur-edge': Color(dark ? 0xFFB9B0A3 : 0xFFD8D0C3),
  'hardhat': const Color(0xFFF0BE2C),
  'hardhat-ridge': const Color(0xFFB88912),
  'flame': const Color(0xFFF4A42B),
  'pelita': const Color(0xFFB98C47),
  'diya': const Color(0xFFC0703A),
  'diya-hi': const Color(0xFFE8A874),
  'lotus': const Color(0xFFE2859F),
  'lotus-2': const Color(0xFFF2B6C6),
  'ketupat': const Color(0xFFD9C37C),
  'ketupat-line': const Color(0xFF8E7830),
  'saffron': const Color(0xFFEE8C1A),
  'marigold': const Color(0xFFF2C03A),
  'teal': const Color(0xFF1F7A8C),
  'magenta': const Color(0xFFB8336A),
  'bead-r': const Color(0xFFB8322B),
  'bead-y': const Color(0xFFE7B630),
  'bead-k': Color(dark ? 0xFF4A443E : 0xFF2A2622),
  'bead-w': const Color(0xFFF6F1E7),
  'flag-red': const Color(0xFFCC0001),
  'flag-white': const Color(0xFFFFFFFF),
  'flag-blue': const Color(0xFF010066),
  'flag-yellow': const Color(0xFFFFCC00),
};

/// The web's CSS rules for Kira, in source order (a later rule wins).
///
/// [paper] is a character's own paper, (fill, outline): its face stays dark
/// ink in every theme.
List<(String, Map<String, String>)> _rules(
  DuitfulColors c,
  bool dark, {
  (int, int)? paper,
}) {
  if (paper != null) {
    c = c.copyWith(
      cardSoft: Color(paper.$1),
      brand: Color(paper.$2),
      text: const Color(kKiraInk),
    );
  }
  final f = _festive(dark);
  final accent4 = Color(dark ? 0xFF86A8C6 : 0xFF5B7F9E);
  String h(Color x) => _hex(x);
  Map<String, String> fill(Color x, [double? op]) => {
    'fill': h(x),
    'fill-opacity': ?op?.toString(),
  };
  Map<String, String> line(Color x, double w, {double? op}) => {
    'stroke': h(x),
    'stroke-width': '$w',
    'stroke-linecap': 'round',
    'stroke-linejoin': 'round',
    'fill': 'none',
    'opacity': ?op?.toString(),
  };
  return [
    (
      'kira-body',
      {
        'fill': h(c.cardSoft),
        'stroke': h(c.brand),
        'stroke-width': '2.2',
        'stroke-linejoin': 'round',
      },
    ),
    ('kira-line', line(c.brand, 2.2, op: 0.45)),
    ('kira-eyes', fill(c.text)),
    ('kira-stroke', line(c.text, 2.2)),
    ('kira-mouth', fill(c.text)),
    ('kira-cheek', {...fill(c.brand), 'opacity': '0.28'}),
    ('kira-arm', line(c.brand, 2.4)),
    ('kira-spark', fill(c.accent3)),
    ('kira-z', {...fill(c.muted), 'font-weight': '700', 'font-size': '9'}),
    ('kira-z2', {'font-size': '7'}),
    ('kira-drop', fill(Color.lerp(c.card, accent4, 0.7)!)),
    ('kira-hat', {...fill(c.brand), 'opacity': '0.9'}),
    ('kira-pom', fill(c.accent3)),
    ('kc-c', fill(c.accent3)),
    ('kc-a', fill(c.brand)),
    ('kc-b', fill(c.accent)),
    ('kira-sp-back', fill(c.card)),
    ('kira-ear', line(c.brand, 2.2, op: 0.7)),
    ('ke-2', {'opacity': '0.4'}),
    ('kf-red', fill(f['red']!)),
    ('kf-santa', fill(f['red']!)),
    ('kf-red-line', line(f['red']!, 1.4)),
    ('kf-gold', fill(f['gold']!)),
    ('kf-gold-line', line(f['gold']!, 0.9)),
    (
      'kf-hat-gold',
      {
        'stroke': h(f['gold-deep']!),
        'stroke-width': '0.7',
        'stroke-linejoin': 'round',
      },
    ),
    ('kf-white', fill(const Color(0xFFFFFFFF))),
    ('kf-jewel', fill(f['red']!)),
    ('kf-green', fill(f['green']!)),
    ('kf-leaf', fill(f['leaf']!)),
    ('kf-leaf-line', line(f['leaf']!, 1.3)),
    ('kf-orange', fill(f['orange']!)),
    ('kf-orange-hi', {...fill(f['orange-hi']!), 'opacity': '0.8'}),
    (
      'kf-songkok',
      {
        ...fill(f['songkok']!),
        'stroke': h(f['songkok-edge']!),
        'stroke-width': '0.8',
        'stroke-linejoin': 'round',
      },
    ),
    ('kf-songkok-hi', line(f['songkok-hi']!, 0.9)),
    (
      'kf-fur',
      {...fill(f['fur']!), 'stroke': h(f['fur-edge']!), 'stroke-width': '0.7'},
    ),
    (
      'kf-hardhat',
      {
        ...fill(f['hardhat']!),
        'stroke': h(f['hardhat-ridge']!),
        'stroke-width': '0.7',
        'stroke-linejoin': 'round',
      },
    ),
    ('kf-hardhat-ridge', line(f['hardhat-ridge']!, 1)),
    ('kf-flame', fill(f['flame']!)),
    ('kf-wick', line(c.text, 0.9)),
    ('kf-pelita', fill(f['pelita']!)),
    ('kf-pelita-ring', line(Color.lerp(c.text, f['pelita']!, 0.6)!, 0.9)),
    ('kf-diya', fill(f['diya']!)),
    ('kf-diya-hi', line(f['diya-hi']!, 0.9)),
    ('kf-lotus', fill(f['lotus']!)),
    ('kf-lotus-2', fill(f['lotus-2']!)),
    (
      'kf-ketupat',
      {
        ...fill(f['ketupat']!),
        'stroke': h(f['ketupat-line']!),
        'stroke-width': '0.7',
        'stroke-linejoin': 'round',
      },
    ),
    ('kf-ketupat-line', line(f['ketupat-line']!, 0.7)),
    ('kf-string', line(c.muted, 0.6)),
    ('kf-tassel', line(f['red']!, 1.2)),
    ('kf-saffron', fill(f['saffron']!)),
    ('kf-marigold', fill(f['marigold']!)),
    ('kf-teal', fill(f['teal']!)),
    ('kf-magenta', fill(f['magenta']!)),
    ('kf-bead-r', fill(f['bead-r']!)),
    ('kf-bead-y', fill(f['bead-y']!)),
    ('kf-bead-k', fill(f['bead-k']!)),
    (
      'kf-bead-w',
      {
        ...fill(f['bead-w']!),
        'stroke': h(c.text),
        'stroke-opacity': '0.3',
        'stroke-width': '0.4',
      },
    ),
    ('kf-b1', fill(c.brand)),
    ('kf-b2', fill(c.accent3)),
    ('kf-b3', fill(c.accent)),
    ('kf-b4', fill(accent4)),
    ('kf-kolam', fill(f['gold']!)),
    ('kf-kolam-2', fill(f['lotus']!)),
    ('kf-kolam-line', {...line(c.brand, 0.7), 'stroke-opacity': '0.45'}),
    (
      'kf-flag-red',
      {
        ...fill(f['flag-red']!),
        'stroke': h(c.text),
        'stroke-opacity': dark ? '0.45' : '0.18',
        'stroke-width': '0.4',
      },
    ),
    ('kf-flag-white', fill(f['flag-white']!)),
    ('kf-flag-blue', fill(f['flag-blue']!)),
    ('kf-flag-yellow', fill(f['flag-yellow']!)),
    ('kf-pole', {...line(c.text, 1), 'stroke-opacity': '0.55'}),
  ];
}

final _tag = RegExp(r'class="([^"]+)"');

/// kiraSvg: the markup for [mood], dressed for [season], in [c]'s colours.
///
/// [look] is what the person dressed Kira in; [boat] draws it for the paper
/// boat, where it stands higher and what both hands hold is left to the boat.
String kiraSvgString(
  String mood, {
  required DuitfulColors c,
  required bool dark,
  bool wave = false,
  bool ai = false,
  KiraSeason? season,
  bool trim = false,
  bool shut = false,
  bool hat = true,
  KiraLook look = KiraLook.plain,
  bool boat = false,
}) {
  var m = kKiraMoodNames.contains(mood) ? mood : 'happy';
  if (m == 'counting' && !ai) m = 'happy';
  if (season != null && season.calm && m == 'party') m = 'proud';
  if (look.dressed) season = null;
  if (boat && look.dressed) {
    final (x, y, w, h) = _frame(kKiraMoods[m]!.$1);
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="$x $y $w $h">'
        '${kiraShapesSvg(kiraInBoat(m, look))}</svg>';
  }
  final p = season == null ? null : kKiraProps[season.propsKey];
  String under = '', inner = '', front = '';
  var head = false;
  if (p != null) {
    if (m == 'counting') {
      inner = p.$5;
      head = true;
    } else {
      (under, inner, front, head, _) = p;
    }
  }
  final key = m == 'happy' && wave
      ? 'happy+wave'
      : m == 'party' &&
            (!hat || look['head'] != null || (head && inner.isNotEmpty))
      ? 'party+nohat'
      : m;
  final (vb0, body0) = kKiraMoods[key]!;
  // KiraFace: one frame for every mood, and only what sits on the paper.
  var vb = trim ? '0 -14 64 96' : vb0;
  var body = body0;
  if (trim) {
    body = body.replaceAll(KiraFace._loose, '').replaceAll(KiraFace._arm, '');
  }
  if (shut) {
    body = body.replaceAll(
      '<circle cx="24" cy="38" r="2.8"/><circle cx="40" cy="38" r="2.8"/>',
      '<rect x="20.8" y="37.6" width="6.4" height="1.6" rx=".8"/>'
          '<rect x="36.8" y="37.6" width="6.4" height="1.6" rx=".8"/>',
    );
  }
  if (inner.isNotEmpty || under.isNotEmpty || front.isNotEmpty) {
    body = under + body.replaceFirst(kKiraBody, kKiraBody + inner) + front;
  }
  if (look.onKira) {
    // Counting and listening have their hands full already.
    final busy = m == 'counting' || m == 'listening';
    if (busy) look = look.put('hand', null).put('wrist', null);
    body = _dress(body, m, look, wave: wave, arms: !trim && !busy);
    if (!trim) {
      final (x, y, w, h) = kiraFrame(look, _frame(vb));
      vb = [x, y, w, h].map((v) => v.toStringAsFixed(2)).join(' ');
    }
  }
  // .kf-hat .kf-gold has its own outline.
  body = body.replaceAllMapped(
    RegExp(r'<g class="kf-hat">.*?</g>'),
    (x) => x[0]!.replaceAll('class="kf-gold"', 'class="kf-gold kf-hat-gold"'),
  );
  body = body.replaceAll('currentColor', _hex(c.brandInk));
  // Sunglasses are as dark as Kira's own paper in the dark themes, where
  // they would swallow the face: there Kira keeps the light receipt, as on
  // the boat.
  final rules = _rules(
    c,
    dark,
    paper:
        look.paperColours ??
        (dark && look.wear['eyes'] == 'shades' ? kKiraReceipt : null),
  );
  body = body.replaceAllMapped(_tag, (x) {
    final cls = x[1]!.split(' ').toSet();
    final style = <String, String>{};
    for (final (name, props) in rules) {
      if (cls.contains(name)) style.addAll(props);
    }
    if (style.isEmpty) return '';
    return 'style="${style.entries.map((e) => '${e.key}:${e.value}').join(';')}"';
  });
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="$vb">$body</svg>';
}

(double, double, double, double) _frame(String viewBox) {
  final v = viewBox.split(' ').map(double.parse).toList();
  return (v[0], v[1], v[2], v[3]);
}

final _cheekMark = RegExp(r'<circle class="kira-cheek"[^>]*/>');
const _lineMark = '<path class="kira-line" d="M17 16h22M17 23h14"/>';

/// [body] with [look] on: what's behind goes first, the clothes over the
/// paper and under the face, then glasses, hat and what's held.
String _dress(
  String body,
  String mood,
  KiraLook look, {
  required bool wave,
  required bool arms,
}) {
  String on(List<String> slots) => kiraShapesSvg(kiraWearing(look, slots));
  final printed = kKiraPapers[look.paper];
  // Kira's own arms take the theme's colour, so they are drawn by class.
  String limb(List<KiraShape> l) =>
      [for (final (d, _, _, _) in l) '<path class="kira-arm" d="$d"/>'].join();
  if (look.dressed && arms) {
    body = body.replaceAll(RegExp('<path class="kira-arm[^>]*/>'), '');
  }
  final cheeks = _cheekMark.allMatches(body).map((x) => x[0]).join();
  body = body.replaceAll(_cheekMark, '');
  if (printed != null) {
    body = body.replaceFirst(_lineMark, kiraShapesSvg(printed.$3));
  }
  // The clothes go in right after the paper and what is printed on it.
  final edge = RegExp('<path class="kira-body"[^>]*/>').firstMatch(body)!;
  final line = printed == null
      ? edge.end + (body.startsWith(_lineMark, edge.end) ? _lineMark.length : 0)
      : edge.end + kiraShapesSvg(printed.$3).length;
  final worn =
      '${look.dressed && arms ? limb(kiraArms(look, mood, 0, wave: wave)) : ''}'
      '${on(const ['wrist', 'outfit', 'neck'])}$cheeks';
  final both = kiraBothHands(look, 0);
  return on(const ['back']) +
      body.substring(0, line) +
      worn +
      body.substring(line) +
      on(const ['eyes', 'head']) +
      (look.twoHands
          ? kiraShapesSvg(kKiraWear[look['hand']!]!) +
                limb(both.sublist(both.length - 2))
          : on(const ['hand']));
}

/// Kira's drawing alone, still, for a scene that moves Kira itself (Kira's
/// story): no arms, no loose confetti and nothing on Kira's head that the
/// person didn't put there, neither a season's outfit nor the party hat,
/// which look flat beside the 3D scenes.
/// [shut] closes the eyes for a blink. Fills its box from the top of the
/// tallest mood down, so every mood stands on the same line.
class KiraFace extends StatelessWidget {
  const KiraFace({super.key, required this.mood, this.shut = false});

  final String mood;
  final bool shut;

  static final _arm = RegExp(r'<path[^>]*d="M(?:57 3|7 3)\d[^"]*"[^>]*/>');
  static final _loose = RegExp(
    r'<g class="kira-confetti">.*?</g>|<path class="kira-spark[^>]*/>',
  );

  @override
  Widget build(BuildContext context) {
    final svg = kiraSvgString(
      mood,
      c: DuitfulColors.of(context),
      dark: Theme.of(context).brightness == Brightness.dark,
      trim: true,
      shut: shut,
      hat: false,
      look: KiraScope.lookOf(context).at(KiraRoom.story),
    );
    return SvgPicture.string(
      svg,
      allowDrawingOutsideViewBox: true,
      clipBehavior: Clip.none,
    );
  }
}

/// Festive Kira on this device (Settings → Appearance; the web's
/// `duitful.festiveKira`) and the date the season is read for.
class KiraScope extends InheritedWidget {
  const KiraScope({
    super.key,
    required this.festive,
    required this.today,
    this.look = KiraLook.plain,
    this.weather = KiraWeather.fine,
    this.weatherNote = '',
    required super.child,
  });

  /// The sky over the picked city; fine when none is picked.
  final KiraWeather weather;

  /// Which city, what it's doing and whose forecast it is; '' when none.
  final String weatherNote;

  /// What the person dressed Kira in.
  final KiraLook look;
  final bool festive;
  final DateTime today;

  static KiraScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KiraScope>();

  static KiraWeather weatherOf(BuildContext context) =>
      maybeOf(context)?.weather ?? KiraWeather.fine;

  static String weatherNoteOf(BuildContext context) =>
      maybeOf(context)?.weatherNote ?? '';

  static KiraLook lookOf(BuildContext context) =>
      maybeOf(context)?.look ?? KiraLook.plain;

  /// Today's season, or null (festive off, or an ordinary day).
  static KiraSeason? seasonOf(BuildContext context) {
    final s = maybeOf(context);
    final on = s?.festive ?? true;
    if (!on) return null;
    return kiraSeasonFor(kiraIso(s?.today ?? DateTime.now()));
  }

  @override
  bool updateShouldNotify(KiraScope old) =>
      old.festive != festive ||
      old.look != look ||
      old.weather != weather ||
      old.weatherNote != weatherNote ||
      kiraIso(old.today) != kiraIso(today);
}

/// Kira on screen. [idle] floats gently (empty states, the welcome);
/// [moment] plays the mood once as it appears. [plain] skips the season.
class Kira extends StatefulWidget {
  const Kira({
    super.key,
    this.mood = 'happy',
    this.width = 44,
    this.idle = false,
    this.moment = false,
    this.wave = false,
    this.ai = false,
    this.plain = false,
    this.season,
    this.look,
    this.boat = false,
  });

  final String mood;
  final double width;
  final bool idle;
  final bool moment;
  final bool wave;
  final bool ai;
  final bool plain;

  /// A season of the caller's own (else today's, through [KiraScope]).
  final KiraSeason? season;

  /// A look of the caller's own (else the person's, through [KiraScope]).
  final KiraLook? look;

  /// Sitting in the paper boat (water_scene.dart), which draws the rest.
  final bool boat;

  @override
  State<Kira> createState() => _KiraState();
}

class _KiraState extends State<Kira> with TickerProviderStateMixin {
  late final _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );
  late final _once = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  // A tap on Kira: squish and spring back (kiraTap, ~0.5s).
  late final _tap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  bool _started = false;

  void _onTap(PointerDownEvent _) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    if (widget.mood == 'counting' || widget.mood == 'listening') return;
    if (_tap.isAnimating) return;
    _tap.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final motion = !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (!motion) return;
    if (widget.idle ||
        widget.mood == 'counting' ||
        widget.mood == 'listening') {
      _loop.repeat(count: 3); // a few slow floats, then rest
    }
    if (widget.moment) _once.forward();
  }

  @override
  void didUpdateWidget(Kira old) {
    super.didUpdateWidget(old);
    final motion = !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (motion && widget.moment && old.mood != widget.mood) {
      _once.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    _once.dispose();
    _tap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final season = widget.plain
        ? null
        : (widget.season ?? KiraScope.seasonOf(context));
    final look = widget.look ?? KiraScope.lookOf(context);
    final svg = kiraSvgString(
      widget.mood,
      c: c,
      dark: dark,
      wave: widget.wave,
      ai: widget.ai,
      season: season,
      look: widget.boat ? look : look.at(kiraRoomFor(widget.width)),
      boat: widget.boat,
    );
    final vb = RegExp(r'viewBox="([^"]+)"').firstMatch(svg)![1]!.split(' ');
    final ratio = double.parse(vb[3]) / double.parse(vb[2]);
    final mood = widget.mood;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: Listenable.merge([_loop, _once, _tap]),
        builder: (context, child) {
          final t = _loop.value * 2 * math.pi;
          final o = _once.isAnimating ? _once.value : 1.0;
          var dy = _loop.isAnimating
              ? -math.sin(t) * widget.width * 0.035
              : 0.0;
          var rot = 0.0, scale = 1.0;
          if (_once.isAnimating) {
            final k = math.sin(o * math.pi);
            switch (mood) {
              case 'party':
                rot = math.sin(o * 4 * math.pi) * 0.12 * (1 - o);
                dy -= k * widget.width * 0.12;
              case 'worried':
                rot = math.sin(o * 6 * math.pi) * 0.05 * (1 - o);
              case 'proud':
                dy -= k * widget.width * 0.1;
              default:
                scale = 1 + 0.06 * k;
            }
          }
          // kira-squish: wide and short, then tall, then rest.
          var sx = 1.0, sy = 1.0;
          if (_tap.isAnimating) {
            final v = _tap.value;
            if (v < 0.22) {
              final k = v / 0.22;
              sx = 1 + 0.12 * k;
              sy = 1 - 0.16 * k;
            } else if (v < 0.48) {
              final k = (v - 0.22) / 0.26;
              sx = 1.12 - 0.18 * k;
              sy = 0.84 + 0.26 * k;
              dy -= 3 * k;
            } else {
              final k = Curves.easeOut.transform((v - 0.48) / 0.52);
              sx = 0.94 + 0.06 * k;
              sy = 1.1 - 0.1 * k;
              dy -= 3 * (1 - k);
            }
          }
          return Transform.translate(
            offset: Offset(0, dy),
            child: Transform.rotate(
              angle: rot,
              alignment: Alignment.bottomCenter,
              child: Transform(
                alignment: Alignment.bottomCenter,
                transform: Matrix4.diagonal3Values(scale * sx, scale * sy, 1),
                child: child,
              ),
            ),
          );
        },
        // A Listener, not a tap: the button Kira sits on keeps its tap.
        child: Listener(
          onPointerDown: _onTap,
          child: SizedBox(
            width: widget.width,
            height: widget.width * ratio,
            child: SvgPicture.string(
              svg,
              key: ValueKey(svg.hashCode),
              // A cape or a telescope may reach a little past the box.
              allowDrawingOutsideViewBox: look.onKira,
              clipBehavior: look.onKira ? Clip.none : Clip.hardEdge,
            ),
          ),
        ),
      ),
    );
  }
}
