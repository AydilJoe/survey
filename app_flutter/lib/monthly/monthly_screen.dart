// The Monthly tab (#tab-flow in app/index.html): the month switcher with
// "Copy from previous month", the spending calendar with a day's panel, and
// the Income and Recurring expenses lists with their totals, and the Budget
// Pools card between them (pools_card.dart). Each row's ⋯ holds Edit, Split
// this bill (bills) and Delete (with Undo). Figures come from
// lib/data/monthly.dart, checked against the web app.
import '../dates.dart' show shortWeekday;

import 'package:material_ui/material_ui.dart';

import '../split/split_share_sheet.dart';
import '../split/split_sheet.dart';

import '../add/bill_sheet.dart';
import '../add/income_sheet.dart';
import '../add/sheet_parts.dart' show monthLabel;
import '../data/monthly.dart';
import '../data/state.dart';
import '../haptics.dart';
import '../home/home_screen.dart' show GridSpan, PageColumn;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import '../widgets/motion.dart';
import 'bill_paid_sheet.dart';
import 'flow_edit_sheet.dart';
import 'pools_card.dart';
import '../widgets/tab_bits.dart';
import '../widgets/bubbles.dart';
import '../i18n.dart';

class MonthlyScreen extends StatefulWidget {
  const MonthlyScreen({
    super.key,
    required this.state,
    required this.now,
    required this.month,
    required this.onMonth,
    required this.onChanged,
    required this.say,
  });

  final DuitfulState state;
  final DateTime now;

  /// The month on screen (selectedMonth), kept by the shell so the radial's
  /// Income sheet starts on it too.
  final String month;
  final ValueChanged<String> onMonth;

  /// After a change: upkeep, save, repaint.
  final VoidCallback onChanged;

  /// A snackbar, with an optional action (Undo).
  final void Function(String text, {SnackBarAction? action}) say;

  @override
  State<MonthlyScreen> createState() => _MonthlyScreenState();
}

class _MonthlyScreenState extends State<MonthlyScreen> {
  Json get _st => widget.state.raw;
  String get _m => widget.month;

  /// The day the calendar panel shows, or null; cleared on a new month.
  String? _calDay;

  /// The last switch went to an earlier month.
  bool _back = false;

  void _go(int by) {
    Haptics.selection();
    widget.onMonth(shiftMonth(_m, by));
  }

  /// A month's card slides in from the side it comes from.
  Widget _slide(Widget child) => SlideOnChange(
    value: _m,
    from: Offset(_back ? -28 : 28, 0),
    child: child,
  );

  @override
  void didUpdateWidget(MonthlyScreen old) {
    super.didUpdateWidget(old);
    if (old.month != widget.month) {
      _calDay = null;
      _back = widget.month.compareTo(old.month) < 0;
    }
  }

  /// The button shows only when there is something to copy, so a tap always
  /// does something; the toast says how many and offers Undo.
  void _copy() {
    final done = copyFromPrevious(_st, _m, uid);
    if (done.count == 0) return;
    widget.onChanged();
    widget.say(
      done.toast,
      action: SnackBarAction(
        label: tr('Undo'),
        onPressed: () {
          done.undo(_st);
          widget.onChanged();
        },
      ),
    );
  }

  Future<void> _add(FlowKind k) async {
    if (k == FlowKind.income) {
      final r = await showIncomeSheet(
        context,
        state: widget.state,
        now: widget.now,
        month: _m,
        repeatNext: true,
      );
      if (r == null || !mounted) return;
      widget.onChanged();
      widget.say(r.toast);
    } else {
      final r = await showBillSheet(
        context,
        state: widget.state,
        now: widget.now,
        month: _m,
      );
      if (r == null || !mounted) return;
      widget.onChanged();
      widget.say(r.toast);
    }
  }

  Future<void> _rowAction(FlowKind k, String id, String action) async {
    switch (action) {
      case 'edit':
        final saved = await showFlowEditSheet(
          context,
          state: widget.state,
          kind: k,
          id: id,
        );
        if (saved && mounted) widget.onChanged();
      case 'paid' || 'unpaid':
        final done = action == 'paid'
            ? await showBillPaidSheet(
                context,
                state: widget.state,
                now: widget.now,
                id: id,
              )
            : markBillUnpaid(_st, id);
        if (done == null || !mounted) return;
        widget.onChanged();
        widget.say(
          done.toast,
          action: SnackBarAction(
            label: tr('Undo'),
            onPressed: () {
              done.undo(_st);
              widget.onChanged();
            },
          ),
        );
      case 'split':
        final bill = widget.state.expenses.firstWhere(
          (e) => e['id'] == id,
          orElse: () => <String, dynamic>{},
        );
        if (bill.isEmpty) return;
        final saved = await splitFromEntry(
          context,
          state: widget.state,
          now: widget.now,
          entry: bill,
          bill: true,
        );
        if (saved == null || !mounted) return;
        widget.onChanged();
        widget.say(saved.toast);
        await showSplitShareSheet(
          context,
          state: widget.state,
          now: widget.now,
          target: ShareRequest('${saved.record['id']}'),
        );
        if (mounted) widget.onChanged();
      case 'delete':
        final d = deleteFlowRow(_st, k, id);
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
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    // The month before has rows: offer the copy, or say it's all here.
    final canCopy = flowCanCopy(_st, _m);
    final toCopy = canCopy ? copyPrevCount(_st, _m) : 0;
    return PageColumn(
      key: const Key('monthly-screen'),
      children: [
        TabTitle(
          title: tr('Monthly'),
          subtitle: tr('Money in and out, month by month'),
        ),
        GridSpan(
          child: LedgerCard(
            // Soft: the month switcher is the tab's coloured card.
            color: c.classic ? null : c.cardStrong,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    _NavButton(
                      key: const Key('month-prev'),
                      label: tr('Previous month'),
                      text: '‹',
                      onTap: () => _go(-1),
                    ),
                    Expanded(
                      child: _slide(
                        Text(
                          monthLabel(_m),
                          key: const Key('month-label'),
                          textAlign: TextAlign.center,
                          style: DuitfulType.title(c).copyWith(fontSize: 17),
                        ),
                      ),
                    ),
                    _NavButton(
                      key: const Key('month-next'),
                      label: tr('Next month'),
                      text: '›',
                      onTap: () => _go(1),
                    ),
                  ],
                ),
                if (toCopy > 0) ...[
                  const SizedBox(height: 10),
                  // A quiet button, so the month stays the card's headline.
                  Center(
                    child: DuitfulButton(
                      key: const Key('copy-prev'),
                      label: tr('Copy from previous month'),
                      look: ButtonLook.ghost,
                      onPressed: _copy,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    copyPrevHint(_m),
                    key: const Key('copy-prev-hint'),
                    textAlign: TextAlign.center,
                    style: DuitfulType.label(c),
                  ),
                ] else if (canCopy) ...[
                  const SizedBox(height: 8),
                  Text(
                    copyPrevNothing(_m),
                    key: const Key('copy-prev-hint'),
                    textAlign: TextAlign.center,
                    style: DuitfulType.label(c),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        GridSpan(
          child: _slide(
            _CalendarCard(
              st: _st,
              month: _m,
              now: widget.now,
              picked: _calDay,
              onPick: (d) {
                Haptics.selection();
                setState(() => _calDay = _calDay == d ? null : d);
              },
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final k in FlowKind.values) ...[
          _slide(
            _FlowCard(
              st: _st,
              kind: k,
              month: _m,
              now: widget.now,
              onAdd: () => _add(k),
              onRow: (id, action) => _rowAction(k, id, action),
            ),
          ),
          const SizedBox(height: 12),
          if (k == FlowKind.income) ...[
            _slide(
              PoolsCard(
                state: widget.state,
                month: _m,
                now: widget.now,
                onChanged: widget.onChanged,
                say: widget.say,
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ],
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    super.key,
    required this.label,
    required this.text,
    required this.onTap,
  });

  final String label;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Text(
              text,
              style: DuitfulType.title(c).copyWith(fontSize: 24),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- calendar

class _CalendarCard extends StatelessWidget {
  const _CalendarCard({
    required this.st,
    required this.month,
    required this.now,
    required this.picked,
    required this.onPick,
  });

  final Json st;
  final String month;
  final DateTime now;
  final String? picked;
  final ValueChanged<String> onPick;

  static List<String> get _heads => [
    for (var w = 1; w <= 7; w++) shortWeekday(w),
  ];

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final cal = spendCalendar(st, month, now);
    final cells = <Widget>[
      for (var i = 0; i < cal.offset; i++) const SizedBox.shrink(),
      for (final d in cal.days)
        _DayCell(day: d, picked: d.date == picked, onTap: () => onPick(d.date)),
    ];
    final weeks = <Widget>[];
    for (var i = 0; i < cells.length; i += 7) {
      final row = cells.sublist(i, i + 7 > cells.length ? cells.length : i + 7);
      weeks.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              for (var j = 0; j < 7; j++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: j < row.length ? row[j] : const SizedBox.shrink(),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return LedgerCard(
      key: const Key('cal-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    tr('Spending calendar'),
                    style: DuitfulType.title(c).copyWith(fontSize: 17),
                  ),
                ),
              ),
              Text(
                cal.totalText,
                key: const Key('cal-total'),
                style: DuitfulType.label(c),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ExcludeSemantics(
            child: Row(
              children: [
                for (final h in _heads)
                  Expanded(
                    child: Text(
                      h,
                      textAlign: TextAlign.center,
                      style: DuitfulType.label(c, size: 11.5),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          ...weeks,
          if (picked != null)
            OpenDown(child: _DayPanel(panel: calPanel(st, picked!, now))),
          const SizedBox(height: 6),
          Text(
            tr('Tap a day to see what you spent.'),
            style: DuitfulType.label(c),
          ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.picked,
    required this.onTap,
  });

  final CalDay day;
  final bool picked;
  final VoidCallback onTap;

  /// Spend shading, light to strong, in the brand's warm colour (the navy
  /// primary went grey on the cream card). Capped so ink stays readable.
  static const _heat = [0.0, 0.10, 0.20, 0.32, 0.45];

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final strong = day.heat >= 2;
    final wash = c.brand;
    final compact = day.compact;
    return Semantics(
      button: true,
      selected: picked,
      label: day.semantics,
      excludeSemantics: true,
      child: GestureDetector(
        key: Key('cal-${day.date}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: stillMotion(context)
              ? Duration.zero
              : DuitfulMotion.press,
          height: 46,
          decoration: BoxDecoration(
            // The picked day fills softly over its spend shading.
            color: DuitfulColors.tint(
              wash,
              picked ? _heat[day.heat] + 0.12 : _heat[day.heat],
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: picked
                  ? c.brand
                  : day.today
                  ? c.primary
                  : c.line,
              width: picked
                  ? 2
                  : day.today
                  ? 1.5
                  : 0.5,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${day.day}',
                style: DuitfulType.label(
                  c,
                  size: 12.5,
                  weight: strong ? FontWeight.w600 : FontWeight.w400,
                  color: strong ? c.text : c.muted,
                ),
              ),
              if (compact != null)
                // "RM 218": a small RM so the figure reads as money.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'RM ',
                          style: DuitfulType.label(
                            c,
                            size: 8.5,
                            weight: FontWeight.w600,
                            color: strong ? c.ink2 : c.muted,
                          ),
                        ),
                        TextSpan(text: compact),
                      ],
                    ),
                    key: Key('cal-amt-${day.date}'),
                    maxLines: 1,
                    style: DuitfulType.figure(
                      c,
                      size: 10.5,
                      color: strong ? c.text : c.ink2,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayPanel extends StatelessWidget {
  const _DayPanel({required this.panel});

  final CalPanel panel;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Container(
      key: const Key('cal-panel'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.cardSoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  panel.title,
                  style: DuitfulType.body(
                    c,
                    size: 14.5,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text(panel.total, style: DuitfulType.figure(c, size: 14.5)),
            ],
          ),
          const SizedBox(height: 4),
          if (panel.rows.isEmpty)
            Text(tr('No entries on this day.'), style: DuitfulType.label(c)),
          for (final r in panel.rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      r.$1,
                      overflow: TextOverflow.ellipsis,
                      style: DuitfulType.body(c, size: 14),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(r.$2, style: DuitfulType.figure(c, size: 14)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- the lists

class _FlowCard extends StatelessWidget {
  const _FlowCard({
    required this.st,
    required this.kind,
    required this.month,
    required this.now,
    required this.onAdd,
    required this.onRow,
  });

  final Json st;
  final FlowKind kind;
  final String month;
  final DateTime now;
  final VoidCallback onAdd;
  final void Function(String id, String action) onRow;

  bool get _income => kind == FlowKind.income;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final rows = flowRows(st, kind, month, now);
    final name = _income ? 'income' : 'bill';
    return LedgerCard(
      key: Key('$name-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    _income ? 'Income' : tr('Recurring expenses'),
                    style: DuitfulType.title(c).copyWith(fontSize: 17),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: flowAddLabel(kind, month, now),
                excludeSemantics: true,
                child: AddButton(key: Key('add-$name'), onPressed: onAdd),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(flowEmpty(kind), style: DuitfulType.label(c)),
            ),
          LandingRows(
            scope: month,
            wait: true,
            rows: [
              for (final r in rows)
                (
                  r.id,
                  _FlowRowTile(
                    row: r,
                    income: _income,
                    onAction: (a) => onRow(r.id, a),
                  ),
                ),
            ],
          ),
          Divider(color: c.line, height: 18),
          Row(
            children: [
              Text(tr('Total: '), style: DuitfulType.label(c)),
              Text(
                flowTotal(st, kind, month),
                key: Key('$name-total'),
                style: DuitfulType.figure(c, weight: FontWeight.w600),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FlowRowTile extends StatelessWidget {
  const _FlowRowTile({
    required this.row,
    required this.income,
    required this.onAction,
  });

  final FlowRow row;
  final bool income;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final chipColor = switch (row.dayClass) {
      'today' => c.gain,
      'soon' => c.warn,
      'past' => DuitfulColors.tint(c.muted, 0.5),
      _ => c.muted,
    };
    return Pebble(
      key: Key('row-${row.id}'),
      classicPadding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          RowBubble(name: row.name),
          SizedBox(
            width: 34,
            child: row.day.isEmpty
                ? const SizedBox.shrink()
                : Semantics(
                    label:
                        '${income ? tr('Pay day') : tr('Due day')} ${row.day}',
                    excludeSemantics: true,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: DuitfulColors.tint(chipColor, 0.4),
                          width: 0.5,
                        ),
                      ),
                      child: Text(
                        row.day,
                        textAlign: TextAlign.center,
                        style: DuitfulType.label(
                          c,
                          size: 11.5,
                          weight: FontWeight.w600,
                          color: chipColor,
                        ),
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                Text(
                  row.name,
                  overflow: TextOverflow.ellipsis,
                  style: DuitfulType.body(c, size: 15),
                ),
                if (row.paidOn != null)
                  Tooltip(
                    message: tr('Paid on {date}', {'date': row.paidOn}),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: DuitfulColors.tint(c.gain, 0.14),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        tr('✓ Paid'),
                        style: DuitfulType.label(
                          c,
                          size: 11.2,
                          weight: FontWeight.w600,
                          color: c.gain,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                row.amount,
                style: DuitfulType.figure(c, color: income ? c.gain : c.text),
              ),
              if (row.fx != null)
                Text(row.fx!, style: DuitfulType.label(c, size: 11)),
            ],
          ),
          PopupMenuButton<String>(
            key: Key('row-menu-${row.id}'),
            tooltip: tr('More actions for {name}', {'name': row.name}),
            icon: moreIcon(c),
            onSelected: onAction,
            itemBuilder: (_) => [
              PopupMenuItem(
                key: Key('row-edit'),
                value: 'edit',
                child: Text(tr('Edit')),
              ),
              if (!income)
                PopupMenuItem(
                  key: const Key('row-paid'),
                  value: row.paidOn == null ? 'paid' : 'unpaid',
                  child: Text(
                    row.paidOn == null
                        ? tr('Mark paid')
                        : tr('Mark as not paid'),
                  ),
                ),
              if (!income)
                PopupMenuItem(
                  key: Key('row-split'),
                  value: 'split',
                  child: Text(tr('Split this bill')),
                ),
              PopupMenuItem(
                key: const Key('row-delete'),
                value: 'delete',
                child: Text(tr('Delete'), style: TextStyle(color: c.danger)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
