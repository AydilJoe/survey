import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../widgets/pill_row.dart';

/// The two halves of the Debts tab: what you owe, and what people owe you.
enum DebtSide { owe, lent }

class DebtSideSwitch extends StatelessWidget {
  const DebtSideSwitch({
    super.key,
    required this.side,
    required this.onChanged,
  });

  final DebtSide side;
  final ValueChanged<DebtSide> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: PillRow<DebtSide>(
      options: [(DebtSide.owe, tr('I owe')), (DebtSide.lent, tr('I lent'))],
      value: side,
      onChanged: onChanged,
      keyOf: (s) => 'debts-side-${s.name}',
    ),
  );
}
