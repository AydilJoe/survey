// "Finish setting up · {n} left" (#setup-finish): what the short first-run
// setup leaves for later (and what an older vault never got asked), in one
// quiet card; each item opens the sheet that adds it. ✕ closes it for good,
// and so does having it all.
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart' show showDuitfulSheet;
import '../data/state.dart';
import '../haptics.dart';
import '../i18n.dart';
import '../savings/goal_sheet.dart';
import '../savings/wallets_card.dart' show WalletSheet;
import '../split/split_payto_sheet.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';
import 'setup_core.dart';

class SetupFinishCard extends StatelessWidget {
  const SetupFinishCard({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    required this.say,
  });

  final DuitfulState state;
  final DateTime now;
  final VoidCallback onChanged;
  final void Function(String) say;

  Future<void> _open(BuildContext context, String k) async {
    switch (k) {
      case 'name' || 'payto':
        if (await showSplitPayToSheet(context, state: state, now: now)) {
          onChanged();
        }
      case 'wallet':
        final toast = await showDuitfulSheet<String>(
          context,
          (_) => WalletSheet(
            state: state,
            now: now,
            editId: null,
            say: (t, {action}) => say(t),
            onChanged: onChanged,
          ),
        );
        if (toast == null) return;
        onChanged();
        if (toast.isNotEmpty) say(toast);
      default:
        final r = await showGoalSheet(context, state: state, now: now);
        if (r != null) onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = setupFinishItems(state.raw);
    if (items.isEmpty) return const SizedBox.shrink();
    final c = DuitfulColors.of(context);
    return LedgerCard(
      key: const Key('setup-finish'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            title: tr('Finish setting up · {n} left', {'n': items.length}),
            trailing: IconButton(
              key: const Key('setup-finish-close'),
              tooltip: tr('Dismiss'),
              onPressed: () {
                state.raw['setupCardOff'] = true;
                onChanged();
              },
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              icon: GlyphIcon(Glyph.close, size: 18, color: c.muted),
            ),
          ),
          for (final k in items)
            InkWell(
              key: Key('setup-finish-$k'),
              borderRadius: DuitfulRadii.mdAll,
              onTap: () {
                Haptics.light();
                _open(context, k);
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        setupFinishLabel(k),
                        style: DuitfulType.body(c, size: 15),
                      ),
                    ),
                    Transform.rotate(
                      angle: -1.5708,
                      child: GlyphIcon(
                        Glyph.chevronDown,
                        size: 18,
                        color: c.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
