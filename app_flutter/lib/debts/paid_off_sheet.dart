// The moment a debt reaches zero (#debt-paid-dialog, showDebtPaidOff in
// app/script.js): which debt, how many are left and the next one up, what
// was paid through the app and what it frees each month. Words from
// paidOffView in lib/data/debt_form.dart.
import 'package:material_ui/material_ui.dart';

import '../haptics.dart';
import '../kira/kira_moments.dart';

import '../widgets/tab_bits.dart';
import '../widgets/glyphs.dart';

import '../add/sheet_parts.dart';
import '../data/debt_form.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';

Future<void> showPaidOffSheet(BuildContext context, PaidOffView v) {
  Haptics.heavy();
  return showDuitfulSheet<void>(context, (_) => PaidOffSheet(view: v));
}

class PaidOffSheet extends StatelessWidget {
  const PaidOffSheet({super.key, required this.view});
  final PaidOffView view;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      key: const Key('paid-off-sheet'),
      title: view.title,
      titleColor: c.gain,
      closeKey: const Key('paid-off-close'),
      children: [
        // Party Kira and the confetti beside the seal (#debt-paid-kira).
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const KiraCelebrate(key: Key('paid-off-kira'), width: 46),
              const SizedBox(width: 12),
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: DuitfulColors.tint(c.gain, 0.14),
                ),
                child: uiIcon(
                  c,
                  Glyph.check,
                  Icons.check_rounded,
                  size: 38,
                  color: c.gain,
                ),
              ),
            ],
          ),
        ),
        Text(
          view.sub,
          key: const Key('paid-off-sub'),
          textAlign: TextAlign.center,
          style: DuitfulType.body(c, size: 15.5),
        ),
        const SizedBox(height: 10),
        for (final s in view.stats)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                uiIcon(c, Glyph.check, Icons.check, size: 16, color: c.gain),
                const SizedBox(width: 8),
                Expanded(child: Text(s, style: DuitfulType.label(c, size: 14))),
              ],
            ),
          ),
        const SizedBox(height: 14),
        DuitfulButton(
          key: const Key('paid-off-done'),
          label: view.done,
          big: true,
          look: ButtonLook.gain,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
