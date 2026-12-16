// #transfer-dialog: Choose a screenshot → Kira AI+ reads it → one card to
// confirm (amount, money in / out, who, date, wallet, category) → Save.
// The picture is downscaled, sent once and dropped.
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/money_out.dart' show Choice, moneyOutWallets;
import '../data/js.dart' show jsString;
import '../data/state.dart';
import '../data/wallets.dart' show activeWallets, walletById;
import '../haptics.dart';
import '../i18n.dart';
import '../pro/ai_cloud.dart' show aiCloudAllowed;
import '../pro/ai_cloud_ui.dart' show aiCloudRun;
import '../pro/ai_plus.dart' show AiPlusApi;
import '../pro/ai_plus_sheet.dart' show aiHub;
import '../statement/statement_parse.dart' show scanGuessCategory;
import '../statement/statement_sheet.dart' show stmtReadBytes;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../voice/voice_learn.dart' show scanAllCategories;
import '../widgets/buttons.dart';
import 'transfer_read.dart';

/// The screenshot picker (swapped in tests). Null = nothing picked.
Future<String?> Function() transferImagePicker = () async {
  final f = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'images',
        extensions: ['jpg', 'jpeg', 'png', 'heic', 'webp'],
        mimeTypes: ['image/*'],
        uniformTypeIdentifiers: ['public.image'],
      ),
    ],
  );
  return f?.path;
};

/// Opens the sheet; [path] (a photo shared in) is read at once. Resolves
/// with the toast to show, or null when nothing was saved.
Future<String?> showTransferSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required VoidCallback save,
  AiPlusApi? api,
  String? path,
}) => showDuitfulSheet<String>(
  context,
  (_) =>
      TransferSheet(state: state, now: now, save: save, api: api, path: path),
);

class TransferSheet extends StatefulWidget {
  const TransferSheet({
    super.key,
    required this.state,
    required this.now,
    required this.save,
    this.api,
    this.path,
  });

  final DuitfulState state;
  final DateTime now;
  final VoidCallback save;
  final AiPlusApi? api;
  final String? path;

  @override
  State<TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends State<TransferSheet> {
  final _amount = TextEditingController();
  final _amountFocus = FocusNode();
  final _who = TextEditingController();
  bool _busy = false;
  String _say = '';
  Json? _res;
  bool _in = false;
  String _date = '';
  String _wallet = '';
  String _cat = '';

  Json get _st => widget.state.raw;
  AiPlusApi? get _api => widget.api ?? aiHub?.api;

  @override
  void initState() {
    super.initState();
    if (widget.path != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _read(widget.path!);
      });
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _amountFocus.dispose();
    _who.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    if (_busy) return;
    final p = await transferImagePicker();
    if (p != null && mounted) await _read(p);
  }

  Future<void> _read(String path) async {
    final api = _api;
    if (_busy ||
        api == null ||
        !aiCloudAllowed(_st, widget.now.millisecondsSinceEpoch)) {
      setState(
        () => _say = tr("Kira AI+ couldn't read this one. Nothing was saved."),
      );
      return;
    }
    setState(() {
      _busy = true;
      _say = tr('Reading with Kira AI+…');
    });
    Json? res;
    try {
      final shot = aiCloudImage(await stmtReadBytes(path));
      if (shot == null) {
        if (mounted) setState(() => _say = tr("Couldn't open this picture."));
        return;
      }
      if (!mounted) return;
      final out = await aiCloudRun(
        context,
        state: widget.state,
        api: api,
        task: 'transfer-read',
        input: {
          'image': shot.image,
          'imageMime': shot.imageMime,
          'providers': transferProviders(),
          'categories': scanAllCategories(_st).take(60).toList(),
        },
        now: widget.now,
        save: widget.save,
        check: transferReadCheck,
      );
      res = out.result;
    } catch (_) {
      res = null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (res == null) {
      setState(
        () => _say = tr("Kira AI+ couldn't read this one. Nothing was saved."),
      );
      return;
    }
    _show(res);
  }

  void _show(Json res) {
    final cats = scanAllCategories(_st);
    final who = jsString(res['counterparty']);
    final guess = jsString(res['category']).isNotEmpty
        ? jsString(res['category'])
        : scanGuessCategory(who, '');
    final pick = transferWalletFor(_st, res['provider']);
    final last = jsString(_st['walletLast'] ?? '');
    setState(() {
      _res = res;
      _in = res['direction'] == 'in';
      _amount.text = (res['amount'] as num).toStringAsFixed(2);
      _who.text = who;
      _date = jsString(res['date']).isNotEmpty
          ? jsString(res['date'])
          : dayIso(widget.now);
      _wallet = pick.isNotEmpty
          ? pick
          : (walletById(_st, last) != null ? last : '');
      _cat = cats.contains(guess) ? guess : '';
      _say = '';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _amountFocus.requestFocus();
    });
  }

  Future<void> _pickDate() async {
    final cur = DateTime.tryParse(_date) ?? widget.now;
    final picked = await showDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked != null) setState(() => _date = dayIso(picked));
  }

  void _save() {
    final amount = double.tryParse(_amount.text.replaceAll(',', '')) ?? 0;
    if (!(amount > 0)) {
      setState(() => _say = tr('Type the amount from the screenshot.'));
      return;
    }
    final kind = transferBook(
      _st,
      moneyIn: _in,
      amount: amount,
      date: _date,
      who: _who.text,
      walletId: activeWallets(_st).isEmpty ? '' : _wallet,
      category: _cat,
      nowMs: widget.now.millisecondsSinceEpoch,
    );
    if (kind == null) return;
    Haptics.light();
    widget.save();
    Navigator.of(context)
        .pop(kind == 'income' ? tr('Income saved') : tr('Spending saved'));
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final status = _say.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _say,
                key: const Key('transfer-status'),
                style: DuitfulType.body(c, size: 13.6),
              ),
            ),
          );
    return SheetFrame(
      key: const Key('transfer-sheet'),
      title: tr('Payment screenshot'),
      closeKey: const Key('transfer-close'),
      children: _res == null
          ? [
              Text(
                tr(
                  "A transfer or payment screenshot from your bank or e-wallet app (MAE, DuitNow, Touch 'n Go, GrabPay, Boost, ShopeePay, SPayLater). Kira AI+ reads it; you check it before anything is saved.",
                ),
                style: DuitfulType.body(c, size: 14).copyWith(color: c.ink2),
              ),
              const SizedBox(height: 12),
              DuitfulButton(
                key: const Key('transfer-choose'),
                label: tr('Choose screenshot'),

                onPressed: _busy ? null : _choose,
              ),
              status,
            ]
          : _review(c, status),
    );
  }

  List<Widget> _review(DuitfulColors c, Widget status) {
    final cats = scanAllCategories(_st);
    final wallets = activeWallets(_st).isNotEmpty;
    Widget dir(bool moneyIn, String label) => Expanded(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: _in == moneyIn,
        child: ChoiceChip(
          key: Key('transfer-dir-${moneyIn ? 'in' : 'out'}'),
          selected: _in == moneyIn,
          showCheckmark: false,
          onSelected: (_) => setState(() => _in = moneyIn),
          label: SizedBox(
            width: double.infinity,
            child: Text(label, textAlign: TextAlign.center),
          ),
        ),
      ),
    );
    return [
      Row(
        children: [
          dir(false, tr('Money out')),
          const SizedBox(width: 8),
          dir(true, tr('Money in')),
        ],
      ),
      const SizedBox(height: 12),
      AmountField(
        fieldKey: const Key('transfer-amount'),
        controller: _amount,
        focusNode: _amountFocus,
        currency: widget.state.currency,
        autofocus: false,
      ),
      const SizedBox(height: 10),
      LabelledField(
        label: tr('Who'),
        child: TextField(
          key: const Key('transfer-who'),
          controller: _who,
          maxLength: 80,
          maxLengthEnforcement: MaxLengthEnforcement.enforced,
          decoration: fieldBox(c).copyWith(counterText: ''),
          style: DuitfulType.body(c, size: 15.2),
        ),
      ),
      PickerField(label: tr('Date'), text: _date, onTap: _pickDate),
      const SizedBox(height: DuitfulSpace.s8),
      if (wallets)
        LabelledField(
          label: tr('Wallet'),
          child: ChoiceField(
            key: const Key('transfer-wallet'),
            value: _wallet,
            options: moneyOutWallets(_st, _wallet),
            onChanged: (v) => setState(() => _wallet = v),
          ),
        ),
      if (!_in)
        LabelledField(
          label: tr('Category'),
          child: ChoiceField(
            key: const Key('transfer-cat'),
            value: _cat,
            options: [
              Choice('', tr('Category')),
              for (final x in cats) Choice(x, x),
            ],
            onChanged: (v) => setState(() => _cat = v),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          'AI+ · ${tr('Read by Kira AI+. Check it against the screenshot before you save.')}',
          key: const Key('transfer-note'),
          style: DuitfulType.label(c, size: 13, color: c.ink2),
        ),
      ),
      DuitfulButton(
        key: const Key('transfer-save'),
        label: _in ? tr('Save income') : tr('Save spend'),
        look: _in ? ButtonLook.gain : ButtonLook.primary,
        onPressed: _save,
      ),
      status,
    ];
  }
}
