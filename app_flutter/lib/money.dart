/// Ringgit formatting, matching the web app's `Intl.NumberFormat("en-MY",
/// { style: "currency", currency: "MYR" })`: "RM 1,234.50", "-RM 12.00",
/// with a no-break space after RM. Amounts are whole sen, never doubles.
library;

const String nbsp = ' ';

String formatRm(int sen) {
  final p = MoneyParts.of(sen);
  return '${p.prefix}${p.whole}${p.cents}';
}

/// Short form for per-day figures and meta lines: "RM 104" when there are no
/// cents, else the full figure.
String formatRmShort(int sen) {
  if (sen % 100 != 0) return formatRm(sen);
  final p = MoneyParts.of(sen);
  return '${p.prefix}${p.whole}';
}

/// The balance is drawn in three parts (currency, whole, cents), like the
/// web hero's `.hero-currency` / `.hero-whole` / `.hero-cents`.
class MoneyParts {
  const MoneyParts(this.prefix, this.whole, this.cents);

  factory MoneyParts.of(int sen) {
    final negative = sen < 0;
    final abs = sen.abs();
    final whole = _group(abs ~/ 100);
    final cents = (abs % 100).toString().padLeft(2, '0');
    return MoneyParts('${negative ? '-' : ''}RM$nbsp', whole, '.$cents');
  }

  /// "RM " or "-RM ", ending in a no-break space.
  final String prefix;

  /// "1,234".
  final String whole;

  /// ".56".
  final String cents;
}

String _group(int n) {
  final s = n.toString();
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}
