import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/glance.dart';
import '../data/state.dart';
import '../data/tier.dart';
import '../home/home_screen.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/ledger_card.dart';
import 'bottom_bar.dart';
import 'radial.dart';

/// The four tabs behind the bottom bar. Only Home is built so far; the
/// others say what comes next (docs/flutter-plan.md has the order).
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.state, this.now});

  /// The open vault.
  final DuitfulState state;

  /// Fixed "now" for tests; the real clock otherwise.
  final DateTime? now;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppTab _tab = AppTab.home;
  final _bubbleKey = GlobalKey();

  DateTime get _now => widget.now ?? DateTime.now();

  /// A tap on the bubble: a light tick, then the four bubbles fan out.
  Future<void> _openRadial() async {
    HapticFeedback.lightImpact();
    final box = _bubbleKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final now = _now;
    final tier = widget.state.tier(now);
    final picked = await showRadialMenu(
      context,
      bubble: rect,
      tier: tier,
      quota: widget.state.quota(now),
    );
    if (!mounted || picked == null) return;
    // The sheets each item opens are the next steps of the plan.
    final what = switch (picked) {
      RadialAction.scan => 'Scanning receipts comes next.',
      RadialAction.outflow => 'Adding spending comes next.',
      RadialAction.income => 'Adding income comes next.',
      RadialAction.kira =>
        tier.paid ? 'Kira & Docs comes next.' : 'Reading documents comes next.',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(what)));
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final glance = HomeGlance.fromState(widget.state, now);
    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: _tab.index,
        children: [
          HomeScreen(glance: glance, now: now),
          const ComingNext(tab: AppTab.monthly),
          const ComingNext(tab: AppTab.debts),
          const ComingNext(tab: AppTab.savings),
        ],
      ),
      bottomNavigationBar: DuitfulBottomBar(
        current: _tab,
        onTab: (t) => setState(() => _tab = t),
        onBubble: _openRadial,
        bubbleKey: _bubbleKey,
        bubbleLabel: widget.state.tier(now).paid ? 'Kira: add or ask' : 'Add',
      ),
    );
  }
}

class ComingNext extends StatelessWidget {
  const ComingNext({super.key, required this.tab});

  final AppTab tab;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return PageColumn(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 12, 2, 16),
          child: Semantics(
            header: true,
            child: Text(
              tab.label,
              style: DuitfulType.title(c).copyWith(fontSize: 22),
            ),
          ),
        ),
        LedgerCard(
          child: Text(
            '${tab.label} isn’t built yet. It will match the web app’s ${tab.label} tab.',
            style: DuitfulType.body(c, size: 15.2).copyWith(color: c.muted),
          ),
        ),
      ],
    );
  }
}
