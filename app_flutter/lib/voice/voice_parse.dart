// Talk to Kira, the sentence parser (voice.js: parseVoiceSentence,
// voiceItemsByRules and their helpers). Pure: EN / BM / Manglish / ZH,
// offline, deterministic. Nothing here saves anything; the sheet asks first.
//
// Results are plain maps in the web's shape (raw, entryKind, amount,
// category, note, walletId, walletName, debtId, debtName, split, source), so
// test/voice_parse_test.dart can compare them with what voice.js returns.
import '../data/js.dart' show jsRound;
import '../data/state.dart' show Json;

const _catKeywords = <(String, String)>[
  (
    'Food',
    r'\b(nasi|lemak|goreng|mamak|kopi|teh|makan|lunch|dinner|breakfast|supper|food|coffee|cafe|starbucks|zus|mcd|kfc|burger|pizza|sushi|ramen|roti|mee|laksa|cendol|boba|tea|drink|snack|bakery|restaurant|kedai\s*kopi|hawker|tapau|bungkus)\b|[饭面茶咖啡吃餐食粉鸡鸭鱼]',
  ),
  (
    'Groceries',
    r'\b(grocer|groceries|jaya\s*grocer|village\s*grocer|mydin|lotus|aeon|giant|econsave|99\s*speedmart|speedmart|kk\s*mart|market|pasar|sayur|buah|supermarket|mart)\b|[菜超市水果杂货]',
  ),
  (
    'Transport',
    r'\b(grab|petrol|fuel|ron95|ron97|shell|petronas|caltex|bhp|tol|toll|tng\s*rfid|rfid|parking|parkir|mrt|lrt|ktm|erl|monorail|bus|bas|taxi|teksi|uber|flight|train|servicing|tyre|car\s*wash)\b|[油打油停车车费搭车]',
  ),
  (
    'Bills',
    r'\b(tnb|electric|elektrik|air\s*selangor|water|syabas|unifi|time\s*fibre|maxis|celcom|digi|umobile|yes|wifi|internet|broadband|astro|netflix|spotify|icloud|youtube|bill|bil|rent|sewa|indah\s*water|cukai|assessment)\b|[电水网费账单房租]',
  ),
  (
    'Health',
    r'\b(clinic|klinik|hospital|doctor|doktor|dentist|dental|pharmacy|farmasi|watsons|guardian|caring|ubat|medicine|vitamin|checkup|mc|physio|optical|spectacles)\b|[医诊所药牙科]',
  ),
  (
    'Shopping',
    r'\b(shopee|lazada|tiktok\s*shop|uniqlo|h&m|zara|ikea|mr\s*diy|daiso|decathlon|padini|nike|adidas|clothes|baju|kasut|shoes|bag|beg|gift|hadiah|gadget|phone|laptop|shopping|beli)\b|[买购物衣服鞋]',
  ),
];

RegExp _ci(String src) => RegExp(src, caseSensitive: false);

final _catRes = [for (final (c, s) in _catKeywords) (c, _ci(s))];

/// Spoken word → integer, Malay and English.
const wordNums = <String, int>{
  'zero': 0, 'kosong': 0, //
  'one': 1, 'satu': 1, 'se': 1, 'a': 1,
  'two': 2, 'dua': 2,
  'three': 3, 'tiga': 3,
  'four': 4, 'empat': 4,
  'five': 5, 'lima': 5,
  'six': 6, 'enam': 6,
  'seven': 7, 'tujuh': 7,
  'eight': 8, 'lapan': 8,
  'nine': 9, 'sembilan': 9,
  'ten': 10, 'sepuluh': 10,
  'eleven': 11, 'sebelas': 11,
  'twelve': 12,
  'thirteen': 13, 'fourteen': 14, 'fifteen': 15, 'sixteen': 16,
  'seventeen': 17, 'eighteen': 18, 'nineteen': 19,
  'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50, 'sixty': 60,
  'seventy': 70, 'eighty': 80, 'ninety': 90,
};

const _zhDigits = <String, int>{
  '零': 0, '一': 1, '二': 2, '两': 2, '三': 3, //
  '四': 4, '五': 5, '六': 6, '七': 7, '八': 8, '九': 9,
};

double voiceRound2(num n) => jsRound(n * 100.0) / 100;

String _cap(String s) =>
    s.isEmpty ? s : s.substring(0, 1).toUpperCase() + s.substring(1);

typedef SpokenNumber = ({double value, String matched});

final _zhNumRe = RegExp(
  r'([零一二两三四五六七八九十百千]+)\s*(?:块|元|令吉|马币)(?:\s*([零一二两三四五六七八九])(?:毛|角)?)?',
);

SpokenNumber? parseChineseNumber(String str) {
  final m = _zhNumRe.firstMatch(str);
  if (m == null) return null;
  int intZh(String s) {
    var total = 0, cur = 0;
    for (final ch in s.split('')) {
      if (_zhDigits.containsKey(ch)) {
        cur = _zhDigits[ch]!;
      } else if (ch == '十') {
        total += (cur == 0 ? 1 : cur) * 10;
        cur = 0;
      } else if (ch == '百') {
        total += (cur == 0 ? 1 : cur) * 100;
        cur = 0;
      } else if (ch == '千') {
        total += (cur == 0 ? 1 : cur) * 1000;
        cur = 0;
      }
    }
    return total + cur;
  }

  final whole = intZh(m[1]!);
  final tenths = m[2] != null ? (_zhDigits[m[2]] ?? 0) * 0.1 : 0;
  final v = voiceRound2(whole + tenths);
  return v > 0 ? (value: v, matched: m[0]!) : null;
}

int? _wordChunk(List<String> tokens) {
  var total = 0, current = 0, used = 0;
  for (final w in tokens) {
    if (w == 'and' || w == 'dan') {
      if (used > 0) continue;
      break;
    }
    if (w == 'belas') {
      if (current >= 1 && current <= 9) {
        current += 10;
        used++;
        continue;
      }
      break;
    }
    if (w == 'puluh') {
      current = (current == 0 ? 1 : current) * 10;
      used++;
      continue;
    }
    if (w == 'ratus' || w == 'hundred') {
      current = (current == 0 ? 1 : current) * 100;
      used++;
      continue;
    }
    if (w == 'seratus') {
      current += 100;
      used++;
      continue;
    }
    if (w == 'ribu' || w == 'thousand') {
      total += (current == 0 ? 1 : current) * 1000;
      current = 0;
      used++;
      continue;
    }
    if (w == 'seribu') {
      total += 1000;
      used++;
      continue;
    }
    final n = wordNums[w];
    if (n != null) {
      current += n;
      used++;
      continue;
    }
    break;
  }
  return used > 0 ? total + current : null;
}

final _azRe = RegExp('[a-z]+');
const _numWords = {
  'belas', 'puluh', 'ratus', 'seratus', 'hundred', //
  'ribu', 'seribu', 'thousand',
};

/// voiceParseSpokenNumber: "dua belas ringgit lima puluh sen" → 12.50.
SpokenNumber? voiceParseSpokenNumber(String text) {
  final zh = parseChineseNumber(text);
  if (zh != null) return zh;
  final tokens = [for (final m in _azRe.allMatches(text.toLowerCase())) m[0]!];
  for (var i = 0; i < tokens.length; i++) {
    final n = _wordChunk(tokens.sublist(i));
    if (n == null || n <= 0) continue;
    var j = i;
    while (j < tokens.length &&
        (wordNums.containsKey(tokens[j]) ||
            _numWords.contains(tokens[j]) ||
            (j > i && (tokens[j] == 'and' || tokens[j] == 'dan')))) {
      j++;
    }
    final next = j < tokens.length ? tokens[j] : '';
    var val = n.toDouble();
    var endIdx = j;
    if (const {'ringgit', 'rm', 'myr', 'dollars', 'bucks'}.contains(next)) {
      endIdx = j + 1;
      final sen = _wordChunk(tokens.sublist(endIdx));
      if (sen != null && sen > 0 && sen < 100) {
        var k = endIdx;
        while (k < tokens.length &&
            (wordNums.containsKey(tokens[k]) ||
                tokens[k] == 'belas' ||
                tokens[k] == 'puluh')) {
          k++;
        }
        final t = k < tokens.length ? tokens[k] : '';
        if (t == 'sen' || t == 'cents' || t == 'cent') {
          val = voiceRound2(n + sen / 100);
          endIdx = k + 1;
        }
      }
      return (value: val, matched: tokens.sublist(i, endIdx).join(' '));
    }
  }
  return null;
}

final _contactLead = _ci(
  r'^(?:from|with|to|dari|daripada|dengan|sama|向|和|跟)\s+',
);
final _contactNot = _ci(
  r'^(me|myself|saya|aku|half|separuh|equal|equally|duitful|it|them|him|her)$',
);

List<String> voiceMatchContacts(List<String> names, List<String> known) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in names) {
    final cleaned = raw
        .replaceFirst(_contactLead, '')
        .replaceAll(RegExp(r'[.,!?]+$'), '')
        .trim();
    if (cleaned.isEmpty || cleaned.length > 40) continue;
    if (_contactNot.hasMatch(cleaned)) continue;
    final hit = known
        .where((k) => k.isNotEmpty && k.toLowerCase() == cleaned.toLowerCase())
        .firstOrNull;
    final name = hit ?? _cap(cleaned);
    if (seen.add(name.toLowerCase())) out.add(name);
  }
  return out;
}

List<String> _peopleList(String chunk, List<String> known) {
  final parts = chunk
      .replaceFirst(_ci(r'\b(?:using|pakai|via|with|on|in|di)\s+.*$'), '')
      .split(_ci(r'\s*(?:,|&|\band\b|\bdan\b|\bsama\b|和|跟)\s*'));
  return voiceMatchContacts(parts, known);
}

const voiceExactSplitSrc =
    r'\b(?:request|ask|charge|minta|claim)\s+(?:rm|myr|\$)?\s*(\d+(?:[.,]\d{1,2})?)\s*(?:ringgit|rm|myr)?\s+(?:from|dari|daripada)\s+([a-zA-Z一-鿿][a-zA-Z0-9一-鿿\s,&-]{0,60})';

final _halfRe = _ci(
  r'(?:(?:and|dan|,)\s*)?(?:(?:split|bahagi|kongsi)\s+(?:half|50%|dua|separuh)\s+(?:with|from|dengan|sama)|(?:half(?:\s+of\s+(?:the\s+)?(?:amount|it|bill))?|separuh)\s*(?:request|ask|minta|split|bahagi)?\s*(?:from|with|dari|daripada|dengan)|(?:request|ask|minta)\s+(?:half|separuh)\s+(?:from|dari|daripada))\s+([a-zA-Z一-鿿][a-zA-Z0-9一-鿿\s,&-]{0,60})',
);
final _equalRe = _ci(
  r'(?:(?:and|dan|,)\s*)?(?:split(?:\s+(?:it|the\s+bill|equally))?|bahagi(?:\s+sama\s+rata)?|kongsi)\s+(?:with|dengan|sama)\s+([a-zA-Z一-鿿][a-zA-Z0-9一-鿿\s,&-]{0,60})',
);

/// voiceExtractSplit: "request RM 20 from Ali", "split half with Ali",
/// "split with Ali and Siti". The maths stays here, never the AI's.
Json? voiceExtractSplit(String raw, double total, List<String> known) {
  final ex = _ci(voiceExactSplitSrc).firstMatch(raw);
  if (ex != null) {
    final amt = voiceRound2(double.tryParse(ex[1]!.replaceFirst(',', '')) ?? 0);
    final people = _peopleList(ex[2]!, known);
    if (amt > 0 && people.isNotEmpty) {
      final share = total > 0 ? (amt < total ? amt : total) : amt;
      return {
        'mode': 'exact',
        'people': [
          for (final n in people) {'name': n, 'amount': share},
        ],
        'matched': ex[0],
      };
    }
  }
  final half = _halfRe.firstMatch(raw);
  if (half != null) {
    final people = _peopleList(half[1]!, known);
    if (people.isNotEmpty) {
      final share = total > 0 ? voiceRound2(total * 0.5 / people.length) : 0.0;
      return {
        'mode': 'fraction',
        'fraction': 0.5,
        'people': [
          for (final n in people) {'name': n, 'amount': share},
        ],
        'matched': half[0],
      };
    }
  }
  final eq = _equalRe.firstMatch(raw);
  if (eq != null) {
    final people = _peopleList(eq[1]!, known);
    if (people.isNotEmpty) {
      final share = total > 0 ? voiceRound2(total / (people.length + 1)) : 0.0;
      return {
        'mode': 'equal',
        'people': [
          for (final n in people) {'name': n, 'amount': share},
        ],
        'matched': eq[0],
      };
    }
  }
  return null;
}

final _walletCue = _ci(
  r'(?:\b(?:pakai|guna|using|with|via|by|on)\s+|用\s*)([a-z0-9一-鿿][a-z0-9一-鿿\s-]{0,24})',
);

/// voiceMatchWallet: "pakai MAE", "using TNG", or a wallet's name alone.
({Json wallet, String matched})? voiceMatchWallet(
  String text,
  List<Json> wallets,
) {
  if (wallets.isEmpty) return null;
  final lower = text.toLowerCase();
  final cue = _walletCue.firstMatch(lower);
  if (cue != null) {
    final cand = cue[1]!.trim();
    for (final w in wallets) {
      final wn = '${w['name'] ?? ''}'.trim();
      if (wn.isEmpty) continue;
      final l = wn.toLowerCase();
      if (cand == l || cand.startsWith('$l ')) {
        final c0 = cue[0]!;
        return (
          wallet: w,
          matched: c0.substring(0, c0.toLowerCase().indexOf(l) + wn.length),
        );
      }
    }
  }
  for (final w in wallets) {
    final wn = '${w['name'] ?? ''}'.trim();
    if (wn.length < 2) continue;
    final m = _ci('(?:^|\\b)${RegExp.escape(wn)}(?:\\b|\$)').firstMatch(text);
    if (m != null) return (wallet: w, matched: m[0]!);
  }
  return null;
}

/// VOICE_CORRECTIONS: what the recogniser mishears. Recognised speech only,
/// never typed text.
final _corrections = <(RegExp, String Function(Match))>[
  (_ci(r'\bnasty\s+lemak\b'), (_) => 'nasi lemak'),
  (_ci(r'\bnasi\s+lemma\b'), (_) => 'nasi lemak'),
  (_ci(r'\bnazi\b'), (_) => 'nasi'),
  (_ci(r'\broti\s+(?:channel|chennai)\b'), (_) => 'roti canai'),
  (_ci(r'\bteh\s+tarek\b'), (_) => 'teh tarik'),
  (_ci(r'\bgrab\s+car\b'), (_) => 'Grab'),
  (_ci(r"\btouch\s+(?:and|n|'n)\s+go\b"), (_) => "Touch 'n Go"),
  (_ci(r'\bduit\s+now\b'), (_) => 'DuitNow'),
  (_ci(r'\bmay\s+bank\b'), (_) => 'Maybank'),
  (
    _ci(
      r'\block\s+my\s+(spending|spend|expenses?|lunch|dinner|breakfast|food|makan)\b',
    ),
    (m) => 'log my ${m[1]}',
  ),
  (_ci(r'\bnama\s+lemak\b'), (_) => 'nasi lemak'),
  (_ci(r'\b(?:to|too)\s+(?=ringgit\b)'), (_) => 'two '),
  (_ci(r'\bfor\s+(?=ringgit\b)'), (_) => 'four '),
];

String voiceCorrectHeard(String text) {
  var out = text;
  for (var i = 0; i < _corrections.length; i++) {
    final (re, to) = _corrections[i];
    out = out.replaceAllMapped(re, to);
    // "lock RM 12" at the very start (non-global in the web, after "lock my").
    if (i == 9) {
      out = out.replaceFirstMapped(_ci(r'^lock\s+(?=rm\b|\d)'), (_) => 'log ');
    }
  }
  return out;
}

String voiceInferCategory(String text) {
  for (final (cat, re) in _catRes) {
    if (re.hasMatch(text)) return cat;
  }
  return 'Others';
}

final _numRe = _ci(
  r'(?:(?:rm|myr|\$)\s*(\d+(?:,\d{3})*(?:\.\d{1,2})?))|(?:(\d+(?:,\d{3})*(?:\.\d{1,2})?)\s*(?:ringgit|rm|myr|bucks|dollars|块|元|令吉)(?:\s*(\d{1,2})\s*(?:sen|cents?)\b)?)',
);
final voiceIncomeRe = _ci(
  r'\b(received|receive|earned|earn|salary|bonus|income|freelance|freelancing|freelancer|commission|komisen|allowance|elaun|side\s+income|dividend|refund|gaji|dapat|terima|pendapatan|upah|found|jumpa|terjumpa|kutip|pungut)\b|工资|薪水|收入|收到|赚了|捡到',
);
final _splitWord = _ci(r'\b(split|bahagi|kongsi)\b');
final _debtPayRe = _ci(
  r'\b(pay\s+debt|paid\s+debt|debt\s+payment|loan\s+payment|bayar\s+hutang|bayar\s+pinjaman|bayar\s+kereta|bayar\s+rumah)\b|[还贷还债还卡]',
);
final _leadRe = _ci(
  r'^[\s,.:;-]*(?:please|tolong|log|add|record|track|note|spent|spend|spending|expenses?|paid|pay|bought|ate|had|received|receive|earned|earn|beli|belanja|rekod|tambah|catat|dapat|terima|bayar|my|for|on|at|untuk|di|saya|aku|i|just|today|tadi|hutang|debt)\b\s*',
);
final _leadZh = RegExp(r'^\s*(?:记一笔|花了|买了|收到|还了)\s*');

/// parseVoiceSentence: one entry from one sentence. [debts] stand in for
/// state.debts (a debt payment names one with a balance).
Json parseVoiceSentence(
  String rawText, {
  List<Json> wallets = const [],
  List<String> contacts = const [],
  List<Json> debts = const [],
}) {
  final raw = rawText.trim();
  if (raw.isEmpty) {
    return {
      'raw': '',
      'amount': 0.0,
      'category': 'Others',
      'note': '',
      'walletId': '',
      'walletName': '',
      'split': null,
      'source': 'local',
    };
  }
  var work = raw;
  var amount = 0.0;
  var amountMatch = '';
  final numM = _numRe.firstMatch(work);
  if (numM != null) {
    amount = voiceRound2(
      double.parse((numM[1] ?? numM[2])!.replaceAll(',', '')) +
          (numM[3] != null ? int.parse(numM[3]!) / 100 : 0),
    );
    amountMatch = numM[0]!;
  } else {
    final spoken = voiceParseSpokenNumber(work);
    if (spoken != null) {
      amount = spoken.value;
      amountMatch = spoken.matched;
    } else {
      final bare = RegExp(r'\b(\d+(?:\.\d{1,2})?)\b').firstMatch(work);
      if (bare != null) {
        amount = voiceRound2(double.parse(bare[1]!));
        amountMatch = bare[0]!;
      }
    }
  }

  final split = voiceExtractSplit(work, amount, contacts);
  if (split != null && '${split['matched']}'.isNotEmpty) {
    work = work.replaceFirst('${split['matched']}', ' ');
  }
  if (amountMatch.isNotEmpty) {
    final at = work.toLowerCase().indexOf(amountMatch.toLowerCase());
    work = at >= 0
        ? '${work.substring(0, at)} ${work.substring(at + amountMatch.length)}'
        : work.replaceFirst(amountMatch, ' ');
  }
  final wHit = voiceMatchWallet(work, wallets);
  if (wHit != null && wHit.matched.isNotEmpty) {
    work = work.replaceFirst(_ci(RegExp.escape(wHit.matched)), ' ');
  }

  final isIncome = voiceIncomeRe.hasMatch(raw) && !_splitWord.hasMatch(raw);
  final isDebtPay = !isIncome && _debtPayRe.hasMatch(raw);
  var debtId = '';
  var debtName = '';
  if (isDebtPay) {
    final lowerRaw = raw.toLowerCase();
    bool owing(Json d) => d['balance'] is num && (d['balance'] as num) > 0;
    final hit =
        debts
            .where(
              (d) =>
                  owing(d) &&
                  '${d['name'] ?? ''}'.isNotEmpty &&
                  lowerRaw.contains('${d['name']}'.toLowerCase()),
            )
            .firstOrNull ??
        debts.where(owing).firstOrNull;
    if (hit != null) {
      debtId = '${hit['id'] ?? ''}';
      debtName = '${hit['name'] ?? ''}';
    }
  }
  final category = isIncome
      ? 'Income'
      : isDebtPay
      ? 'Debt'
      : voiceInferCategory('$work $raw');

  var lead = work;
  for (var n = 0; n < 8; n++) {
    final next = lead.replaceFirst(_leadRe, '').replaceFirst(_leadZh, '');
    if (next == lead) break;
    lead = next;
  }
  var note = lead
      .replaceFirst(
        _ci(
          r'\b(?:spending|expense|expenses|in\s+duitful|dalam\s+duitful|and|dan)\s*$',
        ),
        '',
      )
      .replaceAll(_ci(r'(?:^|\s)(?:ringgit|rm|myr|sen)(?=\s|[,.]|$)'), ' ')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .replaceAll(RegExp(r'^[\s,.:;-]+|[\s,.:;-]+$'), '')
      .trim();
  if (note.isNotEmpty) {
    note = _cap(note);
  } else if (debtName.isNotEmpty) {
    note = debtName;
  } else if (category != 'Others') {
    note = category;
  }
  return {
    'raw': raw,
    'entryKind': isIncome
        ? 'income'
        : isDebtPay && debtId.isNotEmpty
        ? 'debt'
        : 'expense',
    'amount': amount,
    'category': category,
    'note': note.length > 80 ? note.substring(0, 80) : note,
    'walletId': wHit != null ? '${wHit.wallet['id'] ?? ''}' : '',
    'walletName': wHit != null ? '${wHit.wallet['name'] ?? ''}' : '',
    'debtId': debtId,
    'debtName': debtName,
    'split': isIncome || isDebtPay ? null : split,
    'source': 'local',
  };
}

// ---------- Several spends in one sentence (1.89.0) ----------

const kVoiceMaxItems = 10;

final _numSpanRe = _ci(
  r'(?:rm|myr|\$)\s*(\d+(?:,\d{3})*(?:\.\d{1,2})?)(?:\s*(?:ringgit|rm|myr)\b)?|(\d+(?:,\d{3})*(?:\.\d{1,2})?)\s*(?:(?:ringgit|rm|myr|bucks|dollars)\b|块|元|令吉)(?:\s*(\d{1,2})\s*(?:sen|cents?)\b)?',
);
final _zhSpanRe = RegExp(
  r'[零一二两三四五六七八九十百千]+\s*(?:块|元|令吉|马币)(?:\s*[零一二两三四五六七八九](?:毛|角)?)?',
);
const _currencyWords = {'ringgit', 'rm', 'myr', 'dollars', 'bucks'};
final _leadFiller = _ci(
  r"\b(?:please|tolong|log|logged|add|record|track|note|my|me|the|i|i've|just|today|spending|spend|spent|expenses?|paid|pay|bought|buy|ate|eat|had|for|on|at|beli|belanja|rekod|tambah|catat|saya|aku|hari\s+ini|tadi|dan|and|then|also|plus)\b|记一笔|记|花了|买了|今天|我",
);

typedef VoiceSpan = ({int start, int end});

/// voiceAmountSpans: amounts anchored by a currency word ("RM 12",
/// "five ringgit", "12块"); a bare "2 roti canai" is a quantity.
List<VoiceSpan> voiceAmountSpans(String raw) {
  final spans = <({int start, int end})>[
    for (final m in _numSpanRe.allMatches(raw)) (start: m.start, end: m.end),
    for (final m in _zhSpanRe.allMatches(raw)) (start: m.start, end: m.end),
  ];
  final toks = [
    for (final m in _ci('[a-z]+').allMatches(raw))
      (w: m[0]!.toLowerCase(), s: m.start, e: m.end),
  ];
  bool isNum(String w) => wordNums.containsKey(w) || _numWords.contains(w);
  for (var i = 0; i < toks.length; i++) {
    if (!isNum(toks[i].w) || toks[i].w == 'a' || toks[i].w == 'se') continue;
    if (i > 0 && isNum(toks[i - 1].w)) continue;
    var j = i;
    while (j < toks.length &&
        (isNum(toks[j].w) ||
            (j > i &&
                (toks[j].w == 'and' || toks[j].w == 'dan') &&
                j + 1 < toks.length &&
                isNum(toks[j + 1].w)))) {
      j++;
    }
    if (j >= toks.length || !_currencyWords.contains(toks[j].w)) {
      i = j - 1;
      continue;
    }
    var end = toks[j].e;
    var k = j + 1;
    while (k < toks.length && isNum(toks[k].w)) {
      k++;
    }
    if (k > j + 1 &&
        k < toks.length &&
        RegExp(r'^(?:sen|cents?)$').hasMatch(toks[k].w)) {
      end = toks[k].e;
    }
    spans.add((start: toks[i].s, end: end));
    i = j;
  }
  // Stable, like Array.prototype.sort.
  final sorted = [for (var i = 0; i < spans.length; i++) (i: i, s: spans[i])]
    ..sort((a, b) {
      final c = a.s.start.compareTo(b.s.start);
      return c != 0 ? c : a.i.compareTo(b.i);
    });
  final out = <({int start, int end})>[];
  for (final x in sorted) {
    final s = x.s;
    if (out.isNotEmpty && s.start < out.last.end) {
      final prev = out.removeLast();
      out.add((start: prev.start, end: prev.end > s.end ? prev.end : s.end));
      continue;
    }
    out.add(s);
  }
  return out;
}

String voiceTrimJoiners(String s) => s
    .replaceFirst(
      _ci(
        r'^[\s,.;:&+\-，、。；]*(?:(?:and|dan|then|also|plus|lepas\s+tu|pastu|lagi)\b|和|还有|然后)?[\s,.;:&+\-，、。；]*',
      ),
      '',
    )
    .replaceFirst(
      _ci(
        r'[\s,.;:&+\-，、。；]*(?:\b(?:and|dan|then|also|plus)|和|还有|然后)?[\s,.;:&+\-，、。；]*$',
      ),
      '',
    )
    .trim();

final _clauseRe = _ci(
  r'\s*(?:[,;，；。]|\.(?=\s|$))\s*(?:(?:and\s+)?then\b|lepas\s+tu\b|pastu\b|also\b|plus\b|然后|还有)?\s*|\s+(?:and\s+then|then|lepas\s+tu|pastu|lepastu)\s+|然后|还有',
);

/// voiceClauses: "…, then found 50 ringgit" starts a new thought.
List<VoiceSpan> voiceClauses(String raw) {
  final parts = <({int start, int end})>[];
  var last = 0;
  for (final m in _clauseRe.allMatches(raw)) {
    if (m.end == m.start) continue;
    parts.add((start: last, end: m.start));
    last = m.end;
  }
  parts.add((start: last, end: raw.length));
  return [
    for (final c in parts)
      if (c.end > c.start) c,
  ];
}

/// voiceItemSpans: a split's own figure ("request RM 20 from Ali") is not a
/// new item.
List<VoiceSpan> voiceItemSpans(String text) {
  final exact = [
    for (final m in _ci(voiceExactSplitSrc).allMatches(text))
      (start: m.start, end: m.end),
  ];
  return [
    for (final s in voiceAmountSpans(text))
      if (!exact.any((x) => s.start >= x.start && s.start < x.end)) s,
  ];
}

/// voiceItemsByRules: one sentence, one row per anchored amount ("12 ringgit
/// nasi lemak, five ringgit teh tarik"); fewer than two, the single parser.
List<Json> voiceItemsByRules(
  String rawText, {
  List<Json> wallets = const [],
  List<String> contacts = const [],
  List<Json> debts = const [],
}) {
  final raw = rawText.trim();
  Json one(String s) =>
      parseVoiceSentence(s, wallets: wallets, contacts: contacts, debts: debts);
  final whole = one(raw);
  if (raw.isEmpty) return [whole];
  final all = voiceItemSpans(raw);
  if (all.length < 2) return [whole];
  final wHit = voiceMatchWallet(raw, wallets);

  final clauses = <({int start, int end, bool has})>[];
  for (final c in voiceClauses(raw)) {
    final has = all.any((s) => s.start >= c.start && s.start < c.end);
    if (clauses.isNotEmpty) {
      final prev = clauses.last;
      if (!has) {
        clauses.last = (start: prev.start, end: c.end, has: prev.has);
        continue;
      }
      if (!prev.has) {
        clauses.last = (start: prev.start, end: c.end, has: has);
        continue;
      }
    }
    clauses.add((start: c.start, end: c.end, has: has));
  }

  final segs = <String>[];
  for (final c in clauses) {
    final spans = [
      for (final s in all)
        if (s.start >= c.start && s.start < c.end) s,
    ];
    if (spans.length < 2) {
      segs.add(raw.substring(c.start, c.end));
      continue;
    }
    final head = raw.substring(c.start, spans[0].start);
    final noteFirst = _ci(r'[a-z一-鿿]{2,}')
        .hasMatch(head.replaceAll(_leadFiller, ' '));
    for (var i = 0; i < spans.length; i++) {
      final sp = spans[i];
      final lastOne = i == spans.length - 1;
      if (noteFirst) {
        final from = i == 0 ? c.start : spans[i - 1].end;
        segs.add(raw.substring(from, lastOne ? c.end : sp.end));
      } else {
        final from = i == 0 ? c.start : sp.start;
        segs.add(raw.substring(from, lastOne ? c.end : spans[i + 1].start));
      }
    }
  }
  if (segs.length < 2) return [whole];

  final items = <Json>[];
  for (final seg in segs.take(kVoiceMaxItems)) {
    final p = one(voiceTrimJoiners(seg));
    if (!((p['amount'] as double) > 0)) return [whole];
    if (p['entryKind'] == 'debt' && '${p['debtId']}'.isEmpty) {
      p['entryKind'] = 'expense';
    }
    if ('${p['walletId']}'.isEmpty && wHit != null) {
      p['walletId'] = '${wHit.wallet['id'] ?? ''}';
      p['walletName'] = '${wHit.wallet['name'] ?? ''}';
    }
    items.add(p);
  }
  return items;
}

/// voiceCombine: what the sheet previews when a sentence holds several rows
/// (amount = what goes out; money in only when nothing goes out).
Json voiceCombine(String raw, List<Json> items) {
  double sum(bool Function(Json) f) =>
      items.fold(0.0, (a, p) => a + (f(p) ? p['amount'] as double : 0));
  final out = voiceRound2(sum((p) => p['entryKind'] != 'income'));
  return {
    'raw': raw.trim(),
    'entryKind': items.every((p) => p['entryKind'] == 'expense')
        ? 'expense'
        : 'mixed',
    'amount': out != 0 ? out : voiceRound2(sum((_) => true)),
    'category': items.first['category'],
    'note': '',
    'walletId': '',
    'walletName': '',
    'debtId': '',
    'debtName': '',
    'split': null,
    'items': items,
    'source': 'local',
  };
}
