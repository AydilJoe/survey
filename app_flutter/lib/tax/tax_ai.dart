/// Kira AI+ tax relief finder (web 1.108.0, tax.js taxAiCloudRun /
/// taxAiCandidates): spends the keywords miss send only their own words (note
/// and category, never an amount) with that year's relief names as the only
/// choices. Cached per spend with the words asked (`tax.aiMatch`, `s:"cloud"`),
/// so each is asked once; nothing is claimed without Yes.
library;

import 'package:flutter/widgets.dart';

import '../ai/device_ai.dart';
import '../data/js.dart';
import '../data/state.dart' show DuitfulState;
import '../pro/ai_cloud.dart' show aiInList, aiKindPreviewed;
import '../pro/ai_cloud_ui.dart' show aiCloudRun;
import '../pro/ai_plus.dart' show AiPlusApi;
import '../pro/ai_plus_sheet.dart' show aiHub;
import '../scan/receipt_ai.dart' show receiptRetryAllowed;
import 'tax_rules.dart';
import 'tax_vault.dart';

/// The API the finder uses; tests swap it.
AiPlusApi? Function() taxAiApi = () => aiHub?.api;

const kTaxAiBatch = 8;
const kTaxAiKeep = 600;

/// taxAiCloudOn: Malaysian built-in rules and Kira AI+ that may run.
bool taxAiCloudOn(TaxRules rules, Json st, DateTime now) =>
    rules.isMy && receiptRetryAllowed(st, now);

List _list(Object? v) => v is List ? v : const [];

/// taxAiCandidates: undecided spends of the open years (and [year]) that the
/// keywords miss and that weren't asked with these words; new ones first.
List<Json> taxAiCandidates(
  TaxRules rules,
  Json st,
  DateTime now, {
  int? year,
  Set<Object?> tried = const {},
}) {
  final t = taxStateOf(st);
  final years = {...taxOpenYears(rules, now), ?year};
  final decided = {
    for (final c in _list(t['claims']))
      if (c is Map && jsTruthy(c['entryId'])) c['entryId'],
    ..._list(t['skipped']),
  };
  final asked = t['aiMatch'] is Map ? t['aiMatch'] as Map : const {};
  final since = finiteOr0(t['deltaSince']);
  final out = <Json>[];
  for (final e0 in _list(st['dailyExpenses'])) {
    if (e0 is! Map) continue;
    final e = e0.cast<String, dynamic>();
    final kind = jsTruthy(e['kind']) ? e['kind'] : 'expense';
    if (kind != 'expense') continue;
    final y = years.where((y) => rules.dateInYear(e['date'], y));
    if (y.isEmpty || decided.contains(e['id']) || tried.contains(e['id'])) {
      continue;
    }
    final note = jsString(jsTruthy(e['note']) ? e['note'] : '').trim();
    final cat = jsString(jsTruthy(e['category']) ? e['category'] : '').trim();
    if (note.isEmpty && cat.isEmpty) continue;
    final hit = asked[e['id']];
    if (hit is Map && hit['k'] == taxAiWords(e)) continue;
    if (rules.suggestRelief(cat, note, y.first) != null) continue;
    out.add(e);
  }
  int fresh(Json e) => jsNumber(e['createdAt']) >= since ? 1 : 0;
  final sorted = stableSorted(out, (a, b) {
    final f = fresh(b) - fresh(a);
    if (f != 0) return f;
    return jsString(a['date']).compareTo(jsString(b['date'])) < 0 ? 1 : -1;
  });
  return sorted.take(kTaxAiBatch).toList();
}

/// The phone's own check of a tax-match answer (ai-cloud.js aiCloudCheck):
/// only ids that were sent, once each, a relief from the list or "".
Json? taxMatchCheck(Object? output, Json input) {
  if (output is! Map || output['matches'] is! List) return null;
  final ids = {
    for (final it in _list(input['items']))
      if (it is Map) '${it['id']}',
  };
  final done = <String>{};
  final matches = <Json>[];
  for (final m in (output['matches'] as List).take(16)) {
    if (m is! Map) continue;
    final id = '${m['id']}';
    if (!ids.contains(id) || !done.add(id)) continue;
    matches.add({
      'id': id,
      'relief': aiInList(m['relief'], input['choices']) ?? '',
    });
  }
  return matches.isEmpty ? null : {'matches': matches};
}

/// One batch; resolves how many new matches it found. Automatic runs wait
/// for the `tax` preview to have been agreed to; [tap] ("Review my year") may
/// show it. Failures change nothing.
Future<int> taxAiCloudRun(
  BuildContext context, {
  required DuitfulState state,
  required TaxRules rules,
  required DateTime now,
  required VoidCallback save,
  AiPlusApi? api,
  int? year,
  bool tap = false,
  Set<Object?>? tried,
}) async {
  final st = state.raw;
  final a = api ?? taxAiApi();
  if (a == null || !taxAiCloudOn(rules, st, now)) return 0;
  if (!tap && !aiKindPreviewed(st, 'tax-match')) return 0;
  final asked = tried ?? <Object?>{};
  final list = taxAiCandidates(rules, st, now, year: year, tried: asked);
  if (list.isEmpty) return 0;
  final byYear = <int, List<Json>>{};
  final years = {...taxOpenYears(rules, now), ?year};
  for (final e in list) {
    final y = years.firstWhere((y) => rules.dateInYear(e['date'], y));
    byYear.putIfAbsent(y, () => []).add(e);
  }
  var found = 0;
  var changed = false;
  for (final MapEntry(key: y, value: spends) in byYear.entries) {
    final choices = rules.aiChoices(y);
    if (choices.isEmpty) continue;
    final items = [
      for (final e in spends)
        {
          'id': '${e['id']}',
          'text': () {
            final note = jsString(jsTruthy(e['note']) ? e['note'] : '');
            final cat = jsString(jsTruthy(e['category']) ? e['category'] : '');
            final n = note.length > 120 ? note.substring(0, 120) : note;
            final c = cat.length > 40 ? cat.substring(0, 40) : cat;
            return '$n${cat.isEmpty ? '' : ' (category: $c)'}'.trim();
          }(),
        },
    ];
    for (final e in spends) {
      asked.add(e['id']);
    }
    if (!context.mounted) break;
    Json? res;
    try {
      final out = await aiCloudRun(
        context,
        state: state,
        api: a,
        task: 'tax-match',
        input: {'items': items, 'choices': choices.keys.toList()},
        now: now,
        save: save,
        check: taxMatchCheck,
      );
      res = out.result;
    } catch (_) {
      res = null;
    }
    if (res == null) continue;
    final t = taxStateOf(st);
    final m = t['aiMatch'] is Map
        ? Map<String, dynamic>.from(t['aiMatch'] as Map)
        : <String, dynamic>{};
    for (final hit in _list(res['matches'])) {
      if (hit is! Map) continue;
      final e = spends.where((x) => '${x['id']}' == '${hit['id']}');
      if (e.isEmpty) continue;
      final r = choices[hit['relief']] ?? '';
      m.remove(e.first['id']);
      m['${e.first['id']}'] = {'r': r, 'k': taxAiWords(e.first), 's': 'cloud'};
      if (r.isNotEmpty) found++;
    }
    final keys = m.keys.toList();
    if (keys.length > kTaxAiKeep) {
      for (final k in keys.take(keys.length - kTaxAiKeep)) {
        m.remove(k);
      }
    }
    t['aiMatch'] = m;
    changed = true;
  }
  if (changed) save();
  return found;
}

/// The phone's own AI may match (taxAiDeviceOn): Malaysian rules, Android
/// (iPhone's model has no alert reader), switched on and ready.
bool taxAiDeviceOn(TaxRules rules, Json st) =>
    rules.isMy && aiHasAlertReader && aiAllowed(st) && aiStatus.value == 'on';

/// Either finder may run: the phone's own AI or Kira AI+.
bool taxAiAnyOn(TaxRules rules, Json st, DateTime now) =>
    taxAiDeviceOn(rules, st) || taxAiCloudOn(rules, st, now);

/// taxAiMatchRun on the phone: one spend at a time with that year's relief
/// names as the only choices, no amounts. More than one spend is a batch
/// (the badge fills; "Review my year" shows the sheet). A spend with no
/// answer is not cached, so it may be asked again another day.
Future<int> taxAiDeviceRun(
  Json st,
  TaxRules rules,
  DateTime now, {
  required VoidCallback save,
  int? year,
  Set<Object?>? tried,
  bool overlay = false,
}) async {
  if (!taxAiDeviceOn(rules, st)) return 0;
  final asked = tried ?? <Object?>{};
  final list = taxAiCandidates(rules, st, now, year: year, tried: asked);
  if (list.isEmpty) return 0;
  final kit = await aiReadyKit(st);
  if (kit == null) return 0;
  final years = {...taxOpenYears(rules, now), ?year};
  final t = taxStateOf(st);
  final m = t['aiMatch'] is Map
      ? Map<String, dynamic>.from(t['aiMatch'] as Map)
      : <String, dynamic>{};
  final batch = list.length > 1
      ? aiThinking.batchStart(
          'Checking tax relief',
          'AI is checking tax relief',
          list.length,
        )
      : null;
  if (batch != null && !overlay) aiThinking.hide();
  var found = 0;
  try {
    for (var k = 0; k < list.length; k++) {
      final e = list[k];
      if (batch != null) aiThinking.batchStep(batch, k);
      asked.add(e['id']);
      final y = years.firstWhere(
        (y) => rules.dateInYear(e['date'], y),
        orElse: () => -1,
      );
      if (y < 0) continue;
      final choices = rules.aiChoices(y);
      final names = choices.keys.toList();
      if (names.isEmpty) continue;
      final note = jsString(jsTruthy(e['note']) ? e['note'] : '');
      final cat = jsString(jsTruthy(e['category']) ? e['category'] : '');
      final text =
          'Spending: ${note.length > 120 ? note.substring(0, 120) : note}'
          '${cat.isEmpty ? '' : ' (category: ${cat.length > 40 ? cat.substring(0, 40) : cat})'}'
          '. Which Malaysian tax relief group is this shop or spend most '
          'likely in? Use "" if none.';
      final reply = parseAiAlertReply(
        await aiThinking.run(
          () => kit.readAlert(text, names),
          overlay: overlay && batch == null,
          label: 'Checking tax relief',
          timeoutMs: 6000,
        ),
      );
      if (reply == null) continue;
      final name = aiCategoryIn(reply.category, names);
      final r = name.isNotEmpty && !reply.promo ? choices[name] ?? '' : '';
      m.remove(e['id']);
      m['${e['id']}'] = {'r': r, 'k': taxAiWords(e)};
      if (r.isNotEmpty) found++;
    }
  } finally {
    if (batch != null) {
      aiThinking.batchStep(batch, batch.total);
      aiThinking.batchEnd(batch);
    }
  }
  final keys = m.keys.toList();
  if (keys.length > kTaxAiKeep) {
    for (final k in keys.take(keys.length - kTaxAiKeep)) {
      m.remove(k);
    }
  }
  t['aiMatch'] = m;
  save();
  return found;
}
