// Kira's small moments (app/kira.js): the hop beside a save's toast
// (kiraHop), the confetti burst (kiraBurst), party Kira for a celebration
// (kiraCelebrate) and the kind "a bit over" line (kiraSyncNote). All of it
// is decorative and stays still under reduced motion; no confetti in a calm
// season (Ramadan, a quiet Islamic day).
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import 'kira.dart';

bool _still(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// The hop's look: proud with a coin (a save), or party (a goal reached).
enum KiraHop { proud, party }

/// The burst's colours: the same five tokens as kiraBurstColours.
List<Color> kiraBurstColours(BuildContext context) {
  final c = DuitfulColors.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  return [
    c.brand,
    c.accent3,
    c.accent,
    c.primary,
    Color(dark ? 0xFF86A8C6 : 0xFF5B7F9E),
  ];
}

/// About 22 token-coloured pieces fly out from the middle once (1.1s), then
/// nothing is drawn. Fills its parent; never takes a tap.
class KiraBurst extends StatefulWidget {
  const KiraBurst({super.key, this.count = 22, this.seed});

  final int count;

  /// Fixes the pieces (tests and goldens).
  final int? seed;

  @override
  State<KiraBurst> createState() => _KiraBurstState();
}

class _Piece {
  _Piece(this.dx, this.dy, this.rot, this.delay, this.dot, this.colour);
  final double dx, dy, rot, delay;
  final bool dot;
  final Color colour;
}

class _KiraBurstState extends State<KiraBurst>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1220),
  );
  List<_Piece> _pieces = const [];
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final season = KiraScope.seasonOf(context);
    if (_still(context) || (season?.calm ?? false)) return;
    final r = math.Random(widget.seed);
    final colours = kiraBurstColours(context);
    _pieces = [
      for (var i = 0; i < widget.count; i++)
        () {
          final ang = -math.pi * (0.1 + 0.8 * r.nextDouble());
          final dist = 34 + r.nextDouble() * 62;
          return _Piece(
            math.cos(ang) * dist,
            math.sin(ang) * dist + 28,
            (r.nextDouble() * 720 - 360) * math.pi / 180,
            r.nextDouble() * 0.1,
            i % 4 == 0,
            colours[i % colours.length],
          );
        }(),
    ];
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_pieces.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => _c.isCompleted
              ? const SizedBox.expand()
              : CustomPaint(
                  painter: _BurstPainter(_pieces, _c.value),
                  size: Size.infinite,
                ),
        ),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.pieces, this.t);
  final List<_Piece> pieces;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    // From the middle, a little above centre (.kira-burst: top 45%).
    final origin = Offset(size.width / 2, size.height * 0.45);
    for (final p in pieces) {
      final raw = ((t - p.delay) / 0.9).clamp(0.0, 1.0);
      if (raw <= 0) continue;
      final k = Curves.easeOutCubic.transform(raw);
      final fade = raw < 0.7 ? 1.0 : 1 - (raw - 0.7) / 0.3;
      final paint = Paint()..color = p.colour.withValues(alpha: fade);
      canvas.save();
      canvas.translate(origin.dx + p.dx * k, origin.dy + p.dy * k);
      canvas.rotate(p.rot * k);
      if (p.dot) {
        canvas.drawCircle(Offset.zero, 3.5, paint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(-3, -4.5, 6, 9),
            const Radius.circular(2),
          ),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t;
}

/// Party Kira with the burst behind her (kiraCelebrate): the debt paid-off
/// sheet and the setup plan's debt-free date. Proud in a calm season.
class KiraCelebrate extends StatelessWidget {
  const KiraCelebrate({super.key, this.width = 56, this.seed});

  final double width;
  final int? seed;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Kira(mood: 'party', width: width, moment: true),
        Positioned(
          left: -80,
          right: -80,
          top: -60,
          bottom: -20,
          child: KiraBurst(seed: seed),
        ),
      ],
    );
  }
}

/// Worried Kira beside one kind line, under the figures (kiraSyncNote).
class KiraNote extends StatelessWidget {
  const KiraNote({super.key, required this.text, this.kira = true});

  final String text;

  /// False while another Kira is on screen: the words stay.
  final bool kira;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          if (kira) ...[
            const Kira(mood: 'worried', width: 22, moment: true),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              text,
              style: DuitfulType.label(c, size: 13.5, color: c.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

/// The hop at the start of a save's toast: Kira jumps in, a coin drops
/// beside her, and she rests (0.65s). In the toast itself, so she always
/// lands on it. Nothing under reduced motion.
class KiraHopMark extends StatefulWidget {
  const KiraHopMark({super.key, this.look = KiraHop.proud});

  final KiraHop look;

  @override
  State<KiraHopMark> createState() => _KiraHopMarkState();
}

class _KiraHopMarkState extends State<KiraHopMark>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final party = widget.look == KiraHop.party;
    return ExcludeSemantics(
      key: Key(party ? 'kira-hop-party' : 'kira-hop'),
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          // kira-hop: rise from below, overshoot, squash, settle.
          double dy, sx = 1, sy = 1;
          final double op;
          if (t < 0.3) {
            final k = Curves.easeOut.transform(t / 0.3);
            dy = 10 - 18 * k;
            sx = sy = 0.6 + 0.44 * k;
            op = k;
          } else if (t < 0.55) {
            final k = (t - 0.3) / 0.25;
            dy = -8 + 8 * k;
            sx = 1.04 - 0.04 * k;
            sy = 1.04 - 0.1 * k;
            op = 1;
          } else {
            final k = (t - 0.55) / 0.45;
            dy = -2 * math.sin(k * math.pi);
            sy = 0.94 + 0.06 * k;
            op = 1;
          }
          // The coin drops in from above and bounces once.
          final ct = Curves.easeIn.transform((t / 0.6).clamp(0.0, 1.0));
          final coinDy = t < 0.6
              ? -26 * (1 - ct)
              : -4 * math.sin(((t - 0.6) / 0.25).clamp(0.0, 1.0) * math.pi);
          return Opacity(
            opacity: op,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Transform.translate(
                  offset: Offset(0, dy),
                  child: Transform(
                    alignment: Alignment.bottomCenter,
                    transform: Matrix4.diagonal3Values(sx, sy, 1),
                    child: Kira(
                      mood: party ? 'party' : 'proud',
                      width: 22,
                      plain: true,
                    ),
                  ),
                ),
                if (!party)
                  Transform.translate(
                    offset: Offset(2, coinDy),
                    child: Opacity(
                      opacity: (t * 5).clamp(0.0, 1.0),
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.accent3,
                          border: Border.all(
                            color: Color.lerp(c.accent3, c.text, 0.38)!,
                            width: 1.2,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A toast's content with the hop in front (or just the words when still).
Widget kiraHopContent(BuildContext context, String text, KiraHop? hop) {
  if (hop == null || _still(context)) return Text(text);
  return Row(
    children: [
      KiraHopMark(look: hop),
      const SizedBox(width: 10),
      Expanded(child: Text(text)),
    ],
  );
}
