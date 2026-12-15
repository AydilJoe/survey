// The Money out sheet's data side (#form-daily in app/index.html): what it
// offers and what Save writes. Ported from the submit handler in
// app/script.js, with updateDailyTargetSelect, renderRecentChips,
// updateCategoryDatalist, the pool suggestion in attachPoolDropdownToForm
// and the wallet picker in app/wallets.js. Checked against the web app by
// test/money_out_test.dart (tool/web_money_out_golden.mjs).
import 'package:duitful/i18n.dart';

import '../money.dart';
import 'glance.dart' show toSen;
import 'js.dart';
import 'state.dart';

/// MAX_AMOUNT in script.js.
double kMaxAmount = 100000000;

/// The three kinds Money out saves: Spend, Pay debt, To savings.
enum MoneyOutType {
  expense('Save spend'),
  debt('Record payment'),
  saving('Save deposit');

  const MoneyOutType(this._submitLabel);

  /// #daily-submit-btn for this kind.
  final String _submitLabel;
  String get submitLabel => tr(_submitLabel);
}

/// One choice in a picker: what is stored, and what the person reads.
class Choice {
  const Choice(this.value, this.text);
  final String value;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is Choice && other.value == value && other.text == text;
  @override
  int get hashCode => Object.hash(value, text);
  @override
  String toString() => 'Choice($value, $text)';
}

/// The form as filled in. Text fields hold what was typed.
class MoneyOutForm {
  const MoneyOutForm({
    required this.type,
    required this.amount,
    required this.date,
    this.target = '',
    this.category = '',
    this.card = '',
    this.wallet = '',
    this.pool = '',
    this.note = '',
  });

  final MoneyOutType type;
  final String amount;
  final String date;

  /// `debt:<id>` or `saving:<id>`.
  final String target;
  final String category;

  /// "Paid with": a card's debt id, or "" for cash / debit.
  final String card;
  final String wallet;
  final String pool;
  final String note;
}

/// What Save did.
sealed class MoneyOutResult {
  const MoneyOutResult();
}

/// Nothing saved: the amount isn't a usable figure.
class MoneyOutRefused extends MoneyOutResult {
  const MoneyOutRefused();
}

/// Nothing saved: there is no debt / goal to pay into (needFirst).
class MoneyOutNeedFirst extends MoneyOutResult {
  const MoneyOutNeedFirst(this.type);
  final MoneyOutType type;

  /// "No debts yet." / "No savings goals yet."
  String get message => type == MoneyOutType.debt
      ? tr('No debts yet.')
      : tr('No savings goals yet.');

  /// "Add a debt" / "Add a goal".
  String get actionLabel =>
      type == MoneyOutType.debt ? tr('Add a debt') : tr('Add a goal');
}

/// Saved: the new entry and the toast that says so.
class MoneyOutSaved extends MoneyOutResult {
  const MoneyOutSaved(this.entry, this.type);
  final Json entry;
  final MoneyOutType type;

  double get amount => (entry['amount'] as num).toDouble();

  /// "Spending added · RM 12.50", "Payment recorded · …", "Savings added · …".
  String get toast {
    final label = formatRm(toSen(amount));
    return switch (type) {
      MoneyOutType.debt => '${tr('Payment recorded')} · $label',
      MoneyOutType.saving => '${tr('Savings added')} · $label',
      MoneyOutType.expense => '${tr('Spending added')} · $label',
    };
  }
}

List<Json> _list(Json st, String key) => [
  for (final x in (st[key] is List ? st[key] as List : const []))
    if (x is Map) x.cast<String, dynamic>(),
];

String _name(Json x) => jsString(x['name']);

String _withBalance(Json d) =>
    '${_name(d)} · ${formatRm(toSen(numOf(d['balance'])))}';

/// addEntryFresh: nothing at all in the vault yet.
bool moneyOutFresh(Json st) =>
    _list(st, 'income').isEmpty &&
    _list(st, 'expenses').isEmpty &&
    _list(st, 'dailyExpenses').isEmpty &&
    _list(st, 'debts').isEmpty &&
    _list(st, 'savings').isEmpty;

/// The sheet's title.
String moneyOutTitle(Json st) =>
    moneyOutFresh(st) ? tr('Log your first spend') : tr('Money out');

/// "Paid with": cash / debit, then every debt that can be charged (not a
/// pay-later plan), with what it owes now.
List<Choice> moneyOutCards(Json st) => [
  Choice('', tr('Cash / debit')),
  for (final d in _list(st, 'debts'))
    if (d['kind'] != 'installment') Choice(jsString(d['id']), _withBalance(d)),
];

/// The field shows only for a spend, and only with a debt to charge.
bool moneyOutShowsCards(Json st, MoneyOutType type) =>
    type == MoneyOutType.expense && _list(st, 'debts').isNotEmpty;

/// "Pay which debt" / "Save to which goal". Empty: "Add a … first →".
List<Choice> moneyOutTargets(Json st, MoneyOutType type) {
  switch (type) {
    case MoneyOutType.expense:
      return [Choice('expense', tr('Others / general'))];
    case MoneyOutType.debt:
      final debts = _list(st, 'debts');
      if (debts.isEmpty) return [Choice('', tr('Add a debt first →'))];
      return [
        for (final d in debts)
          Choice('debt:${jsString(d['id'])}', _withBalance(d)),
      ];
    case MoneyOutType.saving:
      final goals = _list(st, 'savings');
      if (goals.isEmpty) return [Choice('', tr('Add a goal first →'))];
      return [
        for (final g in goals) Choice('saving:${jsString(g['id'])}', _name(g)),
      ];
  }
}

/// The label over the target picker.
String moneyOutTargetLabel(MoneyOutType type) => switch (type) {
  MoneyOutType.debt => tr('Pay which debt'),
  MoneyOutType.saving => tr('Save to which goal'),
  MoneyOutType.expense => 'Target',
};

/// setDailyType: switching to Pay debt / To savings opens the details unless
/// there is exactly one debt / goal (then it is picked and obvious).
bool moneyOutOpensDetails(Json st, MoneyOutType type) {
  if (type == MoneyOutType.expense) return false;
  final n = _list(st, type == MoneyOutType.debt ? 'debts' : 'savings').length;
  return n != 1;
}

/// updateCategoryDatalist: every category a spend has used, sorted.
List<String> moneyOutCategories(Json st) {
  final seen = <String>{};
  for (final e in _list(st, 'dailyExpenses')) {
    if (e['kind'] != 'expense' || !jsTruthy(e['category'])) continue;
    seen.add(jsString(e['category']));
  }
  return seen.toList()..sort();
}

/// The ready-made categories every spend sheet offers (the web's
/// scanAllCategories built-ins). Stored in English, like every category.
const kCategoryPresets = [
  'Food', 'Groceries', 'Transport', 'Fuel', 'Bills', //
  'Shopping', 'Health', 'Books', 'Entertainment', 'Others',
];

/// The quick picks under a category box: the person's own categories, most
/// used first, then the presets they don't have yet (case ignored).
List<String> categoryPicks(Json st) {
  final count = <String, int>{};
  for (final e in _list(st, 'dailyExpenses')) {
    if (e['kind'] != 'expense' || !jsTruthy(e['category'])) continue;
    final c = jsString(e['category']).trim();
    if (c.isNotEmpty) count[c] = (count[c] ?? 0) + 1;
  }
  final own = count.keys.toList()
    ..sort((a, b) {
      final d = count[b]! - count[a]!;
      return d != 0 ? d : a.compareTo(b);
    });
  final have = {for (final c in own) c.toLowerCase()};
  return [
    ...own,
    for (final p in kCategoryPresets)
      if (!have.contains(p.toLowerCase())) p,
  ];
}

/// The user's own pools (never the system Debt pool), after "(none)".
List<Choice> moneyOutPools(Json st) => [
  const Choice('', '(none)'),
  for (final p in _list(st, 'budgetPools'))
    if (p['system'] != 'debt') Choice(jsString(p['id']), _name(p)),
];

/// The pool field shows for a spend while the user has a pool.
bool moneyOutShowsPools(Json st, MoneyOutType type) =>
    type == MoneyOutType.expense && moneyOutPools(st).length > 1;

/// autoSuggest: the pool named like the category, else the active pool,
/// else none. Used until the person picks a pool themselves.
String moneyOutSuggestPool(Json st, String category) {
  final pools = _list(st, 'budgetPools');
  final want = category.trim().toLowerCase();
  if (category.isNotEmpty && want.isNotEmpty) {
    for (final p in pools) {
      if (p['name'] is String &&
          (p['name'] as String).trim().toLowerCase() == want) {
        if (p['system'] != 'debt') return jsString(p['id']);
        break;
      }
    }
  }
  for (final p in pools) {
    if (jsTruthy(p['active']) && p['system'] != 'debt') {
      return jsString(p['id']);
    }
  }
  return '';
}

List<Json> _activeWallets(Json st) => [
  for (final w in _list(st, 'wallets'))
    if (!jsTruthy(w['archived'])) w,
];

Json? _walletById(Json st, String id) {
  if (id.isEmpty) return null;
  for (final w in _list(st, 'wallets')) {
    if (w['id'] == id) return w;
  }
  return null;
}

/// The wallet field shows while there is an active wallet.
bool moneyOutShowsWallets(Json st) => _activeWallets(st).isNotEmpty;

/// walletOptions: "No wallet", then the active wallets (and [selected] if it
/// is archived).
List<Choice> moneyOutWallets(Json st, [String selected = '']) {
  final list = _activeWallets(st);
  final cur = _walletById(st, selected);
  if (cur != null && jsTruthy(cur['archived'])) list.add(cur);
  return [
    Choice('', tr('No wallet')),
    for (final w in list) Choice(jsString(w['id']), _name(w)),
  ];
}

/// The wallet a fresh sheet starts on: the last one used, if it is active.
String moneyOutDefaultWallet(Json st) {
  final last = jsString(st['walletLast'] ?? '');
  final w = _walletById(st, last);
  return w != null && !jsTruthy(w['archived']) ? last : '';
}

/// "More details · Maybank": a default wallet is never invisible.
String moneyOutMoreLabel(
  Json st, {
  required bool open,
  required String wallet,
}) {
  if (open) return tr('Hide details');
  final w = _walletById(st, wallet);
  return w != null ? '${tr('More details')} · ${_name(w)}' : tr('More details');
}

/// One recent-spend chip: tap to fill amount, category and note.
class RecentChip {
  const RecentChip({
    required this.amount,
    required this.category,
    required this.note,
    required this.count,
  });

  /// The median amount, as toFixed(2) writes it.
  final String amount;
  final String category;
  final String note;
  final int count;

  String get label => note.isNotEmpty ? note : category;

  /// "Used {n} time(s) recently".
  String get title =>
      trn(count, 'Used {n} time recently', 'Used {n} times recently');

  /// "RM 13.00".
  String get shown => formatRm(toSen(double.parse(amount)));

  /// What goes in the amount box: "13", "22.50".
  String get fill =>
      amount.endsWith('.00') ? amount.substring(0, amount.length - 3) : amount;
}

/// toFixed(2): the nearer of the two, the larger (in size) on an exact tie.
/// toStringAsFixed rounds the exact binary value too; the two can only part
/// on an exact tie, which needs x to be an odd number of eighths (0.125,
/// 0.375, …): multiplying by 8 is exact in binary, so that test is exact.
String jsToFixed2(double x) {
  final k = x * 8;
  if (k.isFinite && k == k.truncateToDouble() && k.abs().toInt().isOdd) {
    final up = ((x.abs() * 100).floor() + 1) / 100;
    return (x < 0 ? -up : up).toStringAsFixed(2);
  }
  return x.toStringAsFixed(2);
}

/// When a spend happened for the chips: its createdAt, else its date (UTC
/// midnight, as new Date("YYYY-MM-DD") reads it). Null for a date that
/// can't be read (NaN in the web app: never recent).
int? _when(Json e) {
  final c = e['createdAt'];
  if (c is num && c != 0 && !c.isNaN) return c.toInt();
  final d = e['date'];
  if (d is String && d.isNotEmpty) {
    final p = DateTime.tryParse(d.length == 10 ? '${d}T00:00:00Z' : d);
    return p?.millisecondsSinceEpoch;
  }
  return 0;
}

/// renderRecentChips: the 3 most-used (category, note) spends of the last
/// 30 days, most used first, then most recent, each at its median amount.
List<RecentChip> moneyOutRecentChips(Json st, int nowMs) {
  final cutoff = nowMs - 30 * 24 * 60 * 60 * 1000;
  final slots =
      <
        String,
        ({
          String category,
          String note,
          List<double> amounts,
          int count,
          int last,
        })
      >{};
  for (final e in _list(st, 'dailyExpenses')) {
    if (e['kind'] != 'expense') continue;
    final at = _when(e);
    if (at == null || at < cutoff) continue;
    final note = jsString(e['note'] ?? '').trim();
    final cat = jsTruthy(e['category']) ? jsString(e['category']) : '';
    final key = '$cat|${note.toLowerCase()}';
    final s = slots[key];
    final amounts = [...?s?.amounts, finiteOr0(e['amount'])];
    slots[key] = (
      category: s?.category ?? (cat.isEmpty ? 'Others' : cat),
      note: s?.note ?? note,
      amounts: amounts,
      count: (s?.count ?? 0) + 1,
      last: s == null || at > s.last ? at : s.last,
    );
  }
  final ranked = stableSorted(slots.values.toList(), (a, b) {
    final byCount = b.count - a.count;
    return byCount != 0 ? byCount : (b.last - a.last).sign;
  });
  double median(List<double> xs) {
    final a = [...xs]..sort();
    final mid = a.length ~/ 2;
    return a.length.isOdd ? a[mid] : (a[mid - 1] + a[mid]) / 2;
  }

  return [
    for (final s in ranked.take(3))
      RecentChip(
        amount: jsToFixed2(median(s.amounts)),
        category: s.category,
        note: s.note,
        count: s.count,
      ),
  ];
}

/// The Save button: writes one dailyExpenses entry like the web app, and
/// moves the debt, goal or card it names. [id] and [createdAt] come from the
/// caller so tests can pin them.
MoneyOutResult addMoneyOut(
  Json st,
  MoneyOutForm f, {
  required String id,
  required int createdAt,
  required String today,
}) {
  final amount = jsNumber(f.amount.trim());
  if (!amount.isFinite || amount <= 0 || amount > kMaxAmount) {
    return const MoneyOutRefused();
  }
  final date = f.date.isEmpty ? today : f.date;
  final note = f.note.trim();
  final Json entry;

  switch (f.type) {
    case MoneyOutType.debt:
      if (!f.target.startsWith('debt:')) {
        return const MoneyOutNeedFirst(MoneyOutType.debt);
      }
      final debtId = f.target.substring('debt:'.length);
      final debt = _list(
        st,
        'debts',
      ).where((d) => d['id'] == debtId).firstOrNull;
      if (debt == null) return const MoneyOutRefused();
      final balance = jsNumber(debt['balance']);
      final applied = amount < balance ? amount : balance;
      final left = balance - applied;
      debt['balance'] = jsonNum(left > 0 ? left : 0);
      entry = {
        'id': id,
        'createdAt': createdAt,
        'kind': 'debt',
        'date': date,
        'amount': jsonNum(amount),
        'debtId': debt['id'],
        'debtName': debt['name'],
        'note': note,
      };
      // Debt payments always go to the system Debt pool.
      for (final p in _list(st, 'budgetPools')) {
        if (p['system'] == 'debt') {
          entry['budgetPoolId'] = p['id'];
          entry['budgetPoolName'] = p['name'];
          break;
        }
      }
    case MoneyOutType.saving:
      if (!f.target.startsWith('saving:')) {
        return const MoneyOutNeedFirst(MoneyOutType.saving);
      }
      final goalId = f.target.substring('saving:'.length);
      final goal = _list(
        st,
        'savings',
      ).where((g) => g['id'] == goalId).firstOrNull;
      if (goal == null) return const MoneyOutRefused();
      final cur = finiteOr0(goal['current']) + amount;
      goal['current'] = jsonNum(cur > 0 ? cur : 0);
      entry = {
        'id': id,
        'createdAt': createdAt,
        'kind': 'saving',
        'date': date,
        'amount': jsonNum(amount),
        'savingId': goal['id'],
        'savingName': goal['name'],
        'note': note,
      };
    case MoneyOutType.expense:
      final category = f.category.trim().isEmpty ? 'Others' : f.category.trim();
      entry = {
        'id': id,
        'createdAt': createdAt,
        'kind': 'expense',
        'date': date,
        'amount': jsonNum(amount),
        'category': category,
        'note': note,
      };
      final cardId = f.card.trim();
      if (cardId.isNotEmpty) {
        final card = _list(
          st,
          'debts',
        ).where((d) => d['id'] == cardId).firstOrNull;
        if (card != null) {
          card['balance'] = jsonNum(finiteOr0(card['balance']) + amount);
          entry['cardDebtId'] = card['id'];
          entry['cardDebtName'] = card['name'];
        }
      }
      if (f.pool.isNotEmpty) {
        for (final p in _list(st, 'budgetPools')) {
          if (p['id'] == f.pool) {
            if (p['system'] != 'debt') {
              entry['budgetPoolId'] = p['id'];
              entry['budgetPoolName'] = p['name'];
            }
            break;
          }
        }
      }
  }

  walletTagEntry(st, entry, f.wallet);

  final list = st['dailyExpenses'];
  if (list is List) {
    list.add(entry);
  } else {
    st['dailyExpenses'] = [entry];
  }
  return MoneyOutSaved(entry, f.type);
}

/// walletTagEntry (wallets.js): a real wallet tags the entry and becomes
/// the default; "No wallet" while wallets exist clears the default.
void walletTagEntry(Json st, Json entry, String wallet) {
  if (wallet.isNotEmpty && _walletById(st, wallet) != null) {
    entry['walletId'] = wallet;
    st['walletLast'] = wallet;
  } else if (_activeWallets(st).isNotEmpty) {
    st['walletLast'] = '';
  }
}

/// Whole figures stay whole, as JSON.parse gives them back in the web app.
num jsonNum(double x) =>
    x.isFinite && x == x.truncateToDouble() && x.abs() < 9007199254740992
    ? x.toInt()
    : x;

/// A quick-amount chip (+5 … +100): adds to what is typed, written without
/// a trailing ".00" ("15", "17.50").
String moneyOutQuickAdd(String typed, int add) {
  final cur = jsNumber(typed.trim());
  final total = (cur.isNaN ? 0.0 : cur) + add;
  final s = jsToFixed2(total);
  return s.endsWith('.00') ? s.substring(0, s.length - 3) : s;
}
