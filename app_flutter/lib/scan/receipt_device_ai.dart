// The phone's own AI as a receipt's second look (web ocr.js
// receiptSecondOpinion / mergeReceiptOpinion): asked only when the parser is
// unsure and AI+ gave nothing. It keeps a total only if the receipt prints
// it, a shop only if the text says it, a date only if plausible. The entity
// reader adds a date when none was found. Nothing leaves the phone.
import '../ai/device_ai.dart';
import '../data/state.dart' show Json;
import 'receipt_extract.dart';

final _figure = RegExp(r'\d{1,3}(?:[,\s]\d{3})+\.\d{2}|\d+\.\d{2}');

/// Every money figure the receipt prints, as "12.30".
Set<String> receiptPrinted(String text) => {
  for (final m in _figure.allMatches(text))
    (double.tryParse(m.group(0)!.replaceAll(RegExp(r'[,\s]'), '')) ?? -1)
        .toStringAsFixed(2),
};

bool _plausible(String iso, DateTime today) {
  final d = DateTime.tryParse(iso);
  if (d == null) return false;
  final days = today.difference(d).inHours / 24;
  return days > -1.5 && days < 730;
}

String _norm(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

String _iso(DateTime d) =>
    '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// mergeReceiptOpinion: the parser wins wherever it is confident; null when
/// nothing changed.
ReceiptRead? receiptMergeDevice(
  ReceiptRead r,
  AiReceipt? ai,
  Json? entities,
  String text,
  DateTime today,
) {
  var total = r.total, vendor = r.vendor, date = r.date;
  if (ai != null) {
    final t = ai.total;
    if (t != null &&
        receiptPrinted(text).contains(t.toStringAsFixed(2)) &&
        (total.value == null || total.confidence == Confidence.low)) {
      TotalCandidate? src;
      for (final c in total.candidates) {
        if (c.value.toStringAsFixed(2) == t.toStringAsFixed(2)) src = c;
      }
      total = TotalChoice(
        value: t,
        confidence: Confidence.medium,
        agree: const [],
        source: src,
        candidates: total.candidates,
      );
    }
    final m = ai.merchant;
    if (vendor.value.isEmpty &&
        m.length >= 3 &&
        _norm(text).contains(_norm(m))) {
      vendor = ReadField(m, Confidence.medium, line: 'ai');
    }
    if (date.value.isEmpty &&
        ai.date.isNotEmpty &&
        _plausible(ai.date, today)) {
      date = ReadField(ai.date, Confidence.medium, line: 'ai');
    }
  }
  if (date.value.isEmpty && entities?['dates'] is List) {
    for (final d in entities!['dates'] as List) {
      if (d is! Map || d['hasDay'] != true || d['timestamp'] is! num) continue;
      final iso = _iso(
        DateTime.fromMillisecondsSinceEpoch((d['timestamp'] as num).toInt()),
      );
      if (!_plausible(iso, today)) continue;
      date = ReadField(iso, Confidence.medium, line: 'ai');
      break;
    }
  }
  if (identical(total, r.total) &&
      identical(vendor, r.vendor) &&
      identical(date, r.date)) {
    return null;
  }
  return ReceiptRead(total, vendor, date, r.category, r.items);
}

/// Ask the phone, only when the parser needs it. Never throws; on a phone
/// without the AI or the entity model this is two quick "no"s.
Future<ReceiptRead?> receiptDeviceCheck(
  Json st,
  ReceiptRead r,
  String text,
  DateTime today, {
  void Function()? onAsk,
}) async {
  final wantAi =
      r.total.value == null ||
      r.total.confidence != Confidence.high ||
      r.vendor.value.isEmpty ||
      r.date.value.isEmpty;
  if (!wantAi) return null;
  AiReceipt? ai;
  final kit = await aiReadyKit(st);
  if (kit != null) {
    onAsk?.call();
    ai = parseAiReceiptReply(
      await aiThinking.run(
        () => kit.readReceipt(text),
        overlay: true,
        label: 'Reading your receipt',
        timeoutMs: 15000,
      ),
    );
  }
  Json? entities;
  if (r.date.value.isEmpty && (ai == null || ai.date.isEmpty)) {
    entities = await aiWithin(deviceAi.extractEntities(text), 8000);
  }
  return receiptMergeDevice(r, ai, entities, text, today);
}
