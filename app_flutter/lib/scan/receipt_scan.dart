// Scan receipt (startReceiptScan / runReceiptOcr in app/ocr.js): the free
// limit first, then the phone's document scanner (a photo from the library
// where there is none), the phone's own text reader, and the confirm sheet.
// A read that finds nothing gives its scan back.
import 'receipt_device_ai.dart' show receiptDeviceCheck;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart' show SheetFrame, showDuitfulSheet;
import '../widgets/buttons.dart';
import '../data/receipt_vault.dart';
import '../data/state.dart';
import '../tax/receipt_files.dart' show taxKeepScanReceipt;
import '../i18n.dart';
import '../pro/ai_cloud_ui.dart' show aiReadingDialog;
import '../pro/ai_cloud.dart' show aiCloudAllowed, aiKindPreviewed;
import '../pro/ai_plus.dart' show AiPlusApi;
import '../pro/ai_plus_sheet.dart' show aiHub;
import '../pro/paywall_sheet.dart' show openPaywall;
import '../pro/pro.dart' show PaywallFeature;
import 'phone_kit.dart';
import 'receipt_ai.dart';
import 'receipt_extract.dart';
import 'scan_data.dart';
import 'scan_sheet.dart';

typedef PhotoPicker = Future<String?> Function();

/// Kira AI+ for the receipt checks; tests put a fake here.
AiPlusApi? Function() receiptAiApi = () => aiHub?.api;

/// The library picker the app uses; tests put a fake here.
PhotoPicker photoPicker = pickReceiptPhoto;

/// A receipt photo from the phone's library: the Photos picker on a phone,
/// the file chooser elsewhere.
Future<String?> pickReceiptPhoto() async {
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android)) {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    return x?.path;
  }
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
}

/// Where a receipt comes from on iPhone: Apple's document camera has no
/// "choose a photo" of its own (Android's scanner does, so it opens directly).
enum ScanSource { camera, photo }

/// Asks the source on iPhone; elsewhere the scanner straight away.
/// Tests can swap it.
Future<ScanSource?> Function(BuildContext context) askScanSource =
    _askScanSource;

Future<ScanSource?> _askScanSource(BuildContext context) async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return ScanSource.camera;
  return showDuitfulSheet<ScanSource>(
    context,
    (ctx) => SheetFrame(
      key: const Key('scan-source'),
      title: tr('Scan receipt'),
      closeKey: const Key('scan-source-close'),
      children: [
        DuitfulButton(
          key: const Key('scan-source-camera'),
          label: tr('Scan with camera'),
          big: true,
          onPressed: () => Navigator.of(ctx).pop(ScanSource.camera),
        ),
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('scan-source-photo'),
          label: tr('Choose photo'),
          look: ButtonLook.ghost,
          big: true,
          onPressed: () => Navigator.of(ctx).pop(ScanSource.photo),
        ),
      ],
    ),
  );
}

void _say(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Resolves with what was added, or null (closed, refused, unreadable).
/// [save] writes the vault (the scan count changes before the sheet).
/// With [receipts], the photo is kept sealed for tax against the new spend
/// (taxAfterExpense → taxKeepScanReceipt), whether or not it claims today.
Future<ScanAdded?> startReceiptScan(
  BuildContext context, {
  required DuitfulState state,
  required DateTime Function() now,
  required void Function() save,
  PhoneKit? kit,
  PhotoPicker? pick,
  ReceiptVault? receipts,
  String? photoPath,
}) async {
  String? photo;
  final out = await _scan(
    context,
    state: state,
    now: now,
    save: save,
    kit: kit,
    pick: pick,
    onPhoto: (p) => photo = p,
    given: photoPath,
  );
  if (out is! ScanAdded) return null;
  if (photo != null && receipts != null) {
    await taxKeepScanReceipt(
      state.raw,
      receipts,
      out.saved.entry,
      photo!,
      now: now(),
      save: save,
    );
  }
  return out;
}

/// splitStartScan: the same scan and the same limit, but the sheet's answer
/// goes back to the split composer instead of becoming a spend.
Future<ScanPrefill?> scanReceiptForSplit(
  BuildContext context, {
  required DuitfulState state,
  required DateTime Function() now,
  required void Function() save,
  PhoneKit? kit,
  PhotoPicker? pick,
}) async {
  final out = await _scan(
    context,
    state: state,
    now: now,
    save: save,
    kit: kit,
    pick: pick,
    forSplit: true,
  );
  return out is ScanPrefill ? out : null;
}

Future<ScanSheetResult?> _scan(
  BuildContext context, {
  required DuitfulState state,
  required DateTime Function() now,
  required void Function() save,
  PhoneKit? kit,
  PhotoPicker? pick,
  bool forSplit = false,
  void Function(String path)? onPhoto,
  String? given,
}) async {
  kit ??= phoneKit;
  pick ??= photoPicker;
  final raw = state.raw;
  while (context.mounted) {
    if (!canOcr(raw, now())) {
      if (!context.mounted) return null;
      await openPaywall(context, PaywallFeature.ocr);
      if (!context.mounted || !canOcr(raw, now())) return null;
    }
    // A photo shared to Duitful is read first; a retake uses the scanner.
    String? path = given;
    given = null;
    if (path == null) {
      if (!context.mounted) return null;
      final source = await askScanSource(context);
      if (source == null || !context.mounted) return null;
      if (source == ScanSource.photo) {
        try {
          path = await pick();
        } catch (_) {
          path = null;
        }
        if (path == null) return null;
      }
    }
    if (path == null) {
      switch (await kit.scanDocument(pages: 1)) {
        case ScanPages(:final paths):
          path = paths.first;
        case ScanCancelled():
          return null;
        case ScanUnavailable():
          try {
            path = await pick();
          } catch (_) {
            path = null;
          }
      }
    }
    if (path == null || !context.mounted) return null;
    trackOcrUsage(raw, now());
    save();

    final close = _reading(context, tr('Reading the receipt…'));
    final ocr = await kit.recognizeText(path);
    close();
    if (!context.mounted) return null;

    final text = ocr == null ? '' : ocr.rowsText;
    final read = text.trim().isEmpty
        ? null
        : receiptExtract(
            text,
            today: dayIso(now()),
            vendors: scanKnownVendors(raw),
            history: (v) => scanCategoryFor(raw, v),
          );
    if (read == null ||
        (read.total.candidates.isEmpty && read.vendor.value.isEmpty)) {
      refundOcrUsage(raw, now());
      save();
      _say(
        context,
        tr(
          "Couldn't read this receipt. Try a flatter, brighter photo, or type "
          'the amount in.',
        ),
      );
      return null;
    }
    // Kira AI+, only when the phone is unsure: the text, never the photo.
    var shown = read;
    var aiUsed = false;
    final api = receiptAiApi();
    if (api != null &&
        receiptWantsCloud(read) &&
        aiCloudAllowed(raw, now().millisecondsSinceEpoch)) {
      final wait = aiKindPreviewed(raw, 'receipt-read')
          ? _reading(context, tr('Double-checking with Duitful AI+ (cloud)…'))
          : () {};
      final checked = await receiptCloudCheck(
        context,
        state: state,
        api: api,
        read: read,
        text: text,
        now: now(),
        save: save,
      );
      wait();
      if (!context.mounted) return null;
      shown = checked.read;
      aiUsed = checked.used;
    }
    // The phone's own AI, only when AI+ gave nothing.
    var deviceUsed = false;
    if (!aiUsed) {
      VoidCallback? wait;
      final merged = await receiptDeviceCheck(
        raw,
        shown,
        text,
        now(),
        onAsk: () {
          if (context.mounted) {
            wait = _reading(context, tr('Double-checking with on-device AI…'));
          }
        },
      );
      wait?.call();
      if (!context.mounted) return null;
      if (merged != null) {
        shown = merged;
        deviceUsed = true;
      }
    }
    final out = await showDuitfulSheet<ScanSheetResult>(
      context,
      (_) => ScanSheet(
        state: state,
        now: now(),
        read: shown,
        image: path,
        forSplit: forSplit,
        raw: text,
        cloudUsed: aiUsed,
        deviceUsed: deviceUsed,
        api: api,
        save: save,
      ),
    );
    if (out is ScanRetake) continue;
    if (out is ScanAdded) onPhoto?.call(path);
    return out;
  }
  return null;
}

/// A small "reading" dialog; the returned function closes it (once).
VoidCallback _reading(BuildContext context, String label) =>
    aiReadingDialog(context, label, key: const Key('scan-reading'));
