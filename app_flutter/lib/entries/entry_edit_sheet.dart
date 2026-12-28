// The edit sheet for a logged entry (openEditDaily / saveEditDaily in
// app/script.js): amount, date, category (spending only), note and wallet.
// A payment or a deposit says what it is; an entry made in another currency
// says what it was. Delete sits at the bottom; the page that opened the
// sheet deletes, so its toast's Undo isn't hidden behind the sheet.
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/entries.dart';
import '../data/money_out.dart'
    show Choice, categoryPicks, moneyOutCategories, moneyOutWallets;
import '../data/state.dart';
import '../money.dart';
import '../split/split_mine.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../i18n.dart';

/// How the sheet closed.
enum EntryEditOutcome {
  /// Saved: the vault is already changed.
  saved,

  /// Delete was tapped: the caller deletes, with Undo on its toast.
  delete,
}

Future<EntryEditOutcome?> showEntryEditSheet(
  BuildContext context, {
  required DuitfulState state,
  required String id,
  required DateTime now,
}) {
  if (entryById(state.raw, id) == null) return Future.value();
  return showDuitfulSheet<EntryEditOutcome>(
    context,
    (_) => EntryEditSheet(state: state, id: id, now: now),
  );
}

class EntryEditSheet extends StatefulWidget {
  const EntryEditSheet({
    super.key,
    required this.state,
    required this.id,
    required this.now,
  });

  final DuitfulState state;
  final String id;
  final DateTime now;

  @override
  State<EntryEditSheet> createState() => _EntryEditSheetState();
}

class _EntryEditSheetState extends State<EntryEditSheet> {
  Json get _st => widget.state.raw;
  late final Json _entry = entryById(_st, widget.id) ?? {};
  late final EntryEditForm _start = EntryEditForm.of(_st, _entry, widget.now);
  late final _amount = TextEditingController(text: _start.amount);
  late final _category = TextEditingController(text: _start.category);
  late final _note = TextEditingController(text: _start.note);
  final _amountFocus = FocusNode();
  late String _date = _start.date;
  late String _wallet = _start.wallet;
  EntryEditRefused? _error;

  /// What friends paid back on a split of this entry, and where it landed.
  late final List<Repayment> _back = repaymentsOfEntry(_st, widget.id);
  late final List<String> _landed = [for (final r in _back) r.walletId];

  @override
  void dispose() {
    _amount.dispose();
    _category.dispose();
    _note.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  void _save() {
    final refused = saveEntryEdit(
      _st,
      widget.id,
      EntryEditForm(
        amount: _amount.text,
        date: _date,
        category: _category.text,
        note: _note.text,
        wallet: _wallet,
      ),
    );
    if (refused == null) {
      for (final (i, r) in _back.indexed) {
        setRepaymentWallet(_st, r, _landed[i], widget.now);
      }
      Navigator.of(context).pop(EntryEditOutcome.saved);
      return;
    }
    setState(() => _error = refused);
    if (refused.field == 'amount') _amountFocus.requestFocus();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date) ?? widget.now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked != null) setState(() => _date = dayIso(picked));
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final fx = entryFxHint(_entry);
    final full = mineFull(_st, _entry);
    return SheetFrame(
      key: const Key('entry-edit-sheet'),
      title: tr('Edit entry'),
      closeKey: const Key('entry-edit-close'),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            entryKindLabel(_entry),
            key: const Key('entry-edit-hint'),
            style: DuitfulType.label(c),
          ),
        ),
        AmountField(
          fieldKey: const Key('entry-edit-amount'),
          controller: _amount,
          focusNode: _amountFocus,
          currency: widget.state.currency,
          autofocus: false,
          error: _error?.field == 'amount' ? _error!.message : null,
          onChanged: () {
            if (_error?.field == 'amount') setState(() => _error = null);
          },
        ),
        if (fx != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              fx,
              key: const Key('entry-edit-fx'),
              style: DuitfulType.label(c),
            ),
          ),
        if (full != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr(
                'Your share of {a}. The rest is what friends owe you or paid back.',
                {'a': formatRm((full * 100).round())},
              ),
              key: const Key('entry-edit-share'),
              style: DuitfulType.label(c),
            ),
          ),
        const SizedBox(height: DuitfulSpace.s8),
        LabelledField(
          label: tr('Date'),
          child: PickerField(
            key: const Key('entry-edit-date'),
            label: tr('Date'),
            text: dayLabel(_date),
            onTap: _pickDate,
          ),
        ),
        if (entryHasCategory(_entry))
          LabelledField(
            label: tr('Category'),
            child: CategoryField(
              fieldKey: const Key('entry-edit-category'),
              controller: _category,
              options: moneyOutCategories(_st),
              picks: categoryPicks(_st),
              decoration: fieldBox(c, hint: tr('Food, Transport…')),
            ),
          ),
        LabelledField(
          label: tr('Note'),
          child: TextField(
            key: const Key('entry-edit-note'),
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            style: DuitfulType.body(c, size: 15.2),
            decoration: fieldBox(c, hint: tr('Optional')),
          ),
        ),
        if (entryShowsWallet(_st))
          LabelledField(
            label: tr('Wallet'),
            child: ChoiceField(
              key: const Key('entry-edit-wallet'),
              value: _wallet,
              options: [
                for (final (v, t) in entryWalletChoices(_st, _start.wallet))
                  Choice(v, t),
              ],
              onChanged: (v) => setState(() => _wallet = v),
            ),
          ),
        if (entryShowsWallet(_st))
          for (final (i, r) in _back.indexed)
            LabelledField(
              label: tr('{name} paid back {a} · landed in', {
                'name': r.name,
                'a': formatRm((r.amount * 100).round()),
              }),
              child: ChoiceField(
                key: Key('entry-edit-back-$i'),
                value: _landed[i],
                options: moneyOutWallets(_st, r.walletId),
                onChanged: (v) => setState(() => _landed[i] = v),
              ),
            ),
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('entry-edit-save'),
          label: tr('Save'),
          big: true,
          onPressed: _save,
        ),
        const SizedBox(height: 8),
        DuitfulButton(
          key: const Key('entry-edit-delete'),
          label: tr('Delete entry'),
          look: ButtonLook.danger,
          onPressed: () => Navigator.of(context).pop(EntryEditOutcome.delete),
        ),
      ],
    );
  }
}
