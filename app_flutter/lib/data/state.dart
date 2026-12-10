// The vault's state: the web app's JSON object, kept as JSON.
//
// The Flutter app reads and writes the very same object the web app keeps in
// its encrypted vault (emptyState / coerceState in app/script.js), so a
// backup, a CSV, or the Capacitor app's own vault opens here unchanged, and
// every field the Flutter app doesn't know yet survives a save untouched.
// Typed getters cover the fields the screens use; figures stay in ringgit as
// the web stores them (doubles), and only the UI turns them into sen.
import 'dart:math';

typedef Json = Map<String, dynamic>;

const payoffStrategies = ['avalanche', 'snowball', 'cfi', 'hybrid'];
const debtExtraEffects = [
  'reduces_interest',
  'full_settlement_only',
  'no_savings',
];

/// A number the way the web reads one: `Number(x) || 0`.
double numOf(Object? v) {
  if (v is num) return v.isFinite ? v.toDouble() : 0;
  if (v is String) {
    final p = double.tryParse(v.trim());
    return p != null && p.isFinite ? p : 0;
  }
  if (v is bool) return v ? 1 : 0;
  return 0;
}

String normalizePayoffStrategy(Object? v) =>
    payoffStrategies.contains(v) ? v as String : 'avalanche';

/// "2026-05" for a date.
String monthIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

/// "2026-05-07" for a date.
String dayIso(DateTime d) =>
    '${monthIso(d)}-${d.day.toString().padLeft(2, '0')}';

/// "2026-05-07" -> "2026-05".
String monthOf(Object? date) =>
    date is String && date.length >= 7 ? date.substring(0, 7) : '';

/// The month [delta] months from [iso].
String shiftMonth(String iso, int delta) {
  final parts = iso.split('-');
  final y = int.parse(parts[0]), m = int.parse(parts[1]);
  return monthIso(DateTime(y, m + delta, 1));
}

class DuitfulState {
  DuitfulState(this.raw);

  /// The whole object, as stored. Screens change it through the methods
  /// below; anything else in it is carried as is.
  final Json raw;

  factory DuitfulState.empty() => DuitfulState(emptyStateJson());

  /// Repairs what a broken field or record would break, like coerceState:
  /// one bad field falls back to its default, one bad record is dropped, and
  /// nothing else is lost. Unknown fields are kept.
  factory DuitfulState.coerce(Object? parsed, {DateTime? now}) {
    if (parsed is! Map) return DuitfulState.empty();
    final nowMonth = monthIso(now ?? DateTime.now());
    final out = <String, dynamic>{...emptyStateJson()};
    parsed.forEach((k, v) {
      if (k is String) out[k] = v;
    });

    List<Json> records(Object? list, Json Function(Json) fix) {
      if (list is! List) return [];
      final res = <Json>[];
      for (final x in list) {
        if (x is! Map) continue;
        try {
          res.add(fix(Map<String, dynamic>.from(x)));
        } catch (_) {}
      }
      return res;
    }

    Json monthly(Json x) => {
      ...x,
      'month': (x['month'] is String && (x['month'] as String).isNotEmpty)
          ? x['month']
          : nowMonth,
      'repeatNext': x['repeatNext'] != false,
    };

    out['income'] = records(parsed['income'], monthly);
    out['expenses'] = records(parsed['expenses'], monthly);
    out['debts'] = records(
      parsed['debts'],
      (d) => coerceDebt({'kind': 'standard', ...d}),
    );
    out['dailyExpenses'] = records(parsed['dailyExpenses'], (x) => x);
    out['savings'] = records(parsed['savings'], (x) => x);
    out['wallets'] = records(parsed['wallets'], (x) => x);
    out['walletMoves'] = records(parsed['walletMoves'], (x) => x);
    out['budgetPools'] = records(parsed['budgetPools'], (x) => x);
    out['extraMonthly'] = numOf(parsed['extraMonthly']);
    out['payoffStrategy'] = normalizePayoffStrategy(parsed['payoffStrategy']);
    final cur = parsed['currency'];
    out['currency'] = cur is String && RegExp(r'^[A-Za-z]{3}$').hasMatch(cur)
        ? cur.toUpperCase()
        : 'MYR';
    final mins = parsed['monthlyMinSums'];
    out['monthlyMinSums'] = <String, dynamic>{
      if (mins is Map)
        for (final e in mins.entries)
          if (e.key is String &&
              RegExp(r'^\d{4}-\d{2}$').hasMatch(e.key as String) &&
              _finiteNonNeg(e.value))
            e.key as String: numOf(e.value),
    };
    return DuitfulState(out);
  }

  List<Json> _list(String key) {
    final v = raw[key];
    if (v is List<Json>) return v;
    final fixed = v is List
        ? [
            for (final x in v)
              if (x is Map) Map<String, dynamic>.from(x),
          ]
        : <Json>[];
    raw[key] = fixed;
    return fixed;
  }

  List<Json> get income => _list('income');
  List<Json> get expenses => _list('expenses');
  List<Json> get debts => _list('debts');
  List<Json> get dailyExpenses => _list('dailyExpenses');
  List<Json> get savings => _list('savings');
  List<Json> get wallets => _list('wallets');

  double get extraMonthly => numOf(raw['extraMonthly']);
  String get payoffStrategy => normalizePayoffStrategy(raw['payoffStrategy']);
  String get currency => (raw['currency'] as String?) ?? 'MYR';
  Map<String, dynamic> get monthlyMinSums {
    final v = raw['monthlyMinSums'];
    if (v is Map<String, dynamic>) return v;
    final fixed = <String, dynamic>{};
    raw['monthlyMinSums'] = fixed;
    return fixed;
  }

  /// The name friends see on split requests, also used in the greeting.
  String get myName {
    final s = raw['split'];
    if (s is Map && s['me'] is String) return (s['me'] as String).trim();
    return '';
  }
}

bool _finiteNonNeg(Object? v) {
  final n = v is num ? v.toDouble() : double.tryParse('$v');
  return n != null && n.isFinite && n >= 0;
}

/// coerceDebt: Islamic rows get their three extra fields; a bad extraEffect
/// or penalty is dropped.
Json coerceDebt(Json d) {
  final out = {...d};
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
  double nn(Object? v) {
    final n = numOf(v);
    return n >= 0 ? n : 0;
  }

  const contracts = [
    'murabahah',
    'tawarruq',
    'ijarah',
    'aitab',
    'musharakah',
    'bba',
  ];
  return {
    ...out,
    'contract': contracts.contains(out['contract'])
        ? out['contract']
        : 'murabahah',
    'principal': nn(out['principal']),
    'totalProfit': nn(out['totalProfit']),
    'tenureMonths': nn(out['tenureMonths']).round(),
    'apr': 0,
  };
}

double debtLockInPenaltyPct(Json d) {
  final v = numOf(d['lockInPenaltyPct']);
  if (v <= 0) return 0;
  final r = double.parse(v.toStringAsFixed(2));
  return r > 20 ? 20 : r;
}

/// emptyState() in app/script.js: the fields every vault starts with.
Json emptyStateJson() => {
  'income': <Json>[],
  'expenses': <Json>[],
  'debts': <Json>[],
  'dailyExpenses': <Json>[],
  'savings': <Json>[],
  'investments': <Json>[],
  'budgetPools': <Json>[],
  'extraMonthly': 0,
  'payoffStrategy': 'avalanche',
  'currency': 'MYR',
  'fx': {'anchor': 'EUR', 'rates': {}, 'fetched_at': null, 'stale': false},
  'monthlyMinSums': <String, dynamic>{},
  'lastOpenedMonth': '',
  'reminders': {
    'enabled': true,
    'daysAhead': 3,
    'notifications': false,
    'lastNotified': {},
    'splitOverdue': true,
  },
  'pro': false,
  'license': null,
  'ocrUsage': {'month': '', 'scans': 0},
  'statementUsage': {'month': '', 'imports': 0},
  'statementLast': <Json>[],
  'stmtSubsOff': <String>[],
  'recapAi': null,
  'catPick': {},
  'wallets': <Json>[],
  'walletMoves': <Json>[],
  'walletLast': '',
  'pendingTxns': <Json>[],
  'ownAccounts': <String>[],
  'aiEnabled': true,
  'voiceLearn': {},
  'captureDiag': {'lastDrainAt': 0, 'items': <Json>[]},
  'aiIntroSeen': false,
  'aiIntroShownOn': '',
  'aiPlusEnabled': false,
  'aiPlusDisclosureSeen': false,
  'aiPlusPreviewedKinds': {},
  'aiSub': null,
  'purchaseId': '',
  'guideSeen': false,
  'deviceId': '',
  'lastEditedAt': '',
  'driveAutoSync': true,
  'icloudBackup': true,
  'recentSearches': <String>[],
  'lastSeenVersion': '',
  'proTrialStartedAt': 0,
};

/// uid(): a random version-4 UUID, as `crypto.randomUUID()` gives the web.
String uid([Random? random]) {
  final r = random ?? Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}
