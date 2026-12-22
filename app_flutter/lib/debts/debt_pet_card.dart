// Kira, the debt pet, at the top of the Debts tab (debt_pet.dart): a ring
// that fills as the debt is cleared, Kira inside growing a little each
// level and reacting to today, the level, and a share of Kira's progress
// as a story slide (percent only, never an amount).
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/debt_pet.dart';
import '../haptics.dart';
import '../i18n.dart';
import '../kira/kira.dart';
import '../kira/kira_moments.dart' show KiraBurst;
import '../story/story_facts.dart';
import '../story/story_page.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import '../widgets/motion.dart';

/// Kira's progress as one story slide.
StorySlide petSlide(DebtPetView v) => StorySlide(
  kind: StorySlideKind.pet,
  kicker: tr("Kira's debt journey"),
  count: v.pct,
  suffix: '%',
  line: tr('of my debt cleared. Kira is now: {stage}', {'stage': v.stage}),
  mood: v.debtFree ? 'party' : 'proud',
);

String petShareText(DebtPetView v) =>
    tr('Kira and I have cleared {pct}% of my debt on Duitful.', {'pct': v.pct});

/// A new level (never the first look, and not debt-free, which has its own
/// sheet) gives Kira a bounce, a burst and a tap, the moment the card is on
/// screen.
class DebtPetCard extends StatefulWidget {
  const DebtPetCard({super.key, required this.view});
  final DebtPetView view;

  @override
  State<DebtPetCard> createState() => _DebtPetCardState();
}

class _DebtPetCardState extends State<DebtPetCard> {
  /// A level reached while another tab was open waits for this one.
  bool _waiting = false;
  int _cheers = 0;

  @override
  void didUpdateWidget(DebtPetCard old) {
    super.didUpdateWidget(old);
    final v = widget.view;
    // Only a payment earns it, not a debt deleted or edited down.
    final paid = v.mood == 'proud';
    if (v.level > old.view.level && paid) _waiting = true;
    if (v.level < old.view.level) _waiting = false;
    _cheer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cheer();
  }

  void _cheer() {
    // Out of sight, the tab's ticker is off (app_shell.dart).
    if (!TickerMode.valuesOf(context).enabled || !_waiting) return;
    _waiting = false;
    _cheers++;
    Haptics.medium();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final v = widget.view;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final kiraW = 48.0 + v.level * 6;
    return LedgerCard(
      key: const Key('debt-pet'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 104,
                height: 104,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(
                    begin: still ? v.pct / 100 : 0,
                    end: v.pct / 100,
                  ),
                  duration: still
                      ? Duration.zero
                      : const Duration(milliseconds: 1100),
                  curve: DuitfulMotion.arrive,
                  builder: (_, t, child) => CustomPaint(
                    painter: _Ring(t, c.gain, DuitfulColors.tint(c.gain, 0.16)),
                    child: child,
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      _LevelBounce(
                        cheers: _cheers,
                        child: Kira(
                          key: Key('debt-pet-kira-${v.mood}'),
                          mood: v.mood,
                          width: kiraW,
                          idle: true,
                          moment: true,
                        ),
                      ),
                      if (_cheers > 0)
                        Positioned(
                          left: -40,
                          right: -40,
                          top: -30,
                          bottom: -10,
                          child: KiraBurst(key: ValueKey('pet-burst-$_cheers')),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: DuitfulSpace.s16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.stage,
                      key: const Key('debt-pet-stage'),
                      style: DuitfulType.title(c).copyWith(fontSize: 17),
                    ),
                    Text(
                      tr('Level {n} of {max} · {pct}% cleared', {
                        'n': v.level + 1,
                        'max': kPetLevels.length,
                        'pct': v.pct,
                      }),
                      key: const Key('debt-pet-level'),
                      style: DuitfulType.label(c, size: 13),
                    ),
                    const SizedBox(height: DuitfulSpace.s4),
                    Text(
                      v.line,
                      key: const Key('debt-pet-line'),
                      style: DuitfulType.body(c, size: 14.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (v.pct > 0) ...[
            const SizedBox(height: DuitfulSpace.s8),
            Align(
              alignment: Alignment.centerLeft,
              child: DuitfulButton(
                key: const Key('debt-pet-share'),
                label: tr("Share Kira's progress"),
                look: ButtonLook.ghost,
                onPressed: () => openStorySlides(
                  context,
                  [petSlide(v)],
                  shareText: petShareText(v),
                  first: 2,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Ring extends CustomPainter {
  _Ring(this.t, this.fill, this.track);
  final double t;
  final Color fill, track;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(5, 5, size.width - 10, size.height - 10);
    final base = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8;
    canvas.drawArc(r, 0, math.pi * 2, false, base);
    if (t <= 0) return;
    canvas.drawArc(
      r,
      -math.pi / 2,
      math.pi * 2 * t.clamp(0.0, 1.0),
      false,
      Paint()
        ..color = fill
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 8,
    );
  }

  @override
  bool shouldRepaint(_Ring o) => o.t != t || o.fill != fill || o.track != track;
}

/// One bounce each time [cheers] goes up.
class _LevelBounce extends StatefulWidget {
  const _LevelBounce({required this.cheers, required this.child});
  final int cheers;
  final Widget child;

  @override
  State<_LevelBounce> createState() => _LevelBounceState();
}

class _LevelBounceState extends State<_LevelBounce>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
    value: 1,
  );

  @override
  void didUpdateWidget(_LevelBounce old) {
    super.didUpdateWidget(old);
    if (widget.cheers > old.cheers && !stillMotion(context)) {
      _c.forward(from: 0);
    }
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
      // Up, down, and a smaller second hop.
      final t = _c.value;
      final hop = math.sin(t * math.pi * 2).abs() * (t < 0.5 ? 14 : 5);
      return Transform.translate(
        offset: Offset(0, t >= 1 ? 0 : -hop),
        child: child,
      );
    },
    child: widget.child,
  );
}
