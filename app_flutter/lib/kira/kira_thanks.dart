// Kira's purchase moments (app/kira.js): the dancing, bowing Kira with a
// ribbon (kiraWithBowMarkup), the thanks card after Kira AI+ is bought
// (showKiraPurchaseThanks), Pro's welcome (ensureProCelebrateBlock) and the
// wait card while the store answers (showKiraPurchaseLoading). Decorative
// motion stays still under reduced motion; confetti follows KiraBurst's
// rules (none in a calm season).
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'kira.dart';
import 'kira_moments.dart';

bool _still(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// kira-dance-bow: party Kira sways left and right, bows in thanks, pops
/// back up (3.1 s, looping), with a ribbon bow on her paper's corner.
class KiraDanceBow extends StatefulWidget {
  const KiraDanceBow({super.key, this.width = 84});
  final double width;

  @override
  State<KiraDanceBow> createState() => _KiraDanceBowState();
}

class _KiraDanceBowState extends State<KiraDanceBow>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  // (at, dx, dy, deg, sx, sy) — the web's keyframes.
  static const _keys = <List<double>>[
    [0.00, 0, 0, 0, 1, 1],
    [0.10, -18, -10, -11, 1.03, 0.98],
    [0.20, 0, -15, 4, 0.97, 1.05],
    [0.30, 18, -10, 11, 1.03, 0.98],
    [0.40, 0, -12, -5, 1.02, 1.02],
    [0.50, 0, 0, 0, 1, 1],
    [0.60, 0, 9, -15, 1.06, 0.85],
    [0.74, 0, 9, -15, 1.06, 0.85],
    [0.86, 0, -8, 4, 0.98, 1.05],
    [0.94, 0, 1, -2, 1.02, 0.98],
    [1.00, 0, 0, 0, 1, 1],
  ];

  static const _ease = Cubic(0.34, 1.3, 0.64, 1);

  List<double> _at(double t) {
    for (var i = 1; i < _keys.length; i++) {
      final b = _keys[i];
      if (t <= b[0]) {
        final a = _keys[i - 1];
        final span = b[0] - a[0];
        final k = _ease.transform(span <= 0 ? 1 : (t - a[0]) / span);
        return [for (var j = 1; j < 6; j++) a[j] + (b[j] - a[j]) * k];
      }
    }
    return const [0, 0, 0, 1, 1];
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width;
    final kira = SizedBox(
      width: w,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Kira(mood: 'party', width: w, plain: true),
          Positioned(
            right: w * 0.08,
            top: -w * 0.02,
            child: Transform.rotate(
              angle: 16 * math.pi / 180,
              child: CustomPaint(
                size: Size(w * 0.3, w * 0.16),
                painter: _BowPainter(DuitfulColors.of(context)),
              ),
            ),
          ),
        ],
      ),
    );
    return ExcludeSemantics(
      key: const Key('kira-dance-bow'),
      child: AnimatedBuilder(
        animation: _c,
        child: kira,
        builder: (context, child) {
          final v = _at(_c.value);
          final scale = w / 84;
          return Transform.translate(
            offset: Offset(v[0] * scale, v[1] * scale),
            child: Transform(
              alignment: const Alignment(0, 0.64),
              transform: Matrix4.rotationZ(v[2] * math.pi / 180)
                ..multiply(Matrix4.diagonal3Values(v[3], v[4], 1)),
              child: child,
            ),
          );
        },
      ),
    );
  }
}

/// The ribbon: two loops and a knot (the web's kira-ribbon-bow).
class _BowPainter extends CustomPainter {
  _BowPainter(this.c);
  final DuitfulColors c;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 18;
    final mid = Offset(size.width / 2, size.height * 0.45);
    canvas.save();
    canvas.translate(mid.dx, mid.dy);
    canvas.scale(s);
    final loop = Paint()..color = c.brand;
    final left = Path()
      ..moveTo(0, 0)
      ..cubicTo(-5, -4, -9, -2, -9, 2)
      ..cubicTo(-9, 6, -5, 7, 0, 3)
      ..close();
    final right = Path()
      ..moveTo(0, 0)
      ..cubicTo(5, -4, 9, -2, 9, 2)
      ..cubicTo(9, 6, 5, 7, 0, 3)
      ..close();
    canvas.drawPath(left, loop);
    canvas.drawPath(right, loop);
    canvas.drawCircle(const Offset(0, 1.2), 2.2, Paint()..color = c.accent);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BowPainter old) => old.c != c;
}

/// The speech bubble above Kira, with its tail.
class _Bubble extends StatelessWidget {
  const _Bubble(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final fill = DuitfulColors.mix(c.brand, 0.14, c.card);
    final edge = DuitfulColors.tint(c.brand, 0.32);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: DuitfulRadii.pillAll,
            border: Border.all(color: edge),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: DuitfulType.label(c, size: 14, weight: FontWeight.w600),
          ),
        ),
        CustomPaint(size: const Size(12, 6), painter: _Tail(fill, edge)),
      ],
    );
  }
}

class _Tail extends CustomPainter {
  _Tail(this.fill, this.edge);
  final Color fill, edge;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(0, -1)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, -1);
    canvas.drawPath(p, Paint()..color = fill);
    canvas.drawPath(
      p,
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_Tail old) => old.fill != fill || old.edge != edge;
}

/// The stage: the dancing Kira with a burst now and another at 1.55 s.
class _ThanksStage extends StatefulWidget {
  const _ThanksStage();

  @override
  State<_ThanksStage> createState() => _ThanksStageState();
}

class _ThanksStageState extends State<_ThanksStage> {
  int _bursts = 0;
  Timer? _again;

  @override
  void initState() {
    super.initState();
    _again = Timer(const Duration(milliseconds: 1550), () {
      if (mounted) setState(() => _bursts = 1);
    });
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 120,
    height: 112,
    child: Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        const KiraDanceBow(),
        const Positioned.fill(child: KiraBurst(count: 28)),
        if (_bursts > 0)
          const Positioned.fill(child: KiraBurst(key: Key('b2'), count: 20)),
      ],
    ),
  );
}

Widget _card(BuildContext context, Key key, List<Widget> children) {
  final c = DuitfulColors.of(context);
  return Dialog(
    key: key,
    backgroundColor: c.card,
    shape: const RoundedRectangleBorder(borderRadius: DuitfulRadii.mdAll),
    insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

/// showKiraPurchaseThanks: after Kira AI+ is bought. When AI+ is still off
/// ([offerTurnOn]), an unticked box asks to turn it on; Let's go waits for
/// the tick and calls [turnOn]; Turn on later (or closing) leaves it off.
Future<void> showKiraThanks(
  BuildContext context, {
  bool offerTurnOn = false,
  Future<void> Function()? turnOn,
}) => showDialog<void>(
  context: context,
  builder: (_) => _KiraThanks(offer: offerTurnOn, turnOn: turnOn),
);

class _KiraThanks extends StatefulWidget {
  const _KiraThanks({required this.offer, this.turnOn});
  final bool offer;
  final Future<void> Function()? turnOn;

  @override
  State<_KiraThanks> createState() => _KiraThanksState();
}

class _KiraThanksState extends State<_KiraThanks> {
  bool _tick = false;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final offer = widget.offer;
    return _card(context, const Key('kira-thanks'), [
      Center(child: _Bubble(tr('Thank you! Terima kasih!'))),
      const Center(child: _ThanksStage()),
      const SizedBox(height: 6),
      Text(
        tr('Duitful AI+ is active.'),
        textAlign: TextAlign.center,
        style: DuitfulType.title(c).copyWith(fontSize: 19),
      ),
      const SizedBox(height: 4),
      Text(
        offer
            ? tr('One step left: turn it on below.')
            : tr('Duitful AI+ is ready to help.'),
        textAlign: TextAlign.center,
        style: DuitfulType.body(c, size: 14.4).copyWith(color: c.muted),
      ),
      const SizedBox(height: 12),
      if (offer) ...[
        InkWell(
          key: const Key('kira-thanks-use'),
          borderRadius: DuitfulRadii.smAll,
          onTap: () => setState(() => _tick = !_tick),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: DuitfulColors.mix(c.brand, 0.08, c.card),
              borderRadius: DuitfulRadii.smAll,
              border: Border.all(color: DuitfulColors.tint(c.brand, 0.28)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: _tick,
                  onChanged: (v) => setState(() => _tick = v ?? false),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Turn on Kira AI+ now'),
                        style: DuitfulType.label(
                          c,
                          size: 15.2,
                          weight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        tr(
                          'Only what you ask Kira to read is sent, with ID, '
                          'account and card numbers removed first. Turn it '
                          'off anytime in Settings.',
                        ),
                        style: DuitfulType.body(
                          c,
                          size: 12.8,
                        ).copyWith(color: c.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
      ],
      DuitfulButton(
        key: const Key('kira-thanks-go'),
        label: tr("Let's go"),
        onPressed: offer && !_tick
            ? null
            : () async {
                if (offer && _tick) await widget.turnOn?.call();
                if (context.mounted) Navigator.of(context).pop();
              },
      ),
      if (offer) ...[
        const SizedBox(height: 6),
        DuitfulButton(
          key: const Key('kira-thanks-later'),
          label: tr('Turn on later'),
          look: ButtonLook.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ]);
  }
}

/// openProWelcome with ensureProCelebrateBlock: the dancing Kira, what Pro
/// unlocked, and the paid-once line.
Future<void> showProCelebrate(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) {
    final c = DuitfulColors.of(ctx);
    return _card(ctx, const Key('pro-celebrate'), [
      Center(child: _Bubble(tr('Thank you! Terima kasih!'))),
      const Center(child: _ThanksStage()),
      const SizedBox(height: 6),
      Text(
        tr('Duitful Pro — yours.'),
        textAlign: TextAlign.center,
        style: DuitfulType.title(c).copyWith(fontSize: 19),
      ),
      const SizedBox(height: 4),
      Text(
        tr("Terima kasih. That's the last time we'll ask you for money."),
        textAlign: TextAlign.center,
        style: DuitfulType.body(c, size: 14.4).copyWith(color: c.muted),
      ),
      const SizedBox(height: 12),
      for (final line in [
        tr('Every debt & pay-later plan'),
        tr('Automatic encrypted backup'),
        tr('Unlimited receipt scans, 46 currencies'),
        tr('Budget pools, unlimited goals & holdings'),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.check_rounded, size: 18, color: c.brand),
              const SizedBox(width: 8),
              Expanded(
                child: Text(line, style: DuitfulType.body(c, size: 14.4)),
              ),
            ],
          ),
        ),
      const SizedBox(height: 10),
      DuitfulButton(
        key: const Key('pro-celebrate-ok'),
        label: tr('Got it'),
        onPressed: () => Navigator.of(ctx).pop(),
      ),
    ]);
  },
);

/// showKiraPurchaseLoading: Kira waves inside a spinning ring while the
/// store answers; a tap makes her squish, throw confetti and say a new line.
/// Not dismissable; [status] changes the line under her (Verifying…).
/// Close it with [KiraWait.close].
class KiraWait {
  KiraWait._(this._nav, this.status);
  final NavigatorState _nav;
  final ValueNotifier<String> status;
  bool _open = true;

  static KiraWait show(BuildContext context, {String? status}) {
    final nav = Navigator.of(context);
    final w = KiraWait._(
      nav,
      ValueNotifier(status ?? tr('Completing purchase…')),
    );
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(canPop: false, child: _KiraWaitCard(w.status)),
    ).whenComplete(() => w._open = false);
    return w;
  }

  void close() {
    if (_open) {
      _open = false;
      _nav.pop();
    }
  }
}

class _KiraWaitCard extends StatefulWidget {
  const _KiraWaitCard(this.status);
  final ValueNotifier<String> status;

  @override
  State<_KiraWaitCard> createState() => _KiraWaitCardState();
}

class _KiraWaitCardState extends State<_KiraWaitCard>
    with TickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );
  late final _squish = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  int _taps = 0;

  List<String> get _quips => [
    tr('Checking with the store…'),
    tr('Almost there…'),
    tr('Hehe! Still checking…'),
    tr('Hang tight…'),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still(context)) {
      _spin.stop();
    } else if (!_spin.isAnimating) {
      _spin.repeat();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    _squish.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final still = _still(context);
    return _card(context, const Key('kira-wait'), [
      Center(child: _Bubble(_quips[_taps % 4], key: ValueKey(_taps))),
      const SizedBox(height: 6),
      Center(
        child: Semantics(
          button: true,
          label: tr('Tap Kira'),
          excludeSemantics: true,
          child: GestureDetector(
            key: const Key('kira-wait-stage'),
            onTap: () {
              setState(() => _taps++);
              if (!still) _squish.forward(from: 0);
            },
            child: SizedBox(
              width: 118,
              height: 118,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: DuitfulColors.mix(c.brand, 0.09, c.card),
                    ),
                  ),
                  Positioned(
                    left: -4,
                    top: -4,
                    right: -4,
                    bottom: -4,
                    child: RotationTransition(
                      turns: _spin,
                      child: CustomPaint(painter: _Ring(c.brand)),
                    ),
                  ),
                  AnimatedBuilder(
                    animation: _squish,
                    builder: (context, child) {
                      final t = _squish.value;
                      final k = math.sin(t * math.pi);
                      return Transform(
                        alignment: Alignment.bottomCenter,
                        transform: Matrix4.diagonal3Values(
                          1 + 0.08 * k,
                          1 - 0.12 * k,
                          1,
                        ),
                        child: child,
                      );
                    },
                    child: const Kira(width: 68, idle: true, wave: true),
                  ),
                  if (_taps > 0)
                    Positioned.fill(
                      child: KiraBurst(key: ValueKey('t$_taps'), count: 10),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      ValueListenableBuilder<String>(
        valueListenable: widget.status,
        builder: (context, s, _) => Text(
          s,
          key: const Key('kira-wait-status'),
          textAlign: TextAlign.center,
          style: DuitfulType.label(c, size: 15.7, weight: FontWeight.w600),
        ),
      ),
      const SizedBox(height: 4),
      Text(
        tr('Tap Kira while you wait'),
        textAlign: TextAlign.center,
        style: DuitfulType.body(c, size: 12.8).copyWith(color: c.muted),
      ),
    ]);
  }
}

/// The wait ring: a faint circle with a brand-coloured arc.
class _Ring extends CustomPainter {
  _Ring(this.brand);
  final Color brand;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final rect = r.deflate(1.25);
    canvas.drawOval(
      rect,
      Paint()
        ..color = DuitfulColors.tint(brand, 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    canvas.drawArc(
      rect,
      -math.pi * 3 / 4,
      math.pi / 2,
      false,
      Paint()
        ..color = brand
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_Ring old) => old.brand != brand;
}
