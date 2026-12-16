// A receipt's dishes and charges, read from the OCR text (split.js:
// splitParseReceiptItems and its helpers), and the physical rows rebuilt from
// word boxes (splitReconstructRows). Pure: the receipt scan's "items add up"
// check uses it now, Split by items will use it too.

const kSplitItemNameMax = 40;
const kSplitItemsMax = 40;
const kSplitItemPriceMax = 10000;
const kSplitQtyExpandMax = 4;

double splitRound2(num v) => (v * 100).round() / 100;

RegExp _i(String s) => RegExp(s, caseSensitive: false);

final _chargeRx = _i(
  r'\b(SERVICE\s*CHARGE|SERVICE|SST|GST|TAX|CUKAI|ROUNDING|[A-Z]?OUNDING|ROUNDNG|PEMBUNDARAN|SRV|SVC)\b',
);
final _unitRx = _i(
  r'(?:\(\s*|@\s*)(\d{1,5}[.,]\d{2})\s*\/?\s*(?:e\s*a\b|ea\)|unit|pc)?',
);
final _unitLineRx = _i(r'^\(?\s*(\d{1,5}[.,]\d{2})\s*\/\s*[a-z]{0,3}\s*\)?\s*$');
final _summaryRx = _i(
  r"\b(TOTAL|SUB[-\s]?TOTAL|CASH|CHANGE|TUNAI|JUMLAH|DISCOUNT|DISKAUN|BAKI|NETT?\s*VALUE|AMOUNT\s*DUE|BALANCE|VISA|MASTER\s?CARD|AMEX|UNIONPAY|MYDEBIT|DEBIT\s*CARD|CREDIT\s*CARD|TNG|TOUCH\s*['’]?\s*N\s*GO|E-?WALLET|GRAB\s?PAY|SHOPEE\s?PAY|DUITNOW|QR\s*PAY|APPROVAL\s*CODE|APPR\s*CODE|TENDERED)\b",
);
final _notChargeRx = _i(
  r'\b(NETT?\s*VALUE|EXCL(UD(ING|E|ED))?|BEFORE\s*TAX|SUBJECT\s*TO|INCLUS(IVE)?|INCLUDE[DS]?)\b',
);
final _headerRx = _i(
  r'^\s*(DESCRIPTION|ITEM|QTY|QUANTITY|PRICE|AMOUNT|U\/?PRICE|UNIT)\b[\s\S]*$',
);
final _barcodeRx = RegExp(r'^\s*\d{5,}\s*');
final _nameNumericRx = RegExp(
  r'^(?:(?:RM|MYR)?[-(]?\d{1,4}(?:[.,]\d{1,3})?\)?|[xX*@|:;.-]+)$',
);
final _nameFlagRx = RegExp(r'^[A-Z]{1,2}$');
final _dateishRx = RegExp(r'\b\d{1,2}\s*[/.-]\s*\d{1,2}\s*[/.-]\s*\d{2,4}\b');
final _moneyRx = _i(
  r'(-|\()?\s*(?:RM|MYR)?\s*(\d{1,3}(?:[,\s]\d{3})*|\d+)[.,]\s?(\d{2})(?!\d)',
);
final _leadQtyRx = RegExp(r'^\s*(\d{1,2})\s*[xX*@]?\s+\D');

class LineMoney {
  const LineMoney(this.value, this.start, this.end);
  final double value;
  final int start;
  final int end;
}

/// splitMoneyOnLine: every figure on a line, a leading "-" or "(" a credit.
List<LineMoney> splitMoneyOnLine(String line) {
  final out = <LineMoney>[];
  for (final m in _moneyRx.allMatches(line)) {
    final whole = m[2]!.replaceAll(RegExp(r'[^\d]'), '');
    var v = double.tryParse('$whole.${m[3]}');
    if (v == null || !v.isFinite) continue;
    if (m[1] != null) v = -v;
    out.add(LineMoney(v, m.start, m.end));
  }
  return out;
}

String _text(String s, int max) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > max ? t.substring(0, max) : t;
}

/// splitItemName: "2 x Nasi Lemak ......" → "Nasi Lemak"; "" for debris.
String splitItemName(String raw) {
  var s = raw
      .replaceAll(RegExp(r'[.•·]{2,}'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  s = s.replaceFirst(_barcodeRx, '').trim();
  s = s.replaceFirst(RegExp(r'^\d{1,3}\s*[xX*@]?\s+'), '').trim();
  final parts = s.split(' ').where((p) => p.isNotEmpty).toList();
  var numeric = false;
  while (parts.length > 1) {
    final last = parts.last;
    if (_nameNumericRx.hasMatch(last)) {
      parts.removeLast();
      numeric = true;
      continue;
    }
    if (numeric && _nameFlagRx.hasMatch(last)) {
      parts.removeLast();
      continue;
    }
    break;
  }
  s = parts.join(' ').replaceFirst(RegExp(r'[-:,;|]+$'), '').trim();
  if (RegExp('[A-Za-z]').allMatches(s).length < 2) return '';
  return _text(s, kSplitItemNameMax);
}

/// splitLineQuantity: n units only when the arithmetic agrees.
int splitLineQuantity(String line, double total) {
  if (!(total > 0)) return 1;
  final money = splitMoneyOnLine(line);
  final lead = _leadQtyRx.firstMatch(line);
  if (lead != null) {
    final n = int.parse(lead[1]!);
    final cents = (total * 100).round();
    if (n >= 2 && n <= kSplitQtyExpandMax && cents % n == 0) return n;
  }
  final cands = RegExp(r'\b\d{1,2}\b')
      .allMatches(line)
      .map((m) => int.parse(m[0]!))
      .where((n) => n >= 2 && n <= kSplitQtyExpandMax);
  for (final n in cands) {
    for (final m in money) {
      if (m.value > 0 && (splitRound2(m.value * n) - total).abs() < 0.005) {
        return n;
      }
    }
  }
  return 1;
}

/// splitApportion: largest remainder in sen, ties by position.
List<int> splitApportion(int cents, List<num> weights) {
  final n = weights.length;
  final out = List<int>.filled(n, 0);
  if (n == 0 || cents == 0) return out;
  if (cents < 0) return splitApportion(-cents, weights).map((v) => -v).toList();
  final clean = weights.map((w) => w > 0 ? w.toDouble() : 0.0).toList();
  final total = clean.fold<double>(0, (s, w) => s + w);
  if (!(total > 0)) return splitApportion(cents, List.filled(n, 1));
  final fracs = <(int, double)>[];
  var used = 0;
  for (var i = 0; i < n; i++) {
    final exact = cents * clean[i] / total;
    final base = exact.floor();
    out[i] = base;
    used += base;
    fracs.add((i, exact - base));
  }
  var left = cents - used;
  fracs.sort((a, b) {
    final c = b.$2.compareTo(a.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  for (var k = 0; k < fracs.length && left > 0; k++) {
    out[fracs[k].$1] += 1;
    left -= 1;
  }
  return out;
}

/// splitApportionOrganiser: floor shares, every leftover sen to index 0.
List<int> splitApportionOrganiser(int cents, List<num> weights) {
  final n = weights.length;
  final out = List<int>.filled(n, 0);
  if (n == 0 || cents == 0) return out;
  if (cents < 0) {
    return splitApportionOrganiser(-cents, weights).map((v) => -v).toList();
  }
  final clean = weights.map((w) => w > 0 ? w.toDouble() : 0.0).toList();
  final total = clean.fold<double>(0, (s, w) => s + w);
  if (!(total > 0)) return splitApportionOrganiser(cents, List.filled(n, 1));
  var used = 0;
  for (var i = 0; i < n; i++) {
    out[i] = (cents * clean[i] / total).floor();
    used += out[i];
  }
  out[0] += cents - used;
  return out;
}

/// receiptDigitsNear (ocr.js): one misread digit, or one digit dropped.
bool receiptDigitsNear(double a, double b) {
  final x = a.toStringAsFixed(2), y = b.toStringAsFixed(2);
  if (x == y) return true;
  if (x.length == y.length) {
    var diff = 0;
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) diff++;
    }
    return diff == 1;
  }
  final (long, short) = x.length > y.length ? (x, y) : (y, x);
  if (long.length != short.length + 1) return false;
  for (var i = 0; i < long.length; i++) {
    if (long.substring(0, i) + long.substring(i + 1) == short) return true;
  }
  return false;
}

/// "sst", "service" or "" (splitChargeKind).
String splitChargeKind(String line) {
  if (_i(r'\b(SST|GST|SERVICE\s*TAX|TAX|CUKAI)\b').hasMatch(line)) return 'sst';
  if (_i(r'\b(SERVICE(\s*CHARGE)?|SVC|SRV|S\/C|CAJ\s*PERKHIDMATAN)\b')
      .hasMatch(line)) {
    return 'service';
  }
  return '';
}

class ReceiptItem {
  const ReceiptItem(this.name, this.price);
  final String name;
  final double price;
  @override
  String toString() => '$name $price';
}

class ReceiptItems {
  const ReceiptItems({
    required this.items,
    required this.charges,
    required this.chargeLines,
    required this.dropReasons,
    required this.itemSum,
    required this.statedTotal,
    required this.reconciled,
    required this.sst,
    required this.service,
  });
  final List<ReceiptItem> items;
  final double charges;
  final int chargeLines;
  final List<(String line, String why)> dropReasons;
  final double itemSum;
  final double statedTotal;
  final bool reconciled;
  final double sst;
  final double service;
  List<String> get dropped => [for (final d in dropReasons) d.$1];
}

class _Group {
  _Group(this.start, this.count, this.name, this.price, this.qty, this.line);
  int start;
  int count;
  final String name;
  double price;
  final int qty;
  final String line;
  bool applied = false;
}

class _Dispute {
  _Dispute(this.group, this.unit, this.alt);
  final _Group group;
  final double unit;
  final double alt;
}

void _applyUnit(
  List<ReceiptItem> items,
  _Group? group,
  double unit,
  void Function(String, String)? drop,
  List<_Dispute>? disputes, {
  bool force = false,
}) {
  if (group == null || (group.applied && !force) || !(unit > 0)) return;
  final qty = group.qty.clamp(1, kSplitQtyExpandMax);
  final product = splitRound2(unit * qty);
  var price = group.price;
  if ((product - price).abs() >= 0.005) {
    if (!receiptDigitsNear(product, price) && !force) {
      disputes?.add(_Dispute(group, unit, product));
      return;
    }
    drop?.call(
      group.line,
      'price read as ${price.toStringAsFixed(2)}, $qty × '
      '${unit.toStringAsFixed(2)} on the receipt makes it '
      '${product.toStringAsFixed(2)}',
    );
    price = product;
  }
  final n = qty > 1 && items.length - group.count + qty <= kSplitItemsMax
      ? qty
      : 1;
  final each = splitApportion((price * 100).round(), List.filled(n, 1));
  items.replaceRange(group.start, group.start + group.count, [
    for (final c in each) ReceiptItem(group.name, splitRound2(c / 100)),
  ]);
  group.count = n;
  group.price = price;
  group.applied = true;
}

double _num(String s) => double.parse(s.replaceAll(',', '.'));

/// splitParseReceiptItems.
ReceiptItems splitParseReceiptItems(String rawText) {
  final text = rawText.replaceAllMapped(
    RegExp(r'[oO](?=[.,]\d{2})'),
    (_) => '0',
  );
  final lines = text
      .split(RegExp(r'\r?\n'))
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.isNotEmpty);
  final items = <ReceiptItem>[];
  final reasons = <(String, String)>[];
  void drop(String line, String why) => reasons.add((line, why));
  var charges = 0.0, chargeLines = 0, sst = 0.0, service = 0.0;
  var statedTotal = 0.0, statedSub = 0.0;
  (String name, String line)? pending;
  var afterTotal = false;
  _Group? last;
  final disputes = <_Dispute>[];

  for (final line in lines) {
    if (_headerRx.hasMatch(line) && splitMoneyOnLine(line).isEmpty) {
      pending = null;
      drop(line, 'column header');
      continue;
    }
    final money = splitMoneyOnLine(line);
    if (_summaryRx.hasMatch(line)) {
      final sub = _i(r'\bSUB[-\s]?TOTAL\b').hasMatch(line);
      if (sub && money.isNotEmpty) statedSub = money.last.value;
      if (_i(r'\bTOTAL\b').hasMatch(line) && !sub) {
        for (final m in money) {
          if (m.value > statedTotal) statedTotal = m.value;
        }
        if (money.isNotEmpty) afterTotal = true;
      }
      pending = null;
      drop(line, 'summary line');
      continue;
    }
    if (_chargeRx.hasMatch(line) && !_notChargeRx.hasMatch(line)) {
      if (money.isNotEmpty) {
        final fig = money.last.value;
        charges = splitRound2(charges + fig);
        chargeLines += 1;
        final part = splitChargeKind(line);
        if (part == 'sst') {
          sst = splitRound2(sst + fig);
        } else if (part == 'service') {
          service = splitRound2(service + fig);
        }
      } else {
        drop(line, 'charge keyword, no amount');
      }
      pending = null;
      continue;
    }
    final unitLine = _unitLineRx.firstMatch(line);
    if (unitLine != null) {
      _applyUnit(items, last, _num(unitLine[1]!), drop, disputes);
      pending = null;
      continue;
    }
    final noUnit = line.replaceAll(RegExp(r'\(\s*\d{1,5}[.,]\d{2}\s*\/?'), ' ');
    if (_dateishRx.hasMatch(noUnit)) {
      pending = null;
      drop(line, 'looks like a date');
      continue;
    }
    if (afterTotal && money.isNotEmpty) {
      pending = null;
      drop(line, 'after the total');
      continue;
    }
    if (money.isEmpty) {
      final asName = splitItemName(line);
      if (asName.isNotEmpty) {
        if (pending != null) {
          drop(pending.$2, 'text with no price on the line below');
        }
        pending = (asName, line);
      } else {
        drop(line, 'no amount and no usable name');
      }
      continue;
    }
    final price = money.last;
    if (!(price.value > 0) || price.value > kSplitItemPriceMax) {
      if (pending != null) {
        drop(pending.$2, 'text with no price on the line below');
        pending = null;
      }
      drop(
        line,
        price.value > 0 ? 'amount above the item ceiling' : 'not a positive amount',
      );
      continue;
    }
    var name = splitItemName(
      line
          .substring(0, price.start)
          .replaceAll(
            _i(r'\(\s*\d{1,5}[.,]\d{2}\s*\/?\s*(?:ea\)?)?'),
            ' ',
          )
          .replaceFirstMapped(
            _i(r'^(\s*\d{1,2}\s*[xX*@]?\s+)?[A-Z]{1,3}\d{2,4}\s+(?=\S)'),
            (m) => m[1] ?? '',
          ),
    );
    if (name.isEmpty && pending != null) name = pending.$1;
    pending = null;
    if (name.isEmpty) {
      drop(line, 'price with no name');
      continue;
    }
    if (items.length >= kSplitItemsMax) {
      drop(line, 'over the item limit');
      continue;
    }
    final qty = splitLineQuantity(line, price.value);
    final startAt = items.length;
    if (qty > 1 && items.length + qty <= kSplitItemsMax) {
      for (final c in splitApportion(
        (price.value * 100).round(),
        List.filled(qty, 1),
      )) {
        items.add(ReceiptItem(name, splitRound2(c / 100)));
      }
    } else {
      items.add(ReceiptItem(name, splitRound2(price.value)));
    }
    final lead = _leadQtyRx.firstMatch(line);
    last = _Group(
      startAt,
      items.length - startAt,
      name,
      splitRound2(price.value),
      lead != null ? int.parse(lead[1]!).clamp(1, 99) : 1,
      line,
    );
    final inline = _unitRx.firstMatch(line.substring(0, price.start));
    if (inline != null) _applyUnit(items, last, _num(inline[1]!), drop, disputes);
  }
  if (pending != null) drop(pending.$2, 'text with no price on the line below');

  if (disputes.isNotEmpty && statedSub > 0) {
    final now = splitRound2(items.fold<double>(0, (s, i) => s + i.price));
    final fixed = splitRound2(
      now + disputes.fold<double>(0, (s, d) => s + (d.alt - d.group.price)),
    );
    if ((now - statedSub).abs() >= 0.005 && (fixed - statedSub).abs() < 0.005) {
      for (final d in disputes.reversed) {
        drop(
          d.group.line,
          'price read as ${d.group.price.toStringAsFixed(2)}; the unit price '
          'and the subtotal make it ${d.alt.toStringAsFixed(2)}',
        );
        _applyUnit(items, d.group, d.unit, null, null, force: true);
      }
    }
  }

  final itemSum = splitRound2(items.fold<double>(0, (s, i) => s + i.price));
  var out = splitRound2(charges);
  var reconciled = false;
  if (statedTotal > 0 && out > 0) {
    final withCharges = (splitRound2(itemSum + out) - statedTotal).abs();
    final without = (itemSum - statedTotal).abs();
    if (without <= 0.05 && without < withCharges) {
      out = 0;
      chargeLines = 0;
      reconciled = true;
    }
  }
  if (reconciled || !(out > 0) || splitRound2(sst + service) > out + 0.005) {
    sst = 0;
    service = 0;
  }
  return ReceiptItems(
    items: items,
    charges: out,
    chargeLines: chargeLines,
    dropReasons: reasons,
    itemSum: itemSum,
    statedTotal: statedTotal,
    reconciled: reconciled,
    sst: splitRound2(sst),
    service: splitRound2(service),
  );
}

/// A word the reader found, with its box on the image.
class OcrWord {
  const OcrWord(this.text, this.x0, this.y0, this.x1, this.y1);
  final String text;
  final double x0, y0, x1, y1;
}

class OcrRow {
  const OcrRow(this.text, this.box);
  final String text;
  final OcrWord box;
}

const _rowTolRatio = 0.6;
final _rowFlagRx = RegExp(r'^[A-Za-z*#]{1,2}$');

String _rowText(List<OcrWord> ws) {
  final texts = [for (final w in ws) w.text];
  var priceIdx = -1;
  for (var i = texts.length - 1; i >= 0; i--) {
    if (_moneyRx.hasMatch(texts[i])) {
      priceIdx = i;
      break;
    }
  }
  if (priceIdx < 0 || priceIdx == texts.length - 1) return texts.join(' ').trim();
  final head = texts.sublist(0, priceIdx);
  final tail = texts.sublist(priceIdx + 1).where((t) => !_rowFlagRx.hasMatch(t));
  return [...head, ...tail, texts[priceIdx]].join(' ').trim();
}

/// splitReconstructRows: words grouped into the receipt's physical rows.
List<OcrRow> splitReconstructRows(List<OcrWord> words) {
  final list = [
    for (final w in words)
      if (w.text.trim().isNotEmpty &&
          [w.x0, w.y0, w.x1, w.y1].every((n) => n.isFinite))
        OcrWord(
          w.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
          w.x0 < w.x1 ? w.x0 : w.x1,
          w.y0 < w.y1 ? w.y0 : w.y1,
          w.x0 < w.x1 ? w.x1 : w.x0,
          w.y0 < w.y1 ? w.y1 : w.y0,
        ),
  ];
  if (list.isEmpty) return const [];
  final heights = [for (final w in list) w.y1 - w.y0]
    ..removeWhere((h) => !(h > 0))
    ..sort();
  final median = heights.isEmpty ? 0.0 : heights[heights.length ~/ 2];
  final tol = (median > 0 ? median : 10) * _rowTolRatio;
  double centre(OcrWord w) => (w.y0 + w.y1) / 2;
  final sorted = [...list]
    ..sort((a, b) {
      final c = centre(a).compareTo(centre(b));
      return c != 0 ? c : a.x0.compareTo(b.x0);
    });
  final rows = <(List<OcrWord>, double, double)>[];
  for (final w in sorted) {
    final c = centre(w);
    if (rows.isNotEmpty && (c - rows.last.$3).abs() <= tol) {
      final r = rows.removeLast();
      final ws = [...r.$1, w];
      final sum = r.$2 + c;
      rows.add((ws, sum, sum / ws.length));
    } else {
      rows.add(([w], c, c));
    }
  }
  final out = <OcrRow>[];
  for (final r in rows) {
    final ws = [...r.$1]
      ..sort((a, b) {
        final c = a.x0.compareTo(b.x0);
        return c != 0 ? c : a.y0.compareTo(b.y0);
      });
    final text = _rowText(ws);
    if (text.isEmpty) continue;
    double pick(double Function(OcrWord) f, bool min) => ws
        .map(f)
        .reduce((a, b) => min ? (a < b ? a : b) : (a > b ? a : b));
    out.add(
      OcrRow(
        text,
        OcrWord(
          '',
          pick((w) => w.x0, true),
          pick((w) => w.y0, true),
          pick((w) => w.x1, false),
          pick((w) => w.y1, false),
        ),
      ),
    );
  }
  return out;
}
