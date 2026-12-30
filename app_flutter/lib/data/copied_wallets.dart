// Salaries and bills that versions before 2.2.2 copied into a new month
// without their wallet. Nothing is changed by itself: the app asks once
// (lib/onboarding/copied_wallets_sheet.dart), and these are the answers.
import '../dates.dart';
import 'glance.dart' show shortMonthYear;
import 'js.dart';
import 'monthly.dart' show FlowKind;
import 'state.dart';
import 'wallets.dart';

/// In the vault once the question has been answered, whatever the answer.
const kCopiedWalletsAsked = 'copiedWalletsAsked';

/// On a row whose own month stays out of the wallet: where its next copy
/// goes (carriedWallet).
const kWalletNext = 'walletNext';

/// One salary or bill that lost [wallet].
class CopiedRow {
  CopiedRow(this.kind, this.name, this.wallet);
  final FlowKind kind;
  final String name;
  final Json wallet;

  /// The copies no balance has counted yet, oldest first.
  final List<Json> missing = [];

  /// This month's copy, when next month's would have no wallet either.
  Json? last;

  /// "Nov 2026", "Nov 2026, Dec 2026" or "Jul 2026 – Dec 2026"; '' for none.
  String get months {
    final m = [
      for (final x in missing)
        shortMonthYear(DateTime.parse('${x['month']}-01')),
    ];
    return m.length > 2 ? '${m.first} – ${m.last}' : m.join(', ');
  }
}

String _name(Json x) => jsString(x['name']).trim();
double _planned(Json x) => finiteOr0(x['plannedAmount'] ?? x['amount']);
bool _same(Json a, Json b) => (_planned(a) - _planned(b)).abs() < 0.01;

/// The copies without a wallet whose row the month before had one. Left out:
///   - a wallet archived or gone;
///   - a copy dated before the wallet's opening balance, or up to its last
///     "Adjust to actual": that balance already holds the money;
///   - a month where the same thing was added again by hand, in a wallet.
List<CopiedRow> findCopiedRows(Json st, DateTime now) {
  final month = monthIso(now);
  final groups = <String, CopiedRow>{};
  for (final k in FlowKind.values) {
    final rows = [
      for (final x in (st[k.key] is List ? st[k.key] as List : const []))
        if (x is Map && isIsoMonth(x['month'])) x.cast<String, dynamic>(),
    ];
    final months = {for (final x in rows) x['month'] as String}.toList()
      ..sort();
    final lost = Map<Json, Json>.identity();
    Json? walletOf(Json x) {
      final w = lost[x] ?? walletById(st, x['walletId']);
      return w == null || jsTruthy(w['archived']) ? null : w;
    }

    for (final m in months) {
      final from = [
        for (final y in rows)
          if (y['month'] == shiftMonth(m, -1) && y['repeatNext'] != false) y,
      ];
      final here = [
        for (final x in rows)
          if (x['month'] == m) x,
      ];
      for (final x in here) {
        if (jsTruthy(x['walletId']) || x.containsKey(kWalletNext)) continue;
        if (jsTruthy(x['splitPersonId']) || jsTruthy(x['splitRecurringId'])) {
          continue;
        }
        final named = [
          for (final y in from)
            if (_name(y) == _name(x)) y,
        ];
        final source =
            named.where((y) => _same(y, x)).firstOrNull ??
            (named.length == 1 &&
                    here.where((y) => _name(y) == _name(x)).length == 1
                ? named.single
                : null);
        final w = source == null ? null : walletOf(source);
        if (w == null) continue;
        lost[x] = w;
        final g = groups.putIfAbsent(
          '${k.key}|${_name(x)}|${w['id']}',
          () => CopiedRow(k, _name(x), w),
        );
        final again = here.any(
          (y) => jsTruthy(y['walletId']) && _name(y) == _name(x) && _same(y, x),
        );
        if (!again && !_counted(st, w, walletMonthlyDate(x))) g.missing.add(x);
        if (!again && m == month && x['repeatNext'] != false) g.last = x;
      }
    }
  }
  return [
    for (final g in groups.values)
      if (g.missing.isNotEmpty || g.last != null) g,
  ];
}

/// [w]'s balance already holds what happened on [date].
bool _counted(Json st, Json w, String date) {
  if (date.compareTo(jsString(w['openingDate'])) < 0) return true;
  final moves = st['walletMoves'];
  return moves is List &&
      moves.any(
        (m) =>
            m is Map &&
            m['kind'] == 'adjust' &&
            m['to'] == w['id'] &&
            jsString(m['date']).compareTo(date) >= 0,
      );
}

bool copiedWalletsDue(Json st, DateTime now) =>
    st[kCopiedWalletsAsked] != true && findCopiedRows(st, now).isNotEmpty;

/// The answers: every copy counts in its wallet; today's balance is right,
/// so only what is still to come counts; or nothing changes.
enum CopiedAnswer { all, next, none }

/// Books [answer] and marks the question as answered. The function returned
/// takes the rows back to how they were; the question stays answered.
void Function(Json st) answerCopiedRows(
  Json st,
  CopiedAnswer answer,
  DateTime now,
) {
  final set = <(FlowKind, Object?, String)>[];
  void put(CopiedRow g, Json x, String key) {
    if (x.containsKey(key)) return;
    x[key] = g.wallet['id'];
    set.add((g.kind, x['id'], key));
  }

  if (answer != CopiedAnswer.none) {
    for (final g in findCopiedRows(st, now)) {
      for (final x in g.missing) {
        if (answer == CopiedAnswer.all ||
            walletMonthlyDate(x).compareTo(dayIso(now)) > 0) {
          put(g, x, 'walletId');
        }
      }
      final last = g.last;
      if (last != null && !jsTruthy(last['walletId'])) {
        put(g, last, kWalletNext);
      }
    }
  }
  st[kCopiedWalletsAsked] = true;
  return (st) {
    for (final (k, id, key) in set) {
      for (final x in st[k.key] as List) {
        if (x is Map && x['id'] == id) x.remove(key);
      }
    }
  };
}

/// What [CopiedAnswer.all] does to each balance today: only the wallets it
/// changes.
List<({String name, double before, double after})> copiedBalances(
  Json st,
  DateTime now,
) {
  final today = dayIso(now);
  final after = jsonCopy(st) as Json;
  answerCopiedRows(after, CopiedAnswer.all, now);
  return [
    for (final w in activeWallets(st))
      if ((
            walletBalance(st, w, today),
            walletBalance(after, walletById(after, w['id'])!, today),
          )
          case (final a, final b) when a != b)
        (name: jsString(w['name']), before: a, after: b),
  ];
}
