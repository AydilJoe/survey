/// Bank and e-wallet alerts read into money out, money in or neither
/// (app/capture.js: parseBankText, parseIncomingTransfer,
/// parseIncomingCredit, redactAlertSample). Pure: text in, a reading out.
/// The rules themselves are generated from the web's (capture_tables.g.dart).
library;

import '../data/js.dart';

part 'capture_tables.g.dart';

class TxnProvider {
  const TxnProvider({
    required this.id,
    required this.name,
    this.short,
    required this.country,
    required this.currency,
    required this.packages,
    required this.patterns,
  });

  final String id;
  final String name;
  final String? short;
  final String country;
  final String currency;
  final List<String> packages;
  final List<RegExp> patterns;
}

/// A spend read from an alert (parseBankText).
typedef TxnSpend = ({
  double amount,
  String merchant,
  String providerId,
  String providerName,
  String country,
  String currency,
  bool transfer,
});

/// Money in read from an alert (parseIncomingTransfer / parseIncomingCredit).
typedef TxnCredit = ({
  double amount,
  String sender,
  String currency,
  String raw,
  String providerId,
  String providerName,
  String label,
});

typedef TxnAmount = ({
  String raw,
  double amount,
  String currency,
  int index,
  int end,
  bool isBalance,
});

RegExp _i(String s) => RegExp(s, caseSensitive: false);

String normNotifText(Object? s) => (s ?? '')
    .toString()
    .replaceAll(RegExp('[  ]'), ' ')
    .replaceAll(RegExp('[’‘]'), "'")
    .replaceAll(RegExp('[“”]'), '"')
    .replaceAll(RegExp(r'\r\n?'), '\n')
    .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
    .trim();

String txnCurrencyCode(String? token, [String? fallback]) {
  var t = (token ?? '').trim().toUpperCase();
  if (t.endsWith('.')) t = t.substring(0, t.length - 1);
  switch (t) {
    case 'RM' || 'MYR' || '马币' || '馬幣' || '令吉':
      return 'MYR';
    case 'S\$' || 'SGD' || '新币' || '新幣' || '新元':
      return 'SGD';
    case 'RP' || 'IDR':
      return 'IDR';
    case '฿' || 'THB' || 'บาท':
      return 'THB';
    case '₱' || 'PHP':
      return 'PHP';
    case '₫' || 'VND' || 'Đ':
      return 'VND';
  }
  return (fallback == null || fallback.isEmpty) ? 'MYR' : fallback;
}

/// Locale-aware: "1,234.56" mostly; IDR / VND also "1.234,56" and "50.000".
double parseAmount(Object? raw, String? currency) {
  if (raw == null) return double.nan;
  final s = raw.toString().trim();
  if (s.isEmpty) return double.nan;
  if (currency == 'IDR' || currency == 'VND') {
    if (RegExp(r'^\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?$').hasMatch(s)) {
      return jsNumber(s.replaceAll('.', '').replaceFirst(',', '.'));
    }
    if (RegExp(r'^\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?$').hasMatch(s)) {
      return jsNumber(s.replaceAll(',', ''));
    }
    if (RegExp(r'^\d+,\d{1,2}$').hasMatch(s)) {
      return jsNumber(s.replaceFirst(',', '.'));
    }
    return jsNumber(s.replaceAll('.', '').replaceFirst(',', '.'));
  }
  if (RegExp(r'^\d+,\d{1,2}$').hasMatch(s)) {
    return jsNumber(s.replaceFirst(',', '.'));
  }
  return jsNumber(s.replaceAll(',', ''));
}

double _cents(double v) => (v * 100).round() / 100;

String? _g(RegExpMatch m, String name) =>
    m.groupNames.contains(name) ? m.namedGroup(name) : null;

List<TxnAmount> extractTxnAmounts(String text, String? defaultCurrency) {
  final norm = normNotifText(text);
  final out = <TxnAmount>[];
  for (final m in kTxnAmtScanRe.allMatches(norm)) {
    final curTok = _g(m, 'cpre') ?? _g(m, 'csuf') ?? '';
    final numRaw = _g(m, 'npre') ?? _g(m, 'nsuf') ?? '';
    final currency = txnCurrencyCode(curTok, defaultCurrency);
    final amount = parseAmount(numRaw, currency);
    if (!amount.isFinite || amount <= 0 || amount >= 1e9) continue;
    final before = norm.substring(m.start - 40 < 0 ? 0 : m.start - 40, m.start);
    final lineBefore = before.substring(before.lastIndexOf('\n') + 1);
    out.add((
      raw: m[0]!,
      amount: _cents(amount),
      currency: currency,
      index: m.start,
      end: m.end,
      isBalance: kTxnBalanceBefore.hasMatch(lineBefore),
    ));
  }
  return out;
}

TxnAmount? parseTxnAmtFragment(String raw, String? defaultCurrency) {
  final hits = extractTxnAmounts(raw, defaultCurrency);
  return hits.isEmpty ? null : hits.first;
}

final _mFirstLine = RegExp(r'\n[\s\S]*$');
final _mLead = RegExp(r'^[:：\-\s]+');
final _mEn = _i(
  r'\s+(?:on\s+\d|at\s+\d{1,2}:\d{2}|via\s+|using\s+|with\s+(?:your\s+)?(?:card|account|wallet)|from\s+(?:your\s+)?(?:account|card|wallet|saving|current)|ref(?:erence)?\s*(?:no\.?|id|:|#|\b)|tap\s+(?:here|to)|avail(?:able)?\s+bal|balance\b).*$',
);
final _mMs = _i(
  r'\s+(?:pada\s+\d|melalui\s+|menggunakan\s+|dari(?:pada)?\s+(?:akaun|rekening|kad|dompet)|no\.?\s*rujukan|rujukan\s*:|baki\b|saldo\b|ketik\s+(?:di\s+sini|untuk)|klik\s+untuk).*$',
);
final _mZh = _i(
  r'(?:[，,\s]*(?:可用)?(?:[余餘][额額]|[参參]考[号號]|[点點][击擊]查看|[时時][间間]|卡[号號]|尾[号號]|交易[号號])).*$',
);
final _mTh = _i(
  r'\s*(?:เมื่อ|เวลา\s*\d|ยอด(?:เงิน)?คงเหลือ|เลขอ้างอิง|แตะเพื่อ).*$',
);
final _mVi = _i(r'\s*(?:lúc\s+\d|số\s+dư|mã\s+giao\s+dịch|nội\s+dung\s*:).*$');
final _mTail = RegExp(r'[\s.,;!?…。「」、，:：\-]+$');
final _mDigits = RegExp(r'^[\d\s*#\-/.:]+$');

/// A shop or person's name without the alert's noise (cleanTxnMerchant).
String cleanTxnMerchant(Object? raw) {
  var s = normNotifText(raw ?? '').replaceFirst(_mFirstLine, '');
  s = s.replaceFirst(_mLead, '');
  s = s.replaceFirst(_mEn, '');
  s = s.replaceFirst(_mMs, '');
  s = s.replaceFirst(_mZh, '');
  s = s.replaceFirst(_mTh, '');
  s = s.replaceFirst(_mVi, '');
  s = s.replaceFirst(_mTail, '').trim();
  if (s.isEmpty || _mDigits.hasMatch(s)) return '';
  if (kTxnPayeeIsYou.hasMatch(s)) return '';
  return s.length > 60 ? s.substring(0, 60) : s;
}

TxnProvider? providerForPackage(String? pkg) {
  if (pkg == null || pkg.isEmpty) return null;
  for (final p in kTxnProviders) {
    if (p.packages.any((q) => pkg == q || pkg.startsWith('$q.'))) return p;
  }
  return null;
}

TxnProvider? providerById(String id) {
  for (final p in kTxnProviders) {
    if (p.id == id) return p;
  }
  return null;
}

/// An ad, not a payment (see app/capture.js).
bool isLikelyPromo(String? text) =>
    text != null &&
    text.isNotEmpty &&
    (kPromoDeny.any((re) => re.hasMatch(text)) || _isPrizeAd(text));

/// Failed, asked for, waiting, due or an offer (isNotDone in capture.js).
bool isNotDone(String s) {
  if (kTxnFailedDeny.hasMatch(s) || kTxnAskDeny.hasMatch(s)) return true;
  if (!kTxnLaterDeny.hasMatch(s)) return false;
  final rest = s
      .split(kTxnSentence)
      .where((x) => !kTxnLaterDeny.hasMatch(x))
      .join('. ');
  return !(kTxnDone.hasMatch(rest) && kPromoAmt.hasMatch(rest));
}

/// An ad's title over a text that doesn't say money moved (isPromoTitle).
bool isPromoTitle(String title, String text) =>
    isLikelyPromo(title) && !kTxnDone.hasMatch(text);

final _sen = RegExp(r'\.\d{2}(?!\d)');

/// A prize draw whose first figure is the prize, or which opens by telling the
/// reader to pay. A text that says the money has moved is never one.
bool _isPrizeAd(String text) {
  final first = kPromoAmt.firstMatch(text);
  final before = first == null ? text : text.substring(0, first.start);
  final each = first != null && kPromoEach.hasMatch(before);
  if (kTxnDone.hasMatch(text) && !each) return false;
  if (first != null) {
    final after = text.substring(first.end);
    if (kPromoWin.hasMatch(before) ||
        kPromoPrizeOf.hasMatch(before) ||
        kPromoWaits.hasMatch(after)) {
      return true;
    }
    if (!_sen.hasMatch(first[0]!) &&
        !kPromoPayee.hasMatch(before) &&
        kPromoNext.hasMatch(after)) {
      return true;
    }
  }
  final order = kPromoOrder.firstMatch(text);
  return (each || (order != null && order.end <= before.length)) &&
      (kPromoWin.hasMatch(text) || kPromoDraw.hasMatch(text));
}

/// Money leaving the account, or null (parseBankText).
TxnSpend? parseBankText(String text, String pkg) {
  final norm = normNotifText(text);
  if (norm.isEmpty) return null;
  if (kCaptureDeny.hasMatch(norm) || isNotDone(norm) || isLikelyPromo(norm)) {
    return null;
  }
  if (kTxnCreditCue.hasMatch(norm) && !kTxnSelfOutCue.hasMatch(norm)) {
    return null;
  }
  final pkgProvider = providerForPackage(pkg);
  TxnProvider? provider = pkgProvider;
  if (provider == null) {
    for (final p in kTxnProviders) {
      if (p.patterns.any((re) => re.hasMatch(norm))) {
        provider = p;
        break;
      }
    }
  }
  if (provider == null) return null;
  final pr = provider;

  TxnSpend? build(
    double amount,
    String? currency,
    String merchantRaw,
    bool transfer,
  ) {
    final rawM = merchantRaw.trim();
    if (rawM.isNotEmpty && kTxnPayeeIsYou.hasMatch(rawM)) return null;
    return (
      amount: _cents(amount),
      merchant: cleanTxnMerchant(rawM),
      providerId: pr.id,
      providerName: pr.name,
      country: pr.country,
      currency: (currency == null || currency.isEmpty) ? pr.currency : currency,
      transfer: transfer,
    );
  }

  // Stage 1: the app's own wording.
  for (final re in pr.patterns) {
    final m = re.firstMatch(norm);
    if (m == null) continue;
    final amount = parseAmount(m.groupCount >= 1 ? m[1] : null, pr.currency);
    if (!amount.isFinite || amount <= 0) continue;
    final rawM = m.groupCount >= 2 && m[2] != null
        ? m[2]!.trim().replaceAll(RegExp(r'\s{2,}'), ' ')
        : '';
    if (rawM.isNotEmpty && kTxnPayeeIsYou.hasMatch(rawM)) continue;
    final res = build(
      amount,
      pr.currency,
      rawM,
      identical(re, kTxnTransferOut),
    );
    if (res != null) return res;
  }
  // The shared grammar only for an app on the list.
  if (pkgProvider == null) return null;

  for (final re in kTxnTransferOutRules) {
    final m = re.firstMatch(norm);
    if (m == null) continue;
    final amt = _g(m, 'amt');
    if (amt == null) continue;
    final hit = parseTxnAmtFragment(amt, pr.currency);
    if (hit == null) continue;
    final who = _g(m, 'who');
    if (who != null && who.isNotEmpty && kTxnPayeeIsYou.hasMatch(who.trim())) {
      return null;
    }
    final res = build(hit.amount, hit.currency, who ?? '', true);
    if (res != null) return res;
  }
  for (final re in kTxnDebitRules) {
    final m = re.firstMatch(norm);
    if (m == null) continue;
    final amt = _g(m, 'amt');
    if (amt == null) continue;
    final hit = parseTxnAmtFragment(amt, pr.currency);
    if (hit == null) continue;
    final who = _firstSet([_g(m, 'who'), _g(m, 'who2'), _g(m, 'who1')]);
    if (who.isNotEmpty && kTxnPayeeIsYou.hasMatch(who.trim())) return null;
    final res = build(hit.amount, hit.currency, who, false);
    if (res != null) return res;
  }
  if (kTxnDebitCue.hasMatch(norm)) {
    final lblAmt = kTxnLabelAmt.firstMatch(norm);
    final lblWho = kTxnLabelWho.firstMatch(norm);
    final amt = lblAmt == null ? null : _g(lblAmt, 'amt');
    if (amt != null) {
      final hit = parseTxnAmtFragment(amt, pr.currency);
      if (hit != null) {
        final res = build(hit.amount, hit.currency, lblWho?[1] ?? '', false);
        if (res != null) return res;
      }
    }
    final bare = kTxnBareAt.firstMatch(norm);
    final bAmt = bare == null ? null : _g(bare, 'amt');
    if (bAmt != null) {
      final hit = parseTxnAmtFragment(bAmt, pr.currency);
      if (hit != null) {
        final res = build(
          hit.amount,
          hit.currency,
          _g(bare!, 'who') ?? '',
          false,
        );
        if (res != null) return res;
      }
    }
    final nonBal = extractTxnAmounts(
      norm,
      pr.currency,
    ).where((x) => !x.isBalance).toList();
    if (nonBal.length == 1) {
      final res = build(
        nonBal[0].amount,
        nonBal[0].currency,
        lblWho?[1] ?? '',
        false,
      );
      if (res != null) return res;
    }
  }
  return null;
}

/// JS `a || b || c` over strings: the first non-empty, else ''.
String _firstSet(List<String?> xs) {
  for (final x in xs) {
    if (x != null && x.isNotEmpty) return x;
  }
  return '';
}

final _creditVerb = _i(
  r'\b(received|credited|deposited|incoming|menerima|diterima|dikreditkan|dimasukkan|masuk|nakatanggap|natanggap)\b|(?:收到|入[账賬]|存入|[转轉]入|ได้รับ|เงินเข้า|รับโอน|nhận\s+(?:được|tiền)|cộng\s+vào|ghi\s+có)',
);
final _whoIsYou = _i(r'^(?:you|i|we|anda|saya|kami)\b');
final _whoEndsYou = _i(r'\b(?:you|have)$');
final _whoIsYouZh = RegExp(r'^(?:您|你|我|คุณ|bạn)$');

/// Money landing in the account, or null (parseIncomingTransfer).
TxnCredit? parseIncomingTransfer(String text, String pkg) {
  final raw = normNotifText(text);
  if (raw.isEmpty) return null;
  if (kCaptureDeny.hasMatch(raw) || isNotDone(raw) || isLikelyPromo(raw)) {
    return null;
  }
  if (kIncomingDeny.any((re) => re.hasMatch(raw))) return null;
  if (!_creditVerb.hasMatch(raw) && !kTxnCreditCue.hasMatch(raw)) return null;
  final provider = providerForPackage(pkg);
  final defCur = provider?.currency ?? 'MYR';
  for (var i = 0; i < kTxnIncomingPatterns.length; i++) {
    final m = kTxnIncomingPatterns[i].firstMatch(raw);
    if (m == null) continue;
    // The sender-first shapes count only when the text says it came to you.
    if (i < 4 && !kTxnCreditCue.hasMatch(raw)) continue;
    final amt = _g(m, 'amt');
    final hit = amt != null && amt.isNotEmpty
        ? parseTxnAmtFragment(amt, defCur)
        : null;
    final amount =
        hit?.amount ?? parseAmount(m.groupCount >= 1 ? m[1] : null, defCur);
    final currency = hit?.currency ?? defCur;
    if (!amount.isFinite || amount <= 0) continue;
    final whoRaw = _firstSet([
      _g(m, 'who'),
      _g(m, 'who2'),
      _g(m, 'who1'),
      m.groupCount >= 2 ? m[2] : null,
    ]).trim().replaceAll(RegExp(r'\s{2,}'), ' ');
    if (i < 4 &&
        (_whoIsYou.hasMatch(whoRaw) ||
            _whoEndsYou.hasMatch(whoRaw) ||
            _whoIsYouZh.hasMatch(whoRaw))) {
      continue;
    }
    final who = cleanTxnMerchant(whoRaw);
    return (
      amount: _cents(amount),
      sender: who,
      currency: currency,
      raw: raw,
      providerId: provider?.id ?? '',
      providerName: provider?.name ?? '',
      label: '',
    );
  }
  return null;
}

/// Refunds, reversals and cashback are labelled, never booked as pay.
String creditLabel(String text) {
  if (_i(
    r'\b(?:refund|bayaran\s+balik|pengembalian\s+dana)\b|(?:退款|คืนเงิน|hoàn\s*tiền)',
  ).hasMatch(text)) {
    return 'Refund';
  }
  if (_i(r'\b(?:revers|pembalikan)\b|(?:冲正|沖正|回冲)').hasMatch(text)) {
    return 'Reversal';
  }
  if (_i(r'\b(?:cashback|pulangan\s+tunai)\b|(?:返[现現]|เครดิตเงินคืน)')
      .hasMatch(text)) {
    return 'Cashback';
  }
  return '';
}

/// Any money in, labelled (parseIncomingCredit).
TxnCredit? parseIncomingCredit(String text, String pkg) {
  final raw = normNotifText(text);
  if (raw.isEmpty || kCaptureDeny.hasMatch(raw) || isNotDone(raw)) {
    return null;
  }
  final label = creditLabel(raw);
  var parsed = parseIncomingTransfer(raw, pkg);
  if (parsed == null &&
      label.isNotEmpty &&
      !isLikelyPromo(raw) &&
      !_i(r'\b(?:request(?:ed)?|pending|failed|unsuccessful|declined)\b')
          .hasMatch(raw)) {
    final provider = providerForPackage(pkg);
    final defCur = provider?.currency ?? 'MYR';
    final m = kCreditRefundPat.firstMatch(raw);
    final amt = m == null ? null : _g(m, 'amt');
    final hit = amt == null ? null : parseTxnAmtFragment(amt, defCur);
    if (hit != null && hit.amount > 0) {
      parsed = (
        amount: hit.amount,
        sender: '',
        currency: hit.currency,
        raw: raw,
        providerId: provider?.id ?? '',
        providerName: provider?.name ?? '',
        label: '',
      );
    }
  }
  if (parsed == null) return null;
  return (
    amount: parsed.amount,
    sender: parsed.sender,
    currency: parsed.currency,
    raw: parsed.raw,
    providerId: parsed.providerId,
    providerName: parsed.providerName,
    label: label,
  );
}

/// The body, then title + body when the title isn't in it (captureTexts).
List<String> captureTexts(String? title, String? text) {
  final t = text ?? '';
  final ti = (title ?? '').trim();
  return ti.isNotEmpty && !t.contains(ti) ? [t, '$ti. $t'] : [t];
}

/// Exactly one currency figure in the text, else null (captureRuleAmount).
double? captureRuleAmount(String text, String? defaultCurrency) {
  final set = <double>{};
  for (final h in extractTxnAmounts(text, defaultCurrency ?? 'MYR')) {
    if (h.amount > 0 && h.amount < 1e9) set.add(h.amount);
  }
  return set.length == 1 ? set.first : null;
}

/// The alert with names, account / card / reference / phone numbers and
/// emails taken out; amounts stay (redactAlertSample).
String redactAlertSample(String text) {
  var t = text.length > 2000 ? text.substring(0, 2000) : text;
  final keep = <String>[];
  String hold(Match m) {
    keep.add(m[0]!);
    return '\u0000${keep.length - 1}\u0000';
  }

  t = t.replaceAll(_i(r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}'), '[email]');
  t = t.replaceAllMapped(
    _i(
      r'(?:\bRM|\bMYR|S\$|\bSGD|\bRp|\bIDR|฿|\bTHB|₱|\bPHP)\s?\d[\d,]*(?:\.\d{1,2})?',
    ),
    hold,
  );
  t = t.replaceAll(
    RegExp(r'(?:\+?6?0)1\d[\s-]?\d{3,4}[\s-]?\d{4}\b'),
    '[phone]',
  );
  t = t.replaceAllMapped(
    _i(
      r'\b(ref(?:erence)?(?:\s*(?:no|number))?|rujukan|no\.?\s*rujukan|transaction\s+id|txn\s*id)(\.?\s*[:#]?\s*)[A-Z0-9][A-Z0-9-]{2,}',
    ),
    (m) => '${m[1]}${m[2]}[ref]',
  );
  t = t.replaceAll(RegExp(r'[*xX•·]{2,}\s?\d{2,}'), '[account]');
  t = t.replaceAllMapped(
    RegExp(r'\d[\d\s-]{2,}\d'),
    (m) => m[0]!.replaceAll(RegExp(r'\D'), '').length >= 4 ? '[number]' : m[0]!,
  );
  bool allKept(List<String> words, {required bool upper}) => words.every(
    (x) => kSampleKeep.contains(
      (upper ? x.toUpperCase() : x).replaceAll(RegExp(r'[^A-Z0-9-]'), ''),
    ),
  );
  t = t.replaceAllMapped(
    RegExp(
      r"\b(to|from|daripada|kepada|dari)(\s+)((?:[A-Z][\w'@&/-]*(?:\.[\w'@&/-]+)*)(?:\s+(?:[A-Z][\w'@&/-]*(?:\.[\w'@&/-]+)*|bin|binti|bt|bte|a\/l|a\/p|@))*)",
    ),
    (m) => allKept(m[3]!.split(RegExp(r'\s+')), upper: true)
        ? m[0]!
        : '${m[1]}${m[2]}[name]',
  );
  t = t.replaceAllMapped(
    RegExp(
      r"\b[A-Z][A-Z'@&/-]+(?:\s+(?:[A-Z][A-Z'@&/-]+|BIN|BINTI|A\/L|A\/P))+\b",
    ),
    (m) =>
        allKept(m[0]!.split(RegExp(r'\s+')), upper: false) ? m[0]! : '[name]',
  );
  return t
      .replaceAllMapped(
        RegExp('\u0000(\\d+)\u0000'),
        (m) => keep[int.parse(m[1]!)],
      )
      .replaceAll(RegExp(r'(\[name\]\s*){2,}'), '[name] ');
}
