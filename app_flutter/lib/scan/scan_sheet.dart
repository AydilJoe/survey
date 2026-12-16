// The receipt scan's confirm sheet (#scan-dialog): the total, filled in only
// when the receipt backs it; the shop, the date and a category; whether the
// items add up. Add saves it as a spend through Money out's own path.
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/money_out.dart';
import '../data/state.dart';
import '../data/glance.dart' show toSen;
import '../i18n.dart';
import '../money.dart';
import '../pro/ai_plus.dart' show AiPlusApi;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'receipt_ai.dart';
import 'receipt_extract.dart';
import 'scan_data.dart';

sealed class ScanSheetResult {
  const ScanSheetResult();
}

class ScanAdded extends ScanSheetResult {
  const ScanAdded(this.saved);
  final MoneyOutSaved saved;
}

class ScanRetake extends ScanSheetResult {
  const ScanRetake();
}

/// "Use in split": what the person left on the sheet, for the composer.
class ScanPrefill extends ScanSheetResult {
  const ScanPrefill({
    required this.amount,
    required this.vendor,
    required this.date,
    required this.category,
    required this.raw,
    this.image,
  });
  final double amount;
  final String vendor;
  final String date;
  final String category;
  final String raw;
  final String? image;
}

class ScanSheet extends StatefulWidget {
  const ScanSheet({
    super.key,
    required this.state,
    required this.now,
    required this.read,
    this.image,
    this.forSplit = false,
    this.raw = '',
    this.cloudUsed = false,
    this.deviceUsed = false,
    this.api,
    this.save,
  });
  final DuitfulState state;
  final DateTime now;
  final ReceiptRead read;
  final String? image;

  /// Started from the split composer: the result goes back to it.
  final bool forSplit;

  /// The phone's text, for the split's item rows.
  final String raw;

  /// Kira AI+ filled the shop or the date from the text.
  final bool cloudUsed;

  /// Some fields came from the phone's own AI.
  final bool deviceUsed;

  /// Kira AI+ for "Read again"; null hides it.
  final AiPlusApi? api;

  /// Writes the vault (the first-send preview, the AI+ meter).
  final VoidCallback? save;

  @override
  State<ScanSheet> createState() => _ScanSheetState();
}

class _ScanSheetState extends State<ScanSheet> {
  Json get _st => widget.state.raw;
  late final _amount = TextEditingController(
    text: widget.read.total.value?.toStringAsFixed(2) ?? '',
  );
  late final _vendor = TextEditingController(text: widget.read.vendor.value);
  late final _category = TextEditingController(
    text: widget.read.category.value,
  );
  late String _date = widget.read.date.value.isNotEmpty
      ? widget.read.date.value
      : dayIso(widget.now);
  late bool _amountTouched = false;
  String? _error;

  // "Read again with Kira AI+": once per scan.
  bool _retryUsed = false, _retryBusy = false;
  double? _aiTotal;
  String _retryNote = '';

  bool get _retryShown {
    final t = widget.read.total;
    return !_retryUsed &&
        widget.api != null &&
        widget.image != null &&
        (t.value == null || t.confidence != Confidence.high) &&
        receiptRetryAllowed(_st, widget.now);
  }

  Future<void> _retry() async {
    final api = widget.api;
    if (_retryBusy || _retryUsed || api == null) return;
    setState(() => _retryBusy = true);
    List<int>? bytes;
    try {
      bytes = await receiptPhotoBytes(widget.image!);
    } catch (_) {
      bytes = null;
    }
    if (!mounted) return;
    final res = await receiptRetryRead(
      context,
      state: widget.state,
      api: api,
      photo: bytes,
      text: widget.raw,
      now: widget.now,
      save: widget.save ?? () {},
    );
    if (!mounted) return;
    setState(() {
      _retryBusy = false;
      _retryUsed = true;
      if (res == null) {
        _retryNote = tr(
          "Kira AI+ couldn't read this one. Your scan is unchanged.",
        );
        return;
      }
      _aiTotal = res.total;
      if (res.vendor.isNotEmpty && _vendor.text.trim().isEmpty) {
        _vendor.text = res.vendor;
      }
      _retryNote = tr(
        'Kira AI+ read it again. Check the figure against your receipt before you use it.',
      );
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    _vendor.dispose();
    _category.dispose();
    super.dispose();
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

  void _useInSplit() {
    final amt = double.tryParse(_amount.text.trim().replaceAll(',', '')) ?? 0;
    Navigator.of(context).pop(
      ScanPrefill(
        amount: amt > 0 ? amt : 0,
        vendor: _vendor.text.trim(),
        date: _date,
        category: _category.text.trim(),
        raw: widget.raw,
        image: widget.image,
      ),
    );
  }

  Future<void> _add() async {
    final amt = double.tryParse(_amount.text.trim()) ?? 0;
    final vendor = _vendor.text.trim();
    if (amt > 0 && scanDuplicateOf(_st, amt, _date, vendor) != null) {
      final a = formatRm(toSen(amt));
      final again = await duitfulConfirm(
        context,
        vendor.isNotEmpty
            ? tr(
                '{a} at {vendor} is already in your spending for that day. '
                'Add it again?',
                {'a': a, 'vendor': vendor},
              )
            : tr(
                '{a} is already in your spending for that day. Add it again?',
                {'a': a},
              ),
        ok: tr('Add again'),
      );
      if (!again || !mounted) return;
    }
    final r = addMoneyOut(
      _st,
      MoneyOutForm(
        type: MoneyOutType.expense,
        amount: _amount.text,
        date: _date,
        category: _category.text.trim(),
        note: vendor,
        wallet: moneyOutShowsWallets(_st) ? moneyOutDefaultWallet(_st) : '',
        pool: moneyOutShowsPools(_st, MoneyOutType.expense)
            ? moneyOutSuggestPool(_st, _category.text.trim())
            : '',
      ),
      id: uid(),
      createdAt: DateTime.now().millisecondsSinceEpoch,
      today: dayIso(widget.now),
    );
    if (r is MoneyOutSaved) {
      Navigator.of(context).pop(ScanAdded(r));
    } else {
      setState(
        () => _error = tr(
          "Couldn't find the total. Type it in from the receipt.",
        ),
      );
    }
  }

  Widget _badge(DuitfulColors c, String text, {Key? key, bool good = false}) =>
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          text,
          key: key,
          style: DuitfulType.label(
            c,
            size: 13,
          ).copyWith(color: good ? c.gain : c.warn),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final read = widget.read;
    final total = read.total;
    final items = read.items;
    final match = receiptAgreeLabel(total);
    final picks = total.value == null
        ? {for (final cand in total.candidates) cand.value}.toList()
        : const <double>[];
    final quota = ocrScansLeftText(_st, widget.now);
    return SheetFrame(
      key: const Key('scan-dialog'),
      title: widget.forSplit ? tr('Scan receipt to split') : tr('Scan receipt'),
      closeKey: const Key('scan-close'),
      children: [
        if (widget.image != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ClipRRect(
              borderRadius: DuitfulRadii.mdAll,
              child: Image.file(
                File(widget.image!),
                key: const Key('scan-preview'),
                height: 150,
                width: double.infinity,
                fit: BoxFit.cover,
                semanticLabel: tr('The scanned receipt'),
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        LabelledField(
          label: tr('Total'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('scan-amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {
                  _amountTouched = true;
                  _error = null;
                }),
                decoration: fieldBox(c, hint: '0.00', error: _error),
              ),
              if (!_amountTouched && total.confidence == Confidence.high)
                _badge(
                  c,
                  '✓ $match',
                  key: const Key('scan-amount-match'),
                  good: true,
                )
              else if (!_amountTouched && total.confidence == Confidence.medium)
                _badge(
                  c,
                  match.isNotEmpty
                      ? '${tr('Check')} · $match'
                      : tr('Check it against your receipt, then add it.'),
                  key: const Key('scan-amount-conf'),
                ),
              if (picks.isNotEmpty && !_amountTouched) ...[
                _badge(
                  c,
                  tr(
                    'Not sure of the total. Pick the one on the receipt, or type it in.',
                  ),
                  key: const Key('scan-amount-conf'),
                ),
                Wrap(
                  key: const Key('scan-amount-pick'),
                  spacing: 8,
                  children: [
                    for (final v in picks)
                      ActionChip(
                        key: Key('scan-use-${v.toStringAsFixed(2)}'),
                        label: Text(formatRm(toSen(v))),
                        onPressed: () => setState(() {
                          _amount.text = v.toStringAsFixed(2);
                          _amountTouched = true;
                        }),
                      ),
                  ],
                ),
              ],
              if (total.candidates.isEmpty && !_amountTouched)
                _badge(
                  c,
                  tr("Couldn't find the total. Type it in from the receipt."),
                  key: const Key('scan-amount-conf'),
                ),
              if (_aiTotal != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: ActionChip(
                    key: const Key('scan-use-ai'),
                    label: Text(
                      'AI+ · ${tr('Kira AI+ read')} '
                      '${formatRm(toSen(_aiTotal!))} · ${tr('Use this')}',
                    ),
                    onPressed: () => setState(() {
                      _amount.text = _aiTotal!.toStringAsFixed(2);
                      _amountTouched = true;
                      _error = null;
                    }),
                  ),
                ),
              if (_retryNote.isNotEmpty)
                _badge(c, _retryNote, key: const Key('scan-ai-status')),
              if (_retryShown) ...[
                const SizedBox(height: 6),
                DuitfulButton(
                  key: const Key('scan-ai-retry'),
                  label: 'AI+ · ${tr('Read again with Kira AI+')}',
                  look: ButtonLook.ghost,
                  onPressed: _retryBusy ? null : _retry,
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    tr('Sends a smaller copy of this photo to Kira AI+.'),
                    key: const Key('scan-ai-retry-note'),
                    style: DuitfulType.label(c, size: 12),
                  ),
                ),
              ],
            ],
          ),
        ),
        LabelledField(
          label: tr('Vendor'),
          child: TextField(
            key: const Key('scan-vendor'),
            controller: _vendor,
            decoration: fieldBox(c, hint: tr('A receipt')),
          ),
        ),
        LabelledField(
          label: tr('Date'),
          child: PickerField(
            key: const Key('scan-date'),
            label: tr('Date'),
            text: dayLabel(_date),
            onTap: _pickDate,
          ),
        ),
        LabelledField(
          label: tr('Category'),
          child: CategoryField(
            fieldKey: const Key('scan-category'),
            controller: _category,
            options: moneyOutCategories(_st),
            picks: categoryPicks(_st),
            decoration: fieldBox(c, hint: tr('Food, Transport…')),
          ),
        ),
        if (items.items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              items.match == true
                  ? tr('{n} items · add up to the subtotal', {
                      'n': items.items.length,
                    })
                  : items.match == false
                  ? tr('{n} items · {off} off the subtotal', {
                      'n': items.items.length,
                      'off': formatRm(toSen(items.off!.abs())),
                    })
                  : trn(items.items.length, '{n} item', '{n} items'),
              key: const Key('scan-items-summary'),
              style: DuitfulType.label(c, size: 13),
            ),
          ),
        if (widget.cloudUsed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'AI+ · ${tr('Some fields were read by Kira AI+. Check them against your receipt.')}',
              key: const Key('scan-ai-note'),
              style: DuitfulType.label(c, size: 13),
            ),
          ),
        if (widget.deviceUsed && !widget.cloudUsed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              tr(
                "Some fields were read by your phone's built-in AI. "
                'Nothing left your phone.',
              ),
              key: const Key('scan-device-note'),
              style: DuitfulType.label(c, size: 13),
            ),
          ),
        if (quota.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              quota,
              key: const Key('scan-quota'),
              style: DuitfulType.label(c, size: 13),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: DuitfulButton(
                key: const Key('scan-retake'),
                label: tr('Retake'),
                look: ButtonLook.ghost,
                onPressed: () => Navigator.of(context).pop(const ScanRetake()),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DuitfulButton(
                key: const Key('scan-apply'),
                label: widget.forSplit ? tr('Use in split') : tr('Add expense'),
                onPressed: widget.forSplit ? _useInSplit : _add,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
