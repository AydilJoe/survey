import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/income_sheet.dart';
import '../add/money_out_sheet.dart';
import '../data/debt_form.dart'
    show debtBalances, debtsClearedSince, paidOffView;
import '../data/glance.dart';
import '../data/goals.dart'
    show goalsReachedMap, goalsReachedSince, goalsReachedToast;
import '../data/money_out.dart';
import '../data/state.dart';
import '../data/tier.dart';
import '../data/upkeep.dart';
import '../debts/debt_sheet.dart';
import '../debts/debts_screen.dart';
import '../debts/paid_off_sheet.dart';
import '../entries/all_entries_page.dart';
import '../home/home_screen.dart';
import '../monthly/monthly_screen.dart';
import '../savings/savings_screen.dart';
import 'bottom_bar.dart';
import 'radial.dart';

/// The four tabs behind the bottom bar (docs/flutter-plan.md has the order
/// of what's still to come).
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.state, this.now, this.onChanged});

  /// The open vault.
  final DuitfulState state;

  /// Fixed "now" for tests; the real clock otherwise.
  final DateTime? now;

  /// Saves the vault after the state changed (VaultController.save).
  final Future<void> Function()? onChanged;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppTab _tab = AppTab.home;
  final _bubbleKey = GlobalKey();

  DateTime get _now => widget.now ?? DateTime.now();

  /// The date the last Money out was saved on: the next sheet starts there,
  /// as the web form keeps its date after Add.
  String? _lastDate;

  /// The month the Monthly tab shows (the web's selectedMonth); the radial's
  /// Income sheet starts on it too.
  late String _month = monthIso(_now);

  /// Each debt's balance at the last change, so a debt that reaches zero
  /// is celebrated once (checkDebtsPaidOff). Data that arrives already paid
  /// off never cheers.
  late Map<String, double> _debtSeen;

  /// Each goal: reached or not at the last change (checkGoalsReached).
  late Map<String, bool> _goalSeen;

  final _savingsKey = GlobalKey<SavingsScreenState>();

  @override
  void initState() {
    super.initState();
    _debtSeen = debtBalances(widget.state.raw);
    _goalSeen = goalsReachedMap(widget.state.raw);
    // renderAll's upkeep when the vault opens. A new month that copied last
    // month's repeating rows says so and saves at once, as the web does.
    // The save waits for the first frame: it notifies the vault's listeners,
    // which can't rebuild while this build is running.
    final before = widget.state.raw['lastOpenedMonth'];
    final recur = renderUpkeep(widget.state, _now);
    final moved = before != widget.state.raw['lastOpenedMonth'];
    final toast = recur.toast;
    if (moved || toast != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onChanged?.call();
        if (toast != null) _say(toast);
      });
    }
  }

  /// After a change: the render upkeep, a save, and a repaint.
  void _changed() {
    final recur = renderUpkeep(widget.state, _now);
    widget.onChanged?.call();
    setState(() {});
    final toast = recur.toast;
    if (toast != null) _say(toast);
    final raw = widget.state.raw;
    final cleared = debtsClearedSince(_debtSeen, raw);
    _debtSeen = debtBalances(raw);
    if (cleared.isNotEmpty) {
      final view = paidOffView(raw, cleared);
      Future.delayed(const Duration(milliseconds: 350), () {
        if (mounted) showPaidOffSheet(context, view);
      });
    }
    final reached = goalsReachedToast(goalsReachedSince(_goalSeen, raw));
    _goalSeen = goalsReachedMap(raw);
    if (reached != null) {
      // After the save's own toast, as the web's comes 400ms later.
      Future.delayed(const Duration(milliseconds: 400), () {
        if (mounted) _say(reached);
      });
    }
  }

  void _say(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  Future<void> _openMoneyOut(MoneyOutType type) async {
    final out = await showMoneyOutSheet(
      context,
      state: widget.state,
      now: _now,
      type: type,
      date: _lastDate,
    );
    if (!mounted || out == null) return;
    _onMoneyOut(out);
  }

  void _onMoneyOut(MoneyOutOutcome out) {
    switch (out) {
      case MoneyOutDone():
        _lastDate = out.date;
        HapticFeedback.lightImpact();
        _changed();
        _say(out.saved.toast);
      case MoneyOutSplit():
        _say('Splitting bills comes next.');
      case MoneyOutGoAdd():
        final debt = out.type == MoneyOutType.debt;
        setState(() => _tab = debt ? AppTab.debts : AppTab.savings);
        // goAddForm: the tab opens with its add form.
        if (debt) {
          _addDebt();
        } else {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _savingsKey.currentState?.addGoal(),
          );
        }
    }
  }

  /// A page under Home: All entries.
  Future<void> _openAllEntries({String query = ''}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => AllEntriesPage(
          state: widget.state,
          now: _now,
          query: query,
          onChanged: _changed,
          onAdd: () {
            Navigator.of(ctx).pop();
            _openMoneyOut(MoneyOutType.expense);
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _addDebt() async {
    final saved = await showDebtSheet(context, state: widget.state, now: _now);
    if (!mounted || saved == null) return;
    _changed();
    if (saved.toast != null) _say(saved.toast!);
  }

  Future<void> _openIncome() async {
    final saved = await showIncomeSheet(
      context,
      state: widget.state,
      now: _now,
      month: _month,
    );
    if (!mounted || saved == null) return;
    HapticFeedback.lightImpact();
    _changed();
    _say(saved.toast);
  }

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
    switch (picked) {
      case RadialAction.outflow:
        await _openMoneyOut(MoneyOutType.expense);
      case RadialAction.income:
        await _openIncome();
      // The sheets the other items open are the next steps of the plan.
      case RadialAction.scan:
        _say('Scanning receipts comes next.');
      case RadialAction.kira:
        _say(
          tier.paid
              ? 'Kira & Docs comes next.'
              : 'Reading documents comes next.',
        );
    }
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
          HomeScreen(glance: glance, now: now, onAllEntries: _openAllEntries),
          MonthlyScreen(
            state: widget.state,
            now: now,
            month: _month,
            onMonth: (m) => setState(() => _month = m),
            onChanged: _changed,
            say: _say,
          ),
          DebtsScreen(
            state: widget.state,
            now: now,
            onChanged: _changed,
            say: _say,
            onPaid: _onMoneyOut,
          ),
          SavingsScreen(
            key: _savingsKey,
            state: widget.state,
            now: now,
            onChanged: _changed,
            say: _say,
            onSaved: _onMoneyOut,
          ),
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
