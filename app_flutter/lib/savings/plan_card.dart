// The Savings tab's Retirement card (#invest-plan-card) and its opt-in row
// (#invest-plan-optin), and the plan sheet ("Your retirement plan"). Every
// figure and line comes from lib/data/retirement.dart.
//
// The web saved each box as it changed and quietly clamped what was out of
// range; the sheet here saves on Done and says what's wrong beside the box.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/retirement.dart';
import '../data/state.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import '../i18n.dart';

class PlanCard extends StatelessWidget {
  const PlanCard({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
  });

  final DuitfulState state;
  final DateTime now;
  final VoidCallback onChanged;

  Json get _st => state.raw;

  Future<void> _editPlan(BuildContext context) async {
    final saved = await showDuitfulSheet<bool>(
      context,
      (_) => PlanSheet(state: state),
    );
    if (saved == true) onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final card = planCard(_st, now);
    if (card == null) {
      return LedgerCard(
        key: const Key('plan-optin'),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      kPlanOptin.title,
                      style: DuitfulType.title(c).copyWith(fontSize: 17),
                    ),
                  ),
                  Text(kPlanOptin.body, style: DuitfulType.label(c)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            DuitfulButton(
              key: const Key('plan-enable'),
              label: kPlanOptin.action,
              look: ButtonLook.ghost,
              onPressed: () async {
                setPlanEnabled(_st, true);
                onChanged();
                // The first time, straight to the questions.
                if (context.mounted) await _editPlan(context);
              },
            ),
          ],
        ),
      );
    }
    final pillColor = card.pillOk ? c.gain : c.warn;
    return LedgerCard(
      key: const Key('plan-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    tr('Retirement'),
                    style: DuitfulType.title(c).copyWith(fontSize: 17),
                  ),
                ),
              ),
              if (card.pill != null)
                Container(
                  key: const Key('plan-pill'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: DuitfulColors.tint(pillColor, 0.14),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    card.pill!,
                    style: DuitfulType.label(
                      c,
                      size: 12.5,
                      weight: FontWeight.w600,
                      color: pillColor,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(tr('Coast number today'), style: DuitfulType.label(c, size: 12)),
          Text(
            card.coast,
            key: const Key('plan-coast'),
            style: DuitfulType.figure(c, size: 26, weight: FontWeight.w600),
          ),
          Text(
            card.coastNote,
            key: const Key('plan-coast-note'),
            style: DuitfulType.label(c, size: 12.5),
          ),
          const SizedBox(height: 10),
          _stat(
            c,
            tr('Target pot'),
            card.target,
            card.targetSub,
            'plan-target',
          ),
          _stat(
            c,
            tr('Current pot'),
            card.current,
            card.currentSub,
            'plan-current',
          ),
          _stat(
            c,
            tr('Projected at retirement'),
            card.projected,
            card.projectedSub,
            'plan-projected',
          ),
          const SizedBox(height: 6),
          Text(
            card.line,
            key: const Key('plan-line'),
            style: DuitfulType.body(c, size: 14),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              DuitfulButton(
                key: const Key('plan-edit'),
                label: tr('Edit plan'),
                onPressed: () => _editPlan(context),
              ),
              const Spacer(),
              TextButton(
                key: const Key('plan-disable'),
                onPressed: () {
                  setPlanEnabled(_st, false);
                  onChanged();
                },
                child: Text(tr('Stop planning')),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            tr(
              "Estimates, in today's money. The return is after inflation, "
              'saving is assumed monthly and unchanging, and the 4% rule is a '
              'rule of thumb, not a guarantee.',
            ),
            key: const Key('plan-foot'),
            style: DuitfulType.label(c, size: 12),
          ),
        ],
      ),
    );
  }

  Widget _stat(
    DuitfulColors c,
    String label,
    String value,
    String sub,
    String key,
  ) => Padding(
    key: Key(key),
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Semantics(
      label: '$label: $value, $sub',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: DuitfulType.body(c, size: 14)),
                Text(sub, style: DuitfulType.label(c, size: 12)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            value,
            style: DuitfulType.figure(c, size: 15, weight: FontWeight.w600),
          ),
        ],
      ),
    ),
  );
}

/// "Your retirement plan": resolves true once saved.
class PlanSheet extends StatefulWidget {
  const PlanSheet({super.key, required this.state});
  final DuitfulState state;

  @override
  State<PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<PlanSheet> {
  Json get _st => widget.state.raw;
  late final InvestPlan _plan = investPlanOf(_st);
  late final PlanDraft _f = PlanDraft.of(_plan);
  late bool _more = planMoreOpen(_plan);
  late bool _include = _f.includeSavings;
  late final _c = {
    'currentAge': TextEditingController(text: _f.currentAge),
    'retireAge': TextEditingController(text: _f.retireAge),
    'targetMonthly': TextEditingController(text: _f.targetMonthly),
    'monthlyContribution': TextEditingController(text: _f.monthlyContribution),
    'realReturn': TextEditingController(text: _f.realReturn),
    'targetPot': TextEditingController(text: _f.targetPot),
  };
  late final _focus = {for (final k in _c.keys) k: FocusNode()};
  Map<String, String> _errors = const {};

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

  void _save() {
    _f
      ..currentAge = _c['currentAge']!.text
      ..retireAge = _c['retireAge']!.text
      ..targetMonthly = _c['targetMonthly']!.text
      ..monthlyContribution = _c['monthlyContribution']!.text
      ..realReturn = _c['realReturn']!.text
      ..targetPot = _c['targetPot']!.text
      ..includeSavings = _include;
    final errors = savePlan(_st, _f);
    if (errors.isEmpty) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _errors = errors;
      if (errors.containsKey('targetPot')) _more = true;
    });
    final first = _c.keys.where(errors.containsKey).firstOrNull;
    if (first != null) _focus[first]!.requestFocus();
  }

  void _clear(String k) {
    if (_errors.containsKey(k)) {
      setState(() => _errors = {..._errors}..remove(k));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cur = widget.state.currency;
    return SheetFrame(
      key: const Key('plan-sheet'),
      title: tr('Your retirement plan'),
      closeKey: const Key('plan-close'),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _box('currentAge', tr('Age now'), whole: true)),
            const SizedBox(width: 10),
            Expanded(child: _box('retireAge', tr('Retire at'), whole: true)),
          ],
        ),
        _box(
          'targetMonthly',
          '${tr('Spend/month then (')}$cur)',
          help: tr('In today\'s money.'),
        ),
        _box('monthlyContribution', '${tr('Saving/month now (')}$cur)'),
        _box(
          'realReturn',
          tr('Real return (%/yr)'),
          signed: true,
          help: tr('After inflation. 4% is a common long-run guess.'),
        ),
        SwitchRow(
          key: const Key('plan-include-savings'),
          label: tr('Count my savings-goal balances towards the pot'),
          value: _include,
          onChanged: (v) => setState(() => _include = v),
        ),
        MoreToggle(
          key: const Key('plan-more'),
          open: _more,
          label: tr('More'),
          onTap: () => setState(() => _more = !_more),
        ),
        if (_more)
          _box(
            'targetPot',
            '${tr('Target pot (')}$cur)',
            help: tr(
              'Leave empty to use the 4% rule: 25 × a year\'s spending.',
            ),
          ),
        const SizedBox(height: 6),
        DuitfulButton(
          key: const Key('plan-done'),
          label: tr('Done'),
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }

  Widget _box(
    String k,
    String label, {
    String? help,
    bool whole = false,
    bool signed = false,
  }) {
    final c = DuitfulColors.of(context);
    return LabelledField(
      label: label,
      child: TextField(
        key: Key('plan-$k'),
        controller: _c[k],
        focusNode: _focus[k],
        keyboardType: TextInputType.numberWithOptions(
          decimal: !whole,
          signed: signed,
        ),
        inputFormatters: [
          FilteringTextInputFormatter.allow(
            RegExp(
              whole
                  ? r'^\d{0,3}'
                  : signed
                  ? r'^[-−]?\d{0,2}(\.\d{0,2})?'
                  : r'^\d{0,9}(\.\d{0,2})?',
            ),
          ),
        ],
        textInputAction: TextInputAction.next,
        onChanged: (_) => _clear(k),
        style: DuitfulType.body(c, size: 15.2),
        decoration: fieldBox(
          c,
          error: _errors[k],
        ).copyWith(helperText: help, helperMaxLines: 2, errorMaxLines: 3),
      ),
    );
  }
}
