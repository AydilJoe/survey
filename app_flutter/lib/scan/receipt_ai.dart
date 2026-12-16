// Kira AI+ and receipts (app/ocr.js receiptSecondOpinion / scanRetry, task
// receipt-read).
//
// 1. After the phone reads a receipt and is unsure, the redacted text (never
//    the photo) is checked once: the answer may fill an empty shop name the
//    text prints and an empty, plausible date. Never the total: on the web
//    too the receipt's own reading decides it.
// 2. "Read again with Kira AI+" (1.108.0), only while the total is missing
//    or unsure: a smaller copy of the photo and the phone's text. A total
//    comes back only as one more figure to pick ("Kira AI+ read RM x · Use
//    this"), never filled; a shop fills only an empty box. One per scan.
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../capture/transfer_read.dart' show aiCloudImage;
import '../data/state.dart';
import '../data/tier.dart';
import '../debts/debt_letter.dart' show aiWordsInText;
import '../pro/ai_cloud.dart' show aiAmountInText, aiCloudAllowed, aiInList;
import '../pro/ai_cloud_ui.dart' show aiCloudRun;
import '../pro/ai_plus.dart' show AiPlusApi;
import '../voice/voice_learn.dart' show scanAllCategories;
import 'receipt_extract.dart';

/// Reads the photo for "Read again"; tests put a fake here.
Future<List<int>> Function(String path) receiptPhotoBytes = (p) =>
    File(p).readAsBytes();

double? _amt(Object? v) {
  final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  return n != null && n.isFinite && n > 0 && n <= 1e9
      ? (n * 100).roundToDouble() / 100
      : null;
}

/// The client check (aiCloudCheck receipt-read).
Json? receiptReadCheck(Object? output, Json input) {
  if (output is! Map) return null;
  final text = '${input['ocrText'] ?? ''}';
  final out = <String, dynamic>{};
  if (output['total'] != null && aiAmountInText(output['total'], text)) {
    out['total'] = _amt(output['total']);
  } else if (input['image'] != null &&
      output['seen'] == 'image' &&
      _amt(output['total']) != null) {
    // Found in the model's own reading of the photo: offered, never filled.
    out['total'] = _amt(output['total']);
    out['seen'] = 'image';
  }
  if (out['total'] == null) out.remove('total');
  final date = output['date'];
  if (date is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
    out['date'] = date;
  }
  final vendor = aiWordsInText(output['vendor'], text);
  if (vendor != null) {
    out['vendor'] = vendor.length > 80 ? vendor.substring(0, 80) : vendor;
  }
  final cat = aiInList(output['category'], input['categories']);
  if (cat != null) out['category'] = cat;
  return out.isEmpty ? null : out;
}

/// Is the phone's read unsure enough to ask (receiptSecondOpinion)?
bool receiptWantsCloud(ReceiptRead r) =>
    r.total.value == null ||
    r.total.confidence != Confidence.high ||
    r.vendor.value.isEmpty ||
    r.date.value.isEmpty;

String _norm(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

/// mergeReceiptOpinion, as far as the confirm sheet uses it: an empty shop
/// the text prints, an empty date within the last two years. Null: nothing.
ReceiptRead? receiptMergeCloud(
  ReceiptRead r,
  Json ai,
  String text,
  DateTime today,
) {
  var vendor = r.vendor, date = r.date;
  final v = '${ai['vendor'] ?? ''}';
  if (vendor.value.isEmpty &&
      r.total.candidates.isNotEmpty &&
      v.length >= 3 &&
      _norm(text).contains(_norm(v))) {
    vendor = ReadField(v, Confidence.medium, line: 'ai+');
  }
  final d = DateTime.tryParse('${ai['date'] ?? ''}');
  if (date.value.isEmpty && d != null) {
    final days = today.difference(d).inHours / 24;
    if (days > -1.5 && days < 730) {
      date = ReadField('${ai['date']}', Confidence.medium, line: 'ai+');
    }
  }
  if (identical(vendor, r.vendor) && identical(date, r.date)) return null;
  return ReceiptRead(r.total, vendor, date, r.category, r.items);
}

List<String> _cats(Json st) => scanAllCategories(st).take(60).toList();

/// The automatic text-only check. Returns the read to show (the same one
/// when nothing was added) and whether Kira AI+ filled anything.
Future<({ReceiptRead read, bool used})> receiptCloudCheck(
  BuildContext context, {
  required DuitfulState state,
  required AiPlusApi? api,
  required ReceiptRead read,
  required String text,
  required DateTime now,
  required VoidCallback save,
}) async {
  final st = state.raw;
  if (api == null ||
      text.trim().isEmpty ||
      !receiptWantsCloud(read) ||
      !aiCloudAllowed(st, now.millisecondsSinceEpoch)) {
    return (read: read, used: false);
  }
  try {
    final out = await aiCloudRun(
      context,
      state: state,
      api: api,
      task: 'receipt-read',
      input: {
        'ocrText': text.length > 12000 ? text.substring(0, 12000) : text,
        'categories': _cats(st),
      },
      now: now,
      save: save,
      check: receiptReadCheck,
    );
    final res = out.result;
    final merged = res == null ? null : receiptMergeCloud(read, res, text, now);
    return merged == null
        ? (read: read, used: false)
        : (read: merged, used: true);
  } catch (_) {
    return (read: read, used: false);
  }
}

/// aiRetryAllowed: a cloud tier switched on (Free sees nothing new).
bool receiptRetryAllowed(Json st, DateTime now) =>
    kiraTier(st, now) != KiraTier.free &&
    aiCloudAllowed(st, now.millisecondsSinceEpoch);

/// "Read again with Kira AI+": the photo and the text. Null: nothing read.
Future<({double total, String vendor})?> receiptRetryRead(
  BuildContext context, {
  required DuitfulState state,
  required AiPlusApi api,
  required List<int>? photo,
  required String text,
  required DateTime now,
  required VoidCallback save,
}) async {
  final st = state.raw;
  final img = photo == null ? null : aiCloudImage(photo);
  final ocr = text.length > 12000 ? text.substring(0, 12000) : text;
  if (img == null && ocr.trim().isEmpty) return null;
  try {
    final out = await aiCloudRun(
      context,
      state: state,
      api: api,
      task: 'receipt-read',
      input: {
        'categories': _cats(st),
        if (ocr.trim().isNotEmpty) 'ocrText': ocr,
        if (img != null) ...{'image': img.image, 'imageMime': img.imageMime},
      },
      now: now,
      save: save,
      check: receiptReadCheck,
    );
    final total = _amt(out.result?['total']);
    if (total == null) return null;
    return (total: total, vendor: '${out.result?['vendor'] ?? ''}');
  } catch (_) {
    return null;
  }
}
