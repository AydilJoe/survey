/// The pending list that alerts feed (app/capture.js: captureByRules,
/// queuePendingTxn, queueIncomingCredit, queueIncomingTransfer, the move
/// pairing, "This is my account", acceptMove, splitMove,
/// acceptIncomePending, quickAddToPending; script.js: acceptPending,
/// dismissPending). Works on the vault's JSON; nothing is booked without a
/// tap.
library;

import '../data/js.dart';
import '../data/state.dart' show Json, dayIso;
import '../data/wallets.dart' show WalletMoved, activeWallets, walletMove;
import 'capture_rules.dart';

/// One notification as the listener kept it.
typedef CaptureData = ({String pkg, String title, String text, int postedAt});

/// A split request match for a credit (splitMatchIncoming), or null.
typedef SplitMatcher =
    ({String status, String via, List<Json> matches})? Function(TxnCredit c);

/// Transfers out and credits of the same amount within this, either order,
/// are one move.
const kPairWindowMs = 10 * 60 * 1000;

/// A lone transfer out waits this long, out of sight, for its other half.
const kPendingHoldMs = 60 * 1000;
const kCaptureDiagMax = 20;
const _dupWindowMs = 120000;

String normOwnName(Object? s) {
  final n = (s ?? '')
      .toString()
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toUpperCase();
  return n.length > 60 ? n.substring(0, 60) : n;
}

List<String> coerceOwnAccounts(Object? list) {
  if (list is! List) return [];
  final seen = <String>{};
  final out = <String>[];
  for (final x in list) {
    final n = normOwnName(x);
    if (n.isNotEmpty && seen.add(n)) out.add(n);
  }
  return out.take(30).toList();
}

Json coerceCaptureDiag(Object? d) {
  final items = d is Map && d['items'] is List ? d['items'] as List : const [];
  String cut(Object? v, int n) {
    final s = (v ?? '').toString();
    return s.length > n ? s.substring(0, n) : s;
  }

  final list = [
    for (final x in items)
      if (x is Map)
        {
          'p': cut(x['p'], 80),
          't': finiteOr0(x['t']),
          'at': finiteOr0(x['at']),
          'became': cut(x['became'], 40),
        },
  ];
  return {
    'lastDrainAt': d is Map ? finiteOr0(d['lastDrainAt']) : 0,
    'items': list.length > kCaptureDiagMax
        ? list.sublist(list.length - kCaptureDiagMax)
        : list,
  };
}

bool _same(Object? a, Object? b) => (jsNumber(a) - jsNumber(b)).abs() < 0.005;

class CaptureBook {
  CaptureBook(
    this.st, {
    required this.now,
    required this.newId,
    this.matchSplit,
  });

  final Json st;
  final DateTime Function() now;
  final String Function() newId;
  final SplitMatcher? matchSplit;

  int get _nowMs => now().millisecondsSinceEpoch;

  List<Json> get pending {
    final v = st['pendingTxns'];
    if (v is List<Json>) return v;
    final fixed = <Json>[
      if (v is List)
        for (final x in v)
          if (x is Map) Map<String, dynamic>.from(x),
    ];
    st['pendingTxns'] = fixed;
    return fixed;
  }

  List<String> get ownAccounts => coerceOwnAccounts(st['ownAccounts']);

  bool isOwnName(Object? name) {
    final n = normOwnName(name);
    return n.isNotEmpty && ownAccounts.contains(n);
  }

  /// When the alert was posted; live or odd ones are now (captureTime).
  int captureTime(CaptureData d) {
    final t = d.postedAt;
    return t > 0 && t <= _nowMs + 60000 ? t : _nowMs;
  }

  static String pendingSource(Json? p) {
    if (p == null) return '';
    final a = jsString(p['providerId']);
    return a.isNotEmpty ? a : jsString(p['pkg']);
  }

  List<Json> pendingSpends() => [
    for (final p in pending)
      if (!jsTruthy(p['kind']))
        p
      else if (p['kind'] == 'move' && p['from'] is Map)
        (p['from'] as Map).cast<String, dynamic>(),
  ];

  List<Json> pendingCredits() => [
    for (final p in pending)
      if (p['kind'] == 'income')
        p
      else if (p['kind'] == 'move' && p['to'] is Map)
        (p['to'] as Map).cast<String, dynamic>(),
  ];

  Json makeMove(Json? from, Json? to, bool own) {
    final parts = [?from, ?to];
    return {
      'id': newId(),
      'kind': 'move',
      'createdAt': parts
          .map((x) => jsNumber(x['createdAt']))
          .reduce((a, b) => a < b ? a : b)
          .toInt(),
      'amount': parts.first['amount'],
      'currency': jsString(parts.first['currency']).isEmpty
          ? 'MYR'
          : parts.first['currency'],
      'from': from,
      'to': to,
      'own': own,
    };
  }

  int findPairPartner(Json item, String wantKind) {
    final list = pending;
    for (var i = 0; i < list.length; i++) {
      final p = list[i];
      if (jsTruthy(p['noPair'])) continue;
      final kindOk = wantKind == 'income'
          ? p['kind'] == 'income' && !jsTruthy(p['label'])
          : !jsTruthy(p['kind']) && jsTruthy(p['transfer']);
      if (!kindOk) continue;
      if (!_same(p['amount'], item['amount'])) continue;
      if (pendingSource(p) == pendingSource(item)) continue;
      if ((jsNumber(p['createdAt']) - jsNumber(item['createdAt'])).abs() >
          kPairWindowMs) {
        continue;
      }
      return i;
    }
    return -1;
  }

  void queueDebit(Json item) {
    if (jsTruthy(item['transfer']) && !jsTruthy(item['noPair'])) {
      if (isOwnName(item['merchant'])) {
        pending.add(makeMove(item, null, true));
        return;
      }
      final at = findPairPartner(item, 'income');
      if (at >= 0) {
        pending[at] = makeMove(item, pending[at], false);
        return;
      }
    }
    pending.add(item);
  }

  void queueCredit(Json item) {
    if (!jsTruthy(item['label']) && !jsTruthy(item['noPair'])) {
      if (isOwnName(item['sender'])) {
        pending.add(makeMove(null, item, true));
        return;
      }
      final at = findPairPartner(item, 'spend');
      if (at >= 0) {
        pending[at] = makeMove(pending[at], item, false);
        return;
      }
    }
    pending.add(item);
  }

  bool queuePendingTxn(CaptureData d) {
    final texts = captureTexts(d.title, d.text);
    final whole = normNotifText(texts.join(' '));
    if (kTxnFailedDeny.hasMatch(whole)) return false;
    if (kTxnCreditCue.hasMatch(whole) && !kTxnSelfOutCue.hasMatch(whole)) {
      return false;
    }
    TxnSpend? parsed;
    for (final t in texts) {
      parsed = parseBankText(t, d.pkg);
      if (parsed != null) break;
    }
    if (parsed == null) return false;
    final at = captureTime(d);
    final dupe = pendingSpends().any(
      (p) =>
          p['providerId'] == parsed!.providerId &&
          jsNumber(p['amount']) == parsed.amount &&
          p['merchant'] == parsed.merchant &&
          (at - jsNumber(p['createdAt'])).abs() < _dupWindowMs,
    );
    if (dupe) return false;
    queueDebit({
      'id': newId(),
      'createdAt': at,
      'raw': d.text,
      'pkg': d.pkg,
      'amount': parsed.amount,
      'merchant': parsed.merchant,
      'providerId': parsed.providerId,
      'providerName': parsed.providerName,
      'country': parsed.country,
      'currency': parsed.currency,
      'transfer': parsed.transfer,
    });
    return true;
  }

  bool queueIncomingCredit(CaptureData d) {
    if (providerForPackage(d.pkg) == null) return false;
    TxnCredit? parsed;
    for (final t in captureTexts(d.title, d.text)) {
      parsed = parseIncomingCredit(t, d.pkg);
      if (parsed != null) break;
    }
    if (parsed == null) return false;
    final at = captureTime(d);
    final item = <String, dynamic>{
      'id': newId(),
      'kind': 'income',
      'createdAt': at,
      'raw': d.text,
      'pkg': d.pkg,
      'amount': parsed.amount,
      'sender': parsed.sender,
      'label': parsed.label,
      'providerId': parsed.providerId,
      'providerName': parsed.providerName,
      'currency': parsed.currency.isEmpty ? 'MYR' : parsed.currency,
    };
    final dup =
        pendingCredits().any(
          (p) =>
              pendingSource(p) == pendingSource(item) &&
              _same(p['amount'], item['amount']) &&
              (at - jsNumber(p['createdAt'])).abs() < _dupWindowMs,
        ) ||
        pending.any(
          (p) =>
              p['kind'] == 'split-match' &&
              _same(p['amount'], item['amount']) &&
              (at - jsNumber(p['createdAt'])).abs() < _dupWindowMs,
        );
    if (dup) return false;
    queueCredit(item);
    return true;
  }

  /// A credit that settles an open split request (queueIncomingTransfer).
  bool queueIncomingTransfer(CaptureData d) {
    final match = matchSplit;
    if (match == null) return false;
    TxnCredit? parsed;
    for (final t in captureTexts(d.title, d.text)) {
      parsed = parseIncomingTransfer(t, d.pkg);
      if (parsed != null) break;
    }
    if (parsed == null) return false;
    final res = match(parsed);
    if (res == null || res.status == 'none' || res.matches.isEmpty) {
      return false;
    }
    final at = captureTime(d);
    Object? firstOf(Json p) {
      final c = p['candidates'];
      if (c is List && c.isNotEmpty) return c.first;
      final m = p['matches'];
      return m is List && m.isNotEmpty && m.first is Map
          ? (m.first as Map)['personId']
          : null;
    }

    final top = res.matches.first['personId'];
    final dupe = pending.any(
      (p) =>
          p['kind'] == 'split-match' &&
          (jsNumber(p['amount']) - parsed!.amount).abs() < 0.005 &&
          firstOf(p) != null &&
          '${firstOf(p)}' == '$top' &&
          (at - jsNumber(p['createdAt'])).abs() < _dupWindowMs,
    );
    if (dupe) return false;
    pending.add({
      'id': newId(),
      'kind': 'split-match',
      'createdAt': at,
      'raw': d.text,
      'pkg': d.pkg,
      'amount': parsed.amount,
      'sender': parsed.sender,
      'currency': parsed.currency.isEmpty ? 'MYR' : parsed.currency,
      'providerId': parsed.providerId,
      'providerName': parsed.providerName,
      'match': res.status,
      'via': res.via.isEmpty ? 'amount' : res.via,
      'matches': [
        for (final m in res.matches)
          {
            'personId': m['personId'],
            'name': m['name'],
            'title': m['title'],
            'remaining': m['remaining'],
          },
      ],
      'candidates': [for (final m in res.matches) m['personId']],
    });
    return true;
  }

  /// The rules: split settling, money in, money out (captureByRules).
  bool captureByRules(CaptureData d) {
    if (captureTexts(
      d.title,
      d.text,
    ).any((t) => kCaptureDeny.hasMatch(t) || kTxnFailedDeny.hasMatch(t))) {
      return false;
    }
    if (queueIncomingTransfer(d)) return true;
    if (queueIncomingCredit(d)) return true;
    return queuePendingTxn(d);
  }

  /* ---------- the outcome log (Check auto-capture) ---------- */

  Map<String, String> fingerprint() => {
    for (final p in pending)
      jsString(p['id']): jsString(p['kind']).isEmpty
          ? 'spend'
          : jsString(p['kind']),
  };

  String became(Map<String, String> before) {
    for (final p in pending) {
      final k = jsString(p['kind']).isEmpty ? 'spend' : jsString(p['kind']);
      final was = before[jsString(p['id'])];
      if (was == null || was != k) {
        return switch (k) {
          'move' => 'move',
          'income' => 'income',
          'split-match' => 'split repayment',
          _ => 'spend',
        };
      }
    }
    return 'queued';
  }

  static String whyNot(CaptureData d) {
    final texts = captureTexts(d.title, d.text);
    if (texts.any((t) => kCaptureDeny.hasMatch(t))) {
      return 'dropped: OTP / security';
    }
    if (texts.any((t) => kTxnFailedDeny.hasMatch(t))) {
      return 'dropped: failed / declined';
    }
    if (texts.every(isLikelyPromo)) return 'dropped: promo';
    if (providerForPackage(d.pkg) == null) return 'dropped: app not known';
    return 'no rule matched (AI / entity reader next)';
  }

  void noteOutcome(CaptureData d, String became) {
    final diag = coerceCaptureDiag(st['captureDiag']);
    final items = (diag['items'] as List)
      ..add({'p': d.pkg, 't': d.postedAt, 'at': _nowMs, 'became': became});
    if (items.length > kCaptureDiagMax) {
      items.removeRange(0, items.length - kCaptureDiagMax);
    }
    st['captureDiag'] = diag;
  }

  /* ---------- the cards' buttons ---------- */

  Json? byId(String id) {
    for (final p in pending) {
      if (p['id'] == id) return p;
    }
    return null;
  }

  void dismiss(String id) => pending.removeWhere((x) => x['id'] == id);

  /// The wallet an alert's app belongs to (walletForPkg).
  Json? walletForPkg(Object? pkg0) {
    final pkg = jsString(pkg0);
    if (pkg.isEmpty) return null;
    final prov = providerForPackage(pkg);
    final hits = [
      for (final w in activeWallets(st))
        if ((w['apps'] is List ? w['apps'] as List : const []).any(
          (a) =>
              a == pkg ||
              (a is String && pkg.startsWith(a)) ||
              (prov != null && prov.packages.contains(a)),
        ))
          w,
    ];
    for (final w in hits) {
      if (jsTruthy(w['alertDefault'])) return w;
    }
    return hits.isEmpty ? null : hits.first;
  }

  /// "Add": the spend booked today (acceptPending).
  Json? acceptSpend(String id) {
    final p = byId(id);
    if (p == null) return null;
    final cat = _firstSet([p['category'], p['providerName']]);
    final entry = <String, dynamic>{
      'id': newId(),
      'createdAt': _nowMs,
      'kind': 'expense',
      'date': dayIso(now()),
      'amount': p['amount'],
      'category': cat.isEmpty ? 'Card' : cat,
      'note': jsString(p['merchant']),
    };
    final w = walletForPkg(p['pkg']);
    if (w != null) entry['walletId'] = w['id'];
    if (st['dailyExpenses'] is! List) st['dailyExpenses'] = <Json>[];
    (st['dailyExpenses'] as List).add(entry);
    dismiss(id);
    return entry;
  }

  /// Money in: a one-off income row, never copied on (acceptIncomePending).
  Json? acceptIncome(String id) {
    final p = byId(id);
    if (p == null) return null;
    final created = jsNumber(p['createdAt']);
    final d = created > 0
        ? DateTime.fromMillisecondsSinceEpoch(created.toInt())
        : now();
    final iso = dayIso(d);
    final prov = providerById(jsString(p['providerId']));
    final from = _firstSet([
      prov?.short,
      prov?.name,
      p['providerName'],
      'Bank',
    ]);
    final label = jsString(p['label']);
    final sender = jsString(p['sender']);
    final row = <String, dynamic>{
      'id': newId(),
      'name': label.isNotEmpty
          ? '$label${sender.isNotEmpty ? ' — $sender' : ' · $from'}'
          : (sender.isNotEmpty ? 'From $sender' : 'Money in · $from'),
      'amount': p['amount'],
      'month': iso.substring(0, 7),
      'day': int.parse(iso.substring(8, 10)),
      'repeatNext': false,
      'category': label.isNotEmpty ? label : 'Money in',
      'note': jsString(p['providerName']),
    };
    final w = walletForPkg(p['pkg']);
    if (w != null) row['walletId'] = w['id'];
    if (st['income'] is! List) st['income'] = <Json>[];
    (st['income'] as List).add(row);
    dismiss(id);
    return row;
  }

  /// A confirmed move books nothing but a wallet move when the wallets are
  /// known (acceptMove + walletBookCaptureMove).
  Json? acceptMove(String id) {
    final p = byId(id);
    Json? moved;
    if (p != null && p['kind'] == 'move') {
      final from = walletForPkg(
        p['from'] is Map ? (p['from'] as Map)['pkg'] : null,
      );
      final to = walletForPkg(p['to'] is Map ? (p['to'] as Map)['pkg'] : null);
      if ((from != null || to != null) &&
          !(from != null && to != null && from['id'] == to['id'])) {
        final created = jsNumber(p['createdAt']);
        final at = created > 0
            ? DateTime.fromMillisecondsSinceEpoch(created.toInt())
            : now();
        final who = _firstSet([
          p['from'] is Map ? (p['from'] as Map)['merchant'] : null,
          p['to'] is Map ? (p['to'] as Map)['sender'] : null,
        ]);
        final r = walletMove(
          st,
          now(),
          from: jsString(from?['id']),
          to: jsString(to?['id']),
          amount: jsNumStr(jsNumber(p['amount'])),
          date: dayIso(at),
          note: who,
          newId: newId,
        );
        if (r is WalletMoved) moved = r.move;
      }
    }
    dismiss(id);
    return moved;
  }

  /// "Not a move": back to its halves, kept apart from now on (splitMove).
  void splitMove(String id) {
    final i = pending.indexWhere((x) => x['id'] == id);
    if (i < 0 || pending[i]['kind'] != 'move') return;
    final m = pending[i];
    final parts = [
      for (final x in [m['from'], m['to']])
        if (x is Map) {...x.cast<String, dynamic>(), 'noPair': true},
    ];
    pending.replaceRange(i, i + 1, parts);
  }

  /// "This is my account": remember the name, and turn waiting transfers
  /// to it into moves (markOwnAccount). Returns the name saved.
  String markOwnAccount(String id) {
    final p = byId(id);
    if (p == null) return '';
    final name = normOwnName(
      p['kind'] == 'income' ? p['sender'] : p['merchant'],
    );
    if (name.isEmpty) return '';
    st['ownAccounts'] = coerceOwnAccounts([...ownAccounts, name]);
    final list = pending;
    for (var i = 0; i < list.length; i++) {
      final x = list[i];
      if (!jsTruthy(x['kind']) &&
          jsTruthy(x['transfer']) &&
          normOwnName(x['merchant']) == name) {
        list[i] = makeMove(x, null, true);
      } else if (x['kind'] == 'income' &&
          !jsTruthy(x['label']) &&
          normOwnName(x['sender']) == name) {
        list[i] = makeMove(null, x, true);
      }
    }
    return name;
  }

  void removeOwnAccount(String name) {
    st['ownAccounts'] = ownAccounts.where((n) => n != name).toList();
  }

  /// What a card shows now: a lone transfer out waits, out of sight, for
  /// its other half (PENDING_HOLD_MS).
  List<Json> visible() => [
    for (final p in pending)
      if (!(!jsTruthy(p['kind']) &&
          jsTruthy(p['transfer']) &&
          !jsTruthy(p['noPair']) &&
          _nowMs - jsNumber(p['createdAt']) < kPendingHoldMs))
        p,
  ];
}

String _firstSet(List<Object?> xs) {
  for (final x in xs) {
    if (x is String && x.isNotEmpty) return x;
  }
  return '';
}

/// One queued quick-add entry (widget, shade, Siri) → a pending spend
/// (quickAddToPending), or null for a malformed one.
Json? quickAddToPending(
  Json st,
  Object? entry, {
  required String id,
  required int nowMs,
  required String Function(String) tr,
}) {
  if (entry is! Map) return null;
  final amount = jsNumber(entry['a']);
  if (!amount.isFinite || amount <= 0) return null;
  String s(Object? v) => v is String ? v.trim() : '';
  final merchant = s(entry['c']);
  final cat = s(entry['cat']);
  final hint = s(entry['w']);
  Json? wallet;
  if (hint.isNotEmpty && st['wallets'] is List) {
    for (final w in st['wallets'] as List) {
      if (w is Map &&
          w['name'] is String &&
          (w['name'] as String).trim().toLowerCase() == hint.toLowerCase()) {
        wallet = w.cast<String, dynamic>();
        break;
      }
    }
  }
  final ts = jsNumber(entry['t']);
  final meta = [
    merchant.isNotEmpty ? merchant : cat,
    hint,
  ].where((x) => x.isNotEmpty).toList();
  final out = <String, dynamic>{
    'id': id,
    'createdAt': ts.isFinite && ts > 0 ? ts.toInt() : nowMs,
    'raw': '',
    'pkg': '',
    'amount': (amount * 100).round() / 100,
    'merchant': merchant.isNotEmpty ? merchant : cat,
    'providerId': 'quick-add',
    'providerName': entry['s'] == 'shortcut'
        ? (meta.isNotEmpty
              ? '${tr('Shortcut')} · ${meta.join(' · ')}'
              : 'Siri & Shortcuts')
        : (merchant.isNotEmpty
              ? '${tr('Quick add')} · $merchant'
              : tr('Quick add')),
    'country': 'MY',
    'currency': jsString(st['currency']).isEmpty ? 'MYR' : st['currency'],
  };
  if (cat.isNotEmpty) out['category'] = cat;
  if (wallet != null) out['walletId'] = wallet['id'];
  return out;
}
