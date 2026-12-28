// The setup's last question about money, after the plan: one payment of
// theirs, and a reminder about it. Someone who typed bills or debts sees the
// one that comes up first; someone with neither can add a single one-off
// ("road tax") or go straight on. Whoever says yes hears about that payment
// at 9am the next day, so the first reminder is about something of their own.
//
// state.onboard keeps ids.next (the one-off it made, for Back) and nudge
// ({ref: "bill:<id>", day: "2026-12-28"}), read by buildReminders. Pure: the
// screen draws, this decides.
import '../data/glance.dart' show toSen;
import '../data/js.dart';
import '../data/ledger.dart' show debtCleared, debtStillDue;
import '../data/state.dart';
import '../dates.dart';
import '../i18n.dart';
import '../money.dart';
import 'setup_core.dart';

/// A payment that can be reminded about: `bill:<id>` or `debt:<id>`.
class SetupPayment {
  const SetupPayment({
    required this.ref,
    required this.name,
    required this.amount,
    required this.day,
    required this.due,
  });

  final String ref;
  final String name;

  /// What goes out: a bill's amount, a debt's instalment or minimum.
  final double amount;

  /// Its day of the month, or null.
  final int? day;

  /// The next time it falls due (today counts), or null without a day.
  final DateTime? due;
}

/// The next [day] of the month from [from] on, in a month that has it.
DateTime setupNextDue(int day, DateTime from) {
  final today = DateTime(from.year, from.month, from.day);
  for (var i = 0; i < 12; i++) {
    final d = DateTime(from.year, from.month + i, day);
    if (d.day == day && !d.isBefore(today)) return d;
  }
  return today;
}

/// [day] of "2026-11", or its last day in a shorter month.
DateTime _inMonth(String month, int day) {
  final y = int.parse(month.substring(0, 4));
  final m = int.parse(month.substring(5, 7));
  final last = DateTime(y, m + 1, 0).day;
  return DateTime(y, m, day > last ? last : day);
}

int _days(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

List<Json> _rows(Json st, String k) => [
  for (final x in (st[k] is List ? st[k] as List : const []))
    if (x is Map) x.cast<String, dynamic>(),
];

SetupPayment? _payment(Json st, String ref, DateTime now) {
  final cut = ref.indexOf(':');
  if (cut < 0) return null;
  final debt = ref.startsWith('debt:');
  final id = ref.substring(cut + 1);
  final row = _rows(
    st,
    debt ? 'debts' : 'expenses',
  ).where((x) => x['id'] == id).firstOrNull;
  if (row == null) return null;
  final inst = finiteOr0(row['installment']);
  final day = setupDay(row[debt ? 'dueDay' : 'day']);
  // A one-off is due in its own month only.
  final month = jsString(row['month']);
  final once = !debt && row['repeatNext'] == false;
  return SetupPayment(
    ref: ref,
    name: jsString(row['name']),
    amount: debt
        ? (inst > 0 ? inst : finiteOr0(row['minPayment']))
        : finiteOr0(row['amount']),
    day: day,
    due: day == null
        ? null
        : once && isIsoMonth(month)
        ? _inMonth(month, day)
        : setupNextDue(day, now),
  );
}

/// The bills and debts typed in the setup, the first due first and the ones
/// without a day last.
List<SetupPayment> setupPayments(Json st, DateTime now) {
  final o = setupOf(st);
  if (o == null) return const [];
  final ids = o['ids'] as Json;
  final all = [
    for (final (key, kind) in const [('bills', 'bill'), ('debts', 'debt')])
      for (final id in ids[key] as List) ?_payment(st, '$kind:$id', now),
    if (ids['next'] != '') ?_payment(st, 'bill:${ids['next']}', now),
  ];
  return stableSorted(all, (a, b) {
    final x = a.due, y = b.due;
    if (x == null || y == null) {
      return (x == null ? 1 : 0) - (y == null ? 1 : 0);
    }
    return x.compareTo(y);
  });
}

/// "Due 1 Jan · in 4 days", or '' without a day.
String setupDueLine(SetupPayment p, DateTime now) {
  final due = p.due;
  if (due == null) return '';
  final n = _days(now, due);
  return n == 0
      ? tr('Due today')
      : trn(n, 'Due {date} · in {n} day', 'Due {date} · in {n} days', {
          'date': dayMonth(due),
        });
}

/// Saves the one payment typed here as a Monthly bill: this month's, or next
/// month's when its day has passed. [none] takes back one saved before.
String? setupConfirmOneOff(
  Json st, {
  required bool none,
  String name = '',
  String amount = '',
  String day = '',
  bool monthly = false,
  required DateTime now,
  required String Function() newId,
}) {
  final o = setupOf(st)!;
  final ids = o['ids'] as Json;
  final list = st['expenses'] is List
      ? st['expenses'] as List
      : st['expenses'] = <Json>[];
  final n = setupText(name, 60);
  final a = setupMoney(amount);
  if (!none) {
    if (n.isEmpty) return tr('Say what it is, or tap Nothing right now.');
    if (a == 0) return tr('Add the amount, or tap Nothing right now.');
  }
  final old = ids['next'];
  if (old is String && old.isNotEmpty) {
    list.removeWhere((e) => e is Map && e['id'] == old);
  }
  ids['next'] = '';
  (o['a'] as Json)['next'] = none ? 'none' : 'set';
  if (none) {
    o.remove('nudge');
    return null;
  }
  final d = setupDay(day);
  final passed = d != null && d < now.day;
  final id = newId();
  list.add(<String, dynamic>{
    'id': id,
    'name': n,
    'amount': a == a.roundToDouble() ? a.toInt() : a,
    'month': monthIso(
      passed && !monthly ? DateTime(now.year, now.month + 1) : now,
    ),
    'day': d,
    'repeatNext': monthly,
  });
  ids['next'] = id;
  return null;
}

/// Yes to a reminder about [ref]: its day (when one was typed here) and the
/// morning after are kept.
void setupSetNudge(Json st, String ref, DateTime now, {String day = ''}) {
  final o = setupOf(st)!;
  final d = setupDay(day);
  if (d != null) {
    final debt = ref.startsWith('debt:');
    final id = ref.substring(ref.indexOf(':') + 1);
    for (final x in (st[debt ? 'debts' : 'expenses'] as List)) {
      if (x is Map && x['id'] == id) x[debt ? 'dueDay' : 'day'] = d;
    }
  }
  (o['a'] as Json)['next'] = 'set';
  o['nudge'] = {'ref': ref, 'day': dayIso(now)};
}

/// Not now: no reminder, and the helpers page doesn't ask again.
void setupNoNudge(Json st) {
  final o = setupOf(st)!;
  final a = o['a'] as Json;
  a['next'] = 'later';
  a['reminders'] = 'later';
  st['reminderAskDone'] = true;
  o.remove('nudge');
}

/// The payment they said yes to, or null when it was typed again since.
SetupPayment? setupNudged(Json st, DateTime now) {
  final n = setupOf(st)?['nudge'];
  return n is Map
      ? setupPayments(st, now).where((p) => p.ref == n['ref']).firstOrNull
      : null;
}

typedef SetupNudge = ({String title, String body, DateTime at, String open});

/// The words for [p] on the morning of [at]; null when it falls due that
/// very morning, which has its own reminder.
({String title, String body})? setupNudgeWords(SetupPayment p, DateTime at) {
  final a = p.amount > 0 ? formatRm(toSen(p.amount)) : '';
  final due = p.due;
  if (due == null) {
    return (
      title: tr('{name}: paid this month?', {'name': p.name}),
      body: a.isEmpty
          ? tr('Tap to tick it off.')
          : tr('{a}. Tap to tick it off.', {'a': a}),
    );
  }
  final n = _days(at, due);
  if (n == 0) return null;
  if (n < 0) {
    return (
      title: tr('{name} was due yesterday', {'name': p.name}),
      // Last month's: a tap would tick off this month's instead.
      body: due.month != at.month
          ? (a.isEmpty
                ? tr('Due {date}.', {'date': dayMonth(due)})
                : tr('{a} on {date}.', {'a': a, 'date': dayMonth(due)}))
          : tr('Paid it? Tap to tick it off.'),
    );
  }
  final title = trn(
    n,
    '{name} is due in {n} day',
    '{name} is due in {n} days',
    {'name': p.name},
  );
  // Next month's: there is nothing to tick off yet.
  if (due.month != at.month) {
    return (
      title: title,
      body: a.isEmpty
          ? tr('Due {date}.', {'date': dayMonth(due)})
          : tr('{a} on {date}.', {'a': a, 'date': dayMonth(due)}),
    );
  }
  return (
    title: title,
    body: a.isEmpty
        ? tr('Due {date}. Paid already? Tap to tick it off.', {
            'date': dayMonth(due),
          })
        : tr('{a} on {date}. Paid already? Tap to tick it off.', {
            'a': a,
            'date': dayMonth(due),
          }),
  );
}

/// The morning after the setup: one reminder about the payment they said yes
/// to. Null once it is past, or the payment is gone, paid or cleared.
SetupNudge? setupNudge(Json st, DateTime now) {
  final raw = st['onboard'];
  final n = raw is Map ? raw['nudge'] : null;
  if (n is! Map || !isIsoDay(n['day'])) return null;
  final d = DateTime.parse(n['day'] as String);
  final at = DateTime(d.year, d.month, d.day + 1, 9);
  if (!at.isAfter(now)) return null;
  final ref = jsString(n['ref']);
  // Due the day of the setup: that is the one asked about, not next month's.
  final p = _payment(st, ref, d);
  if (p == null) return null;
  final id = ref.substring(ref.indexOf(':') + 1);
  final other = p.due != null && p.due!.month != at.month;
  final later = other && p.due!.isAfter(at);
  if (ref.startsWith('debt:')) {
    final debt = _rows(st, 'debts').where((x) => x['id'] == id).first;
    if (debtCleared(debt)) return null;
    if (!later && !debtStillDue(st, debt, monthIso(now))) return null;
  } else if (!later) {
    final bill = _rows(st, 'expenses').where((x) => x['id'] == id).first;
    if (jsString(bill['paidDate'] ?? '').isNotEmpty) return null;
  }
  final w = setupNudgeWords(p, at);
  return w == null
      ? null
      : (title: w.title, body: w.body, at: at, open: other ? '' : ref);
}

/// The one-off made here is due once: its 9am, or null when that is past.
/// Null too for every other bill ([mine] false).
({bool mine, DateTime? at}) setupOneOffDue(Json st, Json bill, DateTime now) {
  final o = st['onboard'];
  final ids = o is Map ? o['ids'] : null;
  final id = ids is Map ? ids['next'] : null;
  if (id is! String ||
      id.isEmpty ||
      bill['id'] != id ||
      bill['repeatNext'] != false) {
    return (mine: false, at: null);
  }
  final day = setupDay(bill['day']);
  final m = jsString(bill['month']);
  if (day == null || !isIsoMonth(m)) return (mine: true, at: null);
  final d = _inMonth(m, day);
  final at = DateTime(d.year, d.month, d.day, 9);
  final paid = jsString(bill['paidDate'] ?? '').isNotEmpty;
  return (mine: true, at: paid || !at.isAfter(now) ? null : at);
}
