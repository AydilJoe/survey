// Kira learns (voice.js 1.93.0–1.94.0): before the word lists, a row's note
// is matched against what this person has already logged — a correction
// they made on a voice row (state.voiceLearn), then a past entry with the
// same note (income names → money in; spends → that category), then a past
// entry sharing a significant word, which counts only when every entry with
// that word agrees. Offline; never touches the amount.
import '../data/js.dart' show jsNumStr, jsNumber, jsTruthy;
import '../data/state.dart' show Json;
import 'voice_parse.dart';

const kVoiceLearnMax = 200;
const kVoiceHistoryMax = 400;

const _learnFiller = {
  'income', 'spend', 'spending', 'spent', 'expense', 'expenses', 'from', //
  'with', 'dengan', 'untuk', 'this', 'that', 'today', 'tadi', 'semalam',
  'yesterday', 'ringgit', 'money', 'duit', 'paid', 'bayar', 'beli',
  'belanja', 'dapat', 'terima', 'received', 'receive', 'found', 'jumpa',
  'terjumpa', 'also', 'then', 'lepas', 'pastu', 'lagi', 'just', 'some',
  'sikit', 'please', 'tolong', 'record', 'catat', 'bought', 'payment',
  'pembayaran', 'pendapatan', 'dollars', 'bucks', 'cents',
};

final voiceSpendCue = RegExp(
  r'\b(?:spent|spend|spending|paid|pay|bought|buy|beli|belanja|bayar|makan|ate|expenses?|bill)\b|花了|买了|付了',
  caseSensitive: false,
);
final voiceStrongInCue = RegExp(
  r'\b(?:received|receive|earned|earn|salary|bonus|income|commission|komisen|allowance|elaun|side\s+income|dividend|refund|gaji|pendapatan|upah)\b|工资|薪水|收入|收到|赚了',
  caseSensitive: false,
);

/// scanAllCategories: every category a spend has used, then the built-ins.
List<String> scanAllCategories(Json st) {
  final out = <String>{};
  final daily = st['dailyExpenses'];
  if (daily is List) {
    for (final e in daily) {
      if (e is Map && e['kind'] == 'expense') {
        final c = e['category'];
        if (c is String && c.isNotEmpty) out.add(c);
      }
    }
  }
  out.addAll(const [
    'Food', 'Groceries', 'Transport', 'Fuel', 'Bills', //
    'Shopping', 'Health', 'Books', 'Entertainment', 'Others',
  ]);
  return out.toList();
}

/// voiceNormNote: lower case, no figures or currency words.
String voiceNormNote(Object? s) {
  final out = '${s ?? ''}'
      .toLowerCase()
      .replaceAll(RegExp(r'\d+(?:[.,]\d+)*'), ' ')
      .replaceAll(
        RegExp(r'(?:^|\s)(?:ringgit|rm|myr|sen|dollars|bucks|cents?)(?=\s|$)'),
        ' ',
      )
      .replaceAll(RegExp('块|元|令吉|马币'), ' ')
      .replaceAll(RegExp(r"[^\p{L}\p{N}\s'&-]", unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return out.length > 60 ? out.substring(0, 60) : out;
}

final _letters = RegExp(r'^\p{L}+$', unicode: true);

List<String> _sigWords(String norm) => {
  for (final w in norm.split(' '))
    if (w.length >= 4 && _letters.hasMatch(w) && !_learnFiller.contains(w)) w,
}.toList();

typedef VoiceLearned = ({String kind, String category, String from});

class _Row {
  _Row(this.norm, this.kind, this.category, this.at, this.ts);
  final String norm, kind, category, at;
  final num ts;
}

/// What one vault has taught: built once per preview (the web caches it on
/// the lists' lengths).
class VoiceLearner {
  VoiceLearner(Json st) : _st = st, cats = scanAllCategories(st) {
    final rows = <_Row>[];
    final inc = st['income'];
    if (inc is List) {
      for (final x in inc) {
        if (x is! Map || !jsTruthy(x['name'])) continue;
        final d = jsNumber(x['day']);
        final day = jsNumStr(d == 0 || d.isNaN ? 1 : d).padLeft(2, '0');
        rows.add(
          _Row(
            voiceNormNote(x['name']),
            'income',
            'Income',
            '${x['month'] ?? ''}-$day',
            0,
          ),
        );
      }
    }
    final daily = st['dailyExpenses'];
    if (daily is List) {
      for (final x in daily) {
        if (x is! Map || x['kind'] != 'expense' || !jsTruthy(x['note'])) {
          continue;
        }
        rows.add(
          _Row(
            voiceNormNote(x['note']),
            'expense',
            '${x['category'] ?? ''}',
            '${x['date'] ?? ''}',
            () {
              final t = jsNumber(x['createdAt']);
              return t.isNaN ? 0 : t;
            }(),
          ),
        );
      }
    }
    final idx = [for (var i = 0; i < rows.length; i++) i];
    idx.sort((a, b) {
      final ra = rows[a], rb = rows[b];
      final c = rb.at.compareTo(ra.at);
      if (c != 0) return c;
      final t = (rb.ts - ra.ts).sign.toInt();
      return t != 0 ? t : a.compareTo(b);
    });
    _hist = [
      for (final i in idx)
        if (rows[i].norm.isNotEmpty) rows[i],
    ].take(kVoiceHistoryMax).toList();
  }

  final Json _st;
  final List<String> cats;
  late final List<_Row> _hist;

  Map get _learn {
    final l = _st['voiceLearn'];
    return l is Map ? l : const {};
  }

  String catIn(Object? cat) {
    final c = '${cat ?? ''}'.trim().toLowerCase();
    if (c.isEmpty) return '';
    return cats.where((x) => x.toLowerCase() == c).firstOrNull ?? '';
  }

  VoiceLearned? _fix(Object? k, Object? c, String from) {
    if (k == 'income') return (kind: 'income', category: 'Income', from: from);
    if (k != 'expense') return null;
    return (kind: 'expense', category: catIn(c), from: from);
  }

  /// voiceLearnedFor.
  VoiceLearned? learnedFor(Object? note) {
    final norm = voiceNormNote(note);
    if (norm.isEmpty) return null;
    final learn = _learn;
    final l = learn[norm];
    if (l is Map) {
      final r = _fix(l['kind'], l['category'], 'learn');
      if (r != null) return r;
    }
    final exact = _hist.where((r) => r.norm == norm).firstOrNull;
    if (exact != null) {
      final r = _fix(exact.kind, exact.category, 'history');
      if (r != null) return r;
    }
    for (final w in _sigWords(norm)) {
      final re = RegExp('(?:^|\\s)${RegExp.escape(w)}(?:\\s|\$)');
      final hits = <({Object? kind, Object? category})>[
        for (final e in learn.entries)
          if (re.hasMatch('${e.key}') && e.value is Map)
            (kind: e.value['kind'], category: e.value['category']),
        for (final r in _hist)
          if (re.hasMatch(r.norm)) (kind: r.kind, category: r.category),
      ].where((v) => v.kind == 'income' || v.kind == 'expense').toList();
      if (hits.isEmpty) continue;
      final k = hits.first.kind;
      final c = k == 'income' ? 'Income' : catIn(hits.first.category);
      if (hits.every(
        (v) => v.kind == k && (k == 'income' || catIn(v.category) == c),
      )) {
        final r = _fix(k, c, 'word');
        if (r != null) return r;
      }
    }
    return null;
  }

  /// voiceRefine: rules first, then what this person taught. Debt payments
  /// are left alone; a split is always a spend.
  Json refine(Json p) {
    final amount = p['amount'];
    if (amount is! num || amount <= 0 || p['entryKind'] == 'debt') return p;
    final seg = '${p['raw'] ?? ''}';
    final split = p['split'];
    final hasSplit =
        split is Map &&
        split['people'] is List &&
        (split['people'] as List).isNotEmpty;
    p['kindFrom'] =
        voiceStrongInCue.hasMatch(seg) ||
            (p['entryKind'] == 'expense' && voiceSpendCue.hasMatch(seg)) ||
            hasSplit
        ? 'rule'
        : p['entryKind'] == 'income'
        ? 'weak'
        : 'none';
    p['catFrom'] =
        p['entryKind'] == 'expense' &&
            '${p['category'] ?? ''}'.isNotEmpty &&
            p['category'] != 'Others'
        ? 'rule'
        : 'none';
    final hit = learnedFor(p['note']);
    if (hit == null) return p;
    final mayFlip = hit.from != 'word' || p['kindFrom'] != 'rule';
    if (hit.kind == 'income' &&
        p['entryKind'] == 'expense' &&
        mayFlip &&
        !hasSplit) {
      p['spendCat'] = p['category'];
      p['entryKind'] = 'income';
      p['category'] = 'Income';
      p['split'] = null;
      p['kindFrom'] = hit.from;
      p['learned'] = true;
    } else if (hit.kind == 'expense' && p['entryKind'] == 'income' && mayFlip) {
      p['entryKind'] = 'expense';
      p['category'] = hit.category.isNotEmpty
          ? hit.category
          : voiceInferCategory('${p['note'] ?? ''}');
      p['kindFrom'] = hit.from;
      if (hit.category.isNotEmpty) p['catFrom'] = hit.from;
      p['learned'] = true;
    } else if (hit.kind == 'expense' &&
        p['entryKind'] == 'expense' &&
        hit.category.isNotEmpty &&
        hit.category != p['category']) {
      p['category'] = hit.category;
      p['catFrom'] = hit.from;
      p['learned'] = true;
    } else if (hit.kind == p['entryKind']) {
      if (p['kindFrom'] != 'rule') p['kindFrom'] = hit.from;
      if (hit.kind == 'expense' && hit.category.isNotEmpty) {
        p['catFrom'] = hit.from;
      }
    }
    return p;
  }
}

/// parseVoiceItems: the rules, then what this person taught.
List<Json> parseVoiceItems(
  String raw,
  Json st, {
  List<String> contacts = const [],
  VoiceLearner? learner,
}) {
  final l = learner ?? VoiceLearner(st);
  List<Json> list(String k) => [
    if (st[k] is List)
      for (final x in st[k] as List)
        if (x is Map<String, dynamic>) x,
  ];
  return [
    for (final p in voiceItemsByRules(
      raw,
      wallets: list('wallets'),
      contacts: contacts,
      debts: list('debts'),
    ))
      l.refine(p),
  ];
}

/// parseVoiceEntry: one row, or the rows combined.
Json parseVoiceEntry(
  String raw,
  Json st, {
  List<String> contacts = const [],
  VoiceLearner? learner,
}) {
  final items = parseVoiceItems(raw, st, contacts: contacts, learner: learner);
  return items.length < 2 ? items.first : voiceCombine(raw, items);
}

/// voiceKnownContacts: remembered split names and everyone on a request.
List<String> voiceKnownContacts(Json st) {
  final names = <String>{};
  final split = st['split'];
  if (split is Map) {
    final people = split['people'];
    if (people is List) {
      for (final n in people) {
        if (n is String && n.trim().isNotEmpty) names.add(n.trim());
      }
    }
    final out = split['out'];
    if (out is List) {
      for (final r in out) {
        final ps = r is Map ? r['people'] : null;
        if (ps is! List) continue;
        for (final p in ps) {
          if (p is Map && '${p['name'] ?? ''}'.isNotEmpty) {
            names.add('${p['name']}'.trim());
          }
        }
      }
    }
  }
  return names.toList();
}

/// voiceRemember: a row the person fixed (In / Out, category), kept on Save.
void voiceRemember(Json it, Json st, {required int nowMs}) {
  if (!jsTruthy(it['userKind']) && !jsTruthy(it['userCat'])) return;
  final kind = it['entryKind'];
  if (kind != 'income' && kind != 'expense') return;
  final norm = voiceNormNote(it['note']);
  if (norm.isEmpty) return;
  final l = st['voiceLearn'];
  final learn = l is Map ? Map<String, dynamic>.from(l) : <String, dynamic>{};
  learn[norm] = {
    'kind': kind,
    'category': kind == 'income'
        ? 'Income'
        : ('${it['category'] ?? ''}'.isNotEmpty ? it['category'] : 'Others'),
    'at': nowMs,
  };
  if (learn.length > kVoiceLearnMax) {
    final keys = learn.keys.toList()
      ..sort((a, b) {
        num at(String k) => learn[k] is Map && learn[k]['at'] is num
            ? learn[k]['at'] as num
            : 0;
        return at(a).compareTo(at(b));
      });
    for (final k in keys.take(learn.length - kVoiceLearnMax)) {
      learn.remove(k);
    }
  }
  st['voiceLearn'] = learn;
}
