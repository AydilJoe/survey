/// Interaction motion (DESIGN.md, "Interaction motion"): feedback, never
/// decoration. Numbers roll, bars glide, a new row lands under a green wash
/// and a deleted one folds away. Nothing loops, nothing waits before a tap
/// registers, and with Reduce Motion on nothing moves: only the colour of
/// the wash stays. Screen readers always get the final figure.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../money.dart';
import '../theme/tokens.dart';

/// `--ease-out`.
const Curve kEaseOut = Cubic(0.22, 1, 0.36, 1);

/// `--dur-open`.
const Duration kOpenDuration = Duration(milliseconds: 200);

/// How long a figure takes to roll to its new value.
const Duration kRollDuration = Duration(milliseconds: 400);

/// How long a bar takes to reach its value.
const Duration kBarDuration = Duration(milliseconds: 520);

/// A sheet takes this long to slide away; what changed under it moves after.
const Duration kSheetGone = Duration(milliseconds: 280);

/// Reduce Motion is on.
bool stillMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// [d], after the sheet has gone when [wait].
(Duration, Curve) _timed(Duration d, bool wait) {
  if (!wait) return (d, kEaseOut);
  final all = d + kSheetGone;
  return (
    all,
    Interval(kSheetGone.inMilliseconds / all.inMilliseconds, 1, curve: kEaseOut),
  );
}

/// Rolls from the last figure to [sen] when it changes; the first figure is
/// simply there.
class RollingSen extends StatelessWidget {
  const RollingSen({
    super.key,
    required this.sen,
    required this.builder,
    this.wait = false,
  });

  final int sen;
  final Widget Function(BuildContext context, int shown) builder;

  /// Starts once the sheet that changed it has slid away.
  final bool wait;

  @override
  Widget build(BuildContext context) {
    final (duration, curve) = _timed(kRollDuration, wait);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: sen.toDouble()),
      duration: stillMotion(context) ? Duration.zero : duration,
      curve: curve,
      builder: (context, v, _) => builder(context, v.round()),
    );
  }
}

/// A money figure that rolls. [textKey] sits on the text itself.
class RollingMoney extends StatelessWidget {
  const RollingMoney({
    super.key,
    required this.sen,
    required this.style,
    this.textKey,
    this.wait = false,
  });

  final int sen;
  final TextStyle style;
  final Key? textKey;
  final bool wait;

  @override
  Widget build(BuildContext context) => RollingSen(
    sen: sen,
    wait: wait,
    builder: (context, shown) => Text(
      formatRm(shown),
      key: textKey,
      semanticsLabel: shown == sen ? null : formatRm(sen),
      style: style,
    ),
  );
}

/// A share (0 to 1) that glides to [value]; from empty the first time when
/// [grow].
class Glide extends StatelessWidget {
  const Glide({
    super.key,
    required this.value,
    required this.builder,
    this.grow = false,
    this.wait = false,
  });

  final double value;
  final bool grow;
  final bool wait;
  final Widget Function(BuildContext context, double shown) builder;

  @override
  Widget build(BuildContext context) {
    final still = stillMotion(context);
    final (duration, curve) = _timed(kBarDuration, wait);
    final end = value.isFinite ? value.clamp(0.0, 1.0) : 0.0;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: grow && !still ? 0 : null, end: end),
      duration: still ? Duration.zero : duration,
      curve: curve,
      builder: (context, v, _) => builder(context, v),
    );
  }
}

/// The rounded progress bar on debts, goals and budget pools.
class GlideBar extends StatelessWidget {
  const GlideBar({
    super.key,
    required this.value,
    required this.color,
    required this.background,
    this.height = 6,
    this.grow = false,
  });

  final double value;
  final Color color;
  final Color background;
  final double height;
  final bool grow;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: DuitfulRadii.pillAll,
    child: Glide(
      value: value,
      grow: grow,
      builder: (context, v) => LinearProgressIndicator(
        value: v,
        minHeight: height,
        color: color,
        backgroundColor: background,
      ),
    ),
  );
}

/// [child] slides in from [from] and settles when [value] changes: another
/// month, a new debt-free date. What it shows swaps at once.
class SlideOnChange extends StatefulWidget {
  const SlideOnChange({
    super.key,
    required this.value,
    required this.child,
    this.from = const Offset(0, 8),
    this.play = false,
    this.delay = Duration.zero,
  });

  final Object? value;
  final Widget child;
  final Offset from;

  /// Also plays the first time it is shown.
  final bool play;

  /// Holds the first showing back (the last line of a page).
  final Duration delay;

  @override
  State<SlideOnChange> createState() => _SlideOnChangeState();
}

class _SlideOnChangeState extends State<SlideOnChange>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: kOpenDuration,
    value: 1,
  );
  Curve _curve = kEaseOut;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.play || stillMotion(context)) return;
    final all = kOpenDuration + widget.delay;
    _curve = Interval(
      widget.delay.inMilliseconds / all.inMilliseconds,
      1,
      curve: kEaseOut,
    );
    _c
      ..duration = all
      ..forward(from: 0);
  }

  @override
  void didUpdateWidget(SlideOnChange old) {
    super.didUpdateWidget(old);
    if (old.value == widget.value || stillMotion(context)) return;
    _curve = kEaseOut;
    _c
      ..duration = kOpenDuration
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, child) {
      final t = _curve.transform(_c.value);
      return Opacity(
        opacity: t.clamp(0.0, 1.0),
        alwaysIncludeSemantics: true,
        child: Transform.translate(offset: widget.from * (1 - t), child: child),
      );
    },
    child: widget.child,
  );
}

/// Opens downward the first time it is shown (a calendar day's panel).
class OpenDown extends StatelessWidget {
  const OpenDown({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = stillMotion(context);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: still ? 1 : 0, end: 1),
      duration: still ? Duration.zero : kOpenDuration,
      curve: kEaseOut,
      builder: (context, t, child) => ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: t,
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// A small pop each time [on] turns true: the tab just opened, a level
/// reached.
class PopOn extends StatefulWidget {
  const PopOn({
    super.key,
    required this.on,
    required this.child,
    this.duration = const Duration(milliseconds: 320),
    this.low = 0.86,
    this.high = 1.06,
  });

  final bool on;
  final Widget child;
  final Duration duration;
  final double low;
  final double high;

  @override
  State<PopOn> createState() => _PopOnState();
}

class _PopOnState extends State<PopOn> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: widget.low, end: widget.high)
          .chain(CurveTween(curve: Curves.easeOut)),
      weight: 55,
    ),
    TweenSequenceItem(
      tween: Tween(begin: widget.high, end: 1.0)
          .chain(CurveTween(curve: Curves.easeOut)),
      weight: 45,
    ),
  ]).animate(_c);

  @override
  void didUpdateWidget(PopOn old) {
    super.didUpdateWidget(old);
    if (widget.on && !old.on && !stillMotion(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}

/// Shakes its child sideways each time [count] goes up (a wrong passcode).
class Shake extends StatefulWidget {
  const Shake({super.key, required this.count, required this.child});

  final int count;
  final Widget child;

  @override
  State<Shake> createState() => _ShakeState();
}

class _ShakeState extends State<Shake> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  );

  @override
  void didUpdateWidget(Shake old) {
    super.didUpdateWidget(old);
    if (widget.count > old.count && !stillMotion(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, child) => Transform.translate(
      offset: Offset(math.sin(_c.value * math.pi * 6) * 8 * (1 - _c.value), 0),
      child: child,
    ),
    child: widget.child,
  );
}

enum _Phase { steady, arriving, leaving }

class _Item {
  const _Item(this.id, this.child, [this.phase = _Phase.steady]);
  final String id;
  final Widget child;
  final _Phase phase;
}

/// A list whose rows arrive and leave: a new row opens under a green wash, a
/// deleted one folds away, and Undo brings it back under the wash. Keep it
/// in the tree while the list is empty, so the first row arrives too.
class LandingRows extends StatefulWidget {
  const LandingRows({
    super.key,
    required this.rows,
    this.scope,
    this.wait = false,
  });

  /// Each row's id and what it shows, in order.
  final List<(String, Widget)> rows;

  /// Another month, another filter: when this changes it is another list,
  /// and it simply shows.
  final Object? scope;

  /// New rows open once the sheet that added them has slid away.
  final bool wait;

  @override
  State<LandingRows> createState() => _LandingRowsState();
}

class _LandingRowsState extends State<LandingRows> {
  /// More than this at once is an import or a restore, not an arrival.
  static const _few = 3;

  late List<_Item> _items = [for (final r in _rows()) _Item(r.$1, r.$2)];

  /// The rows with ids made unique (an old row may have none).
  List<(String, Widget)> _rows() {
    final seen = <String, int>{};
    return [
      for (final (id, child) in widget.rows)
        () {
          final n = seen[id] = (seen[id] ?? 0) + 1;
          return (n == 1 ? id : '$id#$n', child);
        }(),
    ];
  }

  @override
  void didUpdateWidget(LandingRows old) {
    super.didUpdateWidget(old);
    final next = _rows();
    if (old.scope != widget.scope) {
      _items = [for (final r in next) _Item(r.$1, r.$2)];
      return;
    }
    final before = {
      for (final i in _items)
        if (i.phase != _Phase.leaving) i.id: i,
    };
    final ids = {for (final r in next) r.$1};
    final few = next.where((r) => !before.containsKey(r.$1)).length <= _few;
    // A leaving row folds where it was: after the row it followed.
    final leaving = <String?, List<_Item>>{};
    final gone = [
      for (final i in _items)
        if (!ids.contains(i.id)) i,
    ];
    if (gone.length <= _few && !stillMotion(context)) {
      String? after;
      for (final i in _items) {
        if (ids.contains(i.id)) {
          after = i.id;
        } else {
          (leaving[after] ??= []).add(_Item(i.id, i.child, _Phase.leaving));
        }
      }
    }
    _items = [
      ...?leaving[null],
      for (final (id, child) in next) ...[
        _Item(
          id,
          child,
          before[id]?.phase ?? (few ? _Phase.arriving : _Phase.steady),
        ),
        ...?leaving[id],
      ],
    ];
  }

  void _gone(String id) {
    if (!mounted) return;
    setState(() {
      _items = [
        for (final i in _items)
          if (i.id != id || i.phase != _Phase.leaving) i,
      ];
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final i in _items)
        _LandingRow(
          key: ValueKey(i.id),
          phase: i.phase,
          wait: widget.wait,
          onGone: () => _gone(i.id),
          child: i.child,
        ),
    ],
  );
}

class _LandingRow extends StatefulWidget {
  const _LandingRow({
    super.key,
    required this.phase,
    required this.wait,
    required this.onGone,
    required this.child,
  });

  final _Phase phase;
  final bool wait;
  final VoidCallback onGone;
  final Widget child;

  @override
  State<_LandingRow> createState() => _LandingRowState();
}

class _LandingRowState extends State<_LandingRow>
    with TickerProviderStateMixin {
  static const _openFor = Duration(milliseconds: 240);

  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: _timed(_openFor, widget.wait).$1,
    reverseDuration: kOpenDuration,
    value: 1,
  );
  late final Animation<double> _size = CurvedAnimation(
    parent: _open,
    curve: _timed(_openFor, widget.wait).$2,
    reverseCurve: Curves.easeIn,
  );

  /// The wash: full while the row opens, then it fades.
  late final AnimationController _wash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
    value: 1,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.phase == _Phase.arriving) _arrive();
  }

  void _arrive() {
    if (stillMotion(context)) {
      _open.value = 1;
    } else if (_open.value == 1) {
      _open.forward(from: 0);
    } else {
      _open.forward();
    }
    _wash.forward(from: 0);
  }

  @override
  void didUpdateWidget(_LandingRow old) {
    super.didUpdateWidget(old);
    if (old.phase == widget.phase) return;
    switch (widget.phase) {
      case _Phase.arriving:
        _arrive();
      case _Phase.leaving:
        _open.reverse().then((_) {
          if (mounted && widget.phase == _Phase.leaving) widget.onGone();
        });
      case _Phase.steady:
        _open.value = 1;
    }
  }

  @override
  void dispose() {
    _open.dispose();
    _wash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gain = DuitfulColors.of(context).gain;
    final leaving = widget.phase == _Phase.leaving;
    return ExcludeSemantics(
      excluding: leaving,
      child: IgnorePointer(
        ignoring: leaving,
        child: AnimatedBuilder(
          animation: _size,
          builder: (context, child) => ClipRect(
            // Open rows aren't clipped: a goal's burst flies past its row.
            clipBehavior: _size.value < 1 ? Clip.hardEdge : Clip.none,
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: _size.value,
              child: child,
            ),
          ),
          child: AnimatedBuilder(
            animation: _wash,
            builder: (context, child) {
              final t = _wash.value;
              final a = t < 0.45 ? 1.0 : 1 - (t - 0.45) / 0.55;
              return DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  color: DuitfulColors.tint(gain, 0.18 * a),
                  borderRadius: DuitfulRadii.mdAll,
                ),
                child: child,
              );
            },
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
