// The Debts tab (#tab-debts in app/index.html): the list of debts with Pay
// and ⋯ (Edit, Delete with Undo), the payoff plan (total, extra monthly
// payment, debt-free date, total interest) and "When each debt is cleared"
// with the four strategies and the lump-sum tool. Every figure and line
// comes from lib/data/debts_view.dart, checked against the web app.
import '../data/debt_pet.dart';
import 'debt_pet_card.dart';
import 'debt_water_card.dart';
import '../kira/kira.dart' show Kira;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../haptics.dart';

import '../add/money_out_sheet.dart';
import '../data/brands.dart';
import '../data/debt_form.dart';
import '../data/debts_view.dart';
import '../data/js.dart';
import '../data/money_out.dart' show kMaxAmount;
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../home/home_screen.dart' show GridSpan, PageColumn;
import '../shell/bottom_bar.dart' show Pressable;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import '../split/split_cards.dart';
import '../split/split_compose.dart' show SplitMode;
import '../split/split_core.dart' show SplitBook;
import 'bulk_pay_sheet.dart';
import 'debt_quick_sheet.dart' show addDebtFlow;
import 'debt_sheet.dart';
import 'debt_side.dart';
import '../widgets/bubbles.dart';
import '../widgets/motion.dart';
import '../widgets/tab_bits.dart';
import '../widgets/summary_card.dart';
import '../widgets/glyphs.dart';
import '../data/glance.dart' show debtGlanceMeta;
import '../i18n.dart';

class DebtsScreen extends StatefulWidget {
  const DebtsScreen({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    required this.say,
    required this.onPaid,
    this.side,
    this.water = true,
  });

  /// "I owe" or "I lent"; the shell holds it so a Home card can open either.
  final ValueNotifier<DebtSide>? side;

  /// Kira in the water at the top; false = the ring (Settings).
  final bool water;

  final DuitfulState state;
  final DateTime now;

  /// After a change: upkeep, save, repaint (and the paid-off check).
  final VoidCallback onChanged;
  final void Function(String text, {SnackBarAction? action}) say;

  /// What Money out booked, for the shell's toast and Home.
  final void Function(MoneyOutOutcome outcome) onPaid;

  @override
  State<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends State<DebtsScreen> {
  Json get _st => widget.state.raw;
  late final _extra = TextEditingController(text: _extraText());
  final _extraFocus = FocusNode();
  final _lump = TextEditingController();
  bool _windfallOpen = false;
  late final _ownSide = ValueNotifier(DebtSide.owe);
  ValueNotifier<DebtSide> get _side => widget.side ?? _ownSide;

  void _sideChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _side.addListener(_sideChanged);
  }

  String _extraText() {
    final v = numOf(_st['extraMonthly']);
    return v > 0 ? jsNumStr(v) : '';
  }

  @override
  void didUpdateWidget(DebtsScreen old) {
    super.didUpdateWidget(old);
    // Another device or a restore may change it; never while typing.
    if (!_extraFocus.hasFocus && _extra.text != _extraText()) {
      _extra.text = _extraText();
    }
  }

  @override
  void dispose() {
    _side.removeListener(_sideChanged);
    _ownSide.dispose();
    _extra.dispose();
    _extraFocus.dispose();
    _lump.dispose();
    super.dispose();
  }

  Future<void> _add({bool friend = false}) => addDebtFlow(
    context,
    state: widget.state,
    now: widget.now,
    friend: friend,
    onChanged: widget.onChanged,
    say: widget.say,
    save: widget.onChanged,
    onLent: _lend,
  );

  /// "I lent someone money": the loan form, then the other half of the tab.
  void _lend() {
    _side.value = DebtSide.lent;
    splitComposeFlow(
      context,
      state: widget.state,
      now: widget.now,
      mode: SplitMode.loan,
      save: widget.onChanged,
      onChanged: widget.onChanged,
      say: widget.say,
    );
  }

  Future<void> _edit(String id) async {
    final r = await showDebtSheet(
      context,
      state: widget.state,
      now: widget.now,
      editId: id,
    );
    if (r != null && mounted) widget.onChanged();
  }

  void _delete(String id) {
    final d = deleteDebt(_st, id);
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

  /// Pay opens Money out on Pay debt with this debt and its minimum.
  Future<void> _pay(String id) async {
    final r = await showPayDebtSheet(
      context,
      state: widget.state,
      now: widget.now,
      id: id,
    );
    if (r != null && mounted) widget.onPaid(r);
  }

  Future<void> _payMinimums() async {
    final r = await showBulkPaySheet(
      context,
      state: widget.state,
      now: widget.now,
    );
    if (r == null || !mounted) return;
    widget.onChanged();
    widget.say(
      r.toast,
      action: r.count == 0
          ? null
          : SnackBarAction(
              label: tr('Undo'),
              onPressed: () {
                r.undo(_st);
                widget.onChanged();
              },
            ),
    );
  }

  void _setExtra(String text) {
    final v = jsNumber(text);
    _st['extraMonthly'] = v.isFinite && v >= 0 && v <= kMaxAmount ? v : 0;
    widget.onChanged();
  }

  void _setStrategy(String id) {
    Haptics.selection();
    _st['payoffStrategy'] = id;
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final rows = debtRows(_st, widget.now);
    final summary = debtsSummary(_st);
    final free = debtsFreeCount(
      _st,
      pro: isPro(_st, widget.now.millisecondsSinceEpoch),
    );
    if (_side.value == DebtSide.lent) return _lentPage();
    return PageColumn(
      key: const Key('debts-screen'),
      children: [
        TabTitle(
          title: tr('Debts'),
          subtitle: tr('What you owe, and the way out'),
        ),
        _switch(),
        if (summary.count > 0)
          SummaryCard(
            key: const Key('debts-summary'),
            glyph: Glyph.debts,
            label: tr('Total debt'),
            sen: summary.totalSen,
            sub: debtGlanceMeta(widget.state, widget.now),
          ),
        ?_pet(),
        GridSpan(
          child: LedgerCard(
            key: const Key('debt-list-card'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          tr('Outstanding debts'),
                          style: DuitfulType.title(c).copyWith(fontSize: 17),
                        ),
                      ),
                    ),
                    Semantics(
                      button: true,
                      label: tr('Add a debt'),
                      excludeSemantics: true,
                      child: AddButton(
                        key: const Key('add-debt'),
                        onPressed: _add,
                      ),
                    ),
                  ],
                ),
                if (free != null && rows.isNotEmpty)
                  Text(
                    free,
                    key: const Key('debt-free-count'),
                    style: DuitfulType.label(c, size: 12.5),
                  ),
                const SizedBox(height: 4),
                if (rows.isEmpty) _Empty(onAdd: _add, friends: _owesFriends),
                LandingRows(
                  wait: true,
                  rows: [
                    for (final r in rows)
                      (
                        r.id,
                        _DebtRowTile(
                          row: r,
                          onPay: () => _pay(r.id),
                          onEdit: () => _edit(r.id),
                          onDelete: () => _delete(r.id),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (summary.count > 0) ...[
          const SizedBox(height: 12),
          _planCard(c, summary),
          const SizedBox(height: 12),
          _orderCard(c),
        ],
        const SizedBox(height: 12),
        SplitSection(
          state: widget.state,
          now: widget.now,
          onChanged: widget.onChanged,
          say: widget.say,
          side: DebtSide.owe,
          onOweByHand: () => _add(friend: true),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _switch() => GridSpan(
    child: DebtSideSwitch(
      side: _side.value,
      onChanged: (s) => _side.value = s,
    ),
  );

  bool get _hasDebts => widget.state.debts.isNotEmpty;

  bool get _owesFriends =>
      SplitBook(widget.state, now: widget.now).openIncoming().isNotEmpty;

  /// The other half: who owes you, and a kind way to ask.
  Widget _lentPage() => PageColumn(
    key: const Key('debts-screen'),
    children: [
      TabTitle(title: tr('Debts'), subtitle: tr('What people owe you')),
      _switch(),
      SplitSection(
        state: widget.state,
        now: widget.now,
        onChanged: widget.onChanged,
        say: widget.say,
        side: DebtSide.lent,
      ),
      const SizedBox(height: 12),
    ],
  );

  /// Kira: in the water (debt_water.dart), or the ring (debt_pet.dart).
  Widget? _pet() {
    if (widget.water && _hasDebts) {
      return DebtWaterCard(state: widget.state, now: widget.now);
    }
    final v = debtPetView(_st, dayIso(widget.now));
    return v == null ? null : DebtPetCard(view: v);
  }

  Widget _planCard(DuitfulColors c, DebtsSummary s) {
    final p = payoffView(_st, widget.now);
    final cur = widget.state.currency;
    final minis = _minis();
    return LedgerCard(
      key: const Key('payoff-plan-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    tr('Payoff plan'),
                    style: DuitfulType.title(c).copyWith(fontSize: 17),
                  ),
                ),
              ),
              RollingMoney(
                sen: s.totalSen,
                wait: true,
                textKey: const Key('debt-banner'),
                style: DuitfulType.figure(c, weight: FontWeight.w600),
              ),
            ],
          ),
          if (s.bannerSub != null)
            Text(
              s.bannerSub!,
              key: const Key('debt-banner-sub'),
              style: DuitfulType.label(c),
            ),
          if (minis.isNotEmpty) ...[const SizedBox(height: 10), ...minis],
          const SizedBox(height: 12),
          Text(
            '${tr('Extra monthly payment (')}$cur)',
            style: DuitfulType.label(c, weight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          TextField(
            key: const Key('extra-monthly'),
            controller: _extra,
            focusNode: _extraFocus,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            onChanged: _setExtra,
            style: DuitfulType.body(c, size: 15.2),
            decoration: InputDecoration(
              hintText: '0.00',
              isDense: true,
              helperText: tr(
                'On top of minimums, directed by your chosen payoff '
                'strategy.',
              ),
              helperMaxLines: 2,
              border: OutlineInputBorder(borderRadius: DuitfulRadii.mdAll),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Stat(
                  label: tr('Debt-free in'),
                  value: p.months,
                  valueKey: const Key('stat-months'),
                ),
              ),
              Expanded(
                child: _Stat(
                  label: s.totalInterestLabel,
                  value: p.interest,
                  valueKey: const Key('stat-interest'),
                ),
              ),
            ],
          ),
          if (p.monthsNote != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                p.monthsNote!,
                key: const Key('months-note'),
                style: DuitfulType.label(c, color: c.warn),
              ),
            ),
          if (p.stall != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                p.stall!,
                key: const Key('stall-warning'),
                style: DuitfulType.label(c, color: c.warn),
              ),
            ),
          const SizedBox(height: 12),
          DuitfulButton(
            key: const Key('pay-minimums'),
            label: tr('Pay this month\'s minimums'),
            look: ButtonLook.ghost,
            onPressed: _payMinimums,
          ),
        ],
      ),
    );
  }

  /// Pay-later plans nearest the finish (renderDebtsMini), three at most.
  /// The web's "{n} more plans →" pointed at this same tab; the list above
  /// already has every plan, so there's no link.
  List<Widget> _minis() {
    final c = DuitfulColors.of(context);
    final plans = <(Json, int, int)>[];
    for (final d in (_st['debts'] as List).cast<Map>()) {
      final j = d.cast<String, Object?>();
      final p = installmentProgress(j);
      if (p != null && p.$2 > 0) plans.add((j, p.$1, p.$2));
    }
    final sorted = stableSorted(
      plans,
      (a, b) => (b.$2 / b.$3).compareTo(a.$2 / a.$3),
    ).take(3);
    return [
      for (final (d, paid, term) in sorted)
        Padding(
          key: Key('debt-mini-${d['id']}'),
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _BrandTile(look: brandResolve(d), size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      jsString(d['name']),
                      overflow: TextOverflow.ellipsis,
                      style: DuitfulType.body(c, size: 14),
                    ),
                  ),
                  Text('$paid/$term', style: DuitfulType.figure(c, size: 13.5)),
                ],
              ),
              const SizedBox(height: 4),
              _Progress(value: paid / term),
            ],
          ),
        ),
    ];
  }

  Widget _orderCard(DuitfulColors c) {
    final p = payoffView(_st, widget.now);
    final lump = jsNumber(_lump.text);
    final wf = _windfallOpen && lump.isFinite && lump > 0
        ? windfallView(_st, lump)
        : null;
    return LedgerCard(
      key: const Key('payoff-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              tr('When each debt is cleared'),
              style: DuitfulType.title(c).copyWith(fontSize: 17),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final (i, (id, label)) in kPayoffStrategies.indexed) ...[
                if (i > 0) const SizedBox(width: 5),
                Expanded(
                  child: _StrategyPill(
                    key: Key('strategy-$id'),
                    label: label,
                    on: p.strategy == id,
                    onTap: () => _setStrategy(id),
                  ),
                ),
              ],
            ],
          ),
          if (p.target != null) ...[
            const SizedBox(height: 10),
            _boldLine(c, p.target!, const Key('payoff-target')),
          ],
          if (p.compare != null) ...[
            const SizedBox(height: 4),
            Text(
              p.compare!,
              key: const Key('payoff-compare'),
              style: DuitfulType.label(c),
            ),
          ],
          const SizedBox(height: 8),
          for (final (i, o) in p.order.indexed)
            Padding(
              key: Key('payoff-order-$i'),
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(
                      '${i + 1}.',
                      style: DuitfulType.label(c, weight: FontWeight.w600),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(o.name, style: DuitfulType.body(c, size: 15)),
                        Text(o.detail, style: DuitfulType.label(c, size: 12.5)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  SlideOnChange(
                    value: (o.name, o.eta),
                    child: Text(
                      o.eta,
                      style: DuitfulType.label(
                        c,
                        weight: FontWeight.w600,
                        color: c.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          InkWell(
            key: const Key('windfall-toggle'),
            onTap: () => setState(() => _windfallOpen = !_windfallOpen),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Got a bonus or lump sum?'),
                      style: DuitfulType.body(
                        c,
                        size: 15,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  _windfallOpen
                      ? uiIcon(
                          c,
                          Glyph.chevronUp,
                          Icons.expand_less,
                          color: c.muted,
                        )
                      : uiIcon(
                          c,
                          Glyph.chevronDown,
                          Icons.expand_more,
                          color: c.muted,
                        ),
                ],
              ),
            ),
          ),
          if (_windfallOpen) ...[
            TextField(
              key: const Key('windfall-amount'),
              controller: _lump,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              onChanged: (_) => setState(() {}),
              style: DuitfulType.body(c, size: 15.2),
              decoration: InputDecoration(
                labelText:
                    '${tr('One-off extra amount (')}${widget.state.currency})',
                hintText: 'e.g. 2000',
                isDense: true,
                border: OutlineInputBorder(borderRadius: DuitfulRadii.mdAll),
              ),
            ),
            if (wf != null) ...[
              if (wf.hint != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    wf.hint!,
                    key: const Key('windfall-hint'),
                    style: DuitfulType.label(c),
                  ),
                ),
              for (final (i, r) in wf.rows.indexed)
                Container(
                  key: Key('windfall-row-$i'),
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: r.best
                        ? DuitfulColors.tint(c.gain, 0.1)
                        : DuitfulColors.tint(c.cardSoft, 0.6),
                    borderRadius: DuitfulRadii.mdAll,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              r.name,
                              style: DuitfulType.body(c, size: 15).copyWith(
                                fontWeight: FontWeight.w600,
                                color: r.muted ? c.muted : c.text,
                              ),
                            ),
                          ),
                          if (r.best)
                            Text(
                              tr('Best'),
                              style: DuitfulType.label(
                                c,
                                weight: FontWeight.w600,
                                color: c.gain,
                              ),
                            ),
                        ],
                      ),
                      Text(r.detail, style: DuitfulType.label(c, size: 12.8)),
                    ],
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _boldLine(DuitfulColors c, BoldLine l, Key key) {
    final style = DuitfulType.body(c, size: 14.5);
    final b = l.bold;
    final at = b == null ? -1 : l.text.indexOf(b);
    return Text.rich(
      key: key,
      at < 0
          ? TextSpan(text: l.text, style: style)
          : TextSpan(
              style: style,
              children: [
                TextSpan(text: l.text.substring(0, at)),
                TextSpan(
                  text: b,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: l.text.substring(at + b!.length)),
              ],
            ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd, this.friends = false});
  final VoidCallback onAdd;

  /// Money owed to a friend shows below, so "No debts yet" would be wrong.
  final bool friends;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      key: const Key('debts-empty'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          const Kira(key: Key('debts-empty-kira'), width: 48, idle: true),
          const SizedBox(height: 8),
          Text(
            friends ? tr('No cards or loans') : kDebtsEmpty.title,
            textAlign: TextAlign.center,
            style: DuitfulType.title(c),
          ),
          const SizedBox(height: 4),
          Text(
            kDebtsEmpty.body,
            textAlign: TextAlign.center,
            style: DuitfulType.label(c),
          ),
          const SizedBox(height: 10),
          DuitfulButton(
            key: const Key('debts-empty-add'),
            label: kDebtsEmpty.action,
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.valueKey});
  final String label;
  final String value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: DuitfulType.label(c, size: 12.5)),
        // A new plan's figures rise into place.
        SlideOnChange(
          value: value,
          child: Text(
            value,
            key: valueKey,
            style: DuitfulType.figure(c, size: 18, weight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class _StrategyPill extends StatelessWidget {
  const _StrategyPill({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
  });
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: on,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on
                ? DuitfulColors.mix(c.brand, 0.14, c.card)
                : DuitfulColors.tint(c.cardSoft, 0.6),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: on
                  ? DuitfulColors.tint(c.brand, 0.65)
                  : DuitfulColors.tint(c.border, 0.6),
              width: on ? 1.2 : hairline,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DuitfulType.label(
              c,
              size: 12.8,
              weight: on ? FontWeight.w600 : FontWeight.w500,
              color: on ? c.text : c.ink2,
            ),
          ),
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return GlideBar(
      value: value,
      height: 5,
      color: c.gain,
      background: DuitfulColors.tint(c.line, 0.8),
    );
  }
}

class _BrandTile extends StatelessWidget {
  const _BrandTile({required this.look, this.size = 30});
  final BrandLook look;
  final double size;

  static Color _hex(String h) =>
      Color(int.parse('ff${h.substring(1)}', radix: 16));

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: _hex(look.color),
      borderRadius: BorderRadius.circular(size * 0.3),
    ),
    child: Text(
      look.monogram,
      style: TextStyle(
        fontSize: size * 0.38,
        fontWeight: FontWeight.w600,
        color: _hex(look.ink),
      ),
    ),
  );
}

class _DebtRowTile extends StatelessWidget {
  const _DebtRowTile({
    required this.row,
    required this.onPay,
    required this.onEdit,
    required this.onDelete,
  });

  final DebtRowView row;
  final VoidCallback onPay;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final due = row.due;
    final dueColor = switch (due?.cls) {
      'paid' => c.gain,
      'today' || 'soon' => c.warn,
      'past' => c.danger,
      _ => c.muted,
    };
    // The meta line ends "· due 7th" for the web's one-line layout; the
    // due words get their own chip here, so they show once.
    final tail = due == null ? null : ' · ${due.text}';
    final meta = row.meta != null && tail != null && row.meta!.endsWith(tail)
        ? row.meta!.substring(0, row.meta!.length - tail.length)
        : row.meta;
    return Container(
      key: Key('debt-${row.id}'),
      margin: c.classic ? null : const EdgeInsets.symmetric(vertical: 4),
      padding: c.classic
          ? const EdgeInsets.symmetric(vertical: 6)
          : const EdgeInsets.fromLTRB(12, 10, 4, 10),
      // Soft: each debt is a filled pebble on the card.
      decoration: c.classic
          ? null
          : BoxDecoration(color: c.bg, borderRadius: DuitfulRadii.mdAll),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (row.brand != null) ...[
                _BrandTile(look: row.brand!),
                const SizedBox(width: 10),
              ] else if (!c.classic) ...[
                LetterBubble(name: row.name, size: 34),
                const SizedBox(width: 10),
              ],
              if (c.classic) ...[
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: row.name,
                      children: [
                        if (row.dup != null)
                          TextSpan(
                            text: ' (${row.dup})',
                            style: TextStyle(color: c.muted),
                          ),
                      ],
                    ),
                    overflow: TextOverflow.ellipsis,
                    style: DuitfulType.body(
                      c,
                      size: 15.5,
                    ).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Tooltip(
                  message: row.balanceNote ?? '',
                  triggerMode: row.balanceNote == null
                      ? TooltipTriggerMode.manual
                      : TooltipTriggerMode.tap,
                  child: RollingMoney(
                    sen: row.balanceSen,
                    wait: true,
                    textKey: Key('debt-balance-${row.id}'),
                    style: DuitfulType.figure(
                      c,
                      size: row.long ? 14 : 16,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ] else
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          text: row.name,
                          children: [
                            if (row.dup != null)
                              TextSpan(
                                text: ' (${row.dup})',
                                style: TextStyle(color: c.muted),
                              ),
                          ],
                        ),
                        overflow: TextOverflow.ellipsis,
                        style: DuitfulType.body(
                          c,
                          size: 15.5,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                      Tooltip(
                        message: row.balanceNote ?? '',
                        triggerMode: row.balanceNote == null
                            ? TooltipTriggerMode.manual
                            : TooltipTriggerMode.tap,
                        child: RollingMoney(
                          sen: row.balanceSen,
                          wait: true,
                          textKey: Key('debt-balance-${row.id}'),
                          style: DuitfulType.figure(
                            c,
                            size: row.long ? 14 : 16,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(width: 4),
              Semantics(
                button: true,
                label: row.payLabel,
                excludeSemantics: true,
                // A real button: a filled pill in the brand colour.
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: FilledButton(
                    key: Key('debt-pay-${row.id}'),
                    onPressed: onPay,
                    style: FilledButton.styleFrom(
                      backgroundColor: c.classic ? c.brandInk : c.primary,
                      foregroundColor: c.classic ? c.card : c.bg,
                      minimumSize: const Size(56, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: const StadiumBorder(),
                      textStyle: TextStyle(
                        fontFamily: c.sans,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Text(tr('Pay')),
                  ),
                ),
              ),
              PopupMenuButton<String>(
                key: Key('debt-menu-${row.id}'),
                tooltip: row.moreLabel,
                icon: moreIcon(c),
                onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: Key('debt-edit'),
                    value: 'edit',
                    child: Text(tr('Edit')),
                  ),
                  PopupMenuItem(
                    key: const Key('debt-delete'),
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
          Wrap(
            spacing: 8,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (row.badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: DuitfulColors.tint(
                      row.islamic ? c.gain : c.brand,
                      0.12,
                    ),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    row.badge!,
                    style: DuitfulType.label(
                      c,
                      size: 11.5,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              if (meta != null && meta.isNotEmpty)
                Text(meta, style: DuitfulType.label(c, size: 12.5)),
              if (row.metaRight != null)
                Text(row.metaRight!, style: DuitfulType.label(c, size: 12.5)),
              if (due != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: DuitfulColors.tint(dueColor, 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    due.text,
                    key: Key('debt-due-${row.id}'),
                    style: DuitfulType.label(
                      c,
                      size: 12,
                      weight: FontWeight.w600,
                      color: dueColor,
                    ),
                  ),
                ),
            ],
          ),
          if (row.setup != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: Key('debt-setup-${row.id}'),
                onPressed: onEdit,
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                child: Text(row.setup!),
              ),
            ),
          if (row.progress != null) ...[
            const SizedBox(height: 4),
            Semantics(
              label: tr('{a} of {b} payments made', {
                'a': row.progress!.$1,
                'b': row.progress!.$2,
              }),
              child: _Progress(value: row.progress!.$1 / row.progress!.$2),
            ),
          ],
          if (row.ibra != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.ibra!.$1,
                      style: DuitfulType.label(c, size: 12.5),
                    ),
                  ),
                  Text(
                    row.ibra!.$2,
                    style: DuitfulType.label(c, size: 12.5, color: c.gain),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
