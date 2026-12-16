// Kira's offline answers (voice.js 1.102.0): the shortcut commands ("open
// tax"), what counts as a question, and a small question engine that reads
// a period ("last month", "October", "上个月"), an intent (total, top,
// compare, income, balance, count, average) and a category or a word from
// the person's own notes, then answers from the vault alone. No AI, no
// network; descriptive, never advice.
import '../data/js.dart' show jsNumStr, jsNumber, jsRound, jsTruthy;
import '../data/payoff.dart' show debtExtraEffect;
import '../data/state.dart' show Json;
import '../dates.dart' show longMonth, monthYear;
import '../i18n.dart';
import '../money.dart' show formatRm;
import 'voice_learn.dart' show scanAllCategories;
import 'voice_parse.dart' show voiceRound2;

RegExp _ci(String s) => RegExp(s, caseSensitive: false);

final _open =
    r'^(?:please\s+)?(?:open|show|go\s+to|buka|tunjuk|打开)\s+(?:my\s+)?';
final _commands = <(String, List<RegExp>)>[
  (
    'open_scan',
    [
      _ci(
        r'^(?:please\s+)?(?:open|show|go\s+to|launch|buka|tunjuk|pergi|打开|进入)?\s*(?:the\s+)?(?:receipt\s+)?(?:scanner|scan\s+receipt|imbas\s+resit|扫描收据)\b',
      ),
    ],
  ),
  (
    'open_statement',
    [
      _ci('$_open(?:bank\\s+)?(?:statement|penyata\\s+bank|银行账单)\\b'),
      _ci(r'^import\s+(?:bank\s+)?statement\b'),
    ],
  ),
  (
    'open_tax',
    [_ci('$_open(?:tax|tax\\s+relief|lhdn|cukai|pelepasan\\s+cukai|税务|扣税)\\b')],
  ),
  (
    'open_debts',
    [_ci('$_open(?:debts?|debt\\s+strategy|payoff|hutang|债务)\\b')],
  ),
  (
    'open_savings',
    [_ci('$_open(?:savings?|goals?|wallets?|simpanan|tabung|dompet|储蓄|钱包)\\b')],
  ),
  ('open_reports', [_ci('$_open(?:reports?|charts?|laporan|报告)\\b')]),
  ('open_monthly', [_ci('$_open(?:monthly|bills?|bulanan|bil|月度|账单)\\b')]),
];

/// voiceMatchLocalCommand: "open tax", "buka hutang", "打开报告" → a screen,
/// with no AI+ quota. Anything with a digit is never a command.
String? voiceMatchLocalCommand(String rawText) {
  final t = rawText.trim();
  if (t.isEmpty || RegExp(r'\d').hasMatch(t)) return null;
  for (final (kind, res) in _commands) {
    if (res.any((r) => r.hasMatch(t))) return kind;
  }
  return null;
}

final _questionRe = _ci(
  r"\b(how\s+much|how\s+many|what(?:'s|s|\s+is|\s+about)|which\s+debt|where\s+did|can\s+i|should\s+i|left\s+(?:for|this|in)|tax\s+relief|relief\s+left|payoff|strategy|spent\s+this|spending\s+this|biggest\s+spend|top\s+(?:spend|categor)|compare|balance|berapa|belanja\s+bulan|pelepasan\s+cukai|hutang\s+mana|baki\s+bulan)\b",
);
final _questionZh = RegExp('策略|花了多少|花多少|多少钱|税务减免|先还哪|余额多少|几笔|对比|相比|最多');

bool voiceLooksLikeQuestion(String rawText) {
  final t = rawText.trim();
  if (t.isEmpty) return false;
  if (t.endsWith('?')) return true;
  return _questionRe.hasMatch(t) || _questionZh.hasMatch(t);
}

final voiceTopicRe = _ci(
  r'\b(?:spen[dt]|spending|money|duit|wang|balance|baki|budget|bajet|income|pendapatan|gaji|salary|sav(?:e|ing|ings)|simpan(?:an)?|tabung|goals?|wallets?|dompet|bills?|bil|categor(?:y|ies)|kategori|month|bulan|reports?|laporan|split|bahagi|receipts?|resit|statements?|penyata|expenses?|belanja|berapa|how\s+much|left|cash|tunai|pay|bayar|duitful|kira|transfer|zakat|pools?|summary|ringkasan)\b|[钱花费余额预算收入储蓄钱包账单报告分账收据开销]',
);

const _monthsEn = [
  'january', 'february', 'march', 'april', 'may', 'june', //
  'july', 'august', 'september', 'october', 'november', 'december',
];
const _monthsEnShort = [
  'jan', 'feb', 'mar', 'apr', '', 'jun', //
  'jul', 'aug', 'sept?', 'oct', 'nov', 'dec',
];
const _monthsMs = [
  'januari', 'februari', 'mac', 'april', 'mei', 'jun', //
  'julai', 'ogos', 'september', 'oktober', 'november', 'disember',
];
const _monthsMsShort = [
  '', 'feb', '', 'apr', '', '', 'jul', 'ogo', 'sep', 'okt', 'nov', '', //
];
const _zhNum = {
  '一': 1, '二': 2, '三': 3, '四': 4, '五': 5, '六': 6, //
  '七': 7, '八': 8, '九': 9, '十': 10, '十一': 11, '十二': 12,
};

String _p2(int n) => n.toString().padLeft(2, '0');
String _iso(DateTime d) => '${d.year}-${_p2(d.month)}-${_p2(d.day)}';
DateTime _day(String iso) {
  final p = iso.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

String _addDays(String iso, int n) {
  final d = _day(iso);
  return _iso(DateTime(d.year, d.month, d.day + n));
}

String _shiftMonth(String m, int delta) {
  final p = m.split('-').map(int.parse).toList();
  final d = DateTime(p[0], p[1] + delta, 1);
  return '${d.year}-${_p2(d.month)}';
}

String _monthEnd(String m) {
  final p = m.split('-').map(int.parse).toList();
  return _iso(DateTime(p[0], p[1] + 1, 0));
}

int _days(String a, String b) {
  DateTime u(String s) {
    final p = s.split('-').map(int.parse).toList();
    return DateTime.utc(p[0], p[1], p[2]);
  }

  return u(b).difference(u(a)).inDays + 1;
}

String _mondayOf(String iso) {
  final d = _day(iso);
  return _iso(DateTime(d.year, d.month, d.day - (d.weekday - 1)));
}

List<String> _monthsBetween(String a, String b) {
  final out = <String>[];
  for (
    var m = a;
    m.compareTo(b) <= 0 && out.length < 60;
    m = _shiftMonth(m, 1)
  ) {
    out.add(m);
  }
  return out;
}

/// What the person asked about: dates as YYYY-MM-DD, months as YYYY-MM.
class KiraRange {
  const KiraRange({
    required this.start,
    required this.end,
    required this.months,
    required this.whenIn,
  });
  final String start, end, whenIn;
  final List<String> months;
  Json toJson() => {
    'start': start,
    'end': end,
    'months': months,
    'whenIn': whenIn,
  };
}

class KiraPeriod extends KiraRange {
  const KiraPeriod({
    required this.key,
    required this.kind,
    required super.start,
    required super.end,
    required super.months,
    required this.when,
    required super.whenIn,
    required this.partial,
    required this.upTo,
    this.prev,
  });
  final String key, kind, when, upTo;
  final bool partial;
  final KiraRange? prev;
  @override
  Json toJson() => {
    'key': key,
    'kind': kind,
    ...super.toJson(),
    'when': when,
    'partial': partial,
    'upTo': upTo,
    if (prev != null) 'prev': prev!.toJson(),
  };
}

class KiraFigures {
  double spent = 0, daily = 0, bills = 0, income = 0, matched = 0;
  int count = 0, matchedCount = 0;
  List<({String name, double amount, String label})> cats = const [];
}

class KiraAction {
  const KiraAction(this.kind, this.label, {this.range, this.sentence});
  final String kind, label;

  /// prefill_spend (Kira AI+): the sentence to put in the box.
  final String? sentence;
  final ({String start, String end, String key})? range;
  Json toJson() => {
    'kind': kind,
    'label': label,
    if (range != null)
      'range': {'start': range!.start, 'end': range!.end, 'key': range!.key},
  };
}

class KiraAnswer {
  const KiraAnswer(this.reply, this.actions, {this.period, this.intent});
  final String reply;
  final List<KiraAction> actions;
  final KiraPeriod? period;
  final String? intent;
}

/// voiceLastAsk: the period and intent a follow-up keeps ("and last week?").
typedef KiraContext = ({KiraPeriod? period, String? intent});

const _stop = {
  'how', 'much', 'many', 'did', 'do', 'does', 'i', "i've", 'ive', 'me', 'my', //
  'mine', 'we', 'our', 'spend', 'spent', 'spending', 'spends', 'money',
  'what', "what's", 'whats', 'which', 'where', 'when', 'was', 'were', 'is',
  'are', 'am', 'the', 'a', 'an', 'on', 'at', 'in', 'for', 'of', 'to',
  'from', 'with', 'and', 'or', 'about', 'vs', 'versus', 'compare',
  'compared', 'than', 'more', 'less', 'this', 'last', 'past', 'previous',
  'next', 'month', 'months', 'week', 'weeks', 'year', 'years', 'today',
  'yesterday', 'top', 'biggest', 'most', 'largest', 'highest', 'total',
  'overall', 'all', 'so', 'far', 'average', 'per', 'day', 'daily', 'income',
  'earn', 'earned', 'salary', 'left', 'balance', 'remaining', 'entries',
  'entry', 'times', 'number', 'count', 'logged', 'log', 'category',
  'categories', 'berapa', 'banyak', 'belanja', 'belanjakan', 'habis',
  'saya', 'aku', 'kita', 'kami', 'kat', 'di', 'pada', 'untuk', 'dengan',
  'dan', 'atau', 'apa', 'yang', 'ini', 'itu', 'lepas', 'lalu', 'sudah',
  'bulan', 'minggu', 'tahun', 'hari', 'harini', 'semalam', 'paling',
  'terbesar', 'jumlah', 'semua', 'purata', 'sehari', 'pendapatan', 'gaji',
  'baki', 'tinggal', 'banding', 'berbanding', 'lebih', 'kurang', 'kali',
  'pula', 'macam', 'mana', 'bagaimana', 'tiga', 'please', 'kira', 'tell',
  'show', 'give', 'see', 'it', 'its', "it's", 'there', 'nak', 'tau', 'tahu',
  'tak', 'boleh', 'got', 'any',
};

final _incomeRe = RegExp(
  r'\b(?:income|earn(?:ed)?|salary|got\s+paid|pendapatan|gaji|duit\s+masuk|money\s+in)\b|收入|工资|薪水|赚了',
);

/// The offline engine over one vault. [today] is the phone's date;
/// [selectedMonth] the month on screen (the web's selectedMonth).
class KiraAsk {
  KiraAsk(this.st, {required DateTime today, String? selectedMonth})
    : today = _iso(today),
      thisMonth = _iso(today).substring(0, 7),
      _selected = selectedMonth;

  final Json st;
  final String today;
  final String thisMonth;
  final String? _selected;

  List<Json> _list(String k) => [
    if (st[k] is List)
      for (final x in st[k] as List)
        if (x is Map<String, dynamic>) x,
  ];

  static double _n(Object? v) {
    final n = jsNumber(v);
    return n.isNaN ? 0 : n;
  }

  static String money(num n) => formatRm(jsRound(n * 100.0).toInt());

  String monthName(String m, bool withYear) {
    final p = m.split('-').map(int.parse).toList();
    return withYear ? monthYear(DateTime(p[0], p[1])) : longMonth(p[1]);
  }

  /// kiraNamedMonth: "October", "oktober 2025", "十月", "10月" → YYYY-MM.
  String namedMonth(String q) {
    final t = q.toLowerCase();
    var mo = 0, y = 0;
    final zhY = RegExp(r'(20\d\d)\s*年\s*(\d{1,2})\s*月').firstMatch(t);
    if (zhY != null) {
      y = int.parse(zhY[1]!);
      mo = int.parse(zhY[2]!);
    }
    if (mo == 0) {
      final zh =
          RegExp('(十[一二]|[一二三四五六七八九十])月').firstMatch(t) ??
          RegExp(r'(?:^|[^\d个])(\d{1,2})\s*月').firstMatch(t);
      if (zh != null) {
        final n = _zhNum[zh[1]] ?? int.tryParse(zh[1]!) ?? 0;
        if (n >= 1 && n <= 12) mo = n;
      }
    }
    if (mo == 0) {
      for (var i = 0; i < 12 && mo == 0; i++) {
        for (final n in [
          _monthsEn[i],
          _monthsMs[i],
          _monthsEnShort[i],
          _monthsMsShort[i],
        ]) {
          if (n.isEmpty || n == 'may') continue;
          if (RegExp('\\b$n\\b').hasMatch(t)) {
            mo = i + 1;
            break;
          }
        }
      }
      if (mo == 0 &&
          RegExp(
            r'\b(?:in|on|for|during|of|bulan)\s+may\b|\bmay\s+20\d\d\b|\bmay\s*\??\s*$',
          ).hasMatch(t)) {
        mo = 5;
      }
    }
    if (mo == 0) return '';
    if (y == 0) {
      final yy = RegExp(r'\b(20\d\d)\b').firstMatch(t);
      if (yy != null) y = int.parse(yy[1]!);
    }
    if (y == 0) {
      y = int.parse(thisMonth.substring(0, 4));
      if ('$y-${_p2(mo)}'.compareTo(thisMonth) > 0) y -= 1;
    }
    return '$y-${_p2(mo)}';
  }

  KiraPeriod monthPeriod(String m, String key0) {
    final cur = thisMonth;
    final name = monthName(m, m.substring(0, 4) != cur.substring(0, 4));
    var key = key0;
    String when, whenIn;
    if (key == 'this_month') {
      when = tr('This month ({month})', {'month': name});
      whenIn = tr('this month ({month})', {'month': name});
    } else if (key == 'last_month') {
      when = tr('Last month ({month})', {'month': name});
      whenIn = tr('last month ({month})', {'month': name});
    } else {
      when = tr('In {month}', {'month': name});
      whenIn = name;
      key = 'month_$m';
    }
    final partial = m == cur;
    final prevM = _shiftMonth(m, -1);
    KiraRange prev;
    if (partial) {
      final day = int.parse(today.substring(8, 10));
      final prevEnd = _monthEnd(prevM);
      final last = int.parse(prevEnd.substring(8, 10));
      prev = KiraRange(
        start: '$prevM-01',
        end: '$prevM-${_p2(day < last ? day : last)}',
        months: [prevM],
        whenIn: tr('the same days last month'),
      );
    } else {
      prev = KiraRange(
        start: '$prevM-01',
        end: _monthEnd(prevM),
        months: [prevM],
        whenIn: monthName(prevM, prevM.substring(0, 4) != cur.substring(0, 4)),
      );
    }
    return KiraPeriod(
      key: key,
      kind: 'month',
      start: '$m-01',
      end: _monthEnd(m),
      months: [m],
      when: when,
      whenIn: whenIn,
      partial: partial,
      upTo: partial ? today : _monthEnd(m),
      prev: prev,
    );
  }

  /// kiraResolvePeriod: the period a question names, or null.
  KiraPeriod? resolvePeriod(String question) {
    final q = question.toLowerCase();
    final cur = thisMonth;
    if (RegExp(
      r'\b(?:last|past|previous)\s+(?:3|three)\s+months?\b|\b(?:3|tiga)\s+bulan\s+(?:lepas|lalu|terakhir|kebelakangan)\b|(?:过去|最近|近)\s*(?:三|3)\s*个月',
    ).hasMatch(q)) {
      final startM = _shiftMonth(cur, -2);
      final ps = _shiftMonth(cur, -5), pe = _shiftMonth(cur, -3);
      return KiraPeriod(
        key: 'last_3_months',
        kind: 'months3',
        start: '$startM-01',
        end: _monthEnd(cur),
        months: _monthsBetween(startM, cur),
        when: tr('The last 3 months'),
        whenIn: tr('the last 3 months'),
        partial: true,
        upTo: today,
        prev: KiraRange(
          start: '$ps-01',
          end: _monthEnd(pe),
          months: _monthsBetween(ps, pe),
          whenIn: tr('the 3 months before'),
        ),
      );
    }
    if (RegExp(r'\b(?:yesterday|semalam|kelmarin)\b|昨天').hasMatch(q)) {
      final y = _addDays(today, -1);
      final b = _addDays(y, -1);
      return KiraPeriod(
        key: 'yesterday',
        kind: 'day',
        start: y,
        end: y,
        months: const [],
        when: tr('Yesterday'),
        whenIn: tr('yesterday'),
        partial: false,
        upTo: y,
        prev: KiraRange(
          start: b,
          end: b,
          months: const [],
          whenIn: tr('the day before'),
        ),
      );
    }
    if (RegExp(r'\b(?:today|hari\s+(?:ini|ni)|harini)\b|今天|今日').hasMatch(q)) {
      final y = _addDays(today, -1);
      return KiraPeriod(
        key: 'today',
        kind: 'day',
        start: today,
        end: today,
        months: const [],
        when: tr('Today'),
        whenIn: tr('today'),
        partial: true,
        upTo: today,
        prev: KiraRange(
          start: y,
          end: y,
          months: const [],
          whenIn: tr('yesterday'),
        ),
      );
    }
    if (RegExp(
      r'\b(?:last|previous|past)\s+week\b|\bminggu\s+(?:lepas|lalu|sudah|sebelum\s+ini)\b|上\s*(?:个)?\s*(?:周|星期|礼拜)',
    ).hasMatch(q)) {
      final mon = _addDays(_mondayOf(today), -7);
      return KiraPeriod(
        key: 'last_week',
        kind: 'week',
        start: mon,
        end: _addDays(mon, 6),
        months: const [],
        when: tr('Last week'),
        whenIn: tr('last week'),
        partial: false,
        upTo: _addDays(mon, 6),
        prev: KiraRange(
          start: _addDays(mon, -7),
          end: _addDays(mon, -1),
          months: const [],
          whenIn: tr('the week before'),
        ),
      );
    }
    if (RegExp(
      r'\bthis\s+week\b|\bminggu\s+(?:ini|ni)\b|(?:本|这)\s*(?:个)?\s*(?:周|星期|礼拜)',
    ).hasMatch(q)) {
      final mon = _mondayOf(today);
      final n = _days(mon, today);
      return KiraPeriod(
        key: 'this_week',
        kind: 'week',
        start: mon,
        end: today,
        months: const [],
        when: tr('This week'),
        whenIn: tr('this week'),
        partial: true,
        upTo: today,
        prev: KiraRange(
          start: _addDays(mon, -7),
          end: _addDays(mon, n - 8),
          months: const [],
          whenIn: tr('the same days last week'),
        ),
      );
    }
    if (RegExp(
      r'\b(?:last|previous)\s+month\b|\bbulan\s+(?:lepas|lalu|sudah|sebelum\s+ini)\b|\bbln\s+lepas\b|上\s*(?:个)?\s*月',
    ).hasMatch(q)) {
      return monthPeriod(_shiftMonth(cur, -1), 'last_month');
    }
    if (RegExp(
      r'\b(?:last|previous)\s+year\b|\btahun\s+(?:lepas|lalu|sudah)\b|去年',
    ).hasMatch(q)) {
      final y = int.parse(cur.substring(0, 4)) - 1;
      return KiraPeriod(
        key: 'last_year',
        kind: 'year',
        start: '$y-01-01',
        end: '$y-12-31',
        months: _monthsBetween('$y-01', '$y-12'),
        when: tr('Last year ({year})', {'year': y}),
        whenIn: tr('last year ({year})', {'year': y}),
        partial: false,
        upTo: '$y-12-31',
        prev: KiraRange(
          start: '${y - 1}-01-01',
          end: '${y - 1}-12-31',
          months: _monthsBetween('${y - 1}-01', '${y - 1}-12'),
          whenIn: '${y - 1}',
        ),
      );
    }
    if (RegExp(r'\bthis\s+year\b|\btahun\s+(?:ini|ni)\b|今年').hasMatch(q)) {
      final y = int.parse(cur.substring(0, 4));
      final md = today.substring(5);
      return KiraPeriod(
        key: 'this_year',
        kind: 'year',
        start: '$y-01-01',
        end: today,
        months: _monthsBetween('$y-01', cur),
        when: tr('This year ({year})', {'year': y}),
        whenIn: tr('this year ({year})', {'year': y}),
        partial: true,
        upTo: today,
        prev: KiraRange(
          start: '${y - 1}-01-01',
          end: '${y - 1}-${md == '02-29' ? '02-28' : md}',
          months: _monthsBetween('${y - 1}-01', '${y - 1}-${cur.substring(5)}'),
          whenIn: tr('the same time last year'),
        ),
      );
    }
    if (RegExp(r'\bthis\s+month\b|\bbulan\s+(?:ini|ni)\b|(?:本|这)\s*(?:个)?\s*月')
        .hasMatch(q)) {
      return monthPeriod(cur, 'this_month');
    }
    final named = namedMonth(q);
    if (named.isNotEmpty) {
      if (named == cur) return monthPeriod(cur, 'this_month');
      if (named == _shiftMonth(cur, -1)) {
        return monthPeriod(named, 'last_month');
      }
      return monthPeriod(named, 'named');
    }
    return null;
  }

  /// kiraDefaultPeriod: the month on screen.
  KiraPeriod defaultPeriod() {
    final s = _selected;
    final sel = s != null && RegExp(r'^\d{4}-\d{2}$').hasMatch(s)
        ? s
        : thisMonth;
    if (sel == thisMonth) return monthPeriod(thisMonth, 'this_month');
    if (sel == _shiftMonth(thisMonth, -1)) {
      return monthPeriod(sel, 'last_month');
    }
    return monthPeriod(sel, 'named');
  }

  static String _entryText(Json e) => [
    for (final k in ['note', 'payee', 'merchant', 'name', 'desc'])
      if (e[k] is String && (e[k] as String).isNotEmpty) e[k] as String,
  ].join(' ').toLowerCase();

  /// kiraFigures: Money out spends in the range; for month-level periods
  /// that month's Monthly bills and income too.
  KiraFigures figures(KiraRange r, {String? category, String? word}) {
    final out = KiraFigures();
    final monthSet = r.months.toSet();
    final catMap = <String, double>{};
    for (final e in _list('dailyExpenses')) {
      if ((jsTruthy(e['kind']) ? e['kind'] : 'expense') != 'expense') continue;
      final date = e['date'];
      if (date is! String || date.isEmpty) continue;
      if (date.compareTo(r.start) < 0 || date.compareTo(r.end) > 0) continue;
      final a = _n(e['amount']);
      out.daily += a;
      out.count++;
      final c = e['category'] is String && (e['category'] as String).isNotEmpty
          ? e['category'] as String
          : 'Others';
      catMap[c] = (catMap[c] ?? 0) + a;
      if (category != null &&
          category.isNotEmpty &&
          c.toLowerCase() == category.toLowerCase()) {
        out.matched += a;
        out.matchedCount++;
      }
      if (word != null && word.isNotEmpty && _entryText(e).contains(word)) {
        out.matched += a;
        out.matchedCount++;
      }
    }
    if (monthSet.isNotEmpty) {
      for (final x in _list('expenses')) {
        if (!monthSet.contains(x['month'])) continue;
        out.bills += _n(x['amount']);
        if (word != null && word.isNotEmpty && _entryText(x).contains(word)) {
          out.matched += _n(x['amount']);
          out.matchedCount++;
        }
      }
      for (final x in _list('income')) {
        if (monthSet.contains(x['month'])) out.income += _n(x['amount']);
      }
    } else {
      for (final x in _list('income')) {
        final m = x['month'];
        final d = x['day'];
        if (m is! String || m.isEmpty || d == null || d == '') continue;
        final iso = '$m-${jsNumStr(jsNumber(d)).padLeft(2, '0')}';
        if (iso.compareTo(r.start) >= 0 && iso.compareTo(r.end) <= 0) {
          out.income += _n(x['amount']);
        }
      }
    }
    final rows = [
      for (final e in catMap.entries)
        (name: e.key, amount: voiceRound2(e.value), label: tr(e.key)),
      if (out.bills > 0)
        (
          name: 'Monthly bills',
          amount: voiceRound2(out.bills),
          label: tr('Monthly bills'),
        ),
    ];
    final idx = [for (var i = 0; i < rows.length; i++) i]
      ..sort((a, b) {
        final c = rows[b].amount.compareTo(rows[a].amount);
        return c != 0 ? c : a.compareTo(b);
      });
    out.cats = [for (final i in idx) rows[i]];
    out.daily = voiceRound2(out.daily);
    out.bills = voiceRound2(out.bills);
    out.spent = voiceRound2(out.daily + out.bills);
    out.income = voiceRound2(out.income);
    out.matched = voiceRound2(out.matched);
    return out;
  }

  /// kiraFindCategory: the person's own category the question names.
  String findCategory(String question) {
    final q = question.toLowerCase();
    final cats = scanAllCategories(st);
    var best = '';
    var bestLen = 0;
    bool hit(String name) {
      final n = name.toLowerCase().trim();
      if (n.isEmpty) return false;
      if (RegExp('[㐀-鿿]').hasMatch(n)) return q.contains(n);
      return RegExp(
        '(?:^|[^\\p{L}\\p{N}])${RegExp.escape(n)}(?:\$|[^\\p{L}\\p{N}])',
        unicode: true,
      ).hasMatch(q);
    }

    for (final c in cats) {
      for (final n in [c, tr(c)]) {
        if (n.isNotEmpty && n.length > bestLen && hit(n)) {
          best = c;
          bestLen = n.length;
        }
      }
    }
    if (best.isEmpty && hit('monthly bills')) best = 'Monthly bills';
    if (best.isEmpty) {
      final alias = [
        (
          'Food',
          RegExp(r'\b(?:makan|makanan|food|eat|eating|meals?)\b|吃饭|吃的|餐饮|饮食'),
        ),
        ('Fuel', RegExp(r'\b(?:petrol|minyak|fuel|gas)\b|油钱|汽油')),
        (
          'Groceries',
          RegExp(r'\b(?:groceries|grocery|barang\s+dapur)\b|买菜|杂货'),
        ),
      ];
      for (final (c, re) in alias) {
        if (cats.contains(c) && re.hasMatch(q)) {
          best = c;
          break;
        }
      }
    }
    return best;
  }

  /// kiraLeftoverWords: what's left once question words are gone.
  static List<String> leftoverWords(String question) => [
    for (final w0
        in question
            .toLowerCase()
            .replaceAll(RegExp(r"[^\p{L}\p{N}'\s-]", unicode: true), ' ')
            .split(RegExp(r'\s+')))
      if (w0.replaceAll(RegExp(r"^'+|'+$"), '') case final w
          when w.length >= 3 &&
              !_stop.contains(w) &&
              !RegExp(r'^\d+$').hasMatch(w) &&
              !_monthsEn.contains(w) &&
              !_monthsMs.contains(w))
        w,
  ];

  /// kiraFindWord: a question word the person has written in a note.
  String findWord(String question) {
    final words = leftoverWords(question);
    if (words.isEmpty) return '';
    final texts = [
      for (final e in [..._list('dailyExpenses'), ..._list('expenses')])
        _entryText(e),
    ].where((t) => t.isNotEmpty).toList();
    for (final w in words) {
      if (texts.any((t) => t.contains(w))) return w;
    }
    return '';
  }

  static String intentOf(String question) {
    final q = question.toLowerCase();
    if (RegExp(
      r'\b(?:compare[ds]?|comparison|vs\.?|versus|more\s+than|less\s+than|up\s+or\s+down|banding(?:kan)?|berbanding|lebih\s+(?:dari|daripada)|kurang\s+(?:dari|daripada))\b|对比|相比|比较|比上',
    ).hasMatch(q)) {
      return 'compare';
    }
    if (_incomeRe.hasMatch(q)) return 'income';
    if (RegExp(
      r'\b(?:how\s+many|number\s+of|berapa\s+(?:kali|banyak\s+(?:kali|entri|rekod)))\b|几笔|多少笔|几次',
    ).hasMatch(q)) {
      return 'count';
    }
    if (RegExp(r'\b(?:average|avg|per\s+day|a\s+day|purata|sehari)\b|平均|每天')
        .hasMatch(q)) {
      return 'avg';
    }
    if (RegExp(r'\b(?:left|balance|remaining|baki|tinggal|sisa)\b|余额|剩')
        .hasMatch(q)) {
      return 'balance';
    }
    if (RegExp(
      r'\b(?:top|biggest|most|largest|highest|main|where\s+did|went|paling|terbesar|teratas)\b|最多|最大|主要|花在哪',
    ).hasMatch(q)) {
      return 'top';
    }
    return 'total';
  }

  KiraAction reportsAction(KiraPeriod p) => KiraAction(
    'open_reports',
    tr('Open Reports'),
    range: (
      start: p.start,
      end: p.upTo.isNotEmpty ? p.upTo : p.end,
      key: p.key,
    ),
  );

  String compareLine(double now, double before, String prevWhen) {
    if (!(before > 0) && !(now > 0)) return '';
    if (!(before > 0)) {
      return tr(
        "Nothing was logged for {prev}, so there's nothing to compare.",
        {'prev': prevWhen},
      );
    }
    final diff = voiceRound2(now - before);
    if (diff.abs() < 0.005) {
      return tr("That's the same as {prev}.", {'prev': prevWhen});
    }
    return diff > 0
        ? tr("That's {diff} more than {prev} ({prevAmt}).", {
            'diff': money(diff),
            'prev': prevWhen,
            'prevAmt': money(before),
          })
        : tr("That's {diff} less than {prev} ({prevAmt}).", {
            'diff': money(-diff),
            'prev': prevWhen,
            'prevAmt': money(before),
          });
  }

  /// kiraMoneyAnswer: money in a period, or null so the steer-back can.
  KiraAnswer? moneyAnswer(String q, KiraContext? ctx) {
    final asked = resolvePeriod(q);
    final category = findCategory(q);
    final word = category.isNotEmpty ? '' : findWord(q);
    var intent = intentOf(q);
    final topical = voiceTopicRe.hasMatch(q.toLowerCase()) || intent != 'total';
    final catNames = category.isNotEmpty
        ? [category, tr(category)].map((x) => x.toLowerCase()).toList()
        : const <String>[];
    final extra = leftoverWords(q)
        .where((w) => w != word && !catNames.any((n) => n.contains(w)))
        .toList();
    final follow = ctx?.period != null && extra.isEmpty;
    if (!topical &&
        !follow &&
        !((category.isNotEmpty || word.isNotEmpty) &&
            voiceLooksLikeQuestion(q))) {
      return null;
    }
    final p = asked ?? (follow ? ctx!.period : null) ?? defaultPeriod();
    if (intent == 'total' &&
        category.isEmpty &&
        word.isEmpty &&
        follow &&
        const [
          'income',
          'balance',
          'count',
          'avg',
          'compare',
          'top',
        ].contains(ctx!.intent) &&
        !_ci(r'\b(?:spen[dt]|spending|belanja)\b|花').hasMatch(q)) {
      intent = ctx.intent!;
    }
    final f = figures(
      p,
      category: category.isNotEmpty ? category : null,
      word: word.isNotEmpty ? word : null,
    );
    final actions = [reportsAction(p)];
    KiraAnswer done(String reply) => KiraAnswer(
      reply,
      actions,
      period: p,
      intent: category.isNotEmpty
          ? 'category'
          : word.isNotEmpty
          ? 'word'
          : intent,
    );
    final catLabel = category.isNotEmpty ? tr(category) : '';

    if (category.isNotEmpty || word.isNotEmpty) {
      var amount = f.matched;
      var n = f.matchedCount;
      if (category == 'Monthly bills') {
        amount = f.bills;
        n = 0;
      }
      String reply;
      if (!(amount > 0)) {
        reply = category.isNotEmpty
            ? tr('Nothing was logged under {cat} for {whenIn}.', {
                'cat': catLabel,
                'whenIn': p.whenIn,
              })
            : tr('I found nothing with “{word}” for {whenIn}.', {
                'word': word,
                'whenIn': p.whenIn,
              });
      } else if (category.isNotEmpty) {
        reply = tr(
          '{when} you spent {amt} on {cat}, out of {spent} in total.',
          {
            'when': p.when,
            'amt': money(amount),
            'cat': catLabel,
            'spent': money(f.spent),
          },
        );
      } else {
        reply = trn(
          n,
          '{when} “{word}” came to {amt} over {n} entry.',
          '{when} “{word}” came to {amt} over {n} entries.',
          {'when': p.when, 'word': word, 'amt': money(amount)},
        );
      }
      if (intent == 'compare' && p.prev != null) {
        final b = figures(
          p.prev!,
          category: category.isNotEmpty ? category : null,
          word: category.isNotEmpty ? null : word,
        );
        final before = category == 'Monthly bills' ? b.bills : b.matched;
        final line = compareLine(amount, before, p.prev!.whenIn);
        if (line.isNotEmpty) reply += ' $line';
      }
      return done(reply);
    }

    final incomeAsked =
        intent == 'income' || _incomeRe.hasMatch(q.toLowerCase());
    if (incomeAsked) {
      var reply = f.income > 0
          ? tr('{when} your income was {inc}.', {
              'when': p.when,
              'inc': money(f.income),
            })
          : tr('No income logged for {whenIn}.', {'whenIn': p.whenIn});
      if (intentOf(q) == 'compare' && p.prev != null) {
        final line = compareLine(
          f.income,
          figures(p.prev!).income,
          p.prev!.whenIn,
        );
        if (line.isNotEmpty) reply += ' $line';
      }
      return done(reply);
    }

    if (!(f.spent > 0) && !(f.income > 0)) {
      return done(tr('Nothing logged for {whenIn}.', {'whenIn': p.whenIn}));
    }
    if (intent == 'balance') {
      if (p.kind == 'month') {
        return done(
          tr('{when}: {inc} in, {spent} out, {bal} left.', {
            'when': p.when,
            'inc': money(f.income),
            'spent': money(f.spent),
            'bal': money(voiceRound2(f.income - f.spent)),
          }),
        );
      }
      return done(
        tr('{when}: {inc} in, {spent} out.', {
          'when': p.when,
          'inc': money(f.income),
          'spent': money(f.spent),
        }),
      );
    }
    if (intent == 'compare' && p.prev != null) {
      final line = compareLine(f.spent, figures(p.prev!).spent, p.prev!.whenIn);
      final head = tr('{when} you spent {spent}.', {
        'when': p.when,
        'spent': money(f.spent),
      });
      return done(line.isNotEmpty ? '$head $line' : head);
    }
    if (intent == 'count') {
      return done(
        trn(
          f.count,
          '{when} you logged {n} spend, {spent} in total.',
          '{when} you logged {n} spends, {spent} in total.',
          {'when': p.when, 'spent': money(f.spent)},
        ),
      );
    }
    if (intent == 'avg') {
      final endD = p.partial
          ? (p.upTo.compareTo(p.end) < 0 ? p.upTo : p.end)
          : p.end;
      final d = _days(p.start, endD);
      final days = d < 1 ? 1 : d;
      return done(
        tr('{when} you spent {spent}, about {avg} a day.', {
          'when': p.when,
          'spent': money(f.spent),
          'avg': money(voiceRound2(f.spent / days)),
        }),
      );
    }
    if (f.cats.isNotEmpty && f.spent > 0) {
      return done(
        tr('{when} you spent {spent}. Top: {list}.', {
          'when': p.when,
          'spent': money(f.spent),
          'list': f.cats
              .take(3)
              .map((c) => '${c.label} ${money(c.amount)}')
              .join(', '),
        }),
      );
    }
    return done(
      tr('{when} you spent {spent}.', {
        'when': p.when,
        'spent': money(f.spent),
      }),
    );
  }

  /// voiceIsPeriodQuestion: money in a period whose only digits are the
  /// period's ("last 3 months", "October 2025", "10月"): never a spend.
  bool isPeriodQuestion(String raw) {
    final t = raw.trim();
    if (t.isEmpty || resolvePeriod(t) == null) return false;
    if (!voiceLooksLikeQuestion(t)) return false;
    if (_ci(r'\b(?:rm|myr|sgd|usd|s\$)\s*\d|\d\s*(?:rm|ringgit|sen)\b|\$\s*\d')
        .hasMatch(t)) {
      return false;
    }
    final rest = t
        .toLowerCase()
        .replaceAll(RegExp(r'20\d\d\s*年\s*\d{1,2}\s*月'), ' ')
        .replaceAll(RegExp(r'\d{1,2}\s*月'), ' ')
        .replaceAll(RegExp(r'\b20\d\d\b'), ' ')
        .replaceAll(
          RegExp(
            r'\b(?:last|past|previous)\s+3\s+months?\b|\b3\s+bulan\b|(?:过去|最近|近)\s*3\s*个月',
          ),
          ' ',
        );
    return !RegExp(r'\d').hasMatch(rest);
  }

  /// The debts half of buildKiraLocalSnapshot: what Kira names first.
  ({int count, String strategy, Json? top}) debtSnapshot() {
    final strategy = jsTruthyStr(st['payoffStrategy']) ?? 'avalanche';
    final active = [
      for (final d in _list('debts'))
        if (_n(d['balance']) > 0) d,
    ];
    if (active.isEmpty) return (count: 0, strategy: strategy, top: null);
    double minP(Json d) {
      final m = _n(d['minPayment']);
      return m == 0 ? 1 : m;
    }

    int cmp(Json a, Json b) {
      if (strategy == 'snowball') {
        return _n(a['balance']).compareTo(_n(b['balance']));
      }
      if (strategy == 'cfi') {
        final ca = minP(a) > 0 ? _n(a['balance']) / minP(a) : 1e9;
        final cb = minP(b) > 0 ? _n(b['balance']) / minP(b) : 1e9;
        return ca.compareTo(cb);
      }
      return _n(b['apr']).compareTo(_n(a['apr']));
    }

    final idx = [for (var i = 0; i < active.length; i++) i]
      ..sort((a, b) {
        final c = cmp(active[a], active[b]);
        return c != 0 ? c : a.compareTo(b);
      });
    final first = active[idx.first];
    final name = '${first['name'] ?? ''}';
    return (
      count: active.length,
      strategy: strategy,
      top: {
        'label': name.isNotEmpty
            ? 'Debt 1 (${jsTruthyStr(first['kind']) ?? 'standard'})'
            : 'Debt 1',
        'displayName': name.isNotEmpty ? name : tr('Debt'),
        'apr': _n(first['apr']),
        'balance': voiceRound2(_n(first['balance'])),
        'extraEffect': debtExtraEffect(first),
      },
    );
  }

  static String? jsTruthyStr(Object? v) =>
      v is String && v.isNotEmpty ? v : null;

  /// kiraLocalAnswer: tax, debts, money in a period, or one line back.
  /// [taxClaimed] / [taxGap] come from Tax once it is tracking.
  KiraAnswer localAnswer(
    String question, {
    KiraContext? ctx,
    double taxClaimed = 0,
    ({String title, double left})? taxGap,
    String taxYear = '',
  }) {
    final q = question.toLowerCase();
    if (RegExp(
      r'\b(tax|lhdn|iras|ird|relief|cukai|pelepasan|sspn|pcb|cpf|srs|mpf|vhis|etax|receipt vault)\b|[税扣]',
    ).hasMatch(q)) {
      final open = [KiraAction('open_tax', tr('Open Tax Relief'))];
      if (taxGap != null) {
        return KiraAnswer(
          tr(
            'Under {who} ({ya}), you have claimed {claimed} so far. You still have {left} left under {group}.',
            {
              'who': 'LHDN',
              'ya': taxYear,
              'claimed': money(taxClaimed),
              'left': money(taxGap.left),
              'group': taxGap.title,
            },
          ),
          open,
        );
      }
      return KiraAnswer(
        tr(
          'Under {who} ({ya}), you have claimed {claimed} so far. Open Tax Relief to check remaining caps.',
          {'who': 'LHDN', 'ya': taxYear, 'claimed': money(taxClaimed)},
        ),
        open,
      );
    }
    if (RegExp(
      r'\b(debt|loan|payoff|strategy|avalanche|snowball|hutang|pinjaman)\b|[债贷]',
    ).hasMatch(q)) {
      final open = [KiraAction('open_debts', tr('Open Debts'))];
      final snap = debtSnapshot();
      final top = snap.top;
      if (snap.count == 0 || top == null) {
        return KiraAnswer(tr('You have no active debts right now.'), open);
      }
      final effect = switch (top['extraEffect']) {
        'full_settlement_only' => tr(
          'Extra payments do not cut monthly interest on fixed loans — save towards full settlement.',
        ),
        'no_savings' => tr('This 0% plan saves no interest from paying early.'),
        _ => tr('Extra payments go straight to principal and cut interest.'),
      };
      final head = tr(
        'Under your {strategy} strategy, focus on {name} ({bal}, {apr}% APR) first.',
        {
          'strategy': snap.strategy,
          'name': top['displayName'],
          'bal': money(top['balance'] as double),
          'apr': jsNumStr(top['apr'] as double),
        },
      );
      return KiraAnswer('$head $effect', open);
    }
    final m = moneyAnswer(question, ctx);
    if (m != null) return m;
    final steer = tr(
      'I can help with your money in Duitful — like what you spent this month, your debts or your tax relief.',
    );
    if (!voiceTopicRe.hasMatch(q)) {
      final words = q
          .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      final greet = _ci(
        r'^(?:hi|hello|hey|hai|helo|yo|assalamualaikum|salam|thanks|thank\s+you|terima\s+kasih|ok(?:ay)?|yes|no|ya|tak|tidak|nope|你好|谢谢|好的?|是|不是)\b',
      ).hasMatch(q.trim());
      if (!greet &&
          words.isNotEmpty &&
          words.length <= 5 &&
          !voiceLooksLikeQuestion(question)) {
        final t = question.trim();
        final what = t.length > 40 ? t.substring(0, 40) : t;
        return KiraAnswer(
          tr(
            'How much was “{what}”? Say it with the amount, like “RM 12 {what}”.',
            {'what': what},
          ),
          const [],
        );
      }
      return KiraAnswer(steer, [
        KiraAction('open_reports', tr('Open Reports')),
        KiraAction('open_debts', tr('Open Debts')),
      ]);
    }
    return moneyAnswer('how much did I spend', null) ??
        KiraAnswer(steer, [KiraAction('open_reports', tr('Open Reports'))]);
  }

  /// kiraPeriodSummaryLines: the asked period's figures, first in the summary.
  List<String> periodSummaryLines(KiraPeriod p, String q) {
    final f = figures(p);
    final upTo = p.upTo.isNotEmpty && p.upTo.compareTo(p.end) < 0
        ? p.upTo
        : p.end;
    final lines = [
      'Asked period: ${p.whenIn} (${p.start} to $upTo). Spent ${money(f.spent)} '
          '(${f.count} spends ${money(f.daily)}'
          '${f.bills > 0 ? ' + Monthly bills ${money(f.bills)}' : ''}). '
          'Income ${money(f.income)}.'
          '${p.kind == 'month' ? ' Balance ${money(voiceRound2(f.income - f.spent))}.' : ''}',
    ];
    if (f.cats.isNotEmpty) {
      lines.add(
        'Asked period categories: '
        '${f.cats.take(6).map((c) => '${c.name} ${money(c.amount)}').join(', ')}',
      );
    }
    final prev = p.prev;
    if (prev != null) {
      final b = figures(prev);
      lines.add(
        'Period before (${prev.whenIn}, ${prev.start} to ${prev.end}): '
        'spent ${money(b.spent)}, income ${money(b.income)}.',
      );
    }
    final category = findCategory(q);
    final word = category.isNotEmpty ? '' : findWord(q);
    if (category.isNotEmpty || word.isNotEmpty) {
      final m = category.isNotEmpty
          ? figures(p, category: category)
          : figures(p, word: word);
      lines.add(
        category.isNotEmpty
            ? 'Asked category $category in that period: '
                  '${money(category == 'Monthly bills' ? m.bills : m.matched)}'
            : 'Entries in that period whose note has "$word": '
                  '${money(m.matched)} over ${m.matchedCount}',
      );
    }
    return lines;
  }

  /// buildKiraSummaryString: the redacted totals kira-ask gets (≤ 2400).
  /// [taxClaimed] / [taxGaps] come from Tax once it is tracking.
  String summary({
    KiraPeriod? period,
    String question = '',
    double taxClaimed = 0,
    List<({String title, double left})> taxGaps = const [],
  }) {
    final m = (_selected != null && _selected.isNotEmpty)
        ? _selected
        : thisMonth;
    var inc = 0.0, bills = 0.0, dailySum = 0.0;
    for (final x in _list('income')) {
      if (x['month'] == m) inc += _n(x['amount']);
    }
    for (final x in _list('expenses')) {
      if (x['month'] == m) bills += _n(x['amount']);
    }
    final catMap = <String, double>{};
    final order = <String>[];
    for (final x in _list('dailyExpenses')) {
      if (!'${x['date'] ?? ''}'.startsWith(m) || x['kind'] != 'expense') {
        continue;
      }
      final a = _n(x['amount']);
      dailySum += a;
      final c = jsTruthyStr(x['category']) ?? 'Others';
      if (!catMap.containsKey(c)) order.add(c);
      catMap[c] = (catMap[c] ?? 0) + a;
    }
    final income = voiceRound2(inc);
    final spent = voiceRound2(bills + dailySum);
    final idx = [for (var i = 0; i < order.length; i++) i]
      ..sort((a, b) {
        final c = catMap[order[b]]!.compareTo(catMap[order[a]]!);
        return c != 0 ? c : a.compareTo(b);
      });
    final topCats = [for (final i in idx.take(3)) order[i]];

    final lines = <String>[
      if (period != null) ...periodSummaryLines(period, question),
      'Month: $m',
      'Income: ${money(income)} | Total spent: ${money(spent)} | '
          'Balance: ${money(voiceRound2(inc - spent))}',
    ];
    if (topCats.isNotEmpty) {
      lines.add(
        'Top spending categories: '
        '${topCats.map((c) => '$c ${money(voiceRound2(catMap[c]!))}').join(', ')}',
      );
    }
    KiraFigures monthFig(String mm) => figures(
      KiraRange(start: '$mm-01', end: _monthEnd(mm), months: [mm], whenIn: ''),
    );
    final lm = _shiftMonth(thisMonth, -1);
    final lf = monthFig(lm);
    final lastMonthLine =
        'Last month ($lm): income ${money(lf.income)} | spent ${money(lf.spent)} | '
        'balance ${money(voiceRound2(lf.income - lf.spent))}'
        '${lf.cats.isNotEmpty ? ' | top: ${lf.cats.take(3).map((c) => '${c.name} ${money(c.amount)}').join(', ')}' : ''}';
    lines.add(lastMonthLine);
    final three = [0, -1, -2].map((d) {
      final mm = _shiftMonth(thisMonth, d);
      final f = monthFig(mm);
      return '$mm spent ${money(f.spent)} income ${money(f.income)}';
    });
    final threeLine = 'Last 3 months: ${three.join('; ')}';
    lines.add(threeLine);

    final debts = debtSnapshot();
    if (debts.count > 0) {
      final active = [
        for (final d in _list('debts'))
          if (_n(d['balance']) > 0) d,
      ];
      final total = voiceRound2(
        active.fold<double>(0, (s, d) => s + _n(d['balance'])),
      );
      lines.add(
        'Active debts: ${debts.count} totaling ${money(total)} '
        '(strategy: ${debts.strategy})',
      );
      final top = debts.top!;
      lines.add(
        'Priority debt: ${top['label']}, balance ${money(top['balance'] as num)}, '
        'APR ${jsNumStr(top['apr'] as num)}%, extra-payment effect: ${top['extraEffect']}',
      );
    } else {
      lines.add('Active debts: 0');
    }
    if (taxClaimed > 0 || taxGaps.isNotEmpty) {
      lines.add(
        'Tax relief claimed: ${money(taxClaimed)}. Remaining room: '
        '${taxGaps.map((g) => '${g.title} ${money(g.left)} left').join(', ')}',
      );
    }
    String joined() => lines.join('\n');
    for (final extra in [threeLine, lastMonthLine]) {
      if (joined().length <= kKiraSummaryMax) break;
      lines.remove(extra);
    }
    while (lines.length > 1 && joined().length > kKiraSummaryMax) {
      lines.removeLast();
    }
    final out = joined();
    return out.length > kKiraSummaryMax
        ? out.substring(0, kKiraSummaryMax)
        : out;
  }
}

/// KIRA_SUMMARY_MAX: the server refuses a longer summary.
const kKiraSummaryMax = 2400;
