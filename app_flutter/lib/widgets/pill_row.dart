import 'package:material_ui/material_ui.dart';

import '../haptics.dart';
import '../shell/bottom_bar.dart' show Pressable;
import '../theme/theme.dart';
import '../theme/tokens.dart';

/// One choice out of two or three, as pills side by side (the payoff
/// strategies' look, 44px tall so each is an easy target). [keyOf] names a
/// pill for the tests.
class PillRow<T> extends StatelessWidget {
  const PillRow({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    required this.keyOf,
  });

  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final String Function(T) keyOf;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (i, (v, label)) in options.indexed) ...[
        if (i > 0) const SizedBox(width: 6),
        Expanded(
          child: _Pill(
            key: Key(keyOf(v)),
            label: label,
            on: v == value,
            onTap: () {
              if (v == value) return;
              Haptics.selection();
              onChanged(v);
            },
          ),
        ),
      ],
    ],
  );
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: on,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 150),
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on
                ? DuitfulColors.mix(c.brand, 0.14, c.card)
                : DuitfulColors.tint(c.cardSoft, 0.6),
            borderRadius: DuitfulRadii.pillAll,
            border: Border.all(
              color: on
                  ? DuitfulColors.tint(c.brand, 0.65)
                  : DuitfulColors.tint(c.border, 0.6),
              width: on ? 1.2 : hairline,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DuitfulType.label(
              c,
              size: 14,
              weight: on ? FontWeight.w600 : FontWeight.w500,
              color: on ? c.text : c.ink2,
            ),
          ),
        ),
      ),
    );
  }
}
