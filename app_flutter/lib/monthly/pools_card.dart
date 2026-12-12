// The Budget Pools card on the Monthly tab (renderBudgetManager): each pool's
// swatch, name, tags, "spent of limit" line and bar for the month on screen,
// the Active switch and ⋯ (Edit, Delete with Undo); the "Start with" chips
// before the first pool, and "Copy overrides from last month". Figures come
// from lib/data/pools.dart, checked against the web app.
import 'package:material_ui/material_ui.dart';

import '../data/pools.dart';
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import 'pool_sheet.dart';
import '../widgets/tab_bits.dart';
import '../widgets/bubbles.dart';
import '../i18n.dart';

class PoolsCard extends StatelessWidget {
  const PoolsCard({
    super.key,
    required this.state,
    required this.month,
    required this.now,
    required this.onChanged,
    required this.say,
  });

  final DuitfulState state;
  final String month;
  final DateTime now;
  final VoidCallback onChanged;
  final void Function(String text, {SnackBarAction? action}) say;

  Json get _st => state.raw;

  Future<void> _open(
    BuildContext context, {
    String? id,
    String name = '',
  }) async {
    final r = await showPoolSheet(
      context,
      state: state,
      now: now,
      editId: id,
      name: name,
    );
    if (r != null) onChanged();
  }

  void _delete(String id) {
    final d = deletePool(_st, id);
    if (d == null) return;
    onChanged();
    say(
      d.toast,
      action: SnackBarAction(
        label: tr('Undo'),
        onPressed: () {
          d.undo(_st);
          onChanged();
        },
      ),
    );
  }

  void _copy() {
    final today = monthIso(now);
    final r = copyPoolOverrides(
      _st,
      today,
      pro: isPro(_st, now.millisecondsSinceEpoch),
    );
    switch (r) {
      case null:
        return;
      case PoolCopyGated():
        say(r.reason);
      case PoolCopied():
        onChanged();
        say(
          r.toast,
          action: SnackBarAction(
            label: tr('Undo'),
            onPressed: () {
              r.undo(_st);
              onChanged();
            },
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final card = poolsCard(_st, month, now);
    final today = monthIso(now);
    // The copy fills today's month, so it shows there, and only while there
    // is a limit to copy.
    final canCopy = month == today && overridesToCopy(_st, today).isNotEmpty;
    return LedgerCard(
      key: const Key('pools-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    tr('Budget Pools'),
                    style: DuitfulType.title(c).copyWith(fontSize: 17),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: tr('Add a budget pool'),
                excludeSemantics: true,
                child: AddButton(
                  key: const Key('add-pool'),
                  onPressed: () => _open(context),
                ),
              ),
            ],
          ),
          Text(kPoolsHint, style: DuitfulType.label(c, size: 12.5)),
          if (card.note != null) ...[
            const SizedBox(height: 6),
            Text(
              card.note!,
              key: const Key('pool-month-note'),
              style: DuitfulType.label(c, size: 12.5, color: c.ink2),
            ),
          ],
          const SizedBox(height: 4),
          for (final r in card.rows)
            _PoolRow(
              row: r,
              onActive: (on) {
                setPoolActive(_st, r.id, on);
                onChanged();
              },
              onEdit: () => _open(context, id: r.id),
              onDelete: () => _delete(r.id),
            ),
          if (card.over)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                kPoolOverNote,
                key: const Key('pool-over-note'),
                style: DuitfulType.label(c, size: 13, color: c.ink2),
              ),
            ),
          if (card.templates) ...[
            const SizedBox(height: 6),
            Text(tr('Start with:'), style: DuitfulType.label(c, size: 12.5)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final t in kPoolTemplates)
                  ActionChip(
                    key: Key('pool-template-$t'),
                    label: Text('+ $t'),
                    onPressed: () => _open(context, name: t),
                  ),
              ],
            ),
          ],
          if (canCopy) ...[
            const SizedBox(height: 8),
            DuitfulButton(
              key: const Key('pool-copy'),
              label: tr('Copy overrides from last month'),
              look: ButtonLook.ghost,
              onPressed: _copy,
            ),
          ],
        ],
      ),
    );
  }
}

class _PoolRow extends StatelessWidget {
  const _PoolRow({
    required this.row,
    required this.onActive,
    required this.onEdit,
    required this.onDelete,
  });

  final PoolRowView row;
  final ValueChanged<bool> onActive;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final color = poolColor(row.color);
    return Pebble(
      key: Key('pool-${row.id}'),
      classicPadding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      row.name,
                      key: Key('pool-name-${row.id}'),
                      style: DuitfulType.body(
                        c,
                        size: 15.5,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                    for (final t in row.tags) _Tag(t),
                  ],
                ),
              ),
              if (row.active != null) ...[
                Semantics(
                  toggled: row.active,
                  label: tr('Active: picked first for new spending'),
                  excludeSemantics: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tr('Active'),
                        style: DuitfulType.label(c, size: 12.5),
                      ),
                      Transform.scale(
                        scale: 0.8,
                        child: Switch.adaptive(
                          key: Key('pool-active-${row.id}'),
                          value: row.active!,
                          onChanged: onActive,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  key: Key('pool-menu-${row.id}'),
                  tooltip: row.moreLabel,
                  icon: moreIcon(c),
                  onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      key: Key('pool-edit'),
                      value: 'edit',
                      child: Text(tr('Edit')),
                    ),
                    PopupMenuItem(
                      key: const Key('pool-delete'),
                      value: 'delete',
                      child: Text(
                        tr('Delete'),
                        style: TextStyle(color: c.danger),
                      ),
                    ),
                  ],
                ),
              ] else
                const SizedBox(height: 44),
            ],
          ),
          Semantics(
            label: row.meta,
            excludeSemantics: true,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: row.fill.clamp(0, 1),
                minHeight: 6,
                color: row.over ? c.danger : color,
                backgroundColor: DuitfulColors.tint(c.line, 0.8),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            row.meta,
            key: Key('pool-meta-${row.id}'),
            style: DuitfulType.label(
              c,
              size: 12.5,
              weight: row.over ? FontWeight.w600 : FontWeight.w400,
              color: row.over ? c.danger : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: DuitfulColors.tint(c.line, 0.6),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(text, style: DuitfulType.label(c, size: 11)),
    );
  }
}
