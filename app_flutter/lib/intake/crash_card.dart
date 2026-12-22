/// The card on Home after an error: send the report, always send them, or
/// don't. "See what's sent" shows the report itself. Settings has the
/// "Always send" switch.
library;

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import 'intake.dart';

class CrashReportCard extends StatefulWidget {
  const CrashReportCard({super.key, required this.intake, this.say});

  final Intake intake;
  final void Function(String)? say;

  @override
  State<CrashReportCard> createState() => _CrashReportCardState();
}

class _CrashReportCardState extends State<CrashReportCard> {
  bool _open = false;
  bool _busy = false;

  String _shown() => [
    for (final r in widget.intake.waiting)
      [
        '${r['type']} (${r['reason']})',
        ...(r['frames'] as List).map((f) => '$f'),
        'Screen: ${r['screen']}',
        'Duitful ${r['v']}, ${widget.intake.platform} ${widget.intake.os}'
            .trim(),
      ].join('\n'),
  ].join('\n\n');

  Future<void> _send({required bool always}) async {
    setState(() => _busy = true);
    final i = widget.intake;
    if (always) {
      await i.setAlways(true);
    } else {
      await i.sendWaiting();
    }
    if (!mounted) return;
    setState(() => _busy = false);
    widget.say?.call(
      i.waiting.isEmpty
          ? tr('Report sent. Thank you.')
          : always
          ? tr("Couldn't send now. It goes the next time you're online.")
          : tr("Couldn't send. Check your connection and try again."),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.intake,
      builder: (context, _) {
        if (!widget.intake.asking && !_busy) return const SizedBox.shrink();
        final c = DuitfulColors.of(context);
        return LedgerCard(
          key: const Key('crash-notice'),
          color: c.classic ? null : c.cardSoft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  tr('Duitful ran into a problem'),
                  style: DuitfulType.title(c).copyWith(fontSize: 17),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tr(
                  'A report shows where in the app it happened, so it can be fixed. Never amounts, names or anything you typed. Nothing is sent until you choose.',
                ),
                style: DuitfulType.body(c, size: 14.4),
              ),
              if (_open) ...[
                const SizedBox(height: 10),
                SelectableText(
                  _shown(),
                  key: const Key('crash-shown'),
                  style: DuitfulType.label(c),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  DuitfulButton(
                    key: const Key('crash-send'),
                    label: tr('Send report'),
                    busy: _busy,
                    onPressed: _busy ? null : () => _send(always: false),
                  ),
                  DuitfulButton(
                    key: const Key('crash-always'),
                    label: tr('Always send'),
                    look: ButtonLook.ghost,
                    onPressed: _busy ? null : () => _send(always: true),
                  ),
                  DuitfulButton(
                    key: const Key('crash-drop'),
                    label: tr("Don't send"),
                    look: ButtonLook.ghost,
                    onPressed: _busy ? null : widget.intake.dropWaiting,
                  ),
                  DuitfulButton(
                    key: const Key('crash-see'),
                    label: _open ? tr('Hide details') : tr("See what's sent"),
                    look: ButtonLook.ghost,
                    onPressed: () => setState(() => _open = !_open),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
