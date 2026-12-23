// Kira's story: full-screen slides for a month or a year
// (story_facts.dart). Each slide is one bold colour from the theme with its
// words at the top and a 3D scene of its own below (story_scenes.dart) that
// shows what the figure means, with Kira acting in it; the figure counts in
// step with the scene. One slide turns to the next like the sides of a cube.
// Tap the right side for the next slide, the left for the one before, hold
// to pause; ✕ closes. Share plays the slide on screen through once and sends
// it as a short video with its sounds and a small duitful.app tag, made on
// the phone (story_video.dart); a phone that can't make one sends the settled
// slide as a picture. Never an amount: only days and whole percentages.
// Kira's sound opens the story, its hit on the first slide's big moment, and
// comes back when every debt is gone; the scenes have small sounds of their
// own, timed to what moves (story_sounds.dart). The speaker by the ✕ is the
// Settings switch for both.
//
// Reduced motion: no scene motion, no count-up, no turn, no auto-advance;
// each slide shows its end state at once, and Share sends that picture.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../haptics.dart';
import '../i18n.dart';
import '../kira/kira.dart';
import '../sound/sounds.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/glyphs.dart';
import 'story_3d.dart' show mix, seg;
import 'story_facts.dart';
import 'story_scene.dart';
import 'story_scenes.dart';
import 'story_sounds.dart';
import 'story_video.dart';

/// Sends a video or picture through the phone's share sheet; tests swap it.
typedef StorySharer = Future<void> Function(String path, String text);

StorySharer storySharer = (path, text) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile(
          path,
          mimeType: path.endsWith('.mp4') ? 'video/mp4' : 'image/png',
        ),
      ],
      text: text,
    ),
  );
};

/// Where the video or picture is written; tests swap it.
Future<Directory> Function() storyTempDir = getTemporaryDirectory;

/// How long a slide stays before the next one.
const kStorySlideTime = Duration(milliseconds: 6400);

/// How long one slide takes to turn to the next.
const kStoryTurnTime = Duration(milliseconds: 620);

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
    this.scene,
    this.total,
    this.marks,
    this.start,
    this.persona,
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

  /// What the scene shows, where it isn't [count]: a whole percentage.
  final int? scene;

  /// Days in the period, and which of them had a check-in.
  final int? total;
  final List<bool>? marks;

  /// The period's first day (ISO).
  final String? start;

  /// The money personality's id.
  final String? persona;

  SceneData get sceneData => SceneData(
    kind: kind,
    count: scene ?? count ?? 0,
    total: total,
    marks: marks,
    start: start,
    persona: persona,
  );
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
    total: f.daysInRange,
    marks: f.dayMarks,
    start: f.start,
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
    // The stored name is the English one; a category of their own has no
    // translation and shows as typed.
    big: f.topCategory == null ? null : tr(f.topCategory!),
    line: tr('{pct}% of everything you spent', {'pct': f.topPct}),
    mood: 'happy',
    scene: f.topPct,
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
    persona: f.persona.id,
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

  /// The words that go with a shared slide (never an amount).
  final String shareText;

  /// The first slide's colour in the palette.
  final int first;

  @override
  State<StoryPage> createState() => _StoryPageState();
}

class _StoryPageState extends State<StoryPage> with TickerProviderStateMixin {
  List<StorySlide> get _slides => widget.slides;

  /// Seconds into the slide on screen: the scene, the figure and the bar all
  /// read this one clock.
  var _time = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  /// 0 as a slide starts to turn in, 1 once it is square on.
  late final _turn = AnimationController(
    vsync: this,
    duration: kStoryTurnTime,
    value: 1,
  );

  /// The slide turning away, stopped where it was.
  int? _from;
  ValueNotifier<double>? _fromTime;
  bool _forward = true;

  /// One picture frame per slide.
  late final _shots = [for (final _ in _slides) GlobalKey()];
  int _i = 0;
  bool _sharing = false, _held = false;

  /// How much of the video being shared is made, 0 to 1.
  final _made = ValueNotifier<double?>(null);

  /// The app went to the back while a video was being made.
  bool _leftIt = false;

  /// No sound outlives the app going to the back.
  late final AppLifecycleListener _life;
  bool _away = false;

  /// Each slide's sounds, once mixed.
  final _tracks = <int, SceneTrack>{};
  final _mixing = <int>{};

  /// Whether this slide's sounds have been set going.
  bool _rattling = false;

  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  static final _slideSeconds = kStorySlideTime.inMilliseconds / 1000;

  @override
  void initState() {
    super.initState();
    _turn.addStatusListener((s) {
      if (s == AnimationStatus.completed) _landed();
    });
    _life = AppLifecycleListener(
      onHide: () {
        _away = true;
        _leftIt = true;
        _quiet();
      },
      onShow: () {
        _away = false;
        // The time spent away is not story time: the next tick only sets
        // the clock, so coming back never jumps to the next slide.
        _back = true;
      },
    );
    unawaited(Sounds.warmSurface());
    _mix(0);
    _mix(1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still) {
      _ticker.stop();
      _turn.value = 1;
      _time.value = kStoryPose;
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _quiet();
    _life.dispose();
    _ticker.dispose();
    _turn.dispose();
    _time.dispose();
    _fromTime?.dispose();
    _made.dispose();
    super.dispose();
  }

  /// Just back from another app (or the share sheet).
  bool _back = false;

  void _tick(Duration now) {
    final dt = _back ? 0.0 : (now - _last).inMicroseconds / 1e6;
    _back = false;
    _last = now;
    if (_held || _sharing) return;
    final was = _time.value, is_ = was + dt;
    _time.value = is_;
    final kind = _slides[_i].kind;
    for (final b in sceneBeats(kind)) {
      if (was < b && is_ >= b) Haptics.selection();
    }
    final sound = _soundAt(_i);
    if (sound != null && was <= sound && is_ > sound) _sing();
    _rattle(is_);
    final big = sceneLanding(kind);
    if (was < big && is_ >= big) _landing(kind);
    // The last slide stays, its scene still going.
    if (is_ >= _slideSeconds && _i < _slides.length - 1) _next();
  }

  /// The slide's big moment, once each time it plays, as Kira lands or the
  /// block bursts ([sceneLanding]). Never under reduced motion, on hold or
  /// while sharing. Anything that marks the moment goes here.
  void _landing(StorySlideKind kind) => Haptics.light();

  /// When Kira's sound starts on slide [i], in its seconds, so that the hit
  /// falls on the landing: the slide that opens the story, and debt-free.
  double? _soundAt(int i) {
    final kind = _slides[i].kind;
    if (i > 0 && kind != StorySlideKind.debtFree) return null;
    return sceneLanding(kind) - Sounds.surfaceHit.inMicroseconds / 1e6;
  }

  /// Whether Kira's sound may still be ringing.
  bool _singing = false;

  void _sing() {
    if (!soundOn) return;
    _singing = true;
    unawaited(Sounds.surface());
  }

  /// Gets slide [i]'s sounds ready.
  void _mix(int i) {
    if (!soundOn || i >= _slides.length || !_mixing.add(i)) return;
    _track(i).then((track) {
      if (track != null) _tracks[i] = track;
    });
  }

  Future<SceneTrack?> _track(int i) => StorySounds.track(
    sceneCues(_slides[i].sceneData),
    // Under Kira's own sound they step back.
    volume: _soundAt(i) == null ? 1 : 0.6,
  );

  /// A phone takes about this long to start a sound.
  static const _lead = 0.06;

  /// The scene's sounds from [t] seconds in: at the start of a slide, and
  /// again after a hold, from where it stopped.
  void _rattle(double t) {
    if (_rattling || _away || !soundOn || t + _lead < 0) return;
    final wav = _tracks[_i]?.from(t + _lead);
    if (wav == null) return;
    _rattling = true;
    unawaited(Sounds.scene(wav));
  }

  /// Held, moved on, shared, muted or closed: every sound goes with it.
  void _quiet() {
    if (_rattling) {
      _rattling = false;
      unawaited(Sounds.stopScene());
    }
    if (!_singing) return;
    _singing = false;
    unawaited(Sounds.stopSurface());
  }

  /// The speaker: the same switch as Settings. Turning it on picks up the
  /// scene's sounds, or plays Kira's where none are left, so the person
  /// hears what they turned on.
  Future<void> _toggleSound() async {
    if (_made.value != null) return;
    final on = !soundOn;
    if (!on) _quiet();
    await setSoundOn(on);
    if (!mounted) return;
    setState(() {});
    if (!on) return;
    _mix(_i);
    _mix(_i + 1);
    if (!_still && _time.value > (_tracks[_i]?.last ?? 0) - 1) _sing();
  }

  /// The turn is over: the old slide goes.
  void _landed() {
    if (_from == null) return;
    setState(() => _from = null);
    _fromTime?.dispose();
    _fromTime = null;
  }

  void _go(int i) {
    // The slide on screen is the one being filmed.
    if (_made.value != null) return;
    i = i.clamp(0, _slides.length - 1);
    // Nowhere further on: the last slide stays as it is.
    if (i == _i && i > 0) return;
    _quiet();
    if (_still) {
      setState(() => _i = i);
      return;
    }
    if (i == _i) {
      _time.value = 0;
      return;
    }
    _mix(i);
    _mix(i + 1);
    // A tap mid-turn finishes that turn first.
    _landed();
    setState(() {
      _forward = i > _i;
      _from = _i;
      _fromTime = _time;
      _i = i;
      // The scene starts as the slide comes round.
      _time = ValueNotifier(-kStoryTurnTime.inMilliseconds / 1000 * 0.55);
    });
    _turn.forward(from: 0);
  }

  void _next() => _go(_i + 1);

  Future<void> _share() async {
    if (_sharing) return;
    _quiet();
    setState(() => _sharing = true);
    // Always the whole slide, square on, whenever Share is tapped.
    _turn.value = 1;
    _landed();
    if (!_still) _made.value = 0;
    try {
      final name = '${(await storyTempDir()).path}/duitful-story-${_i + 1}';
      final file = await _film('$name.mp4') ?? await _picture('$name.png');
      if (file == null || !mounted) return;
      await storySharer(file, widget.shareText);
      // The app the story went to has its own copy by now; ours would
      // only pile up in the cache.
      try {
        await File(file).delete();
      } catch (_) {}
    } catch (_) {
      // Nothing to say: the share sheet simply didn't open.
    } finally {
      if (mounted) {
        _made.value = null;
        setState(() => _sharing = false);
      }
    }
  }

  /// Puts the slide at [t] seconds and waits until it is drawn.
  Future<void> _show(double t) async {
    _time.value = t;
    await WidgetsBinding.instance.endOfFrame;
  }

  RenderRepaintBoundary get _frame =>
      _shots[_i].currentContext!.findRenderObject()! as RenderRepaintBoundary;

  /// The slide on screen as a video, played through once as it is made. With
  /// its sounds, unless the speaker is off. Null where the phone can't make
  /// one, or the person asked for no motion.
  Future<String?> _film(String path) async {
    if (_still) return null;
    _leftIt = false;
    final settled = math.max(_time.value, kStoryPose);
    try {
      final seconds = _slideSeconds;
      await makeStoryVideo(
        path: path,
        seconds: seconds,
        sound: await _filmSound(seconds),
        show: _show,
        shoot: () => _frame.toImage(pixelRatio: videoRatio(_frame.size)),
        progress: (v) {
          if (mounted) _made.value = v;
        },
        left: () => !mounted || _leftIt,
      );
      return path;
    } on VideoLeft {
      rethrow;
    } catch (_) {
      return null;
    } finally {
      if (mounted) {
        _made.value = null;
        _time.value = settled;
      }
    }
  }

  /// What the slide sounds like, as it does on screen.
  Future<Uint8List?> _filmSound(double seconds) async {
    if (!soundOn) return null;
    final at = _soundAt(_i);
    return videoSound(
      seconds: videoAt(seconds),
      track: _tracks[_i] ?? await _track(_i),
      trackAt: videoAt(0),
      surface: at == null ? null : await StorySounds.surface(),
      surfaceAt: videoAt(at ?? 0),
      surfaceVolume: Sounds.surfaceVolume,
    );
  }

  /// The settled slide as a picture.
  Future<String?> _picture(String path) async {
    if (!mounted) return null;
    await _show(math.max(_time.value, kStoryPose));
    if (!mounted) return null;
    // Story size: 1080 wide.
    final img = await _frame.toImage(pixelRatio: 1080 / _frame.size.width);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (bytes == null) return null;
    await File(path).writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    return path;
  }

  Widget _face(DuitfulColors c, int i, ValueListenable<double> time) {
    final bg = storyColor(c, i + widget.first);
    return RepaintBoundary(
      key: _shots[i],
      child: _SlideView(
        key: ValueKey('story-slide-$i'),
        slide: _slides[i],
        bg: bg,
        ink: storyInk(c, bg),
        time: time,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final bg = storyColor(c, _i + widget.first);
    final ink = storyInk(c, bg);
    final from = _from;
    return Scaffold(
      key: const Key('story-page'),
      backgroundColor: Color.lerp(bg, const Color(0xFF000000), 0.72),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final w = MediaQuery.sizeOf(context).width;
          d.localPosition.dx < w / 3 ? _go(_i - 1) : _next();
        },
        onLongPressStart: (_) {
          _held = true;
          _quiet();
        },
        onLongPressEnd: (_) => _held = false,
        onLongPressCancel: () => _held = false,
        child: Stack(
          children: [
            if (from != null)
              Positioned.fill(
                key: ValueKey('story-face-$from'),
                child: _Side(
                  turn: _turn,
                  forward: _forward,
                  leaving: true,
                  child: _face(c, from, _fromTime!),
                ),
              ),
            Positioned.fill(
              key: ValueKey('story-face-$_i'),
              child: _Side(
                turn: _turn,
                forward: _forward,
                leaving: false,
                child: _face(c, _i, _time),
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
                              child: k == _i && !_still
                                  ? ValueListenableBuilder<double>(
                                      valueListenable: _time,
                                      builder: (_, t, _) => _Bar(
                                        key: Key('story-bar-$k'),
                                        value: (t / _slideSeconds).clamp(0, 1),
                                        ink: ink,
                                      ),
                                    )
                                  : _Bar(
                                      key: Key('story-bar-$k'),
                                      value: k <= _i ? 1 : 0,
                                      ink: ink,
                                    ),
                            ),
                          ),
                        Semantics(
                          button: true,
                          label: soundOn
                              ? tr('Turn sounds off')
                              : tr('Turn sounds on'),
                          child: IconButton(
                            key: const Key('story-sound'),
                            onPressed: _toggleSound,
                            icon: GlyphIcon(
                              soundOn ? Glyph.sound : Glyph.soundOff,
                              size: 22,
                              color: ink,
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
                      made: _made,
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

/// One side of the turning cube: [leaving] turns away as the other comes
/// round. [forward] turns to the left, back turns to the right.
class _Side extends StatelessWidget {
  const _Side({
    required this.turn,
    required this.forward,
    required this.leaving,
    required this.child,
  });
  final Animation<double> turn;
  final bool forward, leaving;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => AnimatedBuilder(
      animation: turn,
      child: child,
      builder: (context, child) {
        final v = Curves.easeInOutCubic.transform(turn.value);
        final way = forward ? 1.0 : -1.0;
        final angle = (leaving ? -v : 1 - v) * way * math.pi / 2;
        final half = box.maxWidth / 2;
        // The cube steps back a little while it turns.
        final away = math.sin(v * math.pi) * half * 0.5;
        final m = Matrix4.identity()
          ..setEntry(3, 2, 0.9 / box.maxWidth)
          ..multiply(Matrix4.translationValues(0, 0, half + away))
          ..multiply(Matrix4.rotationY(-angle))
          ..multiply(Matrix4.translationValues(0, 0, -half));
        // Turned past where this side can be seen.
        double edge(double x) => MatrixUtils.transformPoint(m, Offset(x, 0)).dx;
        final gone = edge(-half) >= edge(half) - 0.5;
        return Visibility.maintain(
          visible: !gone,
          child: Transform(
            alignment: Alignment.center,
            transform: angle == 0 ? Matrix4.identity() : m,
            child: Stack(
              fit: StackFit.expand,
              children: [
                child!,
                // The side turning away from the light goes dark.
                IgnorePointer(
                  child: ColoredBox(
                    color: Color.fromRGBO(
                      0,
                      0,
                      0,
                      0.45 * math.sin(angle.abs()),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _Bar extends StatelessWidget {
  const _Bar({super.key, required this.value, required this.ink});
  final double value;
  final Color ink;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 3,
    child: ClipRRect(
      borderRadius: DuitfulRadii.pillAll,
      child: LinearProgressIndicator(
        value: value,
        minHeight: 3,
        backgroundColor: ink.withValues(alpha: 0.28),
        valueColor: AlwaysStoppedAnimation(ink),
      ),
    ),
  );
}

class _ShareButton extends StatelessWidget {
  const _ShareButton({
    required this.ink,
    required this.bg,
    required this.busy,
    required this.made,
    required this.onTap,
  });
  final Color ink, bg;
  final bool busy;

  /// How much of the video is made, while one is.
  final ValueListenable<double?> made;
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
              ValueListenableBuilder<double?>(
                valueListenable: made,
                builder: (_, v, _) => Text(
                  v == null
                      ? tr('Share')
                      : tr('Video {pct}%', {'pct': (v * 100).floor()}),
                  // Read out once, not at every step.
                  semanticsLabel: v == null ? null : tr('Making your video'),
                  style: DuitfulType.label(
                    c,
                    size: 16,
                    weight: FontWeight.w600,
                    color: bg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One slide: its scene, the words over it and the tag. This is what a
/// share captures.
class _SlideView extends StatelessWidget {
  const _SlideView({
    super.key,
    required this.slide,
    required this.bg,
    required this.ink,
    required this.time,
  });
  final StorySlide slide;
  final Color bg, ink;

  /// Seconds into the slide.
  final ValueListenable<double> time;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final safe = MediaQuery.paddingOf(context);
    final inks = SceneInks.of(
      c,
      storyPalette(c),
      bg,
      ink,
      calm: KiraScope.seasonOf(context)?.calm ?? false,
      kira: KiraScope.lookOf(context).paperColours,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, h = box.maxHeight;
        final top = safe.top + DuitfulSpace.s48 + DuitfulSpace.s16;
        // The Share button's row, which isn't in the picture.
        final foot = safe.bottom + 80;
        final sideways = w > h * 0.95;
        final words = sideways
            ? Rect.fromLTRB(safe.left, top, w * 0.46, h - foot)
            : Rect.fromLTWH(
                0,
                top,
                w,
                (h * (slide.count != null ? 0.28 : 0.24)).clamp(140.0, 320.0),
              );
        final stage = sideways
            ? Rect.fromLTRB(w * 0.46, top, w - safe.right, h - foot * 0.6)
            : Rect.fromLTRB(0, words.bottom, w, h - foot);
        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              StoryStage(
                key: const Key('story-kira'),
                time: time,
                data: slide.sceneData,
                inks: inks,
                stage: stage,
              ),
              Positioned.fromRect(
                rect: words,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DuitfulSpace.s32,
                  ),
                  child: Align(
                    alignment: sideways
                        ? Alignment.centerLeft
                        : Alignment.topLeft,
                    // Big text shrinks to its place, never over the scene.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topLeft,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: math.max(0, words.width - 64),
                        ),
                        child: _Words(
                          slide: slide,
                          ink: ink,
                          depth: inks.raised,
                          zoom: (math.min(w, h) / 480).clamp(1.0, 1.7),
                          time: time,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Beside the Share button.
              Positioned(
                right: safe.right + DuitfulSpace.s16,
                bottom: safe.bottom + DuitfulSpace.s16,
                width: math.max(0, w / 2 - 70 - DuitfulSpace.s24),
                height: 48,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: DecoratedBox(
                    // Its own patch of the slide's colour, so it reads
                    // whatever the scene puts behind it.
                    decoration: BoxDecoration(
                      color: bg.withValues(alpha: 0.86),
                      borderRadius: DuitfulRadii.pillAll,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: DuitfulSpace.s8,
                        vertical: DuitfulSpace.s4,
                      ),
                      child: Text(
                        'duitful.app',
                        key: const Key('story-tag'),
                        style: DuitfulType.label(
                          c,
                          size: 14,
                          weight: FontWeight.w600,
                          color: ink,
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

/// The kicker, the figure and the line. Each tips up into place, and the
/// figure stands off the page on its own thickness.
class _Words extends StatelessWidget {
  const _Words({
    required this.slide,
    required this.ink,
    required this.depth,
    required this.zoom,
    required this.time,
  });
  final StorySlide slide;
  final Color ink, depth;

  /// Larger on a tablet.
  final double zoom;
  final ValueListenable<double> time;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final s = slide;
    final counts = s.count != null;
    final size = (counts ? 120.0 : 56.0) * zoom;
    final style =
        DuitfulType.figure(
          c,
          size: size,
          weight: FontWeight.w600,
          color: ink,
        ).copyWith(
          height: 1.05,
          letterSpacing: (counts ? -4 : -1.2) * zoom,
          shadows: [
            for (var k = 1; k <= (counts ? 6 : 4); k++)
              Shadow(color: depth, offset: Offset(k * 0.55, k * 0.9) * zoom),
          ],
        );
    final data = s.sceneData;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Tip(
          time: time,
          from: 0.05,
          to: 0.5,
          child: Text(
            s.kicker,
            key: const Key('story-kicker'),
            style: DuitfulType.label(
              c,
              size: 20 * zoom,
              weight: FontWeight.w500,
              color: ink,
            ),
          ),
        ),
        const SizedBox(height: DuitfulSpace.s4),
        _Tip(
          time: time,
          from: 0.15,
          to: 0.75,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: counts
                ? _Count(time: time, slide: s, data: data, style: style)
                : ConstrainedBox(
                    // Room for the longest word at the phone's own text size;
                    // the box around it shrinks the lot to fit.
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.textScalerOf(context)
                          .scale(326 * zoom),
                    ),
                    child: Text(
                      s.big ?? '',
                      key: const Key('story-figure'),
                      style: style,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: DuitfulSpace.s8),
        _Tip(
          time: time,
          from: 0.45,
          to: 0.95,
          child: Text(
            s.line,
            key: const Key('story-line'),
            style: DuitfulType.body(
              c,
              size: 20 * zoom,
            ).copyWith(color: ink, height: 1.35),
          ),
        ),
      ],
    );
  }
}

/// The figure, up as far as the scene has shown it. Rebuilt only when the
/// number changes.
class _Count extends StatefulWidget {
  const _Count({
    required this.time,
    required this.slide,
    required this.data,
    required this.style,
  });
  final ValueListenable<double> time;
  final StorySlide slide;
  final SceneData data;
  final TextStyle style;

  @override
  State<_Count> createState() => _CountState();
}

class _CountState extends State<_Count> {
  late int _n = _now;

  int get _now =>
      (widget.slide.count! * sceneProgress(widget.data, widget.time.value))
          .round();

  void _look() {
    final n = _now;
    if (n != _n) setState(() => _n = n);
  }

  @override
  void initState() {
    super.initState();
    widget.time.addListener(_look);
  }

  @override
  void didUpdateWidget(_Count old) {
    super.didUpdateWidget(old);
    if (!identical(old.time, widget.time)) {
      old.time.removeListener(_look);
      widget.time.addListener(_look);
    }
    _n = _now;
  }

  @override
  void dispose() {
    widget.time.removeListener(_look);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    '$_n${widget.slide.suffix}',
    key: const Key('story-figure'),
    style: widget.style,
  );
}

/// [child] lies back, then tips up to face you as the time runs from [from]
/// to [to].
class _Tip extends StatelessWidget {
  const _Tip({
    required this.time,
    required this.from,
    required this.to,
    required this.child,
  });
  final ValueListenable<double> time;
  final double from, to;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: time,
    child: child,
    builder: (_, t, child) {
      final v = seg(t, from, to, Curves.easeOutBack);
      return Opacity(
        opacity: seg(t, from, mix(from, to, 0.5)),
        child: Transform(
          alignment: Alignment.bottomLeft,
          transform: v == 1
              ? Matrix4.identity()
              : (Matrix4.identity()
                  ..setEntry(3, 2, 0.002)
                  ..multiply(Matrix4.translationValues(0, 26 * (1 - v), 0))
                  ..multiply(Matrix4.rotationX(-1.15 * (1 - v)))),
          child: child,
        ),
      );
    },
  );
}

/// Timer-free helper for tests: the slides of [facts] as text.
List<String> storyTexts(StoryFacts facts) => [
  for (final s in storySlides(facts))
    '${s.kicker} | ${s.count != null ? '${s.count}${s.suffix}' : s.big} | ${s.line}',
];
