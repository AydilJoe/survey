// The Savings tab (#tab-savings in app/index.html). Wallets
// (wallets_card.dart), then Goals: each goal's card with its bar, Add money
// and ⋯ (Edit, Delete with Undo); then Investments (investments_card.dart),
// Retirement (plan_card.dart) and Zakat (zakat_card.dart). Every figure and
// line comes from lib/data/, checked against the web app.
//
// The web's card had its own amount box whose Add raised the goal without
// booking anything, so the money never left the month's balance and never
// showed in the entries, while Money out's "To savings" booked it. Here Add
// money opens that same Money out sheet on this goal; Edit still sets the
// figure outright for money saved before Duitful.
import '../haptics.dart';
import '../kira/kira.dart' show Kira;
import '../kira/kira_moments.dart' show KiraBurst;

import 'package:material_ui/material_ui.dart';

import '../add/money_out_sheet.dart';
import '../data/goals.dart';
import '../data/money_out.dart' show MoneyOutType;
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../home/home_screen.dart' show GridSpan, PageColumn;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import '../widgets/motion.dart';
import 'goal_sheet.dart';
import 'investments_card.dart';
import 'plan_card.dart';
import 'wallets_card.dart';
import 'zakat_card.dart';
import '../widgets/tab_bits.dart';
import '../widgets/bubbles.dart';
import '../widgets/summary_card.dart';
import '../widgets/glyphs.dart';
import '../data/glance.dart' show toSen;
import '../money.dart';
import '../i18n.dart';

class SavingsScreen extends StatefulWidget {
  const SavingsScreen({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    required this.say,
    required this.onSaved,
  });

  final DuitfulState state;
  final DateTime now;

  /// After a change: upkeep, save, repaint (and the goal-reached check).
  final VoidCallback onChanged;
  final void Function(String text, {SnackBarAction? action}) say;

  /// What Money out booked, for the shell's toast and Home.
  final void Function(MoneyOutOutcome outcome) onSaved;

  @override
  State<SavingsScreen> createState() => SavingsScreenState();
}

class SavingsScreenState extends State<SavingsScreen> {
  Json get _st => widget.state.raw;

  /// Add a goal (also Money out's "Add a goal" when there's none).
  Future<void> addGoal() async {
    final r = await showGoalSheet(
      context,
      state: widget.state,
      now: widget.now,
    );
    if (r == null || !mounted) return;
    widget.onChanged();
    if (r.toast != null) widget.say(r.toast!);
  }

  Future<void> _edit(String id) async {
    final r = await showGoalSheet(
      context,
      state: widget.state,
      now: widget.now,
      editId: id,
    );
    if (r != null && mounted) widget.onChanged();
  }

  void _delete(String id) {
    final d = deleteGoal(_st, id);
    if (d == null) return;
    Haptics.medium();
    widget.onChanged();
    widget.say(
      d.toast,
      action: SnackBarAction(
        label: tr('Undo'),
        onPressed: () {
          d.undo(_st);
          widget.onChanged();
        },
      ),
    );
  }

  /// Add money opens Money out on To savings with this goal.
  Future<void> _addMoney(String id) async {
    final r = await showMoneyOutSheet(
      context,
      state: widget.state,
      now: widget.now,
      type: MoneyOutType.saving,
      target: 'saving:$id',
    );
    if (r != null && mounted) widget.onSaved(r);
  }

  /// Soft themes: what is saved across the goals, and of how much.
  Widget _savedSummary() {
    final t = savingsTotals(_st);
    final n = goalCards(_st).length;
    final pct = t.target > 0 ? (t.current / t.target * 100).round() : null;
    return SummaryCard(
      key: const Key('savings-summary'),
      glyph: Glyph.savings,
      label: tr('Saved in your goals'),
      sen: toSen(t.current),
      sub: [
        trn(n, '{n} goal', '{n} goals'),
        if (pct != null)
          tr('{p}% of {a}', {'p': pct, 'a': formatRm(toSen(t.target))}),
      ].join(' · '),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final cards = goalCards(_st);
    final free = goalsFreeCount(
      _st,
      pro: isPro(_st, widget.now.millisecondsSinceEpoch),
    );
    return PageColumn(
      key: const Key('savings-screen'),
      children: [
        TabTitle(
          title: tr('Savings'),
          subtitle: tr("Goals, wallets and what you've put away"),
        ),
        if (cards.isNotEmpty) _savedSummary(),
        WalletsCard(
          state: widget.state,
          now: widget.now,
          onChanged: widget.onChanged,
          say: widget.say,
        ),
        const SizedBox(height: 12),
        GridSpan(
          child: LedgerCard(
            key: const Key('goals-card'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          tr('Goals'),
                          style: DuitfulType.title(c).copyWith(fontSize: 17),
                        ),
                      ),
                    ),
                    Semantics(
                      button: true,
                      label: tr('Add a savings goal'),
                      excludeSemantics: true,
                      child: AddButton(
                        key: const Key('add-goal'),
                        onPressed: addGoal,
                      ),
                    ),
                  ],
                ),
                if (free != null && cards.isNotEmpty)
                  Text(
                    free,
                    key: const Key('goal-free-count'),
                    style: DuitfulType.label(c, size: 12.5),
                  ),
                const SizedBox(height: 4),
                if (cards.isEmpty) _Empty(onAdd: addGoal),
                LandingRows(
                  wait: true,
                  rows: [
                    for (final g in cards)
                      (
                        g.id,
                        _GoalTile(
                          goal: g,
                          onAdd: () => _addMoney(g.id),
                          onEdit: () => _edit(g.id),
                          onDelete: () => _delete(g.id),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        InvestmentsCard(
          state: widget.state,
          now: widget.now,
          onChanged: widget.onChanged,
          say: widget.say,
        ),
        const SizedBox(height: 12),
        PlanCard(
          state: widget.state,
          now: widget.now,
          onChanged: widget.onChanged,
        ),
        const SizedBox(height: 12),
        ZakatCard(
          state: widget.state,
          now: widget.now,
          onChanged: widget.onChanged,
          say: widget.say,
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      key: const Key('goals-empty'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          const Kira(key: Key('goals-empty-kira'), width: 48, idle: true),
          const SizedBox(height: 8),
          Text(kGoalsEmpty.title, style: DuitfulType.title(c)),
          const SizedBox(height: 4),
          Text(
            kGoalsEmpty.body,
            textAlign: TextAlign.center,
            style: DuitfulType.label(c),
          ),
          const SizedBox(height: 10),
          DuitfulButton(
            key: const Key('goals-empty-add'),
            label: kGoalsEmpty.action,
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}

class _GoalTile extends StatelessWidget {
  const _GoalTile({
    required this.goal,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
  });

  final GoalCardView goal;
  final VoidCallback onAdd;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Pebble(
      key: Key('goal-${goal.id}'),
      classicPadding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              RowBubble(name: goal.name),
              Expanded(
                child: Text(
                  goal.name,
                  overflow: TextOverflow.ellipsis,
                  style: DuitfulType.body(
                    c,
                    size: 15.5,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (goal.pct != null)
                Text(
                  goal.pct!,
                  key: Key('goal-pct-${goal.id}'),
                  style: DuitfulType.figure(
                    c,
                    size: 14,
                    weight: FontWeight.w600,
                    color: goal.reached ? c.gain : c.text,
                  ),
                ),
              Semantics(
                button: true,
                label: goal.addLabel,
                excludeSemantics: true,
                child: TextButton(
                  key: Key('goal-add-${goal.id}'),
                  onPressed: onAdd,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: Text(c.classic ? tr('Add money') : tr('Add')),
                ),
              ),
              PopupMenuButton<String>(
                key: Key('goal-menu-${goal.id}'),
                tooltip: goal.moreLabel,
                icon: moreIcon(c),
                onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: Key('goal-edit'),
                    value: 'edit',
                    child: Text(tr('Edit')),
                  ),
                  PopupMenuItem(
                    key: const Key('goal-delete'),
                    value: 'delete',
                    child: Text(
                      tr('Delete'),
                      style: TextStyle(color: c.danger),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 4),
          Semantics(
            label: goal.pct == null
                ? goal.saved
                : '${goal.pct} saved, ${goal.saved}',
            excludeSemantics: true,
            // Reaching the goal bursts over its full bar.
            child: _GoalBurst(
              reached: goal.reached,
              child: GlideBar(
                value: goal.fill,
                grow: true,
                color: c.gain,
                background: DuitfulColors.tint(c.line, 0.8),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  goal.saved,
                  key: Key('goal-saved-${goal.id}'),
                  style: DuitfulType.label(c, size: 12.5),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                goal.left,
                key: Key('goal-left-${goal.id}'),
                style: DuitfulType.label(
                  c,
                  size: 12.5,
                  weight: goal.reached ? FontWeight.w600 : FontWeight.w400,
                  color: goal.reached ? c.gain : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A small burst over the bar the moment its goal is reached.
class _GoalBurst extends StatefulWidget {
  const _GoalBurst({required this.reached, required this.child});
  final bool reached;
  final Widget child;

  @override
  State<_GoalBurst> createState() => _GoalBurstState();
}

class _GoalBurstState extends State<_GoalBurst> {
  int _bursts = 0;

  @override
  void didUpdateWidget(_GoalBurst old) {
    super.didUpdateWidget(old);
    if (widget.reached && !old.reached) _bursts++;
  }

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      widget.child,
      if (_bursts > 0)
        Positioned(
          left: 0,
          right: 0,
          top: -48,
          height: 96,
          child: KiraBurst(key: ValueKey('goal-burst-$_bursts'), count: 14),
        ),
    ],
  );
}
