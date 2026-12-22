import 'dart:math' as math;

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
import '../shell/side_nav.dart' show NavMode, navModeOf, sideNavWidth;
import '../widgets/bento.dart';
import '../widgets/tab_bits.dart' show TabTitle;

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
    this.topNotices = const [],
    this.story,
    this.pending,
    this.monthDue,
    this.water = false,
    this.greeting,
    this.todayKira = true,
    this.streak,
    this.onStreak,
    this.onNoSpend,
    this.onUpcoming,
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

  /// "Left to pay in December" (month_due_card.dart), above the balance;
  /// null when nothing has a payment this month.
  final Widget? monthDue;

  /// [monthDue] shows Kira in the water, so the balance keeps to words.
  final bool water;

  /// A tap on an Upcoming debt or bill.
  final ValueChanged<Upcoming>? onUpcoming;

  /// What bank alerts found, right under the balance (#pending-card).
  final Widget? pending;

  /// Cards after Upcoming that come and go (the reminders ask).
  final List<Widget> notices;

  /// One-time asks that need an answer, right under the greeting so they
  /// are seen without scrolling (the usage counts notice).
  final List<Widget> topNotices;

  /// Kira's story (story/story_home_card.dart), after the asks.
  final Widget? story;

  final HomeGlance glance;
  final DateTime now;
  final VoidCallback? onAllEntries;

  /// ☰: Search, All entries, Wallets (the rest as their parts arrive).
  final VoidCallback? onMenu;

  Widget? _card(Map<String, dynamic> c) {
    final Widget? w = switch (c['id']) {
      'hero' => switch (monthDue) {
        final m? => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            m,
            BalanceHero(glance: glance, debts: false, kira: !water),
          ],
        ),
        null => BalanceHero(glance: glance),
      },
      'today' => TodayCard(
        glance: glance,
        onAllEntries: onAllEntries,
        streak: streak,
        onStreak: onStreak,
        onNoSpend: onNoSpend,
        kira: todayKira,
      ),
      'upcoming' => UpcomingCard(glance: glance, onOpen: onUpcoming),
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
    // In columns the bank-alert card goes above the balance, so the
    // balance stays one tile of the bento with the cards after it.
    final w = MediaQuery.sizeOf(context).width;
    final grid = pageColumns(w, w - sideNavWidth(navModeOf(context), w)) > 1;
    return PageColumn(
      children: [
        AppHeader(now: now, onMenu: onMenu, name: glance.name, badge: badge),
        if (greeting case final g?) GridSpan(child: g),
        for (final n in topNotices) GridSpan(child: n),
        if (story case final s?) GridSpan(child: s),
        if (grid)
          if (pending case final p?) GridSpan(child: p),
        if (cards.isNotEmpty) ?cards.first,
        if (!grid)
          if (pending case final p?) GridSpan(child: p),
        for (final w in cards.skip(1)) ?w,
        for (final n in notices) GridSpan(child: n),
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

/// Below this screen width a page is one phone column.
const double kGridMinW = 640;

/// From this width the content area may hold three columns; between
/// 1000 and 1280 (iPad on its side) it holds two (web v1.63).
const double kGridThreeColW = 1280;

/// A card that takes the whole row when the page shows columns, like the
/// web's `grid-column: 1 / -1`. [below]: only while the screen is narrower
/// than this.
class GridSpan extends StatelessWidget {
  const GridSpan({super.key, required this.child, this.below});

  final Widget child;
  final double? below;

  @override
  Widget build(BuildContext context) => child;
}

/// How many card columns a page shows: the web app's
/// `repeat(auto-fill, minmax(280px, 1fr))` with a 1.2rem gap, from 640px,
/// capped at two between 1000 and 1280px. [content] is the width beside
/// the rail or sidebar, [screen] the whole screen's.
int pageColumns(double screen, double content) {
  if (screen < kGridMinW) return 1;
  final inner =
      math.min(content, pageMaxWidth(screen)) - 2 * pageGutter(screen);
  var n = ((inner + kGridGap) / (280 + kGridGap)).floor();
  if (screen >= 1000 && screen < kGridThreeColW) n = math.min(n, 2);
  return math.max(1, n);
}

/// The space between card columns (1.2rem).
const double kGridGap = 19.2;

/// The page's width cap: a phone column, then the web's tablet and
/// desktop frames.
double pageMaxWidth(double screen) => screen < kGridMinW
    ? 640
    : screen < 1000
    ? 920
    : screen < 1400
    ? 1080
    : 1320;

/// 0.75rem on phones and tablets, 1.5rem beside the sidebar.
double pageGutter(double screen) => screen < 1000 ? 12 : 24;

/// One page: a phone column (capped at 640px, 0.75rem gutter, scrolling
/// under the frosted bottom bar), or on a tablet or wider screen the cards
/// as a bento box in two or three columns (see [BentoGroup]).
/// Titles and [GridSpan] cards take the whole row.
class PageColumn extends StatelessWidget {
  const PageColumn({super.key, required this.children});

  final List<Widget> children;

  static bool _spans(Widget w, double screen) => switch (w) {
    GridSpan(:final below) => below == null || screen < below,
    AppHeader() || TabTitle() || Padding() || Center() => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottom = mq.padding.bottom;
    final screen = mq.size.width;
    // Beside a rail or sidebar there's no bar to scroll under.
    final tail = navModeOf(context) == NavMode.bottom ? 120.0 : 32.0;
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, box) {
          final cols = pageColumns(screen, box.maxWidth);
          final gutter = pageGutter(screen);
          final pad = EdgeInsets.fromLTRB(gutter, 8, gutter, tail + bottom);
          final body = cols < 2 ? children : _rows(cols, screen);
          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: pageMaxWidth(screen)),
              child: ListView(padding: pad, children: body),
            ),
          );
        },
      ),
    );
  }

  /// The cards as bento groups of [cols] columns; a spanning card closes
  /// one group and the next card starts another.
  List<Widget> _rows(int cols, double screen) {
    final out = <Widget>[];
    var tiles = <Widget>[];
    void flush() {
      if (tiles.isEmpty) return;
      out.add(
        BentoGroup(
          columns: cols,
          gap: kGridGap,
          // The cards keep their own 12px bottom margin; this tops it up
          // so rows and columns sit the same distance apart.
          rowGap: kGridGap - 12,
          children: tiles,
        ),
      );
      tiles = [];
    }

    for (final w in children) {
      // The phone column's spacers: the cards' own margins space the rows.
      if (w is SizedBox && w.child == null && w.width == null) continue;
      if (_spans(w, screen)) {
        flush();
        out.add(w);
        continue;
      }
      tiles.add(w);
    }
    flush();
    return out;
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
