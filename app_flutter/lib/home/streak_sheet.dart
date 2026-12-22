// The daily check-in streak on Home: the Today card's chip and the streak
// sheet (streak.js: renderStreak, renderStreakDialog, #streak-dialog).
import 'package:material_ui/material_ui.dart';

import '../haptics.dart';
import '../add/sheet_parts.dart';
import '../data/state.dart' show Json;
import '../data/streak.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/motion.dart';
import '../i18n.dart';
import '../kira/kira.dart' show Kira;

/// The flame from the web app's markup (24-unit box).
class StreakFlame extends StatelessWidget {
  const StreakFlame({
    super.key,
    required this.size,
    required this.stroke,
    this.fill,
  });

  final double size;
  final Color stroke;
  final Color? fill;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _FlamePainter(stroke, fill),
  );
}

class _FlamePainter extends CustomPainter {
  _FlamePainter(this.stroke, this.fill);
  final Color stroke;
  final Color? fill;

  static Path _path() => Path()
    ..moveTo(12, 2.5)
    ..cubicTo(12.4, 5.9, 9.8, 7.9, 9.8, 10.7)
    ..cubicTo(9.8, 12.1, 10.7, 13.2, 12, 13.2)
    ..cubicTo(13.8, 13.2, 14.8, 11.5, 14.4, 9.5)
    ..cubicTo(16.9, 11.2, 18.2, 13.7, 18.2, 16.4)
    ..arcToPoint(const Offset(5.8, 16.4), radius: const Radius.circular(6.2))
    ..cubicTo(5.8, 12.7, 8.3, 9.5, 12, 2.5)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final p = _path();
    if (fill != null) canvas.drawPath(p, Paint()..color = fill!);
    canvas.drawPath(
      p,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = fill != null ? 1.4 : 1.9
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_FlamePainter old) =>
      old.stroke != stroke || old.fill != fill;
}

/// `#streak-pill`: the flame and "{n}d"; lit once today is checked in, with
/// a small pop the moment it lights.
class StreakPill extends StatefulWidget {
  const StreakPill({super.key, required this.info, required this.onTap});

  final StreakInfo info;
  final VoidCallback onTap;

  @override
  State<StreakPill> createState() => _StreakPillState();
}

class _StreakPillState extends State<StreakPill>
    with SingleTickerProviderStateMixin {
  late final _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );

  @override
  void didUpdateWidget(StreakPill old) {
    super.didUpdateWidget(old);
    final motion = !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (motion && !old.info.checkedInToday && widget.info.checkedInToday) {
      _pop.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final info = widget.info;
    final lit = info.checkedInToday;
    final label = lit
        ? tr('Daily check-in streak: {n} days, checked in today', {
            'n': info.current,
          })
        : tr('Daily check-in streak: {n} days', {'n': info.current});
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _pop,
        builder: (context, child) {
          final t = Curves.easeOutCubic.transform(_pop.value);
          final s = 1 + 0.09 * (t < 0.45 ? t / 0.45 : (1 - t) / 0.55);
          return Transform.scale(scale: _pop.isAnimating ? s : 1, child: child);
        },
        child: GestureDetector(
          key: const Key('streak-pill'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            // 44px tall target around the 28px pill.
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Container(
              constraints: const BoxConstraints(minHeight: 28),
              padding: const EdgeInsets.fromLTRB(7, 3, 10, 3),
              decoration: BoxDecoration(
                borderRadius: DuitfulRadii.pillAll,
                color: lit ? Color.lerp(c.card, c.brand, 0.14) : c.cardSoft,
                border: Border.all(
                  color: lit ? c.brand.withValues(alpha: 0.38) : c.border,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  StreakFlame(
                    size: 14,
                    stroke: lit ? c.brandInk : c.muted,
                    fill: lit ? c.brand : null,
                  ),
                  const SizedBox(width: DuitfulSpace.s4),
                  Text(
                    tr('{n}d', {'n': info.current}),
                    key: const Key('streak-pill-count'),
                    style: DuitfulType.label(c, size: 13).copyWith(
                      fontWeight: FontWeight.w600,
                      color: lit ? c.brandInk : c.muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the streak sheet. It reads [raw] afresh on every change, so a
/// check-in from inside it shows at once.
Future<void> showStreakSheet(
  BuildContext context, {
  required Json raw,
  required DateTime Function() now,
  required Future<void> Function() onNoSpend,
  required Future<void> Function(bool on) onReminder,
}) => showDuitfulSheet<void>(
  context,
  (_) => StreakSheet(
    raw: raw,
    now: now,
    onNoSpend: onNoSpend,
    onReminder: onReminder,
  ),
);

class StreakSheet extends StatefulWidget {
  const StreakSheet({
    super.key,
    required this.raw,
    required this.now,
    required this.onNoSpend,
    required this.onReminder,
  });

  final Json raw;
  final DateTime Function() now;
  final Future<void> Function() onNoSpend;
  final Future<void> Function(bool on) onReminder;

  @override
  State<StreakSheet> createState() => _StreakSheetState();
}

class _StreakSheetState extends State<StreakSheet> {
  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final info = computeStreak(widget.raw, streakIso(widget.now()));
    final String sub;
    if (info.todayKind == 'no-spend') {
      sub = tr('Checked in today (no spend).');
    } else if (info.checkedInToday) {
      sub = tr('Checked in today.');
    } else if (info.current > 0) {
      sub = tr('Log an entry or tap No spend today to keep it going.');
    } else {
      sub = tr('Log an entry or tap No spend today to start.');
    }
    final lit = info.checkedInToday;
    final kiraMood = info.todayKind == 'no-spend'
        ? 'sleepy'
        : info.current > 0
        ? 'proud'
        : 'happy';
    return SheetFrame(
      key: const Key('streak-sheet'),
      title: tr('Daily check-in streak'),
      closeKey: const Key('streak-close'),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // Sleepy on a no-spend day, proud while a streak runs.
            Kira(
              key: Key('streak-kira-$kiraMood'),
              mood: kiraMood,
              width: 44,
              moment: true,
            ),
            const SizedBox(width: 12),
            Container(
              width: 64,
              height: 64,
              margin: const EdgeInsets.only(top: 4, bottom: 10),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: lit ? Color.lerp(c.card, c.brand, 0.16) : c.cardSoft,
                border: Border.all(
                  color: lit ? c.brand.withValues(alpha: 0.4) : c.line,
                ),
              ),
              alignment: Alignment.center,
              child: StreakFlame(
                size: 32,
                stroke: lit ? c.brandInk : c.muted,
                fill: lit ? c.brand : null,
              ),
            ),
          ],
        ),
        Text(
          trn(info.current, '{n} day', '{n} days'),
          key: const Key('streak-sheet-count'),
          textAlign: TextAlign.center,
          style: DuitfulType.figure(c, weight: FontWeight.w600, size: 30),
        ),
        const SizedBox(height: 4),
        Text(
          sub,
          key: const Key('streak-sheet-sub'),
          textAlign: TextAlign.center,
          style: DuitfulType.label(c, size: 14),
        ),
        const SizedBox(height: 16),
        Semantics(
          container: true,
          label: tr('This week'),
          child: Row(
            children: [
              for (final d in info.weekDays) Expanded(child: _WeekDay(day: d)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _MetaTile(
                label: tr('Longest streak'),
                value: trn(info.best, '{n} day', '{n} days'),
                valueKey: const Key('streak-sheet-best'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetaTile(
                label: tr('Free freeze this week'),
                value: tr('{left} of {max} left', {
                  'left': info.freezesLeftThisWeek,
                  'max': kStreakFreezesPerWeek,
                }),
                valueKey: const Key('streak-sheet-freezes'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          tr('One missed day a week is forgiven automatically.'),
          style: DuitfulType.label(c, size: 12.8),
        ),
        if (!info.checkedInToday) ...[
          const SizedBox(height: 14),
          DuitfulButton(
            key: const Key('streak-sheet-nospend'),
            label: tr('No spend today'),
            onPressed: () async {
              await widget.onNoSpend();
              if (mounted) setState(() {});
            },
          ),
        ],
        const SizedBox(height: 6),
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            key: const Key('streak-sheet-reminder'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              tr('Evening check-in reminder (8:30pm)'),
              style: DuitfulType.body(c, size: 15),
            ),
            value: info.reminder,
            onChanged: Haptics.ticked((on) async {
              await widget.onReminder(on);
              if (mounted) setState(() {});
            }),
          ),
        ),
      ],
    );
  }
}

class _MetaTile extends StatelessWidget {
  const _MetaTile({
    required this.label,
    required this.value,
    required this.valueKey,
  });

  final String label;
  final String value;
  final Key valueKey;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.cardSoft,
        borderRadius: DuitfulRadii.mdAll,
        border: c.classic ? Border.all(color: c.line, width: hairline) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: DuitfulType.label(c, size: 12.5)),
          const SizedBox(height: 2),
          Text(
            value,
            key: valueKey,
            style: DuitfulType.body(
              c,
              size: 16,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _WeekDay extends StatelessWidget {
  const _WeekDay({required this.day});

  final StreakDay day;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final status = switch (day.state) {
      'done' => tr('Checked in'),
      'no-spend' => tr('No spend day'),
      'frozen' => tr('Streak freeze'),
      'today' => tr('Today'),
      'missed' => tr('Missed'),
      _ => tr('Upcoming'),
    };
    final done = day.state == 'done' || day.state == 'no-spend';
    final frozen = day.state == 'frozen';
    final Color bg;
    final Color fg;
    final Color edge;
    if (done) {
      bg = c.brand;
      edge = c.brand;
      fg = dark ? c.stage : Colors.white;
    } else if (frozen) {
      bg = Color.lerp(c.card, c.primary, 0.16)!;
      edge = c.primary.withValues(alpha: 0.48);
      fg = c.primary;
    } else {
      bg = day.state == 'today' ? Colors.transparent : c.card;
      edge = day.state == 'today' ? c.brandInk : c.border;
      fg = c.muted;
    }
    final faded = day.state == 'future';
    return Semantics(
      label: '${tr(day.label)}: $status',
      excludeSemantics: true,
      child: Opacity(
        opacity: faded ? 0.55 : 1,
        child: Column(
          key: Key('streak-day-${day.iso}'),
          children: [
            // A check-in from this sheet fills today's circle.
            PopOn(
              on: done,
              low: 0.7,
              child: AnimatedContainer(
                duration: stillMotion(context) ? Duration.zero : kOpenDuration,
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: bg,
                  border: Border.all(color: edge, width: 1.5),
                ),
                alignment: Alignment.center,
                child: done
                    ? Icon(Icons.check_rounded, size: 17, color: fg)
                    : frozen
                    ? Icon(Icons.ac_unit_rounded, size: 15, color: fg)
                    : null,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              tr(day.label),
              style: DuitfulType.label(c, size: 12).copyWith(
                fontWeight: day.isToday ? FontWeight.w600 : null,
                color: day.isToday ? c.text : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
