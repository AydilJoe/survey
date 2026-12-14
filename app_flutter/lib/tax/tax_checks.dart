/// The automatic tax check-ins (tax.js taxRunChecks / taxAfterExpense): new
/// spending that matches a relief is asked about once; then a seasonal check
/// that is due (November, then the last one before e-Filing), once each.
/// Never while tracking is off; someone not tracking gets one quiet hint the
/// first time a spend looks like a relief.
library;

import '../data/js.dart';
import 'tax_rules.dart';
import 'tax_vault.dart';
import 'tax_view.dart';

typedef TaxCheck = ({List<Json> items, String source, int year});

/// What to review now, if anything. Marks what it returns as asked
/// (`prompted` for new spending, `reviews[key]` for a season), so the caller
/// saves after a non-null answer.
TaxCheck? taxDueCheck(
  TaxRules rules,
  Json st,
  DateTime now, {
  required String vaultCurrency,
  bool aiOn = false,
}) {
  final t = taxStateOf(st);
  if (!jsTruthy(t['enabled']) || !rules.readyFor(vaultCurrency)) return null;
  final m = taxStateMut(st);
  if (!jsTruthy(m['deltaSince'])) m['deltaSince'] = now.millisecondsSinceEpoch;
  final fresh = taxDeltaItems(rules, st, now, aiOn: aiOn);
  if (fresh.isNotEmpty) {
    // Asked once: "Later" leaves them for the full-year review.
    final asked = m['prompted'] is List
        ? m['prompted'] as List
        : (m['prompted'] = <Object?>[]) as List;
    for (final it in fresh) {
      if (!asked.contains(it['entryId'])) asked.add(it['entryId']);
    }
    return (items: fresh, source: 'delta', year: fresh.first['year'] as int);
  }
  final season = taxSeasonDue(rules, st, now);
  if (season == null) return null;
  final rv = m['reviews'] is Map
      ? m['reviews'] as Map
      : (m['reviews'] = <String, dynamic>{}) as Map;
  rv[season.key] = now.millisecondsSinceEpoch;
  final items = taxReviewItems(rules, st, season.year, aiOn: aiOn);
  return (items: items, source: season.kind, year: season.year);
}

/// taxAfterExpense's one-time hint for someone not tracking tax: the relief's
/// name when a just-saved spend looks like one, else null. Marks it seen.
String? taxHintFor(
  TaxRules rules,
  Json st,
  Map entry, {
  required String vaultCurrency,
}) {
  if ((entry['kind'] ?? 'expense') != 'expense') return null;
  final t = taxStateOf(st);
  if (jsTruthy(t['enabled']) || jsTruthy(t['hintSeen'])) return null;
  if (!rules.readyFor(vaultCurrency)) return null;
  final year =
      int.tryParse(jsString(entry['date']).split('-').first) ??
      DateTime.now().year;
  final id = rules.suggestRelief(
    jsTruthy(entry['category']) ? entry['category'] : '',
    jsTruthy(entry['note']) ? entry['note'] : '',
    year,
  );
  if (id == null) return null;
  final r = rules.reliefFor(year, id);
  if (r == null) return null;
  taxStateMut(st)['hintSeen'] = true;
  return r.label;
}

/// A just-saved spend that looks like a relief while tracking is on: run the
/// check-ins soon (taxScheduleChecks from taxAfterExpense).
bool taxWantsCheck(TaxRules rules, Json st, Map entry) {
  if ((entry['kind'] ?? 'expense') != 'expense') return false;
  if (!jsTruthy(taxStateOf(st)['enabled'])) return false;
  final year = int.tryParse(jsString(entry['date']).split('-').first);
  if (year == null) return false;
  return rules.suggestRelief(
        jsTruthy(entry['category']) ? entry['category'] : '',
        jsTruthy(entry['note']) ? entry['note'] : '',
        year,
      ) !=
      null;
}
