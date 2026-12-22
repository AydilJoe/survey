/// Daily check-in streaks (app/streak.js): any logged entry or a one-tap
/// "No spend today" keeps the streak going; one free freeze a week (Monday
/// to Sunday) bridges a single missed day, and freezes saved under the old
/// two-a-month rule still hold; an evening reminder at 8:30pm that grows bolder with the
/// streak and turns gentle once it lapsed. Never shows an amount.
library;

import '../i18n.dart';
import 'coerce.dart' show coerceStreak;
import 'state.dart';

const kStreakFreezesPerWeek = 1;

/// The Monday of [iso]'s week.
String streakMonday(String iso) => streakShift(iso, -(_utc(iso).weekday - 1));
final _iso = RegExp(r'^\d{4}-\d{2}-\d{2}$');

typedef StreakLine = ({String emoji, String title, String body});

/// STREAK_REMINDER_TIERS: ten lines per tier, rotated by calendar day;
/// lapsed lines rotate by days since the lapse began.
const Map<String, List<StreakLine>> kStreakReminderTiers = {
  'calm': [
    (
      emoji: '✨',
      title: 'Quick check-in',
      body: 'Log a spend or tap No spend today.',
    ),
    (
      emoji: '🌙',
      title: 'How was today?',
      body: 'Add anything you spent, or mark a no-spend day.',
    ),
    (
      emoji: '📝',
      title: 'Evening money check',
      body: 'A few seconds to log today and keep your rhythm.',
    ),
    (
      emoji: '🌇',
      title: 'Before the day wraps up',
      body: 'Anything to jot down? Zero-spend days count too.',
    ),
    (
      emoji: '🔥',
      title: 'Keep your streak warm',
      body: 'One quick entry or a No spend tap takes two seconds.',
    ),
    (
      emoji: '☕',
      title: 'Quiet daily habit',
      body: 'Did you spend today, or was it a no-spend day?',
    ),
    (
      emoji: '📒',
      title: 'End-of-day note',
      body: "Log today's spending while it's still fresh.",
    ),
    (
      emoji: '🌱',
      title: 'Small step, big clarity',
      body: 'Check in for today. Even a no-spend day counts.',
    ),
    (
      emoji: '✅',
      title: 'Your daily check-in',
      body: 'Tap to log today or celebrate a no-spend day.',
    ),
    (
      emoji: '🌿',
      title: 'Pause and check in',
      body: 'Wrap up today with a quick entry or No spend today.',
    ),
  ],
  'warm': [
    (
      emoji: '🔥',
      title: '{n}-day streak on the line lah',
      body: 'Log a quick spend or tap No spend today before midnight.',
    ),
    (
      emoji: '👀',
      title: "Eh, {n} days already. Don't waste it",
      body: 'Two seconds to check in. No spend today counts too lah.',
    ),
    (
      emoji: '📱',
      title: 'Your {n}-day streak is calling you',
      body: 'Before you scroll TikTok, log today or tap No spend.',
    ),
    (
      emoji: '😅',
      title: 'Sayang lah {n} days...',
      body: 'Quick check-in before the clock hits twelve.',
    ),
    (
      emoji: '👋',
      title: 'Oi, {n}-day streak still waiting',
      body: 'Spent anything today? If not, tap No spend and done.',
    ),
    (
      emoji: '💪',
      title: '{n} days strong, keep it going lah',
      body: "Don't let tonight break the momentum.",
    ),
    (
      emoji: '⏰',
      title: 'Almost forgot your {n}-day streak?',
      body: 'Quick tap now, thank yourself tomorrow morning.',
    ),
    (
      emoji: '🫣',
      title: 'Your {n} days nak hilang lah',
      body: 'Save it now. Log a spend or tap No spend today.',
    ),
    (
      emoji: '👏',
      title: "Wah {n} days! Confirm don't want to lose this",
      body: 'Takes two seconds to lock in today.',
    ),
    (
      emoji: '⚡',
      title: 'Steady lah {n} days, one more tap',
      body: "Log today's spend or hit No spend today.",
    ),
  ],
  'urgent': [
    (
      emoji: '😱',
      title: 'ALAMAK! {n}-day streak about to vanish!',
      body: "Don't play-play lah, log today or tap No spend right now!",
    ),
    (
      emoji: '🤯',
      title: 'Woi! {n} days?! Seriously want to lose it?',
      body: 'One quick tap saves your {n}-day legend status.',
    ),
    (
      emoji: '🚨',
      title: 'EMERGENCY: {n}-day streak on life support!',
      body: 'Quick check-in before midnight. No spend counts too!',
    ),
    (
      emoji: '😩',
      title: 'Aiyo! {n} days down the drain if you sleep now!',
      body: 'Open Duitful two seconds lah, then go sleep.',
    ),
    (
      emoji: '🥵',
      title: 'Your {n}-day streak is literally sweating right now',
      body: 'Save it before midnight. Spend or No spend, both jalan!',
    ),
    (
      emoji: '🆘',
      title: "DON'T LET {n} DAYS DIE TONIGHT!",
      body: 'Tap No spend today or log a spend. Cepat!',
    ),
    (
      emoji: '😤',
      title: 'Bro/Sis, {n} days is not easy to build lah!',
      body: 'Check in now before you regret tomorrow morning.',
    ),
    (
      emoji: '🔥',
      title: '{n} days?! Takkan nak hilang streak now!',
      body: 'Quick tap and your {n}-day run lives another day.',
    ),
    (
      emoji: '⏳',
      title: 'Last call for your {n}-day streak!',
      body: 'Before midnight turns it into history, tap in now.',
    ),
    (
      emoji: '👻',
      title: 'Hello?! {n}-day legend, where are you?!',
      body: "Two seconds to check in. Don't ghost your streak lah!",
    ),
  ],
  'lapsed': [
    (
      emoji: '🥺',
      title: 'Have you given up tracking your spending?',
      body: "No judgement. One quick entry and you're back.",
    ),
    (
      emoji: '🌤️',
      title: "It's been a few days",
      body: 'Pick up from today. The missed days can wait.',
    ),
    (
      emoji: '🤍',
      title: "Still here when you're ready",
      body: 'One entry today is a fresh start.',
    ),
    (
      emoji: '🧭',
      title: 'Lost track for a bit?',
      body: 'That happens. Log one thing tonight to get going again.',
    ),
    (
      emoji: '🌱',
      title: 'Fresh start tonight?',
      body: 'No need to catch up. Just log today.',
    ),
    (
      emoji: '👋',
      title: 'Kira misses your check-ins',
      body: 'Two seconds: log a spend or tap No spend today.',
    ),
  ],
};

String _pad(int n) => n.toString().padLeft(2, '0');

String streakIso(DateTime d) => '${d.year}-${_pad(d.month)}-${_pad(d.day)}';

DateTime _utc(String iso) {
  final p = iso.split('-').map(int.parse).toList();
  return DateTime.utc(p[0], p[1], p[2]);
}

/// streakShiftDate.
String streakShift(String iso, int days) {
  final d = _utc(iso).add(Duration(days: days));
  return '${d.year}-${_pad(d.month)}-${_pad(d.day)}';
}

int _between(String a, String b) => _utc(b).difference(_utc(a)).inDays;

class StreakDay {
  const StreakDay(this.iso, this.label, this.state, this.isToday);
  final String iso;

  /// Mon … Sun (English; the sheet translates).
  final String label;

  /// future, done, no-spend, frozen, today, missed.
  final String state;
  final bool isToday;

  Map<String, Object?> toJson() => {
    'iso': iso,
    'label': label,
    'state': state,
    'isToday': isToday,
  };
}

class StreakInfo {
  const StreakInfo({
    required this.enabled,
    required this.reminder,
    required this.today,
    required this.current,
    required this.best,
    required this.lastLogged,
    required this.todayKind,
    required this.hasDailyEntryToday,
    required this.freezes,
    required this.freezesUsedThisWeek,
    required this.freezesLeftThisWeek,
    required this.weekDays,
  });
  final bool enabled, reminder;
  final String today;
  final int current, best;
  final String? lastLogged;

  /// 'entry', 'no-spend' or null.
  final String? todayKind;
  final bool hasDailyEntryToday;
  final List<String> freezes;
  final int freezesUsedThisWeek, freezesLeftThisWeek;
  final List<StreakDay> weekDays;

  bool get checkedInToday => todayKind != null;

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'reminder': reminder,
    'today': today,
    'current': current,
    'best': best,
    'lastLogged': lastLogged,
    'checkedInToday': checkedInToday,
    'todayKind': todayKind,
    'hasDailyEntryToday': hasDailyEntryToday,
    'freezes': freezes,
    'freezesUsedThisWeek': freezesUsedThisWeek,
    'freezesLeftThisWeek': freezesLeftThisWeek,
    'weekDays': [for (final d in weekDays) d.toJson()],
  };
}

/// computeStreak: pure, never changes [src].
StreakInfo computeStreak(Json src, String today) {
  final st = coerceStreak(src['streak']);
  List<String> dates(String k) => [for (final d in st[k] as List) '$d'];

  final entryDates = <String>{};
  for (final e
      in src['dailyExpenses'] is List
          ? src['dailyExpenses'] as List
          : const []) {
    final d = e is Map && e['date'] is String
        ? (e['date'] as String).trim()
        : '';
    if (_iso.hasMatch(d) && d.compareTo(today) <= 0) entryDates.add(d);
  }
  final noSpend = {
    for (final d in dates('noSpendDates'))
      if (d.compareTo(today) <= 0) d,
  };
  final activity = {
    for (final d in dates('activityDates'))
      if (d.compareTo(today) <= 0) d,
  };
  final logged = {...entryDates, ...noSpend, ...activity};

  String? earliest, last;
  for (final d in logged) {
    if (earliest == null || d.compareTo(earliest) < 0) earliest = d;
    if (last == null || d.compareTo(last) > 0) last = d;
  }

  String? todayKind;
  if (entryDates.contains(today) || activity.contains(today)) {
    todayKind = 'entry';
  } else if (noSpend.contains(today)) {
    todayKind = 'no-spend';
  }
  final checkedIn = todayKind != null;

  // Insertion order matters only for the sorted output.
  final freezes = <String>{};
  for (final f in dates('freezes')) {
    if (f.compareTo(today) < 0 &&
        !logged.contains(f) &&
        earliest != null &&
        f.compareTo(earliest) >= 0) {
      freezes.add(f);
    }
  }

  var current = 0;
  if (earliest != null) {
    var cursor = checkedIn ? today : streakShift(today, -1);
    var gap = <String>[];
    int weekCount(String mon) {
      final sun = streakShift(mon, 6);
      bool inWeek(String d) => d.compareTo(mon) >= 0 && d.compareTo(sun) <= 0;
      var c = 0;
      for (final f in freezes) {
        if (inWeek(f)) c++;
      }
      for (final g in gap) {
        if (!freezes.contains(g) && inWeek(g)) c++;
      }
      return c;
    }

    while (cursor.compareTo(earliest) >= 0) {
      if (logged.contains(cursor)) {
        freezes.addAll(gap);
        gap = [];
        current++;
        cursor = streakShift(cursor, -1);
      } else {
        final saved = freezes.contains(cursor);
        final fresh = gap.where((g) => !freezes.contains(g)).length;
        // A saved freeze always holds; a new one bridges a single missed
        // day, only while its week has none yet.
        if (saved ||
            (fresh < kStreakFreezesPerWeek &&
                weekCount(streakMonday(cursor)) < kStreakFreezesPerWeek)) {
          gap.add(cursor);
          cursor = streakShift(cursor, -1);
        } else {
          break;
        }
      }
    }
  }

  final mon = streakMonday(today);
  final sunNow = streakShift(mon, 6);
  var used = freezes
      .where((f) => f.compareTo(mon) >= 0 && f.compareTo(sunNow) <= 0)
      .length;
  if (used > kStreakFreezesPerWeek) used = kStreakFreezesPerWeek;
  const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final week = [
    for (var i = 0; i < 7; i++)
      () {
        final iso = streakShift(mon, i);
        final String s;
        if (iso.compareTo(today) > 0) {
          s = 'future';
        } else if (logged.contains(iso)) {
          s =
              noSpend.contains(iso) &&
                  !entryDates.contains(iso) &&
                  !activity.contains(iso)
              ? 'no-spend'
              : 'done';
        } else if (freezes.contains(iso)) {
          s = 'frozen';
        } else if (iso == today) {
          s = 'today';
        } else {
          s = 'missed';
        }
        return StreakDay(iso, names[i], s, iso == today);
      }(),
  ];

  final best = st['best'] as int;
  return StreakInfo(
    enabled: st['enabled'] as bool,
    reminder: st['reminder'] as bool,
    today: today,
    current: current,
    best: best > current ? best : current,
    lastLogged: last,
    todayKind: todayKind,
    hasDailyEntryToday: entryDates.contains(today),
    freezes: freezes.toList()..sort(),
    freezesUsedThisWeek: used,
    freezesLeftThisWeek: kStreakFreezesPerWeek - used,
    weekDays: week,
  );
}

/// renderStreak's quiet sync: reconciled freezes and best saved back.
/// True when the vault changed.
bool streakSync(Json st, String today) {
  final info = computeStreak(st, today);
  final cur = coerceStreak(st['streak']);
  final freezes = [for (final f in cur['freezes'] as List) '$f'];
  var same = freezes.length == info.freezes.length;
  for (var i = 0; same && i < freezes.length; i++) {
    same = freezes[i] == info.freezes[i];
  }
  if (cur['best'] == info.best && same) return false;
  cur['best'] = info.best;
  cur['freezes'] = info.freezes;
  st['streak'] = cur;
  return true;
}

/// checkInNoSpendToday.
void streakNoSpendToday(Json st, String today) {
  final s = coerceStreak(st['streak']);
  final list = s['noSpendDates'] as List;
  if (!list.contains(today)) {
    list.add(today);
    list.sort((a, b) => '$a'.compareTo('$b'));
  }
  st['streak'] = s;
}

/// setStreakEnabled / setStreakReminder.
void streakSet(Json st, {bool? enabled, bool? reminder}) {
  final s = coerceStreak(st['streak']);
  if (enabled != null) s['enabled'] = enabled;
  if (reminder != null) s['reminder'] = reminder;
  st['streak'] = s;
}

String streakTier(int n) => n >= 30
    ? 'urgent'
    : n >= 7
    ? 'warm'
    : 'calm';

/// streakLapseIndex: days since the lapse began (0 = its first reminder),
/// -1 when not lapsed. Never checked in is not lapsed.
int streakLapseIndex(Json src, String day) {
  final info = computeStreak(src, day);
  final last = info.lastLogged;
  if (info.current > 0 || info.checkedInToday || last == null) return -1;
  final gap = _between(last, day);
  if (gap < 3) return -1;
  var first = gap;
  for (var g = 3; g < gap && g < 3 + kStreakFreezesPerWeek + 3; g++) {
    if (computeStreak(src, streakShift(last, g)).current == 0) {
      first = g;
      break;
    }
  }
  return gap - first;
}

/// streakReminderForDate: the line for [day] (title with its emoji).
({String tier, String title, String body}) streakReminderFor(
  DateTime day,
  int count, [
  int lapse = -1,
]) {
  final n = count < 0 ? 0 : count;
  final lapsed = lapse >= 0;
  final tier = lapsed ? 'lapsed' : streakTier(n);
  final list = kStreakReminderTiers[tier]!;
  final dayNum =
      DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
      86400000;
  final pick = lapsed ? lapse : dayNum;
  final msg = list[((pick % list.length) + list.length) % list.length];
  String fmt(String s) => tr(s, {'n': n});
  return (
    tier: tier,
    title: msg.emoji.isNotEmpty
        ? '${msg.emoji} ${fmt(msg.title)}'
        : fmt(msg.title),
    body: fmt(msg.body),
  );
}

/// The evenings that remind after the app was last open: nights 1, 2, 4, 7
/// and 14, as days from that day. Then it goes quiet until the next open.
const kStreakReminderEvenings = [0, 1, 3, 6, 13];

/// streakNativeReminders: tonight at 8:30pm unless already checked in (and
/// not within a minute), and tomorrow's, as the web; then the fourth,
/// seventh and fourteenth night, worded for the streak as it stands by then.
/// The gentle lines go one by one over the nights sent, so the skipped nights
/// skip none of them. Every open of the app moves them all on.
List<({String title, String body, DateTime at})> streakNativeReminders(
  Json src,
  DateTime now,
) {
  final info = computeStreak(src, streakIso(now));
  if (!info.enabled || !info.reminder) return const [];
  final out = <({String title, String body, DateTime at})>[];
  var gentle = -1; // the last gentle line used, -1 before the first
  for (final d in kStreakReminderEvenings) {
    final at = DateTime(now.year, now.month, now.day + d, 20, 30);
    if (d == 0 &&
        (info.checkedInToday ||
            !at.isAfter(now.add(const Duration(minutes: 1))))) {
      continue;
    }
    final day = streakIso(at);
    var lapse = streakLapseIndex(src, day);
    if (lapse >= 0) {
      if (d >= 2) lapse = gentle + 1;
      gentle = lapse;
    }
    final m = streakReminderFor(
      at,
      // By a later night the streak counts only what still holds then.
      d < 2 ? info.current : computeStreak(src, day).current,
      lapse,
    );
    out.add((title: m.title, body: m.body, at: at));
  }
  return out;
}
