// Kira's story: full-screen slides for a month or a year
// (story_facts.dart). Each slide is one bold colour from the theme with
// shapes drifting behind, a kicker that slides in, a big figure that counts
// up, a line that pops, and Kira reacting. Tap the right side for the next
// slide, the left for the one before, hold to pause; ✕ closes. Share sends
// the slide on screen as a story-sized picture with a small duitful.app tag.
// Never an amount: only days and whole percentages.
//
// Reduced motion: no drift, no count-up, no auto-advance; each slide shows
// its end state at once.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../i18n.dart';
import '../kira/kira.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/glyphs.dart';
import 'story_facts.dart';

/// Sends a picture through the phone's share sheet; tests swap it.
typedef StorySharer = Future<void> Function(String path, String text);

StorySharer storySharer = (path, text) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(path, mimeType: 'image/png')],
      text: text,
    ),
  );
};

/// Where the picture is written; tests swap it.
Future<Directory> Function() storyTempDir = getTemporaryDirectory;

/// How long a slide stays before the next one.
const kStorySlideTime = Duration(milliseconds: 5600);

Future<void> openStory(BuildContext context, StoryFacts facts) =>
    openStorySlides(
      context,
      storySlides(facts),
      shareText: tr('My {period} with Kira on Duitful', {
        'period': facts.label,
      }),
    );

/// Plays any [slides] (a milestone, Kira's progress) with the same motion
/// and Share. [first] picks the first slide's colour.
Future<void> openStorySlides(
  BuildContext context,
  List<StorySlide> slides, {
  required String shareText,
  int first = 0,
}) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    opaque: true,
    transitionDuration: DuitfulMotion.sheetIn,
    reverseTransitionDuration: DuitfulMotion.sheetOut,
    pageBuilder: (_, _, _) =>
        StoryPage(slides: slides, shareText: shareText, first: first),
    transitionsBuilder: (context, a, _, child) {
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        return child;
      }
      final t = CurvedAnimation(parent: a, curve: DuitfulMotion.arrive);
      return FadeTransition(
        opacity: t,
        child: ScaleTransition(
          scale: Tween(begin: 0.94, end: 1.0).animate(t),
          child: child,
        ),
      );
    },
  ),
);

/// What one slide says.
class StorySlide {
  const StorySlide({
    required this.kind,
    required this.kicker,
    this.count,
    this.suffix = '',
    this.big,
    required this.line,
    required this.mood,
  });
  final StorySlideKind kind;
  final String kicker;

  /// A figure that counts up ([suffix] after it, e.g. "%")…
  final int? count;
  final String suffix;

  /// …or a few big words.
  final String? big;
  final String line;
  final String mood;
}

/// The words of every slide, in order.
List<StorySlide> storySlides(StoryFacts f) => [
  for (final k in f.slides) _slide(f, k),
];

StorySlide _slide(StoryFacts f, StorySlideKind k) => switch (k) {
  StorySlideKind.intro => StorySlide(
    kind: k,
    kicker: tr("Kira's story"),
    big: f.label,
    line: f.year ? tr('Your year with Kira') : tr('Your month with Kira'),
    mood: 'happy',
  ),
  StorySlideKind.logged => StorySlide(
    kind: k,
    kicker: tr('You checked in on'),
    count: f.daysLogged,
    line: trn(f.daysLogged, 'day, out of {total}', 'days, out of {total}', {
      'total': f.daysInRange,
    }),
    mood: 'happy',
  ),
  StorySlideKind.streak => StorySlide(
    kind: k,
    kicker: tr('Your longest streak'),
    count: f.bestStreak,
    line: tr('days in a row. One day at a time.'),
    mood: 'proud',
  ),
  StorySlideKind.debt => StorySlide(
    kind: k,
    kicker: f.year ? tr('This year you cleared') : tr('This month you cleared'),
    count: f.debtPct,
    suffix: '%',
    line: tr('of your debt. Keep chipping away.'),
    mood: 'proud',
  ),
  StorySlideKind.debtFree => StorySlide(
    kind: k,
    kicker: tr('You did it'),
    big: tr('Debt-free'),
    line: tr('Every debt you tracked is at zero.'),
    mood: 'party',
  ),
  StorySlideKind.top => StorySlide(
    kind: k,
    kicker: tr('Your top spending'),
    big: f.topCategory,
    line: tr('{pct}% of everything you spent', {'pct': f.topPct}),
    mood: 'happy',
  ),
  StorySlideKind.kept => StorySlide(
    kind: k,
    kicker: tr('You kept'),
    count: f.keptPct,
    suffix: '%',
    line: tr('of what came in'),
    mood: 'proud',
  ),
  StorySlideKind.persona => StorySlide(
    kind: k,
    kicker: tr('Your money personality'),
    big: tr(f.persona.title),
    line: tr(f.persona.line),
    mood: 'party',
  ),
  // Played on their own (milestone_ui.dart, debt_pet_card.dart).
  StorySlideKind.milestone ||
  StorySlideKind.pet => _slide(f, StorySlideKind.outro),
  StorySlideKind.outro => StorySlide(
    kind: k,
    kicker: f.year ? tr("That's your year") : tr("That's your month"),
    big: tr('Keep going'),
    line: tr('Share your story. Amounts always stay private.'),
    mood: 'party',
  ),
};

/// The slide's colour: the theme's own colours in turn, each a clearly
/// different hue, bold and full screen. Never the danger red: red means
/// trouble in Duitful.
Color storyColor(DuitfulColors c, int i) {
  final all = storyPalette(c);
  return all[i % all.length];
}

List<Color> storyPalette(DuitfulColors c) {
  final out = <Color>[];
  for (final x in [
    c.primary,
    c.brand,
    c.accent3,
    c.accent,
    c.gain,
    c.warn,
    c.brandInk,
  ]) {
    final h = HSLColor.fromColor(x);
    if (h.saturation < 0.2) continue;
    final near = out.any((y) {
      final d = (HSLColor.fromColor(y).hue - h.hue).abs();
      return math.min(d, 360 - d) < 28;
    });
    if (!near) out.add(x);
  }
  return out.isEmpty ? [c.primary, c.brand] : out;
}

/// Ink on [bg]: the theme's lighter or darker end, whichever reads.
Color storyInk(DuitfulColors c, Color bg) {
  final lightEnd = c.bg.computeLuminance() > c.text.computeLuminance()
      ? c.bg
      : c.text;
  final darkEnd = identical(lightEnd, c.bg) ? c.text : c.bg;
  return _contrast(lightEnd, bg) >= _contrast(darkEnd, bg) ? lightEnd : darkEnd;
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

class StoryPage extends StatefulWidget {
  const StoryPage({
    super.key,
    required this.slides,
    required this.shareText,
    this.first = 0,
  });
  final List<StorySlide> slides;

  /// The words that go with a shared picture (never an amount).
  final String shareText;

  /// The first slide's colour in the palette.
  final int first;

  @override
  State<StoryPage> createState() => _StoryPageState();
}

class _StoryPageState extends State<StoryPage> with TickerProviderStateMixin {
  List<StorySlide> get _slides => widget.slides;
  late final _clock =
      AnimationController(vsync: this, duration: kStorySlideTime)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _next();
        });
  late final _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  );
  final _shot = GlobalKey();
  int _i = 0;
  bool _sharing = false;

  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still) {
      _drift.stop();
      _clock.stop();
    } else {
      if (!_drift.isAnimating) _drift.repeat();
      if (!_clock.isAnimating && !_sharing) _clock.forward();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _drift.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i < 0) i = 0;
    if (i >= _slides.length) {
      _clock.stop();
      setState(() => _i = _slides.length - 1);
      return;
    }
    setState(() => _i = i);
    _clock.value = 0;
    if (!_still && !_sharing) _clock.forward();
  }

  void _next() => _go(_i + 1);

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    _clock.stop();
    try {
      final box = _shot.currentContext?.findRenderObject();
      if (box is! RenderRepaintBoundary) return;
      // Story size: 1080 wide.
      final ratio = 1080 / box.size.width;
      final img = await box.toImage(pixelRatio: ratio);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (bytes == null) return;
      final dir = await storyTempDir();
      final f = File('${dir.path}/duitful-story-${_i + 1}.png');
      await f.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      await storySharer(f.path, widget.shareText);
    } catch (_) {
      // Nothing to say: the share sheet simply didn't open.
    } finally {
      if (mounted) {
        setState(() => _sharing = false);
        if (!_still && _i < _slides.length - 1) _clock.forward();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final bg = storyColor(c, _i + widget.first);
    final ink = storyInk(c, bg);
    final s = _slides[_i];
    return Scaffold(
      key: const Key('story-page'),
      backgroundColor: bg,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final w = MediaQuery.sizeOf(context).width;
          d.localPosition.dx < w / 3 ? _go(_i - 1) : _next();
        },
        onLongPressStart: (_) => _clock.stop(),
        onLongPressEnd: (_) {
          if (!_still) _clock.forward();
        },
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                key: _shot,
                child: _SlideView(
                  key: ValueKey('story-slide-$_i'),
                  slide: s,
                  bg: bg,
                  ink: ink,
                  drift: _drift,
                  still: _still,
                ),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      DuitfulSpace.s12,
                      DuitfulSpace.s8,
                      DuitfulSpace.s4,
                      0,
                    ),
                    child: Row(
                      children: [
                        for (var k = 0; k < _slides.length; k++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: _Bar(
                                key: Key('story-bar-$k'),
                                value: k < _i
                                    ? const AlwaysStoppedAnimation(1.0)
                                    : k == _i
                                    ? (_still
                                          ? const AlwaysStoppedAnimation(1.0)
                                          : _clock)
                                    : const AlwaysStoppedAnimation(0.0),
                                ink: ink,
                              ),
                            ),
                          ),
                        Semantics(
                          button: true,
                          label: tr('Close'),
                          child: IconButton(
                            key: const Key('story-close'),
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: GlyphIcon(Glyph.close, size: 22, color: ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.only(bottom: DuitfulSpace.s16),
                    child: _ShareButton(
                      ink: ink,
                      bg: bg,
                      busy: _sharing,
                      onTap: _share,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({super.key, required this.value, required this.ink});
  final Animation<double> value;
  final Color ink;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 3,
    child: AnimatedBuilder(
      animation: value,
      builder: (_, _) => ClipRRect(
        borderRadius: DuitfulRadii.pillAll,
        child: LinearProgressIndicator(
          value: value.value,
          minHeight: 3,
          backgroundColor: ink.withValues(alpha: 0.28),
          valueColor: AlwaysStoppedAnimation(ink),
        ),
      ),
    ),
  );
}

class _ShareButton extends StatelessWidget {
  const _ShareButton({
    required this.ink,
    required this.bg,
    required this.busy,
    required this.onTap,
  });
  final Color ink, bg;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      button: true,
      child: GestureDetector(
        key: const Key('story-share'),
        onTap: busy ? null : onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 140),
          padding: const EdgeInsets.symmetric(
            horizontal: DuitfulSpace.s24,
            vertical: DuitfulSpace.s12,
          ),
          decoration: BoxDecoration(
            color: ink,
            borderRadius: DuitfulRadii.pillAll,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GlyphIcon(Glyph.send, size: 18, color: bg),
              const SizedBox(width: DuitfulSpace.s8),
              Text(
                tr('Share'),
                style: DuitfulType.label(
                  c,
                  size: 16,
                  weight: FontWeight.w600,
                  color: bg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One slide: the drifting shapes, the words, Kira and the tag. This is
/// what a share captures.
class _SlideView extends StatefulWidget {
  const _SlideView({
    super.key,
    required this.slide,
    required this.bg,
    required this.ink,
    required this.drift,
    required this.still,
  });
  final StorySlide slide;
  final Color bg, ink;
  final Animation<double> drift;
  final bool still;

  @override
  State<_SlideView> createState() => _SlideViewState();
}

class _SlideViewState extends State<_SlideView>
    with SingleTickerProviderStateMixin {
  late final _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.still) {
      _in.value = 1;
    } else {
      _in.forward();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  /// [a]..[b] of the entrance, eased.
  Animation<double> _part(
    double a,
    double b, [
    Curve curve = Curves.easeOutCubic,
  ]) => CurvedAnimation(
    parent: _in,
    curve: Interval(a, b, curve: curve),
  );

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final s = widget.slide;
    final ink = widget.ink;
    final kicker = _part(0, 0.35);
    final figure = _part(0.12, 0.75);
    final line = _part(0.45, 0.85, Curves.easeOutBack);
    final kira = _part(0.55, 1, Curves.easeOutBack);

    final bigStyle = DuitfulType.figure(
      c,
      size: s.count != null ? 120 : 56,
      weight: FontWeight.w600,
      color: ink,
    ).copyWith(height: 1.05, letterSpacing: s.count != null ? -4 : -1.2);

    return ColoredBox(
      color: widget.bg,
      child: Stack(
        children: [
          Positioned.fill(
            child: widget.still
                ? CustomPaint(painter: _Shapes(0, ink, s.kind.index))
                : AnimatedBuilder(
                    animation: widget.drift,
                    builder: (_, _) => CustomPaint(
                      painter: _Shapes(widget.drift.value, ink, s.kind.index),
                    ),
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                DuitfulSpace.s32,
                DuitfulSpace.s48,
                DuitfulSpace.s32,
                DuitfulSpace.s24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Spacer(flex: 2),
                  _Rise(
                    t: kicker,
                    dy: 24,
                    child: Text(
                      s.kicker,
                      key: const Key('story-kicker'),
                      style: DuitfulType.label(
                        c,
                        size: 20,
                        weight: FontWeight.w500,
                        color: ink,
                      ),
                    ),
                  ),
                  const SizedBox(height: DuitfulSpace.s8),
                  _Rise(
                    t: figure,
                    dy: 40,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: s.count != null
                          ? AnimatedBuilder(
                              animation: figure,
                              builder: (_, _) => Text(
                                '${(s.count! * figure.value).round()}${s.suffix}',
                                key: const Key('story-figure'),
                                style: bigStyle,
                              ),
                            )
                          : ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 320),
                              child: Text(
                                s.big ?? '',
                                key: const Key('story-figure'),
                                style: bigStyle,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: DuitfulSpace.s12),
                  AnimatedBuilder(
                    animation: line,
                    builder: (_, child) => Opacity(
                      opacity: line.value.clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: 0.85 + 0.15 * line.value,
                        alignment: Alignment.centerLeft,
                        child: child,
                      ),
                    ),
                    child: Text(
                      s.line,
                      key: const Key('story-line'),
                      style: DuitfulType.body(
                        c,
                        size: 20,
                      ).copyWith(color: ink, height: 1.35),
                    ),
                  ),
                  const Spacer(flex: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      AnimatedBuilder(
                        animation: kira,
                        builder: (_, child) => Transform.translate(
                          offset: Offset(0, 60 * (1 - kira.value)),
                          child: Opacity(
                            opacity: kira.value.clamp(0.0, 1.0),
                            child: child,
                          ),
                        ),
                        child: Kira(
                          key: const Key('story-kira'),
                          mood: s.mood,
                          width: 128,
                          idle: !widget.still,
                          moment: !widget.still,
                          wave: s.kind == StorySlideKind.intro,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'duitful.app',
                        key: const Key('story-tag'),
                        style: DuitfulType.label(
                          c,
                          size: 14,
                          weight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ],
                  ),
                  // Room for the Share button, which isn't in the picture.
                  const SizedBox(height: 64),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Slides [child] up by [dy] and fades it in as [t] runs.
class _Rise extends StatelessWidget {
  const _Rise({required this.t, required this.dy, required this.child});
  final Animation<double> t;
  final double dy;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: t,
    builder: (_, child) => Transform.translate(
      offset: Offset(0, dy * (1 - t.value)),
      child: Opacity(opacity: t.value.clamp(0.0, 1.0), child: child),
    ),
    child: child,
  );
}

/// Soft shapes drifting behind the words: discs, rings and a pill, in the
/// ink at low strength. [t] runs 0..1 and loops; [seed] varies the layout.
class _Shapes extends CustomPainter {
  _Shapes(this.t, this.ink, this.seed);
  final double t;
  final Color ink;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(seed * 7919 + 17);
    final fill = Paint()..color = ink.withValues(alpha: 0.10);
    final ring = Paint()
      ..color = ink.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10;
    for (var i = 0; i < 6; i++) {
      final bx = r.nextDouble() * size.width;
      final by = r.nextDouble() * size.height;
      final rad = size.width * (0.12 + r.nextDouble() * 0.22);
      final phase = r.nextDouble() * math.pi * 2;
      final a = t * math.pi * 2 + phase;
      final o = Offset(
        bx + math.sin(a) * 28,
        by + math.cos(a * (i.isEven ? 1 : -1)) * 36,
      );
      switch (i % 3) {
        case 0:
          canvas.drawCircle(o, rad, fill);
        case 1:
          canvas.drawCircle(o, rad * 0.7, ring);
        default:
          canvas.save();
          canvas.translate(o.dx, o.dy);
          canvas.rotate(a * 0.25);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset.zero,
                width: rad * 2.2,
                height: rad * 0.8,
              ),
              Radius.circular(rad * 0.4),
            ),
            fill,
          );
          canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_Shapes old) =>
      old.t != t || old.ink != ink || old.seed != seed;
}

/// Timer-free helper for tests: the slides of [facts] as text.
List<String> storyTexts(StoryFacts facts) => [
  for (final s in storySlides(facts))
    '${s.kicker} | ${s.count != null ? '${s.count}${s.suffix}' : s.big} | ${s.line}',
];
