import 'package:material_ui/material_ui.dart';

import '../haptics.dart';
import '../widgets/buttons.dart';

import '../data/glance.dart';
import '../data/streak.dart' show StreakInfo;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/bubbles.dart';
import '../widgets/glyphs.dart';
import 'balance_hero.dart';
import 'today_card.dart';
import 'upcoming_card.dart';
import '../i18n.dart';

/// The glance Home: no forms, just where you stand. Balance, Today,
/// Upcoming, in the web app's order.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.glance,
    required this.now,
    this.onAllEntries,
    this.onMenu,
    this.notices = const [],
    this.pending,
    this.greeting,
    this.todayKira = true,
    this.streak,
    this.onStreak,
    this.onNoSpend,
    this.layout = const [
      {'id': 'hero'},
      {'id': 'today'},
      {'id': 'upcoming'},
      {'id': 'cats'},
    ],
    this.cats,
    this.dashCard,
    this.onEditHome,
    this.onHoldCard,
    this.badge,
  });

  /// The phone's AI badge beside the wordmark (only while it's on).
  final Widget? badge;

  /// The dashboard cards in order (homeLayoutCards): the first sits where
  /// the balance does, the rest before the notices.
  final List<Map<String, dynamic>> layout;

  /// Top spending (#home-cats); null while the month has no spending.
  final Widget? cats;

  /// Draws an optional card (tax, debts, goal …); null = leave it out.
  final Widget? Function(Map<String, dynamic> card)? dashCard;

  /// "Edit Home", last on Home.
  final VoidCallback? onEditHome;

  /// A 500 ms hold on a card opens Edit Home too.
  final void Function(Map<String, dynamic> card)? onHoldCard;

  /// The season's greeting (#kira-greet), above the balance.
  final Widget? greeting;

  /// Kira beside Today's empty line; false while another Kira is on screen.
  final bool todayKira;

  /// The check-in streak for Today's chip and "No spend today".
  final StreakInfo? streak;
  final VoidCallback? onStreak;
  final VoidCallback? onNoSpend;

  /// What bank alerts found, right under the balance (#pending-card).
  final Widget? pending;

  /// Cards after Upcoming that come and go (the reminders ask).
  final List<Widget> notices;

  final HomeGlance glance;
  final DateTime now;
  final VoidCallback? onAllEntries;

  /// ☰: Search, All entries, Wallets (the rest as their parts arrive).
  final VoidCallback? onMenu;

  Widget? _card(Map<String, dynamic> c) {
    final Widget? w = switch (c['id']) {
      'hero' => BalanceHero(glance: glance),
      'today' => TodayCard(
        glance: glance,
        onAllEntries: onAllEntries,
        streak: streak,
        onStreak: onStreak,
        onNoSpend: onNoSpend,
        kira: todayKira,
      ),
      'upcoming' => UpcomingCard(glance: glance),
      'cats' => cats,
      _ => dashCard?.call(c),
    };
    if (w == null) return null;
    final hold = onHoldCard;
    if (hold == null) return w;
    return GestureDetector(
      key: Key('home-card-${c['id']}'),
      behavior: HitTestBehavior.deferToChild,
      onLongPress: () {
        Haptics.light();
        hold(c);
      },
      child: w,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cards = [for (final c in layout) _card(c)];
    return PageColumn(
      children: [
        AppHeader(now: now, onMenu: onMenu, name: glance.name, badge: badge),
        ?greeting,
        if (cards.isNotEmpty) ?cards.first,
        ?pending,
        for (final w in cards.skip(1)) ?w,
        ...notices,
        if (onEditHome != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Center(
              child: DuitfulButton(
                key: const Key('btn-edit-home'),
                label: tr('Edit Home'),
                look: ButtonLook.ghost,
                icon: GlyphIcon(
                  Glyph.settings,
                  size: 18,
                  color: DuitfulColors.of(context).text,
                ),
                onPressed: onEditHome,
              ),
            ),
          ),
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
  const AppHeader({
    super.key,
    required this.now,
    this.onMenu,
    this.name = '',
    this.badge,
  });

  final DateTime now;
  final Widget? badge;

  /// Greets by name when there is one.
  final String name;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    if (!c.classic) return _softHeader(c);
    return _classicHeader(c);
  }

  /// Soft: a wallet bubble, the greeting as the page's title, and a round
  /// menu button.
  Widget _softHeader(DuitfulColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 16),
      child: Row(
        children: [
          GlyphBubble(
            glyph: Glyph.wallet,
            fill: DuitfulColors.tint(c.brand, 0.2),
            ink: c.brand,
            size: 46,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        tr('Duitful'),
                        style: DuitfulType.label(
                          c,
                          size: 13,
                          weight: FontWeight.w600,
                          color: c.brandInk,
                        ),
                      ),
                    ),
                    ?badge,
                    Flexible(
                      child: Text(
                        '  ·  ${dayLine(now)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DuitfulType.label(c, size: 13),
                      ),
                    ),
                  ],
                ),
                Text(
                  greetingWithName(now, name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DuitfulType.title(c)
                      .copyWith(fontSize: 23, height: 1.2, letterSpacing: -0.5),
                ),
              ],
            ),
          ),
          if (onMenu != null)
            IconButton(
              key: const Key('btn-menu'),
              tooltip: tr('Menu'),
              onPressed: onMenu,
              style: IconButton.styleFrom(
                minimumSize: const Size(46, 46),
                backgroundColor: c.card,
                shape: const CircleBorder(),
              ),
              icon: GlyphIcon(Glyph.menu, size: 22, color: c.text, stroke: 2),
            ),
        ],
      ),
    );
  }

  Widget _classicHeader(DuitfulColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(DuitfulSpace.s8),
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
                Row(
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        tr('Duitful'),
                        style: DuitfulType.wordmark(c).copyWith(height: 1.2),
                      ),
                    ),
                    if (badge case final b?) ...[const SizedBox(width: 4), b],
                  ],
                ),
                Text(
                  '${greetingWithName(now, name)} · ${dayLine(now)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DuitfulType.label(c),
                ),
              ],
            ),
          ),
          if (onMenu != null)
            IconButton(
              key: const Key('btn-menu'),
              tooltip: tr('Menu'),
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
