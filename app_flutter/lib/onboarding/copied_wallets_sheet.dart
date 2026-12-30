// The one question about salaries and bills that lost their wallet before
// 2.2.2 (lib/data/copied_wallets.dart). It shows what a yes would do to each
// balance. Only its three buttons are answers: closed any other way, it
// changes nothing and comes back the next time the app opens.
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart' show SheetFrame, showDuitfulSheet;
import '../data/copied_wallets.dart';
import '../data/glance.dart' show toSen;
import '../data/state.dart';
import '../haptics.dart';
import '../i18n.dart';
import '../money.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';

/// Null when it was closed without a button: no answer.
Future<CopiedAnswer?> showCopiedWallets(
  BuildContext context,
  Json st,
  DateTime now,
) => showDuitfulSheet<CopiedAnswer>(
  context,
  (_) => CopiedWalletsSheet(
    rows: findCopiedRows(st, now),
    balances: copiedBalances(st, now),
  ),
);

class CopiedWalletsSheet extends StatelessWidget {
  const CopiedWalletsSheet({
    super.key,
    required this.rows,
    required this.balances,
  });

  final List<CopiedRow> rows;
  final List<({String name, double before, double after})> balances;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final now = rows.any((r) => r.missing.isNotEmpty);
    final strong = DuitfulType.body(
      c,
      size: 15.5,
    ).copyWith(fontWeight: FontWeight.w600);
    final quiet = DuitfulType.label(c, size: 14.4);
    void answer(CopiedAnswer a) {
      Haptics.light();
      Navigator.of(context).pop(a);
    }

    Widget pair(String title, String text) => Padding(
      padding: const EdgeInsets.only(top: 10, right: 4),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: strong),
            const SizedBox(height: 2),
            Text(text, style: quiet),
          ],
        ),
      ),
    );

    return SheetFrame(
      key: const Key('copied-wallets'),
      title: tr('Count these in your wallet?'),
      closeKey: const Key('copied-wallets-close'),
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6, right: 4),
          child: Text(
            now
                ? tr(
                    'When these repeated into a new month, an earlier version of Duitful left out their wallet, so the balance didn\'t change.',
                  )
                : tr(
                    'When these repeated into a new month, an earlier version of Duitful left out their wallet. Your balance is right, but next month\'s would be left out too.',
                  ),
            style: quiet,
          ),
        ),
        for (final r in rows)
          pair(
            '${r.name} · ${r.wallet['name']}',
            r.missing.isEmpty ? tr('From now on') : r.months,
          ),
        if (balances.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(tr('Your balance if you count them'), style: strong),
          for (final b in balances)
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 4),
              child: Text(
                '${b.name}: ${formatRm(toSen(b.before))} → ${formatRm(toSen(b.after))}',
                style: quiet,
              ),
            ),
        ],
        const SizedBox(height: 18),
        if (now) ...[
          DuitfulButton(
            key: const Key('copied-wallets-all'),
            big: true,
            label: tr('Count them in the wallet'),
            onPressed: () => answer(CopiedAnswer.all),
          ),
          const SizedBox(height: 8),
        ],
        DuitfulButton(
          key: const Key('copied-wallets-next'),
          big: true,
          look: now ? ButtonLook.ghost : ButtonLook.primary,
          label: now
              ? tr('My balance is right, start from now')
              : tr('Start from now'),
          onPressed: () => answer(CopiedAnswer.next),
        ),
        const SizedBox(height: 4),
        Center(
          child: TextButton(
            key: const Key('copied-wallets-none'),
            onPressed: () => answer(CopiedAnswer.none),
            child: Text(tr('Leave them out')),
          ),
        ),
      ],
    );
  }
}
