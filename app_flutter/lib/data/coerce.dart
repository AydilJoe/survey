// The web app's shape checks (the coerce* functions in app/*.js), so a
// record read from a CSV, a backup or another device comes out exactly as
// the web app would keep it: a bad field falls back to its default, a bad
// record is dropped, and nothing else is lost.
import 'dart:math';

import '../split/split_mine.dart' show coerceOnlyMine;
import 'js.dart';
import 'state.dart';
import 'web_tables.g.dart';

Json? _obj(Object? v) => v is Map ? Map<String, dynamic>.from(v) : null;
List<dynamic> _arr(Object? v) => v is List ? v : const [];
String _cut(String s, int max) => s.length > max ? s.substring(0, max) : s;
List<T> _last<T>(List<T> l, int n) =>
    l.length > n ? l.sublist(l.length - n) : l;
double _nonNeg(Object? v) {
  final n = jsNumber(v);
  return n.isFinite && n >= 0 ? n : 0;
}

final _ws = RegExp(r'\s+');

/// splitText: one line, trimmed, at most [max] characters.
String oneLine(Object? v, int max) =>
    _cut(jsString(v).replaceAll(_ws, ' ').trim(), max);

double round2(Object? v) {
  final n = jsNumber(v);
  return jsRound((n.isFinite ? n : 0) * 100) / 100;
}

/// Everything here that makes a fresh id or reads the clock does it through
/// one [Coercer], so tests can pin both.
class Coercer {
  Coercer({required this.now, Random? random, this.region = 'MY'})
    : random = random ?? Random.secure();

  final DateTime now;
  final Random random;

  /// The phone's country (regionCountry): picks the tax rules when the
  /// vault hasn't chosen any.
  final String region;

  String newId() => uid(random);
  String get today => dayIso(now);
  String get thisMonth => monthIso(now);
  int get nowMs => now.millisecondsSinceEpoch;

  /* ---------- shariah (script.js) ---------- */

  static Json emptyShariah() => {
    'enabled': false,
    'zakatEnabled': false,
    'nisabBasis': 'gold',
    'goldPrice': 0,
    'silverPrice': 0,
    'customNisab': 0,
    'otherAssets': 0,
    'deductibles': 0,
    'includeSavings': true,
    'haulStart': '',
    'history': <Json>[],
  };

  Json coerceShariah(Object? raw) {
    final s = _obj(raw) ?? {};
    return {
      'enabled': jsTruthy(s['enabled']),
      'zakatEnabled': jsTruthy(s['zakatEnabled']),
      'nisabBasis': const ['gold', 'silver', 'custom'].contains(s['nisabBasis'])
          ? s['nisabBasis']
          : 'gold',
      'goldPrice': _nonNeg(s['goldPrice']),
      'silverPrice': _nonNeg(s['silverPrice']),
      'customNisab': _nonNeg(s['customNisab']),
      'otherAssets': _nonNeg(s['otherAssets']),
      'deductibles': _nonNeg(s['deductibles']),
      'includeSavings': s['includeSavings'] != false,
      'haulStart': isIsoDay(s['haulStart']) ? s['haulStart'] : '',
      'history': [
        for (final h in _arr(s['history']))
          if (h is Map &&
              isIsoDay(jsString(h['date'])) &&
              jsNumber(h['amount']).isFinite)
            {
              'id': h['id'] is String ? h['id'] : newId(),
              'date': h['date'],
              'amount': jsNumber(h['amount']),
            },
      ],
    };
  }

  /* ---------- investments (investments.js) ---------- */

  static const investmentAccounts = [
    'ASB',
    'EPF',
    'Tabung Haji',
    'FD',
    'Unit trust',
    'Shares',
    'Gold',
    'PRS',
    'Other',
  ];

  Json coerceInvestment(Object? raw) {
    final h = _obj(raw) ?? {};
    final kind = h['kind'] == 'units' ? 'units' : 'balance';
    final account = investmentAccounts.contains(h['account'])
        ? h['account'] as String
        : 'Other';
    bool dated(Object? x, String key) =>
        x is Map && isIsoDay(x['date']) && jsNumber(x[key]).isFinite;
    final byDate = <String, Json>{};
    for (final v in _arr(h['valuations'])) {
      if (!dated(v, 'value')) continue;
      final m = v as Map;
      final date = m['date'] as String;
      // A later row for the same day replaces the earlier one in place, the
      // way a JavaScript Map keeps the first insertion's position.
      byDate[date] = {'date': date, 'value': jsNumber(m['value'])};
    }
    final createdAt = jsNumber(h['createdAt']);
    return {
      'id': h['id'] is String && (h['id'] as String).isNotEmpty
          ? h['id']
          : newId(),
      'name': h['name'] is String && (h['name'] as String).trim().isNotEmpty
          ? (h['name'] as String).trim()
          : 'Untitled',
      'kind': kind,
      'account': account,
      'balance': kind == 'balance' ? max(0.0, finiteOr0(h['balance'])) : 0,
      'units': kind == 'units' ? max(0.0, finiteOr0(h['units'])) : 0,
      'unitPrice': kind == 'units' ? max(0.0, finiteOr0(h['unitPrice'])) : 0,
      'costBasis': max(0.0, finiteOr0(h['costBasis'])),
      'zakatable': h['zakatable'] is bool ? h['zakatable'] : account != 'EPF',
      'expectedReturn': finiteOr0(h['expectedReturn']),
      'createdAt': createdAt.isFinite ? createdAt : nowMs,
      'flows': stableSorted<Json>([
        for (final f in _arr(h['flows']))
          if (dated(f, 'amount'))
            {'date': f['date'], 'amount': jsNumber(f['amount'])},
      ], (a, b) => byDateText(a['date'], b['date'])),
      'valuations': stableSorted<Json>(
        byDate.values,
        (a, b) => byDateText(a['date'], b['date']),
      ),
      'dividends': stableSorted<Json>([
        for (final d in _arr(h['dividends']))
          if (dated(d, 'amount'))
            {
              'date': d['date'],
              'amount': jsNumber(d['amount']),
              'reinvested': jsTruthy(d['reinvested']),
            },
      ], (a, b) => byDateText(a['date'], b['date'])),
    };
  }

  static Json emptyInvestPlan() => {
    'enabled': false,
    'currentAge': 30,
    'retireAge': 60,
    'realReturn': 4,
    'targetMonthly': 0,
    'targetPot': 0,
    'monthlyContribution': 0,
    'includeSavings': true,
  };

  Json coerceInvestPlan(Object? raw) {
    final p = _obj(raw) ?? {};
    double numOr(Object? v, num dflt) {
      if (v == null || v == '') return dflt.toDouble();
      final n = jsNumber(v);
      return n.isFinite ? n : dflt.toDouble();
    }

    double clamp(double v, num lo, num hi) =>
        min(hi.toDouble(), max(lo.toDouble(), v));
    int age(Object? v, int dflt) =>
        jsRound(clamp(numOr(v, dflt), 10, 100)).toInt();
    double money(Object? v) => max(0, numOr(v, 0));
    return {
      'enabled': jsTruthy(p['enabled']),
      'currentAge': age(p['currentAge'], 30),
      'retireAge': age(p['retireAge'], 60),
      'realReturn': clamp(numOr(p['realReturn'], 4), -10, 20),
      'targetMonthly': money(p['targetMonthly']),
      'targetPot': money(p['targetPot']),
      'monthlyContribution': money(p['monthlyContribution']),
      'includeSavings': p['includeSavings'] != false,
    };
  }

  /* ---------- tax (tax.js) ---------- */

  static const taxPacks = ['MYS', 'SGP', 'HKG', 'GLOBAL'];

  static Json emptyTax() => {
    'enabled': false,
    'pack': '',
    'year': 0,
    'spouse': false,
    'children': 0,
    'childrenPre': 0,
    'childrenTertiary': 0,
    'disabledChildren': 0,
    'disabledSelf': false,
    'disabledSpouse': false,
    'figures': <String, dynamic>{},
    'claims': <Json>[],
    'skipped': <String>[],
    'hintSeen': false,
    'introSeen': false,
    'introDays': <String>[],
    'nudges': <String, dynamic>{},
    'deltaSince': 0,
    'prompted': <String>[],
    'aiMatch': <String, dynamic>{},
    'reviews': <String, dynamic>{},
    'rules': null,
  };

  /// taxDefaultPackCode: the phone's country decides.
  String get defaultTaxPack => switch (region) {
    'MY' => 'MYS',
    'SG' => 'SGP',
    'HK' => 'HKG',
    _ => 'GLOBAL',
  };

  Map<String, List<String>> _reliefs = const {};

  Json? coerceTaxClaim(Object? raw) {
    final c = _obj(raw) ?? {};
    final amount = jsNumber(c['amount']);
    final relief = c['relief'];
    final subs = relief is String ? _reliefs[relief] : null;
    if (subs == null || !amount.isFinite || amount <= 0) return null;
    return {
      'id': c['id'] is String && (c['id'] as String).isNotEmpty
          ? c['id']
          : newId(),
      'entryId': c['entryId'] is String ? c['entryId'] : '',
      'relief': relief,
      'sub': c['sub'] is String && subs.contains(c['sub']) ? c['sub'] : '',
      'amount': jsRound(amount * 100) / 100,
      'date': isIsoDay(c['date']) ? c['date'] : today,
      'note': c['note'] is String ? _cut(c['note'] as String, 120) : '',
      'receiptId': c['receiptId'] is String ? c['receiptId'] : '',
      'docIds': [
        for (final x in _arr(c['docIds']))
          if (x is String && x.isNotEmpty) x,
      ].take(10).toList(),
    };
  }

  Json coerceTax(Object? raw) {
    final t = _obj(raw) ?? {};
    // TODO(tax): a vault's own country rules (taxCheckRules) are kept as
    // they are; checking them, and claims against them, comes with Tax.
    final rules = t['rules'] is Map ? jsonCopy(t['rules']) : null;
    final packRaw = t['pack'];
    final pack = packRaw is String && taxPacks.contains(packRaw.toUpperCase())
        ? packRaw.toUpperCase()
        : '';
    _reliefs = kTaxReliefs[pack.isNotEmpty ? pack : defaultTaxPack] ?? const {};
    final figures = <String, dynamic>{};
    final f0 = t['figures'];
    if (f0 is Map) {
      f0.forEach((y, f) {
        if (!RegExp(r'^\d{4}$').hasMatch('$y') || f is! Map) return;
        figures['$y'] = {
          'pcb': _nonNeg(f['pcb']),
          'epf': _nonNeg(f['epf']),
          'income': _nonNeg(f['income']),
        };
      });
    }
    int count(Object? v) => min(20, jsRound(_nonNeg(v)).toInt());
    Map<String, dynamic> seasons(Object? v) => {
      if (v is Map)
        for (final e in v.entries)
          if (RegExp(r'^\d{4}-(nov|final)$').hasMatch('${e.key}') &&
              jsNumber(e.value).isFinite)
            '${e.key}': e.value,
    };
    final aiRaw = t['aiMatch'];
    final aiRows = <MapEntry<String, Json>>[
      if (aiRaw is Map)
        for (final e in aiRaw.entries)
          if (e.value is Map &&
              (e.value as Map)['r'] is String &&
              (e.value as Map)['k'] is String)
            MapEntry('${e.key}', {
              'r': (e.value as Map)['r'],
              'k': (e.value as Map)['k'],
              if ((e.value as Map)['s'] == 'cloud') 's': 'cloud',
            }),
    ];
    final deltaSince = jsNumber(t['deltaSince']);
    return {
      'enabled': jsTruthy(t['enabled']),
      'pack': pack,
      'year': RegExp(r'^\d{4}$').hasMatch(jsString(t['year']))
          ? jsNumber(t['year']).toInt()
          : 0,
      'spouse': jsTruthy(t['spouse']),
      'children': count(t['children']),
      'childrenPre': count(t['childrenPre']),
      'childrenTertiary': count(t['childrenTertiary']),
      'disabledChildren': count(t['disabledChildren']),
      'disabledSelf': jsTruthy(t['disabledSelf']),
      'disabledSpouse': jsTruthy(t['disabledSpouse']),
      'figures': figures,
      'claims': [for (final c in _arr(t['claims'])) ?coerceTaxClaim(c)],
      'skipped': _last([
        for (final x in _arr(t['skipped']))
          if (x is String) x,
      ], 500),
      'hintSeen': jsTruthy(t['hintSeen']),
      'introSeen': jsTruthy(t['introSeen']),
      'introDays': _last([
        for (final x in _arr(t['introDays']))
          if (isIsoDay(jsString(x))) x,
      ], 10),
      'nudges': seasons(t['nudges']),
      'deltaSince': deltaSince.isFinite ? deltaSince : 0,
      'prompted': _last([
        for (final x in _arr(t['prompted']))
          if (x is String) x,
      ], 500),
      'reviews': seasons(t['reviews']),
      'scans': _last([
        for (final x in _arr(t['scans']))
          if (x is Map && x['id'] is String && x['e'] is String)
            {'id': x['id'], 'e': x['e'], 'at': finiteOr0(x['at'])},
      ], 250),
      'aiMatch': Map<String, dynamic>.fromEntries(_last(aiRows, 600)),
      'rules': rules,
    };
  }

  /* ---------- split (split.js, split-recurring.js) ---------- */

  static Json emptySplit() => {
    'out': <Json>[],
    'in': <Json>[],
    'names': <String>[],
    'me': '',
    'payTo': <Json>[],
    'payToEnabled': false,
    'relayOff': false,
    'relayNotifyOff': false,
    'meAsked': false,
    'recurring': <Json>[],
  };

  List<Json> coerceSplitPayRows(Object? raw) {
    final src = raw is List ? raw : (jsTruthy(raw) ? [raw] : const []);
    final rows = <Json>[];
    for (final r in src) {
      if (rows.length >= 4) break;
      Object? label = '', value = '', walletId = '';
      if (r is List) {
        label = r.isNotEmpty ? r[0] : null;
        value = r.length > 1 ? r[1] : null;
        walletId = r.length > 2 && jsTruthy(r[2]) ? r[2] : '';
      } else if (r is Map) {
        label = r['label'];
        value = r['value'];
        walletId = jsTruthy(r['walletId']) ? r['walletId'] : '';
      } else {
        value = r;
      }
      final l = oneLine(label, 20);
      final v = oneLine(value, 40);
      final w = walletId is String ? _cut(walletId.trim(), 40) : '';
      if (v.isEmpty) continue;
      rows.add({'label': l, 'value': v, if (w.isNotEmpty) 'walletId': w});
    }
    return rows;
  }

  Json coerceSplitPerson(Object? raw) {
    final p = _obj(raw) ?? {};
    final repayments = stableSorted<Json>([
      for (final r in _arr(p['repayments']))
        if (r is Map && isIsoDay(r['date']) && jsNumber(r['amount']).isFinite)
          {
            'date': r['date'],
            'amount': max(0.0, jsNumber(r['amount'])),
            if (r['walletId'] is String &&
                (r['walletId'] as String).trim().isNotEmpty)
              'walletId': _cut((r['walletId'] as String).trim(), 40),
          },
    ], (a, b) => byDateText(a['date'], b['date']));
    final pk = p['pk'];
    return {
      'id': p['id'] is String && (p['id'] as String).isNotEmpty
          ? p['id']
          : newId(),
      'name': _orElse(oneLine(p['name'], 40), 'Someone'),
      'amount': max(0.0, finiteOr0(p['amount'])),
      'note': oneLine(p['note'], 140),
      'status': const ['open', 'settled', 'cancelled'].contains(p['status'])
          ? p['status']
          : 'open',
      'settledDate': isIsoDay(p['settledDate']) ? p['settledDate'] : '',
      'repayments': repayments,
      'pk': pk is String && RegExp(r'^[A-Za-z0-9_-]{6,24}$').hasMatch(pk)
          ? pk
          : '',
    };
  }

  Json? coerceSplitRelay(Object? raw, {required bool own}) {
    final r = _obj(raw);
    if (r == null || r['id'] is! String || r['key'] is! String) return null;
    if (!RegExp(r'^([A-Za-z0-9_-]{16})([A-Za-z0-9_-]{22})$')
        .hasMatch('${r['id']}${r['key']}')) {
      return null;
    }
    if (!own) return {'id': r['id'], 'key': r['key']};
    final claims = <String, dynamic>{};
    final c0 = r['claims'];
    if (c0 is Map) {
      c0.forEach((pid, c) {
        if (c is! Map) return;
        claims['$pid'] = {
          'a': max(0.0, finiteOr0(c['a'])),
          'd': isIsoDay(c['d']) ? c['d'] : today,
          'fr': oneLine(c['fr'], 40),
        };
      });
    }
    final token = r['token'];
    return {
      'id': r['id'],
      'key': r['key'],
      'token': token is String && RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(token)
          ? token
          : '',
      'h': r['h'] is String ? r['h'] : '',
      'seen': _last([
        for (final x in _arr(r['seen']))
          if (x is String) x,
      ], 120),
      'claims': claims,
      'rem': isIsoDay(r['rem']) ? r['rem'] : '',
      'photo': jsTruthy(r['photo']),
    };
  }

  Json? coerceSplitPick(Object? raw) {
    final r = _obj(raw);
    if (r == null) return null;
    final items = [
      for (final it in _arr(r['items']).take(60))
        {
          'n': _orElse(oneLine(it is Map ? it['n'] : null, 40), 'Item'),
          'p': max(0.0, round2(it is Map ? it['p'] : null)),
        },
    ].where((it) => (it['p'] as double) > 0).toList();
    List<int> idx(Object? list) {
      final seen = <int>{};
      for (final x in _arr(list)) {
        final n = jsNumber(x);
        if (n.isFinite &&
            n == n.truncateToDouble() &&
            n >= 0 &&
            n < items.length) {
          seen.add(n.toInt());
        }
      }
      return seen.toList();
    }

    final picks = <String, dynamic>{};
    final p0 = r['picks'];
    if (p0 is Map) {
      p0.forEach((k, v) {
        if (!RegExp(r'^[A-Za-z0-9_-]{6,24}$').hasMatch('$k') || v is! Map) {
          return;
        }
        picks['$k'] = {
          'n': _orElse(oneLine(v['n'], 40), 'Someone'),
          'it': idx(v['it']),
          'at': max(0.0, finiteOr0(v['at'])),
        };
      });
    }
    return {
      'items': items,
      'charges': max(0.0, round2(r['charges'])),
      'cm': r['cm'] == 'proportional' ? 'proportional' : 'equal',
      'mine': idx(r['mine']),
      'picks': picks,
      'done': jsTruthy(r['done']),
    };
  }

  Json coerceSplitOut(Object? raw) {
    final r = _obj(raw) ?? {};
    final people = <Json>[
      for (final x in _arr(r['people'])) coerceSplitPerson(x),
    ];
    final summed = people.fold<double>(
      0,
      (s, p) => s + (p['amount'] as double),
    );
    final total = finiteOr0(r['total']);
    return {
      'id': r['id'] is String && (r['id'] as String).isNotEmpty
          ? r['id']
          : newId(),
      'kind': r['kind'] == 'loan' ? 'loan' : 'split',
      'title': _orElse(oneLine(r['title'], 60), 'Request'),
      'date': isIsoDay(r['date']) ? r['date'] : today,
      'note': oneLine(r['note'], 140),
      'total': total > 0 ? total : summed,
      'dueDate': isIsoDay(r['dueDate']) ? r['dueDate'] : '',
      'expenseId': r['expenseId'] is String ? r['expenseId'] : '',
      'people': people,
      'relay': coerceSplitRelay(r['relay'], own: true),
      'pick': coerceSplitPick(r['pick']),
      // Only there when it's on, so other apps' bills stay as they were.
      'onlyMine': ?coerceOnlyMine(r['onlyMine']),
    };
  }

  Json coerceSplitIn(Object? raw) {
    final r = _obj(raw) ?? {};
    return {
      'id': r['id'] is String && (r['id'] as String).isNotEmpty
          ? r['id']
          : newId(),
      'from': _orElse(oneLine(r['from'], 40), 'Someone'),
      'title': _orElse(oneLine(r['title'], 60), 'Payment request'),
      'date': isIsoDay(r['date']) ? r['date'] : today,
      'amount': max(0.0, finiteOr0(r['amount'])),
      'note': oneLine(r['note'], 140),
      'dueDate': isIsoDay(r['dueDate']) ? r['dueDate'] : '',
      'pay': coerceSplitPayRows(r['pay']),
      'status': const ['open', 'settled', 'declined'].contains(r['status'])
          ? r['status']
          : 'open',
      'settledDate': isIsoDay(r['settledDate']) ? r['settledDate'] : '',
      'expenseId': r['expenseId'] is String ? r['expenseId'] : '',
      'relay': coerceSplitRelay(r['relay'], own: false),
    };
  }

  static bool _isRsMonth(Object? v) =>
      v is String && RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(v);

  Json _rsPerson(Object? raw) {
    final p = _obj(raw) ?? {};
    final w = jsNumber(p['w']);
    return {
      'id': p['id'] is String && (p['id'] as String).isNotEmpty
          ? _cut(p['id'] as String, 24)
          : newId(),
      'name': _orElse(oneLine(p['name'], 40), 'Someone'),
      'w': w.isFinite && w > 0 ? min(10.0, w) : 1,
      'a': max(0.0, round2(p['a'])),
    };
  }

  Json _rsPlan(Object? raw) {
    final p = _obj(raw) ?? {};
    final me = _obj(p['me']) ?? {};
    final meW = jsNumber(me['w']);
    return {
      'from': _isRsMonth(p['from']) ? p['from'] : thisMonth,
      'total': max(0.0, round2(p['total'])),
      'mode': const ['equal', 'fixed', 'weight'].contains(p['mode'])
          ? p['mode']
          : 'equal',
      'me': {'w': meW.isFinite && meW > 0 ? min(10.0, meW) : 1},
      'people': [for (final x in _arr(p['people']).take(12)) _rsPerson(x)],
    };
  }

  Json _rsMonth(Object? raw) {
    final r = _obj(raw) ?? {};
    return {
      's': r['s'] == 'skipped' ? 'skipped' : 'sent',
      'total': max(0.0, round2(r['total'])),
      'mine': max(0.0, round2(r['mine'])),
      'recId': r['recId'] is String ? r['recId'] : '',
      'expenseId': r['expenseId'] is String ? r['expenseId'] : '',
      'shares': [
        for (final x in _arr(r['shares']).take(12))
          {
            'pid': x is Map && x['pid'] is String ? x['pid'] : '',
            'id': x is Map && x['id'] is String ? x['id'] : '',
            'name': _orElse(
              oneLine(x is Map ? x['name'] : null, 40),
              'Someone',
            ),
            'a': max(0.0, round2(x is Map ? x['a'] : null)),
          },
      ],
    };
  }

  /// coerceRecurring (split-recurring.js): one recurring split.
  Json coerceRecurring(Object? raw) {
    final r = _obj(raw) ?? {};
    final plans = stableSorted<Json>([
      for (final p in _arr(r['plans'])) _rsPlan(p),
    ], (a, b) => byDateText(a['from'], b['from']));
    final startMonth = _isRsMonth(r['startMonth'])
        ? r['startMonth']
        : (plans.isNotEmpty ? plans.first['from'] : thisMonth);
    if (plans.isEmpty) plans.add(_rsPlan({'from': startMonth}));
    final months = <String, dynamic>{};
    final m0 = r['months'];
    if (m0 is Map) {
      m0.forEach((k, v) {
        if (_isRsMonth(k)) months['$k'] = _rsMonth(v);
      });
    }
    final day = jsRound(jsNumber(r['dueDay']));
    final createdAt = jsNumber(r['createdAt']);
    return {
      'id': r['id'] is String && (r['id'] as String).isNotEmpty
          ? r['id']
          : newId(),
      'name': _orElse(oneLine(r['name'], 40), 'Bill'),
      'variable': jsTruthy(r['variable']),
      'dueDay': day >= 1 && day <= 31 ? day.toInt() : 1,
      'startMonth': startMonth,
      'endMonth': _isRsMonth(r['endMonth']) ? r['endMonth'] : '',
      'paused': jsTruthy(r['paused']),
      'ended': jsTruthy(r['ended']),
      'plans': plans,
      'months': months,
      'createdAt': createdAt.isFinite ? createdAt : nowMs,
    };
  }

  Json coerceSplit(Object? raw) {
    final s = _obj(raw) ?? {};
    final names = <String>[];
    for (final n in _arr(s['names'])) {
      final clean = oneLine(n, 40);
      if (clean.isNotEmpty &&
          !names.any((x) => x.toLowerCase() == clean.toLowerCase())) {
        names.add(clean);
      }
      if (names.length >= 20) break;
    }
    List<Json> each(Object? list, Json Function(Object?) fix) => [
      for (final x in _arr(list)) fix(x),
    ];
    return {
      'out': each(s['out'], coerceSplitOut),
      'in': each(s['in'], coerceSplitIn),
      'names': names,
      'me': oneLine(s['me'], 40),
      'payTo': coerceSplitPayRows(s['payTo']),
      'payToEnabled': jsTruthy(s['payToEnabled']),
      'relayOff': jsTruthy(s['relayOff']),
      'relayNotifyOff': jsTruthy(s['relayNotifyOff']),
      'meAsked': jsTruthy(s['meAsked']),
      'recurring': each(s['recurring'], coerceRecurring),
    };
  }

  /// rsRelinkExpenses: a recurring split's sent months find "your share"
  /// among the Monthly bills again.
  static void rsRelinkExpenses(Json st) {
    final split = st['split'];
    if (split is! Map || split['recurring'] is! List) return;
    final expenses = _arr(st['expenses']);
    for (final rs in split['recurring'] as List) {
      if (rs is! Map || rs['months'] is! Map) continue;
      (rs['months'] as Map).forEach((m, rec) {
        if (rec is! Map || rec['s'] != 'sent') return;
        final mine = jsNumber(rec['mine']);
        if (!(mine > 0)) return;
        for (final x in expenses) {
          if (x is! Map) continue;
          final linked = x['splitRecurringId'];
          if (x['month'] == m &&
              x['name'] == rs['name'] &&
              (finiteOr0(x['amount']) - mine).abs() < 0.005 &&
              (!jsTruthy(linked) || linked == rs['id'])) {
            x['splitRecurringId'] = rs['id'];
            x['repeatNext'] = false;
            rec['expenseId'] = x['id'];
            return;
          }
        }
      });
    }
  }

  /* ---------- wallets (wallets.js) ---------- */

  static const walletTypes = ['cash', 'bank', 'ewallet', 'card'];

  List<Json> coerceWallets(Object? list) {
    if (list is! List) return [];
    final seen = <String>{};
    final out = <Json>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final id = raw['id'] is String && (raw['id'] as String).isNotEmpty
          ? _cut(raw['id'] as String, 40)
          : newId();
      if (!seen.add(id)) continue;
      final name = _cut(
        jsString(jsTruthy(raw['name']) ? raw['name'] : '')
            .replaceAll(_ws, ' ')
            .trim(),
        40,
      );
      if (name.isEmpty) continue;
      final opening = jsNumber(raw['opening']);
      final rawApps = raw['apps'] is List
          ? raw['apps'] as List
          : (raw['app'] is String && (raw['app'] as String).trim().isNotEmpty
                ? [raw['app']]
                : const []);
      var apps = <String>{
        for (final a in rawApps)
          if (a is String && a.trim().isNotEmpty) _cut(a.trim(), 120),
      }.take(12).toList();
      var provider = raw['provider'] is String
          ? _cut((raw['provider'] as String).trim(), 40)
          : '';
      if (provider.isEmpty && apps.isNotEmpty) {
        final b = walletBrandForPkg(apps.first);
        if (b != null) {
          provider = b['id'] as String;
          apps = <String>{
            ...apps,
            ...(b['packages'] as List).cast<String>(),
          }.take(12).toList();
        }
      }
      final createdAt = jsNumber(raw['createdAt']);
      out.add({
        'id': id,
        'name': name,
        'type': walletTypes.contains(raw['type']) ? raw['type'] : 'cash',
        'provider': provider,
        'apps': apps,
        'alertDefault': jsTruthy(raw['alertDefault']),
        'opening': opening.isFinite ? round2(opening) : 0,
        'openingDate': isIsoDay(raw['openingDate'])
            ? raw['openingDate']
            : today,
        'archived': jsTruthy(raw['archived']),
        'createdAt': createdAt.isFinite ? createdAt : nowMs,
      });
    }
    return out;
  }

  List<Json> coerceWalletMoves(Object? list) {
    if (list is! List) return [];
    final out = <Json>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final amount = round2(raw['amount']);
      if (amount == 0 || !isIsoDay(raw['date'])) continue;
      final kind = raw['kind'] == 'adjust' ? 'adjust' : 'move';
      final from = raw['from'] is String ? raw['from'] as String : '';
      final to = raw['to'] is String ? raw['to'] as String : '';
      if (kind == 'move' &&
          (amount < 0 || (from.isEmpty && to.isEmpty) || from == to)) {
        continue;
      }
      if (kind == 'adjust' && to.isEmpty) continue;
      final createdAt = jsNumber(raw['createdAt']);
      out.add({
        'id': raw['id'] is String && (raw['id'] as String).isNotEmpty
            ? raw['id']
            : newId(),
        'kind': kind,
        'date': raw['date'],
        'amount': amount,
        'from': kind == 'move' ? from : '',
        'to': to,
        'note': _cut(jsString(jsTruthy(raw['note']) ? raw['note'] : ''), 80),
        'createdAt': createdAt.isFinite ? createdAt : nowMs,
      });
    }
    return out;
  }

  /* ---------- the rest ---------- */

  static Json emptyKiraStats() => {
    'voiceLogged': 0,
    'receiptsRead': 0,
    'splitsMatched': 0,
    'day12Dismissed': false,
  };

  static Json emptyStreak() => {
    'enabled': true,
    'reminder': true,
    'noSpendDates': <String>[],
    'activityDates': <String>[],
    'freezes': <String>[],
    'best': 0,
    'celebrated': <int>[],
  };
}

const islamicContracts = [
  'murabahah',
  'tawarruq',
  'bba',
  'aitab',
  'ijarah',
  'musharakah',
];

/// coerceDebt (script.js): brand, colour, logo and term checked; Islamic
/// rows get their contract fields; a bad extraEffect or penalty is dropped.
Json coerceDebt(Json d) {
  final out = {...d};
  final brand = out['brand'];
  if (brand is! String || brand.isEmpty || brandById(brand) == null) {
    out.remove('brand');
  }
  final color = out['color'];
  if (color is! String ||
      !RegExp(r'^#[0-9a-f]{6}$', caseSensitive: false).hasMatch(color)) {
    out.remove('color');
  }
  final image = out['image'];
  if (image is! String || !image.startsWith('data:image/')) {
    out.remove('image');
  }
  if (out['kind'] == 'installment') {
    final term = jsRound(jsNumber(out['termMonths']));
    if (term.isFinite && term > 0 && term <= 600) {
      out['termMonths'] = term.toInt();
    } else {
      out.remove('termMonths');
    }
  } else {
    out.remove('termMonths');
  }
  if (!debtExtraEffects.contains(out['extraEffect'])) {
    out.remove('extraEffect');
  }
  final pen = debtLockInPenaltyPct(out);
  if (pen > 0) {
    out['lockInPenaltyPct'] = pen;
  } else {
    out.remove('lockInPenaltyPct');
  }
  if (out['kind'] != 'islamic') return out;
  return {
    ...out,
    'contract': islamicContracts.contains(out['contract'])
        ? out['contract']
        : 'murabahah',
    'principal': _nonNeg(out['principal']),
    'totalProfit': _nonNeg(out['totalProfit']),
    'tenureMonths': max(0, jsRound(_nonNeg(out['tenureMonths'])).toInt()),
    'apr': 0,
  };
}

String _orElse(String s, String fallback) => s.isEmpty ? fallback : s;

/* ---------- brands (brands.js) ---------- */

Map<String, Object>? brandById(Object? id) {
  if (id is! String || id.isEmpty) return null;
  for (final b in kDebtBrands) {
    if (b['id'] == id) return b;
  }
  return null;
}

/// brandGuess: the brand whose longest alias the name contains.
String brandGuess(Object? name) {
  final s = jsString(name).toLowerCase();
  if (s.trim().isEmpty) return '';
  String hit = '';
  var hitLen = 0;
  for (final b in kDebtBrands) {
    for (final alias in (b['match'] as List).cast<String>()) {
      if (s.contains(alias) && alias.length > hitLen) {
        hit = b['id'] as String;
        hitLen = alias.length;
      }
    }
  }
  return hit;
}

Map<String, Object>? walletBrandForPkg(String pkg) {
  if (pkg.isEmpty) return null;
  for (final b in kWalletBrands) {
    final packages = (b['packages'] as List).cast<String>();
    if (packages.any((q) => pkg == q || pkg.startsWith(q))) return b;
  }
  return null;
}

/* ---------- Kira's corrections, Home cards, own accounts, streak ---------- */

Json coerceVoiceLearn(Object? raw) {
  if (raw is! Map) return {};
  final rows = <MapEntry<String, Json>>[];
  raw.forEach((k, v) {
    if (k is! String || k.trim().isEmpty || k.length > 60 || v is! Map) return;
    final kind = v['kind'];
    if (kind != 'income' && kind != 'expense') return;
    final cat = v['category'];
    final at = jsNumber(v['at']);
    rows.add(
      MapEntry(k, {
        'kind': kind,
        'category': kind == 'income'
            ? 'Income'
            : (cat is String && cat.trim().isNotEmpty
                  ? _cut(cat.trim(), 40)
                  : 'Others'),
        'at': at.isFinite ? at : 0,
      }),
    );
  });
  final sorted = stableSorted<MapEntry<String, Json>>(
    rows,
    (a, b) => ((b.value['at'] as num) - (a.value['at'] as num)).sign.toInt(),
  );
  return Map.fromEntries(sorted.take(200));
}

const homeCardIds = [
  'hero',
  'today',
  'upcoming',
  'cats',
  'tax',
  'debts',
  'goal',
  'report',
  'wallets',
  'pools',
  'streak',
  'owed',
  'networth',
];

Json? coerceHomeLayout(Object? raw) {
  if (raw is! Map || raw['cards'] is! List) return null;
  final seen = <String>{};
  final cards = <Json>[];
  for (final c in (raw['cards'] as List).take(40)) {
    if (c is! Map || c['id'] is! String || !homeCardIds.contains(c['id'])) {
      continue;
    }
    final out = <String, dynamic>{'id': c['id']};
    if (c['id'] == 'goal') {
      final opts = c['opts'];
      final g =
          opts is Map &&
              opts['goalId'] is String &&
              (opts['goalId'] as String).length <= 80
          ? opts['goalId'] as String
          : '';
      if (g.isNotEmpty) out['opts'] = {'goalId': g};
    }
    final key = out['id'] == 'goal'
        ? 'goal:${(out['opts'] as Map?)?['goalId'] ?? ''}'
        : out['id'] as String;
    if (!seen.add(key)) continue;
    cards.add(out);
  }
  if (!seen.contains('hero')) cards.insert(0, {'id': 'hero'});
  return {'v': 1, 'cards': cards};
}

String normOwnName(Object? s) => _cut(
  jsString(jsTruthy(s) ? s : '').replaceAll(_ws, ' ').trim().toUpperCase(),
  60,
);

List<String> coerceOwnAccounts(Object? list) {
  if (list is! List) return [];
  return <String>{for (final x in list) normOwnName(x)}
      .where((s) => s.isNotEmpty)
      .take(30)
      .toList();
}

const streakMilestones = [7, 14, 30, 60, 100, 365];

List<String> _streakDates(Object? list) {
  final seen = <String>{};
  for (final raw in _arr(list)) {
    final s = raw is String ? raw.trim() : '';
    if (isIsoDay(s)) seen.add(s);
  }
  return seen.toList()..sort();
}

Json coerceStreak(Object? raw) {
  final s = _obj(raw) ?? {};
  final best = jsNumber(s['best']);
  final celebrated = <int>{
    for (final n in _arr(s['celebrated']))
      if (jsNumber(n).isFinite) jsNumber(n).floor(),
  }.where(streakMilestones.contains).toList()..sort();
  return {
    'enabled': s['enabled'] != false,
    'reminder': s['reminder'] != false,
    'noSpendDates': _streakDates(s['noSpendDates']),
    'activityDates': _streakDates(s['activityDates']),
    'freezes': _streakDates(s['freezes']),
    'best': best.isFinite && best > 0 ? best.floor() : 0,
    'celebrated': celebrated,
  };
}
