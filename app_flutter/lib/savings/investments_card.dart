// The Savings tab's Investments card (#investments-card): the total, the
// invested / net worth line, the free count, the money-weighted return and
// yield on cost, the dividend line, the per-account rows and each holding
// with Top up / Update value / Dividend and ⋯ (Edit, Delete with Undo).
// Every figure and line comes from lib/data/investments.dart.
import 'package:material_ui/material_ui.dart';

import '../data/investments.dart';
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import 'holding_sheet.dart';
import 'invest_action_sheet.dart';
import '../widgets/tab_bits.dart';
import '../widgets/bubbles.dart';
import '../i18n.dart';
import '../pro/ai_cloud.dart' show aiCloudAllowed;
import 'fund_sheet.dart' show showFundSheet;

class InvestmentsCard extends StatelessWidget {
  const InvestmentsCard({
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

  Future<void> _add(BuildContext context) async {
    final toast = await showHoldingSheet(context, state: state, now: now);
    if (toast == null) return;
    onChanged();
    if (toast.isNotEmpty) say(toast);
  }

  Future<void> _readFund(BuildContext context) async {
    final toast = await showFundSheet(
      context,
      state: state,
      now: now,
      save: onChanged,
    );
    if (toast == null) return;
    onChanged();
    say(toast);
  }

  Future<void> _edit(BuildContext context, String id) async {
    final r = await showHoldingSheet(
      context,
      state: state,
      now: now,
      editId: id,
    );
    if (r != null) onChanged();
  }

  Future<void> _act(BuildContext context, String id, InvestAction a) async {
    final toast = await showInvestActionSheet(
      context,
      state: state,
      now: now,
      id: id,
      action: a,
    );
    if (toast == null) return;
    onChanged();
    say(toast);
  }

  void _delete(String id) {
    final d = deleteInvestment(_st, id);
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

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final card = investCard(
      _st,
      now,
      pro: isPro(_st, now.millisecondsSinceEpoch),
    );
    final perf = card.perf;
    return LedgerCard(
      key: const Key('investments-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    tr('Investments'),
                    style: DuitfulType.title(c).copyWith(fontSize: 17),
                  ),
                ),
              ),
              if (card.rows.isNotEmpty)
                Text(
                  card.total,
                  key: const Key('invest-total'),
                  style: DuitfulType.figure(
                    c,
                    size: 15,
                    weight: FontWeight.w600,
                  ),
                ),
              Semantics(
                button: true,
                label: tr('Add an investment holding'),
                excludeSemantics: true,
                child: AddButton(
                  key: const Key('add-holding'),
                  onPressed: () => _add(context),
                ),
              ),
            ],
          ),
          if (card.networth != null)
            Text(
              card.networth!,
              key: const Key('invest-networth'),
              style: DuitfulType.label(c, size: 12.5),
            ),
          if (card.freeCount != null)
            Text(
              card.freeCount!,
              key: const Key('invest-free-count'),
              style: DuitfulType.label(c, size: 12.5),
            ),
          // Kira AI+ only: read a fund statement into a holding or a goal.
          if (aiCloudAllowed(_st, now.millisecondsSinceEpoch))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: DuitfulButton(
                  key: const Key('btn-fund-read'),
                  label:
                      'AI+ · ${tr('Read an EPF, ASB or Tabung Haji statement')}',
                  look: ButtonLook.ghost,
                  onPressed: () => _readFund(context),
                ),
              ),
            ),
          if (card.rows.isEmpty)
            Padding(
              key: const Key('invest-empty'),
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  Text(
                    kInvestEmpty,
                    textAlign: TextAlign.center,
                    style: DuitfulType.label(c),
                  ),
                  const SizedBox(height: 10),
                  DuitfulButton(
                    key: const Key('invest-empty-add'),
                    label: tr('Add a holding'),
                    look: ButtonLook.ghost,
                    onPressed: () => _add(context),
                  ),
                ],
              ),
            ),
          if (perf != null) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Stat(
                    key: const Key('invest-mwr'),
                    label: tr('Return (money-weighted)'),
                    value: perf.mwr,
                    color: _tone(c, perf.mwrTone),
                    sub: perf.mwrSub,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Stat(
                    key: const Key('invest-yoc'),
                    label: tr('Yield on cost'),
                    value: perf.yoc,
                    sub: perf.yocSub,
                  ),
                ),
              ],
            ),
          ],
          if (card.dividendLine != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                card.dividendLine!,
                key: const Key('invest-dividend-line'),
                style: DuitfulType.label(c, size: 12.5),
              ),
            ),
          if (card.accounts != null) ...[
            const SizedBox(height: 8),
            for (final (name, count, total) in card.accounts!)
              Padding(
                key: Key('invest-account-$name'),
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(name),
                        style: DuitfulType.body(c, size: 14),
                      ),
                    ),
                    Text(count, style: DuitfulType.label(c, size: 12.5)),
                    const SizedBox(width: 10),
                    Text(total, style: DuitfulType.figure(c, size: 14)),
                  ],
                ),
              ),
          ],
          if (card.rows.isNotEmpty) const SizedBox(height: 4),
          for (final r in card.rows)
            _HoldingTile(
              row: r,
              onAction: (a) => _act(context, r.id, a),
              onEdit: () => _edit(context, r.id),
              onDelete: () => _delete(r.id),
            ),
        ],
      ),
    );
  }
}

Color? _tone(DuitfulColors c, String? tone) => switch (tone) {
  'pos' => c.gain,
  'neg' => c.danger,
  _ => null,
};

class _Stat extends StatelessWidget {
  const _Stat({
    super.key,
    required this.label,
    required this.value,
    required this.sub,
    this.color,
  });

  final String label;
  final String value;
  final String sub;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      label: '$label: $value, $sub',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: DuitfulType.label(c, size: 12)),
          Text(
            value,
            style: DuitfulType.figure(
              c,
              size: 19,
              weight: FontWeight.w600,
              color: color ?? c.text,
            ),
          ),
          Text(sub, style: DuitfulType.label(c, size: 12)),
        ],
      ),
    );
  }
}

class _HoldingTile extends StatelessWidget {
  const _HoldingTile({
    required this.row,
    required this.onAction,
    required this.onEdit,
    required this.onDelete,
  });

  final InvestRowView row;
  final ValueChanged<InvestAction> onAction;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final tone = _tone(c, row.retTone);
    Widget act(String label, InvestAction a, String key) => TextButton(
      key: Key('holding-$key-${row.id}'),
      onPressed: () => onAction(a),
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 40),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      child: Text(label),
    );
    return Pebble(
      key: Key('holding-${row.id}'),
      classicPadding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              RowBubble(name: row.name),
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  children: [
                    Text(
                      row.name,
                      key: Key('holding-name-${row.id}'),
                      style: DuitfulType.body(
                        c,
                        size: 15.5,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      tr(row.account),
                      style: DuitfulType.label(c, size: 12, color: c.ink2),
                    ),
                    if (row.zakat)
                      Semantics(
                        label: tr('Counted in your zakat base'),
                        excludeSemantics: true,
                        child: Text(
                          '●',
                          key: Key('holding-zakat-${row.id}'),
                          style: DuitfulType.label(c, size: 10, color: c.gain),
                        ),
                      ),
                  ],
                ),
              ),
              Text(
                row.value,
                key: Key('holding-value-${row.id}'),
                style: DuitfulType.figure(c, size: 15, weight: FontWeight.w600),
              ),
              PopupMenuButton<String>(
                key: Key('holding-menu-${row.id}'),
                tooltip: tr('More actions for {name}', {'name': row.name}),
                icon: moreIcon(c),
                onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: const Key('holding-edit'),
                    value: 'edit',
                    child: Semantics(
                      label: row.editLabel,
                      excludeSemantics: true,
                      child: Text(tr('Edit')),
                    ),
                  ),
                  PopupMenuItem(
                    key: const Key('holding-delete'),
                    value: 'delete',
                    child: Semantics(
                      label: row.deleteLabel,
                      excludeSemantics: true,
                      child: Text(
                        tr('Delete'),
                        style: TextStyle(color: c.danger),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          Text(
            row.meta.join(' · '),
            key: Key('holding-meta-${row.id}'),
            style: DuitfulType.label(c, size: 12.5),
          ),
          Text.rich(
            key: Key('holding-return-${row.id}'),
            TextSpan(
              children: [
                TextSpan(
                  text: row.ret,
                  style: tone == null ? null : TextStyle(color: tone),
                ),
                // Why there's no figure; a figure explains itself.
                if (row.retNote != kReturnNoteOk)
                  TextSpan(text: ' · ${row.retNote}'),
              ],
            ),
            style: DuitfulType.label(c, size: 12.5),
          ),
          Wrap(
            children: [
              act(tr('Top up'), InvestAction.topUp, 'topup'),
              act(tr('Update value'), InvestAction.revalue, 'revalue'),
              act('Dividend', InvestAction.dividend, 'dividend'),
            ],
          ),
        ],
      ),
    );
  }
}
