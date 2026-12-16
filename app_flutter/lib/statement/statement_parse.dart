// Bank statement reading, as app/statement.js does it: positioned text →
// lines → one of the bank layouts (or the generic one) → rows, and the
// check that the rows add up to the balances the statement prints.
// Pure: no files, no plugins. Golden-tested against the web's own code over
// invented statements (tool/statement/gen_statement_golden.mjs); real
// statements never enter the repo.
//
// Rows come out as date "YYYY-MM-DD", desc, payee, amount (> 0),
// dir "debit" | "credit", balance?, page. On a card, debit = spending (the
// balance owed goes up); on a bank account, debit = money out.
import '../data/js.dart';

part 'statement_tables.g.dart';

const _months = {
  'JAN': 1, 'FEB': 2, 'MAR': 3, 'APR': 4, 'MAY': 5, 'JUN': 6, //
  'JUL': 7, 'AUG': 8, 'SEP': 9, 'OCT': 10, 'NOV': 11, 'DEC': 12,
};
int? _mon(String? s) => s == null ? null : _months[s.toUpperCase()];

/// One piece of text on a page: x, y (up) and width in A4 points.
class StmtPoint {
  const StmtPoint(this.x, this.y, this.w, this.s);
  final double x, y, w;
  final String s;
}

class StmtLine {
  StmtLine(this.y, this.page);
  final double y;
  final int page;
  final List<StmtPoint> items = [];
  String text = '';
}

const kStmtCol = 3;
const kStmtScanScale = 2.5; // PDF points → pixels for OCR (~180 dpi)
const kStmtScanMaxPages = 12;
const kStmtScanMaxSide = 2600;

/// Points in A4 points → lines; [tol] is how far apart two baselines can be
/// and still be one line.
List<StmtLine> stmtLinesFromPoints(
  List<StmtPoint> points,
  int page, [
  double tol = 2.5,
]) {
  final pts = stableSorted(points, (a, b) {
    final dy = b.y - a.y;
    if (dy != 0) return dy < 0 ? -1 : 1;
    final dx = a.x - b.x;
    return dx == 0 ? 0 : (dx < 0 ? -1 : 1);
  });
  final lines = <StmtLine>[];
  for (final p in pts) {
    var line = lines.isEmpty ? null : lines.last;
    if (line == null || (line.y - p.y).abs() > tol) {
      line = StmtLine(p.y, page);
      lines.add(line);
    }
    line.items.add(p);
  }
  for (final line in lines) {
    final sorted = stableSorted(line.items, (a, b) {
      final dx = a.x - b.x;
      return dx == 0 ? 0 : (dx < 0 ? -1 : 1);
    });
    line.items
      ..clear()
      ..addAll(sorted);
    var text = '';
    double? end;
    for (final it in line.items) {
      if (end != null) {
        final gap = it.x - end;
        final col = jsRound(it.x / kStmtCol).toInt();
        if (gap > 4 && text.length < col) {
          text += ' ' * (col - text.length < 2 ? 2 : col - text.length);
        } else if (gap > 4) {
          text += '  ';
        } else if (gap > 0.8 && !RegExp(r'\s$').hasMatch(text)) {
          text += ' ';
        }
      } else {
        final n = jsRound(it.x / kStmtCol).toInt();
        text = ' ' * (n < 0 ? 0 : n);
      }
      text += it.s;
      end = it.x + it.w;
    }
    line.text = text.replaceFirst(RegExp(r'\s+$'), '');
  }
  return lines;
}

/// An OCR word in image pixels.
class StmtWord {
  const StmtWord(this.text, this.x0, this.y0, this.x1, this.y1);
  final String text;
  final double x0, y0, x1, y1;
}

/// OCR words in image pixels → lines, as if the page were 595pt wide.
List<StmtLine> stmtLinesFromWords(
  List<StmtWord> words,
  int page,
  double width,
) {
  final k = 595 / (width > 0 ? width : 595);
  final pts = <StmtPoint>[];
  final hs = <double>[];
  for (final w in words) {
    final s = w.text.trim();
    if (s.isEmpty) continue;
    if (![w.x0, w.x1, w.y0, w.y1].every((v) => v.isFinite)) continue;
    final dx = w.x1 - w.x0, dy = w.y1 - w.y0;
    pts.add(
      StmtPoint(w.x0 * k, -((w.y0 + w.y1) / 2) * k, (dx > 0 ? dx : 0) * k, s),
    );
    hs.add((dy > 0 ? dy : 0) * k);
  }
  if (pts.isEmpty) return [];
  hs.sort();
  final half = hs[hs.length >> 1] * 0.5;
  return stmtLinesFromPoints(pts, page, half > 1.5 ? half : 1.5);
}

/* ---------- small helpers ---------- */

double stmtMoney(Object? s) {
  final v = jsNumber('${s ?? ''}'.replaceAll(RegExp(r'[,\s]'), ''));
  return v.isFinite ? jsRound(v * 100) / 100 : double.nan;
}

double stmtRound(double n) => jsRound(n * 100) / 100;

String stmtIso(int y, int m, int d) {
  if (!(y > 1990 && m >= 1 && m <= 12 && d >= 1 && d <= 31)) return '';
  return '$y-${'$m'.padLeft(2, '0')}-${'$d'.padLeft(2, '0')}';
}

class StmtDate {
  const StmtDate(this.y, this.m, this.d, this.iso);
  final int y, m, d;
  final String iso;
  Map<String, Object?> toJson() => {'y': y, 'm': m, 'd': d, 'iso': iso};
}

/// The year a row printed with only day and month belongs to.
int stmtYearFor(int month, StmtDate? stmt, [DateTime? now]) {
  if (stmt == null) return (now ?? DateTime.now()).year;
  return month > stmt.m ? stmt.y - 1 : stmt.y;
}

int stmtYear2(String yy) {
  final n = int.parse(yy);
  return n < 100 ? 2000 + n : n;
}

String stmtClean(Object? desc) =>
    '${desc ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();

String _cut(String s, int n) => s.length > n ? s.substring(0, n) : s;

/// The payee: the description up to the first wide gap (where the location
/// column starts), without trailing card-scheme markers.
String stmtPayee(Object? desc) {
  final first = '${desc ?? ''}'.trim().split(RegExp(r'\s{3,}')).first;
  return _cut(
    stmtClean(first)
        .replaceFirst(RegExp(r'\s+\b(?:AP|EC)$', caseSensitive: false), ''),
    60,
  );
}

StmtDate? stmtFindStatementDate(List<String> texts) {
  final text = texts.join('\n');
  StmtDate? parse(String? d0, String? m0, String? y0) {
    if (d0 == null || m0 == null || y0 == null) return null;
    final d = int.parse(d0);
    final mon = RegExp(r'^\d+$').hasMatch(m0) ? int.parse(m0) : _mon(m0);
    final y = stmtYear2(y0);
    if (!(d >= 1 &&
        d <= 31 &&
        mon != null &&
        mon >= 1 &&
        mon <= 12 &&
        y >= 2000 &&
        y <= 2099)) {
      return null;
    }
    final iso = stmtIso(y, mon, d);
    return iso.isNotEmpty ? StmtDate(y, mon, d, iso) : null;
  }

  // 1. After "STATEMENT DATE" / "TARIKH PENYATA" (up to 200 chars between).
  var m = RegExp(
    r'(?:statement\s+date|tarikh\s+penyata)[\s\S]{0,200}?(?:\b(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})\b|\b(\d{1,2})[\s/-](JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)[\s/-](\d{2,4})\b)',
    caseSensitive: false,
  ).firstMatch(text);
  if (m != null) {
    final res = m[1] != null
        ? parse(m[1], m[2], m[3])
        : parse(m[4], m[5], m[6]);
    if (res != null) return res;
  }
  // 2. A named-month date anywhere ("31 OCT 2026").
  m = RegExp(
    r'\b(\d{1,2}) (JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC) (\d{2,4})\b',
    caseSensitive: false,
  ).firstMatch(text);
  if (m != null) {
    final res = parse(m[1], m[2], m[3]);
    if (res != null) return res;
  }
  // 3. DD/MM/YY(YY) in the header lines above the transactions.
  final head = <String>[];
  for (final t in texts.take(30)) {
    if (RegExp(
      r'URUSNIAGA\s+AKAUN|ACCOUNT\s+TRANSACTIONS|BEGINNING\s+BALANCE',
      caseSensitive: false,
    ).hasMatch(t)) {
      break;
    }
    head.add(t);
  }
  m = RegExp(r'\b(\d{1,2})\/(\d{1,2})\/(\d{2,4})\b')
      .firstMatch(head.join('\n'));
  return m == null ? null : parse(m[1], m[2], m[3]);
}

const _amt = r'([\d,]+\.\d{2})';

/* ---------- rows and sections ---------- */

class StmtRow {
  StmtRow({
    required this.date,
    required this.desc,
    required this.payee,
    required this.amount,
    required this.dir,
    required this.page,
    this.balance,
    this.hasBalance = false,
  });
  String date;
  String desc;
  String payee;
  double amount;
  String dir;
  int page;
  double? balance;

  /// Whether the row carries a balance key at all (the generic and
  /// account layouts do, even when null).
  bool hasBalance;

  Map<String, Object?> toJson() => {
    'date': date,
    'desc': desc,
    'payee': payee,
    'amount': amount,
    'dir': dir,
    if (hasBalance || balance != null) 'balance': balance,
    'page': page,
  };
}

class StmtSection {
  StmtSection({
    this.opening,
    this.closing,
    required this.rows,
    required this.page,
  });
  double? opening;
  double? closing;
  double? totalDebit;
  double? totalCredit;
  List<StmtRow> rows;
  int page;
}

class StmtParsed {
  StmtParsed({
    required this.layout,
    required this.bank,
    required this.kind,
    required this.stmt,
    required this.rows,
    required this.sections,
    this.provider = '',
    this.walletKind = '',
    this.headerKeywords = const [],
    this.scanned = false,
    this.aiPlus = false,
  });
  String layout;
  String bank;
  String kind;
  StmtDate? stmt;
  List<StmtRow> rows;
  List<StmtSection> sections;
  String provider;
  String walletKind;
  List<String> headerKeywords;
  bool scanned;
  bool aiPlus;
}

class StmtOut {
  StmtOut(this.stmt, this.rows, this.sections, [this.kind = '']);
  final StmtDate? stmt;
  final List<StmtRow> rows;
  final List<StmtSection> sections;
  final String kind;
}

class _Layout {
  const _Layout(this.id, this.bank, this.kind, this.detect, this.parse);
  final String id, bank, kind;
  final bool Function(String t) detect;
  final StmtOut Function(List<StmtLine> lines) parse;
}

bool _has(String re, String t) => RegExp(re, caseSensitive: false).hasMatch(t);
double _signed(String n, String? cr) =>
    stmtMoney(n) * (cr != null && cr.isNotEmpty ? -1 : 1);

StmtRow _row(String date, String desc, String amt, String? cr, int page) =>
    StmtRow(
      date: date,
      desc: stmtClean(desc),
      payee: stmtPayee(desc),
      amount: stmtMoney(amt),
      dir: cr != null && cr.isNotEmpty ? 'credit' : 'debit',
      page: page,
    );

final _layouts = <_Layout>[
  _Layout(
    'maybank-card',
    'Maybank',
    'card',
    (t) =>
        _has('STATEMENT OF CREDIT CARD ACCOUNT', t) &&
        _has(r'Malayan Banking Berhad|maybank\.com\.my|TreatsPoints', t),
    _maybankCard,
  ),
  _Layout(
    'pbb-card',
    'Public Bank',
    'card',
    (t) => _has('PUBLIC BANK BERHAD', t) && _has('CARD STATEMENT', t),
    _pbbCard,
  ),
  _Layout(
    'alliance-card',
    'Alliance Bank',
    'card',
    (t) => _has('alliance ?bank', t) && _has('PREVIOUS STATEMENT BALANCE', t),
    _allianceCard,
  ),
  _Layout(
    'cimb-card',
    'CIMB',
    'card',
    (t) =>
        _has('Account Details and Transaction History', t) &&
        _has('Transaction Details', t),
    _cimbCard,
  ),
  _Layout(
    'maybank-account',
    'Maybank',
    'account',
    (t) =>
        _has(r'(?:URUSNIAGA\s+AKAUN|ACCOUNT\s+TRANSACTIONS)', t) &&
        _has(r'Maybank|MUDHARABAH|M2U|Malayan\s+Banking', t) &&
        !_has('STATEMENT OF CREDIT CARD ACCOUNT', t),
    _maybankAccount,
  ),
];

List<String> _texts(List<StmtLine> lines) => [for (final l in lines) l.text];

StmtOut _maybankCard(List<StmtLine> lines) {
  final stmt = stmtFindStatementDate(_texts(lines));
  final rows = <StmtRow>[];
  final sections = <StmtSection>[];
  StmtSection? cur;
  final prevRe = RegExp(
    'YOUR PREVIOUS STATEMENT BALANCE\\s+$_amt(CR)?',
    caseSensitive: false,
  );
  final subRe = RegExp(
    'SUB TOTAL\\s*/\\s*JUMLAH\\s+$_amt(CR)?',
    caseSensitive: false,
  );
  final crRe = RegExp('TOTAL CREDIT THIS MONTH\\s+$_amt', caseSensitive: false);
  final drRe = RegExp('TOTAL DEBIT THIS MONTH\\s+$_amt', caseSensitive: false);
  final rowRe = RegExp(
    '^\\s*(\\d{2})/(\\d{2})\\s+(\\d{2})/(\\d{2})\\s+(.+?)\\s+$_amt(CR)?\\s*\$',
  );
  for (final l in lines) {
    RegExpMatch? m;
    if ((m = prevRe.firstMatch(l.text)) != null) {
      cur = StmtSection(opening: _signed(m![1]!, m[2]), rows: [], page: l.page);
      sections.add(cur);
      continue;
    }
    if ((m = subRe.firstMatch(l.text)) != null &&
        cur != null &&
        cur.closing == null) {
      cur.closing = _signed(m![1]!, m[2]);
      continue;
    }
    if ((m = crRe.firstMatch(l.text)) != null && cur != null) {
      cur.totalCredit = stmtMoney(m![1]);
      continue;
    }
    if ((m = drRe.firstMatch(l.text)) != null && cur != null) {
      cur.totalDebit = stmtMoney(m![1]);
      continue;
    }
    m = rowRe.firstMatch(l.text);
    if (m != null && cur != null) {
      final d = int.parse(m[3]!), mo = int.parse(m[4]!);
      final row = _row(
        stmtIso(stmtYearFor(mo, stmt), mo, d),
        m[5]!,
        m[6]!,
        m[7],
        l.page,
      );
      rows.add(row);
      cur.rows.add(row);
    }
  }
  return StmtOut(stmt, rows, sections);
}

StmtOut _pbbCard(List<StmtLine> lines) {
  final stmt = stmtFindStatementDate(_texts(lines));
  final rows = <StmtRow>[];
  final sections = <StmtSection>[];
  StmtSection? cur;
  StmtRow? last;
  final prevRe = RegExp(
    '^\\s*\\d{2} [A-Z]{3}\\s+Previous Balance\\s+$_amt(CR)?',
    caseSensitive: false,
  );
  final crRe = RegExp('This month total credit\\s+$_amt', caseSensitive: false);
  final drRe = RegExp('This month total debit\\s+$_amt', caseSensitive: false);
  final grandRe = RegExp(
    'Grand total for this account\\s+$_amt(CR)?',
    caseSensitive: false,
  );
  final rowRe = RegExp(
    '^\\s*(\\d{2}) ([A-Z]{3})\\s+(\\d{2}) ([A-Z]{3})\\s+(.+?)\\s+$_amt(CR)?\\s*\$',
  );
  final row2Re = RegExp(
    '^\\s*(\\d{2}) ([A-Z]{3})\\s{2,}(.+?)\\s+$_amt(CR)?\\s*\$',
  );
  final endAmt = RegExp('$_amt(CR)?\\s*\$');
  for (final l in lines) {
    RegExpMatch? m;
    if ((m = prevRe.firstMatch(l.text)) != null) {
      cur = StmtSection(opening: _signed(m![1]!, m[2]), rows: [], page: l.page);
      sections.add(cur);
      last = null;
      continue;
    }
    if (cur == null) continue;
    if ((m = crRe.firstMatch(l.text)) != null) {
      cur.totalCredit = stmtMoney(m![1]);
      last = null;
      continue;
    }
    if ((m = drRe.firstMatch(l.text)) != null) {
      cur.totalDebit = stmtMoney(m![1]);
      last = null;
      continue;
    }
    if ((m = grandRe.firstMatch(l.text)) != null) {
      cur.closing = _signed(m![1]!, m[2]);
      cur = null;
      last = null;
      continue;
    }
    // Posting date, transaction date, description, amount; or a posting
    // date only (charges, interest).
    m = rowRe.firstMatch(l.text);
    final m2 = m != null ? null : row2Re.firstMatch(l.text);
    if (m != null || m2 != null) {
      final dd = int.parse(m != null ? m[3]! : m2![1]!);
      final mo = m != null ? _mon(m[4]) : _mon(m2![2]);
      if (mo == null) continue;
      final desc = m != null ? m[5]! : m2![3]!;
      final row = _row(
        stmtIso(stmtYearFor(mo, stmt), mo, dd),
        desc,
        m != null ? m[6]! : m2![4]!,
        m != null ? m[7] : m2![5],
        l.page,
      );
      rows.add(row);
      cur.rows.add(row);
      last = row;
      continue;
    }
    // A wrapped second line of the description (indented, no amount).
    if (last != null &&
        RegExp(r'^\s{20,}\S').hasMatch(l.text) &&
        !endAmt.hasMatch(l.text)) {
      last.desc = stmtClean('${last.desc} ${l.text}');
    }
  }
  return StmtOut(stmt, rows, sections);
}

StmtOut _allianceCard(List<StmtLine> lines) {
  final stmt = stmtFindStatementDate(_texts(lines));
  final rows = <StmtRow>[];
  final sections = <StmtSection>[];
  StmtSection? cur;
  double? closing;
  var inTable = false;
  // The dates and the description of one row can arrive as two lines in
  // either order: hold the dates (and an amount if it came with them).
  ({RegExpMatch d, String? amt, String? cr, int page})? held;
  final dates = RegExp(
    r'^\s*(\d{2})\/(\d{2})\/(\d{2})\s+(\d{2})\/(\d{2})\/(\d{2})',
  );
  void push(RegExpMatch d, String desc, String amt, String? cr, int page) {
    final row = _row(
      stmtIso(stmtYear2(d[3]!), int.parse(d[2]!), int.parse(d[1]!)),
      desc,
      amt,
      cr,
      page,
    );
    rows.add(row);
    cur!.rows.add(row);
  }

  final prevRe = RegExp(
    'PREVIOUS STATEMENT BALANCE\\s+$_amt\\s?(CR)?',
    caseSensitive: false,
  );
  final curRe = RegExp(
    r'CURRENT BALANCE\s+(-?[\d,]+\.\d{2})\s?(CR)?',
    caseSensitive: false,
  );
  final rowRe = RegExp(
    '^\\s*(\\d{2})/(\\d{2})/(\\d{2})\\s+(\\d{2})/(\\d{2})/(\\d{2})\\s+(.+?)\\s+$_amt\\s?(CR)?\\s*\$',
  );
  final onlyAmt = RegExp('^\\s*$_amt\\s?(CR)?\\s*\$');
  final descAmt = RegExp('^(.*?)\\s+$_amt\\s?(CR)?\\s*\$');
  final undated = RegExp(
    '^\\s{10,}([A-Z][A-Z0-9 .,&\'/@%()-]+?)\\s{2,}$_amt\\s?(CR)?\\s*\$',
  );
  for (final l in lines) {
    RegExpMatch? m;
    if (_has('Transaction Description', l.text) && _has('Amount', l.text)) {
      inTable = true;
      continue;
    }
    if (!inTable) continue;
    if ((m = prevRe.firstMatch(l.text)) != null) {
      cur = StmtSection(opening: _signed(m![1]!, m[2]), rows: [], page: l.page);
      sections.add(cur);
      continue;
    }
    if ((m = curRe.firstMatch(l.text)) != null) {
      closing = _signed(m![1]!, m[2]);
      inTable = false;
      continue;
    }
    if (cur == null) continue;
    m = rowRe.firstMatch(l.text);
    if (m != null) {
      held = null;
      push(m, m[7]!, m[8]!, m[9], l.page);
      continue;
    }
    final dOnly = dates.firstMatch(l.text);
    if (dOnly != null) {
      final rest = l.text.substring(dOnly[0]!.length);
      final a = onlyAmt.firstMatch(rest);
      held = (d: dOnly, amt: a?[1], cr: a?[2], page: l.page);
      continue;
    }
    if (held != null) {
      final a = descAmt.firstMatch(l.text);
      if (held.amt != null && a == null) {
        push(held.d, l.text, held.amt!, held.cr, held.page);
        held = null;
        continue;
      }
      if (held.amt == null && a != null) {
        push(held.d, a[1]!, a[2]!, a[3], held.page);
        held = null;
        continue;
      }
      held = null;
    }
    // Undated charges (interest) dated on the statement date. Labels with a
    // colon ("CHARGES THIS MONTH: …", card headers) are not rows.
    m = undated.firstMatch(l.text);
    if (m != null &&
        !_has(r':|MINIMUM PAYMENT|CURRENT BALANCE|PREVIOUS STATEMENT', m[1]!)) {
      final row = _row(stmt?.iso ?? '', m[1]!, m[2]!, m[3], l.page);
      rows.add(row);
      cur.rows.add(row);
    }
  }
  // One printed closing for the whole statement: check the sum of all accounts.
  final merged = sections.isEmpty
      ? <StmtSection>[]
      : [
          StmtSection(
            opening: stmtRound(
              sections.fold<double>(0, (a, s) => a + (s.opening ?? 0)),
            ),
            closing: closing,
            rows: rows,
            page: sections.first.page,
          ),
        ];
  return StmtOut(stmt, rows, merged);
}

final _stmtCardPayment = RegExp(
  r'\b(?:PAYMENT\s*-?\s*THANK YOU|THANK YOU|PAYMENT RECEIVED|FUNDS TRANSFER|IBFT|IBG|TOP-?UP|RPP|AUTO\s*DEBIT|BAYARAN)\b',
  caseSensitive: false,
);
final _stmtRebate = RegExp(
  r'\b(?:CASH ?REBATE|REBATE|CASHBACK|CASH BACK|REFUND|REVERSAL)\b',
  caseSensitive: false,
);
bool stmtIsCardPayment(String desc) => _stmtCardPayment.hasMatch(desc);
bool stmtIsRebate(String desc) => _stmtRebate.hasMatch(desc);

StmtOut _cimbCard(List<StmtLine> lines) {
  // Columns from the header line; rows are blocks of lines around one
  // "dd Mon yyyy  dd Mon yyyy" line, separated by wide vertical gaps.
  double? creditX, debitX;
  final rows = <StmtRow>[];
  final xs = <StmtRow, double?>{};
  final blocks = <List<StmtLine>>[];
  List<StmtLine>? block;
  double? prevY;
  int? prevPage;
  bool word(StmtPoint i, String w) =>
      RegExp('^$w\$', caseSensitive: false).hasMatch(i.s.trim());
  for (final l in lines) {
    final hd = l.items.where((i) => word(i, 'Debit')).firstOrNull;
    final hc = l.items.where((i) => word(i, 'Credit')).firstOrNull;
    if (hd != null && hc != null && _has('Transaction Details', l.text)) {
      debitX = hd.x;
      creditX = hc.x;
      block = null;
      prevY = null;
      continue;
    }
    if (creditX == null) continue;
    final gap = prevY == null || prevPage != l.page
        ? double.infinity
        : prevY - l.y;
    if (block == null || gap > 18) {
      block = [];
      blocks.add(block);
    }
    block.add(l);
    prevY = l.y;
    prevPage = l.page;
  }
  final dateRe = RegExp(
    r'(\d{2}) ([A-Za-z]{3}) (\d{4})\s+(\d{2}) ([A-Za-z]{3}) (\d{4})',
  );
  for (final b in blocks) {
    final dl = b.where((l) => dateRe.hasMatch(l.text)).firstOrNull;
    if (dl == null) continue;
    final dm = dateRe.firstMatch(dl.text)!;
    final mo = _mon(dm[5]);
    // The amount: "MYR 1,234. 56", whichever column it sits in.
    var amount = double.nan;
    double? x;
    for (final l in b) {
      final am = RegExp(r'MYR\s*([\d,]+)\.\s*(\d{2})').firstMatch(l.text);
      if (am == null) continue;
      amount = stmtMoney('${am[1]}.${am[2]}');
      final it =
          l.items.where((i) => i.s.contains('MYR')).firstOrNull ??
          l.items
              .where((i) => RegExp(r'\d').hasMatch(i.s) && i.x > 200)
              .firstOrNull;
      x = it?.x;
      break;
    }
    if (!(amount > 0) || mo == null) continue;
    // Description: text in the details column, minus dates, amounts and labels.
    final desc = stmtClean(
      b
          .map(
            (l) => l.items
                .where(
                  (i) =>
                      i.x > 60 &&
                      i.x < debitX! - 20 &&
                      !RegExp(r'^\d{2} [A-Za-z]{3} \d{4}$')
                          .hasMatch(i.s.trim()) &&
                      !i.s.contains('MYR'),
                )
                .map((i) => i.s)
                .join(' '),
          )
          .join(' ')
          .replaceFirst(dateRe, '')
          .replaceAll(RegExp(r'\bPayment Desc\b', caseSensitive: false), ''),
    );
    final row = StmtRow(
      date: stmtIso(int.parse(dm[6]!), mo, int.parse(dm[4]!)),
      desc: desc,
      payee: stmtPayee(desc),
      amount: amount,
      dir: '',
      page: dl.page,
    );
    xs[row] = x;
    rows.add(row);
  }
  // Debit or credit by column. Later pages print no header and may sit at
  // other offsets, so there the amounts split into left (debit) and right.
  final headerPage = lines
      .where((l) => l.items.any((i) => word(i, 'Credit')))
      .firstOrNull
      ?.page;
  final byPage = <int, List<StmtRow>>{};
  for (final r in rows) {
    (byPage[r.page] ??= []).add(r);
  }
  for (final e in byPage.entries) {
    if (e.key == headerPage) {
      for (final r in e.value) {
        final x = xs[r];
        r.dir = x != null && (x - creditX!).abs() < (x - debitX!).abs()
            ? 'credit'
            : 'debit';
      }
      continue;
    }
    final vals = [for (final r in e.value) ?xs[r]];
    final lo = vals.isEmpty
        ? double.infinity
        : vals.reduce((a, b) => a < b ? a : b);
    final hi = vals.isEmpty
        ? double.negativeInfinity
        : vals.reduce((a, b) => a > b ? a : b);
    for (final r in e.value) {
      final x = xs[r];
      if (hi - lo > 30 && x != null) {
        r.dir = x - lo > (hi - lo) / 2 ? 'credit' : 'debit';
      } else {
        r.dir = stmtIsCardPayment(r.desc) || stmtIsRebate(r.desc)
            ? 'credit'
            : 'debit';
      }
    }
  }
  // A transaction history prints no opening or closing balance.
  return StmtOut(null, rows, []);
}

double? _signedBal(String? n, String? mk) {
  final v = stmtMoney(n);
  if (!v.isFinite) return null;
  return RegExp(r'^(?:DR|-)$', caseSensitive: false).hasMatch(mk ?? '')
      ? -v.abs()
      : v;
}

// Maybank & Maybank Islamic Current / Savings / Mudharabah statements.
StmtOut _maybankAccount(List<StmtLine> lines) {
  final stmt = stmtFindStatementDate(_texts(lines));
  final rows = <StmtRow>[];
  final heads = <StmtRow, String>{};
  final subs = <StmtRow, List<String>>{};
  double? opening, closing, totalDebit, totalCredit;
  const amt = r'((?:[\d,]+)?\.\d{2})\s?(CR|DR|-|\+)?';
  final rowRe = RegExp(
    '^\\s*(\\d{1,2})/(\\d{1,2})(?:/(\\d{2,4}))?(?:\\s+\\d{1,2}/\\d{1,2}(?:/\\d{2,4})?)?\\s+(.+?)\\s+$amt\\s+$amt\\s*\$',
    caseSensitive: false,
  );
  final balRe = RegExp('$amt\\s*\$', caseSensitive: false);
  final stopRe = RegExp(
    r'^(?:BAKI\s+LEGAR|LEDGER\s+BALANCE|ENDING\s+BALANCE|TOTAL\s+DEBIT|TOTAL\s+CREDIT|PROFIT\s+OUTSTANDING|PERHATIAN|MUKA|PAGE|TARIKH\s+PENYATA|STATEMENT\s+DATE|NOMBOR\s+AKAUN|NOT\s+PROTECTED|URUSNIAGA\s+AKAUN|TARIKH\s+MASUK|ENTRY\s+DATE|FCN\b|EXCHANGE\s+YOUR|PLEASE\s+BE\s+REMINDED|CREDIT\s+TO\s+MULTIPLE|NOT\s+A\s+M2U|KINI,\s+ANDA|WANG\s+YANG\s+KELUAR|OVERDRAWN\s+BALANCES|Maybank\s+Islamic)',
    caseSensitive: false,
  );
  final genericHead = RegExp(
    r'^(?:TRANSFER\s+(?:FR|TO)\s+A\/C|PAYMENT\s+FR\s+A\/C|DUITNOW\s+PAYMENT|DEBIT\s+ACCOUNT(?:\s*-\s*SI)?|ESI\s+PAYMENT\s+DEBIT|AUTODEBIT|PAYMENT\s+CREDIT\s*-?\s*APS\/OTHERS|CMS\s*-\s*CR\s+PYMT\s+MARS)$',
    caseSensitive: false,
  );
  StmtRow? cur;
  for (final l in lines) {
    final txt = l.text.trim();
    if (txt.isEmpty) continue;
    if (_has(r'^BEGINNING\s+BALANCE\b', txt)) {
      final a = balRe.firstMatch(txt);
      if (a != null && opening == null) opening = _signedBal(a[1], a[2]);
      cur = null;
      continue;
    }
    if (_has(r'^ENDING\s+BALANCE\b', txt)) {
      final a = balRe.firstMatch(txt);
      if (a != null) closing = _signedBal(a[1], a[2]);
      cur = null;
      continue;
    }
    if (_has(r'^TOTAL\s+DEBIT\b', txt)) {
      final a = balRe.firstMatch(txt);
      if (a != null) totalDebit = stmtMoney(a[1]).abs();
      cur = null;
      continue;
    }
    if (_has(r'^TOTAL\s+CREDIT\b', txt)) {
      final a = balRe.firstMatch(txt);
      if (a != null) totalCredit = stmtMoney(a[1]).abs();
      cur = null;
      continue;
    }
    final m = rowRe.firstMatch(txt);
    if (m != null) {
      final d = int.parse(m[1]!), mo = int.parse(m[2]!);
      final y = m[3] != null ? stmtYear2(m[3]!) : stmtYearFor(mo, stmt);
      final date = stmtIso(y, mo, d);
      if (date.isEmpty) continue;
      final head = stmtClean(m[4]);
      final mk1 = (m[6] ?? '').toUpperCase();
      final dir = mk1 == '+' || mk1 == 'CR'
          ? 'credit'
          : mk1 == '-' || mk1 == 'DR'
          ? 'debit'
          : '';
      cur = StmtRow(
        date: date,
        desc: head,
        payee: stmtPayee(head),
        amount: stmtMoney(m[5]).abs(),
        dir: dir,
        balance: _signedBal(m[7], m[8]),
        hasBalance: true,
        page: l.page,
      );
      heads[cur] = head;
      subs[cur] = [];
      rows.add(cur);
      continue;
    }
    if (stopRe.hasMatch(txt)) {
      cur = null;
      continue;
    }
    // Continuation lines right under a row (merchant / person name).
    if (cur != null &&
        cur.page == l.page &&
        subs[cur]!.length < 3 &&
        !balRe.hasMatch(txt)) {
      final cleaned = txt.replaceFirst(RegExp(r'\*+$'), '').trim();
      if (cleaned.isNotEmpty && !RegExp(r'^\d{2}$').hasMatch(cleaned)) {
        subs[cur]!.add(cleaned);
      }
    }
  }
  // Cleaner payee and description from continuation lines; missing dir
  // from the balance moving.
  var prev = opening;
  for (final r in rows) {
    final sub = subs[r]!;
    final head = heads[r]!;
    if (sub.isNotEmpty) {
      r.desc = stmtClean([head, ...sub].join(' · '));
      if (genericHead.hasMatch(head)) {
        final nice =
            sub
                .where(
                  (s) =>
                      RegExp(r'[A-Za-z]{3,}').hasMatch(s) &&
                      !_has(r'^(?:XXXX|MBBQR|QR\d|DUITNOW|QR PAY|\d{6,})', s),
                )
                .firstOrNull ??
            sub.first;
        r.payee = _cut(stmtClean(nice), 60);
      }
    }
    if (r.dir.isEmpty && r.balance != null && prev != null) {
      r.dir = r.balance! >= prev ? 'credit' : 'debit';
    }
    if (r.dir.isEmpty) r.dir = 'debit';
    if (r.balance != null) prev = r.balance;
  }
  final sec = opening != null
      ? [
          StmtSection(
              opening: opening,
              closing: closing,
              rows: rows,
              page: rows.isNotEmpty ? rows.first.page : 1,
            )
            ..totalDebit = totalDebit
            ..totalCredit = totalCredit,
        ]
      : <StmtSection>[];
  return StmtOut(stmt, rows, sec);
}

/// Any other statement: dated rows ending in one or two amounts (amount and
/// balance), DR/CR markers or signed amounts, opening / closing labels.
StmtOut parseGenericStatement(List<StmtLine> lines) {
  final stmt = stmtFindStatementDate(_texts(lines));
  final rows = <StmtRow>[];
  double? opening, closing;
  const date =
      r'(\d{1,2})[/-](\d{1,2})(?:[/-](\d{2,4}))?|(\d{1,2}) ([A-Za-z]{3})(?: (\d{2,4}))?';
  const amt = r'(-?(?:[\d,]+)?\.\d{2})\s?(CR|DR|-|\+)?';
  final rowRe = RegExp(
    '^\\s*(?:$date)\\s+(.+?)\\s+$amt(?:\\s+$amt)?\\s*\$',
    caseSensitive: false,
  );
  final openRe = RegExp(
    r'(?:opening|beginning|previous)\s+balance|balance\s+b/?f|baki\s+(?:awal|dibawa|legar)',
    caseSensitive: false,
  );
  final closeRe = RegExp(
    r'(?:closing|ending)\s+balance|balance\s+c\/?f|baki\s+akhir',
    caseSensitive: false,
  );
  final endAmt = RegExp('$amt\\s*\$', caseSensitive: false);
  for (final l in lines) {
    if (openRe.hasMatch(l.text)) {
      final a = endAmt.firstMatch(l.text);
      if (a != null && opening == null) opening = _signedBal(a[1], a[2]);
      continue;
    }
    if (closeRe.hasMatch(l.text)) {
      final a = endAmt.firstMatch(l.text);
      if (a != null) closing = _signedBal(a[1], a[2]);
      continue;
    }
    final m = rowRe.firstMatch(l.text);
    if (m == null) continue;
    int y, d;
    int? mo;
    if (m[1] != null) {
      d = int.parse(m[1]!);
      mo = int.parse(m[2]!);
      if (mo == 0) continue;
      y = m[3] != null ? stmtYear2(m[3]!) : stmtYearFor(mo, stmt);
    } else {
      d = int.parse(m[4]!);
      mo = _mon(m[5]);
      if (mo == null) continue;
      y = m[6] != null ? stmtYear2(m[6]!) : stmtYearFor(mo, stmt);
    }
    final desc = m[7]!;
    final a1 = stmtMoney(m[8]);
    final mk1 = (m[9] ?? '').toUpperCase();
    final bal = m[10] != null ? _signedBal(m[10], m[11]) : null;
    final dir = mk1 == 'CR' || mk1 == '+'
        ? 'credit'
        : mk1 == 'DR' || mk1 == '-' || a1 < 0
        ? 'debit'
        : '';
    rows.add(
      StmtRow(
        date: stmtIso(y, mo, d),
        desc: stmtClean(desc),
        payee: stmtPayee(desc),
        amount: a1.abs(),
        dir: dir,
        balance: bal,
        hasBalance: true,
        page: l.page,
      ),
    );
  }
  // Direction from the balance where no marker said it.
  var prev = opening;
  for (final r in rows) {
    if (r.dir.isEmpty && r.balance != null && prev != null) {
      r.dir = r.balance! >= prev ? 'credit' : 'debit';
    }
    if (r.balance != null) prev = r.balance;
  }
  for (final r in rows) {
    if (r.dir.isEmpty) r.dir = 'debit';
  }
  final kind = rows.any((r) => r.balance != null) ? 'account' : 'card';
  return StmtOut(
    stmt,
    rows,
    opening != null
        ? [
            StmtSection(
              opening: opening,
              closing: closing,
              rows: rows,
              page: rows.isNotEmpty ? rows.first.page : 1,
            ),
          ]
        : [],
    kind,
  );
}

/* ---------- which bank ---------- */

class StmtBankDetector {
  const StmtBankDetector({
    required this.bank,
    required this.provider,
    required this.providers,
    required this.walletKind,
    required this.re,
    required this.aliases,
  });
  final String bank, provider, walletKind;
  final List<String> providers;
  final RegExp re, aliases;
}

final _txnStart = RegExp(
  r'^(?:\d{1,2}[/-]\d{1,2}(?:[/-]\d{2,4})?|\d{1,2}\s+(?:JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)(?:\s+\d{2,4})?)\s+\S',
  caseSensitive: false,
);

/// The header: lines before the first dated transaction row, so payees
/// ("Transfer to Maybank") never count as the issuer.
String stmtHeaderText(List<String> texts) {
  final head = <String>[];
  var chars = 0;
  for (var i = 0; i < texts.length && i < 35 && chars < 2400; i++) {
    final t = texts[i].trim();
    if (t.isEmpty) continue;
    if (head.isNotEmpty &&
        _txnStart.hasMatch(t) &&
        RegExp(r'\d+\.\d{2}').hasMatch(t)) {
      break;
    }
    head.add(t);
    chars += t.length + 1;
  }
  return head.join('\n');
}

StmtBankDetector? stmtDetectBank(List<String> texts, [String? forcedBank]) {
  if (forcedBank != null && forcedBank.isNotEmpty) {
    for (final d in kStmtBankDetectors) {
      if (d.bank.toLowerCase() == forcedBank.toLowerCase()) return d;
    }
  }
  final head = stmtHeaderText(texts);
  if (head.isEmpty) return null;
  for (final d in kStmtBankDetectors) {
    if (d.re.hasMatch(head)) return d;
  }
  return null;
}

final _headerKw = RegExp(
  r'\b(visa|mastercard|master|amex|american\s+express|islamic|ikhwan|mae|octo|platinum|signature|world|gold|savings|simpanan|current|semasa|mudharabah|ewallet|e-wallet)\b',
  caseSensitive: false,
);

List<String> stmtKeywordsIn(String head) {
  final found = <String>{};
  for (final m in _headerKw.allMatches(head)) {
    var k = m[1]!.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    k = switch (k) {
      'american express' => 'amex',
      'master' => 'mastercard',
      'simpanan' => 'savings',
      'semasa' => 'current',
      'e-wallet' => 'ewallet',
      _ => k,
    };
    found.add(k);
  }
  return found.toList();
}

List<String> stmtExtractHeaderKeywords(List<String> texts) {
  final head = stmtHeaderText(texts);
  return head.isEmpty ? [] : stmtKeywordsIn(head);
}

/// Lines → the statement: layout, bank, kind, rows, sections.
StmtParsed parseStatement(List<StmtLine> lines, {bool scanned = false}) {
  final texts = _texts(lines);
  final text = texts.join('\n');
  final layout = _layouts.where((l) => l.detect(text)).firstOrNull;
  final keywords = stmtExtractHeaderKeywords(texts);
  if (layout != null) {
    final out = layout.parse(lines);
    final meta = stmtDetectBank(texts, layout.bank);
    return StmtParsed(
      layout: layout.id,
      bank: layout.bank,
      kind: layout.kind,
      provider: meta?.provider ?? '',
      walletKind: meta?.walletKind ?? '',
      headerKeywords: keywords,
      stmt: out.stmt,
      rows: out.rows,
      sections: out.sections,
      scanned: scanned,
    );
  }
  final out = parseGenericStatement(lines);
  final meta = stmtDetectBank(texts);
  final head = stmtHeaderText(texts);
  var kind = out.kind;
  if (meta != null && meta.walletKind == 'ewallet') {
    kind = 'account';
  } else if (!out.rows.any((r) => r.balance != null) &&
      _has(r'\b(?:credit\s+card|card\s+statement)\b', head)) {
    kind = 'card';
  }
  return StmtParsed(
    layout: 'generic',
    bank: meta?.bank ?? '',
    provider: meta?.provider ?? '',
    walletKind: meta?.walletKind ?? '',
    headerKeywords: keywords,
    stmt: out.stmt,
    rows: out.rows,
    sections: out.sections,
    kind: kind,
    scanned: scanned,
  );
}

/* ---------- reconciliation ---------- */

class StmtProblem {
  const StmtProblem(this.what, {this.page, this.printed, this.found, this.row});
  final String what;
  final int? page;
  final double? printed, found;
  final StmtRow? row;
}

class StmtRecon {
  const StmtRecon(this.status, this.problems, this.badRows);

  /// "ok" | "mismatch" | "none"
  final String status;
  final List<StmtProblem> problems;
  final Set<StmtRow> badRows;
}

/// Opening ± rows must equal the printed closing (card: + debits − credits;
/// account: + credits − debits), totals must match where printed, and each
/// running balance must follow from the one before. Never adjusts a figure.
StmtRecon reconcileStatement(StmtParsed parsed) {
  final problems = <StmtProblem>[];
  final bad = Set<StmtRow>.identity();
  int sign(StmtRow r) => parsed.kind == 'account'
      ? (r.dir == 'credit' ? 1 : -1)
      : (r.dir == 'debit' ? 1 : -1);
  var checked = 0;
  for (final s in parsed.sections) {
    final debit = stmtRound(
      s.rows
          .where((r) => r.dir == 'debit')
          .fold<double>(0, (a, r) => a + r.amount),
    );
    final credit = stmtRound(
      s.rows
          .where((r) => r.dir == 'credit')
          .fold<double>(0, (a, r) => a + r.amount),
    );
    if (s.totalDebit != null) {
      checked++;
      if ((s.totalDebit! - debit).abs() > 0.005) {
        problems.add(
          StmtProblem(
            'debits',
            page: s.page,
            printed: s.totalDebit,
            found: debit,
          ),
        );
      }
    }
    if (s.totalCredit != null) {
      checked++;
      if ((s.totalCredit! - credit).abs() > 0.005) {
        problems.add(
          StmtProblem(
            'credits',
            page: s.page,
            printed: s.totalCredit,
            found: credit,
          ),
        );
      }
    }
    if (s.opening != null && s.closing != null) {
      checked++;
      final end = stmtRound(
        s.rows.fold<double>(s.opening!, (a, r) => a + sign(r) * r.amount),
      );
      if ((end - s.closing!).abs() > 0.005) {
        problems.add(
          StmtProblem('closing', page: s.page, printed: s.closing, found: end),
        );
      }
    }
  }
  // Running balances (accounts).
  double? prev = parsed.sections.isNotEmpty
      ? parsed.sections.first.opening
      : null;
  for (final r in parsed.rows) {
    if (r.balance == null) continue;
    if (prev != null) {
      checked++;
      if ((stmtRound(prev + sign(r) * r.amount) - r.balance!).abs() > 0.005) {
        bad.add(r);
        problems.add(StmtProblem('balance', page: r.page, row: r));
      }
    }
    prev = r.balance;
  }
  if (parsed.rows.isEmpty) {
    return StmtRecon('mismatch', const [StmtProblem('no rows')], bad);
  }
  if (checked == 0) return StmtRecon('none', problems, bad);
  // A Duitful AI+ read checks out only against a printed opening and closing.
  if (parsed.aiPlus &&
      problems.isEmpty &&
      !parsed.sections.any(
        (s) => s.opening != null && s.closing != null && s.rows.isNotEmpty,
      )) {
    return StmtRecon('none', problems, bad);
  }
  return StmtRecon(problems.isEmpty ? 'ok' : 'mismatch', problems, bad);
}

/* ---------- category guess (ocr.js scanGuessCategory) ---------- */

/// The shop name decides first; then the words, by which category's turn
/// up most.
String scanGuessCategory(String? vendor, String? raw) {
  final v = vendor ?? '';
  final r = raw ?? '';
  final text = '$v\n${_cut(r, 1500)}';
  for (final (cat, rx) in kScanCategorySeeds) {
    if (rx.hasMatch(v)) return cat;
  }
  var best = '';
  var bestN = 0;
  for (final (cat, rx) in kScanCategorySeeds) {
    final n = RegExp(rx.pattern, caseSensitive: false).allMatches(text).length;
    if (n > bestN) {
      best = cat;
      bestN = n;
    }
  }
  return best;
}
