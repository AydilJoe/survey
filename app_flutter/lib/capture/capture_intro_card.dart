/// "Log spends from bank alerts" on Home (#capture-intro, renderCaptureIntro
/// in app/script.js): Android only, while notification access is off, once
/// a spend was logged by hand. "Not now" is kept per phone, not in the
/// vault: a backup restored on a new phone has no access yet.
library;

import 'package:material_ui/material_ui.dart';

import '../data/local_store.dart';
import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import 'capture_channel.dart';

/// The web's localStorage key, so the choice moves over with the data.
const kCaptureIntroLater = 'duitful-capture-intro-later';

class CaptureIntroCard extends StatefulWidget {
  const CaptureIntroCard({
    super.key,
    required this.store,
    required this.access,
    required this.loggedSpend,
    this.waiting = false,
  });

  /// The phone's own store (the vault's), for "Not now".
  final LocalStore store;

  /// Notification access: true, false, or null while not known.
  final bool? access;
  final bool loggedSpend;

  /// Another ask is on Home: one at a time.
  final bool waiting;

  @override
  State<CaptureIntroCard> createState() => _CaptureIntroCardState();
}

class _CaptureIntroCardState extends State<CaptureIntroCard> {
  bool? _later;

  @override
  void initState() {
    super.initState();
    widget.store.get(kCaptureIntroLater).then((v) {
      if (mounted) setState(() => _later = v == '1');
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.waiting ||
        widget.access != false ||
        !widget.loggedSpend ||
        _later != false ||
        !captureKit.available) {
      return const SizedBox.shrink();
    }
    final c = DuitfulColors.of(context);
    return LedgerCard(
      key: const Key('capture-intro'),
      color: c.classic ? null : c.cardSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              tr('Log spends from bank alerts'),
              style: DuitfulType.title(c).copyWith(fontSize: 17),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              'Duitful can read alerts from your bank and e-wallet apps that show an amount, and turn them into entries for you to check. It skips OTPs and other apps. Everything stays on this phone.',
            ),
            style: DuitfulType.body(c, size: 14.4),
          ),
          const SizedBox(height: 4),
          Text(
            tr('Android will ask to let Duitful read notifications.'),
            style: DuitfulType.label(c),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DuitfulButton(
                key: const Key('capture-intro-allow'),
                label: tr('Allow access'),
                onPressed: captureKit.openSettings,
              ),
              DuitfulButton(
                key: const Key('capture-intro-later'),
                label: tr('Not now'),
                look: ButtonLook.ghost,
                onPressed: () {
                  widget.store.set(kCaptureIntroLater, '1');
                  setState(() => _later = true);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
