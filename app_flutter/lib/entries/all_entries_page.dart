/// All entries (#tab-daily, renderDaily in app/script.js): this month's
/// total and count, the wallet filter, the filter box and every entry by
/// day, each with Edit, Split this bill and Delete (with Undo). The rows
/// and their words come from allEntriesView in lib/data/entries.dart.
library;

import '../kira/kira.dart' show Kira;

import 'package:material_ui/material_ui.dart';

import '../split/split_share_sheet.dart';
import '../split/split_sheet.dart';

import '../haptics.dart';

import '../widgets/glyphs.dart';

import '../add/sheet_parts.dart';
import '../data/entries.dart';
import '../data/money_out.dart' show Choice;
import '../data/state.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import '../widgets/motion.dart';
import '../widgets/sub_page.dart';
import 'entry_edit_sheet.dart';
import '../statement/statement_sheet.dart' show openStatementImport;
import '../widgets/tab_bits.dart';
import '../i18n.dart';

class AllEntriesPage extends StatefulWidget {
  const AllEntriesPage({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    this.onAdd,
    this.query = '',
  });

  final DuitfulState state;
  final DateTime now;

  /// After an edit, a delete or an Undo: the shell's upkeep and save.
  final VoidCallback onChanged;

  /// The empty state's "Add an entry": Money out.
  final VoidCallback? onAdd;

  /// The filter to open with (search's "Show all in All entries").
  final String query;

  @override
  State<AllEntriesPage> createState() => _AllEntriesPageState();
}

class _AllEntriesPageState extends State<AllEntriesPage> {
  late final _filter = TextEditingController(text: widget.query);
  String _wallet = '';
  int _limit = kEntriesPage;

  Json get _raw => widget.state.raw;

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  void _say(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  void _changed() {
    widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _edit(String id) async {
    final out = await showEntryEditSheet(
      context,
      state: widget.state,
      id: id,
      now: widget.now,
    );
    if (!mounted || out == null) return;
    switch (out) {
      case EntryEditOutcome.saved:
        _changed();
      case EntryEditOutcome.delete:
        _delete(id);
    }
  }

  void _delete(String id) {
    final done = deleteEntry(_raw, id);
    if (done == null) return;
    Haptics.medium();
    _changed();
    _say(
      done.toast,
      action: SnackBarAction(
        label: tr('Undo'),
        onPressed: () {
          done.undo(_raw);
          _changed();
        },
      ),
    );
  }

  Future<void> _split(String id) async {
    final entry = widget.state.dailyExpenses.firstWhere(
      (e) => e['id'] == id,
      orElse: () => <String, dynamic>{},
    );
    if (entry.isEmpty) return;
    final saved = await splitFromEntry(
      context,
      state: widget.state,
      now: widget.now,
      entry: entry,
    );
    if (saved == null || !mounted) return;
    _changed();
    _say(saved.toast);
    await showSplitShareSheet(
      context,
      state: widget.state,
      now: widget.now,
      target: ShareRequest('${saved.record['id']}'),
    );
    _changed();
  }

  void _act(EntryRow row, String action) {
    switch (action) {
      case 'edit':
        _edit(row.id);
      case 'split':
        _split(row.id);
      case 'delete':
        _delete(row.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final v = allEntriesView(
      _raw,
      widget.now,
      query: _filter.text,
      wallet: _wallet,
      limit: _limit,
    );
    return SubPage(
      key: const Key('all-entries'),
      title: tr('All entries'),
      children: [
        LedgerCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _Stat(
                      label: tr('This month'),
                      value: v.monthTotal,
                      valueKey: const Key('entries-month-total'),
                    ),
                  ),
                  Expanded(
                    child: _Stat(
                      label: tr('Entries'),
                      value: '${v.monthCount}',
                      valueKey: const Key('entries-month-count'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (v.walletFilter.isNotEmpty)
                LabelledField(
                  label: tr('Wallet'),
                  child: ChoiceField(
                    key: const Key('entries-wallet'),
                    value: v.wallet,
                    options: [
                      for (final (value, text) in v.walletFilter)
                        Choice(value, text),
                    ],
                    onChanged: (w) => setState(() {
                      _wallet = w;
                      _limit = kEntriesPage;
                    }),
                  ),
                ),
              if (v.empty != true) _filterBox(c),
              const SizedBox(height: 6),
              if (v.empty == true)
                _Empty(onAdd: widget.onAdd)
              else if (v.noMatch != null)
                _NoMatch(
                  text: v.noMatch!,
                  onClear: _filter.text.trim().isEmpty
                      ? null
                      : () => setState(() => _filter.clear()),
                )
              else ...[
                LandingRows(
                  // Filtering and showing more are other lists, not arrivals.
                  scope: (_filter.text, _wallet, _limit),
                  rows: [
                    for (final day in v.days) ...[
                      ('day:${day.date}', _DayHead(day: day)),
                      for (final row in day.rows)
                        (
                          row.id,
                          _EntryTile(
                            row: row,
                            onAction: (a) => _act(row, a),
                          ),
                        ),
                    ],
                  ],
                ),
                if (v.more.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DuitfulButton(
                    key: const Key('entries-more'),
                    label: v.more,
                    look: ButtonLook.ghost,
                    onPressed: () => setState(() => _limit += kEntriesPage),
                  ),
                ],
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        DuitfulButton(
          key: const Key('entries-stmt-import'),
          label: tr('Import bank statement'),
          look: ButtonLook.ghost,
          onPressed: _importStatement,
        ),
      ],
    );
  }

  /// #btn-stmt-import-daily: the new rows land in this list.
  Future<void> _importStatement() async {
    final toast = await openStatementImport(
      context,
      state: widget.state,
      now: () => widget.now,
      save: widget.onChanged,
    );
    if (!mounted || toast == null) return;
    widget.onChanged();
    setState(() {});
    _say(toast);
  }

  Widget _filterBox(DuitfulColors c) => TextField(
    key: const Key('entries-filter'),
    controller: _filter,
    autocorrect: false,
    enableSuggestions: false,
    textInputAction: TextInputAction.search,
    style: DuitfulType.body(c, size: 15.2),
    onChanged: (_) => setState(() => _limit = kEntriesPage),
    decoration: fieldBox(c, hint: tr('Filter entries…')).copyWith(
      prefixIcon: uiIcon(
        c,
        Glyph.search,
        Icons.search,
        color: c.muted,
        size: 20,
      ),
      suffixIcon: _filter.text.isEmpty
          ? null
          : IconButton(
              key: const Key('entries-filter-clear'),
              tooltip: tr('Clear search'),
              icon: uiIcon(
                c,
                Glyph.close,
                Icons.close,
                color: c.muted,
                size: 18,
              ),
              onPressed: () => setState(() => _filter.clear()),
            ),
    ),
  );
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
        Text(
          value,
          key: valueKey,
          style: DuitfulType.figure(c, size: 18, weight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _DayHead extends StatelessWidget {
  const _DayHead({required this.day});
  final EntryDay day;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      key: Key('entries-day-${day.date}'),
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Semantics(
        header: true,
        child: Row(
          children: [
            Expanded(
              child: Text(
                day.label,
                style: DuitfulType.label(
                  c,
                  size: 12.8,
                  weight: FontWeight.w600,
                  color: c.ink2,
                ),
              ),
            ),
            Text(
              day.total,
              style: DuitfulType.figure(c, size: 13.5, color: c.ink2),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.row, required this.onAction});
  final EntryRow row;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Container(
      key: Key('entry-${row.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: c.line, width: hairline),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final p in row.pills) _Pill(pill: p),
                if (row.note.isNotEmpty)
                  Text(
                    row.note,
                    overflow: TextOverflow.ellipsis,
                    style: DuitfulType.body(c, size: 14.4),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                row.amount,
                style: DuitfulType.figure(
                  c,
                  size: 15,
                  color: row.saving ? c.gain : c.text,
                ),
              ),
              if (row.fx != null)
                Text(row.fx!, style: DuitfulType.label(c, size: 11)),
            ],
          ),
          PopupMenuButton<String>(
            key: Key('entry-menu-${row.id}'),
            tooltip: tr('More actions for {name}', {'name': row.label}),
            icon: moreIcon(c),
            onSelected: onAction,
            itemBuilder: (_) => [
              PopupMenuItem(
                key: Key('entry-edit'),
                value: 'edit',
                child: Text(tr('Edit')),
              ),
              if (row.canSplit)
                PopupMenuItem(
                  key: Key('entry-split'),
                  value: 'split',
                  child: Text(tr('Split this bill')),
                ),
              PopupMenuItem(
                key: const Key('entry-delete'),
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

/// The web's pills, each saying what it is to a screen reader and on a
/// long press, instead of a legend to open.
class _Pill extends StatelessWidget {
  const _Pill({required this.pill});
  final EntryPill pill;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final (Color fg, Color bg, Color edge, String what) = switch (pill.kind) {
      PillKind.category => (
        c.primary,
        DuitfulColors.tint(c.primary, 0.10),
        DuitfulColors.tint(c.primary, 0.25),
        'Category',
      ),
      PillKind.debt => (
        c.text,
        DuitfulColors.tint(c.primary, 0.08),
        DuitfulColors.tint(c.primary, 0.40),
        tr('Debt payment'),
      ),
      PillKind.saving => (
        c.gain,
        DuitfulColors.tint(c.gain, 0.08),
        DuitfulColors.tint(c.gain, 0.40),
        tr('Savings deposit'),
      ),
      PillKind.card => (
        c.primary,
        DuitfulColors.tint(c.primary, 0.08),
        DuitfulColors.tint(c.primary, 0.40),
        tr('Charged to this card'),
      ),
      PillKind.wallet => (
        c.muted,
        Colors.transparent,
        DuitfulColors.tint(c.muted, 0.40),
        'Wallet',
      ),
    };
    return Tooltip(
      message: what,
      child: Semantics(
        label: '$what: ${pill.text.replaceFirst(RegExp(r'^[↓↑◈] '), '')}',
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: DuitfulSpace.s8,
            vertical: DuitfulSpace.s4,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: DuitfulRadii.pillAll,
            border: Border.all(color: edge, width: hairline),
          ),
          child: Text(
            pill.text,
            style: DuitfulType.label(
              c,
              size: 11.8,
              weight: FontWeight.w500,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({this.onAdd});
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      key: const Key('entries-empty'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          const Kira(key: Key('entries-empty-kira'), width: 48, idle: true),
          const SizedBox(height: 8),
          Text(tr('No entries yet'), style: DuitfulType.title(c)),
          const SizedBox(height: 4),
          Text(
            tr('Log a spend to see it here.'),
            textAlign: TextAlign.center,
            style: DuitfulType.label(c),
          ),
          if (onAdd != null) ...[
            const SizedBox(height: 10),
            DuitfulButton(
              key: const Key('entries-empty-add'),
              label: tr('Add an entry'),
              onPressed: onAdd!,
            ),
          ],
        ],
      ),
    );
  }
}

class _NoMatch extends StatelessWidget {
  const _NoMatch({required this.text, this.onClear});
  final String text;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        children: [
          Text(
            text,
            key: const Key('entries-no-match'),
            textAlign: TextAlign.center,
            style: DuitfulType.label(c, size: 14.4),
          ),
          if (onClear != null)
            LinkButton(
              key: const Key('entries-no-match-clear'),
              label: tr('Clear search'),
              onTap: onClear!,
            ),
        ],
      ),
    );
  }
}
