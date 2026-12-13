// "How to pay me" (splitRenderPayTo / splitSavePayTo in split.js): up to
// four DuitNow / bank rows shown on the requests you send, so friends can
// pay from their own banking app. Text only; Duitful never moves money.
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/coerce.dart';
import '../data/state.dart';
import '../data/wallets.dart';
import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'split_core.dart';

const int kSplitPayMaxRows = 4;
const int kSplitPayLabelMax = 20;
const int kSplitPayValueMax = 40;

/// splitPayableWallets: banks and e-wallets you could be paid into.
List<Json> splitPayableWallets(Json st) => [
  for (final w in activeWallets(st))
    if (w['type'] == 'bank' || w['type'] == 'ewallet') w,
];

/// splitWalletPayLabel: the brand's name when linked, else the wallet's.
String splitWalletPayLabel(Json w) {
  final b = walletBrandById('${w['provider'] ?? ''}');
  return oneLine(b?.name ?? w['name'], kSplitPayLabelMax);
}

/// True when saved.
Future<bool> showSplitPayToSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
}) async =>
    await showDuitfulSheet<bool>(
      context,
      (_) => SplitPayToSheet(state: state, now: now),
    ) ??
    false;

class _Row {
  _Row(String label, String value, this.walletId)
    : label = TextEditingController(text: label),
      value = TextEditingController(text: value);
  final TextEditingController label;
  final TextEditingController value;
  final String walletId;
  void dispose() {
    label.dispose();
    value.dispose();
  }
}

class SplitPayToSheet extends StatefulWidget {
  const SplitPayToSheet({super.key, required this.state, required this.now});
  final DuitfulState state;
  final DateTime now;

  @override
  State<SplitPayToSheet> createState() => _SplitPayToSheetState();
}

class _SplitPayToSheetState extends State<SplitPayToSheet> {
  late final SplitBook _b = SplitBook(widget.state, now: widget.now);
  final List<_Row> _rows = [];
  late bool _enabled = _b.payToEnabled;
  late bool _askMe = _b.me.isEmpty;
  late final _me = TextEditingController(text: _b.me);

  List<Json> get _payable => splitPayableWallets(widget.state.raw);

  @override
  void initState() {
    super.initState();
    final saved = Coercer(now: widget.now).coerceSplitPayRows(_b.payTo);
    if (saved.isNotEmpty) {
      for (final r in saved) {
        _rows.add(
          _Row('${r['label']}', '${r['value']}', '${r['walletId'] ?? ''}'),
        );
      }
    } else if (_payable.isNotEmpty) {
      for (final w in _payable.take(kSplitPayMaxRows)) {
        _rows.add(_Row(splitWalletPayLabel(w), '', '${w['id']}'));
      }
    } else {
      _rows.add(_Row('', '', ''));
    }
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    _me.dispose();
    super.dispose();
  }

  void _save() {
    final rows = Coercer(now: widget.now).coerceSplitPayRows([
      for (final r in _rows)
        {'label': r.label.text, 'value': r.value.text, 'walletId': r.walletId},
    ]);
    _b.split['payTo'] = rows;
    _b.split['payToEnabled'] = _enabled;
    if (_askMe) _b.split['me'] = oneLine(_me.text, kSplitNameMax);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final usedWallets = {for (final r in _rows) r.walletId}..remove('');
    final usedLabels = {
      for (final r in _rows) r.label.text.trim().toLowerCase(),
    }..remove('');
    final singleBlank =
        _rows.length == 1 &&
        _rows.first.label.text.trim().isEmpty &&
        _rows.first.value.text.trim().isEmpty;
    final canAdd = _rows.length < kSplitPayMaxRows || singleBlank;
    final chips = canAdd
        ? _payable
              .where(
                (w) =>
                    !usedWallets.contains(w['id']) &&
                    !usedLabels.contains(splitWalletPayLabel(w).toLowerCase()),
              )
              .toList()
        : const <Json>[];
    final savedRows = Coercer(now: widget.now).coerceSplitPayRows(_b.payTo);
    return SheetFrame(
      key: const Key('split-payto-sheet'),
      title: tr('How to pay me'),
      closeKey: const Key('split-payto-close'),
      children: [
        Text(
          tr(
            'Shown on requests you send so friends can pay you in their own banking app. Text only — Duitful never moves money.',
          ),
          style: DuitfulType.label(c, size: 13.2, color: c.ink2),
        ),
        const SizedBox(height: 10),
        if (_askMe)
          LabelledField(
            label: tr('Your name (shown on the request)'),
            child: TextField(
              key: const Key('split-payto-me'),
              controller: _me,
              maxLength: kSplitNameMax,
              textCapitalization: TextCapitalization.words,
              style: DuitfulType.body(c, size: 15.2),
              decoration: fieldBox(c, hint: tr('e.g. Aydil')),
            ),
          )
        else
          Row(
            children: [
              Text(
                tr('As {name}', {'name': _b.me}),
                style: DuitfulType.label(c, size: 13.2, color: c.ink2),
              ),
              TextButton(
                key: const Key('split-payto-me-edit'),
                onPressed: () => setState(() => _askMe = true),
                child: Text(tr('change')),
              ),
            ],
          ),
        const SizedBox(height: 6),
        Text(
          tr('Where to pay you'),
          style: DuitfulType.label(c, size: 13.6, weight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < _rows.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: Key('split-payto-label-$i'),
                    controller: _rows[i].label,
                    maxLength: kSplitPayLabelMax,
                    onChanged: (_) => setState(() {}),
                    style: DuitfulType.body(c, size: 15.2),
                    decoration: fieldBox(
                      c,
                      hint: 'DuitNow',
                    ).copyWith(counterText: ''),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 3,
                  child: TextField(
                    key: Key('split-payto-value-$i'),
                    controller: _rows[i].value,
                    maxLength: kSplitPayValueMax,
                    onChanged: (_) => setState(() {}),
                    style: DuitfulType.body(c, size: 15.2),
                    decoration: fieldBox(
                      c,
                      hint: _rows[i].walletId.isNotEmpty
                          ? tr('Account number or DuitNow ID')
                          : '012-3456789',
                    ).copyWith(counterText: ''),
                  ),
                ),
                if (_rows.length > 1)
                  IconButton(
                    key: Key('split-payto-remove-$i'),
                    tooltip: tr('Remove row'),
                    onPressed: () =>
                        setState(() => _rows.removeAt(i).dispose()),
                    icon: const Icon(Icons.close, size: 18),
                  ),
              ],
            ),
          ),
        if (chips.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final w in chips)
                ActionChip(
                  key: Key('split-payto-wallet-${w['id']}'),
                  label: Text('+ ${splitWalletPayLabel(w)}'),
                  onPressed: () => setState(() {
                    if (singleBlank) _rows.removeAt(0).dispose();
                    _rows.add(_Row(splitWalletPayLabel(w), '', '${w['id']}'));
                  }),
                ),
            ],
          ),
        if (_rows.length < kSplitPayMaxRows)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('split-payto-add'),
              onPressed: () => setState(() => _rows.add(_Row('', '', ''))),
              child: Text('+ ${tr('Add another')}'),
            ),
          ),
        SwitchRow(
          key: const Key('split-payto-enabled'),
          label: tr('Include these in the requests I send'),
          value: _enabled,
          onChanged: (v) => setState(() => _enabled = v),
        ),
        if (savedRows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              [
                for (final r in savedRows)
                  '${'${r['label']}'.isNotEmpty ? '${r['label']}: ' : ''}${r['value']}',
              ].join(' · '),
              key: const Key('split-payto-preview'),
              style: DuitfulType.label(c, size: 12.8, color: c.ink2),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DuitfulButton(
                key: const Key('split-payto-cancel'),
                label: tr('Cancel'),
                look: ButtonLook.ghost,
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DuitfulButton(
                key: const Key('split-payto-save'),
                label: tr('Save'),
                onPressed: _save,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
