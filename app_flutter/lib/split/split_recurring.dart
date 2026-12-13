// Recurring splits (app/split-recurring.js): rent, TNB, internet, the family
// Netflix. A plan, not a new kind of money: each month makes one ordinary
// split request (split.out), so links, the relay, "I've paid" and overdue
// reminders all work as for a one-off bill. Only YOUR share is booked, as a
// Monthly bill for that month (expenses, repeatNext false, splitRecurringId);
// a repayment on that request is a settlement, never income. Leftover sen
// stay with the organiser. Edits are plan versions from a month on, so a
// sent month keeps its own figures.
import 'dart:math';

import '../data/coerce.dart';
import '../data/js.dart';
import '../data/state.dart';
import '../dates.dart';
import '../i18n.dart';
import '../money.dart';
import 'split_compose.dart' show splitShortId;
import 'split_core.dart';

const int kRsNameMax = 40;
const int kRsPeopleMax = 12;
const double kRsWeightMax = 10;

/// The Home card opens this many days before the due date.
const int kRsSendAheadDays = 7;
const int kRsGridMonths = 6;

/// FREE_RECURRING_SPLIT_LIMIT in app/pro.js.
const int kFreeRecurringSplits = 1;

bool rsIsMonth(Object? v) =>
    v is String && RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(v);

int _daysIn(String m) {
  final p = m.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1] + 1, 0).day;
}

int _cents(Object? v) => jsRound(finiteOr0(v) * 100).toInt();

/// "Dec", or "Dec 2027" in another year.
String rsMonthShort(String m, DateTime now) {
  final p = m.split('-').map(int.parse).toList();
  return p[0] == now.year
      ? shortMonth(p[1])
      : shortMonthYear(DateTime(p[0], p[1]));
}

class RsShares {
  const RsShares(this.total, this.mine, this.over, this.others);
  final double total;
  final double mine;
  final bool over;
  final List<({String pid, String name, double a})> others;
}

/// rsShares: in sen, so they always add up to the bill. equal / weight: the
/// floor of each part, leftover sen to you; fixed: they pay theirs, you the
/// rest ([RsShares.over] when theirs come to more than the bill).
RsShares rsShares(Json plan, double total) {
  final cents = _cents(total);
  final people = [
    for (final p in (plan['people'] as List? ?? const []))
      if (p is Map) p,
  ];
  final mode = plan['mode'];
  List<({String pid, String name, int c})> others;
  if (mode == 'fixed') {
    others = [
      for (final p in people)
        (pid: '${p['id']}', name: '${p['name']}', c: _cents(p['a'])),
    ];
  } else {
    double weight(Map p) => mode == 'weight' ? finiteOr0(p['w']) : 1;
    final meW = mode == 'weight'
        ? finiteOr0((plan['me'] as Map?)?['w'] ?? 1)
        : 1.0;
    final w = meW + people.fold<double>(0, (s, p) => s + weight(p));
    others = [
      for (final p in people)
        (
          pid: '${p['id']}',
          name: '${p['name']}',
          c: w > 0 ? ((cents * weight(p)) / w + 1e-9).floor() : 0,
        ),
    ];
  }
  final mineC = cents - others.fold<int>(0, (s, o) => s + o.c);
  return RsShares(cents / 100, max(0, mineC) / 100, mineC < 0, [
    for (final o in others) (pid: o.pid, name: o.name, a: o.c / 100),
  ]);
}

/// The recurring-split side of the split book.
class RsBook {
  RsBook(this.b);
  final SplitBook b;

  String get thisMonth => monthIso(b.now);

  List<Json> get list => b.split['recurring'] as List<Json>;

  Json? find(String id) => list.where((r) => r['id'] == id).firstOrNull;

  Json monthsOf(Json rs) {
    final m = rs['months'];
    final w = m is Map ? SplitBook.writable(m) : <String, dynamic>{};
    if (!identical(w, m)) rs['months'] = w;
    return w;
  }

  List<Json> plansOf(Json rs) => [
    for (final p in (rs['plans'] as List? ?? const []))
      if (p is Map) SplitBook.writable(p),
  ];

  /// Ended by hand, or past its end month (the lease ran out).
  bool ended(Json rs) =>
      rs['ended'] == true ||
      ('${rs['endMonth'] ?? ''}'.isNotEmpty &&
          '${rs['endMonth']}'.compareTo(thisMonth) < 0);

  /// Paused ones count too; ending frees the slot.
  int get activeCount => list.where((r) => !ended(r)).length;
  bool canAdd({required bool pro}) => pro || activeCount < kFreeRecurringSplits;

  Json planFor(Json rs, String m) {
    final plans = plansOf(rs);
    var plan = plans.first;
    for (final p in plans) {
      if ('${p['from']}'.compareTo(m) <= 0) plan = p;
    }
    return plan;
  }

  bool inRange(Json rs, String m) {
    final end = '${rs['endMonth'] ?? ''}';
    return m.compareTo('${rs['startMonth']}') >= 0 &&
        (end.isEmpty || m.compareTo(end) <= 0);
  }

  String dueDate(Json rs, String m) {
    final d = min((rs['dueDay'] as num?)?.toInt() ?? 1, _daysIn(m));
    return '$m-${d.toString().padLeft(2, '0')}';
  }

  /// rsDueMonth: this month, then next, once its window opens (a week before
  /// the due date; the first month opens at once).
  String dueMonth(Json rs) {
    if (ended(rs) || rs['paused'] == true) return '';
    final months = monthsOf(rs);
    for (final m in [thisMonth, shiftMonth(thisMonth, 1)]) {
      if (!inRange(rs, m) || months[m] != null) continue;
      final p = dueDate(rs, m).split('-').map(int.parse).toList();
      final opens = dayIso(DateTime(p[0], p[1], p[2] - kRsSendAheadDays));
      if (m == rs['startMonth'] || b.today.compareTo(opens) >= 0) return m;
    }
    return '';
  }

  List<({Json rs, String m})> homeItems() => [
    for (final rs in list)
      if (dueMonth(rs).isNotEmpty) (rs: rs, m: dueMonth(rs)),
  ];

  /// The last sent month's total before [m], for a changing amount.
  double lastTotal(Json rs, String m) {
    final sent =
        monthsOf(rs).entries
            .where(
              (e) =>
                  e.key.compareTo(m) < 0 &&
                  e.value is Map &&
                  (e.value as Map)['s'] == 'sent',
            )
            .toList()
          ..sort((x, y) => y.key.compareTo(x.key));
    return sent.isEmpty
        ? finiteOr0(planFor(rs, m)['total'])
        : finiteOr0((sent.first.value as Map)['total']);
  }

  /// rsSend: one request with everyone's share, and yours as a Monthly bill.
  ({String? error, Json? rec, Json? expense}) send(
    String id,
    String m, {
    double total = 0,
  }) {
    final rs = find(id);
    if (rs == null || !rsIsMonth(m) || monthsOf(rs)[m] != null) {
      return (error: 'done', rec: null, expense: null);
    }
    final plan = planFor(rs, m);
    final t = rs['variable'] == true ? round2(total) : finiteOr0(plan['total']);
    if (!(t > 0)) return (error: 'amount', rec: null, expense: null);
    final sh = rsShares(plan, t);
    if (sh.over) return (error: 'over', rec: null, expense: null);
    final due = dueDate(rs, m);
    final others = sh.others.where((o) => o.a > 0).toList();
    final c = Coercer(now: b.now);
    Json? rec;
    if (others.isNotEmpty) {
      rec = c.coerceSplitOut({
        'id': uid(),
        'kind': 'split',
        'title': '${rs['name']} · ${rsMonthShort(m, b.now)}',
        'date': b.today,
        'total': t,
        'dueDate': due,
        'people': [
          for (final o in others)
            {
              'id': splitShortId(),
              'name': o.name,
              'amount': o.a,
              'status': 'open',
              'repayments': <Json>[],
            },
        ],
      });
      b.outList.add(rec);
      for (final p in SplitBook.peopleOf(rec)) {
        b.rememberName(p['name']);
      }
    }
    Json? expense;
    if (sh.mine > 0) {
      expense = {
        'id': uid(),
        'name': rs['name'],
        'amount': sh.mine,
        'month': m,
        'day': int.parse(due.substring(8, 10)),
        'repeatNext': false,
        'splitRecurringId': rs['id'],
      };
      b.s.expenses.add(expense);
      if (rec != null) rec['expenseId'] = expense['id'];
    }
    final people = rec == null ? const <Json>[] : SplitBook.peopleOf(rec);
    monthsOf(rs)[m] = {
      's': 'sent',
      'total': t,
      'mine': sh.mine,
      'recId': rec?['id'] ?? '',
      'expenseId': expense?['id'] ?? '',
      'shares': [
        for (var i = 0; i < others.length; i++)
          {
            'pid': others[i].pid,
            'id': people[i]['id'],
            'name': others[i].name,
            'a': others[i].a,
          },
      ],
    };
    return (error: null, rec: rec, expense: expense);
  }

  bool skip(String id, String m) {
    final rs = find(id);
    if (rs == null || !rsIsMonth(m) || monthsOf(rs)[m] != null) return false;
    monthsOf(rs)[m] = Coercer(now: b.now).coerceRecurring({
      'months': {
        m: {'s': 'skipped'},
      },
    })['months'][m];
    return true;
  }

  bool unskip(String id, String m) {
    final rs = find(id);
    final mr = rs == null ? null : monthsOf(rs)[m];
    if (mr is! Map || mr['s'] != 'skipped') return false;
    monthsOf(rs!).remove(m);
    return true;
  }

  bool setPaused(String id, bool paused) {
    final rs = find(id);
    if (rs == null) return false;
    rs['paused'] = paused;
    return true;
  }

  /// rsEnd: after this month if it was sent, else after last month.
  bool end(String id) {
    final rs = find(id);
    if (rs == null) return false;
    var last = monthsOf(rs)[thisMonth] != null
        ? thisMonth
        : shiftMonth(thisMonth, -1);
    if (last.compareTo('${rs['startMonth']}') < 0) {
      last = shiftMonth('${rs['startMonth']}', -1);
    }
    rs['endMonth'] = last;
    rs['ended'] = true;
    rs['paused'] = false;
    return true;
  }

  void delete(String id) => list.removeWhere((r) => r['id'] == id);

  /// rsFromChoices: months an edit can start from.
  List<String> fromChoices(Json? rs) {
    final out = <String>[];
    for (var i = 0; i < 13 && out.length < 12; i++) {
      final m = shiftMonth(thisMonth, i);
      if (rs != null && monthsOf(rs)[m] != null) continue;
      final end = '${rs?['endMonth'] ?? ''}';
      if (rs != null &&
          end.isNotEmpty &&
          rs['ended'] == true &&
          m.compareTo(end) > 0) {
        continue;
      }
      out.add(m);
    }
    return out;
  }

  /// rsSave: a new one starts at `from`; an edit adds a plan version from
  /// `from` and drops later ones. Error codes as RS_ERRORS.
  ({String? error, Json? rs}) save(RsInput i) {
    final name = oneLine(i.name, kRsNameMax);
    if (name.isEmpty) return (error: 'name', rs: null);
    final people = [
      for (final p in i.people)
        if (oneLine(p.name, kSplitNameMax).isNotEmpty) p,
    ];
    if (people.isEmpty) return (error: 'people', rs: null);
    final c = Coercer(now: b.now);
    final plan =
        c.coerceRecurring({
              'plans': [
                {
                  'from': i.from,
                  'total': i.total,
                  'mode': i.mode,
                  'me': {'w': i.meWeight},
                  'people': [
                    for (final p in people)
                      {
                        if (p.id.isNotEmpty) 'id': p.id,
                        'name': p.name,
                        'w': p.w,
                        'a': p.a,
                      },
                  ],
                },
              ],
            })['plans'][0]
            as Json;
    final total = finiteOr0(plan['total']);
    if (!i.variable && !(total > 0)) return (error: 'amount', rs: null);
    if (plan['mode'] == 'fixed' &&
        (plan['people'] as List).any((p) => !(finiteOr0(p['a']) > 0))) {
      return (error: 'fixed', rs: null);
    }
    if (total > 0 && rsShares(plan, total).over) {
      return (error: 'over', rs: null);
    }
    final endMonth = rsIsMonth(i.endMonth) ? i.endMonth : '';
    if (endMonth.isNotEmpty && endMonth.compareTo('${plan['from']}') < 0) {
      return (error: 'end', rs: null);
    }
    var rs = i.id.isEmpty ? null : find(i.id);
    if (rs == null) {
      if (!canAdd(pro: i.pro)) return (error: 'limit', rs: null);
      rs = c.coerceRecurring({
        'name': name,
        'variable': i.variable,
        'dueDay': i.dueDay,
        'startMonth': plan['from'],
        'endMonth': endMonth,
        'plans': [plan],
        'createdAt': b.now.millisecondsSinceEpoch,
      });
      list.add(rs);
    } else {
      rs['name'] = name;
      rs['variable'] = i.variable;
      rs['dueDay'] = c.coerceRecurring({'dueDay': i.dueDay})['dueDay'];
      rs['endMonth'] = endMonth;
      if (endMonth.isNotEmpty && endMonth.compareTo(thisMonth) >= 0) {
        rs['ended'] = false;
      }
      final start = '${rs['startMonth']}';
      final from = '${plan['from']}'.compareTo(start) < 0
          ? start
          : '${plan['from']}';
      plan['from'] = from;
      rs['plans'] = [
        for (final p in plansOf(rs))
          if ('${p['from']}'.compareTo(from) < 0) p,
        plan,
      ];
    }
    for (final p in plan['people'] as List) {
      b.rememberName((p as Map)['name']);
    }
    return (error: null, rs: rs);
  }

  /* ---------- the who-paid grid ---------- */

  /// rsCellFor: paid / waiting / N days late / not in that month.
  RsCell cellFor(Json rs, String m, String pid) {
    final mr = monthsOf(rs)[m];
    if (mr is! Map) return RsCell(inRange(rs, m) ? 'unsent' : 'none');
    if (mr['s'] == 'skipped') return const RsCell('skipped');
    final share = (mr['shares'] as List? ?? const [])
        .whereType<Map>()
        .where((x) => x['pid'] == pid)
        .firstOrNull;
    if (share == null) return const RsCell('none');
    final found = b.findPerson('${share['id']}');
    if (found == null) return const RsCell('none');
    final p = found.person;
    final id = '${p['id']}';
    if (p['status'] == 'settled') return RsCell('paid', personId: id);
    if (p['status'] == 'cancelled') return const RsCell('none');
    final left = b.daysUntil(found.rec['dueDate']);
    if (left != null && left < 0) {
      return RsCell('late', days: -left, personId: id);
    }
    return RsCell('waiting', personId: id);
  }

  /// Newest first: up to six, ending at this month (or next once sent).
  List<String> gridMonths(Json rs) {
    final next = shiftMonth(thisMonth, 1);
    var last = monthsOf(rs)[next] != null ? next : thisMonth;
    final end = '${rs['endMonth'] ?? ''}';
    if (end.isNotEmpty && end.compareTo(last) < 0) last = end;
    final out = <String>[];
    for (
      var m = last;
      m.compareTo('${rs['startMonth']}') >= 0 && out.length < kRsGridMonths;
      m = shiftMonth(m, -1)
    ) {
      out.add(m);
    }
    return out;
  }

  /// Everyone in any shown month, current plan first.
  List<({String pid, String name})> gridPeople(Json rs, List<String> months) {
    final cols = <({String pid, String name})>[];
    void add(Object? pid, Object? name) {
      final id = '${pid ?? ''}';
      if (id.isNotEmpty && !cols.any((c) => c.pid == id)) {
        cols.add((pid: id, name: '$name'));
      }
    }

    for (final p in planFor(rs, thisMonth)['people'] as List) {
      add(p['id'], p['name']);
    }
    for (final m in months) {
      final mr = monthsOf(rs)[m];
      if (mr is Map) {
        for (final x in (mr['shares'] as List? ?? const [])) {
          add(x['pid'], x['name']);
        }
      } else {
        for (final p in planFor(rs, m)['people'] as List) {
          add(p['id'], p['name']);
        }
      }
    }
    return cols;
  }

  String statusLine(Json rs) {
    final plan = planFor(rs, thisMonth);
    final total = finiteOr0(plan['total']);
    final over = ended(rs);
    return [
      if (over) tr('Ended') else if (rs['paused'] == true) tr('Paused'),
      rs['variable'] == true ? tr('Amount changes') : rm(total),
      tr('due on the {d}', {'d': rs['dueDay']}),
      if (!over && rs['variable'] != true)
        tr('your share {a}', {'a': rm(rsShares(plan, total).mine)}),
      if (!over && '${rs['endMonth'] ?? ''}'.isNotEmpty)
        tr('until {m}', {'m': rsMonthShort('${rs['endMonth']}', b.now)}),
    ].join(' · ');
  }

  /// rsNativeReminders: 9am on the due day of a month not sent yet.
  List<({String title, String body, DateTime at})> reminders() {
    final out = <({String title, String body, DateTime at})>[];
    for (final rs in list) {
      if (ended(rs) || rs['paused'] == true) continue;
      for (final m in [thisMonth, shiftMonth(thisMonth, 1)]) {
        if (!inRange(rs, m) || monthsOf(rs)[m] != null) continue;
        final due = dueDate(rs, m);
        if (due.compareTo(b.today) < 0) continue;
        final p = due.split('-').map(int.parse).toList();
        final n = (planFor(rs, m)['people'] as List).length;
        out.add((
          title: tr('{name} — due today', {
            'name': '${rs['name']} · ${rsMonthShort(m, b.now)}',
          }),
          body: trn(
            n,
            'Send {n} request in Duitful',
            'Send {n} requests in Duitful',
          ),
          at: DateTime(p[0], p[1], p[2], 9),
        ));
      }
    }
    return out;
  }
}

String rm(double v) => formatRm(jsRound(v * 100).toInt());

class RsCell {
  const RsCell(this.k, {this.days = 0, this.personId = ''});
  final String k;
  final int days;
  final String personId;
}

class RsPersonInput {
  RsPersonInput({this.id = '', this.name = '', this.w = 1, this.a = 0});
  String id;
  String name;
  double w;
  double a;
}

class RsInput {
  RsInput({
    this.id = '',
    this.name = '',
    this.variable = false,
    this.total = 0,
    this.dueDay = 1,
    this.mode = 'equal',
    this.meWeight = 1,
    List<RsPersonInput>? people,
    required this.from,
    this.endMonth = '',
    this.pro = false,
  }) : people = people ?? [RsPersonInput()];
  String id;
  String name;
  bool variable;
  double total;
  int dueDay;
  String mode;
  double meWeight;
  List<RsPersonInput> people;
  String from;
  String endMonth;
  bool pro;
}

/// RS_ERRORS: what each refusal says.
String rsErrorText(String code) => switch (code) {
  'people' => tr('Add at least one person.'),
  'amount' => tr('Add the total.'),
  'fixed' => tr('Every person needs an amount above zero.'),
  'over' => tr('Their fixed shares are more than the bill.'),
  'end' => tr('The end month is before it starts.'),
  'limit' => tr('Free runs 1 recurring split.'),
  _ => tr('Give it a name, like Rent.'),
};
