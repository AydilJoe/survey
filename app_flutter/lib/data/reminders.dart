/// The phone's reminders: buildReminders() in app/script.js. Debt due
/// days, bills and pay days repeat monthly at 9am on their day; one row per
/// title and day however many months carry it. Split, statement, tax and
/// check-in reminders join with their own parts.
library;

import 'streak.dart' show streakNativeReminders;
import '../tax/tax_vault.dart' show taxNativeReminders;
import '../statement/statement_match.dart' show statementNativeReminders;
import '../tax/tax_view.dart' show taxRulesFor, taxRegionOf;

import 'package:duitful/i18n.dart';

import '../money.dart';
import 'glance.dart' show toSen;
import 'state.dart';
import '../split/split_core.dart' show SplitBook, splitNativeReminders;
import '../split/split_recurring.dart' show RsBook;

/// iOS keeps about 64 pending notifications; the web stops at 60.
const kReminderCap = 60;
const kReminderHour = 9;

class Reminder {
  const Reminder({
    required this.id,
    required this.title,
    required this.body,
    this.day = 0,
    this.at,
  });

  final int id;
  final String title;
  final String body;

  /// Day of the month (1–31), at 9am, every month.
  final int day;

  /// A one-off reminder at this local time instead (a split's due date).
  final DateTime? at;

  @override
  String toString() => 'Reminder($id, ${at ?? day}, $title, $body)';
}

/// Whether the person has reminders on (Settings; on unless switched off).
bool remindersEnabled(DuitfulState s) {
  final r = s.raw['reminders'];
  return !(r is Map && r['enabled'] == false);
}

/// Days ahead Upcoming looks (0–31, the web's default 3).
int remindersDaysAhead(DuitfulState s) {
  final r = s.raw['reminders'];
  if (r is! Map || r['daysAhead'] == null) return 3;
  final n = numOf(r['daysAhead']);
  if (!n.isFinite) return 3;
  return n.round().clamp(0, 31);
}

List<Reminder> buildReminders(DuitfulState s, {DateTime? now}) {
  final out = <Reminder>[];
  final seen = <String>{};
  void push(String title, String body, Object? day) {
    final d = numOf(day);
    if (!d.isFinite || d != d.roundToDouble() || d < 1 || d > 31) return;
    final key = '${d.toInt()}|$title';
    if (seen.contains(key) || out.length >= kReminderCap) return;
    seen.add(key);
    out.add(
      Reminder(id: out.length + 1, title: title, body: body, day: d.toInt()),
    );
  }

  for (final d in s.debts) {
    if (d['dueDay'] == null || d['dueDay'] == 0 || d['dueDay'] == '') continue;
    // "Min payment RM 0.00" reads as a bug: the instalment, else the
    // minimum, else no figure.
    final inst = numOf(d['installment']);
    final min = numOf(d['minPayment']);
    final due = inst.isFinite && inst > 0
        ? inst
        : (min.isFinite && min > 0 ? min : 0.0);
    push(
      '${d['name'] ?? ''} — due today',
      due > 0
          ? tr('Min payment {a}', {'a': formatRm(toSen(due))})
          : tr('Payment due today'),
      d['dueDay'],
    );
  }

  // Newest month first, so the figure is the latest one on record.
  int byMonthDesc(Json a, Json b) =>
      '${b['month'] ?? ''}'.compareTo('${a['month'] ?? ''}');
  for (final ex in [...s.expenses]..sort(byMonthDesc)) {
    final rs = ex['splitRecurringId'];
    if (rs != null && rs != '' && rs != false) continue;
    push(
      '${ex['name'] ?? ''} — bill due',
      formatRm(toSen(_finite(ex['amount']))),
      ex['day'],
    );
  }
  for (final inc in [...s.income]..sort(byMonthDesc)) {
    push(
      tr('Pay day — {name}', {'name': inc['name'] ?? ''}),
      tr('{a} expected', {'a': formatRm(toSen(_finite(inc['amount'])))}),
      inc['day'],
    );
  }
  // One-offs at an absolute time: a split request's due date, and a
  // recurring split's month not sent yet.
  final at = now ?? DateTime.now();
  void once(({String title, String body, DateTime at}) n) {
    if (out.length >= kReminderCap) return;
    out.add(
      Reminder(id: out.length + 1, title: n.title, body: n.body, at: n.at),
    );
  }

  final book = SplitBook(s, now: at);
  splitNativeReminders(book).forEach(once);
  RsBook(book).reminders().forEach(once);
  // "Your statement should be out": one-off, a month after the last import.
  try {
    for (final n in statementNativeReminders(s.raw, at)) {
      once((title: n.title, body: n.body, at: n.at));
    }
  } catch (_) {}
  // Tax check-ins (November, and before e-Filing opens), one-off.
  try {
    final rules = taxRulesFor(s.raw, region: taxRegionOf(s.currency));
    for (final n in taxNativeReminders(
      rules,
      s.raw,
      at,
      vaultCurrency: s.currency,
    )) {
      once((title: n.title, body: n.body, at: n.at));
    }
  } catch (_) {}
  // The gentle evening check-in (8:30pm; off by default, never amounts).
  try {
    streakNativeReminders(s.raw, at).forEach(once);
  } catch (_) {}
  return out;
}

double _finite(Object? v) {
  final n = numOf(v);
  return n.isFinite ? n : 0;
}

/// Whole calendar days from [ms] (epoch milliseconds) to [now].
int calendarDaysSince(num ms, DateTime now) {
  if (ms <= 0) return 0;
  final t = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  final start = DateTime(t.year, t.month, t.day);
  final today = DateTime(now.year, now.month, now.day);
  return (today.difference(start).inHours / 24).round();
}

/// ensureTrialStarted: a vault without firstRunAt dates from its trial,
/// else from now. True when it changed (and wants a save).
bool ensureFirstRun(DuitfulState s, DateTime now) {
  if (numOf(s.raw['firstRunAt']) > 0) return false;
  final trial = numOf(s.raw['proTrialStartedAt']);
  s.raw['firstRunAt'] = trial > 0 ? trial.toInt() : now.millisecondsSinceEpoch;
  return true;
}

/// Day 3 on the phone: Home asks once whether to turn reminders on.
bool reminderAskDue(DuitfulState s, DateTime now) =>
    s.raw['reminderAskDone'] != true &&
    numOf(s.raw['firstRunAt']) > 0 &&
    calendarDaysSince(numOf(s.raw['firstRunAt']), now) >= 2 &&
    remindersEnabled(s) &&
    (s.debts.isNotEmpty || s.expenses.isNotEmpty);

class UndatedRow {
  const UndatedRow(this.kind, this.id, this.name);

  /// 'debt' or 'expense'.
  final String kind;
  final String id;
  final String name;
}

/// What could remind but has no due day: debts still owed, and this
/// month's bills. Six at most.
List<UndatedRow> reminderAskUndated(DuitfulState s, DateTime now) {
  bool noDay(Object? v) => v == null || v == '' || v == 0;
  final m = '${now.year}-${now.month.toString().padLeft(2, '0')}';
  final rows = <UndatedRow>[
    for (final d in s.debts)
      if (noDay(d['dueDay']) && numOf(d['balance']) > 0)
        UndatedRow('debt', '${d['id']}', '${d['name'] ?? ''}'),
    for (final e in s.expenses)
      if (e['month'] == m && noDay(e['day']))
        UndatedRow('expense', '${e['id']}', '${e['name'] ?? ''}'),
  ];
  return rows.take(6).toList();
}

/// Saves the days typed on the ask card (1–31, others skipped); returns
/// how many were set.
int applyAskDays(DuitfulState s, Map<UndatedRow, String> typed) {
  var set = 0;
  typed.forEach((row, text) {
    final n = double.tryParse(text.trim());
    if (n == null) return;
    final day = n.round();
    if (day < 1 || day > 31) return;
    final list = row.kind == 'debt' ? s.debts : s.expenses;
    for (final r in list) {
      if ('${r['id']}' == row.id) {
        r[row.kind == 'debt' ? 'dueDay' : 'day'] = day;
        set++;
        break;
      }
    }
  });
  return set;
}
