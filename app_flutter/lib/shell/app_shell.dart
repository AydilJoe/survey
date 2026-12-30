import '../data/milestones.dart' show checkMilestones, milestoneById;
import '../milestones/milestone_ui.dart'
    show milestoneSheets, showMilestoneSheet;
import '../data/kira_pet.dart';
import '../kira/closet_page.dart';
import '../widget/notice_kira.dart';

import 'dart:io' show Platform;

import '../ai/device_ai.dart' show refreshAiStatus;
import '../ai/device_ai_ui.dart' show AiBadge, AiIntroCard;
import '../home/home_cards.dart';
import '../onboarding/setup_core.dart';
import '../onboarding/setup_finish_card.dart';
import '../onboarding/setup_screen.dart';
import '../data/copied_wallets.dart';
import '../onboarding/copied_wallets_sheet.dart';
import '../onboarding/welcome2_sheet.dart';
import '../onboarding/whats_new_sheet.dart';
import '../pro/ai_plus_sheet.dart' show aiHub, openAiPaywall;
import '../pro/pro.dart' show canStartTrial, startTrial, trialDaysLeft;
import '../home/home_edit_sheet.dart';
import '../home/home_layout.dart';

import 'package:material_ui/material_ui.dart';

import '../split/split_share_sheet.dart';
import '../split/split_compose.dart' show SplitMethod, SplitMode;
import '../split/split_sheet.dart';
import '../split/split_cards.dart'
    show splitComposeFlow, splitHandleDeepLink, splitPickSend;
import '../split/split_links.dart';
import '../split/rs_home_card.dart';

import '../scan/batch_capture.dart' show openBatchReceipts;
import '../scan/receipt_scan.dart' show startReceiptScan;
import '../statement/statement_sheet.dart' show openStatementImport, StmtPicked;
import '../statement/stmt_nudge_card.dart';
import '../data/js.dart';
import '../pro/cat_pick.dart';
import '../savings/fund_sheet.dart' show showFundSheet;
import '../capture/transfer_sheet.dart' show showTransferSheet;
import '../capture/capture_channel.dart';
import '../capture/capture_drain.dart';
import '../capture/capture_intro_card.dart';
import '../capture/pending_card.dart';

import 'dart:async';

import '../haptics.dart';
import '../usage/usage.dart';
import '../usage/usage_card.dart';
import '../kira/kira_greet.dart' show KiraGreetCard;
import '../kira/kira_moments.dart';
import '../share/shared_in.dart';
import '../split/relay_watch.dart';
import '../kira/kira_seasons.dart' show kiraSeasonFor, kiraIso;
import '../data/streak.dart';
import '../home/streak_sheet.dart' show showStreakSheet;

import '../add/income_sheet.dart';
import '../add/money_out_sheet.dart';
import '../data/debt_form.dart'
    show debtBalances, debtsClearedSince, paidOffView;
import '../data/glance.dart';
import '../data/goals.dart'
    show goalsReachedMap, goalsReachedSince, goalsReachedToast;
import '../data/entries.dart' show deleteEntry;
import '../data/money_out.dart';
import '../data/ledger.dart' show debtStillDue;
import '../data/monthly.dart' show FlowKind;
import '../data/search.dart';
import '../data/state.dart';
import '../data/tier.dart';
import '../data/upkeep.dart';
import '../debts/debt_quick_sheet.dart' show addDebtFlow;
import '../debts/debt_sheet.dart';
import '../debts/debt_side.dart' show DebtSide;
import '../debts/debt_water_card.dart' show HomeWater;
import '../debts/debts_screen.dart';
import '../debts/paid_off_sheet.dart';
import '../entries/all_entries_page.dart';
import '../entries/entry_edit_sheet.dart';
import '../data/month_due.dart';
import '../data/reminders.dart'
    show
        ReminderOpen,
        billToPay,
        ensureFirstRun,
        reminderAskDue,
        reminderTarget;
import '../home/home_screen.dart';
import '../home/month_due_card.dart';
import '../home/reminder_ask_card.dart';
import '../monthly/bill_paid_sheet.dart';
import '../monthly/flow_edit_sheet.dart';
import '../monthly/monthly_screen.dart';
import '../monthly/pool_sheet.dart';
import '../savings/goal_sheet.dart';
import '../savings/holding_sheet.dart';
import '../savings/savings_screen.dart';
import '../search/search_sheet.dart';
import '../tax/tax_home_card.dart';
import '../tax/tax_page.dart';
import '../tax/tax_view.dart' show taxEnable, taxRegionOf, taxRulesFor;
import '../tax/ea_sheet.dart' show openEaSheet;
import '../tax/tax_ai.dart' show taxAiAnyOn;
import '../tax/tax_checks.dart';
import '../tax/tax_sheets.dart' show showTaxReviewSheet;
import '../reminders/reminder_taps.dart';
import '../reports/reports_page.dart';
import '../story/story_home_card.dart';
import '../settings/settings_page.dart';
import '../data/vault.dart' show VaultController, ThemeChoice;
import '../data/reports.dart' show ReportsFilter;
import 'bottom_bar.dart';
import 'menu_sheet.dart';
import 'radial.dart';
import 'side_nav.dart';
import '../voice/kira_answer.dart' show KiraAction;
import '../voice/kira_hub_sheet.dart';
import '../voice/voice_book.dart' show voiceSavedText, voiceUndoBooked;
import '../voice/voice_hold.dart' show VoiceHold;
import '../voice/voice_sheet.dart';
import '../i18n.dart';
import '../sound/sounds.dart';
import '../pro/ai_cloud.dart' show aiCloudAllowed;
import '../widget/boat_widget.dart';
import '../widget/home_widget.dart';
import 'quick_actions.dart';

/// The four tabs behind the bottom bar (docs/flutter-plan.md has the order
/// of what's still to come).
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.state,
    this.now,
    this.onChanged,
    this.vault,
  });

  /// The vault itself, for Settings (passcode, CSV, look, Clear all data).
  final VaultController? vault;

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

  /// The half of Debts that shows: "I owe" or "I lent".
  final _debtSide = ValueNotifier(DebtSide.owe);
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

  /// Bank alerts and quick-add (Android): drained on open, on resume and
  /// on each nudge from the listener.
  late final CaptureDrainer _capture = CaptureDrainer(
    state: widget.state,
    now: () => _now,
    onChanged: _changed,
  );
  StreamSubscription<Object?>? _nudges;
  AppLifecycleListener? _life;

  /// The background "I've paid" check: told what to watch (relay_watch.dart).
  late final _relayWatch = RelayWatchSync(
    ask: () async {
      final sched = widget.vault?.reminders?.scheduler;
      if (sched != null && !await sched.granted()) await sched.request();
    },
  );
  AppLifecycleListener? _relayLife;
  AppLifecycleListener? _aiLife;
  AppLifecycleListener? _usageLife;

  /// Usage counts: what was counted last, so a change counts once.
  AppTab? _tabCounted;
  int _debtCount = 0;
  int _outCount = 0;
  int _inCount = 0;

  int _rows(String key) {
    final v = widget.state.raw[key];
    return v is List ? v.length : 0;
  }

  void _countBaseline() {
    _debtCount = _rows('debts');
    _outCount = _rows('dailyExpenses');
    _inCount = _rows('income');
  }

  /// Counts what this change added (usage/usage.dart; no amounts).
  void _countChange() {
    if (_rows('debts') > _debtCount) track('debt_added');
    if (_rows('dailyExpenses') > _outCount) {
      track('entry_logged', {'kind': 'out'});
    }
    if (_rows('income') > _inCount) track('entry_logged', {'kind': 'in'});
    _countBaseline();
  }

  String get _tierName => usageTier(kiraTier(widget.state.raw, _now).name);

  /// Leaving the app is when the background check takes over.
  void _relaySync() {
    if (widget.vault == null) return;
    _relayWatch.sync(widget.state).catchError((_) => false);
    _widgetSync();
  }

  /// The home-screen widget's words (syncWidgetSummary).
  final _widget = WidgetSync();
  void _widgetSync() {
    final v = widget.vault;
    if (v == null) return;
    _widget.sync(widget.state, _now, theme: v.theme).catchError((_) => false);
    _boat
        .sync(widget.state, _now, on: v.kiraWater, look: v.kiraLookOutside)
        .catchError((_) => false);
    _notice.sync(v.kiraLookOutside).catchError((_) => false);
  }

  /// Kira on Android's always-there notification (notice_kira.dart).
  final _notice = NoticeKira();

  /// Kira's boat on the home screen (boat_widget.dart).
  final _boat = BoatSync();

  /// A quick action waiting for the first-run setup to finish.
  QuickAction? _quickWaiting;
  String _quickText = '';
  final _quickDedupe = QuickActionDedupe();

  /// Notification access: null while not known.
  bool? _captureAccess;

  @override
  void initState() {
    super.initState();
    _debtSeen = debtBalances(widget.state.raw);
    _goalSeen = goalsReachedMap(widget.state.raw);
    _countBaseline();
    if (!setupShouldResume(widget.state.raw)) {
      trackDaily('day_active', {'tier': _tierName});
    }
    _usageLife = AppLifecycleListener(
      onHide: () => usage?.flush(),
      onResume: () {
        if (!setupShouldResume(widget.state.raw)) {
          trackDaily('day_active', {'tier': _tierName});
        }
      },
    );
    // Split links wait for the open vault, then come here.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) SplitLinks.instance.attach(_onLink);
      if (mounted) ReminderTaps.instance.attach(_onReminder);
      if (mounted) _captureStart();
      if (mounted) _greet();
      if (mounted) _sharedStart();
      if (mounted) _relaySync();
      if (mounted) refreshAiStatus();
    });
    _aiLife = AppLifecycleListener(onResume: refreshAiStatus);
    _relayLife = AppLifecycleListener(
      onHide: _relaySync,
      // Opening the app counts as a visit: the evening check-ins move on.
      onResume: () {
        widget.vault?.reminders?.request(widget.state);
        _skyRefresh();
        // A widget placed while the app was in the back is filled as the
        // app comes forward, not only when it is next left.
        _widgetSync();
      },
    );
    _skyRefresh();
    // renderAll's upkeep when the vault opens. A new month that copied last
    // month's repeating rows says so and saves at once, as the web does.
    // The save waits for the first frame: it notifies the vault's listeners,
    // which can't rebuild while this build is running.
    final before = widget.state.raw['lastOpenedMonth'];
    final firstRun = ensureFirstRun(widget.state, _now);
    final recur = renderUpkeep(widget.state, _now);
    final moved = firstRun || before != widget.state.raw['lastOpenedMonth'];
    final toast = recur.toast;
    // Milestones: the first check on a vault records what's already true,
    // quietly; anything new since the last open is celebrated.
    final ms = checkMilestones(widget.state.raw, dayIso(_now));
    _milestoneQueue(ms.fresh);
    final pet = _petCheck();
    if (moved || toast != null || ms.changed || pet.changed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onChanged?.call();
        if (toast != null) _say(toast);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The outfit kept outside the vault follows the vault's own (a
      // restore, another phone's backup).
      widget.vault?.setKiraLook(KiraPet.of(widget.state.raw).look);
      _petNews(pet.fresh, first: pet.first);
    });
  }

  /// The forecast over the picked city, when the last one has run out.
  /// Only as the app opens or comes back.
  void _skyRefresh() => widget.vault?.sky.refresh();

  /// What Kira has earned since the last look (data/kira_pet.dart).
  ({List<String> fresh, bool first, bool changed}) _petCheck() => checkKiraPet(
    widget.state.raw,
    dayIso(_now),
    backup: widget.vault?.cloud?.activeTransports.isNotEmpty ?? false,
  );

  /// One line for all of it, after the save's own toast has had its turn.
  void _petNews(List<String> fresh, {bool first = false}) {
    if (fresh.isEmpty || !kiraClosetNews || widget.vault == null) return;
    // Someone still setting up hears about it another day.
    if (first && (fresh.length < 2 || setupShouldResume(widget.state.raw))) {
      return;
    }
    final one = fresh.length == 1 ? fresh.single : null;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        key: const Key('kira-news'),
        content: Text(
          first
              ? tr('Kira has a closet now, and {n} things are yours already.', {
                  'n': fresh.length,
                })
              : one == null
              ? tr('{n} new things for Kira', {'n': fresh.length})
              : one.startsWith('cast-')
              ? tr('{name} just joined', {'name': kiraNameOf(one)})
              : tr('New for Kira: {thing}', {'thing': kiraNameOf(one)}),
        ),
        action: SnackBarAction(
          label: tr('Have a look'),
          onPressed: _openCloset,
        ),
      ),
    );
  }

  Future<void> _openCloset() async {
    final v = widget.vault;
    if (v == null || !mounted) return;
    await openKiraCloset(
      context,
      vault: v,
      now: () => _now,
      onChanged: _changed,
    );
    if (mounted) setState(() {});
  }

  void _captureStart() {
    if (!captureKit.available) {
      // iPhone: Siri / Shortcuts "Log a spend" waits in its queue.
      _life = AppLifecycleListener(onResume: _capture.drainQuickAdd);
      _capture.drainQuickAdd();
      return;
    }
    _nudges = captureKit.nudges.listen((n) {
      if (!mounted) return;
      if (n.queued) {
        _capture.drain();
      } else {
        // The store failed: the event carries the alert itself.
        _capture.handle([n.data]);
      }
    });
    _life = AppLifecycleListener(onResume: _captureCatchUp);
    captureKit.setStrings(nativeQuickAddStrings());
    _captureCatchUp();
  }

  Future<void> _captureCatchUp() async {
    if (!mounted) return;
    await _capture.drainQuickAdd();
    await _capture.drain();
    final access = await captureKit.isEnabled();
    if (!mounted) return;
    _capture.syncCount(force: true);
    if (access != _captureAccess) setState(() => _captureAccess = access);
  }

  @override
  void dispose() {
    _debtSide.dispose();
    _nudges?.cancel();
    _nudgeTimer?.cancel();
    _life?.dispose();
    SplitLinks.instance.detach(_onLink);
    ReminderTaps.instance.detach(_onReminder);
    _whatsNewTimer?.cancel();
    sharedInSource.onShared = null;
    _relayLife?.dispose();
    _aiLife?.dispose();
    _usageLife?.dispose();
    // Locked: the widget keeps only the month ring.
    final v = widget.vault;
    if (v != null) {
      _widget
          .sync(null, DateTime.now(), theme: v.theme)
          .catchError((_) => false);
    }
    super.dispose();
  }

  void _onLink(Uri uri) {
    if (!mounted) return;
    final quick = quickActionFromUrl(uri.toString());
    if (quick != null) {
      _quickWaiting = quick;
      _quickText = quickActionTextFromUrl(uri.toString());
      _flushQuick();
      return;
    }
    if (uri.scheme == 'duitful') return;
    _calledAway = true;
    splitHandleDeepLink(
      context,
      state: widget.state,
      now: _now,
      url: uri.toString(),
      say: _say,
      onChanged: _changed,
    );
  }

  /// A tapped reminder (Reminder.open), waiting for setup like a link.
  String? _reminderWaiting;

  void _onReminder(String open) {
    _reminderWaiting = open;
    _flushReminder();
  }

  void _flushReminder() {
    final target = reminderTarget(_reminderWaiting);
    if (!mounted || setupShouldResume(widget.state.raw)) return;
    _reminderWaiting = null;
    if (target == null) return;
    _calledAway = true;
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() => _tab = AppTab.home);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _payDue(target.$1, target.$2);
    });
  }

  /// The payment behind a reminder or an Upcoming row, its amount filled in.
  /// One that is already paid or gone shows its list instead, so a late tap
  /// never books it twice.
  Future<void> _payDue(ReminderOpen kind, String id) async {
    if (kind == ReminderOpen.debt) {
      final d = widget.state.debts.where((x) => '${x['id']}' == id).firstOrNull;
      if (d == null || !debtStillDue(widget.state.raw, d, monthIso(_now))) {
        _debtSide.value = DebtSide.owe;
        setState(() => _tab = AppTab.debts);
        return;
      }
      final out = await showPayDebtSheet(
        context,
        state: widget.state,
        now: _now,
        id: id,
      );
      if (mounted && out != null) _onMoneyOut(out);
      return;
    }
    final bill = billToPay(widget.state, id, _now);
    if (bill == null || '${bill['paidDate'] ?? ''}'.isNotEmpty) {
      setState(() {
        _month = monthIso(_now);
        _tab = AppTab.monthly;
      });
      return;
    }
    final done = await showBillPaidSheet(
      context,
      state: widget.state,
      now: _now,
      id: '${bill['id']}',
    );
    if (!mounted || done == null) return;
    _savedByHand();
    _changed();
    _say(
      done.toast,
      hop: KiraHop.proud,
      action: SnackBarAction(
        label: tr('Undo'),
        onPressed: () {
          done.undo(widget.state.raw);
          _changed();
        },
      ),
    );
  }

  /// A tab in the bar: the page swaps at once, with a tick.
  void _pickTab(AppTab t) {
    if (t != _tab) Haptics.selection();
    setState(() => _tab = t);
  }

  void _openUpcoming(Upcoming u) {
    switch (u.kind) {
      case UpcomingKind.debt:
        _payDue(ReminderOpen.debt, u.id);
      case UpcomingKind.bill:
        _payDue(ReminderOpen.bill, u.id);
      case UpcomingKind.income || UpcomingKind.split:
        break; // money coming in: nothing to pay
    }
  }

  /// flushQuickAction: after setup, once per tap.
  void _flushQuick() {
    final a = _quickWaiting;
    if (a == null || !mounted || setupShouldResume(widget.state.raw)) return;
    final text = _quickText;
    _quickWaiting = null;
    _quickText = '';
    _calledAway = true;
    if (!_quickDedupe.fresh(a, DateTime.now())) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() => _tab = AppTab.home);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _runQuick(a, text);
    });
  }

  /// runQuickAction.
  Future<void> _runQuick(QuickAction a, String text) async {
    switch (a) {
      case QuickAction.spend:
        await _openMoneyOut(MoneyOutType.expense);
      case QuickAction.debt:
        await _openMoneyOut(MoneyOutType.debt);
      case QuickAction.saving:
        await _openMoneyOut(MoneyOutType.saving);
      case QuickAction.scan:
        await _scanReceipt();
      case QuickAction.split:
        await _openSplit(const MoneyOutSplit(amount: '', note: ''));
      case QuickAction.review:
        await _captureCatchUp();
      case QuickAction.noSpend:
        _noSpendToday();
      case QuickAction.voice:
        await _openVoice(text: text);
      case QuickAction.boat:
        _debtSide.value = DebtSide.owe;
        setState(() => _tab = AppTab.debts);
    }
  }

  /// A milestone waiting for its sheet: the last (biggest) of several.
  String? _milestoneWaiting;

  void _milestoneQueue(List<String> fresh) {
    if (fresh.isEmpty || !milestoneSheets) return;
    _milestoneWaiting = fresh.last;
    Future.delayed(const Duration(milliseconds: 1200), _milestoneFlush);
  }

  /// One sheet at a time, only when nothing else is open on top.
  void _milestoneFlush([int tries = 0]) {
    final id = _milestoneWaiting;
    if (id == null || !mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      if (tries < 40) {
        Future.delayed(
          const Duration(milliseconds: 1500),
          () => _milestoneFlush(tries + 1),
        );
      }
      return;
    }
    _milestoneWaiting = null;
    final m = milestoneById(id);
    if (m != null) showMilestoneSheet(context, m);
  }

  /// After a change: the render upkeep, a save, and a repaint.
  void _changed() {
    final ms = checkMilestones(widget.state.raw, dayIso(_now));
    _milestoneQueue(ms.fresh);
    final recur = renderUpkeep(widget.state, _now);
    final pet = _petCheck();
    widget.onChanged?.call();
    setState(() {});
    widget.vault?.setKiraLook(KiraPet.of(widget.state.raw).look);
    if (pet.fresh.isNotEmpty) {
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) _petNews(pet.fresh, first: pet.first);
      });
    }
    _capture.syncCount();
    _relaySync();
    final toast = recur.toast;
    if (toast != null) _say(toast);
    final raw = widget.state.raw;
    _countChange();
    final cleared = debtsClearedSince(_debtSeen, raw);
    _debtSeen = debtBalances(raw);
    for (var i = 0; i < cleared.length; i++) {
      track('debt_paid_off');
    }
    if (cleared.isNotEmpty) {
      final view = paidOffView(raw, cleared);
      Future.delayed(const Duration(milliseconds: 350), () {
        if (mounted) showPaidOffSheet(context, view);
      });
    }
    final reachedNow = goalsReachedSince(_goalSeen, raw);
    for (var i = 0; i < reachedNow.length; i++) {
      track('goal_reached');
    }
    final reached = goalsReachedToast(reachedNow);
    _goalSeen = goalsReachedMap(raw);
    // The very first goal gets the milestone sheet instead of a toast.
    if (reached != null &&
        !(milestoneSheets && ms.fresh.contains('goal-first'))) {
      Haptics.medium();
      // After the save's own toast, as the web's comes 400ms later.
      Future.delayed(const Duration(milliseconds: 400), () {
        if (mounted) _say(reached, hop: KiraHop.party);
      });
    }
  }

  void _say(String text, {SnackBarAction? action, KiraHop? hop}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: kiraHopContent(context, text, hop), action: action),
      );
  }

  /// A save's toast with Kira's hop (kiraHop after a logged entry).
  void _sayHop(String text) => _say(text, hop: KiraHop.proud);

  /// The once-only nudge after a manual save (maybeShowVoiceNudge), shown
  /// above the bubble for 6.5 s.
  String? _nudge;
  Timer? _nudgeTimer;

  /// Not in the session that showed Welcome to Duitful 2.0.
  bool _welcomeSession = false;

  /// Hold to talk: the pill above the bubble until the first hold, or the
  /// nudge while it shows.
  String? _barHint() {
    final v = widget.vault;
    if (v == null || v.holdTalkDone || _welcomeSession) return null;
    if (_nudge != null) return _nudge;
    return widget.state.tier(_now).paid
        ? tr('Hold to talk to Kira')
        : tr('Hold to talk');
  }

  /// kiraPlaySaveFeedback: the bloop and a light tap; the first manual
  /// save may also nudge toward Talk to Kira.
  void _savedByHand() {
    Sounds.bloop();
    Haptics.light();
    final v = widget.vault;
    if (v == null || v.holdTalkDone || v.voiceNudgeShown || _welcomeSession) {
      return;
    }
    v.markVoiceNudge();
    setState(
      () => _nudge = widget.state.tier(_now).paid
          ? tr('Faster next time — hold Kira and say it.')
          : tr('Faster next time — hold + and say it.'),
    );
    _nudgeTimer?.cancel();
    _nudgeTimer = Timer(const Duration(milliseconds: 6500), () {
      if (mounted) setState(() => _nudge = null);
    });
  }

  Future<void> _openMoneyOut(MoneyOutType type, {String? amount}) async {
    final out = await showMoneyOutSheet(
      context,
      state: widget.state,
      now: _now,
      type: type,
      date: _lastDate,
      amount: amount,
    );
    if (!mounted || out == null) return;
    _onMoneyOut(out);
  }

  /// The Split pill: what was typed becomes the bill.
  Future<void> _openSplit(MoneyOutSplit out) async {
    final total = double.tryParse(out.amount.trim().replaceAll(',', '')) ?? 0;
    final saved = await showSplitSheet(
      context,
      state: widget.state,
      now: _now,
      total: total,
      title: out.note,
      date: _lastDate,
      save: () => widget.onChanged?.call(),
    );
    if (saved == null || !mounted) return;
    _changed();
    if (saved.record['pick'] is Map) {
      await splitPickSend(
        context,
        state: widget.state,
        now: _now,
        rec: saved.record,
        say: _say,
      );
      return;
    }
    _say(saved.toast);
    if (saved.record['kind'] == 'loan') return;
    await showSplitShareSheet(
      context,
      state: widget.state,
      now: _now,
      target: ShareRequest('${saved.record['id']}'),
      save: () => widget.onChanged?.call(),
    );
    if (mounted) _changed();
  }

  void _onMoneyOut(MoneyOutOutcome out) {
    switch (out) {
      case MoneyOutDone():
        _lastDate = out.date;
        _savedByHand();
        _changed();
        if (out.saved.type == MoneyOutType.expense) {
          _taxAfter(out.saved.entry, out.saved.toast);
          unawaited(_catPickAfterSave('${out.saved.entry['id']}'));
        } else {
          _sayHop(out.saved.toast);
        }
      case MoneyOutSplit():
        _openSplit(out);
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

  /// taxAfterExpense: a spend that looks like a relief. Tracking on: the
  /// check-ins run shortly. Not tracking: one quiet hint, the first time
  /// only, in place of the save's toast. [toast]: the save's own toast.
  void _taxAfter(Map entry, String? toast) {
    final st = widget.state.raw;
    final rules = taxRulesFor(st, region: _region);
    final relief = taxHintFor(
      rules,
      st,
      entry,
      vaultCurrency: widget.state.currency,
    );
    if (relief != null) {
      widget.onChanged?.call();
      _say(
        '${tr('Spending added')} · '
        '${tr('may count as {relief} tax relief', {'relief': relief})}',
        hop: KiraHop.proud,
        action: SnackBarAction(
          label: tr('Track it'),
          onPressed: () {
            final at = jsNumber(entry['createdAt']);
            taxEnable(st, _now, since: at.isFinite ? at.toInt() - 1 : null);
            widget.onChanged?.call();
            _openTax();
          },
        ),
      );
      return;
    }
    if (toast != null) _sayHop(toast);
    if (taxWantsCheck(rules, st, entry)) {
      Future<void>.delayed(const Duration(milliseconds: 900), _taxChecks);
    }
  }

  bool _taxChecking = false;

  /// taxRunChecks: new spending first, then a seasonal review that is due.
  /// Never over another sheet.
  Future<void> _taxChecks() async {
    if (!mounted || _taxChecking) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final st = widget.state.raw;
    final rules = taxRulesFor(st, region: _region);
    final check = taxDueCheck(
      rules,
      st,
      _now,
      vaultCurrency: widget.state.currency,
      aiOn: taxAiAnyOn(rules, st, _now),
    );
    if (check == null) return;
    widget.onChanged?.call();
    if (check.items.isEmpty) return;
    _taxChecking = true;
    try {
      final msg = await showTaxReviewSheet(
        context,
        state: widget.state,
        rules: rules,
        now: _now,
        items: check.items,
        source: check.source,
        year: check.year,
        aiOn: taxAiAnyOn(rules, st, _now),
        onChanged: () => widget.onChanged?.call(),
        receipts: widget.vault?.receipts,
      );
      if (!mounted) return;
      _changed();
      if (msg != null) _say(msg);
    } finally {
      _taxChecking = false;
    }
  }

  /// catPickAfterSave: a manual spend left under "Others" with a note gets
  /// Kira AI+'s suggestion as a toast with Use (automatic only).
  Future<void> _catPickAfterSave(String id) async {
    final st = widget.state.raw;
    final ai = aiHub?.api;
    if (ai == null || !catPickAuto(st, _now)) return;
    Json? find() => (st['dailyExpenses'] as List? ?? const [])
        .whereType<Json>()
        .where((x) => x['id'] == id)
        .firstOrNull;
    bool open(Json? e) {
      final cat = jsString(e?['category']);
      return e != null &&
          e['kind'] == 'expense' &&
          (cat.isEmpty || cat == 'Others') &&
          jsString(e['note']).trim().isNotEmpty;
    }

    final e = find();
    if (!open(e)) return;
    await catPickAsk(
      context,
      state: widget.state,
      api: ai,
      texts: [e!['note']],
      now: _now,
      save: () => widget.onChanged?.call(),
    );
    final cur = find();
    if (!mounted || !open(cur)) return;
    final s = catPickFor(st, cur!['note']);
    if (s == null) return;
    var name = jsString(cur['note']);
    if (name.length > 40) name = name.substring(0, 40);
    _say(
      tr('Kira suggests {cat} for {name}', {'cat': s.category, 'name': name}),
      action: SnackBarAction(
        label: tr('Use'),
        onPressed: () {
          final now = find();
          if (!open(now)) return;
          now!['category'] = s.category;
          final w = catPickWalletId(st, s.wallet);
          if (w != null && jsString(now['walletId']).isEmpty) {
            now['walletId'] = w;
          }
          catPickLearn(st, now['note'], s.category, _now);
          _changed();
          _say(tr('Moved to {cat}', {'cat': s.category}));
        },
      ),
    );
  }

  /// A page under Home: All entries.
  /// The season's greeting card, once per season per device.
  Widget? _greeting(DateTime now) {
    final v = widget.vault;
    if (v == null || !v.festiveKira) return null;
    final today = kiraIso(now);
    final season = kiraSeasonFor(today);
    if (season == null) return null;
    final (show, changed) = v.kiraGreet.visit(season, today);
    if (changed) unawaited(v.saveKiraGreet());
    if (!show) return null;
    return KiraGreetCard(
      season: season,
      showKira: !widget.state.tier(now).paid,
      onDismiss: () {
        v.kiraGreet.seen[season.key] = 'x';
        unawaited(v.saveKiraGreet());
        setState(() {});
      },
    );
  }

  /// checkInNoSpendToday: today counts, nothing booked.
  void _noSpendToday() {
    Haptics.light();
    streakNoSpendToday(widget.state.raw, streakIso(_now));
    trackDaily('no_spend_today');
    _changed();
    _say(tr('Checked in — no spend today.'));
  }

  Future<void> _editHome() =>
      showHomeEditSheet(context, state: widget.state, onChanged: _changed);

  /// A Home card's link opens its own tab.
  Future<void> _openHomeCard(String id) async {
    switch (id) {
      case 'tax':
        await _openTax();
      case 'report' || 'cats':
        await _openReports();
      case 'streak':
        await _openStreak();
      case 'debts' || 'owed':
        _debtSide.value = id == 'owed' ? DebtSide.lent : DebtSide.owe;
        setState(() => _tab = AppTab.debts);
      case 'pools':
        setState(() => _tab = AppTab.monthly);
      default:
        setState(() => _tab = AppTab.savings);
    }
  }

  Future<void> _openStreak() => showStreakSheet(
    context,
    raw: widget.state.raw,
    now: () => _now,
    onNoSpend: () async => _noSpendToday(),
    onReminder: (on) async {
      streakSet(widget.state.raw, reminder: on);
      _changed();
    },
  );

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

  /// A page under Home: Settings.
  Future<void> _openSettings() async {
    final v = widget.vault;
    if (v == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => SettingsPage(
          vault: v,
          now: _now,
          onChanged: () {
            if (mounted) setState(() {});
            _relaySync();
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  /// Reports' filters last for the session, not in the vault (as the
  /// web's reportsState).
  ReportsFilter _reportsFilter = const ReportsFilter();

  /// A page under Home: Reports.
  Future<void> _openReports() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => ReportsPage(
          state: widget.state,
          now: _now,
          filter: _reportsFilter,
          onFilter: (f) => _reportsFilter = f,
          onEdit: _editEntry,
          onChanged: _changed,
          say: _say,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  /// The phone's country (regionCountry): picks the tax rules.
  String get _region => taxRegionOf(
    widget.state.currency,
    phoneCountry: WidgetsBinding.instance.platformDispatcher.locale.countryCode,
  );

  /// A page under Home: Tax relief (app/tax.js's #tab-tax).
  Future<void> _openTax({bool review = false}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => TaxPage(
          state: widget.state,
          now: _now,
          onChanged: _changed,
          region: _region,
          openReview: review,
          receipts: widget.vault?.receipts,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _addDebt({
    bool readLetter = false,
    bool readPlan = false,
    List<StmtPicked>? planFiles,
  }) async {
    _debtSide.value = DebtSide.owe;
    if (!readLetter && !readPlan) {
      return addDebtFlow(
        context,
        state: widget.state,
        now: _now,
        onChanged: _changed,
        say: _say,
        save: () => widget.onChanged?.call(),
        onLent: _lend,
      );
    }
    final saved = await showDebtSheet(
      context,
      state: widget.state,
      now: _now,
      readLetter: readLetter,
      readPlan: readPlan,
      planFiles: planFiles,
      save: () => widget.onChanged?.call(),
    );
    if (!mounted || saved == null) return;
    _changed();
    if (saved.toast != null) _say(saved.toast!);
  }

  /// "I lent someone money", from Add a debt.
  void _lend() {
    _debtSide.value = DebtSide.lent;
    setState(() => _tab = AppTab.debts);
    unawaited(
      splitComposeFlow(
        context,
        state: widget.state,
        now: _now,
        mode: SplitMode.loan,
        save: () => widget.onChanged?.call(),
        onChanged: _changed,
        say: _say,
      ),
    );
  }

  Future<void> _openIncome() async {
    final saved = await showIncomeSheet(
      context,
      state: widget.state,
      now: _now,
      month: _month,
    );
    if (!mounted || saved == null) return;
    _savedByHand();
    _changed();
    _sayHop(saved.toast);
  }

  /// A tap on the bubble (its bloop and tick play as the finger lands),
  /// then the four bubbles fan out.
  Future<void> _openRadial() async {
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
        await _scanReceipt();
      case RadialAction.kira:
        await _openKiraHub();
    }
  }

  /// Kira & Docs: the radial's fourth bubble and ☰.
  Future<void> _openKiraHub() async {
    final pick = await showKiraHubSheet(context, tier: widget.state.tier(_now));
    if (!mounted || pick == null) return;
    switch (pick) {
      case HubPick.voice:
        await _openVoice();
      case HubPick.splitItems:
        final saved = await showSplitSheet(
          context,
          state: widget.state,
          now: _now,
          method: SplitMethod.item,
          save: () => widget.onChanged?.call(),
        );
        if (saved == null || !mounted) return;
        _changed();
        if (saved.record['pick'] is Map) {
          await splitPickSend(
            context,
            state: widget.state,
            now: _now,
            rec: saved.record,
            say: _say,
          );
        } else {
          _say(saved.toast);
        }
      case HubPick.statement:
        await _importStatement();
      case HubPick.ea:
        final toast = await openEaSheet(
          context,
          state: widget.state,
          rules: taxRulesFor(widget.state.raw, region: _region),
          now: _now,
          save: () => widget.onChanged?.call(),
        );
        if (!mounted || toast == null) return;
        _changed();
        _say(toast);
      case HubPick.loan:
        // Kira AI+ reads the letter into Add debt; without it, the AI+ sheet.
        if (aiCloudAllowed(widget.state.raw, _now.millisecondsSinceEpoch)) {
          setState(() => _tab = AppTab.debts);
          await _addDebt(readLetter: true);
        } else {
          await openAiPaywall(context);
        }
      case HubPick.bnpl:
        if (aiCloudAllowed(widget.state.raw, _now.millisecondsSinceEpoch)) {
          setState(() => _tab = AppTab.debts);
          await _addDebt(readPlan: true);
        } else {
          await openAiPaywall(context);
        }
      case HubPick.receipts:
        await _batchReceipts();
      case HubPick.fund:
        if (aiCloudAllowed(widget.state.raw, _now.millisecondsSinceEpoch)) {
          final toast = await showFundSheet(
            context,
            state: widget.state,
            now: _now,
            save: () => widget.onChanged?.call(),
          );
          if (!mounted || toast == null) return;
          _changed();
          _say(toast);
        } else {
          await openAiPaywall(context);
        }
      case HubPick.transfer:
        if (aiCloudAllowed(widget.state.raw, _now.millisecondsSinceEpoch)) {
          await _readTransfer();
        } else {
          await openAiPaywall(context);
        }
    }
  }

  /// Payment screenshot (Kira AI+): the hub row or a shared photo.
  Future<void> _readTransfer([String? path]) async {
    final toast = await showTransferSheet(
      context,
      state: widget.state,
      now: _now,
      path: path,
      save: () => widget.onChanged?.call(),
    );
    if (!mounted || toast == null) return;
    _changed();
    _say(toast);
  }

  /// Talk to Kira: a hold on the bubble, or the hub's voice row.
  Future<void> _openVoice({
    bool listen = false,
    String text = '',
    VoiceHold? hold,
  }) async {
    final now = _now;
    final v = widget.vault;
    var slideHint = false;
    if (hold != null && v != null) {
      // markHoldTalkDone; the first hold also shows the slide hint.
      slideHint = !v.slideHintShown;
      if (slideHint) v.markSlideHint();
      v.markHoldTalkDone();
      // Only when it shows: a rebuild of the whole tab on the pop frame
      // costs a frame on the phone.
      if (_nudge != null) setState(() => _nudge = null);
    }
    final out = await showVoiceSheet(
      context,
      state: widget.state,
      now: now,
      tier: widget.state.tier(now),
      month: _month,
      listen: listen,
      initialText: text,
      save: () => widget.onChanged?.call(),
      hold: hold,
      slideHint: slideHint,
    );
    if (!mounted || out == null) return;
    final booked = out.booked;
    if (booked.isNotEmpty) {
      Sounds.bloop();
      Haptics.light();
      _changed();
      final split = booked.where((x) => x.splitRec != null).firstOrNull;
      if (split != null) {
        // A split request still needs sending.
        await showSplitShareSheet(
          context,
          state: widget.state,
          now: _now,
          target: ShareRequest('${split.splitRec!['id']}'),
          save: () => widget.onChanged?.call(),
        );
        if (mounted) _changed();
        return;
      }
      _say(
        voiceSavedText(booked),
        hop: KiraHop.proud,
        action: SnackBarAction(
          label: tr('Undo'),
          onPressed: () {
            voiceUndoBooked(widget.state, booked);
            _changed();
            _say(tr('Removed'));
          },
        ),
      );
      return;
    }
    final a = out.action;
    if (a != null) await _runKiraAction(a);
  }

  /// voiceRunAction: a command or one of Kira's chips.
  Future<void> _runKiraAction(KiraAction a) async {
    switch (a.kind) {
      case 'open_scan':
        await _scanReceipt();
      case 'open_debts':
        _debtSide.value = DebtSide.owe;
        setState(() => _tab = AppTab.debts);
      case 'open_savings':
        setState(() => _tab = AppTab.savings);
      case 'open_monthly':
        setState(() => _tab = AppTab.monthly);
      case 'open_reports':
        final r = a.range;
        if (r != null) {
          const presets = {
            'today': 'today',
            'this_week': 'thisWeek',
            'this_month': 'thisMonth',
            'last_month': 'lastMonth',
            'last_3_months': 'last3Months',
          };
          final preset = presets[r.key] ?? 'custom';
          _reportsFilter = _reportsFilter.copyWith(
            preset: preset,
            customStart: preset == 'custom' ? r.start : null,
            customEnd: preset == 'custom' ? r.end : null,
            kinds: {..._reportsFilter.kinds, 'expense'},
            category: '',
          );
        }
        await _openReports();
      case 'open_tax':
        await _openTax();
      case 'open_statement':
        await _importStatement();
    }
  }

  bool _sharedBusy = false;

  void _sharedStart() {
    sharedInSource.onShared = () {
      if (mounted) _drainShared();
    };
    _drainShared();
  }

  /// Share / Open with Duitful (drainSharedFiles): only with the vault open
  /// and the first-run setup done.
  Future<void> _drainShared() async {
    if (_sharedBusy || setupShouldResume(widget.state.raw)) return;
    _sharedBusy = true;
    try {
      final files = await sharedInSource.take();
      if (!mounted || files.isEmpty) return;
      try {
        await _handleShared(files);
      } finally {
        sharedForget(files);
      }
    } finally {
      _sharedBusy = false;
    }
  }

  /// handleSharedFiles: a PDF opens the statement import; photos ask.
  Future<void> _handleShared(List<SharedFile> files) async {
    _calledAway = true;
    // Whatever sheet was open gives way, as the web closes its dialogs.
    Navigator.of(context).popUntil((r) => r.isFirst);
    switch (sharedRoute(files)) {
      case SharedRoute.none:
        _say(tr('Duitful opens PDFs and photos only.'));
      case SharedRoute.statement:
        await _importShared([
          for (final f in files)
            if (sharedIsPdf(f) || sharedIsImage(f))
              (path: f.path, pdf: sharedIsPdf(f)),
        ]);
      case SharedRoute.ask:
        final photos = [
          for (final f in files)
            if (sharedIsImage(f)) f.path,
        ];
        final pick = await showSharedInSheet(
          context,
          photos.length,
          cloud: aiCloudAllowed(widget.state.raw, _now.millisecondsSinceEpoch),
        );
        if (!mounted || pick == null) return;
        if (pick == SharedPick.transfer) {
          await _readTransfer(photos.first);
          return;
        }
        if (pick == SharedPick.bnpl) {
          setState(() => _tab = AppTab.debts);
          await _addDebt(
            readPlan: true,
            planFiles: [for (final p in photos) (path: p, pdf: false)],
          );
          return;
        }
        if (pick == SharedPick.statement) {
          await _importShared([for (final p in photos) (path: p, pdf: false)]);
          return;
        }
        // Two or more: one list, read one by one (batch-capture.js).
        if (photos.length > 1) {
          await _batchReceipts(photos);
          return;
        }
        for (final p in photos) {
          final added = await startReceiptScan(
            context,
            state: widget.state,
            now: () => _now,
            save: () => widget.onChanged?.call(),
            receipts: widget.vault?.receipts,
            photoPath: p,
          );
          if (!mounted || added == null) return;
          Haptics.light();
          _changed();
          _taxAfter(added.saved.entry, added.saved.toast);
        }
    }
  }

  Future<void> _importShared(List<StmtPicked> files) async {
    final toast = await openStatementImport(
      context,
      state: widget.state,
      now: () => _now,
      save: () => widget.onChanged?.call(),
      initial: files,
    );
    if (!mounted || toast == null) return;
    _changed();
    _say(toast);
  }

  /// Import bank statement (app/statement.js openStatementImport).
  Future<void> _importStatement({String walletId = ''}) async {
    final toast = await openStatementImport(
      context,
      state: widget.state,
      now: () => _now,
      save: () => widget.onChanged?.call(),
      walletId: walletId,
    );
    if (!mounted || toast == null) return;
    track('statement_import');
    _changed();
    _say(toast);
  }

  /// Several receipts at once: picked here, or shared to Duitful.
  Future<void> _batchReceipts([List<String> photos = const []]) async {
    final n = await openBatchReceipts(
      context,
      state: widget.state,
      now: () => _now,
      save: () => widget.onChanged?.call(),
      receipts: widget.vault?.receipts,
      photos: photos,
    );
    if (!mounted) return;
    _changed();
    if (n != null && n > 0) {
      Haptics.light();
      _sayHop(trn(n, '{n} receipt saved', '{n} receipts saved'));
    }
  }

  /// Scan receipt: the scanner, the phone's reader, the confirm sheet.
  Future<void> _scanReceipt() async {
    final added = await startReceiptScan(
      context,
      state: widget.state,
      now: () => _now,
      save: () => widget.onChanged?.call(),
      receipts: widget.vault?.receipts,
    );
    if (!mounted || added == null) return;
    Haptics.light();
    _changed();
    _taxAfter(added.saved.entry, added.saved.toast);
  }

  /// ☰ on the header.
  Future<void> _openMenu() async {
    final pick = await showMenuSheet(context);
    if (!mounted || pick == null) return;
    if (pick != MenuPick.closet) {
      trackDaily('screen_open', {'screen': usageSnake(pick.name)});
    }
    switch (pick) {
      case MenuPick.closet:
        await _openCloset();
      case MenuPick.search:
        await _openSearch();
      case MenuPick.kiraHub:
        await _openKiraHub();
      case MenuPick.settings:
        await _openSettings();
      case MenuPick.allEntries:
        await _openAllEntries();
      case MenuPick.reports:
        await _openReports();
      case MenuPick.tax:
        await _openTax();
      case MenuPick.wallets:
        setState(() => _tab = AppTab.savings);
    }
  }

  /// Search, then whatever the pick asks for (app/search.js's acts).
  Future<void> _openSearch() async {
    final act = await showSearchSheet(
      context,
      state: widget.state,
      now: _now,
      onChanged: () => widget.onChanged?.call(),
    );
    if (!mounted || act == null) return;
    switch (act) {
      case SearchOpenEntry(:final id):
        await _editEntry(id);
      case SearchShowAll(:final query):
        await _openAllEntries(query: query);
      case SearchOpenFlow(:final kind, :final id):
        final saved = await showFlowEditSheet(
          context,
          state: widget.state,
          kind: kind == 'income' ? FlowKind.income : FlowKind.bill,
          id: id,
        );
        if (mounted && saved) _changed();
      case SearchOpenDebt(:final id):
        _debtSide.value = DebtSide.owe;
        setState(() => _tab = AppTab.debts);
        final r = await showDebtSheet(
          context,
          state: widget.state,
          now: _now,
          editId: id,
        );
        if (mounted && r != null) _changed();
      case SearchOpenGoal(:final type, :final id):
        await _editGoal(type, id);
      case SearchGo(:final target):
        await _go(target);
      case SearchAddSpend(:final amount):
        await _openMoneyOut(
          MoneyOutType.expense,
          amount: amount == amount.roundToDouble()
              ? amount.toStringAsFixed(0)
              : amount.toString(),
        );
      case SearchUseRecent():
        break; // stays inside the sheet
    }
  }

  /// An entry's edit sheet, where it is (openDailyEditDialog); a delete
  /// from it has Undo, as in All entries.
  Future<void> _editEntry(String id) async {
    final out = await showEntryEditSheet(
      context,
      state: widget.state,
      id: id,
      now: _now,
    );
    if (!mounted || out == null) return;
    switch (out) {
      case EntryEditOutcome.saved:
        _changed();
      case EntryEditOutcome.delete:
        final raw = widget.state.raw;
        final done = deleteEntry(raw, id);
        if (done == null) return;
        Haptics.medium();
        _changed();
        _say(
          done.toast,
          action: SnackBarAction(
            label: tr('Undo'),
            onPressed: () {
              done.undo(raw);
              _changed();
            },
          ),
        );
    }
  }

  /// A goal on Savings, a pool on Monthly, a holding on Savings: the tab,
  /// then its edit sheet.
  Future<void> _editGoal(String type, String id) async {
    final now = _now;
    switch (type) {
      case 'saving':
        setState(() => _tab = AppTab.savings);
        final r = await showGoalSheet(
          context,
          state: widget.state,
          now: now,
          editId: id,
        );
        if (mounted && r != null) _changed();
      case 'pool':
        setState(() => _tab = AppTab.monthly);
        final r = await showPoolSheet(
          context,
          state: widget.state,
          now: now,
          editId: id,
        );
        if (mounted && r != null) _changed();
      default:
        setState(() => _tab = AppTab.savings);
        final r = await showHoldingSheet(
          context,
          state: widget.state,
          now: now,
          editId: id,
        );
        if (mounted && r != null) _changed();
    }
  }

  /// A feature result: the sheet or the tab it lives on.
  Future<void> _go(SearchTarget t) async {
    switch (t) {
      case SearchTarget.addSpend:
        await _openMoneyOut(MoneyOutType.expense);
      case SearchTarget.payDebt:
        await _openMoneyOut(MoneyOutType.debt);
      case SearchTarget.saveGoal:
        await _openMoneyOut(MoneyOutType.saving);
      case SearchTarget.allEntries:
        await _openAllEntries();
      case SearchTarget.reports:
        await _openReports();
      case SearchTarget.statement:
        await _importStatement();
      case SearchTarget.tax:
        await _openTax();
      case SearchTarget.upcoming:
        setState(() => _tab = AppTab.home);
      case SearchTarget.calendar ||
          SearchTarget.income ||
          SearchTarget.pools ||
          SearchTarget.bills:
        setState(() => _tab = AppTab.monthly);
      case SearchTarget.debts || SearchTarget.payoff:
        _debtSide.value = DebtSide.owe;
        setState(() => _tab = AppTab.debts);
      case SearchTarget.wallets ||
          SearchTarget.moveMoney ||
          SearchTarget.goals ||
          SearchTarget.investments ||
          SearchTarget.retirement ||
          SearchTarget.zakat:
        setState(() => _tab = AppTab.savings);
    }
  }

  bool get _loggedSpend {
    final list = widget.state.raw['dailyExpenses'];
    return list is List &&
        list.any(
          (e) => e is Map && e['kind'] != 'debt' && e['kind'] != 'saving',
        );
  }

  /// What the app says by itself as it opens, one thing at most.
  Future<void> _greet() async {
    await _welcome2Maybe();
    if (!mounted) return;
    if (_copiedWalletsMaybe()) return;
    _whatsNewMaybe();
  }

  /// Salaries and bills that lost their wallet before 2.2.2: asked until one
  /// of the sheet's buttons answers, and before What's new.
  bool _copiedWalletsMaybe() {
    final raw = widget.state.raw;
    if (widget.vault == null || setupShouldResume(raw) || _welcomeSession) {
      return false;
    }
    if (widget.vault!.copiedWalletsClosed == dayIso(_now)) return false;
    if (!copiedWalletsDue(raw, _now)) return false;
    _whatsNewTimer = Timer(
      const Duration(milliseconds: 600),
      _copiedWalletsShow,
    );
    return true;
  }

  /// Closed without a button (X, a swipe, Back, a tap outside), it comes back
  /// the next time the app opens, not after an unlock the same day; What's
  /// new then has its turn, so closing this never keeps it away. A lock or a
  /// tapped reminder that closes it brings it back as for What's new.
  Future<void> _copiedWalletsShow() async {
    final v = widget.vault;
    bool stop() => !mounted || v == null || !v.unlocked || _calledAway;
    if (stop() || ModalRoute.of(context)?.isCurrent == false) return;
    final a = await showCopiedWallets(context, widget.state.raw, _now);
    if (stop()) return;
    if (a == null) {
      v!.copiedWalletsClosed = dayIso(_now);
      _whatsNewMaybe();
      return;
    }
    final undo = answerCopiedRows(widget.state.raw, a, _now);
    _changed();
    if (a == CopiedAnswer.none) return;
    _say(
      a == CopiedAnswer.all
          ? tr('Counted in the wallet')
          : tr('From now on they count in the wallet'),
      action: SnackBarAction(
        label: tr('Undo'),
        onPressed: () {
          undo(widget.state.raw);
          _changed();
        },
      ),
    );
  }

  /// The app was opened for something (a link, a reminder, a shared file, a
  /// widget button), or one came in and closed what was open.
  bool _calledAway = false;
  Timer? _whatsNewTimer;

  /// What's new, once after an update (whats_new_sheet.dart).
  void _whatsNewMaybe() {
    final v = widget.vault;
    final raw = widget.state.raw;
    if (v == null || setupShouldResume(raw)) return;
    if (_welcomeSession) {
      v.markWhatsNew();
      return;
    }
    if (!whatsNewDue(raw, v.whatsNew)) return;
    // Long enough for a tapped reminder or a shared file to arrive.
    _whatsNewTimer = Timer(const Duration(milliseconds: 600), _whatsNewShow);
  }

  /// Anything the app was opened for goes first, and so does any other
  /// sheet: the card then waits for the next time. It counts as seen once
  /// it is closed by hand; a lock that closes it brings it back after the
  /// next unlock.
  Future<void> _whatsNewShow() async {
    final v = widget.vault;
    bool stop() => !mounted || v == null || !v.unlocked || _calledAway;
    if (stop() || ModalRoute.of(context)?.isCurrent == false) return;
    await showWhatsNew(
      context,
      onLink: () async {
        // Read: the app going to the back may lock and close the card.
        await v!.markWhatsNew();
        try {
          await linkOpener(whatsNewLink);
        } catch (_) {
          // No browser: the card says the same.
        }
      },
    );
    if (stop()) return;
    await v!.markWhatsNew();
  }

  /// Welcome to Duitful 2.0, once per device, for a vault with data that
  /// isn't in the first-run setup. Seen the moment it opens.
  Future<void> _welcome2Maybe() async {
    final v = widget.vault;
    final raw = widget.state.raw;
    if (v == null || setupShouldResume(raw)) return;
    final back = v.welcomeBack;
    if (back != null) await back;
    if (!mounted) return;
    if (!welcome2Due(raw, v.welcome2)) return;
    setState(() => _welcomeSession = true);
    await v.markWelcome2();
    if (!mounted) return;
    final now = _now;
    final tier = kiraTier(raw, now);
    final key = switch (tier) {
      KiraTier.aiplus => 'aiplus',
      KiraTier.proTaste => 'pro_taste',
      KiraTier.trial => 'trial',
      KiraTier.free => 'free',
    };
    await showWelcome2(
      context,
      offer: (
        tier: key,
        canTry: canStartTrial(raw),
        status: welcome2Status(
          key,
          trialDays: trialDaysLeft(raw, now),
          quota: kiraQuota(raw, now)?.limit,
        ),
        aiPrice: aiHub?.priceLabel('monthly') ?? '',
      ),
      backup: _setupDevice.backup.isNotEmpty,
      onTrial: () {
        final ok = startTrial(raw, _now);
        if (ok) track('trial_start', {'product': 'pro'});
        if (ok) _changed();
        return ok;
      },
      onAiPlus: aiHub == null ? null : (ctx) => openAiPaywall(ctx),
    );
    track('welcome2_done');
  }

  /// The phone's helpers the setup can offer (setupPermKinds).
  SetupDevice get _setupDevice {
    final cloud = widget.vault?.cloud;
    final backup =
        cloud?.transports
            .where((t) => t.configured && !(t.id == 'drive' && Platform.isIOS))
            .firstOrNull
            ?.id ??
        '';
    return (
      reminders: widget.vault?.reminders != null,
      alerts: captureKit.available,
      backup: backup,
    );
  }

  Future<String> _setupAllow(String kind) async {
    final result = await _setupAllowRun(kind);
    track('permission', {
      'kind': switch (kind) {
        'reminders' => 'reminders',
        'alerts' => 'alerts',
        _ => 'backup',
      },
      'result': result,
      'where': 'setup',
    });
    return result;
  }

  Future<String> _setupAllowRun(String kind) async {
    final raw = widget.state.raw;
    switch (kind) {
      case 'reminders':
        final r = raw['reminders'] is Map
            ? (raw['reminders'] as Map).cast<String, dynamic>()
            : <String, dynamic>{};
        r['enabled'] = true;
        raw['reminders'] = r;
        streakSet(raw, enabled: true, reminder: true);
        raw['reminderAskDone'] = true;
        final ok =
            await widget.vault?.reminders?.sync(widget.state, ask: true) ??
            false;
        return ok ? 'on' : 'blocked';
      case 'alerts':
        await captureKit.openSettings();
        return 'asked';
      default:
        final cloud = widget.vault?.cloud;
        final id = _setupDevice.backup;
        final t = cloud?.transports.where((t) => t.id == id).firstOrNull;
        if (cloud == null || t == null) return 'later';
        try {
          if (!t.signedIn) {
            if (id == 'icloud') return 'blocked';
            await t.signIn();
          }
          // Never write over a backup that is already there.
          if (await t.remoteMeta() != null) return 'found';
          await cloud.upload(only: id);
          return 'on';
        } catch (_) {
          _say(tr("Couldn't do that just now. You can try again in Settings."));
          return 'later';
        }
    }
  }

  Widget _setup() {
    final v = widget.vault;
    final raw = widget.state.raw;
    String planName() => switch (kiraTier(raw, _now)) {
      KiraTier.aiplus => 'Kira AI+',
      KiraTier.proTaste => 'Pro',
      KiraTier.trial => tr('Trial'),
      KiraTier.free => tr('Free'),
    };
    return SetupScreen(
      host: SetupHost(
        state: widget.state,
        now: () => _now,
        save: () => widget.onChanged?.call(),
        device: _setupDevice,
        openVault: () => v?.isOpenVault ?? false,
        free: () => kiraTier(raw, _now) == KiraTier.free,
        pro: () => isPro(raw, _now.millisecondsSinceEpoch),
        planName: planName,
        onPasscode: v == null
            ? null
            : (pass) async {
                try {
                  await v.rekey(pass);
                  return null;
                } catch (_) {
                  return tr(
                    "Couldn't do that just now. You can try again in Settings.",
                  );
                }
              },
        onAllow: _setupAllow,
        trialOffered: canStartTrial(raw),
        onTrial: () => startTrial(raw, _now),
        aiPrice: aiHub?.priceLabel('monthly') ?? '',
        onAiPlus: aiHub == null ? null : (ctx) => openAiPaywall(ctx),
        theme: v?.theme ?? ThemeChoice.system,
        onTheme: v == null ? null : (t) => v.setTheme(t),
        language: v?.language ?? 'auto',
        onLanguage: v == null ? null : (l) => v.setLanguage(l),
        onDone: () {
          _debtSeen = debtBalances(raw);
          _goalSeen = goalsReachedMap(raw);
          // Typed on the setup's own page, so no "Add debt" was counted.
          if (_rows('debts') > 0) track('debt_added');
          _countBaseline();
          track('setup_done', {'tier': _tierName});
          trackDaily('day_active', {'tier': _tierName});
          _changed();
          // Files shared while the setup was open come after it.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _drainShared();
            if (mounted) _flushQuick();
            if (mounted) _flushReminder();
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (setupShouldResume(widget.state.raw)) return _setup();
    if (_tabCounted != _tab) {
      _tabCounted = _tab;
      trackDaily('screen_open', {'screen': _tab.name});
    }
    final now = _now;
    final glance = HomeGlance.fromState(widget.state, now);
    final greet = _greeting(now);
    final bubbleKira = widget.state.tier(now).paid;
    // One Kira on Home: the bubble's, the greeting's or the balance's, else
    // the month card's, else Today's.
    final homeKira = !bubbleKira && greet == null && !glance.kiraOver;
    final due = MonthDue.of(widget.state, now);
    // Kira in the water takes the small Kira's place on the month card; only
    // a season's greeting comes before it.
    final water = widget.vault?.kiraWater ?? true;
    final homeWater =
        water && due != null && due.debtCount > 0 && greet == null;
    final pages = IndexedStack(
      index: _tab.index,
      children:
          [
                HomeScreen(
                  glance: glance,
                  now: now,
                  onAllEntries: _openAllEntries,
                  onMenu: _openMenu,
                  greeting: greet,
                  todayKira: homeKira && due == null,
                  water: homeWater,
                  monthDue: due == null
                      ? null
                      : MonthDueCard(
                          due: due,
                          debtMeta: glance.debtMeta,
                          kira: homeKira,
                          water: homeWater
                              ? HomeWater(state: widget.state, now: now)
                              : null,
                          onAdd: _addDebt,
                        ),
                  streak: computeStreak(widget.state.raw, streakIso(now)),
                  onStreak: _openStreak,
                  onNoSpend: _noSpendToday,
                  onUpcoming: _openUpcoming,
                  story: StoryHomeCard(
                    state: widget.state,
                    now: now,
                    onChanged: _changed,
                    say: _say,
                  ),
                  layout: homeLayoutCards(widget.state.raw),
                  cats: switch (topSpendingView(widget.state, now)) {
                    final v? => HomeDashCard(
                      key: const Key('home-cats'),
                      view: v,
                      linkLabel: homeCardLinkLabel('cats'),
                      onOpen: _openReports,
                    ),
                    null => null,
                  },
                  dashCard: (card) => HomeDashCard(
                    key: Key('home-dash-${homeCardKey(card)}'),
                    view: homeCardView(widget.state, card, now),
                    linkLabel: homeCardLinkLabel('${card['id']}'),
                    onOpen: () => _openHomeCard('${card['id']}'),
                  ),
                  onEditHome: _editHome,
                  onHoldCard: (_) => _editHome(),
                  badge: AiBadge(
                    st: widget.state.raw,
                    onSettings: _openSettings,
                  ),
                  pending: PendingCard(
                    state: widget.state,
                    now: now,
                    onChanged: _changed,
                    say: _say,
                    sayHop: _sayHop,
                    onMoneyOut: _onMoneyOut,
                  ),
                  topNotices: [
                    if (usage case final u?)
                      UsageNoticeCard(usage: u, say: _say),
                  ],
                  notices: [
                    SetupFinishCard(
                      state: widget.state,
                      now: now,
                      onChanged: _changed,
                      say: _say,
                    ),
                    RsHomeCard(
                      state: widget.state,
                      now: now,
                      onChanged: _changed,
                      say: _say,
                    ),
                    StmtNudgeCard(
                      state: widget.state,
                      now: now,
                      onChanged: _changed,
                      onImport: _importStatement,
                    ),
                    if (widget.vault?.reminders case final r?)
                      ReminderAskCard(
                        state: widget.state,
                        now: now,
                        reminders: r,
                        onChanged: _changed,
                        say: _say,
                      ),
                    TaxHomeCard(
                      state: widget.state,
                      now: now,
                      onChanged: _changed,
                      onOpen: _openTax,
                      region: _region,
                      waiting:
                          widget.vault?.reminders != null &&
                          reminderAskDue(widget.state, now),
                    ),
                    if (widget.vault?.store case final store?)
                      CaptureIntroCard(
                        store: store,
                        access: _captureAccess,
                        loggedSpend: _loggedSpend,
                        waiting:
                            widget.vault?.reminders != null &&
                            reminderAskDue(widget.state, now),
                      ),
                    AiIntroCard(
                      st: widget.state.raw,
                      today: dayIso(now),
                      save: _changed,
                    ),
                  ],
                ),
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
                  side: _debtSide,
                  water: water,
                ),
                SavingsScreen(
                  key: _savingsKey,
                  state: widget.state,
                  now: now,
                  onChanged: _changed,
                  say: _say,
                  onSaved: _onMoneyOut,
                ),
                // Tabs out of sight keep their state but never animate.
              ].indexed
              .map((e) => TickerMode(enabled: e.$1 == _tab.index, child: e.$2))
              .toList(),
    );
    final paid = widget.state.tier(now).paid;
    final bubbleLabel = paid ? tr('Kira: add or ask') : tr('Add');
    // The web app's rule (FoldLab.navFor): a bottom bar on a tall phone, a
    // side rail on mid-width or short screens (a tablet upright, an unfolded
    // Fold, the iPhone Duo's outer screen, a phone on its side), a sidebar
    // from 1000px.
    final mode = navModeOf(context);
    if (mode == NavMode.bottom) {
      return Scaffold(
        extendBody: true,
        body: pages,
        bottomNavigationBar: DuitfulBottomBar(
          current: _tab,
          onTab: _pickTab,
          onBubble: _openRadial,
          onBubbleHold: (hold) => _openVoice(listen: true, hold: hold),
          hint: _barHint(),
          bubbleKey: _bubbleKey,
          bubbleKira: paid,
          bubbleLabel: bubbleLabel,
        ),
      );
    }
    final navW =
        sideNavWidth(mode, MediaQuery.sizeOf(context).width) +
        MediaQuery.paddingOf(context).left;
    return Scaffold(
      body: Stack(
        children: [
          Positioned(
            left: navW,
            top: 0,
            right: 0,
            bottom: 0,
            child: MediaQuery.removePadding(
              context: context,
              removeLeft: true,
              child: pages,
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: DuitfulSideNav(
              mode: mode,
              current: _tab,
              onTab: _pickTab,
              onBubble: _openRadial,
              onBubbleHold: (hold) => _openVoice(listen: true, hold: hold),
              hint: _barHint(),
              bubbleKey: _bubbleKey,
              bubbleKira: paid,
              bubbleLabel: bubbleLabel,
            ),
          ),
        ],
      ),
    );
  }
}
