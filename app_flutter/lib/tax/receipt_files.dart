/// Receipt and document files for tax claims (app/tax.js: taxCompressImage,
/// the pickers, taxViewReceipt, taxKeepScanReceipt, taxAttachScannedReceipts).
/// The files themselves live sealed in the [ReceiptVault]; claims only hold
/// their ids.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../add/sheet_parts.dart';
import '../data/js.dart';
import '../data/receipt_vault.dart';
import '../i18n.dart';
import '../money.dart';
import '../data/glance.dart' show toSen;
import '../scan/phone_kit.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'tax_rules.dart';
import 'tax_view.dart';

/// A file picked for a claim, before it is sealed.
typedef ReceiptPick = ({Uint8List bytes, String type, String name});

/// Over this a file is refused (taxReviewStage).
const kReceiptMaxBytes = 15 * 1024 * 1024;

/// Scanned receipts kept for tax (TAX_SCAN_KEEP_MAX): the oldest go first.
const kTaxScanKeepMax = 250;

/// Documents per claim (taxReviewSaveDocs).
const kTaxDocsMax = 10;

String _typeOf(String path) {
  final p = path.toLowerCase();
  if (p.endsWith('.pdf')) return 'application/pdf';
  if (p.endsWith('.png')) return 'image/png';
  if (p.endsWith('.webp')) return 'image/webp';
  if (p.endsWith('.heic') || p.endsWith('.heif')) return 'image/heic';
  return 'image/jpeg';
}

Future<ReceiptPick?> _fromPath(String? path) async {
  if (path == null) return null;
  final f = File(path);
  final bytes = await f.readAsBytes();
  return (
    bytes: bytes,
    type: _typeOf(path),
    name: path.split(Platform.pathSeparator).last,
  );
}

typedef ReceiptCamera = Future<ReceiptPick?> Function();
typedef ReceiptFilePicker = Future<ReceiptPick?> Function({bool pdf});

/// "Take photo": the phone's document scanner (crops and flattens a
/// receipt better than a plain camera), else the library.
ReceiptCamera receiptCamera = () async {
  switch (await phoneKit.scanDocument(pages: 1)) {
    case ScanPages(:final paths):
      return _fromPath(paths.first);
    case ScanCancelled():
      return null;
    case ScanUnavailable():
      return receiptFilePicker();
  }
};

/// "Choose receipt" / "Add another document": a photo, or a PDF when [pdf].
ReceiptFilePicker receiptFilePicker = ({bool pdf = false}) async {
  final f = await openFile(
    acceptedTypeGroups: [
      XTypeGroup(
        label: pdf ? 'files' : 'images',
        extensions: ['jpg', 'jpeg', 'png', 'heic', 'webp', if (pdf) 'pdf'],
        mimeTypes: ['image/*', if (pdf) 'application/pdf'],
        uniformTypeIdentifiers: ['public.image', if (pdf) 'com.adobe.pdf'],
      ),
    ],
  );
  return _fromPath(f?.path);
};

/// taxCompressImage: photos become a JPEG of at most 1600 px at 80 %;
/// PDFs, and anything that won't decode, are kept as they are.
({Uint8List bytes, String type}) compressReceiptSync(
  Uint8List bytes,
  String type,
) {
  if (type == 'application/pdf') return (bytes: bytes, type: type);
  try {
    final im = img.decodeImage(bytes);
    if (im == null) return (bytes: bytes, type: type);
    final big = im.width > im.height ? im.width : im.height;
    final out = big > 1600
        ? img.copyResize(
            im,
            width: im.width >= im.height ? 1600 : null,
            height: im.height > im.width ? 1600 : null,
            interpolation: img.Interpolation.average,
          )
        : im;
    return (bytes: img.encodeJpg(out, quality: 80), type: 'image/jpeg');
  } catch (_) {
    return (bytes: bytes, type: type);
  }
}

/// Off the UI thread in the app; tests run it inline.
Future<({Uint8List bytes, String type})> Function(Uint8List, String)
receiptCompressor = (b, t) => Isolate.run(() => compressReceiptSync(b, t));

/// Seals [p] (compressed) and returns its id.
Future<String> putReceipt(ReceiptVault vault, ReceiptPick p) async {
  final c = await receiptCompressor(p.bytes, p.type);
  return vault.put(c.bytes, type: c.type);
}

/// The 15 MB check: the refusal to show, or null.
String? receiptTooBig(ReceiptPick p) => p.bytes.length > kReceiptMaxBytes
    ? tr('That file is over 15 MB — try a photo instead')
    : null;

/* ---------- scans kept for tax ---------- */

List _scans(Json st) {
  final t = taxStateMut(st);
  if (t['scans'] is! List) t['scans'] = [];
  return t['scans'] as List;
}

/// taxScanFor: the kept photo of a scanned spend.
Map? taxScanFor(Json st, Object? entryId) =>
    _scans(st).whereType<Map>().where((x) => x['e'] == entryId).firstOrNull;

/// taxKeepScanReceipt: a scanned spend's photo, kept (one per spend) so a
/// claim made later can use it. Returns the id, or '' when not kept.
Future<String> taxKeepScanReceipt(
  Json st,
  ReceiptVault? vault,
  Map entry,
  String path, {
  required DateTime now,
  void Function()? save,
}) async {
  if (vault == null || (entry['kind'] ?? 'expense') != 'expense') return '';
  if (taxScanFor(st, entry['id']) != null) return '';
  try {
    final p = await _fromPath(path);
    if (p == null) return '';
    final id = await putReceipt(vault, p);
    final scans = _scans(st)
      ..add({'id': id, 'e': entry['id'], 'at': now.millisecondsSinceEpoch});
    while (scans.length > kTaxScanKeepMax) {
      final old = scans.removeAt(0);
      if (old is Map) await vault.delete(jsString(old['id']));
    }
    save?.call();
    if (await taxAttachScannedReceipts(st, vault) > 0) save?.call();
    return id;
  } catch (_) {
    return '';
  }
}

/// taxAttachScannedReceipts: claims with no receipt whose spend was scanned
/// get their own copy of the photo. Returns how many changed.
Future<int> taxAttachScannedReceipts(Json st, ReceiptVault? vault) async {
  if (vault == null) return 0;
  var n = 0;
  for (final c in (taxStateMut(st)['claims'] as List).whereType<Map>()) {
    if (jsTruthy(c['receiptId']) || !jsTruthy(c['entryId'])) continue;
    final scan = taxScanFor(st, c['entryId']);
    if (scan == null) continue;
    try {
      final id = await vault.copy(jsString(scan['id']));
      if (id == null) continue;
      c['receiptId'] = id;
      n++;
    } catch (_) {}
  }
  return n;
}

/* ---------- pieces ---------- */

/// A file's small picture: the photo itself, or a document mark.
class ReceiptThumb extends StatelessWidget {
  const ReceiptThumb({
    super.key,
    required this.bytes,
    required this.type,
    this.size = 44,
  });
  final Uint8List bytes;
  final String type;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final box = BorderRadius.circular(8);
    if (!type.startsWith('image/')) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: DuitfulColors.tint(c.text, 0.06),
          borderRadius: box,
        ),
        child: Icon(
          Icons.description_outlined,
          size: size * 0.5,
          color: c.muted,
        ),
      );
    }
    return ClipRRect(
      borderRadius: box,
      child: Image.memory(
        bytes,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => SizedBox(
          width: size,
          height: size,
          child: Icon(Icons.image_not_supported_outlined, color: c.muted),
        ),
      ),
    );
  }
}

/// Full screen, pinch to zoom (the web shows the picture at sheet width).
Future<void> showReceiptZoom(
  BuildContext context,
  Uint8List bytes,
  String label,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (ctx) => Scaffold(
      key: const Key('tax-receipt-zoom'),
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(label),
      ),
      body: InteractiveViewer(
        maxScale: 6,
        child: Center(child: Image.memory(bytes, semanticLabel: label)),
      ),
    ),
  ),
);

/// A file handed to the phone's share sheet (open a PDF in a PDF app, save
/// to Files, send to an accountant). Written to the cache, not kept.
Future<void> Function(Uint8List bytes, String fileName) receiptShareFile =
    (bytes, name) async {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/$name');
      await f.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile(
              f.path,
              mimeType: name.endsWith('.pdf')
                  ? 'application/pdf'
                  : 'image/jpeg',
            ),
          ],
        ),
      );
    };

/* ---------- Receipt & documents ---------- */

/// taxViewReceipt. Resolves true when "Add a document" was tapped.
Future<bool?> showTaxReceiptViewer(
  BuildContext context, {
  required TaxRules rules,
  required Map claim,
  required ReceiptVault vault,
}) => showDuitfulSheet<bool>(
  context,
  (_) => _ReceiptViewer(rules: rules, claim: claim, vault: vault),
);

class _ReceiptViewer extends StatefulWidget {
  const _ReceiptViewer({
    required this.rules,
    required this.claim,
    required this.vault,
  });
  final TaxRules rules;
  final Map claim;
  final ReceiptVault vault;

  @override
  State<_ReceiptViewer> createState() => _ReceiptViewerState();
}

class _ReceiptViewerState extends State<_ReceiptViewer> {
  late final Map _c = widget.claim;
  late final bool _hasReceipt = jsTruthy(_c['receiptId']);
  late final List<String> _ids = [
    if (_hasReceipt) jsString(_c['receiptId']),
    for (final d in (_c['docIds'] is List ? _c['docIds'] as List : const []))
      '$d',
  ].where((x) => x.isNotEmpty).toList();
  late final Future<List<ReceiptFile?>> _files = Future.wait([
    for (final id in _ids) widget.vault.get(id).catchError((_) => null),
  ]);

  String _label(int i) => i == 0 && _hasReceipt
      ? tr('Receipt')
      : tr('Document {n}', {'n': _hasReceipt ? i : i + 1});

  // The file name stays English: it is saved outside the app.
  String _fileName(int i, String type) {
    final name = i == 0 && _hasReceipt
        ? 'receipt'
        : 'document-${_hasReceipt ? i : i + 1}';
    return '${_c['date']}-${_c['relief']}-$name.${type == 'application/pdf' ? 'pdf' : 'jpg'}';
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final note = jsString(_c['note']);
    return SheetFrame(
      key: const Key('tax-receipt-sheet'),
      title: tr('Receipt & documents'),
      closeKey: const Key('tax-receipt-x'),
      children: [
        Text(
          '${note.isNotEmpty ? note : taxClaimShortLabel(widget.rules, _c)} · '
          '${formatRm(toSen(jsNumber(_c['amount'])))} · ${taxDay(_c['date'])}',
          key: const Key('tax-receipt-caption'),
          style: DuitfulType.label(c, size: 13),
        ),
        const SizedBox(height: 10),
        FutureBuilder<List<ReceiptFile?>>(
          future: _files,
          builder: (context, snap) {
            if (!snap.hasData) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final files = snap.data!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < files.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _file(c, i, files[i]),
                  ),
              ],
            );
          },
        ),
        Row(
          children: [
            DuitfulButton(
              key: const Key('tax-receipt-add'),
              label: tr('Add a document'),
              look: ButtonLook.ghost,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const Spacer(),
            DuitfulButton(
              key: const Key('tax-receipt-close'),
              label: tr('Close'),
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ],
    );
  }

  Widget _file(DuitfulColors c, int i, ReceiptFile? f) {
    final label = _label(i);
    if (f == null) {
      return Text(
        tr("{name}: can't be opened on this device.", {'name': label}),
        key: Key('tax-receipt-missing-$i'),
        style: DuitfulType.label(c, size: 13),
      );
    }
    if (f.type == 'application/pdf') {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: Key('tax-receipt-pdf-$i'),
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: Text(tr('Open {name} (PDF)', {'name': label})),
          onPressed: () => receiptShareFile(f.bytes, _fileName(i, f.type)),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: label,
          child: InkWell(
            key: Key('tax-receipt-img-$i'),
            borderRadius: BorderRadius.circular(DuitfulRadii.md),
            onTap: () => showReceiptZoom(context, f.bytes, label),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(DuitfulRadii.md),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: Image.memory(f.bytes, fit: BoxFit.contain),
              ),
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text(label, style: DuitfulType.label(c, size: 12.5)),
            ),
            // The web's Download, which its phone app never showed.
            TextButton.icon(
              key: Key('tax-receipt-share-$i'),
              icon: const Icon(Icons.ios_share, size: 18),
              label: Text(tr('Share')),
              onPressed: () => receiptShareFile(f.bytes, _fileName(i, f.type)),
            ),
          ],
        ),
      ],
    );
  }
}
