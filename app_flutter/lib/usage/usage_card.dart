/// The one-time notice on Home about usage counts, for new and existing
/// installs alike. Nothing is sent until the person taps "Keep on"; "Turn
/// off" clears what was waiting. Settings has the same switch.
library;

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import 'usage.dart';

class UsageNoticeCard extends StatelessWidget {
  const UsageNoticeCard({super.key, required this.usage, this.say});

  final Usage usage;
  final void Function(String)? say;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: usage,
      builder: (context, _) {
        if (!usage.asking) return const SizedBox.shrink();
        final c = DuitfulColors.of(context);
        return LedgerCard(
          key: const Key('usage-notice'),
          color: c.classic ? null : c.cardSoft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  tr('Help make Duitful better'),
                  style: DuitfulType.title(c).copyWith(fontSize: 17),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tr(
                  'Duitful can count which screens and steps you use, like opening Debts or finishing setup, so we can see where it is hard to use. Never amounts, names or anything you type.',
                ),
                style: DuitfulType.body(c, size: 14.4),
              ),
              const SizedBox(height: 4),
              Text(
                tr(
                  'Nothing is sent until you choose. You can change it any time in Settings.',
                ),
                style: DuitfulType.label(c),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  DuitfulButton(
                    key: const Key('usage-keep-on'),
                    label: tr('Keep on'),
                    onPressed: () {
                      usage.setChoice(UsageChoice.on);
                      say?.call(tr('Thanks. Usage counts are on.'));
                    },
                  ),
                  DuitfulButton(
                    key: const Key('usage-turn-off'),
                    label: tr('Turn off'),
                    look: ButtonLook.ghost,
                    onPressed: () {
                      usage.setChoice(UsageChoice.off);
                      say?.call(tr('Usage counts are off. Nothing is sent.'));
                    },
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
