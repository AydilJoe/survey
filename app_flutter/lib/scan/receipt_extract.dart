// What a receipt says (app/receipt-extract.js): the total and how sure we
// are, the shop, the date, a category, and whether the items add up. Pure.
//
// The rule everything serves: never fill in a total the receipt doesn't
// print. The TOTAL line, what was paid and the receipt's own sums all
// agreeing is "high"; two is "medium" (Check); none means the person picks
// from the printed figures.

import '../i18n.dart';
import 'receipt_items.dart';

RegExp _i(String s) => RegExp(s, caseSensitive: false);

final _moneyEnd = _i(
  r'(-|\()?\s*(?:RM|MYR)?\s*(\d{1,3}(?:,\d{3})+|\d{1,6})[.,](\d{2})\)?\s*(-)?\s*$',
);
final _taxSummary = _i(
  r'\b(tax\s*(&|and)?\s*charges?\s*summary|tax\s*summary|gst\s*summary|sst\s*summary|summary\s*of\s*tax|tax\s*code|taxable|amount\s*\(excl|gst\s*@|sst\s*@\s*\d)',
);
final _notAmountLine = _i(
  r'\b(invoice|inv\.?\s*no|receipt\s*no|order\s*(no|#|number)?|bill\s*no|table|pax|cashier|tel|phone|date|time|qty|quantity|reg\.?\s*no|gst\s*(id|no)|sst\s*(id|no|reg)|tin)\b',
);
final _labelTotal = _i(
  r'\b(grand\s*total|total\s*amount|total\s*\(?(rm|myr)\)?|total\s*due|amount\s*due|amount\s*payable|nett?\s*total|total\s*nett?|total\s*sales?|total\s*incl|jumlah\s*(besar|perlu\s*dibayar)?|total)\b',
);
final _notTotal = _i(
  r'\b(sub\s*-?\s*total|jumlah\s*kecil|total\s*(qty|quantity|items?|savings?|discount|tax|gst|sst|excl|before)|items?\s*total|total\s*(item|pcs|unit))\b',
);
final _payment = _i(
  r"\b(visa|master\s?card|mastercard|amex|american\s*express|unionpay|mydebit|debit\s*card|credit\s*card|card|cash|tunai|duitnow|e-?wallet|tng|touch\s*'?\s*n\s*go|grab\s?pay|boost|shopee\s?pay|qr\s*pay|paid|tendered|bayaran)\b",
);
final _change = _i(r'\b(change|baki|wang\s*(kembali|baki)|duit\s*kembali)\b');
final _subtotal = _i(r'\b(sub\s*-?\s*total|jumlah\s*kecil|total\s*before\s*(tax|sst|gst))\b');
final _charge = _i(
  r'\b(service\s*(charge|tax)?|svc\.?\s*(chg|charge)?|s\/?c\b|caj\s*perkhidmatan|sst|gst|tax|cukai|rounding|round(ed)?\s*adj|bill\s*rounding|pembundaran|[a-z]?ounding)\b',
);
final _discount = _i(r'\b(discount|diskaun|voucher|promo|less|member\s*disc)\b');
final _cashWord = _i(r'\b(cash|tunai)\b');

double _r2(num n) => (n * 100).round() / 100;

/// rxAmountAtEnd: the signed figure at the end of a line.
double? receiptAmountAtEnd(String line) {
  final m = _moneyEnd.firstMatch(line);
  if (m == null) return null;
  final v = double.tryParse('${m[2]!.replaceAll(',', '')}.${m[3]}');
  if (v == null) return null;
  return m[1] != null || m[4] != null ? -v : v;
}

class RxLine {
  const RxLine(this.i, this.text, this.box);
  final int i;
  final String text;
  final OcrWord? box;
}

List<RxLine> _lines(String text, List<OcrWord?>? boxes) {
  final raw = text
      .replaceAllMapped(RegExp(r'[oO](?=[.,]\d{2}\b)'), (_) => '0')
      .split(RegExp(r'\r?\n'));
  final out = <RxLine>[];
  for (var i = 0; i < raw.length; i++) {
    final t = raw[i].replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) continue;
    out.add(RxLine(i, t, boxes != null && i < boxes.length ? boxes[i] : null));
  }
  return out;
}

enum TotalKind { total, payment, computed }

class TotalCandidate {
  const TotalCandidate({
    required this.kind,
    required this.value,
    required this.line,
    this.box,
    this.label = '',
    this.subtotal = 0,
    this.parts = 0,
  });
  final TotalKind kind;
  final double value;
  final String line;
  final OcrWord? box;

  /// payment: "VISA" (the card line's words) or "Cash".
  final String label;
  final double subtotal;
  final int parts;
}

/// receiptTotalCandidates: every way the receipt states its total.
List<TotalCandidate> receiptTotalCandidates(
  String text, {
  List<OcrWord?>? boxes,
}) {
  final lines = _lines(text, boxes);
  final end = lines.indexWhere((l) => _taxSummary.hasMatch(l.text));
  final main = end >= 0 ? lines.sublist(0, end) : lines;
  TotalCandidate? labelled;
  final paid = <(double, RxLine, bool)>[];
  var change = 0.0;
  var subIdx = -1;
  for (var k = 0; k < main.length; k++) {
    final l = main[k];
    final v = receiptAmountAtEnd(l.text);
    if (v == null) continue;
    if (_subtotal.hasMatch(l.text)) {
      if (subIdx < 0) subIdx = k;
      continue;
    }
    if (_labelTotal.hasMatch(l.text) && !_notTotal.hasMatch(l.text) && v > 0) {
      labelled = TotalCandidate(
        kind: TotalKind.total,
        value: _r2(v),
        line: l.text,
        box: l.box,
      );
      continue;
    }
    if (_change.hasMatch(l.text)) {
      change = v.abs();
      continue;
    }
    if (_payment.hasMatch(l.text) && v > 0 && !_notAmountLine.hasMatch(l.text)) {
      paid.add((v, l, !_cashWord.hasMatch(l.text)));
    }
  }
  final out = <TotalCandidate>[?labelled];
  if (paid.isNotEmpty) {
    final sum = _r2(paid.fold<double>(0, (s, p) => s + p.$1) - change);
    final first = paid.first.$2;
    var label = 'Cash';
    if (paid.any((p) => p.$3)) {
      final l = first.text
          .replaceAll(_moneyEnd, '')
          .trim()
          .replaceAll(RegExp(r'\s+'), ' ');
      label = l.isEmpty ? 'Card' : l;
    }
    if (sum > 0) {
      out.add(
        TotalCandidate(
          kind: TotalKind.payment,
          value: sum,
          line: first.text,
          box: first.box,
          label: label.length > 24 ? label.substring(0, 24) : label,
        ),
      );
    }
  }
  if (subIdx >= 0) {
    final sub = receiptAmountAtEnd(main[subIdx].text)!;
    var sum = sub;
    var parts = 0;
    for (var k = subIdx + 1; k < main.length; k++) {
      final t = main[k].text;
      if (_labelTotal.hasMatch(t) && !_notTotal.hasMatch(t)) break;
      if (_payment.hasMatch(t) || _change.hasMatch(t)) break;
      final v = receiptAmountAtEnd(t);
      if (v == null) continue;
      if (v.abs() > sub.abs() * 0.35) continue;
      if (_discount.hasMatch(t)) {
        sum -= v.abs();
        parts++;
      } else if (_charge.hasMatch(t)) {
        sum += v;
        parts++;
      }
    }
    if (sub > 0) {
      out.add(
        TotalCandidate(
          kind: TotalKind.computed,
          value: _r2(sum),
          subtotal: _r2(sub),
          parts: parts,
          line: main[subIdx].text,
          box: main[subIdx].box,
        ),
      );
    }
  }
  return out;
}

enum Confidence { high, medium, low }

class TotalChoice {
  const TotalChoice({
    required this.value,
    required this.confidence,
    required this.agree,
    required this.source,
    required this.candidates,
  });
  final double? value;
  final Confidence confidence;
  final List<TotalKind> agree;
  final TotalCandidate? source;
  final List<TotalCandidate> candidates;
}

/// receiptChooseTotal.
TotalChoice receiptChooseTotal(List<TotalCandidate> list) {
  bool agree(TotalCandidate a, TotalCandidate b) =>
      (a.value - b.value).abs() <= 0.05;
  TotalCandidate? by(TotalKind k) {
    for (final c in list) {
      if (c.kind == k) return c;
    }
    return null;
  }

  final l = by(TotalKind.total), p = by(TotalKind.payment);
  final c = by(TotalKind.computed);
  if (l != null && p != null && c != null && agree(l, p) && agree(l, c)) {
    return TotalChoice(
      value: l.value,
      confidence: Confidence.high,
      agree: const [TotalKind.total, TotalKind.payment, TotalKind.computed],
      source: l,
      candidates: list,
    );
  }
  for (final (a, b) in [(l, p), (l, c), (p, c)]) {
    if (a != null && b != null && agree(a, b)) {
      final src = [a, b].firstWhere(
        (x) => x.kind == TotalKind.total,
        orElse: () => [a, b].firstWhere((x) => x.kind == TotalKind.payment),
      );
      return TotalChoice(
        value: src.value,
        confidence: Confidence.medium,
        agree: [a.kind, b.kind],
        source: src,
        candidates: list,
      );
    }
  }
  final printed = [?l, ?p];
  if (printed.length == 1 && c == null) {
    return TotalChoice(
      value: printed.first.value,
      confidence: Confidence.medium,
      agree: [printed.first.kind],
      source: printed.first,
      candidates: list,
    );
  }
  return TotalChoice(
    value: null,
    confidence: Confidence.low,
    agree: const [],
    source: null,
    candidates: list,
  );
}

class ItemsCheck {
  const ItemsCheck({
    required this.items,
    required this.sum,
    required this.charges,
    required this.against,
    required this.basis,
    required this.match,
    required this.off,
  });
  final List<ReceiptItem> items;
  final double sum;
  final double charges;
  final double? against;
  final String basis;
  final bool? match;
  final double? off;
}

/// receiptItemsCheck: the items against the printed subtotal.
ItemsCheck receiptItemsCheck(String text, double? total) {
  ReceiptItems? read;
  try {
    read = splitParseReceiptItems(text);
  } catch (_) {}
  final items = read?.items ?? const <ReceiptItem>[];
  final sum = _r2(items.fold<double>(0, (s, i) => s + i.price));
  TotalCandidate? comp;
  for (final c in receiptTotalCandidates(text)) {
    if (c.kind == TotalKind.computed) comp = c;
  }
  double? against;
  var basis = '';
  if (comp != null && comp.subtotal > 0) {
    against = comp.subtotal;
    basis = 'subtotal';
  } else if ((total ?? 0) > 0 && read != null) {
    against = _r2(total! - read.charges);
    basis = 'total';
  }
  return ItemsCheck(
    items: items,
    sum: sum,
    charges: read?.charges ?? 0,
    against: against,
    basis: basis,
    match: against != null && items.isNotEmpty
        ? (sum - against).abs() <= 0.05
        : null,
    off: against != null ? _r2(sum - against) : null,
  );
}

/* ---------- vendor ---------- */

final _legal = _i(
  r'\b(sdn\.?\s*bhd\.?|s\/b|bhd\.?|berhad|enterprise|ent\.?|plt|trading|holdings?|resources|ventures|co\.?\s*ltd|pte\.?\s*ltd|ltd|inc)\b',
);
final _regNo = _i(r'\(?\b(\d{6,12}[-\s]?[a-z]?|\d{4,}-[a-z]|[a-z]{2}\d{6,}-?[a-z]?)\b\)?');
final _headerStop = _i(
  r'\b(reg(istration)?\.?\s*(no)?|co\.?\s*(reg|no)|company\s*no|ssm|gst|sst|tin\b|tel|phone|fax|hp\b|email|www\.|@|jalan|jln|lorong|lrg|taman|tmn|persiaran|lebuh|lot\s*\d|no\.?\s*\d|level\s*\d|lg?f?\s*\d|tingkat\s*\d|blok|block|menara|plaza|wisma|kompleks|bandar|kuala|selangor|johor|penang|pulau|perak|kedah|melaka|sabah|sarawak|pahang|terengganu|kelantan|negeri|wilayah|persekutuan|malaysia|\d{5}\b)',
);
final _legalWord = _i(r'\b(sdn\.?\s*bhd|bhd|berhad|plt|enterprise|s\/b)\b');

String receiptTitle(String s) => s
    .toLowerCase()
    .replaceAllMapped(
      RegExp(r"\b([a-z])([a-z']*)"),
      (m) => '${m[1]!.toUpperCase()}${m[2]}',
    )
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String receiptVendorClean(String line) {
  var s = line.replaceAll(_regNo, ' ').replaceAll(_legal, ' ');
  s = s
      .replaceAll(RegExp(r"[^A-Za-z0-9&'@.\- ]+"), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return s.replaceAll(RegExp(r'^[\W_]+|[\W_]+$'), '');
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '');

/// rxSimilar: 1 − edit distance / longer length, on letters and digits.
double receiptSimilar(String a, String b) {
  final x = _norm(a), y = _norm(b);
  if (x.isEmpty || y.isEmpty) return 0;
  if (x == y) return 1;
  var prev = List<int>.generate(y.length + 1, (j) => j);
  for (var i = 1; i <= x.length; i++) {
    final cur = <int>[i];
    for (var j = 1; j <= y.length; j++) {
      final a1 = prev[j] + 1, b1 = cur[j - 1] + 1;
      final c1 = prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1);
      cur.add([a1, b1, c1].reduce((p, q) => p < q ? p : q));
    }
    prev = cur;
  }
  return 1 - prev[y.length] / (x.length > y.length ? x.length : y.length);
}

class ReadField {
  const ReadField(
    this.value,
    this.confidence, {
    this.line = '',
    this.box,
    this.matched = false,
  });
  final String value;
  final Confidence confidence;
  final String line;
  final OcrWord? box;
  final bool matched;
}

/// receiptVendor: the shop from the first header lines; a name saved
/// before (≥ 0.8 alike) is used as the person spelled it.
ReadField receiptVendor(
  String text, {
  List<OcrWord?>? boxes,
  List<String> vendors = const [],
}) {
  final lines = _lines(text, boxes);
  final header = <RxLine>[];
  for (final l in lines.take(8)) {
    if (_headerStop.hasMatch(l.text) || receiptAmountAtEnd(l.text) != null) {
      break;
    }
    header.add(l);
    if (header.length >= 3) break;
  }
  final scored = <(RxLine, int, bool, String)>[];
  for (var idx = 0; idx < header.length; idx++) {
    final l = header[idx];
    var name = receiptVendorClean(l.text.split(',').first);
    if (!name.split(' ').any((w) => RegExp('[a-z]{2,}', caseSensitive: false).hasMatch(w))) {
      name = '';
    }
    if (name.length >= 3) scored.add((l, idx, _legalWord.hasMatch(l.text), name));
  }
  if (scored.isEmpty) return const ReadField('', Confidence.low);
  final best = scored.firstWhere((x) => !x.$3, orElse: () => scored.first);
  (String, double, RxLine)? match;
  for (final v in vendors) {
    for (final x in scored) {
      final sim = receiptSimilar(x.$4, v);
      if (sim >= 0.8 && (match == null || sim > match.$2)) match = (v, sim, x.$1);
    }
  }
  if (match != null) {
    return ReadField(
      match.$1,
      Confidence.high,
      line: match.$3.text,
      box: match.$3.box,
      matched: true,
    );
  }
  final words = best.$4.split(' ');
  final tidy =
      words.length <= 6 &&
      words.every((w) => w.length >= 2 || RegExp(r'^[&@]$').hasMatch(w));
  return ReadField(
    receiptTitle(best.$4),
    tidy && best.$2 == 0 ? Confidence.high : Confidence.medium,
    line: best.$1.text,
    box: best.$1.box,
  );
}

/* ---------- date ---------- */

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'mei': 5, 'jun': 6, //
  'jul': 7, 'aug': 8, 'ogo': 8, 'sep': 9, 'oct': 10, 'okt': 10, 'nov': 11,
  'dec': 12, 'dis': 12,
};

/// receiptDate: day first (Malaysia); 2 days ahead to 800 days back.
ReadField receiptDate(
  String text, {
  required String today,
  List<OcrWord?>? boxes,
}) {
  final t0 = DateTime.parse('${today}T12:00:00');
  String iso(int y, int m, int d) {
    if (y < 100) y += 2000;
    if (!(m >= 1 && m <= 12 && d >= 1 && d <= 31)) return '';
    final dt = DateTime.utc(y, m, d);
    if (dt.month != m) return '';
    final days =
        (t0.millisecondsSinceEpoch - dt.millisecondsSinceEpoch) / 864e5;
    if (days < -2 || days > 800) return '';
    return '$y-${'$m'.padLeft(2, '0')}-${'$d'.padLeft(2, '0')}';
  }

  final found = <(String, RxLine, bool)>[];
  final ymd = RegExp(r'\b(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})\b');
  final dmy = RegExp(r'\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})\b');
  final dMon = _i(r'\b(\d{1,2})[\s-]*([a-z]{3})[a-z]*[\s,-]*(\d{2,4})\b');
  final dateWord = _i(r'\b(date|tarikh|tkh)\b');
  for (final l in _lines(text, boxes)) {
    final t = l.text;
    final labelled = dateWord.hasMatch(t);
    RegExpMatch? m;
    if ((m = ymd.firstMatch(t)) != null) {
      found.add((iso(int.parse(m![1]!), int.parse(m[2]!), int.parse(m[3]!)), l, labelled));
    } else if ((m = dmy.firstMatch(t)) != null) {
      found.add((iso(int.parse(m![3]!), int.parse(m[2]!), int.parse(m[1]!)), l, labelled));
    } else if ((m = dMon.firstMatch(t)) != null &&
        _months.containsKey(m![2]!.toLowerCase())) {
      found.add((
        iso(int.parse(m[3]!), _months[m[2]!.toLowerCase()]!, int.parse(m[1]!)),
        l,
        labelled,
      ));
    }
  }
  final ok = found.where((f) => f.$1.isNotEmpty).toList();
  if (ok.isEmpty) return const ReadField('', Confidence.low);
  final best = ok.firstWhere((f) => f.$3, orElse: () => ok.first);
  return ReadField(
    best.$1,
    best.$3 ? Confidence.high : Confidence.medium,
    line: best.$2.text,
    box: best.$2.box,
  );
}

/* ---------- category ---------- */

final _catRules = <(String, int, RegExp)>[
  ('Bills', 3, _i(r'\b(tnb|tenaga\s*nasional|syabas|air\s*selangor|indah\s*water|iwk|unifi|maxis|celcom|digi|u\s*mobile|yes\s*4g|time\s*fibre|astro|netflix|spotify|youtube\s*premium|icloud|google\s*one|disney\+?|hotlink|xpax|bil\s*elektrik|bil\s*air)\b')),
  ('Fuel', 3, _i(r'\b(petronas|shell|petron|caltex|bhpetrol|ron\s?9[57]|diesel|primax|v-?power|fuel)\b')),
  ('Groceries', 3, _i(r"\b(99\s?speed\s?mart|speedmart|lotus'?s|tesco|giant|mydin|aeon\s?big|aeon|jaya\s?grocer|village\s?grocer|econsave|nsk|hero\s?market|kk\s?super\s?mart|family\s?mart|7-?eleven|cold\s?storage|mercato|tunas\s?manja|pasar\s?raya|supermarket|hypermarket|mini\s?market|grocer(y|ies)?)\b")),
  ('Groceries', 1, _i(r'\b(\d+(\.\d+)?\s?kg|sayur|bawang|beras|rice\s*\d|telur|eggs?|susu|milk|minyak|gula|sugar|tepung|garam|ikan|daging|buah|fruits?|vegetables?|detergent|shampoo|tissue)\b')),
  ('Health', 3, _i(r'\b(farmasi|pharmacy|guardian|watsons|caring|big\s?pharmacy|aa\s?pharmacy|klinik|clinic|hospital|dental|pergigian|optometr|ubat|panadol|vitamin)\b')),
  ('Books', 3, _i(r'\b(popular|mph|kinokuniya|bookstore|book\s?store|kedai\s?buku|textbook)\b')),
  ('Transport', 3, _i(r"\b(grab\s*(car|ride)?|touch\s?'?n\s?go\s*reload|rapid\s?kl|ktm|lrt|mrt|parking|letak\s?kereta|toll|plus\s?malaysia|airasia)\b")),
  ('Shopping', 3, _i(r'\b(uniqlo|h&m|padini|parkson|ikea|mr\.?\s?d\.?i\.?y|daiso|eco-?shop|shopee|lazada)\b')),
  ('Food', 3, _i(r'\b(service\s*charge|caj\s*perkhidmatan|table(\s*no)?|pax|dine[\s-]?in|take[\s-]?away|tapau|order\s*(no|#)|restoran|restaurant|kopitiam|mamak|cafe|kafe|coffee|bistro|kitchen|food\s*court|medan\s*selera|nyonya)\b')),
  ('Food', 1, _i(r'\b(nasi|laksa|mee|mi\s*goreng|kuey\s*teow|kway\s*teow|hor\s*fun|roti|teh|kopi|tarik|rendang|satay|sate|soup|sup|noodles?|rice|ayam|chicken|fish|kerabu|lemak|penyet|tom\s*yam|dim\s*sum|burger|pizza|latte|americano|mocha|milo|ais|iced|set\s*lunch|goreng|bakar)\b')),
];

/// receiptCategory: the shop's past category, else the receipt's words
/// (name and shape weigh 3, each dish or produce word 1).
ReadField receiptCategory(
  String text, {
  String vendor = '',
  String? Function(String vendor)? history,
}) {
  if (vendor.isNotEmpty && history != null) {
    final h = history(vendor);
    if (h != null && h.isNotEmpty) return ReadField(h, Confidence.high, line: 'history');
  }
  final score = <String, int>{};
  final order = <String>[];
  final lines = text.split(RegExp(r'\r?\n')).take(80).toList();
  for (final (cat, w, rx) in _catRules) {
    void add(int n) {
      if (!score.containsKey(cat)) order.add(cat);
      score[cat] = (score[cat] ?? 0) + n;
    }

    if (rx.hasMatch(vendor)) add(w * 2);
    for (final l in lines) {
      if (rx.hasMatch(l)) add(w);
    }
  }
  if (score.isEmpty) return const ReadField('', Confidence.low);
  // Stable by first appearance, as Object.entries + sort.
  final ranked = [...order]..sort((a, b) => score[b]!.compareTo(score[a]!));
  final s = score[ranked.first]!;
  final second = ranked.length > 1 ? score[ranked[1]]! : 0;
  return ReadField(
    ranked.first,
    s >= 4 && s >= second * 2 ? Confidence.high : Confidence.medium,
    line: 'keywords',
  );
}

class ReceiptRead {
  const ReceiptRead(this.total, this.vendor, this.date, this.category, this.items);
  final TotalChoice total;
  final ReadField vendor;
  final ReadField date;
  final ReadField category;
  final ItemsCheck items;
}

/// receiptExtract: everything the confirm sheet needs from one read.
ReceiptRead receiptExtract(
  String text, {
  required String today,
  List<OcrWord?>? boxes,
  List<String> vendors = const [],
  String? Function(String vendor)? history,
}) {
  final total = receiptChooseTotal(receiptTotalCandidates(text, boxes: boxes));
  final vendor = receiptVendor(text, boxes: boxes, vendors: vendors);
  return ReceiptRead(
    total,
    vendor,
    receiptDate(text, today: today, boxes: boxes),
    receiptCategory(text, vendor: vendor.value, history: history),
    receiptItemsCheck(text, total.value),
  );
}

/// receiptAgreeLabel: "Matches Total & VISA".
String receiptAgreeLabel(TotalChoice total) {
  if (total.agree.length < 2) return '';
  TotalCandidate? p;
  for (final c in total.candidates) {
    if (c.kind == TotalKind.payment) p = c;
  }
  String payName() {
    final w = p != null && p.label.isNotEmpty ? p.label.split(' ').first : '';
    if (!RegExp(r'^[a-z]+$', caseSensitive: false).hasMatch(w)) return tr('payment');
    if (_i(r'^(cash|tunai)$').hasMatch(w)) return tr('cash');
    return w.length <= 4 ? w.toUpperCase() : receiptTitle(w);
  }

  final names = [
    for (final k in total.agree)
      if (k != TotalKind.computed) k == TotalKind.total ? tr('Total') : payName(),
  ];
  if (names.length < 2) names.add(tr("the receipt's sums"));
  return tr('Matches {what}', {'what': names.join(' & ')});
}
