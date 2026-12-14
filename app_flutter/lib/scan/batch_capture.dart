// Several receipts at once (app/batch-capture.js, web 1.108.0). Two to five
// receipt photos (picked together, or shared to Duitful) are read one at a
// time on the phone with the same reader as a single scan, into one list:
// "3 receipts · 1 needs a check". A row is Ready only when the receipt backs
// its total (high) and prints a date; anything else says Check. A row opens
// the normal confirm sheet (no second scan counted); "Save {n} ready" saves
// only the Ready rows. Nothing is saved before that.
//
// Free: each photo counts as one of the free scans (the count shows before
// reading); photos past the limit aren't read and say so. A failed read gives
// its scan back. Pictures are only listed here; a saved receipt's photo is
// kept for tax like any scan.
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/js.dart' show jsNumber;
import '../data/money_out.dart';
import '../data/receipt_vault.dart';
import '../data/state.dart';
import '../i18n.dart';
import '../money.dart';
import '../data/glance.dart' show toSen;
import '../pro/paywall_sheet.dart' show openPaywall;
import '../pro/pro.dart' show PaywallFeature;
import '../tax/receipt_files.dart' show taxKeepScanReceipt;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'phone_kit.dart';
import 'receipt_extract.dart';
import 'receipt_scan.dart' show receiptAiApi;
import 'scan_data.dart';
import 'scan_sheet.dart';

const kBatchMax = 5;

typedef PhotosPicker = Future<List<String>> Function();

/// The library picker for several photos; tests put a fake here.
PhotosPicker photosPicker = pickReceiptPhotos;

Future<List<String>> pickReceiptPhotos() async {
  final files = await openFiles(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'images',
        extensions: ['jpg', 'jpeg', 'png', 'heic', 'webp'],
        mimeTypes: ['image/*'],
        uniformTypeIdentifiers: ['public.image'],
      ),
    ],
  );
  return [for (final f in files) f.path];
}

enum BatchStatus { wait, reading, ready, check, fail, limit, saved }

class BatchRow {
  BatchRow(this.path);
  final String path;
  BatchStatus status = BatchStatus.wait;
  ReceiptRead? read;
  String text = '';
  double amount = 0;
  String vendor = '';
  String date = '';
  String category = '';
  String entryId = '';
}

/// batchFill: what the receipt says, the way the scan sheet decides it.
/// False when there is nothing to show.
bool batchFill(BatchRow r, ReceiptRead? read, String text) {
  r.read = read;
  r.text = text;
  if (read == null ||
      (read.total.candidates.isEmpty && read.vendor.value.isEmpty)) {
    r.status = BatchStatus.fail;
    return false;
  }
  final v = read.total.value;
  r.amount = v != null && v > 0 ? (v * 100).round() / 100 : 0;
  final high = r.amount > 0 && read.total.confidence == Confidence.high;
  r.vendor = read.vendor.value.length > 80
      ? read.vendor.value.substring(0, 80)
      : read.vendor.value;
  r.date = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(read.date.value)
      ? read.date.value
      : '';
  r.category = read.category.value;
  r.status = high && r.date.isNotEmpty
      ? BatchStatus.ready
      : (r.amount > 0 || read.total.candidates.isNotEmpty
            ? BatchStatus.check
            : BatchStatus.fail);
  return r.status != BatchStatus.fail;
}

/// "Several receipts". Resolves with how many spends were saved.
Future<int?> openBatchReceipts(
  BuildContext context, {
  required DuitfulState state,
  required DateTime Function() now,
  required VoidCallback save,
  ReceiptVault? receipts,
  List<String> photos = const [],
  PhoneKit? kit,
}) => showDuitfulSheet<int>(
  context,
  (_) => BatchSheet(
    state: state,
    now: now,
    save: save,
    receipts: receipts,
    photos: photos,
    kit: kit,
  ),
);

class BatchSheet extends StatefulWidget {
  const BatchSheet({
    super.key,
    required this.state,
    required this.now,
    required this.save,
    this.receipts,
    this.photos = const [],
    this.kit,
  });
  final DuitfulState state;
  final DateTime Function() now;
  final VoidCallback save;
  final ReceiptVault? receipts;
  final List<String> photos;
  final PhoneKit? kit;

  @override
  State<BatchSheet> createState() => _BatchSheetState();
}

class _BatchSheetState extends State<BatchSheet> {
  Json get _st => widget.state.raw;
  final List<BatchRow> _rows = [];
  bool _busy = false, _trimmed = false;
  String _status = '';
  int _saved = 0;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    if (widget.photos.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _start(widget.photos),
      );
    }
  }

  @override
  void dispose() {
    _seq++;
    super.dispose();
  }

  Future<void> _choose() async {
    List<String> picked;
    try {
      picked = await photosPicker();
    } catch (_) {
      picked = const [];
    }
    if (picked.isNotEmpty && mounted) await _start(picked);
  }

  Future<void> _start(List<String> photos) async {
    final seq = ++_seq;
    final kit = widget.kit ?? phoneKit;
    setState(() {
      _trimmed = photos.length > kBatchMax;
      _rows
        ..clear()
        ..addAll(photos.take(kBatchMax).map(BatchRow.new));
      _busy = true;
    });
    for (final (i, r) in _rows.indexed) {
      if (seq != _seq || !mounted) return;
      final now = widget.now();
      if (!canOcr(_st, now)) {
        setState(() => r.status = BatchStatus.limit);
        continue;
      }
      trackOcrUsage(_st, now);
      widget.save();
      setState(() {
        r.status = BatchStatus.reading;
        _status = tr('Reading {n} of {m} on your phone…', {
          'n': i + 1,
          'm': _rows.length,
        });
      });
      String text = '';
      try {
        final ocr = await kit.recognizeText(r.path);
        text = ocr == null ? '' : ocr.rowsText;
      } catch (_) {
        text = '';
      }
      if (seq != _seq || !mounted) return;
      final read = text.trim().isEmpty
          ? null
          : receiptExtract(
              text,
              today: dayIso(now),
              vendors: scanKnownVendors(_st),
              history: (v) => scanCategoryFor(_st, v),
            );
      if (!batchFill(r, read, text)) {
        refundOcrUsage(_st, now);
        widget.save();
      }
      setState(() {});
    }
    if (seq == _seq && mounted) {
      setState(() {
        _busy = false;
        _status = '';
      });
    }
  }

  Future<void> _keepPhoto(BatchRow r, Json entry) async {
    final v = widget.receipts;
    if (v == null) return;
    await taxKeepScanReceipt(
      _st,
      v,
      entry,
      r.path,
      now: widget.now(),
      save: widget.save,
    );
  }

  Future<void> _saveReady() async {
    if (_busy) return;
    var n = 0;
    final now = widget.now();
    for (final r in _rows) {
      if (r.status != BatchStatus.ready || r.amount <= 0) continue;
      final res = addMoneyOut(
        _st,
        MoneyOutForm(
          type: MoneyOutType.expense,
          amount: r.amount.toStringAsFixed(2),
          date: r.date,
          category: r.category.isEmpty ? 'Others' : r.category,
          note: r.vendor,
          wallet: moneyOutShowsWallets(_st) ? moneyOutDefaultWallet(_st) : '',
          pool: moneyOutShowsPools(_st, MoneyOutType.expense)
              ? moneyOutSuggestPool(_st, r.category)
              : '',
        ),
        id: uid(),
        createdAt: DateTime.now().millisecondsSinceEpoch,
        today: dayIso(now),
      );
      if (res is! MoneyOutSaved) continue;
      r.status = BatchStatus.saved;
      r.entryId = '${res.entry['id']}';
      await _keepPhoto(r, res.entry);
      n++;
    }
    if (n == 0 || !mounted) return;
    _saved += n;
    widget.save();
    final left = _rows.any(
      (r) => r.status == BatchStatus.check || r.status == BatchStatus.fail,
    );
    if (!left) {
      Navigator.of(context).pop(_saved);
      return;
    }
    setState(() {});
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(trn(n, '{n} receipt saved', '{n} receipts saved')),
        ),
      );
  }

  /// One row → the normal confirm sheet, with no second scan counted.
  Future<void> _open(BatchRow r) async {
    if (_busy) return;
    if (r.status == BatchStatus.limit) {
      await openPaywall(context, PaywallFeature.ocr);
      return;
    }
    final read =
        r.read ??
        receiptExtract('', today: dayIso(widget.now()), vendors: const []);
    final out = await showDuitfulSheet<ScanSheetResult>(
      context,
      (_) => ScanSheet(
        state: widget.state,
        now: widget.now(),
        read: read,
        image: r.path,
        raw: r.text,
        api: receiptAiApi(),
        save: widget.save,
      ),
    );
    if (!mounted || out is! ScanAdded) return;
    r.status = BatchStatus.saved;
    r.entryId = '${out.saved.entry['id']}';
    r.amount = jsNumber(out.saved.entry['amount']).isFinite
        ? jsNumber(out.saved.entry['amount'])
        : r.amount;
    r.vendor = '${out.saved.entry['note'] ?? r.vendor}';
    await _keepPhoto(r, out.saved.entry);
    _saved++;
    widget.save();
    if (!mounted) return;
    if (_rows.every((x) => x.status == BatchStatus.saved)) {
      Navigator.of(context).pop(_saved);
      return;
    }
    setState(() {});
  }

  String _statusText(BatchStatus s) => switch (s) {
    BatchStatus.wait => tr('Waiting'),
    BatchStatus.reading => tr('Reading…'),
    BatchStatus.ready => tr('Ready'),
    BatchStatus.check => tr('Check'),
    BatchStatus.fail => tr("Couldn't read"),
    BatchStatus.limit => tr('Over the free limit'),
    BatchStatus.saved => tr('Saved'),
  };

  Widget _row(DuitfulColors c, int i, BatchRow r) {
    final what = r.vendor.isNotEmpty
        ? r.vendor
        : (r.status == BatchStatus.limit
              ? tr('Not read')
              : tr('Receipt {n}', {'n': i + 1}));
    final tappable =
        !_busy &&
        {
          BatchStatus.ready,
          BatchStatus.check,
          BatchStatus.fail,
          BatchStatus.limit,
        }.contains(r.status);
    final good = r.status == BatchStatus.ready || r.status == BatchStatus.saved;
    final warn = r.status == BatchStatus.check || r.status == BatchStatus.fail;
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        key: Key('batch-row-$i'),
        enabled: tappable,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        minTileHeight: 52,
        leading: ClipRRect(
          borderRadius: DuitfulRadii.smAll,
          child: Image.file(
            File(r.path),
            width: 40,
            height: 40,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => SizedBox(
              width: 40,
              height: 40,
              child: ColoredBox(color: c.cardSoft),
            ),
          ),
        ),
        title: Text(
          what,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DuitfulType.body(c),
        ),
        subtitle: r.date.isEmpty
            ? null
            : Text(dayLabel(r.date), style: DuitfulType.label(c)),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              r.amount > 0 ? formatRm(toSen(r.amount)) : '—',
              style: DuitfulType.body(c),
            ),
            Text(
              _statusText(r.status),
              key: Key('batch-tag-$i'),
              style: DuitfulType.label(c)
                  .copyWith(color: good ? c.gain : (warn ? c.warn : c.muted)),
            ),
          ],
        ),
        onTap: tappable ? () => _open(r) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final n = _rows.length;
    final check = _rows
        .where(
          (r) => r.status == BatchStatus.check || r.status == BatchStatus.fail,
        )
        .length;
    final ready = _rows.where((r) => r.status == BatchStatus.ready).length;
    final limit = _rows.where((r) => r.status == BatchStatus.limit).length;
    final summary = [
      if (n > 0) trn(n, '{n} receipt', '{n} receipts'),
      if (check > 0) trn(check, '{n} needs a check', '{n} need a check'),
      if (limit > 0)
        trn(limit, '{n} over the free limit', '{n} over the free limit'),
    ].join(' · ');
    final quota = ocrScansLeftText(_st, widget.now());
    return SheetFrame(
      key: const Key('batch-dialog'),
      title: tr('Several receipts'),
      closeKey: const Key('batch-close'),
      children: [
        if (n == 0) ...[
          Text(
            tr(
              'Pick 2 to 5 receipt photos. Each is read on your phone, like a '
              'single scan. Nothing is saved until you choose.',
            ),
            style: DuitfulType.label(c),
          ),
          const SizedBox(height: 12),
          DuitfulButton(
            key: const Key('batch-choose'),
            label: tr('Choose photos'),
            onPressed: _choose,
          ),
        ],
        if (quota.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              quota,
              key: const Key('batch-free'),
              style: DuitfulType.label(c),
            ),
          ),
        if (_status.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _status,
                key: const Key('batch-status'),
                style: DuitfulType.label(c),
              ),
            ),
          ),
        if (summary.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              summary,
              key: const Key('batch-summary'),
              style: DuitfulType.body(c),
            ),
          ),
        if (_trimmed)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              tr('Up to 5 at a time; the first 5 are here.'),
              key: const Key('batch-trim'),
              style: DuitfulType.label(c),
            ),
          ),
        const SizedBox(height: 8),
        for (final (i, r) in _rows.indexed) _row(c, i, r),
        if (n > 0) ...[
          const SizedBox(height: 12),
          DuitfulButton(
            key: const Key('batch-save'),
            label: ready > 0
                ? trn(ready, 'Save {n} ready', 'Save {n} ready')
                : tr('Save'),
            onPressed: ready > 0 && !_busy ? _saveReady : null,
          ),
        ],
      ],
    );
  }
}
