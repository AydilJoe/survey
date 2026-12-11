import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';

/// A section of the ledger page (2.0, `docs/flutter-uiux-2.0.md`): no box,
/// no shadow, one ruled line above it, the way a page in a ledger book
/// separates its entries. A [color] makes it a tinted well instead (a note
/// that must stand apart), still without a border or a shadow.
class LedgerCard extends StatelessWidget {
  const LedgerCard({
    super.key,
    required this.child,
    this.color,
    this.padding = const EdgeInsets.fromLTRB(4, 20, 4, 20),
  });

  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    if (color != null) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color,
          borderRadius: DuitfulRadii.smAll,
        ),
        child: child,
      );
    }
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: c.border, width: hairline),
        ),
      ),
      child: child,
    );
  }
}

/// A card's heading row: Instrument Sans title on the left, an optional quiet figure
/// on the right (`.card-head`).
class CardHead extends StatelessWidget {
  const CardHead({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: DuitfulType.title(c)),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
