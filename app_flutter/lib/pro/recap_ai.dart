// Kira AI+ recap (app/recap.js, task recap-write, web 1.108.0). The recap's
// own fact lines (aggregates only: month and category totals, rises and
// falls, pool names, bills still due; never a transaction, a shop or an
// account) and the app's language (en / ms / zh) go out; the answer is kept
// only if recapTextOk passes (no advice in any of the three languages, no
// number that isn't in the facts, no link or markup, ≤ 420). Once a day per
// month and language, cached in the vault (`recapAi`, never in the CSV); the
// text shows only while its facts are still the facts, else the template.
// Automatic only once the "recap" preview was agreed to; before that the
// card offers one quiet "Write it with Kira AI+".
library;

import '../ai/device_ai.dart' show aiReadyKit, aiThinking;

import 'package:material_ui/material_ui.dart';

import '../data/glance.dart' show monthYearOf, toSen;
import '../data/js.dart';
import '../data/reports.dart';
import '../data/state.dart';
import '../i18n.dart';
import '../money.dart';
import 'ai_cloud.dart' show aiCloudAllowed, aiKindPreviewed;
export 'ai_cloud.dart' show aiKindPreviewed;
import 'ai_cloud_ui.dart' show aiCloudRun;
import 'ai_plus.dart' show AiPlusApi;

String _rm(double x) => formatRm(toSen(x));
double _r2(double x) => (x * 100).roundToDouble() / 100;

/// recapFactLines: every number the writer may use, already formatted.
String recapFactLines(RecapFacts f) {
  final m = monthYearOf(f.month), p = monthYearOf(f.prev);
  final l = <String>[
    f.full
        ? 'Period: all of $m'
        : 'Period: $m, day 1 to ${f.day} (the month is not over)',
    'Month: ${f.month}${f.full ? '' : ', day ${f.day}'}; previous month: ${f.prev}',
    'Spent: ${_rm(f.spent)}',
  ];
  final prevSpent = f.prevSpent;
  if (prevSpent != null) {
    final diff = _r2(f.spent - prevSpent);
    final how = diff < 0
        ? '${_rm(-diff)} less now'
        : diff > 0
        ? '${_rm(diff)} more now'
        : 'the same';
    l.add(
      '${f.full ? 'All of $p' : 'Same days of $p'}: ${_rm(prevSpent)} ($how)',
    );
  }
  final top = f.top, rise = f.rise, fall = f.fall;
  if (top != null) l.add('Biggest category: ${top.name}, ${_rm(top.amount)}');
  if (rise != null) l.add('Biggest rise: ${rise.name}, up ${_rm(rise.delta)}');
  if (fall != null) {
    l.add('Biggest fall: ${fall.name}, down ${_rm(-fall.delta)}');
  }
  if (f.poolsOver.isNotEmpty) {
    l.add('Over its budget pool: ${f.poolsOver.join(', ')}');
  }
  if (f.billsLeft > 0) {
    l.add('Recurring bills still due this month: ${f.billsLeft}');
  }
  return l.join('\n');
}

List<double> _numbers(String s) => [
  for (final m in RegExp(r'\d[\d,]*(?:\.\d+)?').allMatches(s))
    ?double.tryParse(m.group(0)!.replaceAll(',', '')),
];

final _adviceEn = RegExp(
  r'\b(should|must|recommend\w*|suggest\w*|consider|try to|need to|advise\w*|tip)\b',
  caseSensitive: false,
);
final _adviceMs = RegExp(
  r'\b(sepatutnya|patut(lah)?|harus(lah)?|mesti(lah)?|disyorkan|syorkan|sarankan|disarankan|cadangkan|dicadangkan|cubalah|pertimbangkan|nasihat\w*|tip)\b',
  caseSensitive: false,
);
final _adviceZh = RegExp(r'应该|应当|建议|必须|最好|不妨|考虑|试着|尝试|推荐|劝你|务必');

/// recapTextOk (app/recap.js; keep in step with the server's recap-write).
bool recapTextOk(Object? text, String factLines) {
  final t = jsString(text).trim();
  if (t.isEmpty ||
      t.length > 420 ||
      RegExp(r'https?:|www\.|[#*_`<>]').hasMatch(t) ||
      _adviceEn.hasMatch(t) ||
      _adviceMs.hasMatch(t) ||
      _adviceZh.hasMatch(t)) {
    return false;
  }
  final allowed = _numbers(factLines);
  return _numbers(t).every((n) => allowed.any((a) => (a - n).abs() < 0.005));
}

/// The client check (aiCloudCheck recap-write).
Json? recapWriteCheck(Object? output, Json input) {
  if (output is! Map || output['text'] is! String) return null;
  final text = (output['text'] as String)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return recapTextOk(text, jsString(input['facts'])) ? {'text': text} : null;
}

const _langs = {'en', 'ms', 'zh'};

bool recapCloudOn(Json st, DateTime now) =>
    _langs.contains(appLang) && aiCloudAllowed(st, now.millisecondsSinceEpoch);

String recapCloudSlot(RecapFacts f) => '${f.month}|$appLang';

/// The cached recap for this month and language, if any.
Json? recapCloudCached(Json st, RecapFacts f) {
  final c = st['recapAi'];
  return c is Map && c['slot'] == recapCloudSlot(f)
      ? Map<String, dynamic>.from(c)
      : null;
}

/// The Kira AI+ text to show now (cached and still true), else null.
String? recapCloudText(Json st, RecapFacts f) {
  final c = recapCloudCached(st, f);
  final text = jsString(c?['text']);
  return c != null && c['facts'] == recapFactLines(f) && text.isNotEmpty
      ? text
      : null;
}

/// Ask automatically now? On, previewed, and not asked today.
bool recapCloudDue(Json st, RecapFacts f, DateTime now) =>
    recapCloudOn(st, now) &&
    aiKindPreviewed(st, 'recap-write') &&
    recapCloudText(st, f) == null &&
    jsString(recapCloudCached(st, f)?['day']) != _day(now);

String _day(DateTime d) =>
    '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// recapAskCloud: one call; '' when nothing usable came back.
Future<String> recapAskCloud(
  BuildContext context, {
  required DuitfulState state,
  required AiPlusApi api,
  required RecapFacts facts,
  required DateTime now,
  required VoidCallback save,
  bool tap = false,
}) async {
  final st = state.raw;
  if (!recapCloudOn(st, now)) return '';
  final lines = recapFactLines(facts);
  final today = _day(now);
  final cached = recapCloudCached(st, facts);
  if (cached != null && cached['day'] == today && !tap) {
    return cached['facts'] == lines ? jsString(cached['text']) : '';
  }
  var text = '';
  try {
    final out = await aiCloudRun(
      context,
      state: state,
      api: api,
      task: 'recap-write',
      input: {'facts': lines, 'lang': appLang},
      now: now,
      save: save,
      check: recapWriteCheck,
    );
    text = jsString(out.result?['text']);
  } catch (_) {
    text = '';
  }
  // A refused preview sends nothing and costs nothing: no day is used up.
  if (text.isEmpty && !aiKindPreviewed(st, 'recap-write')) return '';
  st['recapAi'] = {
    'slot': recapCloudSlot(facts),
    'day': today,
    'facts': lines,
    'text': text,
  };
  save();
  return text;
}

/// "Couldn't write it" line for a tap that came back empty.
String get recapCloudFailed =>
    tr("Kira AI+ couldn't write it this time. Your recap is unchanged.");

/// recapAskAi: in English only, the phone's own AI may reword the fact
/// lines (8 s at most, badge only); kept only if recapTextOk passes. One ask
/// per set of facts ([recapDeviceCache]); '' = the template.
final Map<String, String> recapDeviceCache = {};

Future<String> recapAskDevice(Json st, RecapFacts f) async {
  if (appLang != 'en') return '';
  final lines = recapFactLines(f);
  final key = '$lines|$appLang';
  final had = recapDeviceCache[key];
  if (had != null) return had;
  recapDeviceCache[key] = '';
  final kit = await aiReadyKit(st);
  if (kit == null) return '';
  final r = await aiThinking.run(() => kit.writeRecap(lines), timeoutMs: 8000);
  final text = (r ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  final ok = recapTextOk(text, lines) ? text : '';
  recapDeviceCache[key] = ok;
  return ok;
}
