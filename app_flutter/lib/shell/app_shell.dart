import 'package:material_ui/material_ui.dart';

import '../data/glance.dart';
import '../data/state.dart';
import '../home/home_screen.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/ledger_card.dart';
import 'bottom_bar.dart';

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

  @override
  Widget build(BuildContext context) {
    final now = widget.now ?? DateTime.now();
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
        onBubble: () => ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Adding entries comes next.')),
          ),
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
