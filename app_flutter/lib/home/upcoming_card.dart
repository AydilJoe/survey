import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/glance.dart';
import '../money.dart';
import '../shell/bottom_bar.dart' show Pressable;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';
import '../widgets/motion.dart';
import '../i18n.dart';

/// Upcoming (`#upcoming-card`): three at most, then "+{n} more coming up".
class UpcomingCard extends StatelessWidget {
  const UpcomingCard({super.key, required this.glance, this.onOpen});

  final HomeGlance glance;

  /// A tap on a debt or a bill opens its payment. Money coming in has
  /// nothing to pay, so its row stays still.
  final ValueChanged<Upcoming>? onOpen;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final shown = glance.upcomingShown;
    if (shown.isEmpty) return const SizedBox.shrink();
    final n = glance.upcomingDays;
    return LedgerCard(
      key: const Key('upcoming-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            title: tr('Upcoming'),
            trailing: Text(
              trn(n, 'Next {n} day', 'Next {n} days'),
              style: DuitfulType.label(
                c,
                size: 12.8,
              ).copyWith(fontFeatures: kTabular),
            ),
          ),
          LandingRows(
            wait: true,
            rows: [
              for (final (i, item) in shown.indexed)
                (
                  '${item.kind.name}:${item.id}',
                  Padding(
                    padding: EdgeInsets.only(top: i > 0 ? DuitfulSpace.s8 : 0),
                    child: _UpcomingTile(
                      item: item,
                      onTap: onOpen == null || item.incoming
                          ? null
                          : () => onOpen!(item),
                    ),
                  ),
                ),
            ],
          ),
          if (glance.upcomingMore > 0)
            Padding(
              padding: const EdgeInsets.only(top: DuitfulSpace.s8),
              child: Text(
                tr('+{n} more coming up', {'n': glance.upcomingMore}),
                style: DuitfulType.label(c),
              ),
            ),
        ],
      ),
    );
  }
}

class _UpcomingTile extends StatelessWidget {
  const _UpcomingTile({required this.item, this.onTap});

  final Upcoming item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final tap = onTap;
    final tile = Container(
      padding: c.classic
          ? const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: DuitfulSpace.s8,
            )
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: c.classic
          ? BoxDecoration(
              color: c.card,
              borderRadius: DuitfulRadii.mdAll,
              border: Border.all(color: c.line, width: hairline),
            )
          // Soft: a filled pebble on the card, no border.
          : BoxDecoration(color: c.bg, borderRadius: DuitfulRadii.mdAll),
      child: Row(
        children: [
          DayChip(item: item),
          const SizedBox(width: DuitfulSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DuitfulType.body(c)
                      .copyWith(fontWeight: FontWeight.w500, height: 1.35),
                ),
                Text(item.sub, style: DuitfulType.label(c, size: 12)),
              ],
            ),
          ),
          const SizedBox(width: DuitfulSpace.s12),
          // Money in is green; a bill or a payment is plain ink.
          Text(
            formatRm(item.sen),
            style: DuitfulType.figure(
              c,
              color: item.incoming ? c.gain : c.text,
            ),
          ),
          if (tap != null) ...[
            const SizedBox(width: 6),
            ExcludeSemantics(
              child: Transform.rotate(
                angle: -math.pi / 2,
                child: GlyphIcon(Glyph.chevronDown, size: 16, color: c.muted),
              ),
            ),
          ],
        ],
      ),
    );
    if (tap == null) return tile;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Pressable(
          key: Key('upcoming-${item.kind.name}-${item.id}'),
          onTap: tap,
          child: tile,
        ),
      ),
    );
  }
}

/// Late / Today / Tmrw / {n}d, tinted from the token that explains it.
class DayChip extends StatelessWidget {
  const DayChip({super.key, required this.item});

  final Upcoming item;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final (Color fg, Color bg, Color edge) = switch (item) {
      Upcoming(delta: < 0) => (
        c.danger,
        DuitfulColors.tint(c.primary, 0.18),
        DuitfulColors.tint(c.primary, 0.45),
      ),
      Upcoming(incoming: true) => (
        c.gain,
        DuitfulColors.tint(c.gain, 0.12),
        DuitfulColors.tint(c.gain, 0.35),
      ),
      Upcoming(delta: 0) => (
        c.danger,
        DuitfulColors.tint(c.primary, 0.12),
        DuitfulColors.tint(c.primary, 0.35),
      ),
      _ => (
        c.warn,
        DuitfulColors.tint(c.warn, 0.10),
        DuitfulColors.tint(c.warn, 0.32),
      ),
    };
    return Container(
      constraints: BoxConstraints(minWidth: c.classic ? 38.4 : 46),
      padding: c.classic
          ? const EdgeInsets.symmetric(horizontal: DuitfulSpace.s8, vertical: 4)
          : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: c.classic ? DuitfulRadii.smAll : DuitfulRadii.pillAll,
        border: c.classic ? Border.all(color: edge, width: hairline) : null,
      ),
      child: Text(
        item.dayLabel,
        textAlign: TextAlign.center,
        style: DuitfulType.figure(
          c,
          size: 13.6,
          weight: FontWeight.w600,
          color: fg,
        ).copyWith(letterSpacing: 0),
      ),
    );
  }
}
