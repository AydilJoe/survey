// First-run setup (#setup-dialog): one question per page, full screen,
// no Skip and no close. Back (the arrow, Android's back) goes one page
// back; every page takes a one-tap "none" answer. What a page asks becomes
// records the moment Continue is tapped (setup_core.dart).
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart'
    show FieldLabel, LabelledField, fieldBox, ChoiceField, DayField;
import '../data/money_out.dart' show Choice;
import '../data/state.dart';
import '../data/vault.dart' show ThemeChoice;
import '../data/wallets.dart' show kBrands;
import '../haptics.dart';
import '../i18n.dart';
import '../kira/kira.dart';
import '../kira/kira_moments.dart';
import '../money.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../usage/usage.dart' show track, trackDaily;
import 'setup_core.dart';

/// What the setup needs from the app around it.
class SetupHost {
  const SetupHost({
    required this.state,
    required this.now,
    required this.save,
    required this.device,
    required this.openVault,
    required this.free,
    required this.pro,
    required this.planName,
    this.onPasscode,
    this.onAllow,
    this.onTrial,
    this.trialOffered = false,
    this.aiPrice = '',
    this.onAiPlus,
    this.theme = ThemeChoice.system,
    this.onTheme,
    this.language = 'auto',
    this.onLanguage,
    required this.onDone,
  });

  final DuitfulState state;
  final DateTime Function() now;
  final VoidCallback save;
  final SetupDevice device;

  /// No passcode yet (Get started): the passcode page asks for one.
  final bool Function() openVault;
  final bool Function() free;
  final bool Function() pro;
  final String Function() planName;

  /// Settings' re-key; returns an error line or null.
  final Future<String?> Function(String pass)? onPasscode;

  /// A helper's Allow: returns the answer ('on', 'blocked', 'asked',
  /// 'found').
  final Future<String> Function(String kind)? onAllow;

  /// Starts the Pro trial (the paywall's own path); false when it can't.
  final bool Function()? onTrial;
  final bool trialOffered;
  final String aiPrice;
  final Future<void> Function(BuildContext context)? onAiPlus;
  final ThemeChoice theme;
  final ValueChanged<ThemeChoice>? onTheme;
  final String language;
  final ValueChanged<String>? onLanguage;
  final VoidCallback onDone;
}

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.host});
  final SetupHost host;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _BillRow {
  _BillRow(this.type, {String name = '', String amount = '', String day = ''})
    : name = TextEditingController(text: name),
      amount = TextEditingController(text: amount),
      day = TextEditingController(text: day);
  final String type;
  final TextEditingController name, amount, day;
  final monthly = TextEditingController();
  final amountFocus = FocusNode();
  void dispose() {
    for (final c in [name, amount, day, monthly]) {
      c.dispose();
    }
    amountFocus.dispose();
  }
}

class _SetupScreenState extends State<SetupScreen> {
  SetupHost get h => widget.host;
  Json get st => h.state.raw;

  late List<String> _pages;
  late String _page;
  String? _error;
  bool _busy = false;
  final _hydrated = <String>{};

  final _name = TextEditingController();
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();
  final _income = TextEditingController();
  String _payday = '';
  final _bills = <_BillRow>[];
  final _debts = <_BillRow>[];
  String _goal = '';
  final _goalName = TextEditingController();
  final _goalTarget = TextEditingController();
  final _wallets = <(String, TextEditingController)>[];
  bool _duitnow = true;
  final _duitnowId = TextEditingController();
  String _bank = '';
  final _acct = TextEditingController();
  final _holder = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _pages = _list();
    _show(setupResumePage(st, _pages), save: false);
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _pass,
      _pass2,
      _income,
      _goalName,
      _goalTarget,
      _duitnowId,
      _acct,
      _holder,
    ]) {
      c.dispose();
    }
    for (final r in [..._bills, ..._debts]) {
      r.dispose();
    }
    for (final w in _wallets) {
      w.$2.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  List<String> _list() => setupPages(
    st,
    openVault: h.openVault(),
    free: h.free(),
    device: h.device,
  );

  Json get _o => setupOf(st)!;

  void _show(String page, {bool save = true}) {
    _page = page;
    _error = null;
    trackDaily('setup_step_view', {'step': page});
    if (_hydrated.add(page)) _hydrate(page);
    if (_o['step'] != page) {
      _o['step'] = page;
      if (save) h.save();
    }
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Each page starts from what is already saved (setupHydrate).
  void _hydrate(String page) {
    switch (page) {
      case 'name':
        _name.text = setupText((st['split'] as Map?)?['me'], 40);
      case 'income':
        final id = (_o['ids'] as Map)['income'] as String;
        final row = (st['income'] as List)
            .where((r) => r is Map && r['id'] == id)
            .firstOrNull;
        _income.text = row == null ? '' : '${row['amount']}';
        _payday = row == null || row['day'] == null ? '' : '${row['day']}';
      case 'bills':
        _bills
          ..forEach((r) => r.dispose())
          ..clear()
          ..addAll([
            for (final r in setupBillRowsOf(st))
              _BillRow('', name: r.name, amount: r.amount, day: r.day),
          ]);
      case 'debts':
        _debts
          ..forEach((r) => r.dispose())
          ..clear()
          ..addAll([
            for (final r in setupDebtRowsOf(st))
              _BillRow(r.type, name: r.name, amount: r.balance, day: r.day)
                ..monthly.text = r.monthly,
          ]);
      case 'goal':
        final g = setupGoalOf(st);
        _goal = g.key;
        _goalName.text = g.name;
        _goalTarget.text = g.target;
      case 'wallets':
        _wallets
          ..clear()
          ..addAll([
            for (final w in setupWalletsOf(st))
              (w.key, TextEditingController(text: w.opening)),
          ]);
      case 'payback':
        final p = setupPaybackOf(st);
        _duitnow = p.duitnow;
        _duitnowId.text = p.id;
        _acct.text = p.account;
        _holder.text = p.holder;
        final match = kBrands.where((b) => b.name == p.bank).firstOrNull;
        _bank = !p.duitnow
            ? (match?.id ?? 'other')
            : setupFirstBank(st).isNotEmpty
            ? setupFirstBank(st)
            : '';
    }
  }

  void _back() {
    final i = _pages.indexOf(_page);
    if (i > 0) setState(() => _show(_pages[i - 1]));
  }

  void _next() {
    _pages = _list();
    final i = _pages.indexOf(_page);
    if (i >= 0 && i < _pages.length - 1) setState(() => _show(_pages[i + 1]));
  }

  String Function() get _newId =>
      () => uid();

  bool get _hasInput => switch (_page) {
    'income' => _income.text.trim().isNotEmpty,
    'bills' => _bills.isNotEmpty,
    'debts' => _debts.isNotEmpty,
    'goal' => _goal.isNotEmpty,
    'payback' =>
      _duitnowId.text.trim().isNotEmpty ||
          _acct.text.trim().isNotEmpty ||
          _holder.text.trim().isNotEmpty,
    _ => false,
  };

  Future<void> _confirm({bool none = false}) async {
    if (_busy) return;
    final now = h.now();
    String? err;
    switch (_page) {
      case 'name':
        err = setupConfirmName(st, _name.text);
      case 'passcode':
        if (h.openVault()) {
          err = setupPasscodeProblem(_pass.text, _pass2.text);
          if (err == null && h.onPasscode != null) {
            setState(() => _busy = true);
            err = await h.onPasscode!(_pass.text);
            if (!mounted) return;
            setState(() => _busy = false);
          }
          if (err == null) {
            (_o['a'] as Map)['passcode'] = 'set';
            _pass.clear();
            _pass2.clear();
          }
        }
      case 'income':
        err = setupConfirmIncome(
          st,
          none: none,
          amount: _income.text,
          day: setupDay(_payday),
          now: now,
          newId: _newId,
        );
        if (none) _income.clear();
      case 'bills':
        err = setupConfirmBills(
          st,
          none: none,
          rows: [
            for (final r in _bills)
              (
                type: r.type,
                name: r.name.text,
                amount: r.amount.text,
                day: r.day.text,
              ),
          ],
          now: now,
          newId: _newId,
        ).error;
        if (none) setState(_bills.clear);
      case 'debts':
        err = setupConfirmDebts(
          st,
          none: none,
          rows: [
            for (final r in _debts)
              (
                type: r.type,
                name: r.name.text,
                balance: r.amount.text,
                monthly: r.monthly.text,
                day: r.day.text,
              ),
          ],
          newId: _newId,
        ).error;
        if (none) setState(_debts.clear);
      case 'goal':
        err = setupConfirmGoal(
          st,
          none: none,
          key: _goal,
          name: _goalName.text,
          target: _goalTarget.text,
          now: now,
          newId: _newId,
        );
        if (none) _goal = '';
      case 'wallets':
        err = setupConfirmWallets(
          st,
          [for (final w in _wallets) (key: w.$1, opening: w.$2.text)],
          pro: h.pro(),
          now: now,
          newId: _newId,
        );
      case 'payback':
        err = setupConfirmPayback(
          st,
          none: none,
          duitnow: _duitnow,
          duitnowId: _duitnowId.text,
          bankLabel: _bank == 'other' || _bank.isEmpty
              ? tr('Bank')
              : (kBrands.where((b) => b.id == _bank).firstOrNull?.name ?? ''),
          account: _acct.text,
          holder: _holder.text,
        );
      case 'perms':
        setupConfirmPerms(st, h.device);
      case 'kira':
        setupConfirmKira(st, free: h.free());
      case 'plan':
        setupFinish(st);
        _countDone(none);
        h.save();
        Haptics.light();
        h.onDone();
        return;
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    _countDone(none);
    h.save();
    _next();
  }

  /// Usage counts: the step and its one-word answer, never what was typed.
  void _countDone(bool none) {
    final a = (_o['a'] as Map?)?[_page];
    track('setup_step_done', {
      'step': _page,
      if (a is String) 'a': a else if (none) 'a': 'none',
    });
  }

  // ------------------------------------------------------------ chrome

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final i = _pages.indexOf(_page);
    final n = _pages.length + 1;
    final x = i + 2;
    final none = kSetupNone[_page];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        key: const Key('setup'),
        backgroundColor: c.stage,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 44,
                          child: i > 0
                              ? IconButton(
                                  key: const Key('setup-back'),
                                  tooltip: tr('Back'),
                                  onPressed: _back,
                                  icon: GlyphIcon(
                                    Glyph.back,
                                    size: 22,
                                    color: c.text,
                                  ),
                                )
                              : null,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  tr('Step {x} of {n}', {'x': x, 'n': n}),
                                  key: const Key('setup-step'),
                                  style: DuitfulType.label(c, size: 12.8),
                                ),
                              ),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: DuitfulRadii.pillAll,
                                child: LinearProgressIndicator(
                                  value: x / n,
                                  minHeight: 6,
                                  color: c.primary,
                                  backgroundColor: DuitfulColors.tint(
                                    c.primary,
                                    0.12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                      children: [_body(c)],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                _error!,
                                key: const Key('setup-error'),
                                style: DuitfulType.body(
                                  c,
                                  size: 14,
                                ).copyWith(color: c.danger),
                              ),
                            ),
                          ),
                        DuitfulButton(
                          key: const Key('setup-next'),
                          big: true,
                          busy: _busy,
                          label: _page == 'plan'
                              ? tr('Start using Duitful')
                              : _page == 'kira' && h.free()
                              ? tr('Continue with Free')
                              : tr('Continue'),
                          onPressed: () => _confirm(),
                        ),
                        if (none != null && !_hasInput)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: DuitfulButton(
                              key: const Key('setup-none'),
                              look: ButtonLook.ghost,
                              label: tr(none),
                              onPressed: () => _confirm(none: true),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _head(DuitfulColors c, String title, String? sub) {
    final mood = kSetupKira[_page] ?? 'happy';
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Kira(
                key: Key('setup-kira-$mood'),
                mood: mood,
                width: 48,
                moment: true,
                wave: _page == 'name',
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    key: Key('setup-title-$_page'),
                    style: DuitfulType.title(c).copyWith(fontSize: 24),
                  ),
                ),
              ),
            ],
          ),
          if (sub != null) ...[
            const SizedBox(height: 8),
            Text(sub, style: DuitfulType.label(c, size: 14.4)),
          ],
        ],
      ),
    );
  }

  Widget _text(
    DuitfulColors c,
    Key key,
    TextEditingController ctrl, {
    String? hint,
    TextInputType? type,
    bool obscure = false,
    int max = 40,
    bool autofocus = false,
    List<TextInputFormatter>? formatters,
    VoidCallback? onSubmit,
  }) => TextField(
    key: key,
    controller: ctrl,
    autofocus: autofocus,
    obscureText: obscure,
    keyboardType: type,
    maxLength: max,
    inputFormatters: formatters,
    buildCounter: (
      _, {
      required currentLength,
      required isFocused,
      maxLength,
    }) => null,
    onChanged: (_) => setState(() {}),
    onSubmitted: onSubmit == null ? null : (_) => onSubmit(),
    style: DuitfulType.body(c, size: 16),
    decoration: fieldBox(c, hint: hint),
  );

  Widget _money(
    DuitfulColors c,
    Key key,
    TextEditingController ctrl, {
    bool autofocus = false,
    FocusNode? focus,
    VoidCallback? onSubmit,
  }) => TextField(
    key: key,
    controller: ctrl,
    focusNode: focus,
    autofocus: autofocus,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [
      FilteringTextInputFormatter.allow(RegExp(r'^\d{0,9}(\.\d{0,2})?')),
    ],
    onChanged: (_) => setState(() {}),
    onSubmitted: onSubmit == null ? null : (_) => onSubmit(),
    style: DuitfulType.figure(c, size: 17, weight: FontWeight.w500),
    decoration: fieldBox(c, hint: '0.00').copyWith(
      prefixText: '${_cur()} ',
      prefixStyle: DuitfulType.label(c, size: 15),
    ),
  );

  String _cur() {
    final cur = h.state.currency;
    return cur == 'MYR' ? 'RM' : cur;
  }

  Widget _chip(
    DuitfulColors c,
    String key,
    String label, {
    bool pressed = false,
    bool enabled = true,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    toggled: pressed,
    enabled: enabled,
    child: Opacity(
      opacity: enabled ? 1 : 0.45,
      child: InkWell(
        key: Key(key),
        onTap: enabled
            ? () {
                Haptics.light();
                onTap();
              }
            : null,
        borderRadius: DuitfulRadii.pillAll,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: pressed ? c.primary : c.card,
              borderRadius: DuitfulRadii.pillAll,
              border: Border.all(
                color: pressed ? c.primary : c.line,
                width: hairline,
              ),
            ),
            child: Text(
              label,
              style: DuitfulType.body(
                c,
                size: 14.4,
              ).copyWith(color: pressed ? c.card : c.text),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _chips(List<Widget> chips) =>
      Wrap(spacing: 8, runSpacing: 8, children: chips);

  Widget _remove(DuitfulColors c, Key key, String name, VoidCallback onTap) =>
      IconButton(
        key: key,
        tooltip: tr('Remove {name}', {'name': name}),
        onPressed: onTap,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        icon: GlyphIcon(Glyph.close, size: 18, color: c.muted),
      );

  Widget _box(DuitfulColors c, Widget child) => Container(
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
    decoration: BoxDecoration(
      color: c.card,
      borderRadius: DuitfulRadii.mdAll,
      border: c.classic ? Border.all(color: c.line, width: hairline) : null,
    ),
    child: child,
  );

  // ------------------------------------------------------------ pages

  Widget _body(DuitfulColors c) => switch (_page) {
    'name' => _namePage(c),
    'passcode' => _passcodePage(c),
    'income' => _incomePage(c),
    'bills' => _billsPage(c),
    'debts' => _debtsPage(c),
    'goal' => _goalPage(c),
    'wallets' => _walletsPage(c),
    'payback' => _paybackPage(c),
    'perms' => _permsPage(c),
    'kira' => _kiraPage(c),
    _ => _planPage(c),
  };

  Widget _namePage(DuitfulColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _head(
        c,
        tr('What should we call you?'),
        tr(
          'Your first name or a nickname. Friends see it on split requests you send.',
        ),
      ),
      LabelledField(
        label: tr('First name or nickname'),
        child: _text(
          c,
          const Key('setup-name'),
          _name,
          autofocus: _name.text.isEmpty,
          onSubmit: _confirm,
        ),
      ),
      const SizedBox(height: 8),
      FieldLabel(tr('Language')),
      _chips([
        for (final (code, name) in kLanguages)
          _chip(
            c,
            'setup-lang-$code',
            name,
            pressed: h.language == code,
            onTap: () {
              h.onLanguage?.call(code);
              setState(() {});
            },
          ),
      ]),
      const SizedBox(height: 16),
      FieldLabel(tr('Look')),
      _chips([
        for (final t in ThemeChoice.values)
          _chip(
            c,
            'setup-theme-${t.name}',
            tr(t.label),
            pressed: h.theme == t,
            onTap: () => h.onTheme?.call(t),
          ),
      ]),
    ],
  );

  Widget _passcodePage(DuitfulColors c) {
    final open = h.openVault();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          c,
          tr('Lock Duitful with a passcode'),
          tr(
            'Numbers only, at least 4 digits. Duitful asks for it each time it opens.',
          ),
        ),
        if (open) ...[
          LabelledField(
            label: tr('Passcode'),
            child: _text(
              c,
              const Key('setup-pass'),
              _pass,
              obscure: true,
              max: 12,
              autofocus: true,
              type: TextInputType.number,
              formatters: [FilteringTextInputFormatter.digitsOnly],
            ),
          ),
          LabelledField(
            label: tr('Confirm passcode'),
            child: _text(
              c,
              const Key('setup-pass2'),
              _pass2,
              obscure: true,
              max: 12,
              type: TextInputType.number,
              formatters: [FilteringTextInputFormatter.digitsOnly],
              onSubmit: _confirm,
            ),
          ),
        ] else
          Text(
            tr('Duitful is locked with your passcode.'),
            key: const Key('setup-pass-done'),
            style: DuitfulType.body(c, size: 15),
          ),
        const SizedBox(height: 8),
        Text(
          tr(
            "There's no way to recover it. Back up so you never lose your data.",
          ),
          style: DuitfulType.label(c, size: 13.6),
        ),
      ],
    );
  }

  Widget _incomePage(DuitfulColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _head(
        c,
        tr('What comes in each month?'),
        tr('Your salary. A rough figure is fine.'),
      ),
      LabelledField(
        label: tr('Monthly income'),
        child: _money(
          c,
          const Key('setup-income'),
          _income,
          autofocus: _income.text.isEmpty,
          onSubmit: _confirm,
        ),
      ),
      LabelledField(
        label: tr('Pay day'),
        child: ChoiceField(
          key: const Key('setup-payday'),
          value: _payday,
          options: [
            Choice('', tr('Not sure')),
            for (var d = 1; d <= 31; d++) Choice('$d', '$d'),
          ],
          onChanged: (v) => setState(() => _payday = v),
        ),
      ),
    ],
  );

  Widget _rowFields(
    DuitfulColors c,
    _BillRow r, {
    required String amountLabel,
    String? monthlyLabel,
  }) => Wrap(
    spacing: 10,
    runSpacing: 4,
    children: [
      SizedBox(
        width: 150,
        child: LabelledField(
          label: amountLabel,
          child: _money(c, ValueKey(r.amount), r.amount, focus: r.amountFocus),
        ),
      ),
      if (monthlyLabel != null)
        SizedBox(
          width: 150,
          child: LabelledField(
            label: monthlyLabel,
            child: _money(c, ValueKey(r.monthly), r.monthly),
          ),
        ),
      SizedBox(
        width: 120,
        child: LabelledField(
          label: tr('Due day (optional)'),
          child: DayField(
            controller: r.day,
            focusNode: FocusNode(skipTraversal: false),
            hint: '1–31',
          ),
        ),
      ),
    ],
  );

  Widget _billsPage(DuitfulColors c) {
    final have = {for (final r in _bills) r.type};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          c,
          tr('Which bills go out every month?'),
          tr('Tap the ones you pay. A rough amount is fine.'),
        ),
        _chips([
          for (final e in kSetupBills.entries)
            _chip(
              c,
              'setup-bill-${e.key}',
              e.value.isEmpty ? tr('Other') : tr(e.value),
              enabled: e.key == 'other' || !have.contains(e.key),
              onTap: () => setState(() {
                final r = _BillRow(
                  e.key,
                  name: e.value.isEmpty ? '' : tr(e.value),
                );
                _bills.add(r);
                _error = null;
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => r.amountFocus.requestFocus(),
                );
              }),
            ),
        ]),
        for (final (i, r) in _bills.indexed)
          _box(
            c,
            Column(
              key: Key('setup-bill-row-$i'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: Key('setup-bill-name-$i'),
                        controller: r.name,
                        maxLength: 60,
                        buildCounter: (
                          _, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => null,
                        style: DuitfulType.body(
                          c,
                          size: 15.2,
                        ).copyWith(fontWeight: FontWeight.w600),
                        decoration: InputDecoration.collapsed(
                          hintText: tr('Bill name'),
                        ),
                      ),
                    ),
                    _remove(
                      c,
                      Key('setup-bill-remove-$i'),
                      r.name.text.isEmpty ? tr('Bill') : r.name.text,
                      () => setState(() => _bills.removeAt(i).dispose()),
                    ),
                  ],
                ),
                _rowFields(c, r, amountLabel: tr('Monthly amount')),
              ],
            ),
          ),
      ],
    );
  }

  Widget _debtsPage(DuitfulColors c) {
    final full = _debts.length >= kOnboardDebtMax;
    final rated = _debts.any(
      (r) => r.type == 'card' || r.type == 'ptptn' || r.type == 'personal',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          c,
          tr('What do you owe?'),
          tr('Add the big ones to see your debt-free month.'),
        ),
        _chips([
          for (final e in kOnboardDebts.entries)
            _chip(
              c,
              'setup-debt-${e.key}',
              tr(e.value.name),
              enabled: !full,
              onTap: () => setState(() {
                final r = _BillRow(e.key, name: tr(e.value.name));
                _debts.add(r);
                _error = null;
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => r.amountFocus.requestFocus(),
                );
              }),
            ),
        ]),
        for (final (i, r) in _debts.indexed)
          _box(
            c,
            Column(
              key: Key('setup-debt-row-$i'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: Key('setup-debt-name-$i'),
                        controller: r.name,
                        maxLength: 60,
                        buildCounter: (
                          _, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => null,
                        style: DuitfulType.body(
                          c,
                          size: 15.2,
                        ).copyWith(fontWeight: FontWeight.w600),
                        decoration: InputDecoration.collapsed(
                          hintText: tr('Debt name'),
                        ),
                      ),
                    ),
                    Text(
                      tr(kOnboardDebts[r.type]!.note),
                      style: DuitfulType.label(c, size: 12.5),
                    ),
                    _remove(
                      c,
                      Key('setup-debt-remove-$i'),
                      r.name.text,
                      () => setState(() => _debts.removeAt(i).dispose()),
                    ),
                  ],
                ),
                // Visible labels: two amounts side by side are easy to swap.
                _rowFields(
                  c,
                  r,
                  amountLabel: tr(kOnboardDebts[r.type]!.owe),
                  monthlyLabel: tr('Pay monthly'),
                ),
              ],
            ),
          ),
        if (rated)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              tr('Typical rates. Change them any time on the Debts tab.'),
              style: DuitfulType.label(c, size: 13.6),
            ),
          ),
      ],
    );
  }

  void _pickGoal(String key) {
    setState(() {
      // Tapping the picked goal again un-picks it, so "Not now" comes back.
      if (key == _goal) {
        _goal = '';
        return;
      }
      final prevAuto = kSetupGoals[_goal]?.isNotEmpty == true
          ? tr(kSetupGoals[_goal]!)
          : '';
      final prevSuggest = _goal == 'emergency'
          ? '${setupEmergencySuggestion(st).round()}'
          : '';
      final typedName =
          _goalName.text.trim().isNotEmpty && _goalName.text != prevAuto
          ? _goalName.text
          : '';
      final typedTarget =
          _goalTarget.text.isNotEmpty && _goalTarget.text != prevSuggest
          ? _goalTarget.text
          : '';
      _goal = key;
      final auto = kSetupGoals[key]!;
      _goalName.text = typedName.isNotEmpty
          ? typedName
          : (auto.isEmpty ? '' : tr(auto));
      final suggest = key == 'emergency' ? setupEmergencySuggestion(st) : 0;
      _goalTarget.text = typedTarget.isNotEmpty
          ? typedTarget
          : (suggest > 0 ? '${suggest.round()}' : '');
      _error = null;
    });
  }

  Widget _goalPage(DuitfulColors c) {
    final suggest = _goal == 'emergency' ? setupEmergencySuggestion(st) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          c,
          tr('Saving for something?'),
          tr('Pick one goal to start. You can add more later.'),
        ),
        _chips([
          for (final e in kSetupGoals.entries)
            _chip(
              c,
              'setup-goal-${e.key}',
              e.value.isEmpty ? tr('Own goal') : tr(e.value),
              pressed: _goal == e.key,
              onTap: () => _pickGoal(e.key),
            ),
        ]),
        if (_goal.isNotEmpty) ...[
          const SizedBox(height: 16),
          LabelledField(
            label: tr('Goal name'),
            child: _text(c, const Key('setup-goal-name'), _goalName, max: 60),
          ),
          LabelledField(
            label: tr('Target'),
            child: _money(c, const Key('setup-goal-target'), _goalTarget),
          ),
          if (suggest > 0)
            Text(
              tr('Three months of your bills: {a}.', {
                'a': formatRm((suggest * 100).round()),
              }),
              key: const Key('setup-goal-hint'),
              style: DuitfulType.label(c, size: 13.6),
            ),
        ],
      ],
    );
  }

  Widget _walletsPage(DuitfulColors c) {
    final pro = h.pro();
    final full = !pro && _wallets.length >= 3;
    final picked = {for (final w in _wallets) w.$1};
    void toggle(String key) => setState(() {
      final i = _wallets.indexWhere((w) => w.$1 == key);
      if (i >= 0) {
        _wallets.removeAt(i).$2.dispose();
      } else if (!full) {
        _wallets.add((key, TextEditingController()));
      }
      _error = null;
    });
    Widget group(String type, String label) {
      final list = kBrands.where((b) => b.type == type).toList();
      if (list.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FieldLabel(tr(label)),
            _chips([
              for (final b in list)
                _chip(
                  c,
                  'setup-wallet-${b.id}',
                  b.name,
                  pressed: picked.contains(b.id),
                  enabled: picked.contains(b.id) || !full,
                  onTap: () => toggle(b.id),
                ),
            ]),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          c,
          tr('Where does your money sit?'),
          tr(
            'Pick your cash, bank and e-wallets. Add a balance if you know it.',
          ),
        ),
        if (!pro)
          Text(
            tr('{u} of {l} free wallets used', {'u': _wallets.length, 'l': 3}),
            key: const Key('setup-wallet-count'),
            style: DuitfulType.label(c, size: 13.6),
          ),
        for (final (key, ctrl) in _wallets)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    setupWalletInfo(key)?.name ?? key,
                    style: DuitfulType.body(c, size: 15),
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: Semantics(
                    label: tr('{name} balance (optional)', {
                      'name': setupWalletInfo(key)?.name ?? key,
                    }),
                    child: TextField(
                      key: Key('setup-wallet-open-$key'),
                      controller: ctrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d{0,9}(\.\d{0,2})?'),
                        ),
                      ],
                      style: DuitfulType.figure(c, size: 15),
                      decoration: fieldBox(
                        c,
                        hint: tr('Balance'),
                      ).copyWith(prefixText: '${_cur()} '),
                    ),
                  ),
                ),
                _remove(
                  c,
                  Key('setup-wallet-remove-$key'),
                  setupWalletInfo(key)?.name ?? key,
                  () => toggle(key),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        _chips([
          _chip(
            c,
            'setup-wallet-cash',
            tr('Cash'),
            pressed: picked.contains('cash'),
            enabled: picked.contains('cash') || !full,
            onTap: () => toggle('cash'),
          ),
        ]),
        group('bank', 'Banks'),
        group('ewallet', 'E-wallets'),
      ],
    );
  }

  Widget _paybackPage(DuitfulColors c) {
    final banks = kBrands.where((b) => b.type == 'bank').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          c,
          tr('How do friends pay you back?'),
          tr(
            'Goes on split requests, so friends can transfer in their own banking app.',
          ),
        ),
        _chips([
          _chip(
            c,
            'setup-pay-duitnow',
            tr('DuitNow'),
            pressed: _duitnow,
            onTap: () => setState(() => _duitnow = true),
          ),
          _chip(
            c,
            'setup-pay-bank',
            tr('Bank account'),
            pressed: !_duitnow,
            onTap: () => setState(() => _duitnow = false),
          ),
        ]),
        const SizedBox(height: 14),
        if (_duitnow) ...[
          LabelledField(
            label: tr('DuitNow ID'),
            child: _text(
              c,
              const Key('setup-duitnow'),
              _duitnowId,
              type: TextInputType.phone,
            ),
          ),
          Text(
            tr('Phone number, IC or business number.'),
            style: DuitfulType.label(c, size: 13.6),
          ),
        ] else ...[
          LabelledField(
            label: tr('Bank'),
            child: ChoiceField(
              key: const Key('setup-bank'),
              value: _bank.isEmpty ? (banks.firstOrNull?.id ?? 'other') : _bank,
              options: [
                for (final b in banks) Choice(b.id, b.name),
                Choice('other', tr('Other bank')),
              ],
              onChanged: (v) => setState(() => _bank = v),
            ),
          ),
          LabelledField(
            label: tr('Account number'),
            child: _text(
              c,
              const Key('setup-acct'),
              _acct,
              type: TextInputType.number,
            ),
          ),
          LabelledField(
            label: tr('Account name'),
            child: _text(c, const Key('setup-acct-name'), _holder),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          tr(
            'Stays on this phone. Only sent when you share a split with your transfer details on.',
          ),
          style: DuitfulType.label(c, size: 13.6),
        ),
      ],
    );
  }

  String _permStatus(String kind) {
    final a = (_o['a'] as Map)[kind];
    return switch ((kind, a)) {
      ('reminders', 'on') => tr(
        'On. 9am on due days, 8:30pm for the check-in.',
      ),
      ('reminders', 'blocked') => tr(
        "Notifications are off for Duitful. Turn them on in your phone's Settings.",
      ),
      ('reminders', 'later') => tr(
        'Not now. Settings → Reminders turns them on.',
      ),
      ('alerts', 'on') => tr(
        'On. Alerts with an amount wait for you to check.',
      ),
      ('alerts', 'asked') => tr(
        'Turn on Duitful in the list Android opened, then come back.',
      ),
      ('alerts', 'later') => tr('Not now. Settings → Bank alerts turns it on.'),
      ('backup', 'on') => tr('Backed up.'),
      ('backup', 'found') => tr(
        'This account already has a Duitful backup, so nothing was replaced. Settings → Cloud backup can restore it.',
      ),
      ('backup', 'blocked') => tr(
        'Sign in to iCloud in the Settings app first.',
      ),
      ('backup', 'later') => tr('Not now. Settings → Cloud backup has it.'),
      _ => '',
    };
  }

  Widget _perm(DuitfulColors c, String kind, String title, String body) {
    final status = _permStatus(kind);
    final a = (_o['a'] as Map)[kind];
    return _box(
      c,
      Padding(
        padding: const EdgeInsets.only(top: 8, right: 8),
        child: Column(
          key: Key('setup-perm-$kind'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: DuitfulType.body(
                c,
                size: 15.5,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(body, style: DuitfulType.label(c, size: 13.6)),
            if (status.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    status,
                    key: Key('setup-perm-status-$kind'),
                    style: DuitfulType.body(
                      c,
                      size: 13.6,
                    ).copyWith(color: c.ink2),
                  ),
                ),
              ),
            if (a != 'on')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    DuitfulButton(
                      key: Key('setup-allow-$kind'),
                      label: tr('Allow'),
                      onPressed: () async {
                        final ans = await h.onAllow?.call(kind);
                        if (!mounted || ans == null) return;
                        setState(() => (_o['a'] as Map)[kind] = ans);
                        h.save();
                      },
                    ),
                    if (a != 'later')
                      DuitfulButton(
                        key: Key('setup-later-$kind'),
                        look: ButtonLook.ghost,
                        label: tr('Not now'),
                        onPressed: () {
                          setState(() => (_o['a'] as Map)[kind] = 'later');
                          if (kind == 'reminders') st['reminderAskDone'] = true;
                          h.save();
                        },
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _permsPage(DuitfulColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _head(
        c,
        tr('A few helpers'),
        tr('All optional. Change them any time in Settings.'),
      ),
      if (h.device.reminders)
        _perm(
          c,
          'reminders',
          tr('Reminders'),
          tr('A nudge on the day bills are due, and an evening check-in.'),
        ),
      if (h.device.alerts)
        _perm(
          c,
          'alerts',
          tr('Bank alerts'),
          tr(
            'Turn alerts from your bank and e-wallet apps into entries for you to check. Skips OTPs. Stays on this phone.',
          ),
        ),
      if (h.device.backup.isNotEmpty)
        _perm(
          c,
          'backup',
          h.device.backup == 'icloud'
              ? tr('Back up to iCloud')
              : tr('Back up to Google Drive'),
          h.pro()
              ? tr(
                  'Encrypted before it leaves the phone. Pro backs up after every change.',
                )
              : tr(
                  'Encrypted before it leaves the phone. Backing up now is free; automatic backup comes with Pro.',
                ),
        ),
    ],
  );

  Widget _kiraPage(DuitfulColors c) {
    final free = h.free();
    final rows = <(String, String)>[
      (tr('Ask Kira about your money'), 'Kira AI+'),
      (tr('Unlimited debts, goals and receipt scans'), 'Pro'),
      if (h.device.backup.isNotEmpty) (tr('Automatic backup'), 'Pro'),
      (tr('More wallets and budget pools, and other currencies'), 'Pro'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          c,
          tr('Get more with Kira'),
          tr('Free stays free. These come with Pro and Kira AI+.'),
        ),
        for (final (text, tag) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                GlyphIcon(Glyph.check, size: 18, color: c.gain),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(text, style: DuitfulType.body(c, size: 15)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: DuitfulColors.tint(c.primary, 0.12),
                    borderRadius: DuitfulRadii.pillAll,
                  ),
                  child: Text(
                    tag,
                    style: DuitfulType.label(
                      c,
                      size: 12,
                      weight: FontWeight.w600,
                      color: c.brandInk,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        if (!free)
          Text(
            tr("You're on {plan}.", {'plan': h.planName()}),
            key: const Key('setup-kira-status'),
            style: DuitfulType.body(
              c,
              size: 15,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        if (free && h.trialOffered && h.onTrial != null) ...[
          DuitfulButton(
            key: const Key('setup-kira-trial'),
            look: ButtonLook.gain,
            label: tr('Try free for {n} days', {'n': 14}),
            onPressed: () {
              if (!h.onTrial!()) {
                setState(() {});
                return;
              }
              (_o['a'] as Map)['kira'] = 'trial';
              h.save();
              _confirm();
            },
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              'Pro and Kira chat for {n} days. Nothing is charged, and it ends by itself.',
              {'n': 14},
            ),
            style: DuitfulType.label(c, size: 13.6),
          ),
        ],
        if (free && h.aiPrice.isNotEmpty && h.onAiPlus != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: DuitfulButton(
              key: const Key('setup-kira-ai'),
              look: ButtonLook.ghost,
              label:
                  '${tr('See Kira AI+')} · ${tr('From {price}', {'price': h.aiPrice})}',
              onPressed: () async {
                (_o['a'] as Map)['kira'] = 'ai';
                h.save();
                await h.onAiPlus!(context);
                if (!mounted || _page != 'kira') return;
                setupConfirmKira(st, free: h.free(), viaAi: true);
                h.save();
                _next();
              },
            ),
          ),
      ],
    );
  }

  Widget _planPage(DuitfulColors c) {
    final p = setupPlan(st, h.now());
    final rows = setupChecklist(
      st,
      pages: _pages,
      openVault: h.openVault(),
      planName: h.planName(),
      planFree: h.free(),
      device: h.device,
    );
    final big = DuitfulType.figure(c, size: 34, weight: FontWeight.w600);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (p.party)
              const KiraCelebrate(key: Key('setup-kira-party'), width: 56)
            else
              const Kira(
                key: Key('setup-kira-proud'),
                mood: 'proud',
                width: 56,
                moment: true,
              ),
            const SizedBox(width: 12),
            Semantics(
              header: true,
              child: Text(
                tr('Your plan'),
                key: const Key('setup-title-plan'),
                style: DuitfulType.title(c).copyWith(fontSize: 24),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (p.hasDebts) ...[
          Text(
            tr("You'll be debt-free by"),
            style: DuitfulType.label(c, size: 14.4),
          ),
          Text(
            p.date,
            key: const Key('setup-free-date'),
            style: big.copyWith(color: p.stuck ? c.danger : null),
          ),
          Text(p.meta, style: DuitfulType.label(c, size: 14)),
          if (p.lever case final lever?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                button: true,
                toggled: p.extraOn,
                child: InkWell(
                  key: const Key('setup-lever'),
                  borderRadius: DuitfulRadii.mdAll,
                  onTap: () {
                    Haptics.light();
                    setupToggleExtra(st, h.now());
                    h.save();
                    setState(() {});
                  },
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.card,
                      borderRadius: DuitfulRadii.mdAll,
                      border: Border.all(
                        color: p.extraOn ? c.gain : c.line,
                        width: p.extraOn ? 1.5 : hairline,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          p.extraOn
                              ? Icons.check_box
                              : Icons.check_box_outline_blank,
                          color: p.extraOn ? c.gain : c.muted,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                lever,
                                style: DuitfulType.body(
                                  c,
                                  size: 15,
                                ).copyWith(fontWeight: FontWeight.w600),
                              ),
                              Text(
                                p.leverSub,
                                style: DuitfulType.label(c, size: 13.6),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (p.spend case final spend?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${tr('Left to spend this month')}  ',
                      style: DuitfulType.label(c, size: 14),
                    ),
                    TextSpan(
                      text: spend,
                      style: DuitfulType.figure(
                        c,
                        size: 16,
                        weight: FontWeight.w600,
                      ),
                    ),
                    if (p.perDay.isNotEmpty)
                      TextSpan(
                        text: '  ${p.perDay}',
                        style: DuitfulType.label(c, size: 13.6),
                      ),
                  ],
                ),
              ),
            ),
        ] else ...[
          Text(
            tr('Left to spend this month'),
            style: DuitfulType.label(c, size: 14.4),
          ),
          Text(p.left, key: const Key('setup-left'), style: big),
          if (p.perDay.isNotEmpty)
            Text(p.perDay, style: DuitfulType.label(c, size: 14)),
        ],
        const SizedBox(height: 8),
        Text(p.explain, style: DuitfulType.label(c, size: 13.6)),
        const SizedBox(height: 20),
        Semantics(
          header: true,
          child: Text(
            tr("What's set up"),
            style: DuitfulType.body(
              c,
              size: 15,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 6),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                // A tick for done, a dash for later (never a cross).
                r.on
                    ? GlyphIcon(Glyph.check, size: 18, color: c.gain)
                    : SizedBox(
                        width: 18,
                        child: Center(
                          child: Container(
                            width: 10,
                            height: 2,
                            color: c.muted,
                          ),
                        ),
                      ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(r.label, style: DuitfulType.body(c, size: 14.5)),
                ),
                Flexible(
                  child: Text(
                    r.value,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: DuitfulType.label(c, size: 14),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
