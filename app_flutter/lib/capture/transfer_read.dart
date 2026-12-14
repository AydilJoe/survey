// Payment screenshot (app/transfer-read.js, task transfer-read, Kira AI+).
// A bank or e-wallet transfer / payment screenshot read by the cloud into one
// card to confirm: amount, money in or out, who, date, wallet and category.
// The server already checked the amount against its own reading of the
// picture; here only the shapes, the lists sent and the account-number strip
// (aiCloudCheck). Nothing is booked until Save.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../data/js.dart' show jsString;
import '../data/state.dart';
import '../data/wallets.dart';
import '../pro/ai_cloud.dart' show aiInList;
import 'capture_queue.dart' show CaptureBook;

/// AI_IMAGE_MAX_SIDE: the long side sent to the cloud, at most.
const int kAiImageMaxSide = 1280;

/// The server's IMAGE_MAX_B64.
const int kAiImageMaxB64 = 1200000;

/// aiCloudImage: a downscaled JPEG as base64 (≤ 1280px, under the server's
/// size cap). Null when the bytes aren't a picture.
({String image, String imageMime})? aiCloudImage(List<int> bytes) {
  final im = img.decodeImage(Uint8List.fromList(bytes));
  if (im == null) return null;
  final long = max(im.width, im.height);
  final out = long > kAiImageMaxSide
      ? img.copyResize(
          im,
          width: im.width >= im.height ? kAiImageMaxSide : null,
          height: im.width >= im.height ? null : kAiImageMaxSide,
          interpolation: img.Interpolation.average,
        )
      : im;
  for (final q in const [82, 68, 52]) {
    final b64 = base64Encode(img.encodeJpg(out, quality: q));
    if (b64.length <= kAiImageMaxB64) {
      return (image: b64, imageMime: 'image/jpeg');
    }
  }
  return null;
}

double? _amt(Object? v) {
  final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  return n != null && n.isFinite && n > 0 && n <= 1e9
      ? (n * 100).round() / 100
      : null;
}

/// aiCloudCheck for transfer-read.
Json? transferReadCheck(Object? output, Json input) {
  if (output is! Map) return null;
  final amount = _amt(output['amount']);
  if (amount == null) return null;
  final out = <String, dynamic>{'amount': amount};
  final dir = output['direction'];
  if (dir == 'in' || dir == 'out') out['direction'] = dir;
  final cp = output['counterparty'];
  if (cp is String) {
    var who = cp
        .replaceAll(RegExp(r'\d{4,}'), ' ')
        .replaceAll(RegExp(r'[*x•]{2,}\s*\d*', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (who.length > 60) who = who.substring(0, 60);
    if (who.isNotEmpty &&
        RegExp(r'[a-z]', caseSensitive: false).hasMatch(who) &&
        !RegExp(r'https?:|www\.', caseSensitive: false).hasMatch(who)) {
      out['counterparty'] = who;
    }
  }
  final date = output['date'];
  if (date is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
    out['date'] = date;
  }
  final prov = aiInList(output['provider'], input['providers']);
  if (prov != null) out['provider'] = prov;
  final cat = aiInList(output['category'], input['categories']);
  if (cat != null) out['category'] = cat;
  return out;
}

/// xferProviders: the brand names the model may answer with.
List<String> transferProviders() => [for (final b in kBrands.take(60)) b.name];

/// xferWalletFor: the wallet linked to that brand, else one its apps feed.
String transferWalletFor(Json st, Object? provider) {
  if (provider is! String || provider.isEmpty) return '';
  WalletBrand? brand;
  for (final b in kBrands) {
    if (b.name == provider) brand = b;
  }
  if (brand == null) return '';
  for (final w in activeWallets(st)) {
    if (w['provider'] == brand.id) return jsString(w['id']);
  }
  if (brand.packages.isEmpty) return '';
  final w = CaptureBook(
    st,
    now: DateTime.now,
    newId: uid,
  ).walletForPkg(brand.packages.first);
  return w == null ? '' : jsString(w['id']);
}

/// transferSave: books what the card shows. 'income', 'expense' or null.
String? transferBook(
  Json st, {
  required bool moneyIn,
  required double amount,
  required String date,
  required String who,
  required String walletId,
  required String category,
  required int nowMs,
}) {
  final a = (amount * 100).round() / 100;
  if (!(a > 0)) return null;
  final iso = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)
      ? date
      : dayIso(DateTime.fromMillisecondsSinceEpoch(nowMs));
  var name = who.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (name.length > 80) name = name.substring(0, 80);
  final w = walletId.isNotEmpty && walletById(st, walletId) != null
      ? {'walletId': walletId}
      : const <String, dynamic>{};
  if (moneyIn) {
    // Stored words stay in English, like statement imports.
    if (st['income'] is! List) st['income'] = <Json>[];
    (st['income'] as List).add(<String, dynamic>{
      'id': uid(),
      'name': name.isEmpty ? 'Money in' : name,
      'amount': a,
      'month': iso.substring(0, 7),
      'day': int.tryParse(iso.substring(8, 10)) ?? 1,
      'repeatNext': false,
      'category': 'Money in',
      'note': 'Payment screenshot',
      ...w,
    });
  } else {
    if (st['dailyExpenses'] is! List) st['dailyExpenses'] = <Json>[];
    (st['dailyExpenses'] as List).add(<String, dynamic>{
      'id': uid(),
      'createdAt': nowMs,
      'kind': 'expense',
      'date': iso,
      'amount': a,
      'category': category.isEmpty ? 'Others' : category,
      'note': name,
      ...w,
    });
  }
  if (w.isNotEmpty) st['walletLast'] = walletId;
  return moneyIn ? 'income' : 'expense';
}
