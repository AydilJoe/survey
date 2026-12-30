// The on-device AI's faces (web script.js renderAiBadge / renderAiInfo /
// renderAiSettings / renderAiIntro and #ai-think): the header badge (a
// sempoa), "What on-device AI does", the Settings card, Home's one-time
// hello and the thinking sheet. The sempoa means the phone's own AI and
// nothing else; cloud AI+ never shows it.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../haptics.dart';
import '../add/sheet_parts.dart' show SheetFrame, showDuitfulSheet;
import '../data/offered.dart';
import '../data/state.dart' show Json;
import '../i18n.dart';
import '../kira/kira.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import 'device_ai.dart';

/// aiStatusText.
String aiStatusText(Json? st) {
  final s = aiStatus.value;
  if (s == '') return tr('Checking…');
  if (s == 'none') {
    return tr('Not available on this phone; Duitful uses its rules.');
  }
  if (!aiAllowed(st)) return tr('Off · Duitful uses its rules.');
  if (s == 'getting-ready') return tr('Getting ready');
  return tr('On · runs on this phone');
}

bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

// ---------- The sempoa ----------

/// Frame, beam, two rods, six beads; while [counting] the beads flick.
class SempoaMark extends StatefulWidget {
  const SempoaMark({
    super.key,
    this.size = 18,
    this.counting = false,
    this.color,
  });
  final double size;
  final bool counting;
  final Color? color;

  @override
  State<SempoaMark> createState() => _SempoaMarkState();
}

class _SempoaMarkState extends State<SempoaMark>
    with SingleTickerProviderStateMixin {
  late final _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(SempoaMark old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final calm = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
    if (widget.counting && !calm) {
      if (!_t.isAnimating) _t.repeat();
    } else {
      _t
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _SempoaPainter(_t, widget.color ?? c.brandInk),
      ),
    );
  }
}

class _SempoaPainter extends CustomPainter {
  _SempoaPainter(this.t, this.color) : super(repaint: t);
  final Animation<double> t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 20;
    canvas.scale(k);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = color;
    canvas.drawRRect(
      RRect.fromLTRBR(2.2, 2.2, 17.8, 17.8, const Radius.circular(3.2)),
      line
        ..strokeWidth = 1.4
        ..color = color.withValues(alpha: .75),
    );
    line
      ..strokeWidth = 1
      ..color = color.withValues(alpha: .45);
    canvas
      ..drawLine(const Offset(7, 3), const Offset(7, 17), line)
      ..drawLine(const Offset(13, 3), const Offset(13, 17), line);
    canvas.drawLine(
      const Offset(2.9, 8),
      const Offset(17.1, 8),
      line
        ..strokeWidth = 1.6
        ..color = color,
    );
    // Four snap-flicks and a reset: bead n drops to the beam in step n.
    final step = (t.value * 5).floor();
    final bead = Paint()..color = color;
    void b(double x, double y, int n, double to) {
      final dy = step > n && step < 5 ? to - y : 0.0;
      canvas.drawRRect(
        RRect.fromLTRBR(
          x,
          y + dy,
          x + 4.6,
          y + dy + 2.3,
          const Radius.circular(1.15),
        ),
        bead,
      );
    }

    b(4.7, 3.4, 0, 5.6);
    b(10.7, 3.4, 2, 5.6);
    b(4.7, 11.95, 1, 8.9);
    b(4.7, 14.4, 99, 14.4);
    b(10.7, 11.95, 3, 8.9);
    b(10.7, 14.4, 99, 14.4);
  }

  @override
  bool shouldRepaint(_SempoaPainter old) => old.color != color;
}

// ---------- The header badge ----------

const _badgeSeenKey = 'aiBadgeSeen';
final Set<String> _seen = {};

/// Beside the "Duitful" wordmark: only while the phone's AI is ready AND
/// switched on. Counts while a call runs; a tap reopens the thinking sheet
/// during a batch or a call you wait on, else "What on-device AI does".
class AiBadge extends StatelessWidget {
  const AiBadge({super.key, required this.st, this.onSettings});
  final Json st;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([aiStatus, aiThinking]),
      builder: (context, _) {
        if (aiStatus.value != 'on' || !aiAllowed(st)) {
          return const SizedBox.shrink();
        }
        _seen.add(_badgeSeenKey);
        final c = DuitfulColors.of(context);
        final b = aiThinking.batch;
        final label = b != null
            ? '${tr(b.say.isEmpty ? b.label : b.say)} · '
                  '${tr('{done} of {total}', {'done': '${b.done}', 'total': '${b.total}'})}'
            : aiThinking.busy
            ? tr('AI is reading…')
            : tr('On-device AI');
        return Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            key: const Key('ai-badge'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (aiThinking.batch != null || aiThinking.label.isNotEmpty) {
                aiThinking.show();
              } else {
                openAiInfo(context, st: st, onSettings: onSettings);
              }
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
              alignment: Alignment.center,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: DuitfulColors.tint(c.brand, .12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (b != null)
                      Positioned.fill(
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: b.done / b.total,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: DuitfulColors.tint(c.brand, .22),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SempoaMark(size: 16, counting: aiThinking.busy),
                        const SizedBox(width: 4),
                        Text(
                          'AI',
                          style: DuitfulType.label(c, size: 11.5).copyWith(
                            color: c.brandInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------- What on-device AI does ----------

Future<void> openAiInfo(
  BuildContext context, {
  required Json st,
  VoidCallback? onSettings,
}) {
  return showDuitfulSheet<void>(
    context,
    (ctx) => _AiInfoSheet(st: st, onSettings: onSettings),
  );
}

class _AiInfoSheet extends StatelessWidget {
  const _AiInfoSheet({required this.st, this.onSettings});
  final Json st;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final android = !_ios;
    Widget group(String s) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(
        s,
        style: DuitfulType.body(
          c,
          size: 15,
        ).copyWith(fontWeight: FontWeight.w600),
      ),
    );
    Widget item(String key, String title, String body) => Padding(
      key: Key(key),
      padding: const EdgeInsets.only(bottom: 10),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$title  ',
              style: DuitfulType.body(
                c,
                size: 14.5,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
            TextSpan(text: body, style: DuitfulType.label(c, size: 14)),
          ],
        ),
      ),
    );
    Widget dot(String s) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text('·  $s', style: DuitfulType.label(c, size: 14)),
    );
    return SheetFrame(
      title: tr('What on-device AI does'),
      closeKey: const Key('ai-info-close-x'),
      children: [
        group(tr("When the rules aren't sure")),
        item(
          'ai-info-receipts',
          tr('Receipts'),
          tr(
            'A second look when a receipt is hard to read. It keeps a total only if the receipt prints it.',
          ),
        ),
        if (android)
          item(
            'ai-info-alerts',
            tr('Bank alerts'),
            tr(
              "Places alerts the rules can't read: money in or out, who and category. Never the amount.",
            ),
          ),
        if (android)
          item(
            'ai-info-statements',
            tr('Bank statements'),
            tr(
              "Suggests a category and a cleaner payee name, from the line's own words.",
            ),
          ),
        if (android)
          item(
            'ai-info-tax',
            tr('Tax relief'),
            tr(
              'Suggests which relief a shop name may fit, for you to check. It never claims for you.',
            ),
          ),
        item(
          'ai-info-voice',
          tr('Voice entries'),
          tr(
            "When Kira isn't sure: money in or out, and the category. Never the amount.",
          ),
        ),
        item(
          'ai-info-recap',
          tr('Monthly recap'),
          tr('Rewords the recap in English. Every number must match your own.'),
        ),
        group(tr('What it never does')),
        dot(tr('Nothing is uploaded. It runs on this phone.')),
        dot(tr('It never makes up an amount.')),
        dot(tr('No chat, no advice.')),
        dot(tr('Nothing is saved until you OK it.')),
        if (aiPlusOffered) ...[
          group(tr('Duitful AI+ (cloud, optional)')),
          dot(
            tr(
              'Off by default. Only runs when you subscribe and turn it on in Settings.',
            ),
          ),
          dot(
            tr(
              'Redacted on your device first; never sends your vault; zero server storage; Google Paid Tier (no training).',
            ),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          tr('Model: {m}', {
            'm': android ? 'Gemini Nano' : tr("Apple's on-device model"),
          }),
          style: DuitfulType.label(c, size: 13),
        ),
        ValueListenableBuilder(
          valueListenable: aiStatus,
          builder: (context, _, _) => Text(
            aiStatusText(st),
            key: const Key('ai-info-status'),
            style: DuitfulType.label(c, size: 13),
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (onSettings != null)
              DuitfulButton(
                key: const Key('ai-info-settings'),
                label: tr('AI settings'),
                look: ButtonLook.ghost,
                onPressed: () {
                  Navigator.of(context).pop();
                  onSettings!();
                },
              ),
            DuitfulButton(
              key: const Key('ai-info-done'),
              label: tr('Done'),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------- Settings → On-device AI ----------

class AiSettingsCard extends StatelessWidget {
  const AiSettingsCard({super.key, required this.st, required this.save});
  final Json st;
  final Future<void> Function() save;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return ValueListenableBuilder(
      valueListenable: aiStatus,
      builder: (context, _, _) => LedgerCard(
        key: const Key('ai-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SempoaMark(size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(tr('On-device AI'), style: DuitfulType.title(c)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _ios
                  ? tr('Helps with receipts and your monthly recap.')
                  : tr(
                      'Helps with receipts, bank alerts, statements, tax relief and your monthly recap.',
                    ),
              style: DuitfulType.label(c, size: 14),
            ),
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                key: const Key('pref-ai'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _ios
                      ? tr("Use this phone's AI for receipts and your recap")
                      : tr("Use this phone's AI for receipts and bank alerts"),
                  style: DuitfulType.body(c, size: 15),
                ),
                value: aiAllowed(st),
                onChanged: Haptics.ticked((on) async {
                  st['aiEnabled'] = on;
                  aiStatus.poke();
                  await save();
                }),
              ),
            ),
            Text(
              aiStatusText(st),
              key: const Key('ai-status'),
              style: DuitfulType.label(c, size: 13.5),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('ai-info-open'),
                onPressed: () => openAiInfo(context, st: st),
                child: Text(tr('What it does')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- Home: the one-time hello ----------

/// renderAiIntro: when the AI is on and allowed, once (shown on one day; a
/// later day it's gone even if never closed).
bool aiIntroDue(Json st, String today) {
  if (aiStatus.value != 'on' || !aiAllowed(st) || st['aiIntroSeen'] == true) {
    return false;
  }
  final on = '${st['aiIntroShownOn'] ?? ''}';
  return on.isEmpty || on == today;
}

class AiIntroCard extends StatelessWidget {
  const AiIntroCard({
    super.key,
    required this.st,
    required this.today,
    required this.save,
  });
  final Json st;
  final String today;
  final VoidCallback save;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: aiStatus,
      builder: (context, _, _) {
        if (!aiIntroDue(st, today)) return const SizedBox.shrink();
        if ('${st['aiIntroShownOn'] ?? ''}' != today) {
          st['aiIntroShownOn'] = today;
          WidgetsBinding.instance.addPostFrameCallback((_) => save());
        }
        final c = DuitfulColors.of(context);
        return LedgerCard(
          key: const Key('ai-intro'),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2, right: 10),
                child: SempoaMark(size: 26),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Your phone’s AI is ready'),
                      style: DuitfulType.title(c),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _ios
                          ? tr(
                              'Duitful uses this on-device AI to read tricky receipts, privately. Nothing leaves your phone.',
                            )
                          : tr(
                              'Duitful uses this on-device AI to read tricky receipts and bank alerts, privately. Nothing leaves your phone.',
                            ),
                      style: DuitfulType.label(c, size: 14),
                    ),
                    TextButton(
                      key: const Key('ai-intro-info'),
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () => openAiInfo(context, st: st),
                      child: Text(tr('What it does')),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('ai-intro-close'),
                tooltip: tr('Close'),
                icon: const Icon(Icons.close, size: 20),
                onPressed: () {
                  st['aiIntroSeen'] = true;
                  aiStatus.poke();
                  save();
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---------- The thinking sheet ----------

/// Wraps the app: while a call you wait on (or a batch) runs, a card rises
/// with counting Kira, the task and its progress. Hide tucks it into the
/// badge; the call carries on.
class AiThinkingLayer extends StatelessWidget {
  const AiThinkingLayer({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        ListenableBuilder(
          listenable: aiThinking,
          builder: (context, _) {
            final open = aiThinking.sheetOpen;
            return Positioned.fill(
              child: IgnorePointer(
                ignoring: !open,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: open
                      ? const _ThinkSheet(key: Key('ai-think'))
                      : const SizedBox.shrink(),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _ThinkSheet extends StatelessWidget {
  const _ThinkSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final b = aiThinking.batch;
    return SizedBox.expand(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: aiThinking.hide,
        child: ColoredBox(
          color: DuitfulColors.tint(const Color(0xFF181411), 0.32),
          child: SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: GestureDetector(
                onTap: () {},
                child: Container(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                  constraints: const BoxConstraints(maxWidth: 420),
                  decoration: BoxDecoration(
                    color: c.card,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Kira(mood: 'counting', ai: true, width: 72),
                        const SizedBox(height: 10),
                        Text(
                          tr("Your phone's AI is reading…"),
                          textAlign: TextAlign.center,
                          style: DuitfulType.title(c),
                        ),
                        if (aiThinking.label.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            tr(aiThinking.label),
                            key: const Key('ai-think-task'),
                            textAlign: TextAlign.center,
                            style: DuitfulType.label(c, size: 14),
                          ),
                        ],
                        if (b != null) ...[
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: b.done / b.total,
                              minHeight: 6,
                              color: c.brand,
                              backgroundColor: DuitfulColors.tint(c.brand, .15),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            tr('{done} of {total}', {
                              'done': '${b.done}',
                              'total': '${b.total}',
                            }),
                            key: const Key('ai-think-count'),
                            style: DuitfulType.label(c, size: 13),
                          ),
                        ],
                        TextButton(
                          key: const Key('ai-think-hide'),
                          onPressed: aiThinking.hide,
                          child: Text(tr('Hide')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps the analyzer quiet about dart:math when unused on some paths.
double aiProgress(AiBatch b) => math.min(1, b.done / b.total);
