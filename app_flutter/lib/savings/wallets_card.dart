// The Savings tab's Wallets card (#wallets-card in app/index.html), each
// wallet's detail sheet, the add / edit sheet, Move money and Adjust to
// actual (app/wallets.js). Every figure and line comes from
// lib/data/wallets.dart.
//
// Better than the web: a move or balance date can't be after today; an
// adjustment with nothing typed says so; Archive and the ✕ on a move have
// Undo; the detail sheet says when older movements aren't listed.
// "Import statement" opens statement import into that wallet; the bank-alert link is
// kept but not shown until bank alerts are read (Android).
import '../pro/paywall_sheet.dart' show GateNote;
import '../pro/pro.dart' show PaywallFeature;
import '../statement/statement_sheet.dart' show openStatementImport;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/glyphs.dart';

import '../add/sheet_parts.dart';
import '../data/money_out.dart' show Choice;
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../data/wallets.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import '../widgets/tab_bits.dart';
import '../widgets/bubbles.dart';
import '../i18n.dart';

typedef Say = void Function(String text, {SnackBarAction? action});

class WalletsCard extends StatefulWidget {
  const WalletsCard({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    required this.say,
  });

  final DuitfulState state;
  final DateTime now;
  final VoidCallback onChanged;
  final Say say;

  @override
  State<WalletsCard> createState() => _WalletsCardState();
}

enum _Next { move, adjust, import, edit }

class _WalletsCardState extends State<WalletsCard> {
  bool _showArchived = false;

  Json get _st => widget.state.raw;
  bool get _pro => isPro(_st, widget.now.millisecondsSinceEpoch);

  /// True when the wallet was archived (its toast, with Undo, is showing).
  Future<bool> _edit(String? id) async {
    final toast = await showDuitfulSheet<String>(
      context,
      (_) => WalletSheet(
        state: widget.state,
        now: widget.now,
        editId: id,
        say: widget.say,
        onChanged: widget.onChanged,
      ),
    );
    if (toast == null) return false;
    widget.onChanged();
    if (toast.isNotEmpty) widget.say(toast);
    return toast.isEmpty;
  }

  Future<void> _move(String from) async {
    final toast = await showDuitfulSheet<String>(
      context,
      (_) => WalletMoveSheet(state: widget.state, now: widget.now, from: from),
    );
    if (toast == null) return;
    widget.onChanged();
    widget.say(toast);
  }

  Future<void> _adjust(String id) async {
    final toast = await showDuitfulSheet<String>(
      context,
      (_) => WalletAdjustSheet(state: widget.state, now: widget.now, id: id),
    );
    if (toast == null) return;
    widget.onChanged();
    if (toast.isNotEmpty) widget.say(toast);
  }

  /// Import statement (walletImportStatement): straight into [id] when given.
  Future<void> _import(String id) async {
    final toast = await openStatementImport(
      context,
      state: widget.state,
      now: () => widget.now,
      save: widget.onChanged,
      walletId: id,
    );
    if (toast == null) return;
    widget.onChanged();
    widget.say(toast);
  }

  /// The detail sheet; what it asks for opens next, then it comes back.
  Future<void> _open(String id) async {
    while (true) {
      if (!mounted || walletById(_st, id) == null) return;
      final next = await showDuitfulSheet<_Next>(
        context,
        (_) => WalletDetailSheet(
          state: widget.state,
          now: widget.now,
          id: id,
          onChanged: widget.onChanged,
          say: widget.say,
        ),
      );
      if (next == null || !mounted) return;
      switch (next) {
        case _Next.move:
          await _move(id);
        case _Next.adjust:
          await _adjust(id);
        case _Next.import:
          await _import(id);
          return;
        case _Next.edit:
          // Archived: back to the card, where its Undo can be reached.
          if (await _edit(id)) return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final card = walletsCard(_st, widget.now, pro: _pro);
    final archived = card.archivedRows;
    return LedgerCard(
      key: const Key('wallets-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    tr('Wallets'),
                    style: DuitfulType.title(c).copyWith(fontSize: 17),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: tr('Add a wallet'),
                excludeSemantics: true,
                child: AddButton(
                  key: const Key('add-wallet'),
                  onPressed: () => _edit(null),
                ),
              ),
            ],
          ),
          if (card.freeCount != null)
            Text(
              card.freeCount!,
              key: const Key('wallet-free-count'),
              style: DuitfulType.label(c, size: 12.5),
            ),
          if (card.rows.isEmpty && archived.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                kWalletsEmpty,
                key: const Key('wallets-empty'),
                style: DuitfulType.label(c),
              ),
            ),
          for (final r in [...card.rows, if (_showArchived) ...archived])
            _row(c, r),
          if (card.total != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                card.total!,
                key: const Key('wallets-total'),
                textAlign: TextAlign.right,
                style: DuitfulType.body(
                  c,
                  size: 14,
                ).copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          if (card.canMove)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  DuitfulButton(
                    key: const Key('wallet-move'),
                    label: tr('Move money'),
                    look: ButtonLook.ghost,
                    onPressed: () => _move(''),
                  ),
                  const SizedBox(width: 8),
                  DuitfulButton(
                    key: const Key('wallet-import'),
                    label: tr('Import statement'),
                    look: ButtonLook.ghost,
                    onPressed: () => _import(''),
                  ),
                ],
              ),
            ),
          if (archived.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('wallets-archived-toggle'),
                onPressed: () => setState(() => _showArchived = !_showArchived),
                child: Text(
                  _showArchived
                      ? tr('Hide archived')
                      : tr('Show {n} archived', {'n': archived.length}),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(DuitfulColors c, WalletRowView r) => Semantics(
    key: Key('wallet-${r.id}'),
    button: true,
    label:
        '${r.name}, ${r.sub}${r.archived ? ', ${tr('Archived')}' : ''}, ${r.bal}',
    excludeSemantics: true,
    child: InkWell(
      onTap: () => _open(r.id),
      borderRadius: BorderRadius.circular(10),
      child: Pebble(
        classicPadding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            RowBubble(name: r.name),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.name,
                    key: Key('wallet-name-${r.id}'),
                    style: DuitfulType.body(
                      c,
                      size: 15,
                    ).copyWith(color: r.archived ? c.muted : null),
                  ),
                  Text(
                    r.archived ? '${r.sub} · ${tr('Archived')}' : r.sub,
                    key: Key('wallet-sub-${r.id}'),
                    style: DuitfulType.label(c, size: 12.5),
                  ),
                ],
              ),
            ),
            Text(
              r.bal,
              key: Key('wallet-bal-${r.id}'),
              style: DuitfulType.figure(
                c,
                size: 15,
                weight: FontWeight.w600,
              ).copyWith(color: r.neg ? c.danger : null),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The detail sheet: balance, what moved it, Move money / Adjust / Edit.
class WalletDetailSheet extends StatefulWidget {
  const WalletDetailSheet({
    super.key,
    required this.state,
    required this.now,
    required this.id,
    required this.onChanged,
    required this.say,
  });

  final DuitfulState state;
  final DateTime now;
  final String id;
  final VoidCallback onChanged;
  final Say say;

  @override
  State<WalletDetailSheet> createState() => _WalletDetailSheetState();
}

class _WalletDetailSheetState extends State<WalletDetailSheet> {
  Json get _st => widget.state.raw;

  /// The last ✕, with its Undo in the sheet (a snackbar would sit behind it).
  WalletMoveDeleted? _deleted;

  void _delete(String ref) {
    final r = deleteWalletMove(_st, ref);
    if (r == null) return;
    setState(() => _deleted = r);
    widget.onChanged();
  }

  void _undo() {
    _deleted?.undo(_st);
    setState(() => _deleted = null);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final d = walletDetail(_st, widget.id, widget.now);
    if (d == null) return const SizedBox.shrink();
    return SheetFrame(
      key: const Key('wallet-detail'),
      title: d.title,
      closeKey: const Key('wallet-detail-close'),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                d.sub,
                key: const Key('wallet-detail-sub'),
                style: DuitfulType.label(c),
              ),
            ),
            Text(
              d.bal,
              key: const Key('wallet-detail-bal'),
              style: DuitfulType.figure(c, size: 22, weight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (d.actions)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DuitfulButton(
                key: const Key('wallet-detail-move'),
                label: tr('Move money'),
                look: ButtonLook.ghost,
                onPressed: () => Navigator.of(context).pop(_Next.move),
              ),
              DuitfulButton(
                key: const Key('wallet-detail-adjust'),
                label: tr('Adjust to actual'),
                look: ButtonLook.ghost,
                onPressed: () => Navigator.of(context).pop(_Next.adjust),
              ),
              DuitfulButton(
                key: const Key('wallet-detail-import'),
                label: tr('Import statement'),
                look: ButtonLook.ghost,
                onPressed: () => Navigator.of(context).pop(_Next.import),
              ),
            ],
          ),
        const SizedBox(height: 8),
        if (_deleted != null)
          Container(
            key: const Key('wallet-deleted'),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              color: DuitfulColors.tint(c.muted, 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _deleted!.toast,
                    style: DuitfulType.body(c, size: 14),
                  ),
                ),
                TextButton(
                  key: const Key('wallet-undo'),
                  onPressed: _undo,
                  child: Text(tr('Undo')),
                ),
              ],
            ),
          ),
        for (final (i, r) in d.rows.indexed)
          Padding(
            key: Key('wallet-flow-$i'),
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.label, style: DuitfulType.body(c, size: 14)),
                      Text(r.date, style: DuitfulType.label(c, size: 12)),
                    ],
                  ),
                ),
                Text(
                  r.amount,
                  style: DuitfulType.figure(
                    c,
                    size: 14,
                    weight: FontWeight.w600,
                  ).copyWith(color: r.isIn ? c.gain : null),
                ),
                if (r.deleteRef != null)
                  IconButton(
                    key: Key('wallet-flow-delete-${r.deleteRef}'),
                    tooltip: tr('Delete'),
                    icon: uiIcon(
                      c,
                      Glyph.close,
                      Icons.close,
                      size: 18,
                      color: c.muted,
                    ),
                    onPressed: () => _delete(r.deleteRef!),
                  ),
              ],
            ),
          ),
        if (d.more > 0)
          Text(
            tr('Showing the latest {n}. {m} older not listed.', {
              'n': kWalletHistoryMax,
              'm': d.more,
            }),
            key: const Key('wallet-detail-more'),
            style: DuitfulType.label(c, size: 12),
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            DuitfulButton(
              key: const Key('wallet-detail-edit'),
              label: tr('Edit'),
              look: ButtonLook.ghost,
              onPressed: () => Navigator.of(context).pop(_Next.edit),
            ),
            const Spacer(),
            DuitfulButton(
              key: const Key('wallet-detail-done'),
              label: tr('Done'),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ],
    );
  }
}

/// "Add a wallet" / "Edit wallet": resolves with the toast ('' after an
/// archive, whose toast it shows itself), or null.
class WalletSheet extends StatefulWidget {
  const WalletSheet({
    super.key,
    required this.state,
    required this.now,
    required this.editId,
    required this.say,
    required this.onChanged,
  });

  final DuitfulState state;
  final DateTime now;
  final String? editId;
  final Say say;
  final VoidCallback onChanged;

  @override
  State<WalletSheet> createState() => _WalletSheetState();
}

class _WalletSheetState extends State<WalletSheet> {
  Json get _st => widget.state.raw;
  bool get _pro => isPro(_st, widget.now.millisecondsSinceEpoch);
  bool get _editing => widget.editId != null;
  late final WalletDraft _f = WalletDraft.of(_st, widget.editId, widget.now);
  late final _name = TextEditingController(text: _f.name);
  late final _opening = TextEditingController(text: _f.opening);
  final _nameFocus = FocusNode();
  late bool _more = walletMoreOpen(_st, widget.editId, widget.now);
  late String? _gate = _editing ? null : walletGate(_st, pro: _pro);
  Map<String, String> _errors = const {};

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _pick(String id) {
    _f.name = _name.text;
    _f.pick(id);
    setState(() {
      _name.text = _f.name;
      _errors = {..._errors}..remove('name');
    });
    if (_f.name.trim().isEmpty) _nameFocus.requestFocus();
  }

  void _save() {
    _f
      ..name = _name.text
      ..opening = _opening.text;
    final r = saveWallet(_st, _f, widget.now, id: widget.editId, pro: _pro);
    switch (r) {
      case WalletSaved():
        Navigator.of(context).pop(r.toast);
      case WalletGated():
        setState(() => _gate = r.reason);
      case WalletRefused():
        setState(() {
          _errors = r.errors;
          if (r.errors.containsKey('date')) _more = true;
        });
        if (r.errors.containsKey('name')) _nameFocus.requestFocus();
    }
  }

  void _archive() {
    final w = walletById(_st, widget.editId);
    if (w == null) return;
    final r = setWalletArchived(
      _st,
      widget.editId!,
      w['archived'] != true,
      pro: _pro,
    );
    switch (r) {
      case WalletArchived():
        Navigator.of(context).pop('');
        widget.say(
          r.toast,
          action: SnackBarAction(
            label: tr('Undo'),
            onPressed: () {
              r.undo(_st);
              widget.onChanged();
            },
          ),
        );
      case WalletArchiveGated():
        setState(() => _gate = r.reason);
      case null:
        break;
    }
  }

  Future<void> _askBank() async {
    await Clipboard.setData(ClipboardData(text: walletAskBankText(_name.text)));
    widget.say(
      tr('Copied. Email it to {to} and we’ll add your bank.', {
        'to': kAskBankTo,
      }),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_f.date) ?? widget.now,
      firstDate: DateTime(2000),
      // Entries from that day count; a later day hasn't happened yet.
      lastDate: widget.now,
    );
    if (picked != null) {
      setState(() {
        _f.date = dayIso(picked);
        _errors = {..._errors}..remove('date');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final cur = widget.state.currency;
    final w = walletById(_st, widget.editId);
    final free = walletFreeCount(_st, pro: _pro);
    return SheetFrame(
      key: const Key('wallet-sheet'),
      title: _editing ? tr('Edit wallet') : tr('Add a wallet'),
      closeKey: const Key('wallet-close'),
      children: [
        if (_gate != null)
          GateNote(
            text: _gate!,

            textKey: const Key('wallet-gate'),

            feature: PaywallFeature.wallets,
          ),
        LabelledField(
          label: tr('Bank or e-wallet'),
          child: _ProviderField(value: _f.provider, onChanged: _pick),
        ),
        LabelledField(
          label: tr('Name'),
          child: TextField(
            key: const Key('wallet-name'),
            controller: _name,
            focusNode: _nameFocus,
            maxLength: kWalletNameMax,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) {
              if (_errors.containsKey('name')) {
                setState(() => _errors = {..._errors}..remove('name'));
              }
            },
            style: DuitfulType.body(c, size: 15.2),
            decoration: fieldBox(c, error: _errors['name']).copyWith(
              counterText: '',
              helperText: tr('Change it if you like, e.g. Maybank savings.'),
            ),
          ),
        ),
        if (_f.provider == 'other')
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('wallet-ask-bank'),
              onPressed: _askBank,
              child: Text(tr('Ask us to add your bank')),
            ),
          ),
        LabelledField(
          label: '${tr("What's in it now (")}$cur)',
          child: TextField(
            key: const Key('wallet-opening'),
            controller: _opening,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(r'^[-−]?\d{0,9}(\.\d{0,2})?'),
              ),
            ],
            onChanged: (_) {
              if (_errors.containsKey('opening')) {
                setState(() => _errors = {..._errors}..remove('opening'));
              }
            },
            style: DuitfulType.body(c, size: 15.2),
            decoration: fieldBox(c, error: _errors['opening']).copyWith(
              helperText: tr(
                'Entries from that day on add to it or take from it.',
              ),
              helperMaxLines: 2,
            ),
          ),
        ),
        MoreToggle(
          key: const Key('wallet-more'),
          open: _more,
          label: tr('More'),
          onTap: () => setState(() => _more = !_more),
        ),
        if (_more) ...[
          LabelledField(
            label: tr('Balance on'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PickerField(
                  key: const Key('wallet-date'),
                  label: tr('Balance on'),
                  text: dayLabel(_f.date),
                  onTap: _pickDate,
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4),
                  child: Text(
                    _errors['date'] ??
                        tr('Pick an earlier date to count entries since then.'),
                    style: DuitfulType.label(
                      c,
                      size: 12,
                      color: _errors.containsKey('date') ? c.danger : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
          LabelledField(
            label: tr('Type'),
            child: ChoiceField(
              key: const Key('wallet-type'),
              value: _f.type,
              options: [
                for (final t in kWalletTypes) Choice(t, walletTypeLabel(t)),
              ],
              onChanged: (v) => setState(() => _f.type = v),
            ),
          ),
        ],
        if (free != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(free, style: DuitfulType.label(c, size: 12.5)),
          ),
        Row(
          children: [
            if (w != null)
              DuitfulButton(
                key: const Key('wallet-archive'),
                label: w['archived'] == true ? tr('Bring back') : 'Archive',
                look: ButtonLook.ghost,
                onPressed: _archive,
              ),
            const Spacer(),
            DuitfulButton(
              key: const Key('wallet-save'),
              label: tr('Save'),
              onPressed: _save,
            ),
          ],
        ),
      ],
    );
  }
}

/// The bank or e-wallet list: Cash, banks, e-wallets, pay later, Other.
class _ProviderField extends StatelessWidget {
  const _ProviderField({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    DropdownMenuItem<String> head(String label) => DropdownMenuItem(
      enabled: false,
      value: '#$label',
      child: Text(label, style: DuitfulType.label(c, size: 12)),
    );
    DropdownMenuItem<String> item(String v, String label) => DropdownMenuItem(
      value: v,
      child: Text(label, overflow: TextOverflow.ellipsis),
    );
    final items = <DropdownMenuItem<String>>[
      item('', tr('Choose your bank or e-wallet')),
      item('cash', 'Cash'),
      for (final (type, label) in [
        ('bank', 'Banks'),
        ('ewallet', 'E-wallets'),
        ('card', tr('Pay later')),
      ]) ...[
        if (kBrands.any((b) => b.type == type)) head(label),
        for (final b in kBrands.where((b) => b.type == type))
          item(b.id, b.name),
      ],
      item('other', tr('Other (not listed)')),
    ];
    final known = items.any((i) => i.value == value && i.enabled);
    return DropdownButtonFormField<String>(
      key: const Key('wallet-provider'),
      initialValue: known ? value : '',
      isExpanded: true,
      decoration: fieldBox(c),
      style: DuitfulType.body(c, size: 15.2),
      dropdownColor: c.card,
      items: items,
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}

/// Move money: resolves with the toast, or null.
class WalletMoveSheet extends StatefulWidget {
  const WalletMoveSheet({
    super.key,
    required this.state,
    required this.now,
    required this.from,
  });

  final DuitfulState state;
  final DateTime now;
  final String from;

  @override
  State<WalletMoveSheet> createState() => _WalletMoveSheetState();
}

class _WalletMoveSheetState extends State<WalletMoveSheet> {
  Json get _st => widget.state.raw;
  late final _start = walletMoveStart(_st, widget.from);
  late String _from = _start.from;
  late String _to = _start.to;
  late String _date = dayIso(widget.now);
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _amountFocus = FocusNode();
  bool _more = false;
  Map<String, String> _errors = const {};

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  List<Choice> _options(String selected) {
    final cur = walletById(_st, selected);
    return [
      Choice('', tr('Outside your wallets')),
      for (final w in activeWallets(_st))
        Choice(w['id'] as String, w['name'] as String),
      if (cur != null && cur['archived'] == true)
        Choice(cur['id'] as String, cur['name'] as String),
    ];
  }

  void _save() {
    final r = walletMove(
      _st,
      widget.now,
      from: _from,
      to: _to,
      amount: _amount.text,
      date: _date,
      note: _note.text,
    );
    switch (r) {
      case WalletMoved():
        Navigator.of(context).pop(r.toast);
      case WalletMoveRefused():
        setState(() {
          _errors = r.errors;
          if (r.errors.containsKey('date')) _more = true;
        });
        if (r.errors.containsKey('amount')) _amountFocus.requestFocus();
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date) ?? widget.now,
      firstDate: DateTime(2000),
      // A move that's happened: today at the latest.
      lastDate: widget.now,
    );
    if (picked != null) setState(() => _date = dayIso(picked));
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final cur = widget.state.currency;
    return SheetFrame(
      key: const Key('wallet-move-sheet'),
      title: tr('Move money'),
      closeKey: const Key('wallet-move-close'),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            tr('Not counted as spending or income.'),
            style: DuitfulType.label(c),
          ),
        ),
        LabelledField(
          label: tr('From'),
          child: ChoiceField(
            key: const Key('wallet-move-from'),
            value: _from,
            options: _options(_from),
            onChanged: (v) => setState(() {
              _from = v;
              _errors = {..._errors}..remove('to');
            }),
          ),
        ),
        LabelledField(
          label: tr('To'),
          child: ChoiceField(
            key: const Key('wallet-move-to'),
            value: _to,
            options: _options(_to),
            onChanged: (v) => setState(() {
              _to = v;
              _errors = {..._errors}..remove('to');
            }),
          ),
        ),
        if (_errors['to'] != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _errors['to']!,
              key: const Key('wallet-move-error'),
              style: DuitfulType.label(c, color: c.danger),
            ),
          ),
        LabelledField(
          label: tr('Amount ({cur})', {'cur': cur}),
          child: TextField(
            key: const Key('wallet-move-amount'),
            controller: _amount,
            focusNode: _amountFocus,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(r'^\d{0,9}(\.\d{0,2})?'),
              ),
            ],
            onChanged: (_) {
              if (_errors.containsKey('amount')) {
                setState(() => _errors = {..._errors}..remove('amount'));
              }
            },
            style: DuitfulType.body(c, size: 15.2),
            decoration: fieldBox(c, error: _errors['amount']),
          ),
        ),
        MoreToggle(
          key: const Key('wallet-move-more'),
          open: _more,
          label: tr('More'),
          onTap: () => setState(() => _more = !_more),
        ),
        if (_more) ...[
          LabelledField(
            label: tr('Date'),
            child: PickerField(
              key: const Key('wallet-move-date'),
              label: tr('Date'),
              text: dayLabel(_date),
              onTap: _pickDate,
            ),
          ),
          LabelledField(
            label: tr('Note'),
            child: TextField(
              key: const Key('wallet-move-note'),
              controller: _note,
              maxLength: 80,
              style: DuitfulType.body(c, size: 15.2),
              decoration: fieldBox(c).copyWith(counterText: ''),
            ),
          ),
        ],
        const SizedBox(height: 6),
        DuitfulButton(
          key: const Key('wallet-move-save'),
          label: tr('Move'),
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }
}

/// Adjust to actual: resolves with the toast ('' when it already matched),
/// or null.
class WalletAdjustSheet extends StatefulWidget {
  const WalletAdjustSheet({
    super.key,
    required this.state,
    required this.now,
    required this.id,
  });

  final DuitfulState state;
  final DateTime now;
  final String id;

  @override
  State<WalletAdjustSheet> createState() => _WalletAdjustSheetState();
}

class _WalletAdjustSheetState extends State<WalletAdjustSheet> {
  Json get _st => widget.state.raw;
  final _amount = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final r = walletAdjust(_st, widget.id, _amount.text, widget.now);
    switch (r) {
      case WalletAdjusted():
        Navigator.of(context).pop(r.toast);
      case WalletAdjustSame():
        Navigator.of(context).pop('');
      case WalletAdjustRefused():
        setState(() => _error = r.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final w = walletById(_st, widget.id);
    if (w == null) return const SizedBox.shrink();
    final preview = walletAdjustPreview(_st, w, _amount.text, widget.now);
    return SheetFrame(
      key: const Key('wallet-adjust-sheet'),
      title: walletAdjustTitle(w),
      closeKey: const Key('wallet-adjust-close'),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            walletAdjustNow(_st, w, widget.now),
            key: const Key('wallet-adjust-now'),
            style: DuitfulType.label(c),
          ),
        ),
        LabelledField(
          label: '${tr('Actual balance (')}${widget.state.currency})',
          child: TextField(
            key: const Key('wallet-adjust-amount'),
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(r'^[-−]?\d{0,9}(\.\d{0,2})?'),
              ),
            ],
            onChanged: (_) => setState(() => _error = null),
            style: DuitfulType.body(c, size: 15.2),
            decoration: fieldBox(c, error: _error),
          ),
        ),
        if (preview != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              preview,
              key: const Key('wallet-adjust-preview'),
              style: DuitfulType.label(c),
            ),
          ),
        DuitfulButton(
          key: const Key('wallet-adjust-save'),
          label: tr('Adjust'),
          big: true,
          onPressed: _save,
        ),
      ],
    );
  }
}
