// Wallets: where money sits (app/wallets.js). The Savings tab's Wallets
// card, each wallet's detail sheet, the add / edit sheet, Move money,
// Adjust to actual and Archive. Checked against the web's own results in
// test/wallets_test.dart.
//
//   balance = opening + money in − money out, counting entries that name the
//   wallet from its opening date up to today, plus moves and adjustments.
//
// Moves and adjustments live in walletMoves, never in the entries, so no
// spending or income total sees them.
//
// Where the web went wrong, the app says so (docs/flutter-progress.md,
// "Better than the web app"): a move or opening date in the future is
// refused (the web saved it and the balance never moved); an adjustment
// with nothing typed says so; an opening the box can't read is named, not
// saved as 0; archiving and deleting a move have Undo; no "0 of 3" before
// there's a wallet.
import '../dates.dart';

import 'dart:math' as math;

import '../money.dart';
import '../split/split_mine.dart' show mineMoveLabel;
import 'coerce.dart' show walletBrandForPkg;
import 'glance.dart' show toSen;
import 'js.dart';
import 'money_out.dart' show jsonNum, kMaxAmount;
import 'state.dart';
import 'web_tables.g.dart' show kWalletBrands;
import '../i18n.dart';

const kFreeWalletLimit = 3;
const kWalletNameMax = 40;
const kWalletHistoryMax = 40;
const kWalletAppsMax = 12;
const kWalletTypes = ['cash', 'bank', 'ewallet', 'card'];

String get kWalletsEmpty => tr(
  'Cash, TNG eWallet, MAE, your bank account: add each one to see what\'s in it.',
);
String get kWalletGate => tr(
  'Free keeps {n} wallets. Pro keeps every one. Archived wallets don\'t count.',
  {'n': kFreeWalletLimit},
);

String walletTypeLabel(Object? t) =>
    const {
      'cash': 'Cash',
      'bank': 'Bank',
      'ewallet': 'E-wallet',
      'card': 'Card',
    }[t] ??
    'Cash';

double walletRound(double n) => jsRound(n * 100) / 100;

List<Json> walletsList(Json st) => [
  for (final w in (st['wallets'] is List ? st['wallets'] as List : const []))
    if (w is Map) w.cast<String, dynamic>(),
];

List<Json> activeWallets(Json st) => [
  for (final w in walletsList(st))
    if (!jsTruthy(w['archived'])) w,
];

Json? walletById(Json st, Object? id) {
  if (id is! String || id.isEmpty) return null;
  for (final w in walletsList(st)) {
    if (w['id'] == id) return w;
  }
  return null;
}

/// The wallet a monthly copy of [row] keeps: its own (or, for a row whose own
/// month stays out of it, the one its next copy goes to), unless that one is
/// archived or gone.
Json carriedWallet(Json st, Json row) {
  final own = row['walletId'];
  final w = walletById(st, jsTruthy(own) ? own : row['walletNext']);
  return w == null || jsTruthy(w['archived']) ? {} : {'walletId': w['id']};
}

List<Json> _list(Json st, String key) => [
  for (final x in (st[key] is List ? st[key] as List : const []))
    if (x is Map) x.cast<String, dynamic>(),
];

// ------------------------------------------------------------ brands

/// A bank or e-wallet the add sheet offers (walletBrands, from the bank
/// alert providers): one row per brand, sorted by name.
typedef WalletBrand = ({
  String id,
  String name,
  String type,
  List<String> packages,
});

final List<WalletBrand> kBrands = [
  for (final b in kWalletBrands)
    (
      id: b['id'] as String,
      name: b['name'] as String,
      type: b['type'] as String,
      packages: (b['packages'] as List).cast<String>(),
    ),
];

WalletBrand? walletBrandById(String id) {
  for (final b in kBrands) {
    if (b.id == id) return b;
  }
  return null;
}

/// What a pick fills in: the name, the type and the alert link.
({String name, String type, List<String> apps}) walletProviderPick(String id) {
  if (id == 'cash') return (name: 'Cash', type: 'cash', apps: const []);
  final b = walletBrandById(id);
  return b == null
      ? (name: '', type: 'bank', apps: const [])
      : (name: b.name, type: b.type, apps: [...b.packages]);
}

// ------------------------------------------------------------ maths

/// A Monthly row's day: its pay / due day, or the 1st.
String walletMonthlyDate(Json x) {
  final m = x['month'];
  if (!isIsoMonth(m)) return '';
  final parts = (m as String).split('-');
  final y = int.parse(parts[0]);
  final mo = int.parse(parts[1]);
  final last = DateTime(y, mo + 1, 0).day;
  final asked = jsNumber(x['day']);
  final d = math.min(
    last,
    math.max(1, asked.isFinite && asked != 0 ? asked.truncate() : 1),
  );
  return '$m-${'$d'.padLeft(2, '0')}';
}

class WalletFlow {
  const WalletFlow({
    required this.date,
    required this.amount,
    required this.label,
    required this.kind,
    required this.ref,
    required this.at,
  });

  final String date;

  /// Signed: + in, − out.
  final double amount;
  final String label;

  /// expense, debt, saving, income, bill, move, adjust, or split: the
  /// others' part of a bill that counts only your share.
  final String kind;
  final String ref;
  final double at;

  bool get deletable => kind == 'move' || kind == 'adjust';

  Json toJson() => {
    'date': date,
    'amount': jsonNum(amount),
    'label': label,
    'kind': kind,
    'ref': ref,
  };
}

/// Every movement of one wallet, newest first. Entries before the opening
/// date are inside the opening balance; entries after today haven't
/// happened yet.
List<WalletFlow> walletFlows(Json st, Json w, String today) {
  final id = w['id'];
  final od = w['openingDate'];
  final from = od is String && od.isNotEmpty ? od : '0000-00-00';
  bool keep(String date) =>
      date.isNotEmpty &&
      date.compareTo(from) >= 0 &&
      date.compareTo(today) <= 0;
  final out = <WalletFlow>[];
  for (final e in _list(st, 'dailyExpenses')) {
    final date = jsString(e['date']);
    if (e['walletId'] != id || !keep(date)) continue;
    final kind = jsTruthy(e['kind']) ? jsString(e['kind']) : 'expense';
    String pick(List<Object?> xs, String fallback) {
      for (final x in xs) {
        if (jsTruthy(x)) return jsString(x);
      }
      return fallback;
    }

    final label = kind == 'debt'
        ? pick([e['debtName']], tr('Debt payment'))
        : kind == 'saving'
        ? pick([e['savingName']], tr('Savings deposit'))
        : pick([e['note'], e['category']], 'Spending');
    out.add(
      WalletFlow(
        date: date,
        amount: -finiteOr0(e['amount']),
        label: label,
        kind: kind,
        ref: jsString(e['id']),
        at: finiteOr0(e['createdAt']),
      ),
    );
  }
  for (final (key, kind, fallback, sign) in const [
    ('income', 'income', 'Income', 1),
    ('expenses', 'bill', 'Bill', -1),
  ]) {
    for (final x in _list(st, key)) {
      if (x['walletId'] != id) continue;
      final date = walletMonthlyDate(x);
      if (!keep(date)) continue;
      out.add(
        WalletFlow(
          date: date,
          amount: sign * finiteOr0(x['amount']),
          label: jsTruthy(x['name']) ? jsString(x['name']) : fallback,
          kind: kind,
          ref: jsString(x['id']),
          at: 0,
        ),
      );
    }
  }
  for (final m in _list(st, 'walletMoves')) {
    final date = jsString(m['date']);
    if (!keep(date)) continue;
    final amount = finiteOr0(m['amount']);
    final at = finiteOr0(m['createdAt']);
    if (m['kind'] == 'adjust') {
      if (m['to'] == id) {
        out.add(
          WalletFlow(
            date: date,
            amount: amount,
            label: tr('Adjusted to actual'),
            kind: 'adjust',
            ref: jsString(m['id']),
            at: at,
          ),
        );
      }
    } else if (m['from'] == id || m['to'] == id) {
      final outgoing = m['from'] == id;
      final other = walletById(st, outgoing ? m['to'] : m['from']);
      final note = jsTruthy(m['note']) ? jsString(m['note']) : '';
      final split = mineMoveLabel(st, m);
      final label =
          split ??
          (outgoing
              ? (other != null
                    ? tr('Moved to {name}', {'name': other['name']})
                    : (note.isNotEmpty ? note : tr('Moved out')))
              : (other != null
                    ? tr('Moved from {name}', {'name': other['name']})
                    : (note.isNotEmpty ? note : tr('Moved in'))));
      out.add(
        WalletFlow(
          date: date,
          amount: outgoing ? -amount : amount,
          label: label,
          kind: split != null ? 'split' : 'move',
          ref: jsString(m['id']),
          at: at,
        ),
      );
    }
  }
  return stableSorted(out, (a, b) {
    final d = b.date.compareTo(a.date);
    return d != 0 ? d : (b.at - a.at).sign.toInt();
  });
}

double walletBalance(Json st, Json w, String today) {
  var sen = jsRound(finiteOr0(w['opening']) * 100).toInt();
  for (final f in walletFlows(st, w, today)) {
    sen += jsRound(f.amount * 100).toInt();
  }
  return sen / 100;
}

String _rm(double x) => formatRm(toSen(x));

/// "+RM 300.00" / "−RM 12.50".
String walletSigned(double x) => '${x > 0 ? '+' : '−'}${_rm(x.abs())}';

/// "9 Dec"; a day from another year carries it: "1 Jan 2025".
String walletDay(String iso, DateTime now) {
  final d = DateTime.tryParse(iso);
  if (d == null) return '';
  return d.year == now.year ? dayMonth(d) : dayMonthYear(d);
}

// ------------------------------------------------------------ the card

typedef WalletRowView = ({
  String id,
  String name,
  String sub,
  String bal,
  bool neg,
  bool archived,
});

class WalletsCardView {
  const WalletsCardView({
    required this.rows,
    required this.archivedRows,
    required this.total,
    required this.freeCount,
  });

  /// Active wallets; empty means the empty line shows.
  final List<WalletRowView> rows;

  /// Archived wallets, shown behind "Show {n} archived".
  final List<WalletRowView> archivedRows;

  /// "Total RM …" with two or more active wallets.
  final String? total;
  final String? freeCount;

  bool get canMove => rows.isNotEmpty;
}

/// Alerts are read on Android only, and the app doesn't read them yet: the
/// link is kept but not mentioned (as on iPhone and the web).
String walletSubText(Json w) => walletTypeLabel(w['type']);

WalletRowView walletRow(Json st, Json w, String today) {
  final bal = walletBalance(st, w, today);
  return (
    id: jsString(w['id']),
    name: jsString(w['name']),
    sub: walletSubText(w),
    bal: _rm(bal),
    neg: bal < 0,
    archived: jsTruthy(w['archived']),
  );
}

String? walletFreeCount(Json st, {required bool pro}) {
  final u = activeWallets(st).length;
  if (pro || u == 0) return null;
  return u <= kFreeWalletLimit
      ? tr('{u} of {l} free wallets used', {'u': u, 'l': kFreeWalletLimit})
      : tr('{u} wallets · Free adds up to {l}. Yours stay.', {
          'u': u,
          'l': kFreeWalletLimit,
        });
}

/// Free at the limit: the reason, else null.
String? walletGate(Json st, {required bool pro}) =>
    !pro && activeWallets(st).length >= kFreeWalletLimit ? kWalletGate : null;

WalletsCardView walletsCard(Json st, DateTime now, {required bool pro}) {
  final today = dayIso(now);
  final act = activeWallets(st);
  var total = 0;
  for (final w in act) {
    total += toSen(walletBalance(st, w, today));
  }
  return WalletsCardView(
    rows: [for (final w in act) walletRow(st, w, today)],
    archivedRows: [
      for (final w in walletsList(st))
        if (jsTruthy(w['archived'])) walletRow(st, w, today),
    ],
    total: act.length < 2 ? null : tr('Total {a}', {'a': formatRm(total)}),
    freeCount: walletFreeCount(st, pro: pro),
  );
}

// ------------------------------------------------------------ detail

typedef WalletFlowRow = ({
  String label,
  String date,
  String amount,
  bool isIn,
  String? deleteRef,
});

class WalletDetailView {
  const WalletDetailView({
    required this.title,
    required this.sub,
    required this.bal,
    required this.actions,
    required this.rows,
    required this.more,
  });

  final String title;
  final String sub;
  final String bal;

  /// Move money / Adjust show while the wallet isn't archived.
  final bool actions;

  /// What moved it, newest first, then the opening balance.
  final List<WalletFlowRow> rows;

  /// How many older movements aren't listed.
  final int more;
}

WalletDetailView? walletDetail(Json st, String id, DateTime now) {
  final w = walletById(st, id);
  if (w == null) return null;
  final today = dayIso(now);
  final archived = jsTruthy(w['archived']);
  final flows = walletFlows(st, w, today);
  return WalletDetailView(
    title: jsString(w['name']),
    sub: walletSubText(w) + (archived ? ' · ${tr('Archived')}' : ''),
    bal: _rm(walletBalance(st, w, today)),
    actions: !archived,
    rows: [
      for (final f in flows.take(kWalletHistoryMax))
        (
          label: f.label,
          date: walletDay(f.date, now),
          amount: walletSigned(f.amount),
          isIn: f.amount > 0,
          deleteRef: f.deletable ? f.ref : null,
        ),
      (
        label: tr('Opening balance'),
        date: walletDay(jsString(w['openingDate']), now),
        amount: _rm(finiteOr0(w['opening'])),
        isIn: false,
        deleteRef: null,
      ),
    ],
    more: math.max(0, flows.length - kWalletHistoryMax),
  );
}

// ------------------------------------------------------------ add / edit

/// The add / edit sheet as typed.
class WalletDraft {
  WalletDraft({
    this.provider = '',
    this.name = '',
    this.opening = '',
    this.date = '',
    this.type = 'cash',
  });

  /// The sheet as it opens: for an edit, the wallet's own figures and pick.
  factory WalletDraft.of(Json st, String? id, DateTime now) {
    final w = id == null ? null : walletById(st, id);
    if (w == null) return WalletDraft(date: dayIso(now))..autoName = '';
    final p = jsString(w['provider']);
    final apps = w['apps'] is List ? w['apps'] as List : const [];
    final prov =
        p.isNotEmpty &&
            (walletBrandById(p) != null || p == 'cash' || p == 'other')
        ? p
        : w['type'] == 'cash' && apps.isEmpty
        ? 'cash'
        : '';
    return WalletDraft(
      provider: prov,
      name: jsString(w['name']),
      opening: jsNumStr(finiteOr0(w['opening'])),
      date: jsString(w['openingDate']),
      type: kWalletTypes.contains(w['type']) ? w['type'] as String : 'cash',
    );
  }

  String provider;
  String name;
  String opening;
  String date;
  String type;

  /// The name the last pick filled in; a name typed over it stays.
  late String autoName = walletProviderPick(provider).name;

  /// A bank or e-wallet picked: fills the name (unless typed) and the type.
  void pick(String id) {
    final auto = autoName;
    provider = id;
    final p = walletProviderPick(id);
    if (name.trim().isEmpty || name == auto) {
      name = p.name;
      autoName = p.name;
    }
    type = p.type;
  }
}

/// "More" opens on an edit whose balance date isn't today.
bool walletMoreOpen(Json st, String? id, DateTime now) {
  final w = id == null ? null : walletById(st, id);
  return w != null && w['openingDate'] != dayIso(now);
}

String _cleanName(String s) => s
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .let((t) => t.length > kWalletNameMax ? t.substring(0, kWalletNameMax) : t);

double? _amount(String s) {
  final t = s.trim().replaceAll('−', '-');
  if (t.isEmpty) return 0;
  final v = jsNumber(t);
  return v.isFinite ? v : null;
}

Map<String, String> walletDraftErrors(WalletDraft f, DateTime now) {
  final e = <String, String>{};
  if (_cleanName(f.name).isEmpty) e['name'] = tr('Give the wallet a name.');
  final v = _amount(f.opening);
  if (v == null) {
    e['opening'] = tr('Enter an amount, or leave it empty.');
  } else if (v.abs() > kMaxAmount) {
    e['opening'] = tr('That’s too large. Up to 100,000,000.');
  }
  if (isIsoDay(f.date) && f.date.compareTo(dayIso(now)) > 0) {
    e['date'] = tr('Pick a day up to today.');
  }
  return e;
}

sealed class WalletSaveResult {}

class WalletSaved extends WalletSaveResult {
  WalletSaved(this.wallet, this.toast);
  final Json wallet;
  final String toast;
}

class WalletRefused extends WalletSaveResult {
  WalletRefused(this.errors);
  final Map<String, String> errors;
}

class WalletGated extends WalletSaveResult {
  WalletGated(this.reason);
  final String reason;
}

/// Other active wallets that would compete with these packages for alerts.
List<Json> _sharers(Json st, List<String> apps, String? exceptId) => [
  for (final w in activeWallets(st))
    if (w['id'] != exceptId &&
        (w['apps'] is List ? w['apps'] as List : const []).any(apps.contains))
      w,
];

/// Save (walletFormSubmit + walletSave). Free stops adding a fourth.
WalletSaveResult saveWallet(
  Json st,
  WalletDraft f,
  DateTime now, {
  String? id,
  required bool pro,
  String Function()? newId,
}) {
  final old = id == null ? null : walletById(st, id);
  if (old == null) {
    final gate = walletGate(st, pro: pro);
    if (gate != null) return WalletGated(gate);
  }
  final errors = walletDraftErrors(f, now);
  if (errors.isNotEmpty) return WalletRefused(errors);

  // A brand links all its apps; Cash / Other / "choose" link nothing, but an
  // old wallet edited without touching the pick keeps its link.
  final brand = walletBrandById(f.provider);
  var apps = <String>[
    ...{
      for (final a
          in brand != null
              ? brand.packages
              : f.provider.isEmpty && old != null && old['apps'] is List
              ? (old['apps'] as List).map(jsString)
              : const <String>[])
        if (a.trim().isNotEmpty) a.trim(),
    },
  ].take(kWalletAppsMax).toList();
  var provider = f.provider.trim();
  if (provider.length > 40) provider = provider.substring(0, 40);
  if (provider.isEmpty && apps.isNotEmpty) {
    final b = walletBrandForPkg(apps.first);
    if (b != null) {
      provider = b['id'] as String;
      apps = <String>{
        ...apps,
        ...(b['packages'] as List).cast<String>(),
      }.take(kWalletAppsMax).toList();
    }
  }
  final today = dayIso(now);
  final patch = <String, dynamic>{
    'name': _cleanName(f.name),
    'type': kWalletTypes.contains(f.type) ? f.type : 'cash',
    'provider': provider,
    'apps': apps,
    'alertDefault': old != null && jsTruthy(old['alertDefault']),
    'opening': jsonNum(walletRound(_amount(f.opening)!)),
    'openingDate': isIsoDay(f.date) ? f.date : today,
  };
  // Default for this bank's alerts: the first wallet linked to it, without
  // asking (the question only shows with bank alerts, Android only).
  final sharers = _sharers(st, apps, id);
  final Json w;
  if (old != null) {
    w = old..addAll(patch);
  } else {
    w = {
      'id': (newId ?? uid)(),
      ...patch,
      'archived': false,
      'createdAt': now.millisecondsSinceEpoch,
    };
    ((st['wallets'] ??= <Object?>[]) as List).add(w);
  }
  w['alertDefault'] = sharers.isNotEmpty
      ? jsTruthy(w['alertDefault'])
      : apps.isNotEmpty;
  if (w['alertDefault'] == true) {
    for (final o in sharers) {
      o['alertDefault'] = false;
    }
  }
  w.remove('app');
  return WalletSaved(
    w,
    old != null ? tr('Wallet saved') : '${w['name']} added',
  );
}

// ------------------------------------------------------------ archive

sealed class WalletArchiveResult {}

class WalletArchived extends WalletArchiveResult {
  WalletArchived(this.toast, this.undo);
  final String toast;

  /// Puts the wallet (and the default picker) back as they were.
  final void Function(Json st) undo;
}

class WalletArchiveGated extends WalletArchiveResult {
  WalletArchiveGated(this.reason);
  final String reason;
}

/// Archive / Bring back. Archiving frees a free slot; bringing one back is
/// adding, so it's gated.
WalletArchiveResult? setWalletArchived(
  Json st,
  String id,
  bool on, {
  required bool pro,
}) {
  final w = walletById(st, id);
  if (w == null) return null;
  final was = jsTruthy(w['archived']);
  if (!on && was) {
    final gate = walletGate(st, pro: pro);
    if (gate != null) return WalletArchiveGated(gate);
  }
  final last = st['walletLast'];
  w['archived'] = on;
  if (on && last == id) st['walletLast'] = '';
  return WalletArchived(
    on ? '${w['name']} archived. Its entries stay.' : '${w['name']} is back',
    (st) {
      final again = walletById(st, id);
      if (again == null) return;
      again['archived'] = was;
      if (last != null) st['walletLast'] = last;
    },
  );
}

// ------------------------------------------------------------ move money

/// Move money as it opens: from this wallet (else the last one used, else
/// the first), to the first other wallet.
({String from, String to}) walletMoveStart(Json st, String fromId) {
  final act = activeWallets(st);
  final asked = walletById(st, fromId);
  final last = walletById(st, st['walletLast']);
  final from = asked != null && !jsTruthy(asked['archived'])
      ? fromId
      : last != null
      ? jsString(last['id'])
      : act.isEmpty
      ? ''
      : jsString(act.first['id']);
  final to = act.where((w) => w['id'] != from).firstOrNull;
  return (from: from, to: to == null ? '' : jsString(to['id']));
}

sealed class WalletMoveResult {}

class WalletMoved extends WalletMoveResult {
  WalletMoved(this.move, this.toast);
  final Json move;
  final String toast;
}

class WalletMoveRefused extends WalletMoveResult {
  WalletMoveRefused(this.errors);
  final Map<String, String> errors;
}

WalletMoveResult walletMove(
  Json st,
  DateTime now, {
  required String from,
  required String to,
  required String amount,
  String date = '',
  String note = '',
  String Function()? newId,
}) {
  final e = <String, String>{};
  final a = jsNumber(amount.trim());
  final fromW = walletById(st, from);
  final toW = walletById(st, to);
  if (from == to || (fromW == null && toW == null)) {
    e['to'] = tr('Pick two different wallets.');
  }
  if (amount.trim().isEmpty || !(a > 0)) {
    e['amount'] = tr('Enter an amount.');
  } else if (a > kMaxAmount) {
    e['amount'] = tr('That’s too large. Up to 100,000,000.');
  }
  final today = dayIso(now);
  if (isIsoDay(date) && date.compareTo(today) > 0) {
    e['date'] = tr('Pick a day up to today.');
  }
  if (e.isNotEmpty) return WalletMoveRefused(e);
  final trimmed = note.trim();
  final m = <String, dynamic>{
    'id': (newId ?? uid)(),
    'kind': 'move',
    'date': isIsoDay(date) ? date : today,
    'amount': jsonNum(walletRound(a)),
    'from': fromW != null ? from : '',
    'to': toW != null ? to : '',
    'note': trimmed.length > 80 ? trimmed.substring(0, 80) : trimmed,
    'createdAt': now.millisecondsSinceEpoch,
  };
  ((st['walletMoves'] ??= <Object?>[]) as List).add(m);
  final both = fromW != null && toW != null
      ? ' (${fromW['name']} → ${toW['name']})'
      : '';
  return WalletMoved(
    m,
    tr('Moved {a} · not counted as spending or income', {
          'a': _rm(walletRound(a)),
        }) +
        both,
  );
}

// ------------------------------------------------------------ adjust

String walletAdjustTitle(Json w) =>
    tr("What's in {name} now?", {'name': w['name']});

String walletAdjustNow(Json st, Json w, DateTime now) =>
    tr('Duitful has {a}.', {'a': _rm(walletBalance(st, w, dayIso(now)))});

double? _adjustDelta(Json st, Json w, String typed, DateTime now) {
  final t = typed.trim().replaceAll('−', '-');
  if (t.isEmpty) return null;
  final v = jsNumber(t);
  if (!v.isFinite) return null;
  return walletRound(v - walletBalance(st, w, dayIso(now)));
}

/// The line under the box: null until something is typed.
String? walletAdjustPreview(Json st, Json w, String typed, DateTime now) {
  final d = _adjustDelta(st, w, typed, now);
  if (d == null) return null;
  return d == 0
      ? tr('Already matches.')
      : tr('Books an adjustment of {a}. Your entries stay as they are.', {
          'a': walletSigned(d),
        });
}

sealed class WalletAdjustResult {}

class WalletAdjusted extends WalletAdjustResult {
  WalletAdjusted(this.move, this.toast);
  final Json move;
  final String toast;
}

/// It already matched: the sheet closes, nothing is booked.
class WalletAdjustSame extends WalletAdjustResult {}

class WalletAdjustRefused extends WalletAdjustResult {
  WalletAdjustRefused(this.error);
  final String error;
}

/// "Adjust to actual": books the difference as one visible row.
WalletAdjustResult walletAdjust(
  Json st,
  String id,
  String typed,
  DateTime now, {
  String Function()? newId,
}) {
  final w = walletById(st, id);
  final d = w == null ? null : _adjustDelta(st, w, typed, now);
  if (w == null || d == null) {
    return WalletAdjustRefused(tr("Enter what's in it now."));
  }
  final v = jsNumber(typed.trim().replaceAll('−', '-'));
  if (v.abs() > kMaxAmount) {
    return WalletAdjustRefused(tr('That’s too large. Up to 100,000,000.'));
  }
  if (d == 0) return WalletAdjustSame();
  final m = <String, dynamic>{
    'id': (newId ?? uid)(),
    'kind': 'adjust',
    'date': dayIso(now),
    'amount': jsonNum(d),
    'from': '',
    'to': id,
    'note': '',
    'createdAt': now.millisecondsSinceEpoch,
  };
  ((st['walletMoves'] ??= <Object?>[]) as List).add(m);
  return WalletAdjusted(m, tr('Adjusted · {a}', {'a': walletSigned(d)}));
}

// ------------------------------------------------------------ delete

class WalletMoveDeleted {
  WalletMoveDeleted(this._move, this._index);
  final Json _move;
  final int _index;

  String get toast =>
      _move['kind'] == 'adjust' ? tr('Adjustment deleted') : tr('Move deleted');

  void undo(Json st) {
    final list = (st['walletMoves'] ??= <Object?>[]) as List;
    list.insert(math.min(_index, list.length), _move);
  }
}

/// Deletes a move or an adjustment (the ✕ on the detail sheet), with Undo.
WalletMoveDeleted? deleteWalletMove(Json st, String id) {
  final list = st['walletMoves'];
  if (list is! List) return null;
  final i = list.indexWhere((m) => m is Map && m['id'] == id);
  if (i < 0) return null;
  final m = (list.removeAt(i) as Map).cast<String, dynamic>();
  return WalletMoveDeleted(m, i);
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

// ------------------------------------------------------------ ask for a bank

/// "Ask us to add your bank": only the name typed (no email address, no
/// digits), never a balance or anything else from the vault.
String walletAskBankName(String typed) {
  final t = typed
      .replaceAll(RegExp(r'\S+@\S*'), '')
      .replaceAll(RegExp(r'\d'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return t.length > kWalletNameMax ? t.substring(0, kWalletNameMax) : t;
}

const kAskBankTo = 'hello@duitful.app';

/// The message, ready to paste into an email to [kAskBankTo].
String walletAskBankText(String typed) {
  final name = walletAskBankName(typed);
  return 'Please add my bank${name.isEmpty ? '' : ': $name'}\n\n'
      'Bank or e-wallet: ${name.isEmpty ? '(not typed)' : name}\n\n'
      'If you can, paste one alert or statement line below, with names, '
      'account numbers and references removed.\n';
}
