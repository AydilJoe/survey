// AI+ voice-entry v2 (app/voice.js 1.98.0): the cloud labels, the phone
// decides. A cloud item pairs with a phone row only on the same amount; it
// may fill kind (no cue word), category (not over history), note (that
// row's own words), wallet (exact name) and split (where none); never the
// amount, never a row the person touched. Pure.
import '../data/js.dart' show jsNumber;
import '../data/state.dart' show Json;
import 'voice_clarify.dart' show voiceRowTouched, voiceWalletByName;
import 'voice_learn.dart' show VoiceLearner;
import 'voice_parse.dart'
    show
        kVoiceMaxItems,
        voiceInferCategory,
        voiceMatchContacts,
        voiceParseSpokenNumber,
        voiceRound2;

const kVoiceCloudSentenceMax = 400;

String _s(Object? v) => v == null ? '' : '$v';
bool _truthy(Object? v) => v != null && v != false && v != '' && v != 0;

String voiceCloudKind(Object? raw) {
  final k = raw is String ? raw.trim().toLowerCase() : '';
  if (k == 'income') return 'income';
  if (k == 'debt') return 'debt';
  if (k == 'spend' || k == 'expense') return 'expense';
  return '';
}

/// voiceNumbersSaid: the figures the sentence itself says.
List<double> voiceNumbersSaid(String text) {
  final out = <double>[];
  for (final m in RegExp(r'\d[\d,]*(?:\.\d{1,2})?').allMatches(text)) {
    final n = double.tryParse(m[0]!.replaceAll(',', ''));
    if (n != null && n.isFinite && n > 0) out.add(n);
  }
  final spoken = voiceParseSpokenNumber(text);
  if (spoken != null && spoken.value > 0) out.add(spoken.value);
  return out;
}

bool voiceSameAmount(Object? a, Object? b) {
  final x = a is num ? a.toDouble() : jsNumber(a);
  final y = b is num ? b.toDouble() : jsNumber(b);
  return x.isFinite && y.isFinite && (x - y).abs() < 0.005;
}

final _cjk = RegExp(r'[一-鿿]');
final _wordSplit = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _notWord = RegExp(r'[^\p{L}\p{N}]', unicode: true);

/// voiceNoteInText: every word of the cloud's note is in this row's words.
String voiceNoteInText(Object? rawNote, String text) {
  if (rawNote is! String) return '';
  var clean = rawNote.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length > 80) clean = clean.substring(0, 80);
  if (clean.isEmpty || RegExp(r'\d').hasMatch(clean)) return '';
  final hay = text.toLowerCase();
  final cjk = _cjk.allMatches(clean).map((m) => m[0]!).toList();
  if (cjk.isNotEmpty && !cjk.every(hay.contains)) return '';
  final words = clean
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .map((w) => w.replaceAll(_notWord, ''))
      .where((w) => w.length >= 2 && !_cjk.hasMatch(w))
      .toList();
  final hayWords = hay.split(_wordSplit).where((w) => w.isNotEmpty).toSet();
  if (words.isNotEmpty && !words.every(hayWords.contains)) return '';
  return cjk.isNotEmpty || words.isNotEmpty ? clean : '';
}

/// voiceBuildCloudSplit: the names from the cloud, the maths ours.
Json? voiceBuildCloudSplit(Object? rawSplit, double amt, List<String> known) {
  if (rawSplit is! Map ||
      rawSplit['people'] is! List ||
      (rawSplit['people'] as List).isEmpty) {
    return null;
  }
  final rows = <({String name, double share})>[];
  final seen = <String>{};
  for (final src in (rawSplit['people'] as List).take(10)) {
    final rawName = src is String ? src : (src is Map ? _s(src['name']) : '');
    final m = voiceMatchContacts([rawName], known);
    final name = m.isEmpty ? '' : m.first;
    if (name.isEmpty || seen.contains(name.toLowerCase())) continue;
    seen.add(name.toLowerCase());
    final sh = src is Map ? jsNumber(src['share']) : double.nan;
    rows.add((name: name, share: sh > 0 ? voiceRound2(sh) : 0));
  }
  if (rows.isEmpty) return null;
  final exact =
      rawSplit['mode'] == 'exact' &&
      rows.every((r) => r.share > 0 && r.share <= amt) &&
      voiceRound2(rows.fold<double>(0, (a, r) => a + r.share)) <= amt;
  if (exact) {
    return {
      'mode': 'exact',
      'people': [
        for (final r in rows) {'name': r.name, 'amount': r.share},
      ],
      'matched': '',
    };
  }
  final share = voiceRound2(amt / (rows.length + 1));
  return {
    'mode': 'equal',
    'people': [
      for (final r in rows) {'name': r.name, 'amount': share},
    ],
    'matched': '',
  };
}

class VoiceCloudCtx {
  VoiceCloudCtx({
    required this.st,
    required this.categories,
    required this.contacts,
    required this.learner,
  });
  final Json st;
  final List<String> categories;
  final List<String> contacts;
  final VoiceLearner learner;

  String catIn(Object? c) {
    final k = _s(c).trim().toLowerCase();
    if (k.isEmpty) return '';
    return categories.where((x) => x.toLowerCase() == k).firstOrNull ?? '';
  }
}

/// voiceApplyCloudToItem: the row itself when nothing changes.
Json voiceApplyCloudToItem(
  Json li,
  Object? ci,
  VoiceCloudCtx x, {
  bool fresh = false,
  String text = '',
}) {
  if (ci is! Map) return li;
  if (voiceRowTouched(li)) return li;
  final it = Map<String, dynamic>.of(li);
  var changed = false;
  final sp0 = it['split'];
  final hasSplit =
      sp0 is Map && sp0['people'] is List && (sp0['people'] as List).isNotEmpty;

  final ck = voiceCloudKind(ci['kind']);
  final from = _s(it['kindFrom']);
  final kindOpen = fresh || from == 'weak' || from == 'none' || from.isEmpty;
  if (ck.isNotEmpty &&
      ck != 'debt' &&
      it['entryKind'] != 'debt' &&
      ck != it['entryKind'] &&
      kindOpen) {
    if (ck == 'income' && !hasSplit) {
      final cat = _s(it['category']);
      it['spendCat'] = cat.isNotEmpty && cat != 'Income'
          ? cat
          : _s(it['spendCat']);
      it['entryKind'] = 'income';
      it['category'] = 'Income';
      it['split'] = null;
      it['kindFrom'] = 'cloud';
      changed = true;
    } else if (ck == 'expense') {
      it['entryKind'] = 'expense';
      final spend = _s(it['spendCat']);
      final l = x.learner.learnedFor(it['note']);
      final learned = l != null && l.kind == 'expense' ? l.category : '';
      it['category'] = spend.isNotEmpty
          ? spend
          : learned.isNotEmpty
          ? learned
          : voiceInferCategory(_s(it['note']));
      it['kindFrom'] = 'cloud';
      changed = true;
    }
  }

  if (it['entryKind'] == 'expense') {
    final cat = x.catIn(ci['category']);
    final cf = _s(it['catFrom']);
    final learnedCat = cf == 'learn' || cf == 'history' || cf == 'word';
    if (cat.isNotEmpty &&
        cat != 'Income' &&
        cat != it['category'] &&
        !learnedCat) {
      it['category'] = cat;
      it['catFrom'] = 'cloud';
      changed = true;
    }
  }

  final raw = _s(it['raw']);
  final note = voiceNoteInText(ci['note'], raw.isNotEmpty ? raw : text);
  if (note.isNotEmpty && note.toLowerCase() != _s(it['note']).toLowerCase()) {
    it['note'] = note[0].toUpperCase() + note.substring(1);
    changed = true;
  }

  if (!_truthy(it['walletId'])) {
    final w = voiceWalletByName(x.st, _s(ci['wallet']));
    if (w != null) {
      it['walletId'] = w['id'];
      it['walletName'] = w['name'];
      changed = true;
    }
  }

  if (it['entryKind'] == 'expense' && !hasSplit && ci['split'] != null) {
    final amt = jsNumber(it['amount']);
    final sp = voiceBuildCloudSplit(ci['split'], amt, x.contacts);
    if (sp != null) {
      it['split'] = sp;
      final k = _s(it['kindFrom']);
      if (k == 'none' || k == 'weak') it['kindFrom'] = 'rule';
      changed = true;
    }
  }

  if (!changed) return li;
  it['amount'] = li['amount'];
  it['cloud'] = true;
  return it;
}

/// voiceMergeCloud: the checked reply onto the phone's rows; null when
/// nothing changes. `clarify` rides along only when its item paired.
({List<Json> items, Json? clarify})? voiceMergeCloud(
  List<Json> local,
  Json? res,
  String rawText,
  VoiceCloudCtx x,
) {
  if (res == null) return null;
  final cloudItems = res['items'] is List && (res['items'] as List).isNotEmpty
      ? (res['items'] as List).take(kVoiceMaxItems).toList()
      : (res.containsKey('amount') ? [res] : const []);
  if (cloudItems.isEmpty) return null;
  final text = rawText.trim();
  final localItems = local.length > 1
      ? local
      : local.where((it) => jsNumber(it['amount']) > 0).toList();
  final rowOf = <int, int>{};
  List<Json> merged;
  if (localItems.isEmpty) {
    final said = voiceNumbersSaid(text);
    final built = <Json>[];
    for (var j = 0; j < cloudItems.length; j++) {
      final ci = cloudItems[j];
      final amt = ci is Map ? jsNumber(ci['amount']) : double.nan;
      if (!(amt > 0) || !said.any((n) => voiceSameAmount(n, amt))) continue;
      final blank = <String, dynamic>{
        'raw': text,
        'entryKind': 'expense',
        'amount': voiceRound2(amt),
        'category': 'Others',
        'note': '',
        'walletId': '',
        'walletName': '',
        'debtId': '',
        'debtName': '',
        'split': null,
        'kindFrom': 'none',
        'catFrom': 'none',
        'source': 'local',
      };
      final it = voiceApplyCloudToItem(blank, ci, x, fresh: true, text: text);
      it['cloud'] = true;
      rowOf[j] = built.length;
      built.add(it);
    }
    if (built.isEmpty) return null;
    merged = built;
  } else {
    final used = <int>{};
    var any = false;
    final sameCount = cloudItems.length == localItems.length;
    merged = [];
    for (var idx = 0; idx < localItems.length; idx++) {
      final li = localItems[idx];
      var pick = -1;
      final atIdx = idx < cloudItems.length ? cloudItems[idx] : null;
      if (sameCount &&
          atIdx is Map &&
          (voiceSameAmount(atIdx['amount'], li['amount']) ||
              (localItems.length == 1 && atIdx['amount'] == null))) {
        pick = idx;
      }
      if (pick < 0) {
        for (var j = 0; j < cloudItems.length; j++) {
          final ci = cloudItems[j];
          if (!used.contains(j) &&
              ci is Map &&
              voiceSameAmount(ci['amount'], li['amount'])) {
            pick = j;
            break;
          }
        }
      }
      if (pick < 0 || used.contains(pick)) {
        merged.add(li);
        continue;
      }
      used.add(pick);
      rowOf[pick] = idx;
      final next = voiceApplyCloudToItem(li, cloudItems[pick], x, text: text);
      if (!identical(next, li)) any = true;
      merged.add(next);
    }
    if (!any && res['clarify'] == null) return null;
  }
  for (final it in merged) {
    if (!_truthy(it['raw'])) it['raw'] = text;
    if (it['cloud'] == true) it['source'] = 'cloud-ai';
  }
  Json? clarify;
  final cl = res['clarify'];
  if (cl is Map) {
    final n = jsNumber(cl['item']);
    final at = n.isFinite ? n.toInt() : -1;
    if (n == at && rowOf.containsKey(at)) {
      clarify = {
        'row': rowOf[at],
        'field': cl['field'],
        'question': cl['question'],
        'options': cl['options'],
      };
    }
  }
  return (items: merged, clarify: clarify);
}
