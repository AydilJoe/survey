// Kira AI+ and the EA form (app/tax.js eaCloudAssist / eaRetryRead, task
// ea-read). Figures go into EMPTY boxes only and are tagged AI+; the Section
// B total is never filled; the check is recomputed from what is there.
//
// - After the phone reads the form and boxes are still missing, the
//   redacted text is checked once: every figure must be printed in it.
// - "Read again with Kira AI+" (1.108.0, photos only): a smaller copy of
//   page 1 with the phone's text; the server checked the figures against
//   its own reading of the picture. One per form.
library;

import 'package:material_ui/material_ui.dart';

import '../data/js.dart' show jsRound;
import '../data/state.dart';
import '../pro/ai_cloud.dart' show aiAmountInText;
import '../pro/ai_cloud_ui.dart' show aiCloudRun;
import '../pro/ai_plus.dart' show AiPlusApi;
import '../pro/ai_plus_sheet.dart' show aiHub;
import 'ea_extract.dart';

/// Kira AI+ for the EA form; tests put a fake here.
AiPlusApi? Function() eaAiApi = () => aiHub?.api;

const kEaAiFields = [
  'b1a', 'b1b', 'b1c', 'b1d', 'b1e', 'b2', 'b3', 'b4', 'b5', //
  'd1', 'd2', 'd3', 'd4', 'd5', 'e1', 'e2',
];

/// eaWantsCloud: a box the form should have is still empty.
bool eaWantsCloud(EaResult res) {
  final f = res.fields;
  return res.year == 0 ||
      f.isEmpty ||
      !f.containsKey('bTotal') ||
      !f.containsKey('d1') ||
      !f.containsKey('e1') ||
      !f.containsKey('e2') ||
      !kEaIncomeParts.any(f.containsKey);
}

/// eaMergeAi: what was added (ids) and the year, if it was missing.
/// [typed]: boxes the person has typed in (never filled).
({Set<String> ids, int year}) eaMergeAi(
  EaResult res,
  Object? ai,
  String text, {
  bool image = false,
  Set<String> typed = const {},
}) {
  final ids = <String>{};
  if (ai is! Map) return (ids: ids, year: 0);
  bool printed(double n) => image || aiAmountInText(n, text);
  double? numOf(Object? v) {
    final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
    return n != null && n.isFinite ? n : null;
  }

  for (final id in kEaAiFields) {
    final n = numOf(ai[id]);
    if (ai[id] == null || n == null || n < 0 || res.fields.containsKey(id)) {
      continue;
    }
    if (!printed(n) || typed.contains(id)) continue;
    res.fields[id] = EaFigure(jsRound(n * 100) / 100, '', ai: true);
    ids.add(id);
  }
  // Pension total (C) only when the form's own C lines weren't found.
  final c = numOf(ai['c']);
  if (ai['c'] != null &&
      c != null &&
      c > 0 &&
      !res.fields.containsKey('c1') &&
      !res.fields.containsKey('c2') &&
      printed(c)) {
    res.fields['c1'] = EaFigure(jsRound(c * 100) / 100, '', ai: true);
    ids.add('c1');
  }
  var year = 0;
  final y = ai['year'];
  if (res.year == 0 &&
      y is int &&
      y >= 2015 &&
      y <= 2035 &&
      (image || text.contains('$y'))) {
    year = y;
    res.year = y;
  }
  if (ids.isNotEmpty || year != 0) eaRecheck(res);
  return (ids: ids, year: year);
}

/// One ea-read call. Null: nothing came back (off, refused, offline, cap).
Future<Json?> eaCloudRead(
  BuildContext context, {
  required DuitfulState state,
  required AiPlusApi api,
  required String text,
  ({String image, String imageMime})? photo,
  required DateTime now,
  required VoidCallback save,
}) async {
  final t = text.length > 16000 ? text.substring(0, 16000) : text;
  if (photo == null && t.trim().isEmpty) return null;
  try {
    final out = await aiCloudRun(
      context,
      state: state,
      api: api,
      task: 'ea-read',
      input: {
        if (t.trim().isNotEmpty) 'text': t,
        if (photo != null) ...{
          'image': photo.image,
          'imageMime': photo.imageMime,
        },
      },
      now: now,
      save: save,
      check: (o, _) => o is Map ? Map<String, dynamic>.from(o) : null,
    );
    return out.result;
  } catch (_) {
    return null;
  }
}
