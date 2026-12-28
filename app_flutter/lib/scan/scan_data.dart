// The receipt scan's bookkeeping (app/pro.js, app/ocr.js): the free
// monthly scans, what the shop's history says, duplicates.
import '../data/js.dart';
import '../data/state.dart';
import '../data/tier.dart';
import '../i18n.dart';
import '../split/split_mine.dart' show mineFull;

/// FREE_OCR_MONTHLY.
const kFreeOcrMonthly = 5;

String _month(DateTime now) =>
    '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';

Json _usage(Json raw) => raw['ocrUsage'] is Map
    ? (raw['ocrUsage'] as Map).cast<String, Object?>()
    : {};

/// canOcr: Pro, the trial and AI+ scan freely; Free has five a month.
bool canOcr(Json raw, DateTime now) {
  if (isPro(raw, now.millisecondsSinceEpoch)) return true;
  final u = _usage(raw);
  if (u['month'] != _month(now)) return true;
  return finiteOr0(u['scans']) < kFreeOcrMonthly;
}

/// trackOcrUsage: one scan used (counted when the photo is taken).
void trackOcrUsage(Json raw, DateTime now) {
  final stats = raw['kiraStats'] is Map
      ? (raw['kiraStats'] as Map).cast<String, Object?>()
      : <String, Object?>{
          'voiceLogged': 0,
          'receiptsRead': 0,
          'splitsMatched': 0,
          'day12Dismissed': false,
        };
  stats['receiptsRead'] = finiteOr0(stats['receiptsRead']) + 1;
  raw['kiraStats'] = stats;
  if (isPro(raw, now.millisecondsSinceEpoch)) return;
  final m = _month(now);
  final u = _usage(raw);
  raw['ocrUsage'] = {
    'month': m,
    'scans': (u['month'] == m ? finiteOr0(u['scans']) : 0) + 1,
  };
}

/// refundOcrUsage: a read that found nothing gives its scan back.
void refundOcrUsage(Json raw, DateTime now) {
  if (isPro(raw, now.millisecondsSinceEpoch)) return;
  final u = _usage(raw);
  if (u['month'] != _month(now)) return;
  final n = finiteOr0(u['scans']) - 1;
  raw['ocrUsage'] = {'month': u['month'], 'scans': n < 0 ? 0 : n};
}

/// ocrScansLeftText: "3 of 5 free scans left this month", "" for Pro.
String ocrScansLeftText(Json raw, DateTime now) {
  if (isPro(raw, now.millisecondsSinceEpoch)) return '';
  final u = _usage(raw);
  final used = u['month'] == _month(now) ? finiteOr0(u['scans']) : 0;
  final left = (kFreeOcrMonthly - used).clamp(0, kFreeOcrMonthly);
  return tr('{left} of {limit} free scans left this month', {
    'left': jsNumStr(left),
    'limit': kFreeOcrMonthly,
  });
}

List<Json> _daily(Json raw) => [
  for (final e
      in (raw['dailyExpenses'] is List
          ? raw['dailyExpenses'] as List
          : const []))
    if (e is Map) e.cast<String, Object?>(),
];

/// scanKnownVendors: shops already written as a spend's note, newest first.
List<String> scanKnownVendors(Json raw) {
  final out = <String>[];
  final seen = <String>{};
  final list = _daily(raw);
  for (var i = list.length - 1; i >= 0 && out.length < 300; i--) {
    final e = list[i];
    final n = e['kind'] == 'expense' ? jsString(e['note'] ?? '').trim() : '';
    if (n.length < 3 || n.length > 40 || !seen.add(n.toLowerCase())) continue;
    out.add(n);
  }
  return out;
}

/// scanCategoryFor: the category this shop's last spend had (not Others).
String scanCategoryFor(Json raw, String vendor) {
  final key = vendor.trim().toLowerCase();
  if (key.length < 3) return '';
  final list = _daily(raw);
  for (var i = list.length - 1; i >= 0; i--) {
    final e = list[i];
    final cat = jsString(e['category'] ?? '');
    if (e['kind'] == 'expense' &&
        cat.isNotEmpty &&
        cat != 'Others' &&
        jsString(e['note'] ?? '').trim().toLowerCase() == key) {
      return cat;
    }
  }
  return '';
}

/// scanDuplicateOf: the same amount on the same day (and shop, if named).
Json? scanDuplicateOf(Json raw, double amount, String date, String vendor) {
  final v = vendor.trim().toLowerCase();
  for (final e in _daily(raw)) {
    if (e['kind'] == 'expense' &&
        // A split that counts only your share: the receipt has all of it.
        ((finiteOr0(e['amount']) - amount).abs() < 0.005 ||
            ((mineFull(raw, e) ?? 0) - amount).abs() < 0.005) &&
        e['date'] == date &&
        (v.isEmpty || jsString(e['note'] ?? '').trim().toLowerCase() == v)) {
      return e;
    }
  }
  return null;
}
