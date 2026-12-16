/// Tax relief (#tab-tax, renderTax in app/tax.js): a page under Home with
/// the refund card, To check, the reliefs, claims, your details and the
/// rules. Everything is an estimate; figures come from tax_rules.dart and
/// words from tax_view.dart.
///
/// Better than the web: the year switch never goes past the last year the
/// rules know; "Not tax" has Undo; the claims list says how many are shown.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/glance.dart' show toSen;
import '../data/js.dart';
import '../data/money_out.dart' show Choice;
import '../data/state.dart' hide Json;
import '../i18n.dart';
import '../money.dart';
import '../add/sheet_parts.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import '../widgets/sub_page.dart';
import 'tax_rules.dart';
import 'receipt_files.dart';
import '../data/receipt_vault.dart';
import 'tax_sheets.dart';
import 'tax_vault.dart';
import 'tax_view.dart';
import 'ea_sheet.dart' show openEaSheet;
import 'tax_ai.dart';
import 'tax_checks.dart';
import '../pro/ai_cloud.dart' show aiKindPreviewed;
import '../pro/ai_cloud_ui.dart' show aiReadingDialog;
import '../pro/ai_plus.dart' show AiPlusApi;

String _rm(double x) => formatRm(toSen(x));

class TaxPage extends StatefulWidget {
  const TaxPage({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    this.region = 'MY',
    this.aiOn = false,
    this.openReview = false,
    this.receipts,
    this.aiApi,
  });

  /// Kira AI+ (null: the app's own; tests pass a mock).
  final AiPlusApi? aiApi;

  /// The sealed receipt photos and documents (null: none on this device).
  final ReceiptVault? receipts;

  final DuitfulState state;
  final DateTime now;

  /// After any change to the vault (the shell saves and redraws).
  final VoidCallback onChanged;
  final String region;

  /// Kept AI relief matches count (the phone's AI or Kira AI+ is on).
  final bool aiOn;

  /// Open with "Review my year" (from Home's card).
  final bool openReview;

  @override
  State<TaxPage> createState() => _TaxPageState();
}

class _TaxPageState extends State<TaxPage> {
  Json get _st => widget.state.raw;
  late TaxRules _rules = taxRulesFor(_st, region: widget.region);
  String _open = '';
  bool _all = false;
  bool _missingOnly = false;
  bool _how = false;
  int _inbox = 0;

  @override
  void initState() {
    super.initState();
    if (widget.openReview) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reviewYear());
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (mounted && await _aiFind() > 0 && mounted) setState(() {});
        if (mounted) await _checks();
      });
    }
    // A claim made before its spend's scan was kept picks the photo up.
    taxAttachScannedReceipts(_st, widget.receipts).then((n) {
      if (n > 0) _changed();
    });
  }

  void _changed() {
    _rules = taxRulesFor(_st, region: widget.region);
    widget.onChanged();
    if (mounted) setState(() {});
  }

  void _say(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  int get _year => taxYearOf(_rules, _st, widget.now);

  /// Kept AI matches count: the phone's AI, or Kira AI+ on Malaysian rules.
  bool get _aiOn => widget.aiOn || taxAiAnyOn(_rules, _st, widget.now);

  /// Spends asked this visit (answer or not), so none is asked twice.
  final Set<Object?> _aiTried = {};

  /// Kira AI+ looks at spends the keywords miss; [tap] ("Review my year") may
  /// show the first-send preview, otherwise only once it was agreed to.
  Future<int> _aiFind({bool tap = false}) async {
    if (!jsTruthy(taxStateOf(_st)['enabled'])) return 0;
    // The phone's own AI where there is one, else Kira AI+.
    if (taxAiDeviceOn(_rules, _st)) {
      return taxAiDeviceRun(
        _st,
        _rules,
        widget.now,
        save: widget.onChanged,
        year: _year,
        tried: _aiTried,
        overlay: tap,
      );
    }
    if (!taxAiCloudOn(_rules, _st, widget.now)) return 0;
    final shown = tap && aiKindPreviewed(_st, 'tax-match');
    final close = shown
        ? aiReadingDialog(
            context,
            tr('Kira AI+ is reading…'),
            key: const Key('tax-ai-reading'),
          )
        : null;
    try {
      return await taxAiCloudRun(
        context,
        state: widget.state,
        rules: _rules,
        now: widget.now,
        save: widget.onChanged,
        api: widget.aiApi,
        year: _year,
        tap: tap,
        tried: _aiTried,
      );
    } finally {
      close?.call();
    }
  }

  Future<void> _enable() async {
    taxEnable(_st, widget.now);
    _changed();
    final items = taxReviewItems(_rules, _st, _year, aiOn: _aiOn);
    if (items.isNotEmpty) await _review(items, 'first');
  }

  /// taxRunChecks when the page opens: new spending, then a season due.
  Future<void> _checks() async {
    final check = taxDueCheck(
      _rules,
      _st,
      widget.now,
      vaultCurrency: widget.state.currency,
      aiOn: _aiOn,
    );
    if (check == null) return;
    _changed();
    if (check.items.isNotEmpty) {
      await _review(check.items, check.source, year: check.year);
    }
  }

  Future<void> _review(List<Json> items, String source, {int? year}) async {
    if (items.isEmpty) return;
    final msg = await showTaxReviewSheet(
      context,
      state: widget.state,
      rules: _rules,
      now: widget.now,
      items: items,
      source: source,
      year: year ?? _year,
      aiOn: _aiOn,
      onChanged: widget.onChanged,
      receipts: widget.receipts,
    );
    _changed();
    if (msg != null && mounted) _say(msg);
  }

  Future<void> _reviewYear() async {
    await _aiFind(tap: true);
    if (!mounted) return;
    final items = taxReviewItems(_rules, _st, _year, aiOn: _aiOn);
    if (items.isEmpty) {
      _say(
        tr('All sorted — nothing left to review for {ya}', {
          'ya': _rules.yearLabel(_year),
        }),
      );
      return;
    }
    await _review(items, 'year');
  }

  Future<void> _claim({
    String? claimId,
    String? entryId,
    String? relief,
  }) async {
    final msg = await showTaxClaimSheet(
      context,
      state: widget.state,
      rules: _rules,
      now: widget.now,
      claimId: claimId,
      entryId: entryId,
      relief: relief,
      receipts: widget.receipts,
    );
    if (msg == null) return;
    _changed();
    if (mounted) _say(msg);
  }

  /// "Add receipt": the review's documents step for one claim.
  Future<void> _docs(String claimId) => _review([
    {'kind': 'claim', 'claimId': claimId, 'year': _year},
  ], 'year');

  Future<void> _view(Json claim) async {
    final vault = widget.receipts;
    if (vault == null) return;
    final add = await showTaxReceiptViewer(
      context,
      rules: _rules,
      claim: claim,
      vault: vault,
    );
    if (add == true && mounted) await _docs(jsString(claim['id']));
  }

  Future<void> _details([String field = '']) async {
    await showTaxDetailsSheet(
      context,
      state: widget.state,
      rules: _rules,
      now: widget.now,
      field: field,
    );
    _changed();
  }

  /// Scan EA form: a save moves the page to the form's year.
  Future<void> _ea() async {
    final toast = await openEaSheet(
      context,
      state: widget.state,
      rules: _rules,
      now: widget.now,
      save: widget.onChanged,
    );
    if (toast == null) return;
    _changed();
    if (mounted) _say(toast);
  }

  void _skip(String entryId) {
    taxSkip(_st, entryId);
    _changed();
    _say(
      tr('Marked as not tax'),
      action: SnackBarAction(
        label: tr('Undo'),
        onPressed: () {
          (taxStateMut(_st)['skipped'] as List).remove(entryId);
          _changed();
        },
      ),
    );
  }

  Future<void> _setPack(String code) async {
    if (taxStateMut(_st)['rules'] != null) {
      final ok = await duitfulConfirm(
        context,
        tr('Switch to this built-in tax pack and clear your custom rules?'),
        ok: tr('Switch'),
        danger: true,
      );
      if (!ok) return setState(() {});
      final next = TaxRules.builtIn(
        code.isEmpty ? taxPackForRegion(widget.region) : code,
        tr: tr,
      );
      taxApplyRules(_st, null, next);
    }
    taxSetPack(_st, code);
    _open = '';
    _changed();
  }

  Future<void> _resetRules() async {
    final ok = await duitfulConfirm(
      context,
      tr('Remove your rules and go back to the built-in pack?'),
      ok: tr('Remove rules'),
    );
    if (!ok) return;
    final pack = jsString(taxStateMut(_st)['pack']);
    final next = TaxRules.builtIn(
      pack.isEmpty ? taxPackForRegion(widget.region) : pack,
      tr: tr,
    );
    final lost = taxClaimsLost(_st, next);
    if (lost.isNotEmpty && mounted) {
      final go = await duitfulConfirm(
        context,
        trn(
          lost.length,
          '{n} claim you made under the current rules has no match in the new ones and will be removed. Continue?',
          '{n} claims you made under the current rules have no match in the new ones and will be removed. Continue?',
        ),
        ok: tr('Remove and apply'),
        danger: true,
      );
      if (!go) return;
    }
    taxApplyRules(_st, null, next);
    _changed();
    if (mounted) _say(tr('Back to built-in tax rules'));
  }

  Future<void> _export() async {
    await Clipboard.setData(
      ClipboardData(text: taxClaimsCsv(_rules, _st, _year)),
    );
    if (mounted) {
      _say(
        tr(
          'Tax claims for {year} copied to the clipboard. Paste them into Notes or an email.',
          {'year': _rules.yearLabel(_year)},
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final t = taxStateOf(_st);
    final cur = widget.state.currency;
    final vault = _rules.vaultOnly;
    final ready = _rules.readyFor(cur);
    final on = jsTruthy(t['enabled']) && ready;
    final year = _year;
    final children = <Widget>[];

    if (on || vault) children.add(_yearRow(c, year));
    if (vault) {
      final claims = _sorted(taxYearClaims(_rules, _st, year));
      children
        ..add(_vaultCard(c, year, claims))
        ..add(_claimsCard(c, claims, vault: true));
    } else if (!on && ready) {
      children.add(_welcome(c));
    } else if (on) {
      final s = taxSummary(_rules, _st, year);
      final pending = taxPendingExpenses(_rules, _st, year, aiOn: _aiOn);
      final claims = _sorted(taxYearClaims(_rules, _st, year));
      children
        ..add(_hero(c, year, s, pending))
        ..add(_inboxCard(c, year, s, pending))
        ..add(_reliefsCard(c, year, s))
        ..add(_claimsCard(c, claims, vault: false))
        ..add(_detailsCard(c, year, s));
    }
    children.add(_rulesCard(c, cur, ready));
    if (on) {
      children.add(
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            key: const Key('tax-disable'),
            onPressed: () {
              taxDisable(_st);
              _changed();
            },
            child: Text(tr('Stop tracking tax')),
          ),
        ),
      );
    }
    return SubPage(title: tr('Tax relief'), children: children);
  }

  List<Json> _sorted(List<Json> claims) => stableSorted(
    claims,
    (a, b) => jsString(a['date']).compareTo(jsString(b['date'])) < 0 ? 1 : -1,
  );

  Widget _yearRow(DuitfulColors c, int year) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          key: const Key('tax-year-prev'),
          tooltip: tr('Previous year'),
          onPressed: () {
            taxStepYear(_st, _rules, widget.now, -1);
            _changed();
          },
          icon: const Icon(Icons.chevron_left),
        ),
        Text(
          _rules.yearLabel(year),
          key: const Key('tax-year-label'),
          style: DuitfulType.title(c).copyWith(fontSize: 17),
        ),
        IconButton(
          key: const Key('tax-year-next'),
          tooltip: tr('Next year'),
          onPressed: year >= _rules.maxYear(widget.now)
              ? null
              : () {
                  taxStepYear(_st, _rules, widget.now, 1);
                  _changed();
                },
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    ),
  );

  Widget _head(DuitfulColors c, String text, {Key? key, Widget? trailing}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  text,
                  key: key,
                  style: DuitfulType.title(c).copyWith(fontSize: 17),
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      );

  Widget _label(DuitfulColors c, String text, {Key? key}) =>
      Text(text, key: key, style: DuitfulType.label(c, size: 12.5));

  Widget _welcome(DuitfulColors c) {
    final year = _rules.defaultYear(widget.now);
    final f = taxFound(_rules, _st, year, aiOn: _aiOn);
    return LedgerCard(
      key: const Key('tax-welcome'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _head(
            c,
            f.n > 0
                ? tr('{a} of your spending looks claimable', {
                    'a': taxWhole(_rules, f.total),
                  })
                : tr('See your likely tax refund'),
            key: const Key('tax-welcome-title'),
          ),
          _label(
            c,
            tr(
              'Duitful spots {who} tax relief in your spending, keeps the receipts and estimates your refund. All on this phone.',
              {'who': _rules.terms['authority']},
            ),
          ),
          if (f.n > 0) ...[
            const SizedBox(height: 10),
            _label(
              c,
              trn(
                f.n,
                'From {n} spend in {year}',
                'From {n} spends in {year}',
                {'year': _rules.yearLabel(year)},
              ),
              key: const Key('tax-found-title'),
            ),
            for (final p in f.items.take(3))
              _entryRow(
                c,
                p.entry,
                taxShort(_rules.relief(p.relief)?.label ?? p.relief),
              ),
            if (f.n > 3) _label(c, tr('and {n} more', {'n': f.n - 3})),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: DuitfulButton(
              key: const Key('tax-enable'),
              label: tr('Start tracking tax'),
              onPressed: _enable,
            ),
          ),
        ],
      ),
    );
  }

  Widget _entryRow(DuitfulColors c, Json e, String sub) {
    final note = jsString(e['note']), cat = jsString(e['category']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  note.isNotEmpty
                      ? note
                      : (cat.isNotEmpty ? cat : tr('Spending')),
                  style: DuitfulType.body(c, size: 14.5),
                ),
                _label(c, '${taxDay(e['date'])} · $sub'),
              ],
            ),
          ),
          Text(
            _rm(finiteOr0(e['amount'])),
            style: DuitfulType.figure(c, size: 14.5, weight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _hero(
    DuitfulColors c,
    int year,
    TaxEstimate s,
    List<TaxPending> pending,
  ) {
    final h = taxHero(_rules, _st, year, s, pending, widget.now);
    final max = [h.due, h.paid, 1.0].reduce((a, b) => a > b ? a : b);
    Widget bar(String label, double v, Color color, Key key) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          SizedBox(width: 92, child: _label(c, label)),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                key: key,
                value: v / max,
                minHeight: 8,
                backgroundColor: DuitfulColors.tint(c.muted, 0.14),
                color: color,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(v > 0 ? _rm(v) : '—', style: DuitfulType.figure(c, size: 13)),
        ],
      ),
    );
    return LedgerCard(
      key: const Key('tax-hero-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _label(c, h.label, key: const Key('tax-hero-label')),
          Text(
            h.figure,
            key: const Key('tax-hero'),
            style: DuitfulType.figure(
              c,
              size: 32,
              weight: FontWeight.w600,
              color: !h.hasIncome ? c.muted : (h.owe ? c.danger : c.gain),
            ),
          ),
          if (h.hasIncome) ...[
            bar(tr('Tax due'), h.due, c.warn, const Key('tax-split-due')),
            bar(h.paidLabel, h.paid, c.gain, const Key('tax-split-paid')),
          ],
          const SizedBox(height: 8),
          Text(
            h.note,
            key: const Key('tax-hero-note'),
            style: DuitfulType.body(c, size: 14),
          ),
          if (h.noteAction.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('tax-hero-action'),
                onPressed: () => _details(h.noteField),
                child: Text(h.noteAction),
              ),
            ),
          if (h.hasIncome) ...[
            TextButton.icon(
              key: const Key('tax-how'),
              onPressed: () => setState(() => _how = !_how),
              icon: Icon(
                _how ? Icons.expand_less : Icons.expand_more,
                size: 18,
              ),
              label: Text(tr("How it's worked out")),
            ),
            if (_how)
              for (final step in h.steps)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 16,
                        child: Text(step.sign, style: DuitfulType.label(c)),
                      ),
                      Expanded(
                        child: Text(
                          step.label,
                          style: DuitfulType.body(c, size: 13.5).copyWith(
                            fontWeight: step.look.isEmpty
                                ? FontWeight.w400
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        _rm(step.value),
                        style: DuitfulType.figure(
                          c,
                          size: 13.5,
                          weight: step.look == 'total'
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
          ],
          for (final (kind, text) in h.checks)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    switch (kind) {
                      'warn' => Icons.schedule,
                      'receipt' => Icons.receipt_long_outlined,
                      _ => Icons.event_outlined,
                    },
                    size: 18,
                    color: kind == 'warn' ? c.warn : c.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(text, style: DuitfulType.label(c, size: 13)),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: DuitfulButton(
              key: const Key('tax-review'),
              label: h.toReview > 0
                  ? '${tr('Review my year')} · ${tr('{n} to check', {'n': h.toReview})}'
                  : tr('Review my year'),
              look: ButtonLook.ghost,
              onPressed: _reviewYear,
            ),
          ),
        ],
      ),
    );
  }

  Widget _inboxCard(
    DuitfulColors c,
    int year,
    TaxEstimate s,
    List<TaxPending> pending,
  ) {
    if (pending.isEmpty) return const SizedBox.shrink();
    final i = _inbox.clamp(0, pending.length - 1);
    final p = pending[i];
    final r = _rules.reliefFor(year, p.relief);
    final left = r == null
        ? 0.0
        : (r.cap - (s.used[r.id] ?? 0)).clamp(0.0, double.infinity);
    final gain = taxGainFor(_rules, _st, year, s, p);
    final e = p.entry;
    return LedgerCard(
      key: const Key('tax-pending-wrap'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _head(
            c,
            tr('To check'),
            trailing: pending.length < 2
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: const Key('tax-inbox-prev'),
                        tooltip: tr('Previous'),
                        onPressed: i == 0
                            ? null
                            : () => setState(() => _inbox = i - 1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      _label(
                        c,
                        tr('{i} of {n}', {'i': i + 1, 'n': pending.length}),
                        key: const Key('tax-inbox-pos'),
                      ),
                      IconButton(
                        key: const Key('tax-inbox-next'),
                        tooltip: tr('Next'),
                        onPressed: i >= pending.length - 1
                            ? null
                            : () => setState(() => _inbox = i + 1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
          ),
          _entryRow(c, e, r != null ? taxShort(r.label) : p.relief),
          _label(
            c,
            [
              if (r != null)
                tr('{left} of {cap} left', {
                  'left': _rm(left),
                  'cap': taxWhole(_rules, r.cap),
                }),
              if (gain > 0) tr('saves about {a}', {'a': _rm(gain)}),
            ].join(' · '),
            key: const Key('tax-inbox-why'),
          ),
          if (p.ai)
            _label(
              c,
              taxAiSource(_st, e) == 'cloud'
                  ? tr('Suggested by Kira AI+')
                  : tr("Suggested by your phone's AI"),
            ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              DuitfulButton(
                key: const Key('tax-skip'),
                label: tr('Not tax'),
                look: ButtonLook.ghost,
                onPressed: () => _skip(jsString(e['id'])),
              ),
              const SizedBox(width: 8),
              DuitfulButton(
                key: const Key('tax-claim'),
                label: tr('Claim it'),
                onPressed: () => _review([
                  {
                    'kind': 'entry',
                    'entryId': e['id'],
                    'relief': p.relief,
                    'year': year,
                  },
                ], 'year'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _reliefsCard(DuitfulColors c, int year, TaxEstimate s) {
    final live = _rules.reliefsFor(year);
    final tiles = taxTiles(_rules, year, s, all: _all);
    final open = live.where((r) => r.id == _open).firstOrNull;
    return LedgerCard(
      key: const Key('tax-reliefs-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _head(c, tr('Reliefs')),
          if (s.overallCap != null && s.overallCap! > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _label(
                c,
                s.overallCapHit
                    ? tr(
                        'Overall personal relief cap of {cap} reached. Qualifying IPC donations (250%) sit outside this cap.',
                        {'cap': taxWhole(_rules, s.overallCap!)},
                      )
                    : tr(
                        'Overall personal relief cap: {used} of {cap} used · {room} left (IPC 250% donations sit outside this cap).',
                        {
                          'used': taxWhole(
                            _rules,
                            s.overallCap! - (s.overallCapRoom ?? 0),
                          ),
                          'cap': taxWhole(_rules, s.overallCap!),
                          'room': taxWhole(_rules, s.overallCapRoom ?? 0),
                        },
                      ),
                key: const Key('tax-cap-banner'),
              ),
            ),
          LayoutBuilder(
            builder: (ctx, box) {
              final w = (box.maxWidth - 8) / 2;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final tile in tiles)
                    SizedBox(width: w, child: _tile(c, tile)),
                ],
              );
            },
          ),
          if (live.length > tiles.length || _all)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('tax-reliefs-toggle'),
                onPressed: () => setState(() => _all = !_all),
                child: Text(
                  _all
                      ? tr('Show fewer')
                      : tr('Show all {n}', {'n': live.length}),
                ),
              ),
            ),
          if (open != null) _reliefDetail(c, year, s, open),
        ],
      ),
    );
  }

  Widget _tile(DuitfulColors c, TaxTile t) {
    final isOpen = _open == t.r.id;
    return Semantics(
      button: true,
      expanded: isOpen,
      child: Material(
        color: isOpen
            ? DuitfulColors.tint(c.primary, 0.10)
            : DuitfulColors.tint(c.muted, 0.07),
        borderRadius: DuitfulRadii.mdAll,
        child: InkWell(
          key: Key('tax-tile-${t.r.id}'),
          borderRadius: DuitfulRadii.mdAll,
          onTap: () => setState(() => _open = isOpen ? '' : t.r.id),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  taxShort(t.r.label),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: DuitfulType.body(c, size: 13.5),
                ),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: t.used > 0 ? _rm(t.used) : taxWhole(_rules, 0),
                        style: DuitfulType.figure(
                          c,
                          size: 14,
                          weight: FontWeight.w600,
                        ),
                      ),
                      TextSpan(
                        text: ' ${t.capText}',
                        style: DuitfulType.label(c, size: 11.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: t.fill,
                    minHeight: 5,
                    backgroundColor: DuitfulColors.tint(c.muted, 0.16),
                    color: t.full ? c.gain : c.primary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  t.note,
                  style: DuitfulType.label(
                    c,
                    size: 11.5,
                    color: t.saving != null ? c.gain : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _reliefDetail(DuitfulColors c, int year, TaxEstimate s, TaxRelief r) {
    final used = s.used[r.id] ?? 0;
    final opp = s.opportunities.where((o) => o.id == r.id).firstOrNull;
    final mine = _sorted([
      for (final x in taxYearClaims(_rules, _st, year))
        if (x['relief'] == r.id) x,
    ]);
    return Container(
      key: const Key('tax-relief-detail'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: c.line),
        borderRadius: DuitfulRadii.mdAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  r.label,
                  style: DuitfulType.title(c).copyWith(fontSize: 16),
                ),
              ),
              IconButton(
                tooltip: tr('Close {name}', {'name': taxShort(r.label)}),
                onPressed: () => setState(() => _open = ''),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          if (r.hint.isNotEmpty) _label(c, r.hint),
          const SizedBox(height: 6),
          Text(
            '${_rm(used)} ${r.pctOfIncomeCap > 0 ? tr('up to {pct}% of net income', {'pct': (r.pctOfIncomeCap * 100).round()}) : tr('of {cap} used', {'cap': taxWhole(_rules, r.cap)})}'
            '${opp != null && opp.saving > 0 && s.income > 0 ? ' · ${tr('filling it saves about {a}', {'a': _rm(opp.saving)})}' : ''}',
            style: DuitfulType.body(c, size: 14),
          ),
          if (r.subs.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              tr('Limits inside this relief'),
              style: DuitfulType.body(
                c,
                size: 14,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
            for (final x in r.subs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        x.label,
                        style: DuitfulType.body(c, size: 13.5),
                      ),
                    ),
                    Text(
                      '${(s.usedSub['${r.id}:${x.id}'] ?? 0) > 0 ? _rm(s.usedSub['${r.id}:${x.id}']!) : taxWhole(_rules, 0)} ${tr('of {cap}', {'cap': taxWhole(_rules, x.cap)})}',
                      style: DuitfulType.figure(c, size: 13),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 8),
          Text(
            mine.isNotEmpty
                ? tr('Your claims ({n})', {'n': mine.length})
                : tr('No claims yet'),
            style: DuitfulType.body(
              c,
              size: 14,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
          for (final x in mine.take(6))
            Row(
              children: [
                Expanded(
                  child: Text(
                    jsTruthy(x['note'])
                        ? jsString(x['note'])
                        : taxClaimShortLabel(_rules, x),
                    style: DuitfulType.body(c, size: 13.5),
                  ),
                ),
                _label(c, taxDay(x['date'])),
                const SizedBox(width: 8),
                Text(
                  _rm(finiteOr0(x['amount'])),
                  style: DuitfulType.figure(c, size: 13.5),
                ),
              ],
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('tax-relief-add'),
              onPressed: () => _claim(relief: r.id),
              icon: const Icon(Icons.add, size: 18),
              label: Text(
                tr('Claim under {name}', {'name': taxShort(r.label)}),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _vaultCard(DuitfulColors c, int year, List<Json> claims) {
    final total = claims.fold(0.0, (a, x) => a + finiteOr0(x['amount']));
    final photos = claims.where((x) => jsTruthy(x['receiptId'])).length;
    return LedgerCard(
      key: const Key('tax-vault-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _head(c, tr('Tax receipt vault')),
          Text(
            _rm(total),
            key: const Key('tax-vault-total'),
            style: DuitfulType.figure(c, size: 26, weight: FontWeight.w600),
          ),
          _label(
            c,
            claims.isNotEmpty
                ? tr('{n} saved for {ya} · {p} with receipt photo', {
                    'n': claims.length,
                    'ya': _rules.yearLabel(year),
                    'p': photos,
                  })
                : tr('No tax receipts saved for {ya} yet.', {
                    'ya': _rules.yearLabel(year),
                  }),
          ),
        ],
      ),
    );
  }

  Widget _claimsCard(
    DuitfulColors c,
    List<Json> claims, {
    required bool vault,
  }) {
    final missing = claims.where((x) => !jsTruthy(x['receiptId'])).toList();
    final list = _missingOnly ? missing : claims;
    return LedgerCard(
      key: const Key('tax-claims-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _head(
            c,
            vault ? tr('Saved tax receipts') : tr('Claims & receipts'),
            trailing: TextButton.icon(
              key: const Key('tax-claim-add'),
              onPressed: () => _claim(),
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('Add')),
            ),
          ),
          if (claims.isNotEmpty)
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('tax-filter-all'),
                  label: Text(tr('All')),
                  selected: !_missingOnly,
                  onSelected: (_) => setState(() => _missingOnly = false),
                ),
                ChoiceChip(
                  key: const Key('tax-filter-missing'),
                  label: Text(
                    missing.isNotEmpty
                        ? tr('Needs receipt ({n})', {'n': missing.length})
                        : tr('Needs receipt'),
                  ),
                  selected: _missingOnly,
                  onSelected: (_) => setState(() => _missingOnly = true),
                ),
              ],
            ),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _label(
                c,
                claims.isNotEmpty
                    ? tr('Every claim has its receipt.')
                    : vault
                    ? tr(
                        'No tax receipts saved yet. Tap Add to tag a receipt and keep an encrypted copy on this device.',
                      )
                    : tr(
                        'Nothing claimed yet. Claim a spend from To check, or add one yourself.',
                      ),
                key: const Key('tax-claims-empty'),
              ),
            ),
          for (final x in list)
            InkWell(
              key: Key('tax-claim-${x['id']}'),
              onTap: () => _claim(claimId: jsString(x['id'])),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            jsTruthy(x['note'])
                                ? jsString(x['note'])
                                : taxClaimShortLabel(_rules, x),
                            style: DuitfulType.body(c, size: 14.5),
                          ),
                          _label(
                            c,
                            '${taxDay(x['date'])} · ${taxClaimShortLabel(_rules, x)}',
                          ),
                        ],
                      ),
                    ),
                    if (widget.receipts != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _filesChip(c, x),
                      )
                    else if (!jsTruthy(x['receiptId']))
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Icon(
                          Icons.receipt_long_outlined,
                          size: 16,
                          color: c.warn,
                          semanticLabel: tr('Needs receipt'),
                        ),
                      ),
                    Text(
                      _rm(finiteOr0(x['amount'])),
                      style: DuitfulType.figure(
                        c,
                        size: 14.5,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (claims.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('tax-export'),
                onPressed: _export,
                child: Text(tr('Copy claims for my accountant')),
              ),
            ),
        ],
      ),
    );
  }

  /// The claim's files: "Receipt + 2" opens them, "Add receipt" asks.
  Widget _filesChip(DuitfulColors c, Json x) {
    final docs = (x['docIds'] as List?)?.length ?? 0;
    final id = jsString(x['id']);
    Widget chip(
      String label,
      Key key,
      Color tone,
      VoidCallback onTap, {
      IconData? icon,
    }) => ActionChip(
      key: key,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      avatar: icon == null ? null : Icon(icon, size: 16, color: tone),
      label: Text(label, style: DuitfulType.label(c, size: 12.5, color: tone)),
      onPressed: onTap,
    );
    if (jsTruthy(x['receiptId'])) {
      return chip(
        docs > 0 ? '${tr('Receipt')} + $docs' : tr('Receipt'),
        Key('tax-view-$id'),
        c.gain,
        () => _view(x),
        icon: Icons.check,
      );
    }
    if (docs > 0) {
      return chip(
        trn(docs, '{n} document', '{n} documents'),
        Key('tax-view-$id'),
        c.text,
        () => _view(x),
      );
    }
    return chip(
      tr('Add receipt'),
      Key('tax-docs-$id'),
      c.warn,
      () => _docs(id),
    );
  }

  Widget _detailsCard(DuitfulColors c, int year, TaxEstimate s) {
    final f = taxFiguresOf(_st, year);
    final inp = taxInputs(_rules, _st, year);
    final hasIncome = s.income > 0;
    final wh = _rules.terms['withholding'] ?? '',
        pen = _rules.terms['pension'] ?? '';
    final need = !hasIncome
        ? 'income'
        : (f.pcb == 0 && _rules.withholdingMode == 'paye')
        ? 'pcb'
        : '';
    return LedgerCard(
      key: const Key('tax-details-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _head(
            c,
            tr('Your details'),
            trailing: hasIncome
                ? TextButton(
                    key: const Key('tax-numbers'),
                    onPressed: () => _details(),
                    child: Text(tr('Edit')),
                  )
                : null,
          ),
          if (hasIncome)
            Text(
              [
                taxWhole(_rules, s.income),
                f.pcb > 0
                    ? '$wh ${taxWhole(_rules, f.pcb)}'
                    : tr('{x} not added', {'x': wh}),
                f.epf > 0
                    ? '$pen ${taxWhole(_rules, f.epf)}'
                    : tr('{x} not added', {'x': pen}),
                taxFamilyText(_st),
              ].join(' · '),
              key: const Key('tax-facts'),
              style: DuitfulType.body(c, size: 14),
            ),
          if (need.isNotEmpty) ...[
            _label(
              c,
              need == 'income'
                  ? tr('Add your salary to see your refund.')
                  : tr(
                      'Add your {wh} to see your refund, not just your tax bill.',
                      {'wh': wh},
                    ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                DuitfulButton(
                  key: const Key('tax-details-add'),
                  label: need == 'income'
                      ? tr('Add salary')
                      : tr('Add {wh}', {'wh': wh}),
                  onPressed: () => _details(need),
                ),
                if (_rules.isMy)
                  DuitfulButton(
                    key: const Key('tax-details-ea'),
                    label: tr('Scan EA form'),
                    look: ButtonLook.ghost,
                    onPressed: _ea,
                  ),
              ],
            ),
          ],
          if (need.isEmpty && _rules.isMy)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('btn-tax-ea'),
                onPressed: _ea,
                child: Text(tr('Scan EA form')),
              ),
            ),
          if (hasIncome && inp.incomeSource != 'typed')
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _label(
                c,
                '${tr('Using {a} a year from your Monthly tab', {'a': _rm(s.income)})}'
                '${inp.projected ? ' (${trn(inp.months, '{n} month', '{n} months')} × 12)' : ''}. '
                '${tr('If that is take-home pay, type your gross salary here.')}',
                key: const Key('tax-income-source'),
              ),
            ),
          const SizedBox(height: 8),
          _label(
            c,
            _rules.custom
                ? tr(
                    "An estimate from the {table} rules you added. Check {who}'s figures before you file.",
                    {
                      'table': _rules.country.isNotEmpty
                          ? '${_rules.tableLabel} (${_rules.country})'
                          : _rules.tableLabel,
                      'who': _rules.terms['authority'],
                    },
                  )
                : tr(
                    "An estimate from the {who} {table} schedule. Check {who}'s figures before you file.",
                    {
                      'who': _rules.terms['authority'],
                      'table': _rules.tableLabel,
                    },
                  ),
            key: const Key('tax-footnote'),
          ),
        ],
      ),
    );
  }

  Widget _rulesCard(DuitfulColors c, String cur, bool ready) {
    final t = taxStateOf(_st);
    final own = t['rules'] is Map && _rules.custom;
    final String text;
    if (own) {
      final where = _rules.country.isNotEmpty
          ? _rules.country
          : tr('Your own rules');
      var s =
          '$where · ${_rules.tableLabel} · ${tr('amounts in {cur}. Added by you, kept on this device.', {'cur': _rules.currency})}';
      if (cur != _rules.currency) {
        s +=
            ' ${tr('Your money is in {cur}, so tax is off until the two match: change the currency in Settings, or add rules in {cur}.', {'cur': cur})}';
      }
      text = s;
    } else if (_rules.mode == 'vault_only') {
      text = tr(
        "Global Tax Receipt Vault is active — tag and store deductible receipts on this device, or add your country's rules for bands and relief caps.",
      );
    } else if (cur == _rules.currency && _rules.packCode == 'MYS') {
      text = tr(
        "Malaysia (LHDN), {table}, built in and updated each Budget. Somewhere else? Pick another pack or add your country's rules.",
        {'table': _rules.tableLabel},
      );
    } else if (cur == _rules.currency) {
      text = tr(
        "{country} ({who}), {table}, built in. Somewhere else? Pick another pack or add your country's rules.",
        {
          'country': _rules.country,
          'who': _rules.terms['authority'],
          'table': _rules.tableLabel,
        },
      );
    } else {
      text = tr(
        "Built-in packs include Malaysia's (MYR), Singapore's (SGD), and Hong Kong's (HKD). Switch to Global Receipt Vault or add your country's rules for {cur}.",
        {'cur': cur},
      );
    }
    final pack = jsString(t['pack']);
    return LedgerCard(
      key: const Key('tax-rules-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _head(c, tr('Tax rules')),
          _label(c, text, key: const Key('tax-rules-summary')),
          const SizedBox(height: 8),
          LabelledField(
            label: tr('Country pack'),
            child: ChoiceField(
              key: ValueKey('tax-pack-$pack-$own'),
              value: own ? '-' : pack,
              options: [
                if (own) Choice('-', tr('Your own rules')),
                Choice('', tr('Automatic (your region)')),
                Choice('MYS', tr('Malaysia (LHDN)')),
                Choice('SGP', tr('Singapore (IRAS)')),
                Choice('HKG', tr('Hong Kong (IRD)')),
                Choice('GLOBAL', tr('Global Tax Receipt Vault')),
              ],
              onChanged: (v) {
                if (v != '-') _setPack(v);
              },
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                key: const Key('tax-rules-edit'),
                onPressed: () async {
                  final msg = await showTaxRulesSheet(
                    context,
                    state: widget.state,
                    rules: _rules,
                  );
                  if (msg == null) return;
                  _changed();
                  if (mounted) _say(msg);
                },
                child: Text(
                  own ? tr('Edit rules') : tr("Use my country's rules"),
                ),
              ),
              if (own)
                TextButton(
                  key: const Key('tax-rules-reset'),
                  onPressed: _resetRules,
                  child: Text(tr('Remove rules')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
