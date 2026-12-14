// Add or edit a debt: the Add debt form (#form-debt) and the edit dialog's
// debt fields as one sheet, so both ask the same things the same way. The
// kind comes first (card or loan, pay later, Islamic financing), then only
// that kind's figures; the due day sits with them (the web hid it under
// More) and so does "Months already paid" for Islamic financing, which sets
// its balance. Saves through lib/data/debt_form.dart.
import '../pro/paywall_sheet.dart' show GateNote;
import '../pro/pro.dart' show PaywallFeature;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../haptics.dart';
import '../pro/ai_cloud.dart' show aiCloudAllowed;
import '../pro/ai_cloud_ui.dart' show aiCloudRun;
import '../pro/ai_plus.dart' show AiPlusApi;
import '../pro/ai_plus_sheet.dart' show aiHub;
import '../statement/statement_read.dart' show StmtRead, StmtReadError;
import '../statement/statement_sheet.dart'
    show
        stmtFilePicker,
        stmtReadBytes,
        stmtReadPdf,
        stmtReadScanPdf,
        stmtReadPhotos,
        StmtPicked;
import '../data/coerce.dart' show islamicContracts;
import 'debt_letter.dart';

import '../add/sheet_parts.dart';
import '../data/brands.dart';
import '../data/debt_form.dart';
import '../data/money_out.dart' show Choice;
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../shell/bottom_bar.dart' show Pressable;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../i18n.dart';
import '../money.dart' show formatRm;

/// Resolves with the save (the vault is already changed), or null.
Future<DebtSaved?> showDebtSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  String? editId,
  bool readLetter = false,
  bool readPlan = false,
  List<StmtPicked>? planFiles,
  AiPlusApi? api,
  VoidCallback? save,
}) => showDuitfulSheet<DebtSaved>(
  context,
  (_) => DebtSheet(
    state: state,
    now: now,
    editId: editId,
    readLetter: readLetter,
    readPlan: readPlan,
    planFiles: planFiles,
    api: api,
    save: save,
  ),
);

class DebtSheet extends StatefulWidget {
  const DebtSheet({
    super.key,
    required this.state,
    required this.now,
    this.editId,
    this.readLetter = false,
    this.readPlan = false,
    this.planFiles,
    this.api,
    this.save,
  });

  /// Kira & Docs → Pay-later plan: read the plan into a pay-later debt
  /// ([planFiles] were shared in; else the picker opens).
  final bool readPlan;
  final List<StmtPicked>? planFiles;

  /// Saves the vault (the AI+ first-send answer).
  final VoidCallback? save;

  final DuitfulState state;
  final DateTime now;

  /// Kira & Docs → Loan / financing letter: pick the letter at once.
  final bool readLetter;

  /// Kira AI+; null uses the app's.
  final AiPlusApi? api;

  /// The debt being edited; null adds one.
  final String? editId;

  @override
  State<DebtSheet> createState() => _DebtSheetState();
}

class _DebtSheetState extends State<DebtSheet> {
  Json get _st => widget.state.raw;
  bool get _editing => widget.editId != null;
  late final Json? _debt = _editing
      ? (_st['debts'] as List)
            .cast<Map>()
            .where((d) => d['id'] == widget.editId)
            .firstOrNull
            ?.cast<String, Object?>()
      : null;
  late final DebtDraft _f = _debt == null ? DebtDraft() : DebtDraft.of(_debt);
  late final Map<String, TextEditingController> _c = {
    for (final k in _textKeys) k: TextEditingController(text: _get(k)),
  };
  final _focus = <String, FocusNode>{for (final k in _textKeys) k: FocusNode()};
  Map<String, String> _errors = const {};
  String? _gate;
  DebtKind? _gateKind;

  /// The pay-later limit has its own paywall line.
  PaywallFeature get _gateFeature =>
      (_gateKind ?? _f.kind) == DebtKind.installment
      ? PaywallFeature.installment
      : PaywallFeature.debts;
  late bool _more = _f.extraEffect.isNotEmpty || _f.lockInPenaltyPct.isNotEmpty;

  /* ---------- Read a loan letter (Kira AI+) ---------- */
  AiPlusApi? get _api => widget.api ?? aiHub?.api;
  bool get _letterOn =>
      !_editing &&
      _api != null &&
      aiCloudAllowed(_st, widget.now.millisecondsSinceEpoch);

  /// Boxes the letter filled: tagged AI+ until the person edits them.
  final _aiFilled = <String>{};
  String _letterSay = '';
  bool _letterBusy = false;

  @override
  void initState() {
    super.initState();
    if (widget.readPlan && _letterOn) _f.kind = DebtKind.installment;
    if ((widget.readLetter || widget.readPlan) && _letterOn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _readLetter(plan: widget.readPlan, files: widget.planFiles);
        }
      });
    }
  }

  void _say(String s) {
    if (mounted) setState(() => _letterSay = s);
  }

  static const _noText = "Couldn't read any text on this. Try a sharper photo.";

  Future<void> _readLetter({bool plan = false, List<StmtPicked>? files}) async {
    if (_letterBusy || !_letterOn) return;
    final picked = files ?? await stmtFilePicker();
    if (!mounted || picked.isEmpty) return;
    setState(() => _letterBusy = true);
    try {
      await _letterFrom(picked, plan: plan);
    } catch (_) {
      _say('');
    } finally {
      if (mounted) setState(() => _letterBusy = false);
    }
  }

  Future<void> _letterFrom(
    List<({String path, bool pdf})> files, {
    bool plan = false,
  }) async {
    void pageSay(int a, int b) =>
        _say(tr('Reading page {n} of {m} on your phone…', {'n': a, 'm': b}));
    _say(tr('Reading on your phone…'));
    StmtRead read;
    try {
      final pdf = files.where((f) => f.pdf).firstOrNull;
      if (pdf != null) {
        final data = await stmtReadBytes(pdf.path);
        try {
          read = await stmtReadPdf(data);
        } on StmtReadError catch (e) {
          if (e.code != 'scanned') rethrow;
          read = await stmtReadScanPdf(data, say: pageSay);
        }
      } else {
        read = await stmtReadPhotos([
          for (final f in files) f.path,
        ], say: pageSay);
      }
    } on StmtReadError catch (e) {
      _say(
        e.code == 'password' || e.code == 'wrong-password'
            ? tr('This PDF has a password. Open it first, or use a photo.')
            : tr(_noText),
      );
      return;
    } catch (_) {
      _say(tr(_noText));
      return;
    }
    var text = [for (final l in read.lines) l.text].join('\n');
    if (text.length > 16000) text = text.substring(0, 16000);
    if (text.trim().isEmpty) {
      _say(tr(_noText));
      return;
    }
    if (!mounted) return;
    if (plan) return _planFrom(text);
    _say(tr('Double-checking with Duitful AI+ (cloud)…'));
    final out = await aiCloudRun(
      context,
      state: widget.state,
      api: _api!,
      task: 'loan-read',
      input: {'text': text, 'kinds': kLoanKinds, 'contracts': islamicContracts},
      now: widget.now,
      save: () => widget.save?.call(),
      check: loanReadCheck,
    );
    if (!mounted) return;
    final ai = out.result;
    final n = ai == null ? 0 : _letterApply(ai, text);
    _say(
      n > 0
          ? tr(
              'Filled in from your letter. Check each figure before you add it.',
            )
          : tr('Nothing to fill in from this letter.'),
    );
  }

  /// A pay-later plan's text → bnpl-read → the empty boxes of a pay-later
  /// debt, tagged AI+; the printed outstanding is only a check line.
  Future<void> _planFrom(String text) async {
    _say(tr('Reading with Kira AI+…'));
    final out = await aiCloudRun(
      context,
      state: widget.state,
      api: _api!,
      task: 'bnpl-read',
      input: {'text': text, 'providers': kBnplProviders},
      now: widget.now,
      save: () => widget.save?.call(),
      check: bnplReadCheck,
    );
    if (!mounted) return;
    final ai = out.result;
    if (ai == null) {
      _say(tr("Kira AI+ couldn't read this one. Nothing was saved."));
      return;
    }
    _read();
    final fill = bnplApply(
      ai,
      values: {for (final e in _c.entries) e.key: e.value.text},
    );
    setState(() {
      _f.kind = DebtKind.installment;
      _gate = null;
      for (final e in fill.fields.entries) {
        _c[e.key]!.text = e.value;
        _aiFilled.add(e.key);
      }
    });
    final o = fill.outstanding;
    final check = o == null
        ? ''
        : ' ${fill.mismatch ? tr("Outstanding on the statement: {a}. Check: monthly × months left doesn't match it.", {'a': formatRm((o * 100).round())}) : tr('Outstanding on the statement: {a}.', {'a': formatRm((o * 100).round())})}';
    _say(
      fill.fields.isEmpty
          ? tr("Kira AI+ couldn't read this one. Nothing was saved.")
          : '${tr('Filled in from your plan. Check each figure before you add it.')}$check',
    );
  }

  int _letterApply(Json ai, String text) {
    _read();
    final typed = _c.entries.any((e) => e.value.text.trim().isNotEmpty);
    final fill = debtLetterApply(
      ai,
      text,
      kind: _f.kind,
      contract: _f.contract,
      values: {for (final e in _c.entries) e.key: e.value.text},
      typed: typed,
      blocked: (k) => debtGate(_st, k, pro: _pro) != null,
      now: widget.now,
    );
    var n = 0;
    setState(() {
      if (fill.kind != null) {
        _f.kind = fill.kind!;
        _gate = null;
      }
      if (fill.contract != null) {
        _f.contract = fill.contract!;
        _aiFilled.add('contract');
        n++;
      }
      for (final e in fill.fields.entries) {
        _c[e.key]!.text = e.value;
        _aiFilled.add(e.key);
        n++;
      }
    });
    return n;
  }

  static const _textKeys = [
    'name',
    'balance',
    'apr',
    'minPayment',
    'installment',
    'monthsLeft',
    'termMonths',
    'principal',
    'totalProfit',
    'tenureMonths',
    'monthsPaid',
    'dueDay',
    'lockInPenaltyPct',
  ];

  String _get(String k) => switch (k) {
    'name' => _f.name,
    'balance' => _f.balance,
    'apr' => _f.apr,
    'minPayment' => _f.minPayment,
    'installment' => _f.installment,
    'monthsLeft' => _f.monthsLeft,
    'termMonths' => _f.termMonths,
    'principal' => _f.principal,
    'totalProfit' => _f.totalProfit,
    'tenureMonths' => _f.tenureMonths,
    'monthsPaid' => _f.monthsPaid,
    'dueDay' => _f.dueDay,
    'lockInPenaltyPct' => _f.lockInPenaltyPct,
    _ => '',
  };

  void _read() {
    String t(String k) => _c[k]!.text;
    _f
      ..name = t('name')
      ..balance = t('balance')
      ..apr = t('apr')
      ..minPayment = t('minPayment')
      ..installment = t('installment')
      ..monthsLeft = t('monthsLeft')
      ..termMonths = t('termMonths')
      ..principal = t('principal')
      ..totalProfit = t('totalProfit')
      ..tenureMonths = t('tenureMonths')
      ..monthsPaid = t('monthsPaid')
      ..dueDay = t('dueDay')
      ..lockInPenaltyPct = t('lockInPenaltyPct');
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  bool get _pro => isPro(_st, widget.now.millisecondsSinceEpoch);

  void _setKind(DebtKind k) {
    if (k == _f.kind) return;
    Haptics.selection();
    setState(() {
      _gate = debtGate(_st, k, pro: _pro);
      _gateKind = k;
      // At the free limit the kind stays, and the line says why.
      if (_gate == null || k == DebtKind.standard) _f.kind = k;
      _errors = const {};
    });
  }

  void _save() {
    _read();
    final r = _editing
        ? editDebt(_st, widget.editId!, _f)
        : addDebt(_st, _f, uid, pro: _pro);
    switch (r) {
      case DebtSaved():
        Navigator.of(context).pop(r);
      case DebtGated():
        setState(() {
          _gate = r.reason;
          _errors = const {};
        });
      case DebtRefused():
        setState(() {
          _errors = r.errors;
          _gate = null;
          if (r.errors.containsKey('extraEffect') ||
              r.errors.containsKey('lockInPenaltyPct')) {
            _more = true;
          }
        });
        final first = _textKeys.where(r.errors.containsKey).firstOrNull;
        if (first != null) _focus[first]!.requestFocus();
    }
  }

  void _clear(String k) {
    if (_errors.containsKey(k)) {
      setState(() => _errors = {..._errors}..remove(k));
    }
  }

  Future<void> _pickPreset() async {
    final c = DuitfulColors.of(context);
    final picked = await showModalBottomSheet<AprPreset>(
      context: context,
      showDragHandle: true,
      backgroundColor: c.card,
      builder: (ctx) => SafeArea(
        child: ListView(
          key: const Key('apr-presets'),
          shrinkWrap: true,
          children: [
            for (final (group, options) in kAprPresets) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Text(group, style: DuitfulType.label(c, size: 12.5)),
              ),
              for (final o in options)
                ListTile(
                  key: Key('apr-preset-${o.value}'),
                  title: Text(o.label, style: DuitfulType.body(c, size: 15)),
                  onTap: () => Navigator.of(ctx).pop(o),
                ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _read();
    setState(() {
      applyAprPreset(_f, picked);
      _c['apr']!.text = _f.apr;
      _errors = {..._errors}..remove('apr');
      if (_f.extraEffect.isNotEmpty) _more = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final cur = widget.state.currency;
    final kind = _f.kind;
    final hint = _debt == null ? null : debtEditHint(_debt);
    return SheetFrame(
      key: const Key('debt-sheet'),
      title: _editing ? tr('Edit debt') : tr('Add a debt'),
      closeKey: const Key('debt-close'),
      children: [
        if (!_editing) ...[
          _kindPills(c),
          if (_gate != null)
            GateNote(
              text: _gate!,

              textKey: const Key('debt-gate'),

              feature: _gateFeature,
            ),
          const SizedBox(height: 12),
          if (_letterOn) _letterRow(c),
        ],
        _text(
          'name',
          'Name',
          hint: switch (kind) {
            DebtKind.installment => tr('Atome — phone'),
            DebtKind.islamic => tr('Car financing'),
            DebtKind.standard => tr('Credit card'),
          },
          autofocus: !_editing,
        ),
        if (kind == DebtKind.installment) _brandSuggestions(c),
        ...switch (kind) {
          DebtKind.standard => _standard(c, cur),
          DebtKind.installment => _installment(c, cur),
          DebtKind.islamic => _islamic(c, cur),
        },
        LabelledField(
          label: tr('Due day (1–31)'),
          child: DayField(
            key: const Key('debt-day'),
            controller: _c['dueDay']!,
            focusNode: _focus['dueDay']!,
            hint: tr('Optional. A reminder on the day.'),
            error: _errors['dueDay'],
            onChanged: () => _clear('dueDay'),
          ),
        ),
        MoreToggle(
          key: const Key('debt-more'),
          open: _more,
          label: tr('Paying early'),
          onTap: () => setState(() => _more = !_more),
        ),
        if (_more) ...[
          LabelledField(
            label: tr('Extra payment rule'),
            child: ChoiceField(
              key: const Key('debt-effect'),
              value: _f.extraEffect,
              options: [for (final (v, t) in kExtraEffects) Choice(v, t)],
              onChanged: (v) => setState(() => _f.extraEffect = v),
            ),
          ),
          _note(
            c,
            tr(
              'Car and fixed loans usually only save interest when settled in full.',
            ),
          ),
          _text(
            'lockInPenaltyPct',
            tr('Early settlement penalty (%)'),
            hint: tr('Optional, e.g. 2–3% on housing loans'),
          ),
        ],
        if (hint != null) _note(c, hint),
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('debt-save'),
          label: _editing ? 'Save' : tr('Add debt'),
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }

  List<Widget> _standard(DuitfulColors c, String cur) => [
    _text('balance', '${tr('Balance (')}$cur)', money: true),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _text('apr', tr('APR (%)'), money: true, hint: 'e.g. 18'),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _text(
            'minPayment',
            '${tr('Min payment (')}$cur)',
            money: true,
          ),
        ),
      ],
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        key: const Key('debt-apr-preset'),
        onPressed: _pickPreset,
        child: Text(tr('Not sure of your rate? Pick a typical one')),
      ),
    ),
  ];

  List<Widget> _installment(DuitfulColors c, String cur) => [
    _text(
      'installment',
      '${tr('Monthly (')}$cur)',
      money: true,
      hint: 'e.g. 100',
    ),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _text('monthsLeft', tr('Months left'), whole: true)),
        const SizedBox(width: 10),
        Expanded(
          child: _text(
            'termMonths',
            tr('Total months'),
            whole: true,
            hint: 'same',
          ),
        ),
      ],
    ),
    _note(c, tr('0% plans: balance = monthly × months left.')),
  ];

  List<Widget> _islamic(DuitfulColors c, String cur) {
    _read();
    final preview = islamicPreview(_f);
    return [
      LabelledField(
        label: tr('Contract'),
        badge: _aiFilled.contains('contract') ? _aiBadge(c, 'contract') : null,
        child: ChoiceField(
          key: const Key('debt-contract'),
          value: _f.contract,
          options: [for (final (id, label, _) in kContracts) Choice(id, label)],
          onChanged: (v) => setState(() {
            _f.contract = v;
            _aiFilled.remove('contract');
          }),
        ),
      ),
      _note(c, contractNote(_f.contract), key: const Key('debt-contract-note')),
      _text(
        'principal',
        '${tr('Financed amount (')}$cur)',
        money: true,
        hint: tr('On your offer letter'),
        onChanged: () => setState(() {}),
      ),
      _text(
        'totalProfit',
        '${tr('Total profit (')}$cur)',
        money: true,
        hint: tr('For the whole tenure, on your offer letter'),
        onChanged: () => setState(() {}),
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _text(
              'tenureMonths',
              tr('Tenure (months)'),
              whole: true,
              onChanged: () => setState(() {}),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _text(
              'monthsPaid',
              tr('Months already paid'),
              whole: true,
              hint: tr('Empty if it just started'),
            ),
          ),
        ],
      ),
      if (preview != null)
        _note(c, preview, key: const Key('debt-preview'), strong: true),
      _note(c, tr('Tracks what settling today costs, after ibra\'.')),
    ];
  }

  /// "Read a loan letter": Kira AI+ fills the empty boxes from it.
  Widget _letterRow(DuitfulColors c) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DuitfulButton(
          key: const Key('debt-letter-btn'),
          label: tr('Read a loan letter'),
          look: ButtonLook.ghost,
          onPressed: _letterBusy ? null : _readLetter,
        ),
        if (_letterSay.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _letterSay,
                key: const Key('debt-letter-status'),
                style: DuitfulType.body(c, size: 13.6),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _aiBadge(DuitfulColors c, String k) => Container(
    key: Key('debt-ai-$k'),
    margin: const EdgeInsetsDirectional.only(start: 6, bottom: 4.8),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      color: c.accent3.withValues(alpha: 0.25),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      'AI+',
      style: DuitfulType.label(
        c,
        size: 11,
        weight: FontWeight.w600,
        color: c.ink2,
      ),
    ),
  );

  Widget _kindPills(DuitfulColors c) {
    Widget pill(DebtKind k) {
      final on = _f.kind == k;
      return Expanded(
        child: Semantics(
          inMutuallyExclusiveGroup: true,
          checked: on,
          button: true,
          label: k.label,
          excludeSemantics: true,
          child: Pressable(
            key: Key('debt-kind-${k.name}'),
            onTap: () => _setKind(k),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on
                    ? DuitfulColors.mix(c.brand, 0.14, c.card)
                    : DuitfulColors.tint(c.cardSoft, 0.6),
                borderRadius: DuitfulRadii.mdAll,
                border: Border.all(
                  color: on
                      ? DuitfulColors.tint(c.brand, 0.65)
                      : DuitfulColors.tint(c.border, 0.6),
                  width: on ? 1.2 : hairline,
                ),
              ),
              child: Text(
                k.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DuitfulType.label(
                  c,
                  size: 14,
                  weight: on ? FontWeight.w600 : FontWeight.w500,
                  color: on ? c.text : c.ink2,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        pill(DebtKind.standard),
        const SizedBox(width: 6),
        pill(DebtKind.installment),
        const SizedBox(width: 6),
        pill(DebtKind.islamic),
      ],
    );
  }

  /// Pay-later brands matching the name, as tappable rows (only for pay
  /// later, the one kind whose row shows the brand's colours).
  Widget _brandSuggestions(DuitfulColors c) {
    final typed = _c['name']!.text;
    final hits = brandSearch(typed);
    if (hits.isEmpty ||
        hits.any((b) => b['name'] == typed && b['id'] == _f.brand)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final b in hits)
            ActionChip(
              key: Key('debt-brand-${b['id']}'),
              avatar: CircleAvatar(
                backgroundColor: _hex(b['color'] as String),
                child: Text(
                  brandMonogram(b['name'] as String),
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    color: _hex(b['ink'] as String),
                  ),
                ),
              ),
              label: Text(b['name'] as String),
              onPressed: () => setState(() {
                _c['name']!.text = b['name'] as String;
                _f.brand = b['id'] as String;
              }),
            ),
        ],
      ),
    );
  }

  static Color _hex(String h) =>
      Color(int.parse('ff${h.substring(1)}', radix: 16));

  Widget _note(DuitfulColors c, String text, {Key? key, bool strong = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          key: key,
          style: DuitfulType.label(
            c,
            size: 12.8,
            color: strong ? c.text : null,
            weight: strong ? FontWeight.w500 : FontWeight.w400,
          ),
        ),
      );

  Widget _text(
    String k,
    String label, {
    String? hint,
    bool money = false,
    bool whole = false,
    bool autofocus = false,
    VoidCallback? onChanged,
  }) {
    final c = DuitfulColors.of(context);
    return LabelledField(
      label: label,
      badge: _aiFilled.contains(k) ? _aiBadge(c, k) : null,
      child: TextField(
        key: Key('debt-$k'),
        controller: _c[k],
        focusNode: _focus[k],
        autofocus: autofocus,
        keyboardType: money
            ? const TextInputType.numberWithOptions(decimal: true)
            : whole
            ? TextInputType.number
            : TextInputType.text,
        inputFormatters: whole
            ? [FilteringTextInputFormatter.digitsOnly]
            : money
            ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))]
            : null,
        textCapitalization: money || whole
            ? TextCapitalization.none
            : TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        onChanged: (_) {
          _clear(k);
          if (_aiFilled.remove(k)) setState(() {});
          if (k == 'name') {
            // Typing after a pick drops it, so "Atome" edited to "Atomic"
            // doesn't keep Atome's colours.
            _f.brand = '';
            setState(() {});
          }
          onChanged?.call();
        },
        style: DuitfulType.body(c, size: 15.2),
        decoration: fieldBox(c, hint: hint, error: _errors[k]),
      ),
    );
  }
}
