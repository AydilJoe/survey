// The phone's own AI for voice rows the rules are unsure of (web voice.js
// voiceAiWants / voiceAiApply / voiceAiLabelRun): asked only when nothing
// learned answered and the rules said "Others" or guessed the direction from
// a weak word; ≤ 6 rows, 6 s each, badge only. It labels one row's words:
// money in or out, a category from the app's list, a short note made of the
// row's own words. It never returns an amount; the amount is the rules'.
import '../ai/device_ai.dart';
import '../data/state.dart' show Json;
import 'voice_parse.dart' show voiceInferCategory;

const kVoiceAiMax = 6;
const kVoiceAiTimeoutMs = 6000;

bool _t(Object? v) => v != null && v != false && v != '' && v != 0;

bool _hasSplit(Json it) {
  final sp = it['split'];
  return sp is Map && sp['people'] is List && (sp['people'] as List).isNotEmpty;
}

/// voiceAiWants.
bool voiceAiWants(Json it) {
  final amount = it['amount'];
  if (amount is! num || amount <= 0) return false;
  if (it['entryKind'] == 'debt' ||
      _t(it['learned']) ||
      _t(it['ai']) ||
      _t(it['cloud']) ||
      _t(it['touched']) ||
      _t(it['userKind']) ||
      _t(it['userCat'])) {
    return false;
  }
  if (_hasSplit(it)) return false;
  final from = it['kindFrom'];
  if (from == 'learn' || from == 'history' || from == 'word') return false;
  return (it['entryKind'] == 'expense' && it['category'] == 'Others') ||
      from == 'weak';
}

/// voiceAiApply: one checked answer onto the row; true when it changed.
bool voiceAiApply(Json it, AiVoice? ans, List<String> cats) {
  if (ans == null) return false;
  var changed = false;
  if (ans.direction == 'income' &&
      it['entryKind'] == 'expense' &&
      !_hasSplit(it)) {
    it['spendCat'] = it['category'];
    it['entryKind'] = 'income';
    it['category'] = 'Income';
    it['split'] = null;
    changed = true;
  } else if (ans.direction == 'spend' && it['entryKind'] == 'income') {
    it['entryKind'] = 'expense';
    it['category'] = voiceInferCategory('${it['note'] ?? ''}');
    changed = true;
  }
  if (it['entryKind'] == 'expense') {
    final cat = aiCategoryIn(ans.category, cats);
    if (cat.isNotEmpty && cat != it['category'] && cat != 'Income') {
      it['category'] = cat;
      changed = true;
    }
  }
  // A note must be the row's own words, with no figures: never a made-up name.
  final note = ans.note.isNotEmpty && !RegExp(r'\d').hasMatch(ans.note)
      ? aiNameInText(ans.note, '${it['raw'] ?? ''}')
      : '';
  if (note.isNotEmpty &&
      note.toLowerCase() != '${it['note'] ?? ''}'.toLowerCase()) {
    final n = note[0].toUpperCase() + note.substring(1);
    it['note'] = n.length > 80 ? n.substring(0, 80) : n;
    changed = true;
  }
  if (changed) {
    it['ai'] = true;
    it['kindFrom'] = 'ai';
  }
  return changed;
}

/// voiceAiLabelRun over [items] (changed in place). [still] says whether the
/// sheet shows the same thing; [onRow] redraws after each answer.
Future<int> voiceDeviceLabel(
  Json st,
  List<Json> items,
  List<String> cats, {
  required bool Function() still,
  required void Function() onRow,
}) async {
  final ask = items.where(voiceAiWants).take(kVoiceAiMax).toList();
  if (ask.isEmpty) return 0;
  final kit = await aiReadyKit(st);
  if (kit == null) return 0;
  final list = cats.where((c) => c != 'Income').take(40).toList();
  var n = 0;
  for (final it in ask) {
    if (!still()) break;
    final raw = '${it['raw'] ?? ''}';
    final ans = parseAiVoiceReply(
      await aiThinking.run(
        () =>
            kit.readVoice(raw.length > 200 ? raw.substring(0, 200) : raw, list),
        timeoutMs: kVoiceAiTimeoutMs,
      ),
    );
    if (!still() || _t(it['userKind']) || _t(it['userCat'])) continue;
    final amount = it['amount'];
    if (voiceAiApply(it, ans, list)) {
      it['amount'] = amount;
      n++;
      onRow();
    }
  }
  return n;
}
