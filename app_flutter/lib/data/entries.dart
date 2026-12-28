// All entries (#tab-daily, renderDaily in app/script.js): every Money out
// entry, newest first, grouped by day with each day's total, the wallet
// filter and the filter box, 150 at a time; the edit dialog
// (openDailyEditDialog / #btn-daily-edit-save) and Delete with Undo
// (removeDailyEntry, deleteWithUndo). Checked against the web's own results
// in test/entries_test.dart.
//
// Where the app does better than the web (docs/flutter-progress.md):
//  - the filter box finds what search finds: several words, an amount, a
//    month ("oct", "24/10"), a pool or a card. On the web, search's "Show all
//    8 in All entries" landed on the list's own simpler filter, which often
//    found nothing;
//  - editing a spend charged to a card moves the card's balance too (the web
//    only did that on Delete, so the card drifted);
//  - an amount above 100,000,000 is refused, as in Money out.
import 'package:duitful/i18n.dart';

import '../money.dart';
import '../split/split_mine.dart' show mineFull, mineOfEntry;
import 'glance.dart' show toSen;
import 'js.dart';
import 'money_out.dart' show jsonNum, kMaxAmount;
import 'monthly.dart' show dayTitle, jsToFixed;
import 'search.dart';
import 'state.dart';
import 'wallets.dart' show activeWallets, walletById, walletsList;

/// DAILY_PAGE: rows drawn at a time.
const kEntriesPage = 150;

List<Json> _list(Json st, String k) => [
  for (final x in (st[k] is List ? st[k] as List : const []))
    if (x is Map) x.cast<String, dynamic>(),
];

double _amt(Object? v) {
  final n = jsNumber(v);
  return n.isNaN ? 0 : n;
}

String _rm(double x) => formatRm(toSen(x));

Json? _byId(Json st, String key, Object? id) {
  if (!jsTruthy(id)) return null;
  for (final x in _list(st, key)) {
    if (x['id'] == id) return x;
  }
  return null;
}

/// debtNameById.
String? _debtName(Json st, Object? id) {
  final d = _byId(st, 'debts', id);
  return d == null ? null : jsString(d['name']);
}

String _kind(Json e) => jsTruthy(e['kind']) ? jsString(e['kind']) : 'expense';

/// "USD 10 @ 4.3200" for an entry made in another currency (renderFxBadge).
String? fxBadge(Object? fx) {
  if (fx is! Map || !jsTruthy(fx['code'])) return null;
  final amount = jsToFixed(
    jsNumber(fx['amount']),
    2,
  ).replaceFirst(RegExp(r'\.00$'), '');
  return '${jsString(fx['code'])} $amount @ '
      '${jsToFixed(jsNumber(fx['rate']), 4)}';
}

/// One pill on a row: what kind of entry it is, and where.
enum PillKind { category, debt, saving, card, wallet }

class EntryPill {
  const EntryPill(this.kind, this.text);
  final PillKind kind;
  final String text;
}

class EntryRow {
  const EntryRow({
    required this.id,
    required this.pills,
    required this.note,
    required this.amount,
    required this.label,
    this.fx,
    this.saving = false,
    this.canSplit = false,
  });

  final String id;
  final List<EntryPill> pills;

  /// '' when there's none (no "—" placeholder).
  final String note;

  /// "RM 12.50".
  final String amount;

  /// For "More actions for {label}": the note, else the category.
  final String label;

  /// "USD 10 @ 4.3200", or "Your share of RM 60.00".
  final String? fx;

  /// A deposit is money kept: shown as a gain.
  final bool saving;

  /// Only plain spending can be split.
  final bool canSplit;
}

class EntryDay {
  const EntryDay(this.date, this.label, this.total, this.rows);
  final String date;

  /// "Today", "Yesterday", "Tue, 8 Dec".
  final String label;

  /// The whole day's total, even when only part of it is drawn.
  final String total;
  final List<EntryRow> rows;
}

class AllEntriesView {
  const AllEntriesView({
    required this.monthTotal,
    required this.monthCount,
    required this.walletFilter,
    required this.wallet,
    required this.days,
    this.more = '',
    this.empty,
    this.noMatch,
  });

  /// "RM 2,234.80": this month's entries of every kind.
  final String monthTotal;
  final int monthCount;

  /// (value, label) for the wallet filter, or empty with no wallets.
  final List<(String, String)> walletFilter;

  /// The wallet filter as it applies ('' after a wallet went away).
  final String wallet;
  final List<EntryDay> days;

  /// "Show 10 more (10 older)", or ''.
  final String more;

  /// No entries at all: the empty state.
  final bool? empty;

  /// "No entries from this wallet yet." or the filter's no-match line.
  final String? noMatch;
}

/// The page for [query] and [wallet] ('' all, 'none' no wallet, or an id),
/// [limit] rows drawn.
AllEntriesView allEntriesView(
  Json st,
  DateTime now, {
  String query = '',
  String wallet = '',
  int limit = kEntriesPage,
}) {
  final all = _list(st, 'dailyExpenses');
  final month = monthIso(now);
  final inMonth = all.where((e) => monthOf(e['date']) == month).toList();
  final monthTotal = _rm(inMonth.fold(0.0, (s, e) => s + _amt(e['amount'])));

  final wallets = walletsList(st);
  final filter = [
    if (wallets.isNotEmpty) ...[
      ('', tr('All wallets')),
      ('none', tr('No wallet')),
      for (final w in wallets) (jsString(w['id']), jsString(w['name'])),
    ],
  ];
  var w = wallets.isEmpty ? '' : wallet;
  if (w.isNotEmpty && w != 'none' && walletById(st, w) == null) w = '';

  if (all.isEmpty) {
    return AllEntriesView(
      monthTotal: monthTotal,
      monthCount: inMonth.length,
      walletFilter: filter,
      wallet: w,
      days: const [],
      empty: true,
    );
  }

  final sorted = stableSorted(all, byNewest);
  bool walletMatch(Json e) {
    if (w.isEmpty) return true;
    if (w == 'none') {
      return !jsTruthy(e['walletId']) || walletById(st, e['walletId']) == null;
    }
    return e['walletId'] == w;
  }

  final words = searchWords(query);
  final names = EntryWords(st);
  final shownAll = [
    for (final e in sorted)
      if (walletMatch(e) && (words.isEmpty || names.matches(e, words))) e,
  ];
  if (shownAll.isEmpty) {
    return AllEntriesView(
      monthTotal: monthTotal,
      monthCount: inMonth.length,
      walletFilter: filter,
      wallet: w,
      days: const [],
      noMatch: words.isEmpty
          ? tr('No entries from this wallet yet.')
          : tr('No matches for “{q}”.', {'q': query.trim()}),
    );
  }

  final dayAll = <String, double>{};
  for (final e in shownAll) {
    final d = jsString(e['date'] ?? '');
    dayAll[d] = (dayAll[d] ?? 0) + _amt(e['amount']);
  }
  final groups = <String, List<EntryRow>>{};
  for (final e in shownAll.take(limit)) {
    groups.putIfAbsent(jsString(e['date'] ?? ''), () => []).add(_row(st, e));
  }
  final rest =
      shownAll.length - (limit < shownAll.length ? limit : shownAll.length);
  return AllEntriesView(
    monthTotal: monthTotal,
    monthCount: inMonth.length,
    walletFilter: filter,
    wallet: w,
    days: [
      for (final MapEntry(key: date, value: rows) in groups.entries)
        EntryDay(date, dayTitle(date, now), _rm(dayAll[date] ?? 0), rows),
    ],
    more: rest > 0
        ? '${tr('Show {n} more', {'n': rest < kEntriesPage ? rest : kEntriesPage})}'
              ' (${tr('{n} older', {'n': rest})})'
        : '',
  );
}

EntryRow _row(Json st, Json e) {
  final kind = _kind(e);
  final pills = <EntryPill>[];
  if (e['kind'] == 'debt') {
    final name = _or([_debtName(st, e['debtId']), e['debtName']], 'debt');
    pills.add(EntryPill(PillKind.debt, '↓ $name'));
  } else if (e['kind'] == 'saving') {
    final goal = _byId(st, 'savings', e['savingId']);
    final name = goal != null
        ? jsString(goal['name'])
        : _or([e['savingName']], 'savings');
    pills.add(EntryPill(PillKind.saving, '↑ $name'));
  } else {
    pills.add(EntryPill(PillKind.category, _or([e['category']], 'Others')));
    if (jsTruthy(e['cardDebtId'])) {
      final name = _or([
        _debtName(st, e['cardDebtId']),
        e['cardDebtName'],
      ], 'card');
      pills.add(EntryPill(PillKind.card, '◈ $name'));
    }
  }
  final wallet = walletById(st, e['walletId']);
  if (wallet != null) {
    pills.add(EntryPill(PillKind.wallet, jsString(wallet['name'])));
  }
  final note = jsTruthy(e['note']) ? jsString(e['note']) : '';
  return EntryRow(
    id: jsString(e['id']),
    pills: pills,
    note: note,
    amount: _rm(_amt(e['amount'])),
    label: _or([e['note'], e['category']], 'entry'),
    fx: switch ([
      ?fxBadge(e['fx']),
      if (mineFull(st, e) case final full?)
        tr('Your share of {a}', {'a': _rm(full)}),
    ]) {
      final l when l.isNotEmpty => l.join(' · '),
      _ => null,
    },
    saving: e['kind'] == 'saving',
    canSplit: kind == 'expense',
  );
}

String _or(List<Object?> xs, String fallback) {
  for (final x in xs) {
    if (jsTruthy(x)) return jsString(x);
  }
  return fallback;
}

// ------------------------------------------------------------------- edit

/// What the edit sheet starts with, and what it was given.
class EntryEditForm {
  const EntryEditForm({
    required this.amount,
    required this.date,
    required this.category,
    required this.note,
    required this.wallet,
  });

  factory EntryEditForm.of(Json st, Json e, DateTime now) => EntryEditForm(
    amount: e['amount'] == null ? '' : jsToFixed(jsNumber(e['amount']), 2),
    date: jsTruthy(e['date']) ? jsString(e['date']) : dayIso(now),
    category: jsTruthy(e['category']) ? jsString(e['category']) : '',
    note: jsTruthy(e['note']) ? jsString(e['note']) : '',
    wallet: walletById(st, e['walletId']) != null
        ? jsString(e['walletId'])
        : '',
  );

  final String amount;
  final String date;
  final String category;
  final String note;
  final String wallet;

  EntryEditForm copyWith({
    String? amount,
    String? date,
    String? category,
    String? note,
    String? wallet,
  }) => EntryEditForm(
    amount: amount ?? this.amount,
    date: date ?? this.date,
    category: category ?? this.category,
    note: note ?? this.note,
    wallet: wallet ?? this.wallet,
  );
}

/// The entry with [id], or null.
Json? entryById(Json st, String id) => _byId(st, 'dailyExpenses', id);

/// "Spending entry", "Debt payment", "Savings deposit".
String entryKindLabel(Json e) => switch (_kind(e)) {
  'expense' => tr('Spending entry'),
  'debt' => tr('Debt payment'),
  'saving' => tr('Savings deposit'),
  _ => 'Entry',
};

/// The category field is for plain spending; a payment or a deposit takes
/// its name from its debt or goal.
bool entryHasCategory(Json e) => _kind(e) == 'expense';

/// The wallet field shows once there's a wallet (an archived one counts).
bool entryShowsWallet(Json st) => walletsList(st).isNotEmpty;

/// walletOptions: "No wallet", the active wallets, and the entry's own
/// wallet if it was archived since.
List<(String, String)> entryWalletChoices(Json st, String selected) {
  final list = [...activeWallets(st)];
  final cur = walletById(st, selected);
  if (cur != null && cur['archived'] == true) list.add(cur);
  return [
    ('', tr('No wallet')),
    for (final w in list) (jsString(w['id']), jsString(w['name'])),
  ];
}

/// "Originally USD 10.00 @ rate 4.3200 on 2026-12-07. …" for an entry made
/// in another currency, else null. Saving keeps the original as it was.
String? entryFxHint(Json e) {
  final fx = e['fx'];
  if (fx is! Map || !jsTruthy(fx['code'])) return null;
  final at = fx['fetched_at'];
  final date = at is String && at.isNotEmpty
      ? (at.length > 10 ? at.substring(0, 10) : at)
      : tr('entry day');
  return tr(
    'Originally {orig} @ rate {rate} on {date}. Editing the amount overrides '
    'the converted value but does not change the original.',
    {
      'orig': '${fx['code']} ${jsToFixed(jsNumber(fx['amount']), 2)}',
      'rate': jsToFixed(jsNumber(fx['rate']), 4),
      'date': date,
    },
  );
}

/// A refused save: which field, and why.
class EntryEditRefused {
  const EntryEditRefused(this.field, this.message);

  /// 'amount' or 'date'.
  final String field;
  final String message;
}

/// Save the edit sheet: the entry's amount, date, category (spending only),
/// note and wallet; a debt, goal or card it moved moves by the difference.
/// Null once saved.
EntryEditRefused? saveEntryEdit(Json st, String id, EntryEditForm f) {
  final e = entryById(st, id);
  if (e == null) return EntryEditRefused('amount', tr('That entry is gone.'));
  final amount = jsNumber(f.amount);
  // Your share of a bill the others paid all of is nothing, and stays so.
  final none = amount == 0 && mineOfEntry(st, id) != null;
  if (!amount.isFinite || (amount <= 0 && !none)) {
    return EntryEditRefused('amount', tr('Amount must be a positive number.'));
  }
  if (amount > kMaxAmount) {
    return EntryEditRefused(
      'amount',
      tr('That’s too large. Up to 100,000,000.'),
    );
  }
  if (f.date.isEmpty) {
    return EntryEditRefused('date', tr('Date is required.'));
  }
  final kind = _kind(e);
  final delta = amount - _amt(e['amount']);
  if (kind == 'debt' && jsTruthy(e['debtId'])) {
    final d = _byId(st, 'debts', e['debtId']);
    if (d != null) {
      final left = _amt(d['balance']) - delta;
      d['balance'] = jsonNum(left > 0 ? left : 0);
    }
  }
  if (kind == 'saving' && jsTruthy(e['savingId'])) {
    final g = _byId(st, 'savings', e['savingId']);
    if (g != null) {
      final cur = _amt(g['current']) + delta;
      g['current'] = jsonNum(cur > 0 ? cur : 0);
    }
  }
  // The web left the card where it was; Delete then took off the new
  // amount, not the one that was charged.
  if (kind == 'expense' && jsTruthy(e['cardDebtId'])) {
    final card = _byId(st, 'debts', e['cardDebtId']);
    if (card != null) {
      final bal = _amt(card['balance']) + delta;
      card['balance'] = jsonNum(bal > 0 ? bal : 0);
    }
  }
  e['amount'] = jsonNum(amount);
  e['date'] = f.date;
  if (kind == 'expense') e['category'] = f.category.trim();
  e['note'] = f.note.trim();
  if (entryShowsWallet(st)) {
    if (f.wallet.isNotEmpty && walletById(st, f.wallet) != null) {
      e['walletId'] = f.wallet;
    } else {
      e.remove('walletId');
    }
  }
  return null;
}

// ----------------------------------------------------------------- delete

/// A deleted entry: the toast, and Undo putting it back. The web put the
/// whole vault back as it was before the delete, so anything changed while
/// its toast showed was lost too; Undo here puts back only what the delete
/// took: the entry where it was, its debt, goal or card, and its tax claim
/// and kept receipt.
class EntryDeleted {
  EntryDeleted._(
    this.toast,
    this._index,
    this._entry,
    this._moves,
    this._taxed,
  );

  /// "Deleted RM 12.50".
  final String toast;
  final int _index;
  final Json _entry;

  /// (record, field, before, after) for each balance the delete moved.
  final List<(Map, String, num, num)> _moves;

  /// (tax list, index, row) for each claim or scan it took.
  final List<(List, int, Object?)> _taxed;

  bool _undone = false;

  void undo(Json st) {
    if (_undone) return;
    _undone = true;
    if (st['dailyExpenses'] is! List) st['dailyExpenses'] = <Object?>[];
    final list = st['dailyExpenses'] as List;
    if (!list.any((x) => x is Map && x['id'] == _entry['id'])) {
      list.insert(_index.clamp(0, list.length), _entry);
    }
    for (final (rec, field, before, after) in _moves) {
      final now = rec[field];
      if (now == after) {
        rec[field] = before;
      } else {
        // Changed since: undo only the delete's own step.
        final back = jsRound((_amt(now) + before - after) * 100) / 100;
        rec[field] = jsonNum(back > 0 ? back.toDouble() : 0);
      }
    }
    for (final (l, i, row) in _taxed.reversed) {
      l.insert(i.clamp(0, l.length), row);
    }
  }
}

/// removeDailyEntry: takes the entry out and reverses what adding it did to
/// a debt, a goal or a card; a tax claim or a kept receipt scan for it goes
/// too. Null when there's no such entry.
EntryDeleted? deleteEntry(Json st, String id) {
  final list = st['dailyExpenses'];
  if (list is! List) return null;
  final index = list.indexWhere((x) => x is Map && x['id'] == id);
  if (index < 0) return null;
  final e = (list[index] as Map).cast<String, dynamic>();
  final amount = _amt(e['amount']);
  // The card was charged the whole bill, not only your share.
  final charged = mineFull(st, e) ?? amount;
  final moves = <(Map, String, num, num)>[];
  void move(Map? rec, String field, double to) {
    if (rec == null) return;
    final before = rec[field];
    final after = jsonNum(to > 0 ? to : 0);
    rec[field] = after;
    moves.add((rec, field, before is num ? before : _amt(before), after));
  }

  if (e['kind'] == 'debt' && jsTruthy(e['debtId'])) {
    final d = _byId(st, 'debts', e['debtId']);
    move(d, 'balance', _amt(d?['balance']) + amount);
  }
  if (e['kind'] == 'saving' && jsTruthy(e['savingId'])) {
    final g = _byId(st, 'savings', e['savingId']);
    move(g, 'current', _amt(g?['current']) - amount);
  }
  if (e['kind'] == 'expense' && jsTruthy(e['cardDebtId'])) {
    final card = _byId(st, 'debts', e['cardDebtId']);
    move(card, 'balance', _amt(card?['balance']) - charged);
  }
  list.removeAt(index);
  final taxed = <(List, int, Object?)>[];
  final tax = st['tax'];
  if (tax is Map) {
    // taxForgetScan / taxOnEntryRemoved: the receipt photos themselves
    // live with the tax part.
    for (final (key, field) in [('scans', 'e'), ('claims', 'entryId')]) {
      final l = tax[key];
      if (l is! List) continue;
      for (var i = 0; i < l.length; i++) {
        final x = l[i];
        if (x is Map && x[field] == id) {
          taxed.add((l, i, x));
          l.removeAt(i);
          i--;
        }
      }
    }
  }
  return EntryDeleted._(
    tr('Deleted {name}', {'name': _rm(amount)}),
    index,
    e,
    moves,
    taxed,
  );
}
