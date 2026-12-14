// #fund-dialog: an EPF / ASB / Tabung Haji statement read with Kira AI+ →
// fund, balance as at, dividend → an investment holding or a savings goal.
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/investments.dart' show investFreeCount, investmentValue;
import '../data/js.dart';
import '../data/money_out.dart' show Choice;
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../haptics.dart';
import '../i18n.dart';
import '../money.dart' show formatRm;
import '../pro/ai_cloud.dart' show aiCloudAllowed;
import '../pro/ai_cloud_ui.dart' show aiCloudRun;
import '../pro/ai_plus.dart' show AiPlusApi;
import '../pro/ai_plus_sheet.dart' show aiHub;
import '../pro/paywall_sheet.dart' show GateNote;
import '../pro/pro.dart' show PaywallFeature;
import '../statement/doc_text.dart';
import '../statement/statement_sheet.dart' show stmtFilePicker, StmtPicked;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'fund_read.dart';

/// Resolves with the toast to show, or null when nothing was saved.
Future<String?> showFundSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required VoidCallback save,
  AiPlusApi? api,
}) => showDuitfulSheet<String>(
  context,
  (_) => FundSheet(state: state, now: now, save: save, api: api),
);

class FundSheet extends StatefulWidget {
  const FundSheet({
    super.key,
    required this.state,
    required this.now,
    required this.save,
    this.api,
  });

  final DuitfulState state;
  final DateTime now;
  final VoidCallback save;
  final AiPlusApi? api;

  @override
  State<FundSheet> createState() => _FundSheetState();
}

class _FundSheetState extends State<FundSheet> {
  final _balance = TextEditingController();
  final _dividend = TextEditingController();
  bool _busy = false;
  String _say = '';
  Json? _res;
  String _fund = 'other';
  String _date = '';
  bool _toGoal = false;
  String _holding = '';
  String _goal = '';
  String? _gate;

  Json get _st => widget.state.raw;
  AiPlusApi? get _api => widget.api ?? aiHub?.api;
  bool get _pro => isPro(_st, widget.now.millisecondsSinceEpoch);
  List<Json> get _goals => [
    if (_st['savings'] is List)
      for (final g in _st['savings'] as List)
        if (g is Map<String, dynamic>) g,
  ];

  @override
  void dispose() {
    _balance.dispose();
    _dividend.dispose();
    super.dispose();
  }

  void _status(String s) {
    if (mounted) setState(() => _say = s);
  }

  Future<void> _choose() async {
    if (_busy) return;
    final files = await stmtFilePicker();
    if (!mounted || files.isEmpty) return;
    setState(() => _busy = true);
    try {
      await _read(files);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _read(List<StmtPicked> files) async {
    final api = _api;
    final fail = tr("Kira AI+ couldn't read this one. Nothing was saved.");
    if (api == null ||
        !aiCloudAllowed(_st, widget.now.millisecondsSinceEpoch)) {
      return _status(fail);
    }
    String text;
    try {
      text = await docReadText(files, _status);
    } on DocReadFailed catch (e) {
      return _status(e.message);
    }
    if (!mounted) return;
    _status(tr('Reading with Kira AI+…'));
    final out = await aiCloudRun(
      context,
      state: widget.state,
      api: api,
      task: 'fund-read',
      input: {'text': text},
      now: widget.now,
      save: widget.save,
      check: fundReadCheck,
    );
    if (!mounted) return;
    final res = out.result;
    if (res == null) return _status(fail);
    setState(() {
      _res = res;
      _fund = kFundAccount.containsKey(res['fund'])
          ? '${res['fund']}'
          : 'other';
      _balance.text = res['balance'] is num
          ? (res['balance'] as num).toStringAsFixed(2)
          : '';
      _dividend.text = res['dividend'] is num
          ? (res['dividend'] as num).toStringAsFixed(2)
          : '';
      _date = jsString(res['asOf']);
      _holding = fundHoldingFor(_st, _fund);
      _goal = _goals.isEmpty ? '' : jsString(_goals.first['id']);
      _toGoal = false;
      _say = '';
    });
  }

  Future<void> _pickDate() async {
    final cur = DateTime.tryParse(_date) ?? widget.now;
    final picked = await showDatePicker(
      context: context,
      initialDate: cur.isAfter(widget.now) ? widget.now : cur,
      firstDate: DateTime(2000),
      lastDate: widget.now,
    );
    if (picked != null) setState(() => _date = dayIso(picked));
  }

  void _save() {
    final r = fundSave(
      _st,
      fund: _fund,
      balanceText: _balance.text,
      date: _date,
      dividendText: _toGoal ? '' : _dividend.text,
      holdingId: _holding,
      goalId: _toGoal ? _goal : null,
      pro: _pro,
      now: widget.now,
    );
    switch (r) {
      case FundSaved(:final toast):
        Haptics.light();
        widget.save();
        Navigator.of(context).pop(toast);
      case FundGated(:final reason):
        setState(() => _gate = reason);
      case FundRefused(:final reason):
        setState(() => _say = reason);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final status = _say.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _say,
                key: const Key('fund-status'),
                style: DuitfulType.body(c, size: 13.6),
              ),
            ),
          );
    return SheetFrame(
      key: const Key('fund-sheet'),
      title: tr('EPF, ASB or Tabung Haji statement'),
      closeKey: const Key('fund-close'),
      children: _res == null
          ? [
              Text(
                tr(
                  'An annual statement or dividend notice. Read on your phone first; only its text, with your IC, member and account numbers removed, goes to Kira AI+. Your name is never read back.',
                ),
                style: DuitfulType.body(c, size: 14).copyWith(color: c.ink2),
              ),
              const SizedBox(height: 12),
              DuitfulButton(
                key: const Key('fund-choose'),
                label: tr('Choose PDF or photos'),
                onPressed: _busy ? null : _choose,
              ),
              status,
            ]
          : _review(c, status),
    );
  }

  List<Widget> _review(DuitfulColors c, Widget status) {
    final extra = fundExtraLine(_res!);
    final goals = _goals;
    final free = _toGoal || _holding.isNotEmpty
        ? null
        : investFreeCount(_st, pro: _pro);
    String money(Object? x) => formatRm((jsNumber(x) * 100).round());
    Widget dest(bool goal, String label) => Expanded(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: _toGoal == goal,
        child: ChoiceChip(
          key: Key('fund-dest-${goal ? 'goal' : 'holding'}'),
          selected: _toGoal == goal,
          showCheckmark: false,
          onSelected: goal && goals.isEmpty
              ? null
              : (_) => setState(() {
                  _toGoal = goal;
                  _gate = null;
                }),
          label: SizedBox(
            width: double.infinity,
            child: Text(label, textAlign: TextAlign.center),
          ),
        ),
      ),
    );
    TextField box(Key key, TextEditingController ctl) => TextField(
      key: key,
      controller: ctl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: fieldBox(c, hint: '0.00'),
      style: DuitfulType.figure(c, size: 16),
    );
    return [
      LabelledField(
        label: tr('Fund'),
        child: ChoiceField(
          key: const Key('fund-kind'),
          value: _fund,
          options: [
            const Choice('EPF', 'EPF'),
            const Choice('ASB', 'ASB'),
            Choice('TH', tr('Tabung Haji')),
            Choice('other', tr('Other')),
          ],
          onChanged: (v) => setState(() => _fund = v),
        ),
      ),
      LabelledField(
        label: tr('Balance'),
        child: box(const Key('fund-balance'), _balance),
      ),
      PickerField(
        label: tr('As at'),
        text: _date.isEmpty ? dayIso(widget.now) : _date,
        onTap: _pickDate,
      ),
      if (extra.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            extra,
            key: const Key('fund-extra'),
            style: DuitfulType.label(c, size: 13, color: c.ink2),
          ),
        ),
      const SizedBox(height: 12),
      Row(
        children: [
          dest(false, tr('Investment')),
          const SizedBox(width: 8),
          dest(true, tr('Savings goal')),
        ],
      ),
      const SizedBox(height: 10),
      if (!_toGoal) ...[
        LabelledField(
          label: tr('Holding'),
          child: ChoiceField(
            key: const Key('fund-holding'),
            value: _holding,
            options: [
              for (final h in fundHoldings(_st))
                Choice(
                  jsString(h['id']),
                  '${jsString(h['name'])} · ${money(investmentValue(h))}',
                ),
              Choice('', tr('New holding')),
            ],
            onChanged: (v) => setState(() {
              _holding = v;
              _gate = null;
            }),
          ),
        ),
        LabelledField(
          label: tr('Dividend credited'),
          child: box(const Key('fund-dividend'), _dividend),
        ),
      ] else
        LabelledField(
          label: tr('Goal'),
          child: ChoiceField(
            key: const Key('fund-goal'),
            value: _goal,
            options: [
              for (final g in goals)
                Choice(
                  jsString(g['id']),
                  '${jsString(g['name'])} · ${money(g['current'])}',
                ),
            ],
            onChanged: (v) => setState(() => _goal = v),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          'AI+ · ${tr("Read by Kira AI+. The balance already includes the dividend, so it isn't added twice. Check it against your statement before you save.")}',
          style: DuitfulType.label(c, size: 13, color: c.ink2),
        ),
      ),
      if (free != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            free,
            key: const Key('fund-free'),
            style: DuitfulType.label(c, size: 13, color: c.ink2),
          ),
        ),
      if (_gate != null)
        GateNote(
          text: _gate!,
          textKey: const Key('fund-gate'),
          feature: PaywallFeature.investments,
        ),
      DuitfulButton(
        key: const Key('fund-save'),
        label: tr('Save'),
        onPressed: _save,
      ),
      status,
    ];
  }
}
