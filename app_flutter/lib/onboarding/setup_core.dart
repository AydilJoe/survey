// First-run setup (app/onboarding.js, 1.103.0): one question per page right
// after the passcode screen, for a brand-new vault only. Each page writes
// ordinary records the moment it is confirmed; the ids it made live in
// state.onboard so Back replaces them instead of adding twins, and a closed
// app resumes on the same page. Pure: the screen draws, this decides.
//
// Shorter than the web's on purpose: the debt-free date comes right after
// the debts, the helpers and the Pro offer after it, and a goal, wallets and
// how friends pay you back wait on Home's "Finish setting up" card.
//
// state.onboard (vault, never CSV):
//   null             an older or restored vault: never sees the setup; may
//                    get the "Finish setting up" card
//   {done: false}    a fresh vault mid-setup: resumes after unlock
//   {done: true}     finished; the card lists what wasn't asked
import 'dart:math' as math;

import '../data/coerce.dart' show brandGuess;
import '../data/debts_view.dart' show formatMonths;
import '../data/glance.dart' show monthYearOf, toSen;
import '../data/js.dart';
import '../data/payoff.dart';
import '../data/state.dart';
import '../data/wallets.dart';
import '../i18n.dart';
import '../money.dart';

/// Tests that make fresh vaults without wanting the setup turn this off
/// (window.DUITFUL_SETUP = false on the web).
bool setupEnabled = true;

const kOnboardDebtMax = 5;

const kSetupPagesAll = [
  'name',
  'passcode',
  'income',
  'bills',
  'debts',
  'plan',
  'next',
  'perms',
  'kira',
];

/// Pages the setup had before it was shortened: a vault left on one resumes
/// on the plan.
const kSetupPagesMoved = ['goal', 'wallets', 'payback'];
const kSetupAnswers = [
  'passcode',
  'income',
  'bills',
  'debts',
  'goal',
  'wallets',
  'payback',
  'next',
  'reminders',
  'alerts',
  'backup',
  'kira',
];

typedef OnboardDebtSpec = ({
  String name,
  String kind,
  double apr,
  String owe,
  String note,
});

/// Two numbers per debt instead of the Debts tab's seven; the rest comes
/// from the type (ONBOARD_DEBTS).
const Map<String, OnboardDebtSpec> kOnboardDebts = {
  'card': (
    name: 'Credit card',
    kind: 'standard',
    apr: 18,
    owe: 'Statement balance',
    note: '18% assumed',
  ),
  'bnpl': (
    name: 'BNPL',
    kind: 'installment',
    apr: 0,
    owe: 'Left to pay',
    note: '0% instalments',
  ),
  'ptptn': (
    name: 'PTPTN',
    kind: 'standard',
    apr: 1,
    owe: 'Still owe',
    note: '1% ujrah assumed',
  ),
  'car': (
    name: 'Car loan',
    kind: 'installment',
    apr: 0,
    owe: 'Left to pay',
    note: 'Fixed instalments',
  ),
  'personal': (
    name: 'Personal loan',
    kind: 'standard',
    apr: 10,
    owe: 'Still owe',
    note: '10% assumed',
  ),
};

const Map<String, String> kSetupBills = {
  'rent': 'Rent',
  'tnb': 'TNB',
  'water': 'Water',
  'phone': 'Phone',
  'internet': 'Internet',
  'astro': 'Astro',
  'insurance': 'Insurance',
  'other': '',
};

const Map<String, String> kSetupGoals = {
  'emergency': 'Emergency fund',
  'raya': 'Raya',
  'travel': 'Travel',
  'wedding': 'Wedding',
  'own': '',
};

/// The "none" answer each page offers while nothing is entered.
const Map<String, String> kSetupNone = {
  'income': 'No fixed income',
  'bills': 'No fixed bills',
  'debts': "I don't owe anything",
  'next': 'Nothing right now',
};

/// Kira's mood beside each question (SETUP_KIRA): never worried.
const Map<String, String> kSetupKira = {
  'name': 'happy',
  'passcode': 'happy',
  'income': 'happy',
  'bills': 'proud',
  'debts': 'happy',
  'next': 'proud',
  'perms': 'proud',
  'kira': 'happy',
};

Json emptyOnboard() => {
  'step': 'name',
  'done': false,
  'ids': {
    'income': '',
    'bills': <String>[],
    'debts': <String>[],
    'goal': '',
    'wallets': <String>[],
    'next': '',
  },
  'a': <String, dynamic>{},
};

Json? coerceOnboard(Object? raw) {
  if (raw is! Map) return null;
  final ids = raw['ids'] is Map ? raw['ids'] as Map : const {};
  String one(Object? v) =>
      v is String ? (v.length > 60 ? v.substring(0, 60) : v) : '';
  List<String> list(Object? v) => v is List
      ? [
          for (final x in v)
            if (x is String && x.isNotEmpty)
              x.length > 60 ? x.substring(0, 60) : x,
        ].take(40).toList()
      : <String>[];
  final a = <String, dynamic>{};
  if (raw['a'] is Map) {
    final src = raw['a'] as Map;
    for (final k in kSetupAnswers) {
      final v = src[k];
      if (v is String && v.isNotEmpty) {
        a[k] = v.length > 12 ? v.substring(0, 12) : v;
      }
    }
  }
  final step = raw['step'];
  final nudge = raw['nudge'];
  return {
    'step': kSetupPagesAll.contains(step)
        ? step
        : kSetupPagesMoved.contains(step)
        ? 'plan'
        : 'name',
    'done': jsTruthy(raw['done']),
    'ids': {
      'income': one(ids['income']),
      'bills': list(ids['bills']),
      'debts': list(ids['debts']),
      'goal': one(ids['goal']),
      'wallets': list(ids['wallets']),
      'next': one(ids['next']),
    },
    'a': a,
    // The reminder they said yes to (setup_next.dart).
    if (nudge is Map &&
        RegExp(r'^(debt|bill):.+$').hasMatch(one(nudge['ref'])) &&
        isIsoDay(nudge['day']))
      'nudge': {'ref': one(nudge['ref']), 'day': nudge['day']},
  };
}

/// The setup's own record, repaired in place; null for an older vault.
Json? setupOf(Json st) {
  final o = coerceOnboard(st['onboard']);
  if (o == null) return null;
  st['onboard'] = o;
  return o;
}

bool setupShouldResume(Json st) {
  if (!setupEnabled) return false;
  final o = setupOf(st);
  return o != null && o['done'] != true;
}

Json _ids(Json o) => o['ids'] as Json;
Json _a(Json o) => o['a'] as Json;
List<String> _idList(Json o, String k) => (_ids(o)[k] as List).cast<String>();

/// What the device can offer on the helpers page (setupPermKinds).
typedef SetupDevice = ({bool reminders, bool alerts, String backup});

/// setupPages: passcode only after Get started (or once set there), the
/// helpers page only when there is a helper, Kira only for Free (or once
/// answered). The next payment is only asked where a reminder can follow it;
/// a yes or no there answers the helpers page's reminders too.
List<String> setupPages(
  Json st, {
  required bool openVault,
  required bool free,
  required SetupDevice device,
}) {
  final a = _a(setupOf(st) ?? emptyOnboard());
  final withPass = openVault || a['passcode'] == 'set';
  final withKira = free || a['kira'] != null;
  final perms =
      setupAsksReminders(st, device) ||
      device.alerts ||
      device.backup.isNotEmpty;
  return [
    for (final p in kSetupPagesAll)
      if ((p != 'perms' || perms) &&
          (p != 'next' || device.reminders) &&
          (p != 'passcode' || withPass) &&
          (p != 'kira' || withKira))
        p,
  ];
}

/// Whether the helpers page still asks about reminders: not once the next
/// payment's own page has had an answer to it.
bool setupAsksReminders(Json st, SetupDevice device) {
  if (!device.reminders) return false;
  final a = _a(setupOf(st) ?? emptyOnboard());
  return a['reminders'] == null || (a['next'] ?? 'none') == 'none';
}

/// The page to open on: the saved one, else the next one still listed.
String setupResumePage(Json st, List<String> pages) {
  final step = '${setupOf(st)?['step'] ?? 'name'}';
  if (pages.contains(step)) return step;
  final at = kSetupPagesAll.indexOf(step);
  for (final p in pages) {
    if (kSetupPagesAll.indexOf(p) >= at) return p;
  }
  return pages.first;
}

// ------------------------------------------------------------ parsing

double setupMoney(Object? v) {
  final n = jsNumber(v is String ? v.trim() : v);
  if (!n.isFinite) return 0;
  final r = (n * 100).roundToDouble() / 100;
  return r > 0 && r <= 100000000 ? r : 0;
}

int? setupDay(Object? v) {
  final n = jsNumber(v is String ? v.trim() : v);
  if (!n.isFinite) return null;
  final d = n.round();
  return d >= 1 && d <= 31 ? d : null;
}

String setupText(Object? v, int max) {
  final s = (v == null ? '' : '$v').replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.length > max ? s.substring(0, max) : s;
}

num _n(double x) => x == x.roundToDouble() ? x.toInt() : x;

List<Json> _list(Json st, String k) {
  final v = st[k];
  if (v is List<Json>) return v;
  final fixed = <Json>[
    for (final x in (v is List ? v : const []))
      if (x is Map) x.cast<String, dynamic>(),
  ];
  st[k] = fixed;
  return fixed;
}

Json _split(Json st) {
  final s = st['split'];
  if (s is Map<String, dynamic>) return s;
  final m = s is Map ? s.cast<String, dynamic>() : <String, dynamic>{};
  st['split'] = m;
  return m;
}

// ------------------------------------------------------------ pages

/// 1. Name: a first name or nickname, saved as the split name.
String? setupConfirmName(Json st, String typed) {
  final name = setupText(typed, 40);
  if (name.isEmpty) return tr('Type a first name or nickname.');
  final s = _split(st);
  s['me'] = name;
  s['meAsked'] = true;
  return null;
}

/// 1b. The lock screen's own rules (the re-key happens in the vault).
String? setupPasscodeProblem(String pass, String again) {
  if (pass == '0000') return tr("0000 can't be a passcode. Pick another.");
  if (!RegExp(r'^\d+$').hasMatch(pass)) return tr('Numbers only');
  if (pass.length < 4) return tr('Min 4 digits');
  if (pass != again) return tr("Passcodes don't match");
  return null;
}

/// 2. Income: one repeating Salary row, or none.
String? setupConfirmIncome(
  Json st, {
  required bool none,
  String amount = '',
  int? day,
  required DateTime now,
  required String Function() newId,
}) {
  final o = setupOf(st)!;
  final income = _list(st, 'income');
  final id = _ids(o)['income'] as String;
  final prior = id.isEmpty
      ? null
      : income.where((r) => r['id'] == id).firstOrNull;
  if (none) {
    if (prior != null) income.remove(prior);
    _ids(o)['income'] = '';
    _a(o)['income'] = 'none';
    return null;
  }
  final amt = setupMoney(amount);
  if (amt == 0) {
    return tr('Type what comes in each month, or tap No fixed income.');
  }
  if (prior != null) {
    prior['amount'] = _n(amt);
    prior['day'] = day;
  } else {
    final row = <String, dynamic>{
      'id': newId(),
      'name': tr('Salary'),
      'amount': _n(amt),
      'month': monthIso(now),
      'day': day,
      'repeatNext': true,
    };
    income.add(row);
    _ids(o)['income'] = row['id'];
  }
  _a(o)['income'] = 'set';
  return null;
}

/// One bill row on the page (or a debt row's figures).
typedef SetupBillRow = ({String type, String name, String amount, String day});

List<SetupBillRow> setupBillRowsOf(Json st) {
  final o = setupOf(st);
  if (o == null) return [];
  final ex = _list(st, 'expenses');
  return [
    for (final id in _idList(o, 'bills'))
      for (final e in ex.where((x) => x['id'] == id))
        (
          type: '',
          name: jsString(e['name']),
          amount: jsNumStr(finiteOr0(e['amount'])),
          day: e['day'] == null ? '' : jsNumStr(finiteOr0(e['day'])),
        ),
  ];
}

/// 3. Monthly bills: each a repeating Monthly bill from this month.
({String? error, int? row}) setupConfirmBills(
  Json st, {
  required bool none,
  List<SetupBillRow> rows = const [],
  required DateTime now,
  required String Function() newId,
}) {
  final o = setupOf(st)!;
  final drop = _idList(o, 'bills').toSet();
  final ex = _list(st, 'expenses');
  if (none) {
    ex.removeWhere((e) => drop.contains(e['id']));
    _ids(o)['bills'] = <String>[];
    _a(o)['bills'] = 'none';
    return (error: null, row: null);
  }
  if (rows.isEmpty) {
    return (error: tr('Tap a bill you pay, or tap No fixed bills.'), row: null);
  }
  final bills = <({String name, double amount, int? day})>[];
  for (final (i, r) in rows.indexed) {
    final amount = setupMoney(r.amount);
    if (amount == 0) {
      return (error: tr('Add an amount to each bill, or remove it.'), row: i);
    }
    final name = setupText(r.name, 60);
    if (name.isEmpty) return (error: tr('Give the bill a name.'), row: i);
    bills.add((name: name, amount: amount, day: setupDay(r.day)));
  }
  ex.removeWhere((e) => drop.contains(e['id']));
  final m = monthIso(now);
  final ids = <String>[];
  for (final b in bills) {
    final e = <String, dynamic>{
      'id': newId(),
      'name': b.name,
      'amount': _n(b.amount),
      'month': m,
      'day': b.day,
      'repeatNext': true,
    };
    ex.add(e);
    ids.add(e['id'] as String);
  }
  _ids(o)['bills'] = ids;
  _a(o)['bills'] = 'set';
  return (error: null, row: null);
}

typedef SetupDebtRow = ({
  String type,
  String name,
  String balance,
  String monthly,
  String day,
});

/// The rows Back shows: the type isn't stored, the shape says which chip.
List<SetupDebtRow> setupDebtRowsOf(Json st) {
  final o = setupOf(st);
  if (o == null) return [];
  final debts = _list(st, 'debts');
  final out = <SetupDebtRow>[];
  for (final id in _idList(o, 'debts')) {
    final d = debts.where((x) => x['id'] == id).firstOrNull;
    if (d == null) continue;
    final apr = finiteOr0(d['apr']);
    final type = d['kind'] == 'installment'
        ? (d['name'] == tr('Car loan') ? 'car' : 'bnpl')
        : apr == 18
        ? 'card'
        : apr == 1
        ? 'ptptn'
        : 'personal';
    String s(Object? v) => v == null || finiteOr0(v) == 0 && v != 0
        ? ''
        : finiteOr0(v) == 0
        ? ''
        : jsNumStr(finiteOr0(v));
    out.add((
      type: type,
      name: jsString(d['name']),
      balance: s(d['balance']),
      monthly: s(d['minPayment']),
      day: s(d['dueDay']),
    ));
  }
  return out;
}

/// 4. Debts: a balance and a monthly payment per debt.
({String? error, int? row}) setupConfirmDebts(
  Json st, {
  required bool none,
  List<SetupDebtRow> rows = const [],
  required String Function() newId,
}) {
  final o = setupOf(st)!;
  final drop = _idList(o, 'debts').toSet();
  final debts = _list(st, 'debts');
  if (none) {
    debts.removeWhere((d) => drop.contains(d['id']));
    _ids(o)['debts'] = <String>[];
    _a(o)['debts'] = 'none';
    return (error: null, row: null);
  }
  if (rows.isEmpty) {
    return (
      error: tr("Tap a debt to add it, or tap I don't owe anything."),
      row: null,
    );
  }
  final made = <Json>[];
  for (final (i, r) in rows.indexed) {
    final spec = kOnboardDebts[r.type];
    if (spec == null) continue;
    final balance = setupMoney(r.balance);
    if (balance == 0) {
      return (error: tr('Add what you still owe, or remove it.'), row: i);
    }
    final monthly = setupMoney(r.monthly);
    final typed = setupText(r.name, 60);
    final name = typed.isEmpty ? tr(spec.name) : typed;
    final dueDay = setupDay(r.day);
    final Json debt;
    if (spec.kind == 'installment' && monthly > 0) {
      final left = math.max(1, (balance / monthly).ceil());
      debt = {
        'id': newId(),
        'name': name,
        'balance': _n(balance),
        'apr': 0,
        'minPayment': _n(monthly),
        'dueDay': dueDay,
        'kind': 'installment',
        'installment': _n(monthly),
        'monthsLeft': left,
        'termMonths': left,
      };
    } else {
      // An instalment plan with no instalment is not one: an ordinary
      // balance, so the payoff maths flags it rather than inventing one.
      debt = {
        'id': newId(),
        'name': name,
        'balance': _n(balance),
        'apr': _n(spec.apr),
        'minPayment': _n(monthly),
        'dueDay': dueDay,
        'kind': 'standard',
      };
    }
    final brand = brandGuess(name);
    if (brand.isNotEmpty) debt['brand'] = brand;
    made.add(debt);
  }
  debts.removeWhere((d) => drop.contains(d['id']));
  debts.addAll(made);
  _ids(o)['debts'] = [for (final d in made) d['id'] as String];
  _a(o)['debts'] = 'set';
  return (error: null, row: null);
}

/// Three months of the bills just entered: the usual first emergency fund.
double setupEmergencySuggestion(Json st) {
  final o = setupOf(st);
  if (o == null) return 0;
  final ex = _list(st, 'expenses');
  var sum = 0.0;
  for (final id in _idList(o, 'bills')) {
    final e = ex.where((x) => x['id'] == id).firstOrNull;
    sum += e == null ? 0 : finiteOr0(e['amount']);
  }
  return sum > 0 ? (sum * 3).roundToDouble() : 0;
}

/// The saved goal and which chip it came from (for Back).
({String key, String name, String target}) setupGoalOf(Json st) {
  final o = setupOf(st);
  final id = o == null ? '' : _ids(o)['goal'] as String;
  final g = id.isEmpty
      ? null
      : _list(st, 'savings').where((x) => x['id'] == id).firstOrNull;
  if (g == null) return (key: '', name: '', target: '');
  final name = jsString(g['name']);
  var key = 'own';
  for (final e in kSetupGoals.entries) {
    if (e.value.isNotEmpty && tr(e.value) == name) key = e.key;
  }
  return (key: key, name: name, target: jsNumStr(finiteOr0(g['target'])));
}

/// 5. A savings goal, or none.
String? setupConfirmGoal(
  Json st, {
  required bool none,
  String key = '',
  String name = '',
  String target = '',
  required DateTime now,
  required String Function() newId,
}) {
  final o = setupOf(st)!;
  final savings = _list(st, 'savings');
  final id = _ids(o)['goal'] as String;
  final prior = id.isEmpty
      ? null
      : savings.where((g) => g['id'] == id).firstOrNull;
  if (none) {
    if (prior != null) savings.remove(prior);
    _ids(o)['goal'] = '';
    _a(o)['goal'] = 'none';
    return null;
  }
  if (key.isEmpty) return tr('Pick a goal, or tap Not now.');
  final n = setupText(name, 60);
  if (n.isEmpty) return tr('Give the goal a name.');
  final t = setupMoney(target);
  if (t == 0) return tr('How much do you want to save?');
  if (prior != null) {
    prior['name'] = n;
    prior['target'] = _n(t);
  } else {
    final g = <String, dynamic>{
      'id': newId(),
      'createdAt': now.millisecondsSinceEpoch,
      'name': n,
      'target': _n(t),
      'current': 0,
    };
    savings.add(g);
    _ids(o)['goal'] = g['id'];
  }
  _a(o)['goal'] = 'set';
  return null;
}

/// A wallet picked on the page: a brand id or 'cash', and its balance.
typedef SetupWallet = ({String key, String opening});

({String name, String type})? setupWalletInfo(String key) {
  if (key == 'cash') return (name: tr('Cash'), type: 'cash');
  final b = walletBrandById(key);
  return b == null ? null : (name: b.name, type: b.type);
}

/// What the page starts with: the wallets it made, else Cash.
List<SetupWallet> setupWalletsOf(Json st) {
  final o = setupOf(st);
  final out = <SetupWallet>[];
  for (final id in o == null ? const <String>[] : _idList(o, 'wallets')) {
    final w = walletById(st, id);
    if (w == null) continue;
    final p = jsString(w['provider']);
    final key = p.isNotEmpty ? p : (w['type'] == 'cash' ? 'cash' : '');
    if (key.isEmpty || setupWalletInfo(key) == null) continue;
    final open = finiteOr0(w['opening']);
    out.add((key: key, opening: open == 0 ? '' : jsNumStr(open)));
  }
  return out.isEmpty ? [(key: 'cash', opening: '')] : out;
}

/// 6. Wallets: at least one; Free stops at three, like the Wallets card.
String? setupConfirmWallets(
  Json st,
  List<SetupWallet> picked, {
  required bool pro,
  required DateTime now,
  required String Function() newId,
}) {
  final o = setupOf(st)!;
  if (picked.isEmpty) return tr('Pick at least one place your money sits.');
  final drop = _idList(o, 'wallets').toSet();
  _list(st, 'wallets').removeWhere((w) => drop.contains(w['id']));
  if (drop.contains(st['walletLast'])) st['walletLast'] = '';
  final made = <String>[];
  for (final w in picked) {
    final info = setupWalletInfo(w.key);
    if (info == null) continue;
    final res = saveWallet(
      st,
      WalletDraft(
        provider: w.key,
        name: info.name,
        type: info.type,
        opening: w.opening.trim(),
        date: dayIso(now),
      ),
      now,
      pro: pro,
      newId: newId,
    );
    if (res is WalletSaved) made.add(res.wallet['id'] as String);
  }
  _ids(o)['wallets'] = made;
  _a(o)['wallets'] = made.isEmpty ? 'none' : 'set';
  return null;
}

/// 7. How friends pay you back: DuitNow, or a bank account.
String? setupConfirmPayback(
  Json st, {
  required bool none,
  bool duitnow = true,
  String duitnowId = '',
  String bankLabel = '',
  String account = '',
  String holder = '',
}) {
  final o = setupOf(st)!;
  final s = _split(st);
  if (none) {
    s['payTo'] = <Json>[];
    s['payToEnabled'] = false;
    _a(o)['payback'] = 'none';
    return null;
  }
  final rows = <Json>[];
  if (duitnow) {
    final id = setupText(duitnowId, 40);
    if (id.isEmpty) return tr('Type your DuitNow ID, or tap Not now.');
    rows.add({'label': 'DuitNow', 'value': id});
  } else {
    final acct = setupText(account, 40);
    if (acct.isEmpty) return tr('Type your account number, or tap Not now.');
    final label = setupText(bankLabel.isEmpty ? tr('Bank') : bankLabel, 20);
    rows.add({'label': label, 'value': acct});
    final h = setupText(holder, 40);
    if (h.isNotEmpty) rows.add({'label': tr('Account name'), 'value': h});
  }
  s['payTo'] = rows;
  s['payToEnabled'] = rows.isNotEmpty;
  _a(o)['payback'] = 'set';
  return null;
}

/// What the payback page shows on Back.
({bool duitnow, String id, String bank, String account, String holder})
setupPaybackOf(Json st) {
  final s = st['split'] is Map ? st['split'] as Map : const {};
  final rows = [
    for (final r in (s['payTo'] is List ? s['payTo'] as List : const []))
      if (r is Map) r,
  ];
  final duit = rows
      .where(
        (r) => RegExp(
          'duitnow',
          caseSensitive: false,
        ).hasMatch(jsString(r['label'])),
      )
      .firstOrNull;
  if (duit != null || rows.isEmpty) {
    return (
      duitnow: true,
      id: duit == null ? '' : jsString(duit['value']),
      bank: '',
      account: '',
      holder: '',
    );
  }
  return (
    duitnow: false,
    id: '',
    bank: jsString(rows[0]['label']),
    account: jsString(rows[0]['value']),
    holder: rows.length > 1 ? jsString(rows[1]['value']) : '',
  );
}

/// The first bank picked on the wallets page leads the bank list.
String setupFirstBank(Json st) {
  final o = setupOf(st);
  for (final id in o == null ? const <String>[] : _idList(o, 'wallets')) {
    final w = walletById(st, id);
    if (w != null && w['type'] == 'bank') {
      final b = walletBrandById(jsString(w['provider']));
      if (b != null) return b.id;
    }
  }
  return '';
}

/// 8. Not answering a helper is "Not now".
void setupConfirmPerms(Json st, SetupDevice device) {
  final a = _a(setupOf(st)!);
  if (device.reminders) a['reminders'] ??= 'later';
  if (device.alerts) a['alerts'] ??= 'later';
  if (device.backup.isNotEmpty) a['backup'] ??= 'later';
}

/// 8b. Get more with Kira: Continue with Free records "free".
void setupConfirmKira(Json st, {required bool free, bool viaAi = false}) {
  final a = _a(setupOf(st)!);
  if (viaAi) {
    a['kira'] = 'ai';
  } else if (free) {
    a['kira'] = 'free';
  } else {
    a['kira'] ??= 'ai';
  }
}

// ------------------------------------------------------------ the plan

/// About a tenth of what's left, in RM 50 steps, between RM 50 and RM 500.
double onboardExtraSuggestion(double left) {
  if (!(left >= 100)) return 0;
  return math
      .min(500, math.max(50, ((left * 0.1) / 50).round() * 50))
      .toDouble();
}

typedef SetupFigures = ({double income, double bills, List<Json> debts});

SetupFigures setupFigures(Json st) {
  final o = setupOf(st) ?? emptyOnboard();
  final incomeId = _ids(o)['income'] as String;
  final income = incomeId.isEmpty
      ? 0.0
      : finiteOr0(
          _list(
            st,
            'income',
          ).where((r) => r['id'] == incomeId).firstOrNull?['amount'],
        );
  final ex = _list(st, 'expenses');
  var bills = 0.0;
  for (final id in _idList(o, 'bills')) {
    bills += finiteOr0(ex.where((e) => e['id'] == id).firstOrNull?['amount']);
  }
  final all = _list(st, 'debts');
  final debts = [
    for (final id in _idList(o, 'debts')) ...all.where((d) => d['id'] == id),
  ];
  return (income: income, bills: bills, debts: debts);
}

String _rm(double x) => formatRm(toSen(x));

String onboardDebtFreeLabel(int months, DateTime now) =>
    monthYearOf(shiftMonth(monthIso(now), months - 1));

class SetupPlanView {
  const SetupPlanView({
    required this.hasDebts,
    required this.extra,
    required this.extraOn,
    this.date = '',
    this.meta = '',
    this.stuck = false,
    this.lever,
    this.leverSub = '',
    this.spend,
    this.perDay = '',
    this.left = '',
    required this.explain,
  });

  final bool hasDebts;
  final double extra;
  final bool extraOn;

  /// The debt-free month, or "Not at these payments".
  final String date;
  final String meta;
  final bool stuck;

  /// The lever's bold line; null when it can't move the date.
  final String? lever;
  final String leverSub;

  /// "Left to spend this month" with debts, when there is an income.
  final String? spend;
  final String perDay;

  /// Without debts: what's left this month.
  final String left;
  final String explain;

  /// Party Kira only for a real debt-free date.
  bool get party => hasDebts && !stuck;
}

SetupPlanView setupPlan(Json st, DateTime now) {
  final f = setupFigures(st);
  final minSum = f.debts.fold<double>(
    0,
    (s, d) => s + finiteOr0(d['minPayment']),
  );
  final extra = onboardExtraSuggestion(f.income - f.bills - minSum);
  final extraOn = extra > 0 && finiteOr0(st['extraMonthly']) == extra;
  final used = extraOn ? extra : 0.0;
  final left = math.max(0.0, f.income - f.bills - minSum - used);
  final daysLeft = DateTime(now.year, now.month + 1, 0).day - now.day + 1;
  final perDay = left > 0
      ? tr('about {a} a day', {'a': _rm(left / daysLeft)})
      : '';
  if (f.debts.isEmpty) {
    return SetupPlanView(
      hasDebts: false,
      extra: extra,
      extraOn: extraOn,
      left: _rm(left),
      perDay: perDay.isEmpty
          ? ''
          : tr('{perDay} for the rest of the month.', {
              'perDay': perDay[0].toUpperCase() + perDay.substring(1),
            }),
      explain: tr(
        f.income > 0
            ? 'Every spend you log comes off this.'
            : 'Add your income on the Monthly tab to see this.',
      ),
    );
  }
  final strat = jsString(st['payoffStrategy']);
  PayoffResult sim(double x) => simulatePayoff(f.debts, x, strat);
  final run = sim(used);
  final owed = f.debts.fold<double>(0, (s, d) => s + finiteOr0(d['balance']));
  final across = trn(
    f.debts.length,
    '{a} across {n} debt',
    '{a} across {n} debts',
    {'a': _rm(owed)},
  );
  String date;
  String meta;
  if (run.infeasible) {
    date = tr('Not at these payments');
    meta =
        '$across. ${tr(minSum > 0 ? "The monthly payments don't outpace the interest. The Debts tab shows what it takes." : "The monthly payments don't outpace the balance — add what you pay each month. The Debts tab shows what it takes.")}';
  } else {
    date = onboardDebtFreeLabel(run.months, now);
    final interest = run.totalInterest > 0.5
        ? ', ${tr('plus {a} interest', {'a': _rm(run.totalInterest)})}'
        : '';
    meta =
        '${tr('{t} from now.', {'t': formatMonths(run.months)})} $across$interest.';
  }
  String? lever;
  var leverSub = '';
  final base = extraOn ? sim(0) : run;
  final boosted = extraOn ? run : sim(extra);
  final saved = base.infeasible ? 0 : base.months - boosted.months;
  if (extra > 0 && !boosted.infeasible && (base.infeasible || saved > 0)) {
    final lessInterest = base.totalInterest - boosted.totalInterest;
    final gain = base.infeasible
        ? tr('and it clears')
        : '${trn(saved, '{n} month sooner', '{n} months sooner')}${lessInterest > 0.5 ? ', ${tr('{a} less interest', {'a': _rm(lessInterest)})}' : ''}';
    if (extraOn) {
      lever = tr('Paying {a} extra a month', {'a': _rm(extra)});
      leverSub = tr('Moved from {from} — {gain}', {
        'from': base.infeasible
            ? tr('never')
            : onboardDebtFreeLabel(base.months, now),
        'gain': gain,
      });
    } else {
      lever = tr('Pay {a} extra a month?', {'a': _rm(extra)});
      leverSub = tr('Debt-free by {when} — {gain}', {
        'when': onboardDebtFreeLabel(boosted.months, now),
        'gain': gain,
      });
    }
  }
  return SetupPlanView(
    hasDebts: true,
    extra: extra,
    extraOn: extraOn,
    date: date,
    meta: meta,
    stuck: run.infeasible,
    lever: lever,
    leverSub: leverSub,
    spend: f.income > 0 ? _rm(left) : null,
    perDay: perDay,
    explain: tr(
      f.income > 0
          ? 'Highest rate gets paid first.'
          : 'Add your income on the Monthly tab to see this.',
    ),
  );
}

/// The lever: a real setting (Debts → extra per month), off until chosen.
void setupToggleExtra(Json st, DateTime now) {
  final p = setupPlan(st, now);
  if (p.extra == 0) return;
  st['extraMonthly'] = p.extraOn ? 0 : _n(p.extra);
}

typedef SetupCheckRow = ({bool on, String label, String value});

List<SetupCheckRow> setupChecklist(
  Json st, {
  required List<String> pages,
  required bool openVault,
  required String planName,
  required bool planFree,
  required SetupDevice device,
}) {
  final o = setupOf(st) ?? emptyOnboard();
  final a = _a(o);
  final s = st['split'] is Map ? st['split'] as Map : const {};
  final later = tr('Later');
  final rows = <SetupCheckRow>[];
  void add(bool on, String label, String value) =>
      rows.add((on: on, label: label, value: value));
  add(true, tr('Name'), setupText(s['me'], 40));
  if (pages.contains('passcode')) {
    add(!openVault, tr('Passcode'), openVault ? tr('Later') : tr('On'));
  }
  if (!planFree) add(true, tr('Plan'), planName);
  final f = setupFigures(st);
  final bills = _idList(o, 'bills').length;
  add(
    a['income'] == 'set',
    tr('Income'),
    a['income'] == 'set' ? _rm(f.income) : tr('No fixed income'),
  );
  add(
    a['bills'] == 'set',
    tr('Monthly bills'),
    a['bills'] == 'set'
        ? '${trn(bills, '{n} bill', '{n} bills')} · ${_rm(f.bills)}'
        : tr('No fixed bills'),
  );
  add(
    a['debts'] == 'set',
    tr('Debts'),
    a['debts'] == 'set'
        ? trn(f.debts.length, '{n} debt', '{n} debts')
        : tr('None'),
  );
  final gid = _ids(o)['goal'] as String;
  final goal = gid.isEmpty
      ? null
      : _list(st, 'savings').where((g) => g['id'] == gid).firstOrNull;
  // Asked later, on Home: listed only when already there.
  if (goal != null) {
    add(
      true,
      tr('Savings goal'),
      '${goal['name']} · ${_rm(finiteOr0(goal['target']))}',
    );
  }
  final wallets = _idList(o, 'wallets').length;
  if (wallets > 0) {
    add(true, tr('Wallets'), trn(wallets, '{n} wallet', '{n} wallets'));
  }
  final pay = [
    for (final r in (s['payTo'] is List ? s['payTo'] as List : const []))
      if (r is Map && jsString(r['value']).isNotEmpty) r,
  ];
  if (pay.isNotEmpty) {
    final label = jsString(pay[0]['label']);
    add(true, tr('Get paid back'), label.isEmpty ? tr('On') : label);
  }
  // The helpers come after the plan: a row once each is answered.
  if (pages.contains('perms')) {
    if (device.reminders && a['reminders'] != null) {
      add(
        a['reminders'] == 'on',
        tr('Reminders'),
        a['reminders'] == 'on' ? tr('On') : later,
      );
    }
    if (device.alerts && a['alerts'] != null) {
      add(
        a['alerts'] == 'on',
        tr('Bank alerts'),
        a['alerts'] == 'on' ? tr('On') : later,
      );
    }
    if (device.backup.isNotEmpty && a['backup'] != null) {
      add(
        a['backup'] == 'on' || a['backup'] == 'found',
        tr('Backup'),
        a['backup'] == 'on'
            ? tr('Backed up')
            : a['backup'] == 'found'
            ? tr('Connected')
            : later,
      );
    }
  }
  return rows;
}

/// setupFinish: done, and the tour counts as seen.
void setupFinish(Json st) {
  final o = setupOf(st);
  if (o == null) return;
  o['done'] = true;
  o['step'] = 'plan';
  st['guideSeen'] = true;
}

/// A restore replaced the vault: someone bringing data back is not new.
void setupMarkRestored(Json st) {
  final o = setupOf(st);
  if (o != null) o['done'] = true;
}

// ------------------------------------------------------------ Finish card

bool setupHasData(Json st) =>
    _list(st, 'income').length +
        _list(st, 'expenses').length +
        _list(st, 'dailyExpenses').length +
        _list(st, 'debts').length +
        _list(st, 'savings').length >
    0;

/// What a vault is still missing: name, pay-back details, a wallet, a goal.
/// One the longer setup already asked about isn't asked again.
List<String> setupFinishMissing(Json st) {
  final s = st['split'] is Map ? st['split'] as Map : const {};
  final pay = [
    for (final r in (s['payTo'] is List ? s['payTo'] as List : const []))
      if (r is Map && jsString(r['value']).trim().isNotEmpty) r,
  ];
  final o = setupOf(st);
  bool asked(String page) => o != null && _a(o)[page] != null;
  return [
    if (setupText(s['me'], 40).isEmpty) 'name',
    if (pay.isEmpty && !asked('payback')) 'payto',
    if (activeWallets(st).isEmpty && !asked('wallets')) 'wallet',
    if (_list(st, 'savings').isEmpty && !asked('goal')) 'goal',
  ];
}

/// The card's items, or none: a vault past its setup, with data, not
/// closed, with something missing. Nothing missing closes it for good.
List<String> setupFinishItems(Json st) {
  if (!setupEnabled) return const [];
  if (setupShouldResume(st) || jsTruthy(st['setupCardOff'])) return const [];
  if (!setupHasData(st)) return const [];
  final missing = setupFinishMissing(st);
  if (missing.isEmpty) st['setupCardOff'] = true;
  return missing;
}

String setupFinishLabel(String k) => switch (k) {
  'name' => tr('Add your name'),
  'payto' => tr('Add how friends pay you back'),
  'wallet' => tr('Add a wallet'),
  _ => tr('Add a savings goal'),
};
