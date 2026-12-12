// Budget pools: the Budget Pools card on the Monthly tab (renderBudgetManager,
// poolUsageInMonth, effectiveLimit, the #form-budget-pool submit with its
// Pro gates, the "Start with" templates, delete-pool, the Active switch,
// "Copy overrides from last month") and Money out's pool line
// (attachPoolDropdownToForm's updatePreview) in app/script.js. Checked
// against the web's own results in test/pools_test.dart.
//
// Where the web goes quiet or says something odd, the app says it plainly
// (docs/flutter-progress.md, "Better than the web app"): the form names the
// field that's wrong, a limit of 0 for one month is refused instead of
// ignored, a pool with no limit says so instead of "of RM 0.00", a pool is
// left out of the months before it existed, the copy only fills months
// without their own limit and offers Undo, and Money out's line counts the
// month of the entry's date.
import 'package:duitful/i18n.dart';

import '../money.dart';
import 'glance.dart' show toSen;
import 'js.dart';
import 'money_out.dart' show jsonNum, kMaxAmount;
import 'monthly.dart' show jsToFixed;
import 'state.dart';

const kPoolColors = [
  '#E07A5F', // terracotta
  '#81B29A', // sage
  '#5A7BA8', // dust blue
  '#9B7EBD', // muted purple
  '#E08585', // rosy red
  '#E6B85C', // mustard
];

/// The "Start with:" chips, shown until the first pool of your own.
const kPoolTemplates = ['Shopping', 'Subscriptions', 'Groceries', 'Vacation'];

String get kPoolsHint =>
    tr('Monthly limits for things like Shopping. Tag spending to a pool.');
String get kPoolOverNote => tr('A pool is a bit over. It happens.');

List<Json> _list(Json st, String k) => [
  for (final x in (st[k] as List? ?? const []))
    if (x is Map) x.cast<String, Object?>(),
];

List<Json> poolsOf(Json st) => _list(st, 'budgetPools');
bool _isSystem(Json p) => p['system'] == 'debt';
List<Json> userPools(Json st) => [
  for (final p in poolsOf(st))
    if (!_isSystem(p)) p,
];

String _rm(double x) => formatRm(toSen(x));
String _monthOf(Object? date) =>
    date is String && date.length >= 7 ? date.substring(0, 7) : '';

/// poolUsageInMonth: spends (and debt payments) tagged to the pool that
/// month, plus that month's bills tagged to it.
double poolUsage(Json st, String poolId, String month) {
  if (poolId.isEmpty) return 0;
  var sum = 0.0;
  for (final e in _list(st, 'dailyExpenses')) {
    if (e['budgetPoolId'] == poolId && _monthOf(e['date']) == month) {
      sum += finiteOr0(e['amount']);
    }
  }
  for (final x in _list(st, 'expenses')) {
    if (x['budgetPoolId'] == poolId && x['month'] == month) {
      sum += finiteOr0(x['amount']);
    }
  }
  return sum;
}

/// The month the pool was made in (UTC, as the web reads createdAt), or
/// null when it has no date.
String? poolBirthMonth(Json pool) {
  final c = pool['createdAt'];
  if (c is! num || !c.isFinite) return null;
  final d = DateTime.fromMillisecondsSinceEpoch(c.toInt(), isUtc: true);
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}';
}

/// effectiveLimit: that month's own limit, else the monthly one, plus what
/// rollover carries from the month before. Nothing before the pool existed.
double poolLimit(Json st, Json pool, String month, [int depth = 0]) {
  final birth = poolBirthMonth(pool);
  if (birth != null && month.compareTo(birth) < 0) return 0;
  final own = pool['monthlyLimits'] is Map
      ? (pool['monthlyLimits'] as Map)[month]
      : null;
  final base = own != null ? finiteOr0(own) : finiteOr0(pool['limit']);
  // A pool with no date would roll back for ever on the web; stop at
  // fifty years.
  if (!jsTruthy(pool['rollover']) || _isSystem(pool) || depth > 600) {
    return base;
  }
  final prev = shiftMonth(month, -1);
  final prevLimit = poolLimit(st, pool, prev, depth + 1);
  final prevUsed = poolUsage(st, jsString(pool['id']), prev);
  final unspent = prevLimit - prevUsed > 0 ? prevLimit - prevUsed : 0.0;
  return base + unspent;
}

/// One row of the card.
class PoolRowView {
  const PoolRowView({
    required this.id,
    required this.name,
    required this.tags,
    required this.meta,
    required this.fill,
    required this.over,
    required this.color,
    required this.active,
    required this.system,
  });

  final String id;
  final String name;

  /// "override", "rollover".
  final List<String> tags;

  /// "RM 570.00 of RM 500.00 (over by RM 70.00)"; the Debt pool's starts
  /// "From your debt minimums · ", an override's "Base RM 100.00 · ".
  final String meta;

  /// The bar, 0–1.
  final double fill;

  /// Over its limit (never the Debt pool: that's paying ahead).
  final bool over;
  final String color;

  /// The Active switch; null on the Debt pool.
  final bool? active;
  final bool system;

  String get moreLabel => tr('More actions for {name}', {'name': name});
}

class PoolsCardView {
  const PoolsCardView({
    required this.rows,
    required this.note,
    required this.templates,
    required this.over,
  });

  final List<PoolRowView> rows;

  /// "Showing November 2026 — a finished month. …" for a past month.
  final String? note;

  /// The "Start with:" chips show (no pool of your own yet).
  final bool templates;

  /// A pool of yours is over this month: "A pool is a bit over."
  final bool over;
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];
String _monthLabel(String iso) {
  final p = iso.split('-');
  final m = p.length == 2 ? int.tryParse(p[1]) : null;
  if (m == null || m < 1 || m > 12) return iso;
  return '${_months[m - 1]} ${p[0]}';
}

/// renderBudgetManager for [month] (the month on screen).
PoolsCardView poolsCard(Json st, String month, DateTime now) {
  final current = monthIso(now);
  final isPast = month.compareTo(current) < 0;
  final hasDebts = (st['debts'] as List? ?? const []).isNotEmpty;
  final pools = stableSorted(poolsOf(st), (a, b) {
    if (_isSystem(a)) return -1;
    if (_isSystem(b)) return 1;
    return finiteOr0(a['createdAt']).compareTo(finiteOr0(b['createdAt']));
  });
  final rows = <PoolRowView>[];
  var anyOver = false;
  for (final p in pools) {
    final system = _isSystem(p);
    if (system && !hasDebts) continue;
    final id = jsString(p['id']);
    final usage = poolUsage(st, id, month);
    final birth = poolBirthMonth(p);
    // A pool made later has nothing to say about this month (the web
    // showed "RM 0.00 of RM 0.00").
    if (!system && birth != null && month.compareTo(birth) < 0 && usage == 0) {
      continue;
    }
    final limit = poolLimit(st, p, month);
    final pct = limit > 0
        ? (usage / limit * 100 > 100 ? 100 : usage / limit * 100)
        : 0;
    final isOver = limit > 0 && usage > limit;
    final ownLimit =
        !system &&
        p['monthlyLimits'] is Map &&
        (p['monthlyLimits'] as Map)[month] != null;
    if (isOver && !system) anyOver = true;
    final lead = system
        ? '${tr('From your debt minimums')} · '
        : ownLimit
        ? '${tr('Base {a}', {'a': _rm(finiteOr0(p['limit']))})} · '
        : '';
    final figure = limit > 0
        ? tr('{a} of {b}', {'a': _rm(usage), 'b': _rm(limit)}) +
              (isOver
                  ? ' (${tr('over by {a}', {'a': _rm(usage - limit)})})'
                  : '')
        : '${tr('{a} spent', {'a': _rm(usage)})} · ${tr('no limit set')}';
    rows.add(
      PoolRowView(
        id: id,
        name: system ? 'Debt' : jsString(p['name']),
        tags: [
          if (ownLimit) 'override',
          if (!system && jsTruthy(p['rollover'])) 'rollover',
        ],
        meta: '$lead$figure',
        fill: double.parse(jsToFixed(pct.toDouble(), 1)) / 100,
        over: isOver && !system,
        color: jsString(p['color']),
        active: system ? null : jsTruthy(p['active']),
        system: system,
      ),
    );
  }
  return PoolsCardView(
    rows: rows,
    note: isPast
        ? tr(
            'Showing {m} — a finished month. Use the arrows above to come back to {now}.',
            {'m': _monthLabel(month), 'now': _monthLabel(current)},
          )
        : null,
    templates: userPools(st).isEmpty,
    over: !isPast && anyOver,
  );
}

// ------------------------------------------------------------ the form

/// The paywall's reason when Free can't add another pool, else null.
String? poolAddGate(Json st, {required bool pro}) =>
    pro || userPools(st).isEmpty
    ? null
    : tr('Multi-pool budgeting is a Pro feature.');

String get kRolloverGate =>
    tr('Rollover is a Pro feature — carry unspent budget into the next month.');
String get kOverrideGate => tr('Per-month limit overrides are a Pro feature.');

/// The pool form as typed. [override] is the limit for this calendar month
/// only (the web keeps it to today's month even while browsing another).
class PoolDraft {
  PoolDraft({
    this.name = '',
    this.limit = '',
    this.color = '#E07A5F',
    this.rollover = false,
    this.override = '',
  });

  factory PoolDraft.of(Json p, String month) {
    final own = p['monthlyLimits'] is Map
        ? (p['monthlyLimits'] as Map)[month]
        : null;
    return PoolDraft(
      name: jsString(p['name']),
      limit: p['limit'] == null ? '' : jsNumStr(finiteOr0(p['limit'])),
      color: kPoolColors.contains(p['color'])
          ? p['color'] as String
          : kPoolColors.first,
      rollover: jsTruthy(p['rollover']),
      override: own == null ? '' : jsNumStr(finiteOr0(own)),
    );
  }

  String name;
  String limit;
  String color;
  bool rollover;
  String override;

  /// "More" opens by itself when it holds something set.
  bool get moreOpen => rollover || override.trim().isNotEmpty;
}

String get _tooLarge => tr('That’s too large. Up to 100,000,000.');

/// Field → what's wrong; empty when the draft can be saved.
Map<String, String> poolDraftErrors(Json st, PoolDraft f, {String? editId}) {
  final e = <String, String>{};
  final name = f.name.trim();
  if (name.isEmpty) {
    e['name'] = tr('Enter a name.');
  } else {
    final dup = poolsOf(st)
        .where(
          (p) =>
              p['id'] != editId &&
              p['name'] is String &&
              (p['name'] as String).trim().toLowerCase() == name.toLowerCase(),
        )
        .firstOrNull;
    if (dup != null) {
      e['name'] = tr('A pool named "{name}" already exists.', {
        'name': jsString(dup['name']),
      });
    }
  }
  final limit = jsNumber(f.limit.trim());
  if (f.limit.trim().isEmpty || !limit.isFinite || limit <= 0) {
    e['limit'] = tr('Enter a limit above 0.');
  } else if (limit > kMaxAmount) {
    e['limit'] = _tooLarge;
  }
  final ov = f.override.trim();
  if (ov.isNotEmpty) {
    final v = jsNumber(ov);
    // The web ignored a 0 here and kept the old figure.
    if (!v.isFinite || v <= 0) {
      e['override'] = tr('Enter a limit above 0, or leave it empty.');
    } else if (v > kMaxAmount) {
      e['override'] = _tooLarge;
    }
  }
  return e;
}

sealed class PoolSave {
  const PoolSave();
}

class PoolSaved extends PoolSave {
  const PoolSaved(this.id);
  final String id;
}

class PoolRefused extends PoolSave {
  const PoolRefused(this.errors);
  final Map<String, String> errors;
}

class PoolGated extends PoolSave {
  const PoolGated(this.reason);
  final String reason;
}

/// The #form-budget-pool submit. [month] is today's month (the override's);
/// [createdAt] is Date.now() (tests pin it).
PoolSave savePool(
  Json st,
  PoolDraft f,
  String Function() uid, {
  String? editId,
  required bool pro,
  required String month,
  int? createdAt,
}) {
  final existing = editId == null
      ? null
      : poolsOf(st).where((p) => p['id'] == editId).firstOrNull;
  if (editId != null && (existing == null || _isSystem(existing))) {
    return const PoolRefused({});
  }
  final errors = poolDraftErrors(st, f, editId: editId);
  if (errors.isNotEmpty) return PoolRefused(errors);
  if (existing == null) {
    final gate = poolAddGate(st, pro: pro);
    if (gate != null) return PoolGated(gate);
  }
  // Rollover and a month's own limit are Pro to switch on; a pool that got
  // them on a trial stays editable after it.
  final hadRollover = existing != null && jsTruthy(existing['rollover']);
  final hadOwn = existing != null && existing['monthlyLimits'] is Map
      ? (existing['monthlyLimits'] as Map)[month]
      : null;
  final ov = f.override.trim();
  final newOwn =
      ov.isNotEmpty && (hadOwn == null || jsNumber(ov) != finiteOr0(hadOwn));
  if (f.rollover && !hadRollover && !pro) return PoolGated(kRolloverGate);
  if (newOwn && !pro) return PoolGated(kOverrideGate);

  final name = f.name.trim();
  final limit = jsonNum(jsNumber(f.limit.trim()));
  final color = kPoolColors.contains(f.color) ? f.color : kPoolColors.first;
  final Json pool;
  if (existing != null) {
    pool = existing;
    final oldName = pool['name'];
    pool['name'] = name;
    pool['limit'] = limit;
    pool['color'] = color;
    pool['rollover'] = f.rollover;
    if (oldName != name) {
      // Entries carry the pool's name too (CSV, a deleted pool's label).
      for (final e in [
        ..._list(st, 'dailyExpenses'),
        ..._list(st, 'expenses'),
      ]) {
        if (e['budgetPoolId'] == pool['id']) e['budgetPoolName'] = name;
      }
    }
  } else {
    pool = <String, Object?>{
      'id': uid(),
      'name': name,
      'limit': limit,
      'color': color,
      'active': false,
      'rollover': f.rollover,
      'monthlyLimits': <String, Object?>{},
      'createdAt': createdAt ?? DateTime.now().millisecondsSinceEpoch,
    };
    ((st['budgetPools'] ??= <Object?>[]) as List).add(pool);
  }
  if (pool['monthlyLimits'] is! Map) {
    pool['monthlyLimits'] = <String, Object?>{};
  }
  final own = pool['monthlyLimits'] as Map;
  if (ov.isNotEmpty) {
    own[month] = jsonNum(jsNumber(ov));
  } else {
    own.remove(month);
  }
  return PoolSaved(jsString(pool['id']));
}

// ------------------------------------------------------------ the row menu

class PoolDeleted {
  PoolDeleted(this.toast, this._index, this._pool);
  final String toast;
  final int _index;
  final Json _pool;

  void undo(Json st) {
    final list = st['budgetPools'] as List;
    list.insert(_index > list.length ? list.length : _index, _pool);
  }
}

/// Delete with Undo. Entries keep the pool's id and name, so they read
/// "Shopping (deleted)".
PoolDeleted? deletePool(Json st, String id) {
  final list = st['budgetPools'] as List? ?? const [];
  final i = list.indexWhere((p) => p is Map && p['id'] == id);
  if (i < 0 || (list[i] as Map)['system'] == 'debt') return null;
  final p = (list.removeAt(i) as Map).cast<String, Object?>();
  return PoolDeleted(tr('Deleted {name}', {'name': jsString(p['name'])}), i, p);
}

/// The Active switch: at most one pool is active (it's picked first for a
/// new spend or bill).
void setPoolActive(Json st, String id, bool on) {
  final target = poolsOf(st).where((p) => p['id'] == id).firstOrNull;
  if (target == null || _isSystem(target)) return;
  for (final p in poolsOf(st)) {
    p['active'] = p['id'] == id ? on : false;
  }
}

/// The pools whose limit for last month would be copied to [month]: only
/// those without one of their own this month (the web overwrote it).
List<Json> overridesToCopy(Json st, String month) {
  final last = shiftMonth(month, -1);
  return [
    for (final p in userPools(st))
      if (p['monthlyLimits'] is Map &&
          (p['monthlyLimits'] as Map)[last] != null &&
          (p['monthlyLimits'] as Map)[month] == null)
        p,
  ];
}

sealed class PoolCopy {
  const PoolCopy();
}

class PoolCopied extends PoolCopy {
  PoolCopied(this.toast, this._ids, this._month);
  final String toast;
  final List<String> _ids;
  final String _month;

  void undo(Json st) {
    for (final p in poolsOf(st)) {
      if (_ids.contains(p['id']) && p['monthlyLimits'] is Map) {
        (p['monthlyLimits'] as Map).remove(_month);
      }
    }
  }
}

class PoolCopyGated extends PoolCopy {
  const PoolCopyGated(this.reason);
  final String reason;
}

/// "Copy overrides from last month" into [month] (today's). The button
/// shows only while there's one to copy, so it always does something.
PoolCopy? copyPoolOverrides(Json st, String month, {required bool pro}) {
  final todo = overridesToCopy(st, month);
  if (todo.isEmpty) return null;
  if (!pro) return PoolCopyGated(kOverrideGate);
  final last = shiftMonth(month, -1);
  for (final p in todo) {
    final own = p['monthlyLimits'] as Map;
    own[month] = own[last];
  }
  final n = todo.length;
  return PoolCopied(
    trn(
      n,
      'Copied {n} override from last month.',
      'Copied {n} overrides from last month.',
    ),
    [for (final p in todo) jsString(p['id'])],
    month,
  );
}

// ------------------------------------------------------------ Money out

/// The line under the pool picker: what this entry would do to the pool in
/// its own month. [tone] is "red" over the limit, "yellow" from 80 %.
({String text, String? tone})? poolPreview(
  Json st,
  String poolId,
  double amount,
  String month,
) {
  if (poolId.isEmpty) return null;
  final pool = poolsOf(st).where((p) => p['id'] == poolId).firstOrNull;
  if (pool == null) return null;
  final name = jsString(pool['name']);
  final usage = poolUsage(st, poolId, month);
  final limit = poolLimit(st, pool, month);
  final projected = usage + (amount.isFinite ? amount : 0);
  if (limit <= 0) {
    return (
      text: '$name: ${_rm(projected)} (${tr('no limit set')})',
      tone: null,
    );
  }
  if (projected > limit) {
    return (
      text: tr('This will put {name} at {a} / {b} — over by {c}.', {
        'name': name,
        'a': _rm(projected),
        'b': _rm(limit),
        'c': _rm(projected - limit),
      }),
      tone: 'red',
    );
  }
  if (projected / limit >= 0.8) {
    return (
      text:
          '$name: ${tr('{a} of {b}', {'a': _rm(projected), 'b': _rm(limit)})} '
          '(${jsToFixed(projected / limit * 100, 0)}%).',
      tone: 'yellow',
    );
  }
  return (
    text:
        '$name: ${tr('{a} of {b} — {c} left.', {'a': _rm(projected), 'b': _rm(limit), 'c': _rm(limit - projected)})}',
    tone: null,
  );
}
