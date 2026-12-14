/// The Tax page's sheets (app/tax.js): a claim (#tax-claim-dialog), the
/// review that walks undecided spending (#tax-review-dialog), Your details
/// in three steps (#tax-numbers-dialog) and your own country's rules
/// (#tax-rules-dialog). Figures and words come from tax_view.dart.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/js.dart';
import '../data/money_out.dart' show Choice, kMaxAmount;
import '../data/state.dart' hide Json;
import '../dates.dart';
import '../i18n.dart';
import '../money.dart';
import '../data/glance.dart' show toSen;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'tax_rules.dart';
import 'tax_vault.dart';
import 'tax_view.dart';
import 'ea_sheet.dart' show openEaSheet;

String _rm(double x) => formatRm(toSen(x));

List<Choice> _reliefChoices(TaxRules rules, int year) => [
  for (final r in rules.reliefsFor(year)) Choice(r.id, r.label),
];

List<Choice> _subChoices(TaxRelief? r) => [
  Choice('', tr('General / other')),
  for (final x in r?.subs ?? const <TaxSub>[])
    Choice(x.id, '${x.label} (${tr('up to {a}', {'a': _rm(x.cap)})})'),
];

Widget _hint(DuitfulColors c, String text, {Key? key}) => Padding(
  padding: const EdgeInsets.only(top: 6, bottom: 4),
  child: Text(text, key: key, style: DuitfulType.label(c, size: 12.5)),
);

/* ---------- a claim ---------- */

/// Adds or edits a claim. Resolves the toast to show, or null.
Future<String?> showTaxClaimSheet(
  BuildContext context, {
  required DuitfulState state,
  required TaxRules rules,
  required DateTime now,
  String? claimId,
  String? entryId,
  String? relief,
}) => showDuitfulSheet<String>(
  context,
  (_) => TaxClaimSheet(
    state: state,
    rules: rules,
    now: now,
    claimId: claimId,
    entryId: entryId,
    relief: relief,
  ),
);

class TaxClaimSheet extends StatefulWidget {
  const TaxClaimSheet({
    super.key,
    required this.state,
    required this.rules,
    required this.now,
    this.claimId,
    this.entryId,
    this.relief,
  });
  final DuitfulState state;
  final TaxRules rules;
  final DateTime now;
  final String? claimId, entryId, relief;

  @override
  State<TaxClaimSheet> createState() => _TaxClaimSheetState();
}

class _TaxClaimSheetState extends State<TaxClaimSheet> {
  Json get _st => widget.state.raw;
  TaxRules get _rules => widget.rules;
  late final Json? _existing = widget.claimId == null
      ? null
      : (taxStateMut(_st)['claims'] as List)
            .whereType<Map>()
            .where((c) => c['id'] == widget.claimId)
            .firstOrNull
            ?.cast<String, dynamic>();
  late final Json? _entry = widget.entryId == null
      ? null
      : (_st['dailyExpenses'] is List ? _st['dailyExpenses'] as List : const [])
            .whereType<Map>()
            .where((e) => e['id'] == widget.entryId)
            .firstOrNull
            ?.cast<String, dynamic>();
  late final _amount = TextEditingController(
    text: _existing != null
        ? jsNumStr(jsNumber(_existing['amount']))
        : _entry != null
        ? jsNumber(_entry['amount']).toStringAsFixed(2)
        : '',
  );
  late final _note = TextEditingController(
    text: jsString(
      _existing?['note'] ??
          (jsTruthy(_entry?['note'])
              ? (_entry?['note'])
              : _entry?['category']) ??
          '',
    ),
  );
  final _amountFocus = FocusNode();
  late String _date = jsString(
    _existing?['date'] ?? _entry?['date'] ?? dayIso(widget.now),
  );
  late String _relief;
  late String _sub;
  String? _error;

  bool get _vault => _rules.mode == 'vault_only';
  int get _year => _rules.dateToYear(_date, taxYearOf(_rules, _st, widget.now));

  @override
  void initState() {
    super.initState();
    final y = _year;
    final suggested = _entry == null
        ? null
        : _rules.suggestRelief(
            _entry['category'] ?? '',
            _entry['note'] ?? '',
            y,
          );
    _relief = jsString(
      _existing?['relief'] ??
          widget.relief ??
          suggested ??
          (_vault ? 'vault_other' : 'lifestyle'),
    );
    _sub = _existing != null
        ? jsString(_existing['sub'])
        : (_entry != null
              ? _rules.suggestSub(
                  _relief,
                  _entry['category'] ?? '',
                  _entry['note'] ?? '',
                  y,
                )
              : '');
    _fixRelief();
  }

  void _fixRelief() {
    final list = _rules.reliefsFor(_year);
    if (list.isEmpty) return;
    if (!list.any((r) => r.id == _relief)) _relief = list.first.id;
    final r = _rules.reliefFor(_year, _relief);
    if (!(r?.subs.any((x) => x.id == _sub) ?? false)) _sub = '';
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date) ?? widget.now,
      firstDate: DateTime(2000),
      lastDate: DateTime(widget.now.year + 1, 12, 31),
    );
    if (picked != null) {
      setState(() {
        _date = dayIso(picked);
        _fixRelief();
      });
    }
  }

  void _save() {
    final amount = double.tryParse(_amount.text.trim()) ?? double.nan;
    if (!amount.isFinite || amount <= 0 || amount > kMaxAmount) {
      setState(() => _error = tr('Enter an amount'));
      _amountFocus.requestFocus();
      return;
    }
    final year = _year;
    final before = _vault ? null : taxSummary(_rules, _st, year);
    final entryId = jsString(_existing?['entryId'] ?? _entry?['id'] ?? '');
    final alive =
        entryId.isNotEmpty &&
        (_st['dailyExpenses'] is List ? _st['dailyExpenses'] as List : const [])
            .any((e) => e is Map && e['id'] == entryId);
    final claim = taxClaimRecord(
      _rules,
      id: jsString(_existing?['id'] ?? uid()),
      entryId: alive ? entryId : '',
      relief: _relief,
      sub: _sub,
      amount: amount,
      date: _date,
      note: _note.text.trim(),
      receiptId: jsString(_existing?['receiptId'] ?? ''),
      docIds: [
        for (final d in (_existing?['docIds'] as List?) ?? const []) '$d',
      ],
    );
    if (claim == null) return;
    taxPutClaim(_st, claim);
    final after = _vault ? null : taxSummary(_rules, _st, year);
    // The vault keeps receipts without bands: its toast needs no estimate.
    final none = before ?? after ?? _rules.estimate(TaxInput(year: year));
    Navigator.of(context)
        .pop(taxClaimToast(_rules, claim, before ?? none, after ?? none));
  }

  Future<void> _delete() async {
    final ok = await duitfulConfirm(
      context,
      tr('Delete this claim?'),
      ok: tr('Delete'),
      danger: true,
    );
    if (!ok || !mounted) return;
    taxDeleteClaim(_st, jsString(_existing!['id']));
    Navigator.of(context).pop(tr('Claim deleted'));
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final year = _year;
    final r = _rules.reliefFor(year, _relief);
    final info = r?.info ?? const {};
    final items = info['claimable_items'] is List
        ? info['claimable_items'] as List
        : const [];
    return SheetFrame(
      key: const Key('tax-claim-sheet'),
      title: _vault
          ? (_existing != null ? tr('Edit tax receipt') : tr('Add tax receipt'))
          : (_existing != null
                ? tr('Edit claim')
                : (_entry != null
                      ? tr('Claim as tax relief')
                      : tr('Add a tax claim'))),
      closeKey: const Key('tax-claim-close'),
      children: [
        AmountField(
          fieldKey: const Key('tax-claim-amount'),
          controller: _amount,
          focusNode: _amountFocus,
          currency: widget.state.currency,
          error: _error,
          autofocus: _existing == null && _entry == null,
          onChanged: () => setState(() => _error = null),
        ),
        const SizedBox(height: 10),
        LabelledField(
          label: tr('Date'),
          child: PickerField(
            key: const Key('tax-claim-date'),
            label: tr('Date'),
            text: dayMonthYear(DateTime.tryParse(_date) ?? widget.now),
            onTap: _pickDate,
          ),
        ),
        const SizedBox(height: 10),
        LabelledField(
          label: _vault ? tr('Category') : tr('Relief'),
          child: ChoiceField(
            key: ValueKey('tax-claim-relief-$year'),
            value: _relief,
            options: _reliefChoices(_rules, year),
            onChanged: (v) => setState(() {
              _relief = v;
              _sub = '';
            }),
          ),
        ),
        if (r != null && r.subs.isNotEmpty) ...[
          const SizedBox(height: 10),
          LabelledField(
            label: tr('Which part'),
            child: ChoiceField(
              key: ValueKey('tax-claim-sub-$_relief'),
              value: _sub,
              options: _subChoices(r),
              onChanged: (v) => setState(() => _sub = v),
            ),
          ),
        ],
        _hint(
          c,
          taxClaimHint(
            _rules,
            _st,
            year,
            _relief,
            _sub,
            jsString(_existing?['id']),
          ),
          key: const Key('tax-claim-hint'),
        ),
        const SizedBox(height: 6),
        LabelledField(
          label: tr('Note'),
          child: TextField(
            key: const Key('tax-claim-note'),
            controller: _note,
            maxLength: 120,
            decoration: fieldBox(c, hint: tr('Optional')),
            style: DuitfulType.body(c, size: 15.2),
          ),
        ),
        if (!_vault &&
            (items.isNotEmpty || jsTruthy(info['required_documentation'])))
          Material(
            type: MaterialType.transparency,
            child: Theme(
              data: Theme.of(context)
                  .copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                key: const Key('tax-claim-info'),
                tilePadding: EdgeInsets.zero,
                title: Text(
                  tr('What counts'),
                  style: DuitfulType.body(c, size: 14.5),
                ),
                children: [
                  for (final x in items)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '• ${tr(jsString(x))}',
                        style: DuitfulType.label(c, size: 12.5),
                      ),
                    ),
                  if (jsTruthy(info['eligibility_criteria']))
                    _hint(c, tr(jsString(info['eligibility_criteria']))),
                  if (jsTruthy(info['required_documentation']))
                    _hint(
                      c,
                      tr('Keep: {docs}', {
                        'docs': tr(jsString(info['required_documentation'])),
                      }),
                    ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            if (_existing != null)
              DuitfulButton(
                key: const Key('tax-claim-delete'),
                label: tr('Delete'),
                look: ButtonLook.danger,
                onPressed: _delete,
              ),
            const Spacer(),
            DuitfulButton(
              key: const Key('tax-claim-save'),
              label: _existing != null || _vault ? tr('Save') : tr('Claim'),
              onPressed: _save,
            ),
          ],
        ),
      ],
    );
  }
}

/* ---------- the review ---------- */

/// One thing to decide: a spend ({kind: entry, entryId, relief, year}) or a
/// claim without its receipt ({kind: claim, claimId, year}).
typedef TaxReviewItem = Json;

/// Walks [items]; resolves the toast ("2 claims added · saves about …").
Future<String?> showTaxReviewSheet(
  BuildContext context, {
  required DuitfulState state,
  required TaxRules rules,
  required DateTime now,
  required List<TaxReviewItem> items,
  required String source,
  required int year,
  bool aiOn = false,
  VoidCallback? onChanged,
}) => showDuitfulSheet<String>(
  context,
  (_) => TaxReviewSheet(
    state: state,
    rules: rules,
    now: now,
    items: items,
    source: source,
    year: year,
    aiOn: aiOn,
    onChanged: onChanged,
  ),
);

class TaxReviewSheet extends StatefulWidget {
  const TaxReviewSheet({
    super.key,
    required this.state,
    required this.rules,
    required this.now,
    required this.items,
    required this.source,
    required this.year,
    this.aiOn = false,
    this.onChanged,
  });
  final DuitfulState state;
  final TaxRules rules;
  final DateTime now;
  final List<TaxReviewItem> items;
  final String source;
  final int year;
  final bool aiOn;
  final VoidCallback? onChanged;

  @override
  State<TaxReviewSheet> createState() => _TaxReviewSheetState();
}

class _TaxReviewSheetState extends State<TaxReviewSheet> {
  Json get _st => widget.state.raw;
  TaxRules get _rules => widget.rules;
  int _i = -1;
  String _step = '';
  String _relief = '';
  String _sub = '';
  String _claimId = '';
  bool _just = false;
  double _gained = 0;
  int _claimed = 0;
  late final double _savedBefore = _rules.vaultOnly
      ? 0
      : taxSummary(_rules, _st, widget.year).savedByClaims;

  List _expenses() =>
      _st['dailyExpenses'] is List ? _st['dailyExpenses'] as List : const [];
  Json? _entry(Object? id) => _expenses()
      .whereType<Map>()
      .where((e) => e['id'] == id)
      .firstOrNull
      ?.cast<String, dynamic>();
  Json? _claim(Object? id) => (taxStateMut(_st)['claims'] as List)
      .whereType<Map>()
      .where((c) => c['id'] == id)
      .firstOrNull
      ?.cast<String, dynamic>();

  @override
  void initState() {
    super.initState();
    _go(0);
  }

  /// Steps past items that disappeared or were decided meanwhile.
  void _go(int i) {
    var at = i;
    final t = taxStateMut(_st);
    while (at < widget.items.length) {
      final it = widget.items[at];
      if (it['kind'] == 'entry') {
        final e = _entry(it['entryId']);
        final decided =
            (t['claims'] as List).any(
              (c) => c is Map && c['entryId'] == it['entryId'],
            ) ||
            (t['skipped'] as List).contains(it['entryId']);
        if (e != null && !decided) {
          _step = 'ask';
          final year = _rules.dateToYear(e['date'], widget.year);
          final list = _rules.reliefsFor(year);
          _relief = list.any((r) => r.id == it['relief'])
              ? jsString(it['relief'])
              : (list.isNotEmpty ? list.first.id : '');
          _sub = _rules.suggestSub(
            _relief,
            e['category'] ?? '',
            e['note'] ?? '',
            year,
          );
          _just = false;
          break;
        }
      } else if (_claim(it['claimId']) != null) {
        _step = 'docs';
        _claimId = jsString(it['claimId']);
        _just = false;
        break;
      }
      at++;
    }
    _i = at;
    if (at >= widget.items.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
    }
  }

  void _finish() {
    if (!mounted) return;
    String? msg;
    if (_claimed > 0) {
      final gained = _rules.vaultOnly
          ? 0.0
          : jsRound(
                  (taxSummary(_rules, _st, widget.year).savedByClaims -
                          _savedBefore) *
                      100,
                ) /
                100;
      msg =
          '${trn(_claimed, '{n} claim added', '{n} claims added')}'
          '${gained > 0 ? ' · ${tr('saves about {a} tax', {'a': _rm(gained)})}' : ''}';
    }
    Navigator.of(context).pop(msg);
  }

  void _yes() {
    final it = widget.items[_i];
    final e = _entry(it['entryId']);
    if (e == null) return setState(() => _go(_i + 1));
    final year = _rules.dateToYear(e['date'], widget.year);
    final before = taxSummary(_rules, _st, year).savedByClaims;
    final claim = taxClaimRecord(
      _rules,
      id: uid(),
      entryId: jsString(e['id']),
      relief: _relief,
      sub: _sub,
      amount: jsNumber(e['amount']),
      date: jsString(e['date']),
      note: jsString(jsTruthy(e['note']) ? e['note'] : (e['category'] ?? '')),
    );
    if (claim == null) return setState(() => _go(_i + 1));
    taxPutClaim(_st, claim);
    widget.onChanged?.call();
    setState(() {
      _claimed++;
      _claimId = claim['id'] as String;
      _just = true;
      _gained =
          jsRound(
            (taxSummary(_rules, _st, year).savedByClaims - before) * 100,
          ) /
          100;
      _step = 'docs';
    });
  }

  void _no() {
    taxSkip(_st, jsString(widget.items[_i]['entryId']));
    widget.onChanged?.call();
    setState(() => _go(_i + 1));
  }

  String _sourceLabel(int year) {
    final ya = _rules.yearLabel(year);
    return switch (widget.source) {
      'delta' => tr('New spending'),
      'first' => tr('Your {ya} so far', {'ya': ya}),
      'nov' => tr('November check · {ya}', {'ya': ya}),
      'final' => tr('Before {filing} · {ya}', {
        'filing': taxFilingName(_rules),
        'ya': ya,
      }),
      _ => tr('Review {ya}', {'ya': ya}),
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    if (_i < 0 || _i >= widget.items.length) return const SizedBox.shrink();
    final it = widget.items[_i];
    final n = widget.items.length;
    final itYear = (it['year'] as int?) ?? widget.year;
    final eyebrow = n > 1
        ? '${tr('{i} of {n}', {'i': _i + 1, 'n': n})} · ${_sourceLabel(itYear)}'
        : _sourceLabel(itYear);

    Widget what(String title, String meta, double amount) => Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                key: const Key('tax-review-what'),
                style: DuitfulType.body(c, size: 16),
              ),
              Text(meta, style: DuitfulType.label(c, size: 12.5)),
            ],
          ),
        ),
        Text(
          _rm(amount),
          style: DuitfulType.figure(c, size: 17, weight: FontWeight.w600),
        ),
      ],
    );

    final List<Widget> body;
    String title;
    if (_step == 'ask') {
      final e = _entry(it['entryId'])!;
      final year = _rules.dateToYear(e['date'], widget.year);
      final s = taxSummary(_rules, _st, year);
      final r = _rules.reliefFor(year, _relief);
      final aiTag =
          widget.aiOn &&
          _rules.suggestRelief(e['category'] ?? '', e['note'] ?? '', year) ==
              null &&
          taxAiRelief(_rules, _st, e, year, aiOn: true) == _relief;
      title = tr('Claim this for {ya}?', {'ya': _rules.yearLabel(year)});
      final note = jsString(e['note']), cat = jsString(e['category']);
      body = [
        what(
          note.isNotEmpty ? note : (cat.isNotEmpty ? cat : tr('Spending')),
          '${taxDay(e['date'])}${note.isNotEmpty && cat.isNotEmpty ? ' · $cat' : ''}',
          jsNumber(e['amount']),
        ),
        const SizedBox(height: 12),
        LabelledField(
          label: tr('Relief'),
          child: ChoiceField(
            key: ValueKey('tax-review-relief-$_i'),
            value: _relief,
            options: _reliefChoices(_rules, year),
            onChanged: (v) => setState(() {
              _relief = v;
              _sub = _rules.suggestSub(
                v,
                e['category'] ?? '',
                e['note'] ?? '',
                year,
              );
            }),
          ),
        ),
        if (r != null && r.subs.isNotEmpty) ...[
          const SizedBox(height: 10),
          LabelledField(
            label: tr('Which part'),
            child: ChoiceField(
              key: ValueKey('tax-review-sub-$_i-$_relief'),
              value: _sub,
              options: _subChoices(r),
              onChanged: (v) => setState(() => _sub = v),
            ),
          ),
        ],
        if (aiTag)
          _hint(
            c,
            taxAiSource(_st, e) == 'cloud'
                ? tr('Suggested by Kira AI+')
                : tr("Suggested by your phone's AI"),
            key: const Key('tax-review-ai'),
          ),
        _hint(
          c,
          taxReviewWhy(_rules, year, s, _relief, _sub),
          key: const Key('tax-review-why'),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            DuitfulButton(
              key: const Key('tax-review-no'),
              label: tr('Not tax'),
              look: ButtonLook.ghost,
              onPressed: _no,
            ),
            const SizedBox(width: 8),
            TextButton(
              key: const Key('tax-review-later'),
              onPressed: () => setState(() => _go(_i + 1)),
              child: Text(tr('Later')),
            ),
            const Spacer(),
            DuitfulButton(
              key: const Key('tax-review-yes'),
              label: tr('Claim it'),
              onPressed: _yes,
            ),
          ],
        ),
      ];
    } else {
      final cl = _claim(_claimId)!;
      final year = _rules.dateToYear(cl['date'], widget.year);
      final f = _rules.filingFor(year);
      final info =
          _rules.reliefFor(year, jsString(cl['relief']))?.info ?? const {};
      final hasReceipt = jsTruthy(cl['receiptId']);
      title = hasReceipt
          ? tr('Add supporting documents?')
          : tr('Add the receipt?');
      final note = jsString(cl['note']);
      body = [
        what(
          note.isNotEmpty ? note : taxClaimShortLabel(_rules, cl),
          '${taxDay(cl['date'])} · ${taxClaimShortLabel(_rules, cl)}',
          jsNumber(cl['amount']),
        ),
        if (_just)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _gained > 0
                  ? tr('Claimed — saves about {a} tax', {'a': _rm(_gained)})
                  : tr('Claimed'),
              key: const Key('tax-review-claimed'),
              style: DuitfulType.label(
                c,
                size: 13.5,
                weight: FontWeight.w600,
                color: c.gain,
              ),
            ),
          ),
        _hint(
          c,
          tr(
            hasReceipt
                ? 'Optional. You can add them any time before {date}, the {filing} deadline for {ya}.'
                : 'Optional. You can add it any time before {date}, the {filing} deadline for {ya}.',
            {
              'date': dayMonthYear(f.deadline),
              'filing': _rules.terms['filing'],
              'ya': _rules.yearLabel(year),
            },
          ),
          key: const Key('tax-review-deadline'),
        ),
        _hint(
          c,
          jsTruthy(info['required_documentation'])
              ? tr('{who} may ask for: {docs}. Keep them for {n} years.', {
                  'who': _rules.terms['authority'],
                  'docs': tr(jsString(info['required_documentation'])),
                  'n': f.keepYears,
                })
              : tr('Keep records for {n} years — {who} can ask for them.', {
                  'n': f.keepYears,
                  'who': _rules.terms['authority'],
                }),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: DuitfulButton(
            key: const Key('tax-review-next'),
            label: _i + 1 < widget.items.length ? tr('Next') : tr('Done'),
            onPressed: () => setState(() => _go(_i + 1)),
          ),
        ),
      ];
    }
    return SheetFrame(
      key: const Key('tax-review-sheet'),
      title: title,
      closeKey: const Key('tax-review-stop'),
      children: [
        Text(
          eyebrow,
          key: const Key('tax-review-eyebrow'),
          style: DuitfulType.label(c, size: 12.5),
        ),
        const SizedBox(height: 8),
        ...body,
      ],
    );
  }
}

/* ---------- Your details: Salary, PCB and EPF, Family ---------- */

/// [field] 'income' opens on step 1, 'pcb' / 'epf' on step 2.
Future<bool?> showTaxDetailsSheet(
  BuildContext context, {
  required DuitfulState state,
  required TaxRules rules,
  required DateTime now,
  String field = '',
}) => showDuitfulSheet<bool>(
  context,
  (_) => TaxDetailsSheet(state: state, rules: rules, now: now, field: field),
);

class TaxDetailsSheet extends StatefulWidget {
  const TaxDetailsSheet({
    super.key,
    required this.state,
    required this.rules,
    required this.now,
    this.field = '',
  });
  final DuitfulState state;
  final TaxRules rules;
  final DateTime now;
  final String field;

  @override
  State<TaxDetailsSheet> createState() => _TaxDetailsSheetState();
}

class _TaxDetailsSheetState extends State<TaxDetailsSheet> {
  Json get _st => widget.state.raw;
  late final int _year = taxYearOf(widget.rules, _st, widget.now);
  late final _f = taxFiguresOf(_st, _year);
  late int _step = switch (widget.field) {
    'pcb' || 'epf' => 1,
    'family' => 2,
    _ => 0,
  };
  late bool _payMonthly = taxDividesByTwelve(_f.income);
  late bool _dedMonthly =
      taxDividesByTwelve(_f.pcb) && taxDividesByTwelve(_f.epf);
  late final _c = {
    'income': TextEditingController(text: _show(_f.income, _payMonthly)),
    'pcb': TextEditingController(text: _show(_f.pcb, _dedMonthly)),
    'epf': TextEditingController(text: _show(_f.epf, _dedMonthly)),
  };
  late final Json _t = taxStateMut(_st);

  static String _show(double yearly, bool monthly) {
    final v = taxShown(yearly, monthly);
    return v == 0 ? '' : jsNumStr(v);
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _commit() {
    final f = taxFiguresOf(_st, _year);
    final stored = {'income': f.income, 'pcb': f.pcb, 'epf': f.epf};
    for (final k in _c.keys) {
      final typed = double.tryParse(_c[k]!.text.trim()) ?? 0;
      final monthly = k == 'income' ? _payMonthly : _dedMonthly;
      final v = taxCommitFigure(typed < 0 ? 0 : typed, stored[k]!, monthly);
      if (v != null) taxSetFigure(_st, k, v, _year);
    }
  }

  void _switch(bool pay, bool monthly) {
    _commit();
    setState(() {
      if (pay) {
        _payMonthly = monthly;
      } else {
        _dedMonthly = monthly;
      }
      final f = taxFiguresOf(_st, _year);
      if (pay) {
        _c['income']!.text = _show(f.income, monthly);
      } else {
        _c['pcb']!.text = _show(f.pcb, monthly);
        _c['epf']!.text = _show(f.epf, monthly);
      }
    });
  }

  /// "Scan EA form" on step 1: what was typed is kept, the scanner opens
  /// over this sheet, and a save closes both with its toast.
  Future<void> _scanEa() async {
    _commit();
    final messenger = ScaffoldMessenger.of(context);
    final toast = await openEaSheet(
      context,
      state: widget.state,
      rules: widget.rules,
      now: widget.now,
      save: () {},
    );
    if (toast == null || !mounted) return;
    Navigator.of(context).pop(true);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(toast)));
  }

  void _go(int step) {
    _commit();
    if (step >= 3) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _step = step < 0 ? 0 : step);
  }

  Widget _period(DuitfulColors c, bool pay) {
    final monthly = pay ? _payMonthly : _dedMonthly;
    return SegmentedButton<bool>(
      key: Key('tax-period-${pay ? 'pay' : 'ded'}'),
      segments: [
        ButtonSegment(value: true, label: Text(tr('Monthly'))),
        ButtonSegment(value: false, label: Text(tr('Yearly'))),
      ],
      selected: {monthly},
      showSelectedIcon: false,
      onSelectionChanged: (s) => _switch(pay, s.first),
    );
  }

  Widget _money(DuitfulColors c, String key, String label, bool monthly) {
    final v = double.tryParse(_c[key]!.text.trim()) ?? 0;
    return LabelledField(
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: Key('tax-in-$key'),
            controller: _c[key],
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(r'^\d{0,9}(\.\d{0,2})?'),
              ),
            ],
            onChanged: (_) => setState(() {}),
            style: DuitfulType.figure(c, size: 18),
            decoration: fieldBox(
              c,
              hint: '0.00',
            ).copyWith(suffixText: monthly ? tr('a month') : tr('a year')),
          ),
          if (monthly && v > 0)
            _hint(
              c,
              '= ${tr('{a} a year', {'a': _rm(jsRound(v * 1200) / 100)})}',
            ),
        ],
      ),
    );
  }

  Widget _stepper(DuitfulColors c, String key, String label) {
    final n = finiteOr0(_t[key]).toInt();
    return Row(
      children: [
        Expanded(child: Text(label, style: DuitfulType.body(c, size: 14.5))),
        IconButton(
          key: Key('tax-dec-$key'),
          tooltip: tr('Fewer'),
          onPressed: n <= 0 ? null : () => setState(() => _t[key] = n - 1),
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 28,
          child: Text(
            '$n',
            key: Key('tax-n-$key'),
            textAlign: TextAlign.center,
            style: DuitfulType.figure(c, size: 16),
          ),
        ),
        IconButton(
          key: Key('tax-inc-$key'),
          tooltip: tr('More'),
          onPressed: n >= 20 ? null : () => setState(() => _t[key] = n + 1),
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }

  Widget _flag(String key, String label) => SwitchRow(
    key: Key('tax-flag-$key'),
    label: label,
    value: jsTruthy(_t[key]),
    onChanged: (v) => setState(() => _t[key] = v),
  );

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final rules = widget.rules;
    final wh = rules.terms['withholding'] ?? '';
    final pen = rules.terms['pension'] ?? '';
    final steps = [
      tr('Salary'),
      tr('{wh} and {pen}', {'wh': wh, 'pen': pen}),
      tr('Family'),
    ];
    final List<Widget> body = switch (_step) {
      0 => [
        _period(c, true),
        const SizedBox(height: 10),
        _money(c, 'income', tr('Gross salary and bonus'), _payMonthly),
        _hint(
          c,
          tr(
            'Before deductions: the total on your payslip, or Section B on your EA form.',
          ),
        ),
        if (rules.isMy) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: DuitfulButton(
              key: const Key('tax-wiz-ea'),
              label: tr('Scan EA form'),
              look: ButtonLook.ghost,
              onPressed: _scanEa,
            ),
          ),
        ],
      ],
      1 => [
        _period(c, false),
        const SizedBox(height: 10),
        _money(c, 'pcb', tr('{wh} (tax deducted)', {'wh': wh}), _dedMonthly),
        const SizedBox(height: 10),
        _money(c, 'epf', tr('{pen} (your share)', {'pen': pen}), _dedMonthly),
      ],
      _ => [
        _flag('spouse', tr('Spouse with no income')),
        _stepper(c, 'children', tr('Children under 18')),
        _stepper(
          c,
          'childrenPre',
          tr('Children 18+ in pre-university or diploma'),
        ),
        _stepper(
          c,
          'childrenTertiary',
          tr('Children 18+ in a degree or higher'),
        ),
        _stepper(c, 'disabledChildren', tr('Disabled children')),
        _flag('disabledSelf', tr('I am registered disabled')),
        _flag('disabledSpouse', tr('My spouse is registered disabled')),
      ],
    };
    return SheetFrame(
      key: const Key('tax-details-sheet'),
      title: tr('Your details · {ya}', {'ya': rules.yearLabel(_year)}),
      closeKey: const Key('tax-details-close'),
      children: [
        Text(
          '${tr('{i} of {n}', {'i': _step + 1, 'n': 3})} · ${steps[_step]}',
          key: const Key('tax-wiz-step'),
          style: DuitfulType.label(c, size: 12.5),
        ),
        const SizedBox(height: 10),
        ...body,
        const SizedBox(height: 14),
        Row(
          children: [
            if (_step > 0)
              DuitfulButton(
                key: const Key('tax-wiz-back'),
                label: tr('Back'),
                look: ButtonLook.ghost,
                onPressed: () => _go(_step - 1),
              ),
            const Spacer(),
            DuitfulButton(
              key: const Key('tax-wiz-next'),
              label: _step == 2 ? tr('Done') : tr('Next'),
              onPressed: () => _go(_step + 1),
            ),
          ],
        ),
      ],
    );
  }
}

/* ---------- your own country's rules ---------- */

/// Paste or edit rules in Duitful's format. Resolves the toast, or null.
Future<String?> showTaxRulesSheet(
  BuildContext context, {
  required DuitfulState state,
  required TaxRules rules,
}) => showDuitfulSheet<String>(
  context,
  (_) => TaxRulesSheet(state: state, rules: rules),
);

class TaxRulesSheet extends StatefulWidget {
  const TaxRulesSheet({super.key, required this.state, required this.rules});
  final DuitfulState state;
  final TaxRules rules;

  @override
  State<TaxRulesSheet> createState() => _TaxRulesSheetState();
}

class _TaxRulesSheetState extends State<TaxRulesSheet> {
  Json get _st => widget.state.raw;
  late final _text = TextEditingController(
    text: taxStateMut(_st)['rules'] is Map
        ? const JsonEncoder.withIndent(' ').convert(taxStateMut(_st)['rules'])
        : '',
  );
  List<String> _problems = const [];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final checked = taxCheckRules(_text.text);
    if (!checked.ok) {
      setState(() => _problems = checked.problems);
      return;
    }
    final next = TaxRules.load(
      checked.data,
      custom: true,
      packCode: 'CUSTOM',
      tr: tr,
    );
    final lost = taxClaimsLost(_st, next);
    if (lost.isNotEmpty) {
      final ok = await duitfulConfirm(
        context,
        trn(
          lost.length,
          '{n} claim you made under the current rules has no match in the new ones and will be removed. Continue?',
          '{n} claims you made under the current rules have no match in the new ones and will be removed. Continue?',
        ),
        ok: tr('Remove and apply'),
        danger: true,
      );
      if (!ok || !mounted) return;
    }
    taxApplyRules(_st, checked.data, next);
    final cur = widget.state.currency;
    final theirs = jsString(checked.data!['currency']);
    final country = jsString(checked.data!['country']);
    Navigator.of(context).pop(
      cur != theirs
          ? tr(
              "Rules saved. They're in {theirs}, your money is in {cur} — change the currency in Settings to use them.",
              {'theirs': theirs, 'cur': cur},
            )
          : country.isNotEmpty
          ? tr('Tax rules saved for {country}', {'country': country})
          : tr('Tax rules saved'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      key: const Key('tax-rules-sheet'),
      title: tr('Your country\'s tax rules'),
      closeKey: const Key('tax-rules-close'),
      children: [
        Text(
          tr(
            'Paste your country\'s reliefs, limits and rate bands in Duitful\'s format. They stay in your vault on this device.',
          ),
          style: DuitfulType.label(c, size: 12.5),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('tax-rules-text'),
          controller: _text,
          minLines: 6,
          maxLines: 14,
          style: DuitfulType.body(
            c,
            size: 13,
          ).copyWith(fontFamily: 'monospace'),
          decoration: fieldBox(c, hint: '{ "currency": "SGD", … }'),
          onChanged: (_) {
            if (_problems.isNotEmpty) setState(() => _problems = const []);
          },
        ),
        if (_problems.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            tr('Fix these first:'),
            style: DuitfulType.label(
              c,
              size: 13,
              weight: FontWeight.w600,
              color: c.danger,
            ),
          ),
          for (final p in _problems.take(12))
            Text(
              '• $p',
              key: const Key('tax-rules-problem'),
              style: DuitfulType.label(c, size: 12.5),
            ),
          if (_problems.length > 12)
            Text(
              tr('…and {n} more.', {'n': _problems.length - 12}),
              style: DuitfulType.label(c, size: 12.5),
            ),
        ],
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: DuitfulButton(
            key: const Key('tax-rules-save'),
            label: tr('Save rules'),
            onPressed: _save,
          ),
        ),
      ],
    );
  }
}
