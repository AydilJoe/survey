/// Ringgit formatting, matching the web app's `Intl.NumberFormat("en-MY",
/// { style: "currency", currency: "MYR" })`: "RM 1,234.50", "-RM 12.00",
/// with a no-break space after RM. Amounts are whole sen, never doubles.
library;

import 'package:intl/intl.dart';

const String nbsp = ' ';

/// Settings → Currency: changes the display only, amounts stay as saved
/// (the web's `state.currency`). Set by the vault whenever its state
/// changes; MYR keeps the hand-built "RM 1,234.50".
String displayCurrency = 'MYR';

/// The web's CURRENCY_LOCALE: each currency in its own country's format.
const Map<String, String> kCurrencyLocale = {
  'MYR': 'en_MY',
  'SGD': 'en_SG',
  'USD': 'en_US',
  'EUR': 'de_DE',
  'GBP': 'en_GB',
  'AUD': 'en_AU',
  'NZD': 'en_NZ',
  'CAD': 'en_CA',
  'JPY': 'ja_JP',
  'CNY': 'zh_CN',
  'HKD': 'en_HK',
  'TWD': 'zh_TW',
  'KRW': 'ko_KR',
  'CHF': 'de_CH',
  'IDR': 'id_ID',
  'THB': 'th_TH',
  'PHP': 'en_PH',
  'VND': 'vi_VN',
  'BND': 'ms_BN',
  'LAK': 'lo_LA',
  'KHR': 'km_KH',
  'MMK': 'my_MM',
  'INR': 'en_IN',
  'PKR': 'ur_PK',
  'BDT': 'bn_BD',
  'LKR': 'si_LK',
  'NPR': 'ne_NP',
  'AED': 'en_AE',
  'SAR': 'ar_SA',
  'QAR': 'ar_QA',
  'KWD': 'ar_KW',
  'OMR': 'ar_OM',
  'BHD': 'ar_BH',
  'EGP': 'ar_EG',
  'ILS': 'he_IL',
  'TRY': 'tr_TR',
  'SEK': 'sv_SE',
  'NOK': 'nb_NO',
  'DKK': 'da_DK',
  'PLN': 'pl_PL',
  'CZK': 'cs_CZ',
  'HUF': 'hu_HU',
  'BRL': 'pt_BR',
  'MXN': 'es_MX',
  'ARS': 'es_AR',
  'ZAR': 'en_ZA',
};

/// The Settings list, in the web's order, with the web's names.
const List<(String, String)> kCurrencies = [
  ('MYR', 'Malaysian Ringgit'),
  ('SGD', 'Singapore Dollar'),
  ('USD', 'US Dollar'),
  ('EUR', 'Euro'),
  ('GBP', 'British Pound'),
  ('AUD', 'Australian Dollar'),
  ('NZD', 'NZ Dollar'),
  ('CAD', 'Canadian Dollar'),
  ('CHF', 'Swiss Franc'),
  ('JPY', 'Japanese Yen'),
  ('CNY', 'Chinese Yuan'),
  ('HKD', 'Hong Kong Dollar'),
  ('TWD', 'Taiwan Dollar'),
  ('KRW', 'South Korean Won'),
  ('IDR', 'Indonesian Rupiah'),
  ('THB', 'Thai Baht'),
  ('PHP', 'Philippine Peso'),
  ('VND', 'Vietnamese Dong'),
  ('BND', 'Brunei Dollar'),
  ('LAK', 'Lao Kip'),
  ('KHR', 'Cambodian Riel'),
  ('MMK', 'Myanmar Kyat'),
  ('INR', 'Indian Rupee'),
  ('PKR', 'Pakistani Rupee'),
  ('BDT', 'Bangladeshi Taka'),
  ('LKR', 'Sri Lankan Rupee'),
  ('NPR', 'Nepalese Rupee'),
  ('AED', 'UAE Dirham'),
  ('SAR', 'Saudi Riyal'),
  ('QAR', 'Qatari Riyal'),
  ('KWD', 'Kuwaiti Dinar'),
  ('OMR', 'Omani Rial'),
  ('BHD', 'Bahraini Dinar'),
  ('EGP', 'Egyptian Pound'),
  ('ILS', 'Israeli Shekel'),
  ('TRY', 'Turkish Lira'),
  ('SEK', 'Swedish Krona'),
  ('NOK', 'Norwegian Krone'),
  ('DKK', 'Danish Krone'),
  ('PLN', 'Polish Złoty'),
  ('CZK', 'Czech Koruna'),
  ('HUF', 'Hungarian Forint'),
  ('BRL', 'Brazilian Real'),
  ('MXN', 'Mexican Peso'),
  ('ARS', 'Argentine Peso'),
  ('ZAR', 'South African Rand'),
];

final Map<String, NumberFormat> _formats = {};

NumberFormat? _formatFor(String code) {
  if (code == 'MYR') return null;
  return _formats.putIfAbsent(code, () {
    try {
      return NumberFormat.simpleCurrency(
        locale: kCurrencyLocale[code],
        name: code,
      );
    } catch (_) {
      return NumberFormat.simpleCurrency(name: code);
    }
  });
}

String formatRm(int sen) {
  final p = MoneyParts.of(sen);
  return '${p.prefix}${p.whole}${p.cents}';
}

/// Short form for per-day figures and meta lines: "RM 104" when there are no
/// cents, else the full figure.
String formatRmShort(int sen) {
  if (sen % 100 != 0) return formatRm(sen);
  final p = MoneyParts.of(sen);
  // Keep a symbol written after the number ("100 €"), drop the decimals.
  final tail = p.cents.replaceFirst(RegExp(r'^[.,]\d+'), '');
  return '${p.prefix}${p.whole}$tail';
}

/// The balance is drawn in three parts (currency, whole, cents), like the
/// web hero's `.hero-currency` / `.hero-whole` / `.hero-cents`.
class MoneyParts {
  const MoneyParts(this.prefix, this.whole, this.cents);

  factory MoneyParts.of(int sen) {
    final f = _formatFor(displayCurrency);
    if (f != null) return _intl(f, sen);
    final negative = sen < 0;
    final abs = sen.abs();
    final whole = _group(abs ~/ 100);
    final cents = (abs % 100).toString().padLeft(2, '0');
    return MoneyParts('${negative ? '-' : ''}RM$nbsp', whole, '.$cents');
  }

  /// Another currency in its own country's format, split where the
  /// digits start and where the decimals start: "-US\$" "1,234" ".50",
  /// "" "1.234" ",50 €", "¥" "1,235" "".
  static MoneyParts _intl(NumberFormat f, int sen) {
    final text = f.format(sen.abs() / 100);
    final start = text.indexOf(RegExp(r'\d'));
    if (start < 0) return MoneyParts(sen < 0 ? '-' : '', text, '');
    final dec = f.symbols.DECIMAL_SEP;
    final digits = f.decimalDigits ?? 2;
    var end = digits > 0 ? text.lastIndexOf(dec) : -1;
    if (end < start) {
      final m = RegExp(r'[\d.,\s\u00a0\u202f]*\d').matchAsPrefix(text, start);
      end = m?.end ?? text.length;
    }
    return MoneyParts(
      '${sen < 0 ? '-' : ''}${text.substring(0, start)}',
      text.substring(start, end),
      text.substring(end),
    );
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
