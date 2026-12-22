import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../voice/voice_hold.dart';
import '../widgets/glyphs.dart';
import '../widgets/motion.dart';
import 'bottom_bar.dart';

/// Where the tabs go (FoldLab.navFor in folds/fold-lab.js, and app/styles.css
/// "v1.52 Side rail" and the 1000px sidebar): the same rule as the web app,
/// so change both.
enum NavMode { bottom, rail, sidebar }

/// Tablets and desktop; every folding phone stays below it.
const double kSidebarMinW = 1000;

/// Material "medium" width and up: a side rail.
const double kRailMinW = 600;

/// A short screen (the iPhone Duo's outer screen, a phone on its side) gets
/// the rail from this width...
const double kRailShortMinW = 440;

/// ...when it is shorter than this. A small phone upright keeps its bottom
/// bar, and a keyboard shrinking the height never flips the navigation
/// (the keyboard is an inset, not a smaller screen).
const double kRailMaxH = 720;

/// navFor: the bottom bar on a tall phone, a rail on mid-width or short
/// screens, a sidebar from 1000px.
NavMode navFor(double w, double h) {
  if (w >= kSidebarMinW) return NavMode.sidebar;
  if (w >= kRailMinW || (h < kRailMaxH && w >= kRailShortMinW)) {
    return NavMode.rail;
  }
  return NavMode.bottom;
}

/// The mode for this screen.
NavMode navModeOf(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return navFor(s.width, s.height);
}

/// 5rem rail, as the web's --rail-w.
const double kRailWidth = 80;

/// The web's --sidebar-w: 232px, 256px from 1400px.
double sidebarWidth(double screenW) => screenW >= 1400 ? 256 : 232;

/// How wide the side navigation is, safe area not included.
double sideNavWidth(NavMode mode, double screenW) => switch (mode) {
  NavMode.rail => kRailWidth,
  NavMode.sidebar => sidebarWidth(screenW),
  NavMode.bottom => 0,
};

/// The rail and the sidebar: the bubble heads the column, then Home ·
/// Monthly · Debts · Savings. Rail: icon over a small label. Sidebar: the
/// Duitful wordmark, then icon and label rows, the active row on a card
/// with a terracotta bar at its left edge.
class DuitfulSideNav extends StatelessWidget {
  const DuitfulSideNav({
    super.key,
    required this.mode,
    required this.current,
    required this.onTab,
    required this.onBubble,
    this.onBubbleHold,
    this.bubbleKey,
    this.bubbleLabel = 'Add',
    this.bubbleKira = false,
    this.hint,
    this.onHint,
  });

  final NavMode mode;
  final AppTab current;
  final ValueChanged<AppTab> onTab;
  final VoidCallback onBubble;
  final ValueChanged<VoiceHold?>? onBubbleHold;
  final GlobalKey? bubbleKey;
  final String bubbleLabel;
  final bool bubbleKira;

  /// "Hold to talk" or the voice nudge: beside the bubble, over the page.
  final String? hint;
  final VoidCallback? onHint;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final pad = MediaQuery.paddingOf(context);
    final screenW = MediaQuery.sizeOf(context).width;
    final sidebar = mode == NavMode.sidebar;
    final width = sideNavWidth(mode, screenW) + pad.left;

    final link = LayerLink();
    final bubble = CompositedTransformTarget(
      link: link,
      child: JellyBubble(
        key: bubbleKey,
        onTap: onBubble,
        onHoldStart: onBubbleHold,
        label: bubbleLabel,
        kira: bubbleKira,
        size: kSideBubbleSize,
      ),
    );

    final column = Padding(
      padding: EdgeInsets.fromLTRB(
        pad.left + (sidebar ? 12 : 0),
        pad.top + (sidebar ? 20 : 12),
        sidebar ? 12 : 0,
        pad.bottom + 12,
      ),
      child: Column(
        crossAxisAlignment: sidebar
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.center,
        children: [
          if (sidebar) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(13.6, 4, 13.6, 13.6),
              child: Text(
                'Duitful',
                maxLines: 1,
                style: DuitfulType.wordmark(c).copyWith(fontSize: 17),
              ),
            ),
            Container(height: hairline, color: c.line),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                // The disc's left edge lines up with the wordmark.
                padding: const EdgeInsets.only(left: 9.6),
                child: bubble,
              ),
            ),
            const SizedBox(height: 12),
          ] else ...[
            bubble,
            const SizedBox(height: 10),
          ],
          Expanded(
            child: _ScrollIfShort(
              need: AppTab.values.length * (sidebar ? 47.0 : 64.0),
              child: Column(
                crossAxisAlignment: sidebar
                    ? CrossAxisAlignment.stretch
                    : CrossAxisAlignment.center,
                children: [
                  for (final t in AppTab.values)
                    Padding(
                      padding: EdgeInsets.only(bottom: sidebar ? 3 : 6),
                      child: sidebar
                          ? _SidebarRow(
                              tab: t,
                              selected: t == current,
                              onTap: () => onTab(t),
                            )
                          : _RailTab(
                              tab: t,
                              selected: t == current,
                              onTap: () => onTab(t),
                            ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return SizedBox(
      width: width,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.stage,
                border: Border(
                  right: BorderSide(color: c.line, width: hairline),
                ),
              ),
            ),
          ),
          Positioned.fill(child: column),
          if (hint != null)
            Positioned(
              left: 0,
              top: 0,
              child: CompositedTransformFollower(
                link: link,
                targetAnchor: Alignment.centerRight,
                followerAnchor: Alignment.centerLeft,
                offset: const Offset(10, 0),
                child: BubbleHint(text: hint!, onTap: onHint),
              ),
            ),
        ],
      ),
    );
  }
}

/// A rail tab: the icon in a pill, the name under it (both looks; the rail
/// has no room to guess).
class _RailTab extends StatelessWidget {
  const _RailTab({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final AppTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        key: Key('tab-${tab.name}'),
        onTap: onTap,
        scale: 0.95,
        child: SizedBox(
          width: kRailWidth,
          height: 58,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              PopOn(
                on: selected,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: selected
                        ? (c.classic
                              ? DuitfulColors.tint(c.brand, 0.2)
                              : c.cardStrong)
                        : null,
                    borderRadius: DuitfulRadii.pillAll,
                  ),
                  child: GlyphIcon(
                    tab.glyph,
                    size: 22,
                    stroke: c.classic ? 1.8 : 2.1,
                    color: selected
                        ? (c.classic ? c.brandInk : c.primary)
                        : c.muted,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                tab.label,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: DuitfulType.label(
                  c,
                  size: 11.5,
                  weight: FontWeight.w600,
                  color: selected ? c.text : c.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A sidebar row: 44px tall (fingers on an iPad), icon and name, the active
/// row on a card with a 3px terracotta bar at the left.
class _SidebarRow extends StatelessWidget {
  const _SidebarRow({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final AppTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        key: Key('tab-${tab.name}'),
        onTap: onTap,
        scale: 0.98,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(
                horizontal: 13.6,
                vertical: 9.6,
              ),
              decoration: BoxDecoration(
                color: selected ? c.card : null,
                borderRadius: BorderRadius.circular(DuitfulRadii.sm),
                border: Border.all(
                  color: selected ? c.line : const Color(0x00000000),
                  width: hairline,
                ),
              ),
              child: Row(
                children: [
                  PopOn(
                    on: selected,
                    child: GlyphIcon(
                      tab.glyph,
                      size: 20,
                      stroke: c.classic ? 1.8 : 2,
                      color: selected ? c.text : c.muted,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      tab.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DuitfulType.label(
                        c,
                        size: 14.4,
                        weight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? c.text : c.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              Positioned(
                left: -12,
                top: 10,
                bottom: 10,
                child: Container(
                  width: 3,
                  decoration: BoxDecoration(
                    color: c.primary,
                    borderRadius: BorderRadius.circular(DuitfulRadii.xs),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Scrolls the tabs only when the screen is too short to show them all, so
/// a normal rail adds no scroll view of its own beside the page's.
class _ScrollIfShort extends StatelessWidget {
  const _ScrollIfShort({required this.need, required this.child});

  final double need;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => box.maxHeight >= need
          ? Align(alignment: Alignment.topCenter, child: child)
          : SingleChildScrollView(child: child),
    );
  }
}
