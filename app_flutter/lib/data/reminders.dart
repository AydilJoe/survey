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
import 'ledger.dart' show debtCleared, debtStillDue;
import 'state.dart';
import '../onboarding/setup_next.dart' show setupNudge, setupOneOffDue;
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
    this.open = '',
  });

  final int id;
  final String title;
  final String body;

  /// Day of the month (1–31), at 9am, every month.
  final int day;

  /// A one-off reminder at this local time instead (a split's due date).
  final DateTime? at;

  /// What a tap opens: `debt:<id>` or `bill:<id>`, or '' for Home. An id
  /// only, so nothing readable leaves the vault with the notification.
  final String open;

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

/// How many coming months a due day already paid this month is booked for.
/// Six, so someone who then leaves the app closed for a few months still
/// hears about each one (the cap on the whole list still holds).
const kPaidAheadMonths = 6;

/// 9am on [day] in the next [count] months after [now]'s that have it.
List<DateTime> _comingMonths(DateTime now, int day, int count) {
  final out = <DateTime>[];
  for (var i = 1; i <= 12 && out.length < count; i++) {
    final at = DateTime(now.year, now.month + i, day, kReminderHour);
    if (at.day == day) out.add(at);
  }
  return out;
}

List<Reminder> buildReminders(DuitfulState s, {DateTime? now}) {
  final out = <Reminder>[];
  final seen = <String>{};
  final at = now ?? DateTime.now();
  final month = monthIso(at);
  // The gentle evening check-in (8:30pm, on unless switched off; never
  // amounts) keeps its places however long the list of due days is.
  var evenings = const <({String title, String body, DateTime at})>[];
  try {
    evenings = streakNativeReminders(s.raw, at);
  } catch (_) {}
  final cap = kReminderCap - evenings.length;

  /// [paid]: this month's is done. A due day still ahead then skips to the
  /// coming months, booked one by one: the iPhone's repeating reminders
  /// can't start later than their next day.
  void push(
    String title,
    String body,
    Object? day, {
    String open = '',
    bool paid = false,
  }) {
    final n = numOf(day);
    if (!n.isFinite || n != n.roundToDouble() || n < 1 || n > 31) return;
    final d = n.toInt();
    final key = '$d|$title';
    if (seen.contains(key) || out.length >= cap) return;
    seen.add(key);
    final thisMonth = DateTime(at.year, at.month, d, kReminderHour);
    if (paid && thisMonth.day == d && thisMonth.isAfter(at)) {
      for (final when in _comingMonths(at, d, kPaidAheadMonths)) {
        if (out.length >= cap) return;
        out.add(
          Reminder(
            id: out.length + 1,
            title: title,
            body: body,
            at: when,
            open: open,
          ),
        );
      }
      return;
    }
    out.add(
      Reminder(
        id: out.length + 1,
        title: title,
        body: body,
        day: d,
        open: open,
      ),
    );
  }

  // The morning after the setup: the one payment they asked to hear about.
  if (setupNudge(s.raw, at) case final n?) {
    out.add(
      Reminder(id: 1, title: n.title, body: n.body, at: n.at, open: n.open),
    );
  }

  for (final d in s.debts) {
    if (d['dueDay'] == null || d['dueDay'] == 0 || d['dueDay'] == '') continue;
    // Nothing left to pay, nothing to remind.
    if (debtCleared(d)) continue;
    // "Min payment RM 0.00" reads as a bug: the instalment, else the
    // minimum, else no figure.
    final inst = numOf(d['installment']);
    final min = numOf(d['minPayment']);
    final due = inst.isFinite && inst > 0
        ? inst
        : (min.isFinite && min > 0 ? min : 0.0);
    push(
      tr('{name} — due today', {'name': d['name'] ?? ''}),
      due > 0
          ? tr('Min payment {a}', {'a': formatRm(toSen(due))})
          : tr('Payment due today'),
      d['dueDay'],
      open: 'debt:${d['id'] ?? ''}',
      paid: !debtStillDue(s.raw, d, month),
    );
  }

  // Newest month first, so the figure is the latest one on record.
  int byMonthDesc(Json a, Json b) =>
      '${b['month'] ?? ''}'.compareTo('${a['month'] ?? ''}');
  for (final ex in [...s.expenses]..sort(byMonthDesc)) {
    final rs = ex['splitRecurringId'];
    if (rs != null && rs != '' && rs != false) continue;
    // The setup's one-off is due once, not every month.
    final once = setupOneOffDue(s.raw, ex, at);
    if (once.mine) {
      if (once.at case final due? when out.length < cap) {
        out.add(
          Reminder(
            id: out.length + 1,
            title: tr('{name} — bill due', {'name': ex['name'] ?? ''}),
            body: formatRm(toSen(_finite(ex['amount']))),
            at: due,
            open: 'bill:${ex['id'] ?? ''}',
          ),
        );
      }
      continue;
    }
    push(
      tr('{name} — bill due', {'name': ex['name'] ?? ''}),
      formatRm(toSen(_finite(ex['amount']))),
      ex['day'],
      open: 'bill:${ex['id'] ?? ''}',
      paid: _billPaid(s, ex, month),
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
  void once(({String title, String body, DateTime at}) n) {
    if (out.length >= cap) return;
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
  for (final n in evenings) {
    out.add(
      Reminder(id: out.length + 1, title: n.title, body: n.body, at: n.at),
    );
  }
  return out;
}

String _name(Json x) => '${x['name'] ?? ''}'.trim().toLowerCase();

bool _isPaid(Json bill) => '${bill['paidDate'] ?? ''}'.isNotEmpty;

/// Whether every one of [month]'s bills behind [bill]'s reminder (same name
/// and day) is marked paid.
bool _billPaid(DuitfulState s, Json bill, String month) {
  final rows = s.expenses.where(
    (e) =>
        e['month'] == month &&
        _name(e) == _name(bill) &&
        numOf(e['day']) == numOf(bill['day']),
  );
  return rows.isNotEmpty && rows.every(_isPaid);
}

/// This month's bill behind a reminder. A repeating bill gets a new id each
/// month, so an older id is followed by its name; null when it is gone.
Json? billToPay(DuitfulState s, String id, DateTime now) {
  final month = monthIso(now);
  final row = s.expenses.where((e) => '${e['id']}' == id).firstOrNull;
  if (row == null || row['month'] == month) return row;
  final same = s.expenses.where(
    (e) => e['month'] == month && _name(e) == _name(row),
  );
  return same.where((e) => !_isPaid(e)).firstOrNull ?? same.firstOrNull;
}

/// What a reminder's tap asks for.
enum ReminderOpen { debt, bill }

/// Reads [Reminder.open]; null for anything else, so a stray payload can
/// never drive the app.
(ReminderOpen, String)? reminderTarget(String? open) {
  final m = RegExp(r'^(debt|bill):(.+)$').firstMatch(open ?? '');
  if (m == null) return null;
  return (
    m.group(1) == 'debt' ? ReminderOpen.debt : ReminderOpen.bill,
    m.group(2)!,
  );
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
