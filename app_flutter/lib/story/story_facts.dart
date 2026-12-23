// Kira's story: a month or a year told as a few full-screen slides
// (lib/story/story_page.dart). Everything here is pure and reads the vault
// only. Rule one: never an amount. Every figure is a count of days or a
// whole percentage, so a slide can be shared as it is.
import '../data/js.dart';
import '../data/state.dart';
import '../data/streak.dart';
import '../dates.dart' show longMonth;

/// Which kind of slide.
enum StorySlideKind {
  intro,
  logged,
  streak,
  debt,
  debtFree,
  top,
  kept,
  persona,
  outro,
  milestone,
  pet,
}

/// One money personality: an id and its two lines (English keys for tr).
typedef StoryPersona = ({String id, String title, String line});

const StoryPersona kPersonaDebt = (
  id: 'debt',
  title: 'The Debt Slayer',
  line: 'You went after your debts and it shows.',
);
const StoryPersona kPersonaSaver = (
  id: 'saver',
  title: 'The Quiet Saver',
  line: 'More stayed with you than went out.',
);
const StoryPersona kPersonaSteady = (
  id: 'steady',
  title: 'The Steady Logger',
  line: 'You showed up almost every day.',
);
const StoryPersona kPersonaFood = (
  id: 'food',
  title: 'The Makan Explorer',
  line: 'Food led the way. No regrets.',
);
const StoryPersona kPersonaWeekend = (
  id: 'weekend',
  title: 'The Weekend Spender',
  line: 'Saturdays and Sundays did the heavy lifting.',
);
const StoryPersona kPersonaFresh = (
  id: 'fresh',
  title: 'The Fresh Starter',
  line: 'Every day you log makes the next story better.',
);

class StoryFacts {
  const StoryFacts({
    required this.year,
    required this.start,
    required this.end,
    required this.daysLogged,
    required this.daysInRange,
    required this.bestStreak,
    required this.debtPct,
    required this.debtFree,
    required this.topCategory,
    required this.topPct,
    required this.keptPct,
    required this.weekendPct,
    required this.persona,
    this.dayMarks,
  });

  /// A year's story (else a month's).
  final bool year;

  /// First and last day covered (ISO), the last never after today.
  final String start, end;
  final int daysLogged, daysInRange;

  /// Longest check-in streak (0 when the streak is off).
  final int bestStreak;

  /// Whole percent of the debt at the start that was paid in the period.
  final int? debtPct;

  /// Every debt tracked is at zero and something was paid.
  final bool debtFree;
  final String? topCategory;
  final int? topPct;

  /// Whole percent of the income in the period that wasn't spent.
  final int? keptPct;
  final int? weekendPct;
  final StoryPersona persona;

  /// Each day from [start] to [end]: checked in or not.
  final List<bool>? dayMarks;

  /// "November 2026" or "2026", for titles.
  String get label => year
      ? start.substring(0, 4)
      : '${longMonth(int.parse(start.substring(5, 7)))} ${start.substring(0, 4)}';

  /// The slides worth showing, in order.
  List<StorySlideKind> get slides => [
    StorySlideKind.intro,
    if (daysLogged > 0) StorySlideKind.logged,
    if (bestStreak >= 2) StorySlideKind.streak,
    if (debtFree) StorySlideKind.debtFree,
    if (!debtFree && debtPct != null && debtPct! > 0) StorySlideKind.debt,
    if (topCategory != null && topPct != null) StorySlideKind.top,
    if (keptPct != null && keptPct! > 0) StorySlideKind.kept,
    StorySlideKind.persona,
    StorySlideKind.outro,
  ];
}

List<Json> _list(Json st, String k) => [
  for (final x in (st[k] is List ? st[k] as List : const []))
    if (x is Map) Map<String, Object?>.from(x),
];

double _n(Object? v) {
  final x = jsNumber(v);
  return x.isFinite ? x : 0;
}

String _kind(Json e) => jsTruthy(e['kind']) ? jsString(e['kind']) : 'expense';

String _date(Json e) => jsTruthy(e['date']) ? jsString(e['date']) : '';

bool _in(String d, String a, String b) =>
    d.length >= 10 && d.compareTo(a) >= 0 && d.compareTo(b) <= 0;

int _days(String a, String b) =>
    DateTime.utc(
          int.parse(b.substring(0, 4)),
          int.parse(b.substring(5, 7)),
          int.parse(b.substring(8, 10)),
        )
        .difference(
          DateTime.utc(
            int.parse(a.substring(0, 4)),
            int.parse(a.substring(5, 7)),
            int.parse(a.substring(8, 10)),
          ),
        )
        .inDays +
    1;

String _dayAfter(String iso, int n) {
  final d = DateTime.utc(
    int.parse(iso.substring(0, 4)),
    int.parse(iso.substring(5, 7)),
    int.parse(iso.substring(8, 10)) + n,
  );
  return '${d.year}-${_pad(d.month)}-${_pad(d.day)}';
}

int _pct(double part, double whole) =>
    whole <= 0 ? 0 : (part / whole * 100).round().clamp(0, 100);

String _pad(int n) => n.toString().padLeft(2, '0');

/// The month before [today]'s (a finished month), as `YYYY-MM`.
String storyLastMonth(String today) {
  final y = int.parse(today.substring(0, 4));
  final m = int.parse(today.substring(5, 7));
  return m == 1 ? '${y - 1}-12' : '$y-${_pad(m - 1)}';
}

/// The year story on offer: December shows this year so far, January last
/// year; else none.
int? storyYearOnOffer(String today) {
  final m = int.parse(today.substring(5, 7));
  final y = int.parse(today.substring(0, 4));
  if (m == 12) return y;
  if (m == 1) return y - 1;
  return null;
}

/// A month's story (`YYYY-MM`).
StoryFacts storyForMonth(Json st, String month, String today) {
  final y = int.parse(month.substring(0, 4));
  final m = int.parse(month.substring(5, 7));
  final last = DateTime.utc(y, m + 1, 0).day;
  return _story(st, '$month-01', '$month-${_pad(last)}', today, false);
}

/// A year's story.
StoryFacts storyForYear(Json st, int year, String today) =>
    _story(st, '$year-01-01', '$year-12-31', today, true);

/// Whether a period has enough to tell (anything logged in it).
bool storyHasData(StoryFacts f) => f.daysLogged > 0;

/// Fewer logged days than this make a thin story: Home waits.
const kStoryHomeMinDays = 3;

/// How many days into a month Home offers the month before.
const kStoryHomeDays = 7;

/// The story Home offers on [today], with the key that marks it seen: the
/// year so far in December, the finished year in January, else last month's
/// in a month's first week. Null once opened or put away, or with too
/// little logged.
({String key, StoryFacts facts})? storyForHome(Json st, String today) {
  final month = int.parse(today.substring(5, 7));
  final year = storyYearOnOffer(today);
  final String key;
  if (year != null) {
    key = month == 12 ? '$year-so-far' : '$year';
  } else {
    if (int.parse(today.substring(8, 10)) > kStoryHomeDays) return null;
    key = storyLastMonth(today);
  }
  if (st[kStorySeenKey] == key) return null;
  final facts = year != null
      ? storyForYear(st, year, today)
      : storyForMonth(st, key, today);
  return facts.daysLogged < kStoryHomeMinDays ? null : (key: key, facts: facts);
}

/// The last story opened or put away on Home.
const kStorySeenKey = 'storySeen';

StoryFacts _story(
  Json st,
  String start,
  String endWanted,
  String today,
  bool year,
) {
  final end = endWanted.compareTo(today) > 0 ? today : endWanted;
  final daily = _list(st, 'dailyExpenses');

  // Days with a check-in: any entry, a no-spend day, an activity day.
  final logged = <String>{
    for (final e in daily)
      if (_in(_date(e), start, end)) _date(e),
  };
  final streakSrc = st['streak'];
  if (streakSrc is Map) {
    for (final k in const ['noSpendDates', 'activityDates']) {
      final l = streakSrc[k];
      if (l is List) {
        for (final d in l) {
          if (d is String && _in(d, start, end)) logged.add(d);
        }
      }
    }
  }

  // Spending by category and on weekends.
  final byCat = <String, double>{};
  var spent = 0.0, weekend = 0.0;
  for (final e in daily) {
    if (_kind(e) != 'expense' || !_in(_date(e), start, end)) continue;
    final a = _n(e['amount']);
    if (a <= 0) continue;
    spent += a;
    final cat = jsTruthy(e['category']) ? jsString(e['category']) : 'Others';
    byCat[cat] = (byCat[cat] ?? 0) + a;
    final d = _date(e);
    final wd = DateTime.utc(
      int.parse(d.substring(0, 4)),
      int.parse(d.substring(5, 7)),
      int.parse(d.substring(8, 10)),
    ).weekday;
    if (wd >= DateTime.saturday) weekend += a;
  }
  String? topCat;
  var topAmt = 0.0;
  for (final MapEntry(:key, :value) in byCat.entries) {
    if (value > topAmt ||
        (value == topAmt && topCat != null && key.compareTo(topCat) < 0)) {
      topCat = key;
      topAmt = value;
    }
  }

  // Monthly bills and income in the months the period covers.
  final m0 = start.substring(0, 7), m1 = end.substring(0, 7);
  bool inMonths(Json x) {
    final mo = jsTruthy(x['month']) ? jsString(x['month']) : '';
    return mo.length == 7 && mo.compareTo(m0) >= 0 && mo.compareTo(m1) <= 0;
  }

  final income = _list(
    st,
    'income',
  ).where(inMonths).fold(0.0, (s, x) => s + _n(x['amount']));
  final bills = _list(
    st,
    'expenses',
  ).where(inMonths).fold(0.0, (s, x) => s + _n(x['amount']));
  final keptPct = income > 0 ? _pct(income - spent - bills, income) : null;

  // Debt: the balance at the start is today's plus what was paid since.
  final debts = _list(st, 'debts');
  final balNow = debts.fold(
    0.0,
    (s, d) => s + (_n(d['balance']) > 0 ? _n(d['balance']) : 0),
  );
  var paidIn = 0.0, paidSince = 0.0, paidEver = 0.0;
  for (final e in daily) {
    if (_kind(e) != 'debt') continue;
    final a = _n(e['amount']);
    if (a <= 0) continue;
    final d = _date(e);
    paidEver += a;
    if (d.compareTo(start) >= 0) paidSince += a;
    if (_in(d, start, end)) paidIn += a;
  }
  final atStart = balNow + paidSince;
  final debtPct = debts.isEmpty || atStart <= 0 ? null : _pct(paidIn, atStart);
  final debtFree =
      debts.isNotEmpty && balNow <= 0 && paidEver > 0 && paidIn > 0;

  final info = computeStreak(st, today);
  final best = info.enabled
      ? (info.best > info.current ? info.best : info.current)
      : 0;

  final daysInRange = _days(start, end);
  final topPct = topCat == null ? null : _pct(topAmt, spent);
  final weekendPct = spent > 0 ? _pct(weekend, spent) : null;
  final loggedPct = _pct(logged.length.toDouble(), daysInRange.toDouble());

  final StoryPersona persona;
  if (debtFree || (debtPct ?? 0) >= (year ? 30 : 5)) {
    persona = kPersonaDebt;
  } else if ((keptPct ?? 0) >= 20) {
    persona = kPersonaSaver;
  } else if (loggedPct >= 80 && daysInRange >= 7) {
    persona = kPersonaSteady;
  } else if ((topCat == 'Food' || topCat == 'Groceries') &&
      (topPct ?? 0) >= 30) {
    persona = kPersonaFood;
  } else if ((weekendPct ?? 0) >= 50) {
    persona = kPersonaWeekend;
  } else {
    persona = kPersonaFresh;
  }

  return StoryFacts(
    year: year,
    start: start,
    end: end,
    daysLogged: logged.length,
    daysInRange: daysInRange,
    bestStreak: best,
    debtPct: debtPct,
    debtFree: debtFree,
    topCategory: topCat,
    topPct: topPct,
    keptPct: keptPct,
    weekendPct: weekendPct,
    persona: persona,
    dayMarks: [
      for (var i = 0; i < daysInRange; i++)
        logged.contains(_dayAfter(start, i)),
    ],
  );
}
