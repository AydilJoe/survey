// Kira suggests a category (app/cat-pick.js, task cat-pick, Kira AI+).
// Spends still under "Others" (or none) send only their normalised payee
// words with the person's own category and wallet names; the answer is one
// of those names or nothing, and only ever a suggestion ("Kira suggests:
// Food · Use"). A chosen category is never touched; Use teaches Talk to
// Kira's memory. Cached per payee in the vault (`catPick`, never in the
// CSV), so a payee is asked once. Automatic only after the "category"
// preview was agreed to.
library;

import 'package:material_ui/material_ui.dart';

import '../data/coerce.dart' show coerceVoiceLearn;
import '../data/js.dart';
import '../data/state.dart';
import '../data/wallets.dart' show activeWallets;
import '../i18n.dart';
import '../voice/voice_learn.dart' show scanAllCategories, voiceNormNote;
import '../data/offered.dart';
import 'ai_cloud.dart' show aiCloudAllowed, aiInList, aiKindPreviewed;
import 'ai_cloud_ui.dart' show aiCloudRun;
import 'ai_plus.dart' show AiPlusApi;

const kCatPickMax = 20;
const kCatPickKeep = 300;

/// catPickKey: the same normalising as Talk to Kira's memory.
String catPickKey(Object? s) => voiceNormNote(s);

/// coerceCatPick: {key: {c, w?, at}}, the 300 newest.
Json coerceCatPick(Object? raw) {
  if (raw is! Map) return {};
  final rows = <MapEntry<String, Json>>[];
  raw.forEach((k, v) {
    if (k is! String || k.isEmpty || k.length > 60) return;
    if (v is! Map || v['c'] is! String) return;
    final c = v['c'] as String;
    final w = v['w'];
    rows.add(
      MapEntry(k, {
        'c': c.length > 48 ? c.substring(0, 48) : c,
        if (w is String && w.isNotEmpty)
          'w': w.length > 48 ? w.substring(0, 48) : w,
        'at': jsNumber(v['at']).isFinite ? jsNumber(v['at']) : 0,
      }),
    );
  });
  rows.sort(
    (a, b) => jsNumber(b.value['at']).compareTo(jsNumber(a.value['at'])),
  );
  return Map.fromEntries(rows.take(kCatPickKeep));
}

/// The client check (aiCloudCheck cat-pick).
Json? catPickCheck(Object? output, Json input) {
  if (output is! Map || output['picks'] is! List) return null;
  final ids = {
    for (final it in (input['items'] as List? ?? const []))
      if (it is Map) '${it['id']}',
  };
  final cats = [
    for (final c in (input['categories'] as List? ?? const []))
      if ('$c'.toLowerCase() != 'others') c,
  ];
  final done = <String>{};
  final picks = <Json>[];
  for (final p in (output['picks'] as List).take(40)) {
    if (p is! Map) continue;
    final id = '${p['id']}';
    if (!ids.contains(id) || !done.add(id)) continue;
    final category = aiInList(p['category'], cats);
    if (category == null) continue;
    final wallet = aiInList(p['wallet'], input['wallets']);
    picks.add({'id': id, 'category': category, 'wallet': ?wallet});
  }
  return picks.isEmpty ? null : {'picks': picks};
}

List<String> catPickCats(Json st) => [
  for (final c in scanAllCategories(st))
    if (c.isNotEmpty && c != 'Others') c,
].take(60).toList();

/// Kira AI+ is on (a tap may ask).
bool catPickOn(Json st, DateTime now) =>
    aiCloudAllowed(st, now.millisecondsSinceEpoch);

/// Automatic: on, and the "category" preview was agreed to.
bool catPickAuto(Json st, DateTime now) =>
    catPickOn(st, now) && aiKindPreviewed(st, 'cat-pick');

/// A cached suggestion still worth showing.
({String category, String wallet})? catPickFor(Json st, Object? text) {
  if (!aiPlusOffered) return null;
  final key = catPickKey(text);
  final cache = st['catPick'];
  final hit = key.isEmpty || cache is! Map ? null : cache[key];
  if (hit is! Map) return null;
  final c = jsString(hit['c']);
  if (c.isEmpty || !catPickCats(st).contains(c)) return null;
  return (category: c, wallet: jsString(hit['w']));
}

/// Has this payee been asked already (answer or not)?
bool catPickAsked(Json st, Object? text) {
  final cache = st['catPick'];
  return cache is Map && cache.containsKey(catPickKey(text));
}

/// catPickAsk: one call for every text not asked before (≤ 20). Resolves to
/// how many new suggestions came back. [tap]: the person asked, so the
/// first-send preview may show; otherwise only once it was agreed to.
Future<int> catPickAsk(
  BuildContext context, {
  required DuitfulState state,
  required AiPlusApi api,
  required Iterable<Object?> texts,
  required DateTime now,
  required VoidCallback save,
  bool tap = false,
}) async {
  final st = state.raw;
  if (!catPickOn(st, now)) return 0;
  if (!tap && !catPickAuto(st, now)) return 0;
  final cache = st['catPick'] is Map ? st['catPick'] as Map : {};
  final keys = <String>[];
  final letter = RegExp(r'\p{L}', unicode: true);
  for (final t in texts) {
    final key = catPickKey(t);
    if (key.isEmpty ||
        RegExp(r'^\[\w+\]$').hasMatch(key) ||
        !letter.hasMatch(key) ||
        cache.containsKey(key) ||
        keys.contains(key)) {
      continue;
    }
    keys.add(key);
    if (keys.length >= kCatPickMax) break;
  }
  final cats = catPickCats(st);
  if (keys.isEmpty || cats.isEmpty) return 0;
  final items = [
    for (final (i, k) in keys.indexed) {'id': 'c$i', 'text': k},
  ];
  Json? res;
  try {
    final out = await aiCloudRun(
      context,
      state: state,
      api: api,
      task: 'cat-pick',
      input: {
        'items': items,
        'categories': cats,
        'wallets': [
          for (final w in activeWallets(st))
            if (jsString(w['name']).isNotEmpty) jsString(w['name']),
        ].take(30).toList(),
      },
      now: now,
      save: save,
      check: catPickCheck,
    );
    res = out.result;
  } catch (_) {
    res = null;
  }
  // A refused preview, offline or the cap: nothing remembered.
  if (res == null && !catPickAuto(st, now)) return 0;
  final picks = {
    for (final p in (res?['picks'] as List? ?? const []))
      if (p is Map) '${p['id']}': p,
  };
  final at = now.millisecondsSinceEpoch;
  var n = 0;
  final next = Map<String, dynamic>.from(cache);
  for (final (i, it) in items.indexed) {
    final p = picks[it['id']];
    if (p != null) n++;
    next[keys[i]] = {
      'c': p == null ? '' : '${p['category']}',
      if (p?['wallet'] is String) 'w': p!['wallet'],
      'at': at,
    };
  }
  st['catPick'] = coerceCatPick(next);
  save();
  return n;
}

/// Using a suggestion: Talk to Kira remembers this payee as that spend.
void catPickLearn(Json st, Object? text, String category, DateTime now) {
  final key = catPickKey(text);
  if (key.isEmpty || category.isEmpty) return;
  st['voiceLearn'] = coerceVoiceLearn({
    if (st['voiceLearn'] is Map) ...(st['voiceLearn'] as Map),
    key: {
      'kind': 'expense',
      'category': category,
      'at': now.millisecondsSinceEpoch,
    },
  });
}

/// The wallet a suggestion names, only one of the person's own.
String? catPickWalletId(Json st, String name) {
  if (name.isEmpty) return null;
  for (final w in activeWallets(st)) {
    if (w['name'] == name) return jsString(w['id']);
  }
  return null;
}

/// "AI+ Kira suggests: Food · Use".
class CatPickChip extends StatelessWidget {
  const CatPickChip({super.key, required this.category, required this.onUse});
  final String category;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) => ActionChip(
    visualDensity: VisualDensity.compact,
    onPressed: onUse,
    label: Text(
      'AI+ · ${tr('Kira suggests: {cat}', {'cat': category})} · ${tr('Use')}',
    ),
  );
}
