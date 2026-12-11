import 'package:material_ui/material_ui.dart';

import '../data/glance.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/glyphs.dart';
import 'balance_hero.dart';
import 'today_card.dart';
import 'upcoming_card.dart';

/// The glance Home: no forms, just where you stand. Balance, Today,
/// Upcoming, in the web app's order.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.glance,
    required this.now,
    this.onAllEntries,
    this.onMenu,
  });

  final HomeGlance glance;
  final DateTime now;
  final VoidCallback? onAllEntries;

  /// ☰: Search, All entries, Wallets (the rest as their parts arrive).
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    return PageColumn(
      children: [
        AppHeader(now: now, onMenu: onMenu),
        BalanceHero(glance: glance),
        TodayCard(glance: glance, onAllEntries: onAllEntries),
        UpcomingCard(glance: glance),
      ],
    );
  }
}

/// One phone column: capped at 640px with a 0.75rem gutter, scrolling under
/// the frosted bottom bar.
class PageColumn extends StatelessWidget {
  const PageColumn({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 120 + bottom),
            children: children,
          ),
        ),
      ),
    );
  }
}

/// The wallet mark in a small card tile, the serif wordmark, a greeting.
class AppHeader extends StatelessWidget {
  const AppHeader({super.key, required this.now, this.onMenu});

  final DateTime now;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8.8),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: DuitfulRadii.mdAll,
              border: Border.all(color: c.line, width: hairline),
            ),
            child: ExcludeSemantics(
              child: GlyphIcon(Glyph.wallet, size: 22, color: c.brand),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Duitful',
                    style: DuitfulType.wordmark(c).copyWith(height: 1.2),
                  ),
                ),
                Text(
                  '${greetingFor(now)} · ${dayLine(now)}',
                  style: DuitfulType.label(c),
                ),
              ],
            ),
          ),
          if (onMenu != null)
            IconButton(
              key: const Key('btn-menu'),
              tooltip: 'Menu',
              onPressed: onMenu,
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 44),
                backgroundColor: c.card,
                side: BorderSide(color: c.line, width: hairline),
                shape: RoundedRectangleBorder(borderRadius: DuitfulRadii.mdAll),
              ),
              icon: GlyphIcon(Glyph.menu, size: 22, color: c.text),
            ),
        ],
      ),
    );
  }
}
