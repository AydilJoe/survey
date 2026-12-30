// Kira AI+ (cloud), the client half of app/ai-cloud.js and app/ai-redact.js:
// who may call it, what is stripped on the phone first, which data kind a
// task sends (asked once per kind), and the same checks as the server on
// what comes back. Pure: the HTTP call is AiPlusApi.run.
import '../data/js.dart' show jsNumber, jsRound, jsTruthy;
import '../data/offered.dart';
import '../data/state.dart' show Json;
import '../data/tier.dart' show aiSubIsActive, isTrialActive;

String _str(Object? v) => v is String ? v : '';

/// AI_PLUS_DEFAULT_FLAG / aiPlusFlagOn: on unless the vault switches it off.
bool aiPlusFlagOn(Json raw) {
  final f = raw['flags'];
  return !(f is Map && f['aiPlus'] == false);
}

/// aiCloudHasEntitlement: an AI+ subscription, or Pro / the trial with the
/// server's token for it.
bool aiCloudHasEntitlement(Json raw, int nowMs) {
  final sub = raw['aiSub'] is Map ? raw['aiSub'] as Map : null;
  if (aiSubIsActive(sub, nowMs) && _str(sub?['subToken']).isNotEmpty) {
    return true;
  }
  if (jsTruthy(raw['pro'])) {
    final lic = raw['license'];
    if (lic is Map && _str(lic['token']).isNotEmpty) return true;
    if (sub?['tier'] == 'pro_taste' && _str(sub?['tierToken']).isNotEmpty) {
      return true;
    }
  }
  if (isTrialActive(raw, nowMs) &&
      sub?['tier'] == 'trial' &&
      _str(sub?['tierToken']).isNotEmpty) {
    return true;
  }
  return false;
}

/// aiCloudAllowed: the flag, the Settings switch and an entitlement, where
/// this platform offers AI+ at all.
bool aiCloudAllowed(Json raw, int nowMs) =>
    aiPlusOffered &&
    aiPlusFlagOn(raw) &&
    raw['aiPlusEnabled'] == true &&
    aiCloudHasEntitlement(raw, nowMs);

/// AI_QUALITY_WEIGHTS / aiCloudQuality.
const kAiQualityWeights = {'fast': 1, 'smart': 2, 'deep': 10};
String aiCloudQuality(Json raw) {
  final q = _str(raw['aiQuality']).trim().toLowerCase();
  return kAiQualityWeights.containsKey(q) ? q : 'fast';
}

/* ---------- Redaction (ai-redact.js) ---------- */

final _nricRe = RegExp(
  r'\b\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])[-\s]?\d{2}[-\s]?\d{4}\b',
);
final _panRe = RegExp(r'\b(?:\d[ -]?){10,19}\b');
final _emailRe = RegExp(
  r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}',
  caseSensitive: false,
);
final _phoneRe = RegExp(
  r'(?:\+?6?0)(?:1\d[\s-]?\d{3,4}[\s-]?\d{4}|[3-9][\s-]?\d{3,4}[\s-]?\d{4})\b',
);
final _maskedRe = RegExp(r'[*xX•·]{2,}\s?\d{2,6}\b');
final _addressRe = RegExp(
  r'\b(?:No\.?\s*\d+[A-Za-z]?(?:-\d+)?,?\s*|Lot\s+\d+[A-Za-z]?,?\s*)?(?:Jalan|Jln\.?|Lorong|Lrg\.?|Persiaran|Lebuh|Lebuhraya|Taman|Tmn\.?|Bandar|Kampung|Kg\.?|Apt\.?|Blok|Block)\s+[A-Za-z0-9\s,./-]{3,80}(?:,?\s*\d{5}\s+[A-Za-z\s]{2,30})?',
  caseSensitive: false,
);
final _postcodeRe = RegExp(
  r'\b\d{5}\s+(?:Kuala\s+Lumpur|Selangor|Penang|Pulau\s+Pinang|Johor|Johor\s+Bahru|Perak|Ipoh|Sabah|Kota\s+Kinabalu|Sarawak|Kuching|Melaka|Negeri\s+Sembilan|Seremban|Pahang|Kuantan|Kedah|Alor\s+Setar|Kelantan|Kota\s+Bharu|Terengganu|Perlis|Putrajaya|Labuan|Petaling\s+Jaya|Subang\s+Jaya|Shah\s+Alam|Cyberjaya|Puchong|Kajang|Ampang|Cheras|Klang)\b',
  caseSensitive: false,
);
final _moneyRe = RegExp(
  r'(?:\bRM|\bMYR|S\$|\bSGD|\bUSD|\$|\bRp|\bIDR|฿|\bTHB|₱|\bPHP)\s?\d[\d,]*(?:\.\d{1,2})?',
  caseSensitive: false,
);
final _dateRe = RegExp(
  r'\b\d{4}-\d{2}-\d{2}\b|\b\d{1,2}[/-]\d{1,2}[/-]\d{2,4}\b',
);

/// redactPiiText (cloud mode): NRIC, account / card numbers, emails, phone
/// numbers and street addresses go; amounts and dates stay.
String redactPiiText(String text) {
  var t = text;
  if (t.isEmpty) return '';
  final keep = <String>[];
  String hold(Match m) {
    keep.add(m[0]!);
    return '\u0001${keep.length - 1}\u0001';
  }

  t = t.replaceAll(_emailRe, '[email]');
  t = t.replaceAllMapped(_moneyRe, hold);
  t = t.replaceAllMapped(_dateRe, hold);
  t = t.replaceAll(_nricRe, '[nric]');
  t = t.replaceAll(_phoneRe, '[phone]');
  t = t.replaceAll(_maskedRe, '[account]');
  t = t.replaceAllMapped(_panRe, (m) {
    final digits = m[0]!.replaceAll(RegExp(r'\D'), '');
    return digits.length >= 10 && digits.length <= 19 ? '[account]' : m[0]!;
  });
  t = t.replaceAll(_addressRe, '[address]');
  t = t.replaceAll(_postcodeRe, '[address]');
  return t.replaceAllMapped(
    RegExp('\u0001(\\d+)\u0001'),
    (m) => keep[int.parse(m[1]!)],
  );
}

/// redactForCloudAi: every string, and strings inside lists, redacted; a
/// new map (the caller's is never changed).
Json redactForCloudAi(Json input) => {
  for (final e in input.entries)
    e.key: e.key == 'image' || e.key == 'imageMime'
        ? e.value
        : e.value is String
        ? redactPiiText(e.value as String)
        : e.value is List
        ? [
            for (final item in e.value as List)
              item is String
                  ? redactPiiText(item)
                  : item is Map
                  ? {
                      for (final ie in item.entries)
                        ie.key: ie.value is String
                            ? redactPiiText(ie.value as String)
                            : ie.value,
                    }
                  : item,
          ]
        : e.value,
};

/// aiTaskKind: the data kind a task sends; each kind is previewed once.
String aiTaskKind(String task, [Json? input]) {
  if (input != null &&
      jsTruthy(input['image']) &&
      (task == 'receipt-read' || task == 'ea-read')) {
    return 'photo';
  }
  return switch (task) {
    'receipt-read' => 'receipt',
    'statement-read' => 'statement',
    'ea-read' || 'loan-read' => 'document',
    'voice-entry' || 'kira-ask' => 'voice',
    'split-match' || 'split-items' => 'split',
    'transfer-read' => 'screenshot',
    'tax-match' => 'tax',
    'bnpl-read' => 'bnpl',
    'fund-read' => 'fund',
    'cat-pick' => 'category',
    'recap-write' => 'recap',
    _ => 'payee',
  };
}

/// aiKindPreviewed.
bool aiKindPreviewed(Json raw, String task) {
  final k = raw['aiPlusPreviewedKinds'];
  return k is Map && k[aiTaskKind(task)] == true;
}

/// aiBuildRedactedPreview: what the first-send sheet shows.
String aiPreviewSnippet(String task, Json redacted) {
  final items =
      redacted['items'] is List && (task == 'tax-match' || task == 'cat-pick')
      ? (redacted['items'] as List)
            .map((it) => it is Map ? _str(it['text']) : '')
            .join('\n')
      : '';
  var snippet = '';
  for (final k in const [
    'ocrText',
    'text',
    'sentence',
    'question',
    'lines',
    'raw',
    'sender',
    'facts',
  ]) {
    final v = redacted[k];
    if (jsTruthy(v)) {
      snippet = '$v';
      break;
    }
  }
  if (snippet.isEmpty) snippet = items;
  final img = jsTruthy(redacted['image'])
      ? '[downscaled image <=1280px]\n'
      : '';
  final s = snippet.length > 400 ? snippet.substring(0, 400) : snippet;
  final out = '$img$s'.trim();
  return out.isEmpty ? task : out;
}

/* ---------- Checks on what comes back (aiCloudCheck) ---------- */

/// aiCleanLine.
String aiCleanLine(Object? v, int max) {
  if (v is! String) return '';
  final s = v.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.isEmpty ||
      s.length > max ||
      RegExp(r'https?:|www\.|<|>|```', caseSensitive: false).hasMatch(s)) {
    return '';
  }
  return s;
}

List<double> _numbersIn(String text) => [
  for (final m in RegExp(r'\d[\d,]*(?:\.\d+)?').allMatches(text))
    ?double.tryParse(m[0]!.replaceAll(',', '')),
];

/// aiNumbersAllowed: every figure in [text] is one of [sources]'.
bool aiNumbersAllowed(String text, List<String> sources) {
  final want = _numbersIn(text);
  if (want.isEmpty) return true;
  final have = _numbersIn(sources.join(' '));
  return want.every((n) => have.any((h) => (h - n).abs() < 0.005));
}

/// aiCheckAsk: Kira's follow-up question and its 2–4 quick replies.
({String question, List<String> options})? aiCheckAsk(Object? raw, Json input) {
  if (raw is! Map) return null;
  final question = aiCleanLine(raw['question'], 160);
  if (question.isEmpty) return null;
  final src = [
    _str(input['summary']),
    _str(input['question']),
    if (input['history'] is List)
      for (final h in input['history'] as List) '$h',
  ];
  if (!aiNumbersAllowed(question, src) || raw['options'] is! List) return null;
  final options = <String>[];
  for (final o in raw['options'] as List) {
    final opt = aiCleanLine(o, 40);
    if (opt.isEmpty || !aiNumbersAllowed(opt, src)) return null;
    if (!options.any((x) => x.toLowerCase() == opt.toLowerCase())) {
      options.add(opt);
    }
  }
  return options.length >= 2 && options.length <= 4
      ? (question: question, options: options)
      : null;
}

const kKiraAskActions = {
  'open_tax',
  'open_debts',
  'open_reports',
  'open_savings',
  'open_monthly',
  'open_scan',
  'open_statement',
  'prefill_spend',
};

/// The kira-ask branch of aiCloudCheck: a reply ≤ 600, up to three known
/// actions, and a checked follow-up question.
Json? aiCheckKiraAsk(Object? output, Json input) {
  if (output is! Map) return null;
  final r = output['reply'];
  if (r is! String || r.trim().isEmpty) return null;
  var reply = r.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (reply.length > 600) reply = reply.substring(0, 600);
  final actions = <Json>[];
  if (output['actions'] is List) {
    for (final a in (output['actions'] as List).take(3)) {
      if (a is! Map || !kKiraAskActions.contains(a['kind'])) continue;
      final label = _str(a['label']).trim();
      if (label.isEmpty) continue;
      final row = <String, dynamic>{
        'kind': a['kind'],
        'label': label.length > 48 ? label.substring(0, 48) : label,
      };
      final s = _str(a['sentence']).trim();
      if (a['kind'] == 'prefill_spend' && s.isNotEmpty) {
        row['sentence'] = s.length > 140 ? s.substring(0, 140) : s;
      }
      actions.add(row);
    }
  }
  final out = <String, dynamic>{'reply': reply};
  if (actions.isNotEmpty) out['actions'] = actions;
  final ask = aiCheckAsk(output['ask'], input);
  if (ask != null) {
    out['ask'] = {'question': ask.question, 'options': ask.options};
  }
  return out;
}

/* ---------- voice-entry (v2: several items + a clarify question) ---------- */

double? _finiteAmt(Object? v) {
  final n = v is num ? v.toDouble() : jsNumber(v);
  return n.isFinite && n > 0 && n <= 1e9 ? jsRound(n * 100) / 100 : null;
}

/// aiAmountInText: [amount] is a figure [text] says.
bool aiAmountInText(Object? amount, String text) {
  final target = _finiteAmt(amount);
  if (target == null) return false;
  return RegExp(r'\d[\d,]*(?:\.\d{1,2})?').allMatches(text).any((m) {
    final n = double.tryParse(m[0]!.replaceAll(',', ''));
    return n != null && (n - target).abs() < 0.005;
  });
}

/// aiInList: exact first, then case-insensitive.
String? aiInList(Object? val, Object? list) {
  if (val is! String || list is! List) return null;
  final t = val.trim();
  if (t.isEmpty) return null;
  for (final x in list) {
    if (x == t) return t;
  }
  for (final x in list) {
    if ('$x'.toLowerCase() == t.toLowerCase()) return '$x';
  }
  return null;
}

final _cjk = RegExp(r'[一-鿿]');
final _notLatin = RegExp(r'[^a-z0-9]');
final _figure = RegExp(r'\d[\d,]*(?:\.\d{1,2})?');

/// aiCheckClarify: AI+'s follow-up on a voice entry; [kept] maps the
/// cloud's item index to the kept list's.
Json? aiCheckClarify(
  Object? raw,
  Json input,
  String sentence,
  Map<int, int> kept,
) {
  if (raw is! Map) return null;
  final atN = jsNumber(raw['item']);
  if (!atN.isFinite || atN != atN.truncateToDouble()) return null;
  final at = atN.toInt();
  if (!kept.containsKey(at)) return null;
  final field = raw['field'] is String
      ? (raw['field'] as String).trim().toLowerCase()
      : '';
  if (!const ['kind', 'category', 'wallet', 'person'].contains(field)) {
    return null;
  }
  final question = raw['question'] is String
      ? (raw['question'] as String).replaceAll(RegExp(r'\s+'), ' ').trim()
      : '';
  if (question.isEmpty ||
      question.length > 140 ||
      RegExp(r'https?:|www\.|[<>]', caseSensitive: false).hasMatch(question)) {
    return null;
  }
  for (final m in _figure.allMatches(question)) {
    if (!aiAmountInText(jsNumber(m[0]!.replaceAll(',', '')), sentence)) {
      return null;
    }
  }
  if (raw['options'] is! List) return null;
  final options = <String>[];
  for (final o in raw['options'] as List) {
    String? v;
    if (field == 'kind') {
      final k = o is String ? o.trim().toLowerCase() : '';
      v = k == 'in' || k == 'income'
          ? 'in'
          : (k == 'out' || k == 'spend' ? 'out' : null);
    } else if (field == 'category') {
      v = aiInList(o, input['categories']);
    } else if (field == 'wallet') {
      v = aiInList(o, input['wallets']);
    } else {
      v =
          aiInList(o, input['people']) ??
          (o is String &&
                  o.trim().isNotEmpty &&
                  o.trim().length <= 40 &&
                  sentence.toLowerCase().contains(o.trim().toLowerCase())
              ? o.trim()
              : null);
    }
    if (v == null) return null;
    if (!options.contains(v)) options.add(v);
  }
  return options.length >= 2 && options.length <= 4
      ? {
          'item': kept[at],
          'field': field,
          'question': question,
          'options': options,
        }
      : null;
}

/// The voice-entry branch of aiCloudCheck.
Json? aiCheckVoiceEntry(Object? output, Json input) {
  if (output is! Map) return null;
  final sentence = _str(input['sentence']);
  const kinds = {'spend', 'income', 'debt'};
  final hasDigit = RegExp(r'\d').hasMatch(sentence);
  String? noteIn(Object? rawNote) {
    if (rawNote is! String) return null;
    var clean = rawNote.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.length > 120) clean = clean.substring(0, 120);
    if (clean.isEmpty) return null;
    final hayRaw = sentence.toLowerCase();
    final hayLatin = hayRaw.replaceAll(_notLatin, '');
    if (hayRaw.trim().isEmpty) return null;
    final cjk = _cjk.allMatches(clean).map((m) => m[0]!).toList();
    if (cjk.isNotEmpty && !cjk.every(hayRaw.contains)) return null;
    final words = clean
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(_notLatin, ''))
        .where((w) => w.length >= 2)
        .toList();
    if (words.isNotEmpty && !words.every(hayLatin.contains)) return null;
    return cjk.isNotEmpty || words.isNotEmpty ? clean : null;
  }

  Json? checkSplit(Object? rawSplit) {
    if (rawSplit is! Map || rawSplit['people'] is! List) return null;
    final mode = rawSplit['mode'] == 'exact' ? 'exact' : 'equal';
    final people = <Json>[];
    for (final p in (rawSplit['people'] as List).take(10)) {
      if (p is! Map) continue;
      final pn = p['name'];
      var name = aiInList(pn, input['people']);
      if (name == null &&
          pn is String &&
          pn.trim().isNotEmpty &&
          sentence.toLowerCase().contains(pn.trim().toLowerCase())) {
        final t = pn.trim();
        name = t.length > 40 ? t.substring(0, 40) : t;
      }
      if (name == null) continue;
      final row = <String, dynamic>{'name': name};
      if (p['share'] != null) {
        final sh = _finiteAmt(p['share']);
        if (sh != null && (!hasDigit || aiAmountInText(sh, sentence))) {
          row['share'] = sh;
        }
      }
      people.add(row);
    }
    return people.isEmpty ? null : {'mode': mode, 'people': people};
  }

  Json? checkItem(Object? raw) {
    if (raw is! Map) return null;
    final kind = raw['kind'] is String
        ? (raw['kind'] as String).trim().toLowerCase()
        : '';
    if (!kinds.contains(kind)) return null;
    final a = raw['amount'] != null ? _finiteAmt(raw['amount']) : null;
    if (a == null) return null;
    if (hasDigit && !aiAmountInText(a, sentence)) return null;
    final item = <String, dynamic>{'kind': kind, 'amount': a};
    final cat = aiInList(raw['category'], input['categories']);
    if (cat != null) item['category'] = cat;
    final w = aiInList(raw['wallet'], input['wallets']);
    if (w != null) item['wallet'] = w;
    final note = noteIn(raw['note']);
    if (note != null) item['note'] = note;
    final sp = checkSplit(raw['split']);
    if (sp != null) item['split'] = sp;
    return item;
  }

  if (output['items'] is List) {
    final items = <Json>[];
    final kept = <int, int>{};
    final list = (output['items'] as List).take(10).toList();
    for (var i = 0; i < list.length; i++) {
      final clean = checkItem(list[i]);
      if (clean != null) {
        kept[i] = items.length;
        items.add(clean);
      }
    }
    if (items.isEmpty) return null;
    final out = items.length == 1
        ? <String, dynamic>{...items[0], 'items': items}
        : <String, dynamic>{'items': items};
    final clarify = aiCheckClarify(output['clarify'], input, sentence, kept);
    if (clarify != null) out['clarify'] = clarify;
    return out;
  }
  final out = <String, dynamic>{};
  if (output['kind'] != null) {
    final k = output['kind'] is String
        ? (output['kind'] as String).trim().toLowerCase()
        : '';
    if (!kinds.contains(k)) return null;
    out['kind'] = k;
  }
  if (output['amount'] != null) {
    final a = _finiteAmt(output['amount']);
    if (a != null && (!hasDigit || aiAmountInText(a, sentence))) {
      out['amount'] = a;
    }
  }
  final cat = aiInList(output['category'], input['categories']);
  if (cat != null) out['category'] = cat;
  final w = aiInList(output['wallet'], input['wallets']);
  if (w != null) out['wallet'] = w;
  final note = noteIn(output['note']);
  if (note != null) out['note'] = note;
  final sp = checkSplit(output['split']);
  if (sp != null) out['split'] = sp;
  if (out.isEmpty) return null;
  if (out.containsKey('amount')) {
    out['items'] = [
      {
        'kind': out['kind'] ?? 'spend',
        'amount': out['amount'],
        if (out['category'] != null) 'category': out['category'],
        if (out['wallet'] != null) 'wallet': out['wallet'],
        if (out['note'] != null) 'note': out['note'],
        if (out['split'] != null) 'split': out['split'],
      },
    ];
  }
  return out;
}
