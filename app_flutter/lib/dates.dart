/// Month and day names in the app's language: English keeps the web's
/// en-MY spellings ("Sept"); Malay and Chinese use the same CLDR formats the
/// web gets from `toLocaleDateString(dateLocale(), …)` (ms-MY, zh-CN).
library;

import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import 'i18n.dart';

const _long = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// en-MY writes "Sept", not "Sep".
const kShortMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sept',
  'Oct',
  'Nov',
  'Dec',
];

const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

bool _ready = false;

/// Malay or Chinese date words; null in English (or before the locale data
/// loaded, so a date never throws).
String? _intl(DateFormat Function(String) f, DateTime d) {
  if (appLang == 'en') return null;
  if (!_ready) {
    // The bundled CLDR data loads synchronously behind the Future.
    initializeDateFormatting();
    _ready = true;
  }
  try {
    return f(appLang == 'zh' ? 'zh_CN' : 'ms').format(d);
  } on Object {
    return null;
  }
}

/// "September" / "September" / "九月".
String longMonth(int m) =>
    _intl(DateFormat.LLLL, DateTime(2000, m)) ?? _long[m - 1];

/// "Sept" / "Sep" / "9月".
String shortMonth(int m) =>
    _intl(DateFormat.LLL, DateTime(2000, m)) ?? kShortMonths[m - 1];

/// "Mon" / "Isn" / "周一" for DateTime.monday.
String shortWeekday(int weekday) =>
    _intl(DateFormat.E, DateTime(2024, 1, weekday)) ?? _wd[weekday - 1];

/// "December 2026" / "Disember 2026" / "2026年12月".
String monthYear(DateTime d) =>
    _intl(DateFormat.yMMMM, d) ?? '${_long[d.month - 1]} ${d.year}';

/// "Dec 2026" / "Dis 2026" / "2026年12月".
String shortMonthYear(DateTime d) =>
    _intl(DateFormat.yMMM, d) ?? '${kShortMonths[d.month - 1]} ${d.year}';

/// "10 Dec 2026" / "10 Dis 2026" / "2026年12月10日".
String dayMonthYear(DateTime d) =>
    _intl(DateFormat.yMMMd, d) ??
    '${d.day} ${kShortMonths[d.month - 1]} ${d.year}';

/// "21 May 2027" with the month in full.
String dayLongMonthYear(DateTime d) =>
    _intl(DateFormat.yMMMMd, d) ?? '${d.day} ${_long[d.month - 1]} ${d.year}';

/// "9 Dec" / "9 Dis" / "12月9日".
String dayMonth(DateTime d) =>
    _intl(DateFormat.MMMd, d) ?? '${d.day} ${kShortMonths[d.month - 1]}';

/// "Thu 10 Dec" / "Kha, 10 Dis" / "12月10日周四".
String weekdayDayMonth(DateTime d, {bool comma = false}) =>
    _intl(DateFormat.MMMEd, d) ??
    '${_wd[d.weekday - 1]}${comma ? ',' : ''} ${d.day} '
        '${kShortMonths[d.month - 1]}';

/// "Wed, 2 Dec 2025" for another year.
String weekdayDayMonthYear(DateTime d) =>
    _intl(DateFormat.yMMMEd, d) ??
    '${_wd[d.weekday - 1]}, ${d.day} ${kShortMonths[d.month - 1]} ${d.year}';

/// dayOrdinal: "1st" / "ke-1" / "1 号", as the web writes it.
String dayOrdinal(int n) {
  if (appLang == 'ms') return 'ke-$n';
  if (appLang == 'zh') return '$n 号';
  final v = n % 100;
  if (v >= 11 && v <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

const _wdLong = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// "Monday" / "Isnin" / "星期一" (the web's `{ weekday: "long" }`).
String longWeekday(int weekday) =>
    _intl(DateFormat.EEEE, DateTime(2024, 1, weekday)) ?? _wdLong[weekday - 1];
