// The Savings tab's Zakat card (#zakat-card) and its opt-in row
// (#zakat-optin), and the settings sheet ("Zakat settings"). Every figure
// and line comes from lib/data/zakat.dart. An estimate, not a fatwa.
//
// Better than the web: "Mark zakat paid" shows only while something is due
// and unpaid for this haul, and has Undo; the bar has words for a screen
// reader; the sheet saves on Done and names a figure it can't use, and the
// haul date can't be in the future.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/money_out.dart' show Choice;
import '../data/state.dart';
import '../data/zakat.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import '../i18n.dart';

class ZakatCard extends StatelessWidget {
  const ZakatCard({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    required this.say,
  });

  final DuitfulState state;
  final DateTime now;
  final VoidCallback onChanged;
  final void Function(String text, {SnackBarAction? action}) say;

  Json get _st => state.raw;

  Future<void> _edit(BuildContext context) async {
    final saved = await showDuitfulSheet<bool>(
      context,
      (_) => ZakatSheet(state: state, now: now),
    );
    if (saved == true) onChanged();
  }

  void _pay() {
    final paid = markZakatPaid(_st, now, uid);
    if (paid == null) return;
    onChanged();
    say(
      paid.toast,
      action: SnackBarAction(
        label: tr('Undo'),
        onPressed: () {
          paid.undo(_st);
          onChanged();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final card = zakatCard(_st, now);
    if (card == null) {
      return LedgerCard(
        key: const Key('zakat-optin'),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      kZakatOptin.title,
                      style: DuitfulType.title(c).copyWith(fontSize: 17),
                    ),
                  ),
                  Text(kZakatOptin.body, style: DuitfulType.label(c)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            DuitfulButton(
              key: const Key('zakat-enable'),
              label: kZakatOptin.action,
              look: ButtonLook.ghost,
              onPressed: () async {
                setZakatEnabled(_st, true);
                onChanged();
                // No nisab yet: straight to the settings.
                if (zakatNeedsSettings(_st) && context.mounted) {
                  await _edit(context);
                }
              },
            ),
          ],
        ),
      );
    }
    final tone = switch (card.pillTone) {
      'due' => c.warn,
      'below' => c.gain,
      _ => c.muted,
    };
    return LedgerCard(
      key: const Key('zakat-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    tr('Zakat on wealth'),
                    style: DuitfulType.title(c).copyWith(fontSize: 17),
                  ),
                ),
              ),
              Container(
                key: const Key('zakat-pill'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: DuitfulColors.tint(tone, 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  card.pill,
                  style: DuitfulType.label(
                    c,
                    size: 12.5,
                    weight: FontWeight.w600,
                    color: tone,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(tr('Zakat due (2.5%)'), style: DuitfulType.label(c, size: 12)),
          Text(
            card.due,
            key: const Key('zakat-due'),
            style: DuitfulType.figure(c, size: 26, weight: FontWeight.w600),
          ),
          Text(
            card.note,
            key: const Key('zakat-note'),
            style: DuitfulType.label(c, size: 12.5),
          ),
          const SizedBox(height: 10),
          Semantics(
            key: const Key('zakat-bar'),
            container: true,
            label: tr('Towards nisab'),
            value: '${(card.fill * 100).round()}%',
            excludeSemantics: true,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: card.fill,
                minHeight: 8,
                backgroundColor: DuitfulColors.tint(c.muted, 0.18),
                color: card.pillTone == 'due' ? c.warn : c.gain,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            card.nisabLine,
            key: const Key('zakat-nisab-line'),
            style: DuitfulType.label(c, size: 12.5),
          ),
          const SizedBox(height: 6),
          for (final (label, amount) in card.breakdown)
            _row(c, label, amount, false),
          _row(c, tr('Zakatable wealth'), card.total, true),
          const SizedBox(height: 6),
          Text(
            card.haulLine,
            key: const Key('zakat-haul-line'),
            style: DuitfulType.label(c, size: 12.5),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (card.canPay) ...[
                DuitfulButton(
                  key: const Key('zakat-paid'),
                  label: tr('Mark zakat paid'),
                  onPressed: _pay,
                ),
                const SizedBox(width: 8),
              ],
              DuitfulButton(
                key: const Key('zakat-edit'),
                label: tr('Edit'),
                look: card.canPay ? ButtonLook.ghost : ButtonLook.primary,
                onPressed: () => _edit(context),
              ),
            ],
          ),
          if (card.history.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final (i, (label, amount)) in card.history.indexed)
              Padding(
                key: Key('zakat-history-$i'),
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(label, style: DuitfulType.body(c, size: 14)),
                    ),
                    Text(
                      amount,
                      style: DuitfulType.figure(
                        c,
                        size: 14,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 8),
          Text(
            tr(
              'An estimate, not a fatwa. Zakat rules vary by state and by '
              'asset type; confirm the final figure with your state zakat '
              'authority before paying. Nisab weights are fixed by fiqh; only '
              'the metal price changes.',
            ),
            key: const Key('zakat-foot'),
            style: DuitfulType.label(c, size: 12),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('zakat-disable'),
              onPressed: () {
                setZakatEnabled(_st, false);
                onChanged();
              },
              child: Text(tr('Stop tracking')),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(DuitfulColors c, String label, String amount, bool total) =>
      Padding(
        key: Key('zakat-row-$label'),
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: DuitfulType.body(c, size: 14).copyWith(
                  fontWeight: total ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            Text(
              amount,
              style: DuitfulType.figure(
                c,
                size: 14,
                weight: total ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      );
}

/// "Zakat settings": resolves true once saved.
class ZakatSheet extends StatefulWidget {
  const ZakatSheet({super.key, required this.state, required this.now});
  final DuitfulState state;
  final DateTime now;

  @override
  State<ZakatSheet> createState() => _ZakatSheetState();
}

class _ZakatSheetState extends State<ZakatSheet> {
  Json get _st => widget.state.raw;
  late final ZakatDraft _f = ZakatDraft.of(_st);
  late String _basis = _f.basis;
  late String _haul = _f.haulStart;
  late bool _include = _f.includeSavings;
  late final _c = {
    'goldPrice': TextEditingController(text: _f.goldPrice),
    'silverPrice': TextEditingController(text: _f.silverPrice),
    'customNisab': TextEditingController(text: _f.customNisab),
    'otherAssets': TextEditingController(text: _f.otherAssets),
    'deductibles': TextEditingController(text: _f.deductibles),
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
      ..basis = _basis
      ..goldPrice = _c['goldPrice']!.text
      ..silverPrice = _c['silverPrice']!.text
      ..customNisab = _c['customNisab']!.text
      ..haulStart = _haul
      ..otherAssets = _c['otherAssets']!.text
      ..deductibles = _c['deductibles']!.text
      ..includeSavings = _include;
    final errors = saveZakatSettings(_st, _f, widget.now);
    if (errors.isEmpty) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _errors = errors);
    final first = _c.keys.where(errors.containsKey).firstOrNull;
    if (first != null) _focus[first]!.requestFocus();
  }

  void _clear(String k) {
    if (_errors.containsKey(k)) {
      setState(() => _errors = {..._errors}..remove(k));
    }
  }

  Future<void> _pickHaul() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_haul) ?? widget.now,
      firstDate: DateTime(2000),
      // The day it reached nisab: today at the latest.
      lastDate: widget.now,
    );
    if (picked != null) {
      setState(() => _haul = dayIso(picked));
      _clear('haulStart');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final cur = widget.state.currency;
    final priceHelp = tr(
      'Today\'s price: your state zakat office (LZS, PPZ-MAIWP, LZNK…).',
    );
    return SheetFrame(
      key: const Key('zakat-sheet'),
      title: tr('Zakat settings'),
      closeKey: const Key('zakat-close'),
      children: [
        LabelledField(
          label: tr('Nisab basis'),
          child: ChoiceField(
            key: const Key('zakat-basis'),
            value: _basis,
            options: [
              Choice('gold', tr('Gold — 85 g')),
              Choice('silver', tr('Silver — 595 g')),
              Choice(
                'custom',
                tr('Custom amount (from your state zakat authority)'),
              ),
            ],
            onChanged: (v) => setState(() {
              _basis = v;
              _errors = {..._errors}
                ..remove('goldPrice')
                ..remove('silverPrice')
                ..remove('customNisab');
            }),
          ),
        ),
        switch (_basis) {
          'silver' => _box(
            'silverPrice',
            '${tr('Silver price (')}$cur${tr('/gram)')}',
            help: priceHelp,
          ),
          'custom' => _box('customNisab', '${tr('Nisab (')}$cur)'),
          _ => _box(
            'goldPrice',
            '${tr('Gold price (')}$cur${tr('/gram)')}',
            help: priceHelp,
          ),
        },
        LabelledField(
          label: tr('Haul started'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: PickerField(
                      key: const Key('zakat-haul'),
                      label: tr('Haul started'),
                      text: _haul.isEmpty ? tr('Not set') : zakatIsoDay(_haul),
                      onTap: _pickHaul,
                    ),
                  ),
                  if (_haul.isNotEmpty)
                    TextButton(
                      key: const Key('zakat-haul-clear'),
                      onPressed: () => setState(() => _haul = ''),
                      child: Text(tr('Clear')),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, left: 4),
                child: Text(
                  _errors['haulStart'] ??
                      tr('The day your wealth first reached nisab.'),
                  key: const Key('zakat-haul-help'),
                  style: DuitfulType.label(
                    c,
                    size: 12,
                    color: _errors.containsKey('haulStart') ? c.danger : null,
                  ),
                ),
              ),
            ],
          ),
        ),
        _box(
          'otherAssets',
          '${tr('Other zakatable wealth (')}$cur)',
          help: tr(
            'Cash in hand, gold, property held for trade. Not savings goals or holdings.',
          ),
        ),
        _box(
          'deductibles',
          '${tr('Deduct immediate debts (')}$cur)',
          help: tr('Debts due now, not the whole loan.'),
        ),
        SwitchRow(
          key: const Key('zakat-include-savings'),
          label: tr('Count my savings-goal balances as zakatable'),
          value: _include,
          onChanged: (v) => setState(() => _include = v),
        ),
        const SizedBox(height: 6),
        DuitfulButton(
          key: const Key('zakat-done'),
          label: tr('Done'),
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }

  Widget _box(String k, String label, {String? help}) {
    final c = DuitfulColors.of(context);
    return LabelledField(
      label: label,
      child: TextField(
        key: Key('zakat-$k'),
        controller: _c[k],
        focusNode: _focus[k],
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'^\d{0,9}(\.\d{0,2})?')),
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
