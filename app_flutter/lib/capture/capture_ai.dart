/// The phone's AI and the entity reader for bank alerts the rules could not
/// place (app/capture.js queueFromAi, queuePendingTxnFromEntities; pro.js
/// drainCaptured steps 2 and 3). Android only. The AI labels: money in, out
/// or a move, the other side (only if the alert says it) and a category from
/// the app's list. The amount is always the one figure the alert prints,
/// found by rule. A confident rule always wins.
library;

import '../ai/device_ai.dart';
import '../data/js.dart';
import '../data/state.dart' show Json;
import 'capture_queue.dart';
import 'capture_rules.dart';

const kCaptureAiMax = 8;
const kCaptureAiTimeoutMs = 6000;

final kEntityDebitWords = RegExp(
  r'\b(?:paid|spent|charged|debited|deducted|transferred|purchase|payment|transaction|dibayar|ditolak|pembelian|pembayaran|transaksi|didebet|dipotong|nagbayad|binayaran|gumastos)\b|(?:支付|付款|消[费費]|刷卡|扣款|扣除|ชำระ|จ่าย|หักบัญชี|ใช้จ่าย|thanh\s*toán|chi\s*tiêu|trừ\s*tiền|chuyển\s*tiền)',
  caseSensitive: false,
  unicode: true,
);
final kEntityCreditWords = RegExp(
  r'\b(?:received|credited|refund(?:ed)?|reversal|cashback|menerima|diterima|dikreditkan|nakatanggap|natanggap)\b|(?:收到|入[账賬]|退款|返[现現]|ได้รับ|เงินเข้า|คืนเงิน|nhận\s+(?:được|tiền)|hoàn\s*tiền)',
  caseSensitive: false,
  unicode: true,
);
final _entityCur = RegExp(
  r'^(?:rm|myr|s\$|sgd|rp\.?|idr|฿|thb|₱|php|₫|vnd|đ|\$)$',
  caseSensitive: false,
);

/// The text the AI reads: title + body when the title adds something.
String captureTextsLast(CaptureData d) => captureTexts(d.title, d.text).last;

bool _blocked(String text) =>
    kCaptureDeny.hasMatch(text) || isNotDone(text) || isLikelyPromo(text);

/// Worth asking the AI: a listed app and exactly one figure.
bool captureAiAskable(CaptureData d) {
  final pr = providerForPackage(d.pkg);
  final text = captureTextsLast(d);
  return pr != null &&
      captureRuleAmount(text, pr.currency) != null &&
      !isPromoTitle(d.title, d.text) &&
      !_blocked(text);
}

/// entityDebitAmount: one supported-currency figure in a spend-worded alert.
double? entityDebitAmount(String text, TxnProvider? pr, Object? money) {
  if (pr == null || text.isEmpty || _blocked(text)) return null;
  if (!kEntityDebitWords.hasMatch(text) || kEntityCreditWords.hasMatch(text)) {
    return null;
  }
  final amounts = <double>{};
  for (final m in money is List ? money : const []) {
    if (m is! Map) continue;
    final cur = '${m['currency'] ?? ''}'.trim();
    if (cur.isNotEmpty && !_entityCur.hasMatch(cur)) continue;
    // Another currency than the bank's own can't be booked as it stands.
    if (cur.isNotEmpty &&
        (cur == r'$' ? 'SGD' : txnCurrencyCode(cur, pr.currency)) !=
            pr.currency) {
      continue;
    }
    final digits = '${m['text'] ?? ''}'.replaceAll(RegExp(r'[^\d.,]'), '');
    final v = parseAmount(digits, pr.currency);
    if (v.isFinite && v > 0 && v < 1e9) {
      amounts.add((v * 100).roundToDouble() / 100);
    }
  }
  return amounts.length == 1 ? amounts.first : null;
}

extension CaptureAi on CaptureBook {
  /// queueFromAi: an alert the rules could not place, labelled by the AI.
  bool queueFromAi(CaptureData d, AiAlert? ai, List<String> cats) {
    final pr = providerForPackage(d.pkg);
    final text = captureTextsLast(d);
    final amount = pr == null ? null : captureRuleAmount(text, pr.currency);
    if (pr == null ||
        amount == null ||
        ai == null ||
        ai.promo ||
        ai.direction.isEmpty ||
        ai.direction == 'ignore' ||
        _blocked(text)) {
      return false;
    }
    final at = captureTime(d);
    final who = aiNameInText(ai.counterparty, text);
    bool near(Json p) =>
        (jsNumber(p['amount']) - amount).abs() < 0.005 &&
        (at - jsNumber(p['createdAt'])).abs() < 120000;
    final base = <String, dynamic>{
      'id': newId(),
      'createdAt': at,
      'raw': d.text,
      'pkg': d.pkg,
      'amount': amount,
      'providerId': pr.id,
      'providerName': pr.name,
      'currency': extractTxnAmounts(text, pr.currency).first.currency,
      'ai': true,
    };
    if (ai.direction == 'income') {
      if (pendingCredits().any(
        (p) => CaptureBook.pendingSource(p) == pr.id && near(p),
      )) {
        return false;
      }
      queueCredit({
        ...base,
        'kind': 'income',
        'sender': who,
        'label': creditLabel(text),
      });
      return true;
    }
    if (pendingSpends().any((p) => p['providerId'] == pr.id && near(p))) {
      return false;
    }
    final spend = <String, dynamic>{
      ...base,
      'merchant': who,
      'country': pr.country,
      'category': aiCategoryIn(ai.category, cats),
      'transfer': ai.direction == 'move',
    };
    if (ai.direction == 'move') {
      // The AI only gives the direction; pairing stays rule-based.
      final i = findPairPartner(spend, 'income');
      if (i >= 0) {
        pending[i] = makeMove(spend, pending[i], false);
      } else {
        pending.add(makeMove(spend, null, false));
      }
      return true;
    }
    queueDebit({...spend, 'transfer': false});
    return true;
  }

  /// A new spend card missing its name or category: fill only the gaps.
  bool fillFromAi(String id, AiAlert? ai, List<String> cats) {
    if (ai == null || ai.promo) return false;
    final cur = byId(id);
    if (cur == null) return false;
    var changed = false;
    if (jsString(cur['merchant']).isEmpty) {
      final n = aiNameInText(ai.counterparty, jsString(cur['raw']));
      if (n.isNotEmpty) {
        cur['merchant'] = n;
        changed = true;
      }
    }
    if (jsString(cur['category']).isEmpty) {
      final c = aiCategoryIn(ai.category, cats);
      if (c.isNotEmpty) {
        cur['category'] = c;
        changed = true;
      }
    }
    if (changed) cur['ai'] = true;
    return changed;
  }

  /// queuePendingTxnFromEntities: a known app, spend words, one amount.
  bool queueFromEntities(CaptureData d, Object? money) {
    final pr = providerForPackage(d.pkg);
    final amount = entityDebitAmount(d.text, pr, money);
    if (pr == null || amount == null) return false;
    final at = captureTime(d);
    if (pending.any(
      (p) =>
          p['providerId'] == pr.id &&
          (jsNumber(p['amount']) - amount).abs() < 0.005 &&
          (at - jsNumber(p['createdAt'])).abs() < 120000,
    )) {
      return false;
    }
    pending.add({
      'id': newId(),
      'createdAt': at,
      'raw': d.text,
      'pkg': d.pkg,
      'amount': amount,
      'merchant': '',
      'providerId': pr.id,
      'providerName': pr.name,
      'country': pr.country,
      'currency': pr.currency,
    });
    return true;
  }
}

/// Spend words, no credit words, nothing to drop: worth the entity reader.
bool captureEntityAskable(CaptureData d) =>
    providerForPackage(d.pkg) != null &&
    kEntityDebitWords.hasMatch(d.text) &&
    !kEntityCreditWords.hasMatch(d.text) &&
    !isPromoTitle(d.title, d.text) &&
    !_blocked(d.text);
