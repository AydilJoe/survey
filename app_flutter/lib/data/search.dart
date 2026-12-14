// Universal search (app/search.js): one place to find any record or any
// feature. runSearch looks through Money out entries, the Monthly rows,
// debts, goals, pools, investments and the app's own features; searchView
// is what the sheet shows for it (groups of five, totals, "Show all", the
// quick add for a bare amount). Checked against the web's own results in
// test/reports_test.dart.
//
// Private by construction, as on the web: it runs over the open vault in
// memory, nothing is indexed, and the last five searches are kept inside
// the vault (state.recentSearches).
//
// Where the app does better than the web (docs/flutter-progress.md):
// a debt payment is named by its debt, not "Debt", and an entry with no
// category or note reads "Others" as it does in the list.
import '../money.dart';
import 'glance.dart' show kShortMonths, longMonth, shortMonthYear, toSen;
import 'js.dart';
import 'monthly.dart' show dayTitle;
import 'pools.dart' show poolLimit;
import 'state.dart';
import '../i18n.dart';

/// One of the app's features: where it lives and the words (English and
/// Malay) that find it. [target] says what a tap does in this app; null
/// while that part isn't built yet, and the sheet leaves it out.
class SearchFeature {
  const SearchFeature(this.title, this.where, this.kw, [this.target]);
  final String title;
  final String where;
  final String kw;
  final SearchTarget? target;
}

/// Where a feature result takes you.
enum SearchTarget {
  addSpend,
  payDebt,
  saveGoal,
  upcoming,
  allEntries,
  reports,
  calendar,
  income,
  wallets,
  moveMoney,
  pools,
  bills,
  debts,
  payoff,
  goals,
  investments,
  retirement,
  zakat,
  tax,
  statement,
}

/// SEARCH_FEATURES, in the web's order.
List<SearchFeature> get kSearchFeatures => [
  SearchFeature(
    tr('Add a spend'),
    'Home',
    'add spend expense log record belanja tambah catat rekod',
    SearchTarget.addSpend,
  ),
  SearchFeature(
    tr('Pay a debt'),
    'Home',
    'pay debt repayment bayar hutang ansuran',
    SearchTarget.payDebt,
  ),
  SearchFeature(
    tr('Save to a goal'),
    'Home',
    'save saving deposit goal simpan tabung simpanan',
    SearchTarget.saveGoal,
  ),
  SearchFeature(
    tr('Scan a receipt'),
    'Home',
    'scan receipt camera ocr photo imbas resit kamera gambar',
  ),
  SearchFeature(
    tr('Split a bill'),
    'Home',
    'split bill request share friend kongsi bahagi bil kawan minta',
  ),
  SearchFeature(
    tr('Upcoming payments'),
    'Home',
    'upcoming due bills soon akan datang tarikh bayar',
    SearchTarget.upcoming,
  ),
  SearchFeature(
    tr('All entries'),
    'Home',
    'all entries history list transactions semua catatan sejarah senarai transaksi',
    SearchTarget.allEntries,
  ),
  SearchFeature(
    'Reports',
    'Home',
    'reports chart category trend yearly monthly spending laporan carta kategori tahunan bulanan perbelanjaan',
    SearchTarget.reports,
  ),
  SearchFeature(
    tr('Tax refund estimate'),
    'Home',
    'tax lhdn relief refund pcb e-filing claim receipt cukai pelepasan bayaran balik resit',
    SearchTarget.tax,
  ),
  SearchFeature(
    tr('Spending calendar'),
    'Monthly',
    'calendar day daily kalendar hari',
    SearchTarget.calendar,
  ),
  SearchFeature(
    'Income',
    'Monthly',
    'income salary pay gaji pendapatan elaun',
    SearchTarget.income,
  ),
  SearchFeature(
    'Wallets',
    'Savings',
    'wallets accounts balance cash tng ewallet mae bank dompet akaun baki tunai 钱包 账户 余额',
    SearchTarget.wallets,
  ),
  SearchFeature(
    tr('Move money'),
    'Savings',
    'move money transfer between wallets accounts pindah duit antara dompet 转账 钱包',
    SearchTarget.moveMoney,
  ),
  SearchFeature(
    tr('Import bank statement'),
    tr('All entries'),
    'import bank statement pdf scan photo card account import penyata bank imbas foto kad akaun 对账单 导入',
    SearchTarget.statement,
  ),
  SearchFeature(
    tr('Import income from CSV'),
    'Monthly',
    'import income csv bulk import pendapatan',
  ),
  SearchFeature(
    tr('Budget pools'),
    'Monthly',
    'budget pool limit category envelope bajet had kategori',
    SearchTarget.pools,
  ),
  SearchFeature(
    tr('Recurring expenses'),
    'Monthly',
    'recurring expenses bills rent subscription perbelanjaan bulanan bil sewa langganan',
    SearchTarget.bills,
  ),
  SearchFeature(
    'Debts',
    'Debts',
    'debts loans credit card ptptn car loan hutang pinjaman kad kredit',
    SearchTarget.debts,
  ),
  SearchFeature(
    tr('Payoff plan'),
    'Debts',
    'payoff plan avalanche debt free date extra pelan bayar bebas hutang',
    SearchTarget.payoff,
  ),
  SearchFeature(
    tr('Owed to you'),
    'Debts',
    'owed to you lent iou friend hutang orang pinjam kawan',
  ),
  SearchFeature(
    tr('You owe'),
    'Debts',
    'you owe borrowed iou hutang saya pinjam',
  ),
  SearchFeature(
    tr('Savings goals'),
    'Savings',
    'savings goals target matlamat simpanan sasaran',
    SearchTarget.goals,
  ),
  SearchFeature(
    'Investments',
    'Savings',
    'investments asb stocks unit trust portfolio pelaburan saham amanah',
    SearchTarget.investments,
  ),
  SearchFeature(
    'Retirement',
    'Savings',
    'retirement epf kwsp pension persaraan pencen',
    SearchTarget.retirement,
  ),
  SearchFeature(
    'Zakat',
    'Savings',
    'zakat nisab haul wealth harta',
    SearchTarget.zakat,
  ),
  SearchFeature(
    'Theme',
    'Settings',
    'theme dark mode light pastel ocean blue appearance tema gelap cerah lautan biru paparan',
  ),
  SearchFeature(
    tr('Export or import CSV'),
    'Settings',
    'export import csv spreadsheet excel backup file eksport import fail sandaran',
  ),
  SearchFeature(
    tr('Cloud backup'),
    'Settings',
    'cloud backup google drive sync restore sandaran awan segerak pulih',
  ),
  SearchFeature(
    'Duitful Pro',
    'Settings',
    'pro upgrade premium unlock licence license naik taraf lesen',
  ),
  SearchFeature('Currency', 'Settings', 'currency myr usd sgd money mata wang'),
  SearchFeature(
    'Language',
    'Settings',
    'language bahasa melayu malay chinese mandarin 中文 华语 english bm',
  ),
  SearchFeature(
    'Reminders',
    'Settings',
    'reminders notifications alerts due peringatan notifikasi makluman',
  ),
  SearchFeature(
    tr('Change passcode'),
    'Settings',
    'passcode password pin security lock set turn off remove kata laluan kod keselamatan kunci',
  ),
  SearchFeature(
    tr('Fingerprint / face unlock'),
    'Settings',
    'fingerprint face id biometric unlock cap jari muka biometrik',
  ),
  SearchFeature(
    tr('Hide amounts'),
    'Header',
    'hide amounts privacy blur screenshot sembunyi jumlah privasi',
  ),
  SearchFeature(
    tr('What\'s new'),
    'Settings',
    "whats new what's new changelog release notes update version updates apa baru kemas kini versi",
  ),
  SearchFeature(
    tr('Welcome tour'),
    'Settings',
    'tour guide help tutorial panduan bantuan',
  ),
  SearchFeature(
    tr('Contact & WhatsApp'),
    'Settings',
    'contact support help whatsapp email feedback hubungi sokongan bantuan maklum balas',
  ),
  SearchFeature(
    tr('Clear all data'),
    'Settings',
    'clear delete wipe reset data padam kosongkan set semula',
  ),
];

/// The scopes above the results.
List<(String, String)> get kSearchScopes => [
  ('all', tr('All')),
  ('entries', tr('Entries')),
  ('debts', tr('Debts')),
  ('goals', tr('Goals & pools')),
  ('app', tr('In the app')),
];

String get kSearchPlaceholder => tr('Search entries, debts, settings…');
const kSearchGroupCap = 5;
const kRecentSearchesMax = 5;

// ------------------------------------------------------------- matching

// Letters NFKD splits into a base letter and an accent, with the accent
// then dropped ("Café" finds "cafe"). Letters NFKD leaves whole (ø, ł, đ)
// stay as they are, as on the web.
const _fold = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'ā': 'a',
  'ă': 'a',
  'ą': 'a',
  'ç': 'c',
  'ć': 'c',
  'ĉ': 'c',
  'ċ': 'c',
  'č': 'c',
  'ď': 'd',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ē': 'e',
  'ĕ': 'e',
  'ė': 'e',
  'ę': 'e',
  'ě': 'e',
  'ĝ': 'g',
  'ğ': 'g',
  'ġ': 'g',
  'ģ': 'g',
  'ĥ': 'h',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ĩ': 'i',
  'ī': 'i',
  'ĭ': 'i',
  'į': 'i',
  'ĵ': 'j',
  'ķ': 'k',
  'ĺ': 'l',
  'ļ': 'l',
  'ľ': 'l',
  'ñ': 'n',
  'ń': 'n',
  'ņ': 'n',
  'ň': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ō': 'o',
  'ŏ': 'o',
  'ő': 'o',
  'ŕ': 'r',
  'ŗ': 'r',
  'ř': 'r',
  'ś': 's',
  'ŝ': 's',
  'ş': 's',
  'š': 's',
  'ţ': 't',
  'ť': 't',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ũ': 'u',
  'ū': 'u',
  'ŭ': 'u',
  'ů': 'u',
  'ű': 'u',
  'ų': 'u',
  'ŵ': 'w',
  'ý': 'y',
  'ÿ': 'y',
  'ŷ': 'y',
  'ź': 'z',
  'ż': 'z',
  'ž': 'z',
};

/// searchNorm: lower case, accents off.
String searchNorm(Object? v) {
  if (v == null) return '';
  final s = jsString(v).toLowerCase();
  final out = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x300 && r <= 0x36f) continue;
    final ch = String.fromCharCode(r);
    out.write(_fold[ch] ?? ch);
  }
  return out.toString();
}

/// The words of a query, normalised.
List<String> searchWords(String query) => [
  for (final w in searchNorm(query).split(RegExp(r'\s+')))
    if (w.isNotEmpty) w,
];

/// searchMatches: every word must hit some field. A numeric word also
/// matches amounts, so "12.5" finds RM 12.50 and "50" finds RM 50 (but not
/// RM 150).
bool searchMatches(
  List<String> words,
  List<Object?> fields,
  List<Object?> amounts,
) {
  if (words.isEmpty) return false;
  final hay = fields.map(searchNorm).join(' \u0001 ');
  return words.every((w) {
    if (hay.contains(w)) return true;
    final n = jsNumber(w.replaceAll(',', ''));
    return w.isNotEmpty &&
        n.isFinite &&
        amounts.any((a) => (jsNumber(a) - n).abs() < 0.005);
  });
}

/// searchMonthWords: "2026-10-24" → "24 Oct October 2026 24/10", so "oct"
/// or "24/10" hit.
String searchMonthWords(Object? iso) {
  if (iso is! String || !RegExp(r'^\d{4}-\d{2}').hasMatch(iso)) return '';
  final p = iso.split('-').map((x) => jsNumber(x)).toList();
  final y = p[0], m = p[1];
  final d = p.length > 2 ? p[2] : double.nan;
  final hasDay = d.isFinite && d != 0;
  final dt = DateTime(y.toInt(), m.toInt(), hasDay ? d.toInt() : 1);
  final dd = hasDay ? jsNumStr(d) : '';
  return '$dd ${kShortMonths[dt.month - 1]} ${longMonth(dt.month)} '
      '${jsNumStr(y)} ${hasDay ? '$dd/${jsNumStr(m)}' : ''}';
}

// --------------------------------------------------------------- results

/// An entry found, with what the row says.
class SearchEntry {
  const SearchEntry(this.entry, this.label, this.sub);
  final Json entry;
  final String label;
  final String sub;
  String get id => jsString(entry['id']);
}

/// A Monthly row found: an income or a recurring bill.
class SearchFlow {
  const SearchFlow(this.kind, this.row);

  /// 'income' or 'expense'.
  final String kind;
  final Json row;
}

/// A goal, pool or investment found.
class SearchGoal {
  const SearchGoal(this.type, this.item);

  /// 'saving', 'pool' or 'investment'.
  final String type;
  final Json item;
}

class SearchResults {
  const SearchResults({
    this.entries = const [],
    this.recurring = const [],
    this.debts = const [],
    this.goals = const [],
    this.app = const [],
  });
  final List<SearchEntry> entries;
  final List<SearchFlow> recurring;
  final List<Json> debts;
  final List<SearchGoal> goals;
  final List<SearchFeature> app;

  int get total =>
      entries.length +
      recurring.length +
      debts.length +
      goals.length +
      app.length;
}

List<Json> _list(Json st, String k) => [
  for (final x in (st[k] is List ? st[k] as List : const []))
    if (x is Map) x.cast<String, dynamic>(),
];

String _or(List<Object?> xs) {
  for (final x in xs) {
    if (jsTruthy(x)) return jsString(x);
  }
  return '';
}

num _createdAt(Json e) => e['createdAt'] is num ? e['createdAt'] as num : 0;

/// Newest first: by date, then by when it was logged.
int byNewest(Json a, Json b) {
  final c = jsString(b['date'] ?? '').compareTo(jsString(a['date'] ?? ''));
  if (c != 0) return c;
  return _createdAt(b).compareTo(_createdAt(a));
}

/// What one entry is called, as search and All entries' filter read it:
/// the words it may be found by, and its amount.
class EntryWords {
  EntryWords(Json st)
    : _debts = {
        for (final d in _list(st, 'debts')) jsString(d['id']): d['name'],
      },
      _goals = {
        for (final g in _list(st, 'savings')) jsString(g['id']): g['name'],
      };

  final Map<String, Object?> _debts;
  final Map<String, Object?> _goals;

  Object? debtName(Json e) => jsTruthy(e['debtId'])
      ? (jsTruthy(_debts[jsString(e['debtId'])])
            ? _debts[jsString(e['debtId'])]
            : e['debtName'])
      : e['debtName'];

  Object? goalName(Json e) => jsTruthy(e['savingId'])
      ? (jsTruthy(_goals[jsString(e['savingId'])])
            ? _goals[jsString(e['savingId'])]
            : e['savingName'])
      : e['savingName'];

  Object? cardName(Json e) =>
      jsTruthy(e['cardDebtId']) ? _debts[jsString(e['cardDebtId'])] : '';

  bool matches(Json e, List<String> words) {
    final kind = e['kind'];
    final kindWord = kind == 'debt'
        ? 'debt payment'
        : kind == 'saving'
        ? 'saving deposit'
        : 'spend expense';
    return searchMatches(
      words,
      [
        e['category'],
        e['note'],
        debtName(e),
        goalName(e),
        cardName(e),
        e['budgetPoolName'],
        kindWord,
        searchMonthWords(e['date']),
      ],
      [e['amount']],
    );
  }

  /// The row's two lines. The web called every debt payment "Debt" (its
  /// category) with the debt below; the app leads with the debt's name, as
  /// All entries and Reports do.
  SearchEntry row(Json e) {
    final note = e['note'], cat = e['category'];
    final debt = debtName(e), goal = goalName(e), card = cardName(e);
    if (e['kind'] == 'debt') {
      final name = _or([debt]).isEmpty ? tr('Debt payment') : _or([debt]);
      return SearchEntry(
        e,
        jsTruthy(note) ? jsString(note) : name,
        jsTruthy(note) ? name : tr('Debt payment'),
      );
    }
    final label = _or([note, cat, debt, goal]);
    final sub = [
      if (jsTruthy(cat) && jsTruthy(note)) jsString(cat),
      if (jsTruthy(debt)) jsString(debt),
      if (jsTruthy(goal)) jsString(goal),
      if (jsTruthy(card)) tr('on {date}', {'date': jsString(card)}),
    ].join(' · ');
    return SearchEntry(e, label.isEmpty ? 'Others' : label, sub);
  }
}

/// runSearch: the records and features [query] finds in [scope] ('all',
/// 'entries', 'debts', 'goals' or 'app').
SearchResults runSearch(Json st, String query, [String scope = 'all']) {
  final words = searchWords(query);
  if (words.isEmpty) return const SearchResults();
  bool want(String g) =>
      scope == 'all' || scope == g || (scope == 'entries' && g == 'recurring');

  final entries = <SearchEntry>[];
  if (want('entries')) {
    final w = EntryWords(st);
    for (final e in _list(st, 'dailyExpenses')) {
      if (w.matches(e, words)) entries.add(w.row(e));
    }
  }
  final recurring = <SearchFlow>[];
  if (want('recurring')) {
    for (final (kind, key) in [('income', 'income'), ('expense', 'expenses')]) {
      for (final r in _list(st, key)) {
        if (searchMatches(
          words,
          [
            r['name'],
            kind == 'income' ? 'income' : 'recurring expense bill',
            searchMonthWords(r['month']),
          ],
          [r['amount']],
        )) {
          recurring.add(SearchFlow(kind, r));
        }
      }
    }
  }
  final debts = <Json>[];
  if (want('debts')) {
    for (final d in _list(st, 'debts')) {
      if (searchMatches(
        words,
        [
          d['name'],
          d['lender'],
          d['kind'],
          d['kind'] == 'islamic' ? 'islamic shariah syariah' : '',
        ],
        [d['balance'], d['minPayment']],
      )) {
        debts.add(d);
      }
    }
  }
  final goals = <SearchGoal>[];
  if (want('goals')) {
    for (final g in _list(st, 'savings')) {
      if (searchMatches(
        words,
        [g['name'], 'goal saving'],
        [g['target'], g['current']],
      )) {
        goals.add(SearchGoal('saving', g));
      }
    }
    final noDebts = _list(st, 'debts').isEmpty;
    for (final p in _list(st, 'budgetPools')) {
      if (p['system'] == 'debt' && noDebts) continue;
      if (searchMatches(words, [p['name'], 'pool budget'], [p['limit']])) {
        goals.add(SearchGoal('pool', p));
      }
    }
    for (final inv in _list(st, 'investments')) {
      if (searchMatches(words, [
        inv['name'],
        inv['type'],
        'investment',
      ], const [])) {
        goals.add(SearchGoal('investment', inv));
      }
    }
  }
  var app = <SearchFeature>[];
  if (want('app')) {
    // A word in the title beats one only in the keywords; at its start,
    // more so.
    final hits = [
      for (final f in kSearchFeatures)
        if (searchMatches(words, [
          f.title,
          f.where,
          f.kw,
          f.title,
          f.where,
        ], const []))
          f,
    ];
    int rank(SearchFeature f) {
      final t = searchNorm(f.title);
      if (words.any(t.startsWith)) return 0;
      if (words.any(t.contains)) return 1;
      return 2;
    }

    app = stableSorted(hits, (a, b) => rank(a) - rank(b));
  }
  return SearchResults(
    entries: stableSorted(entries, (a, b) => byNewest(a.entry, b.entry)),
    recurring: stableSorted(
      recurring,
      (a, b) =>
          jsString(b.row['month'] ?? '')
              .compareTo(jsString(a.row['month'] ?? '')),
    ),
    debts: debts,
    goals: goals,
    app: app,
  );
}

// ------------------------------------------------------------------ sheet

/// What a tap on a result does.
sealed class SearchAct {
  const SearchAct();
}

class SearchOpenEntry extends SearchAct {
  const SearchOpenEntry(this.id);
  final String id;
}

class SearchShowAll extends SearchAct {
  const SearchShowAll(this.query);
  final String query;
}

class SearchOpenFlow extends SearchAct {
  const SearchOpenFlow(this.kind, this.id);

  /// 'income' or 'expense'.
  final String kind;
  final String id;
}

class SearchOpenDebt extends SearchAct {
  const SearchOpenDebt(this.id);
  final String id;
}

class SearchOpenGoal extends SearchAct {
  const SearchOpenGoal(this.type, this.id);

  /// 'saving', 'pool' or 'investment'.
  final String type;
  final String id;
}

class SearchGo extends SearchAct {
  const SearchGo(this.target);
  final SearchTarget target;
}

/// "Add RM 12.00 as a spend": Money out with the amount filled in.
class SearchAddSpend extends SearchAct {
  const SearchAddSpend(this.amount);
  final double amount;
}

/// A recent search: put it back in the box.
class SearchUseRecent extends SearchAct {
  const SearchUseRecent(this.query);
  final String query;
}

class SearchRow {
  const SearchRow({
    required this.main,
    this.sub = '',
    this.amount = '',
    this.money = false,
    this.gain = false,
    this.more = false,
    required this.act,
  });

  final String main;
  final String sub;

  /// "−RM 12.50", "+RM 300.00", "RM 9,000.00", or ''.
  final String amount;

  /// The amount is money in or kept (green).
  final bool gain;
  final bool money;

  /// "Show all 8 in All entries".
  final bool more;
  final SearchAct act;
}

class SearchGroup {
  const SearchGroup(
    this.title,
    this.rows, {
    this.total = '',
    this.clear = false,
  });

  /// "Entries · 8", "Monthly", … ('' for the quick add).
  final String title;
  final List<SearchRow> rows;

  /// "RM 207.10 spent · RM 300.00 saved".
  final String total;

  /// Recent: a Clear button beside the title.
  final bool clear;
}

class SearchView {
  const SearchView({
    required this.groups,
    this.empty = '',
    this.status = '',
    this.words = const [],
  });
  final List<SearchGroup> groups;

  /// "Nothing for “zzz”. …".
  final String empty;

  /// "8 results", "No results", or '' before typing.
  final String status;

  /// The query's words, for marking what matched.
  final List<String> words;
}

String _rm(double x) => formatRm(toSen(x));
double _amt(Object? v) {
  final n = jsNumber(v);
  return n.isNaN ? 0 : n;
}

/// The sheet for [query] in [scope]. Features this app doesn't have yet
/// are left out.
SearchView searchView(Json st, String query, String scope, DateTime now) {
  final words = searchWords(query);
  if (words.isEmpty) {
    final recent = [
      for (final q
          in (st['recentSearches'] is List
              ? st['recentSearches'] as List
              : const []))
        if (q is String && q.isNotEmpty) q,
    ];
    return SearchView(
      groups: [
        if (recent.isNotEmpty)
          SearchGroup('Recent', [
            for (final q in recent) SearchRow(main: q, act: SearchUseRecent(q)),
          ], clear: true),
        SearchGroup('Try', [
          SearchRow(
            main: tr('This month\'s spending'),
            act: SearchGo(SearchTarget.reports),
          ),
        ]),
      ],
    );
  }

  final r = runSearch(st, query, scope);
  final app = [
    for (final f in r.app)
      if (f.target != null) f,
  ];
  final groups = <SearchGroup>[];
  if (r.entries.isNotEmpty) {
    // Spent and saved are different money: summed apart, never together.
    double sum(String k) => r.entries
        .where(
          (x) => (jsTruthy(x.entry['kind']) ? x.entry['kind'] : 'expense') == k,
        )
        .fold(0.0, (t, x) => t + _amt(x.entry['amount']));
    final totals = [
      for (final (k, label) in [
        ('expense', tr('spent')),
        ('debt', tr('paid off')),
        ('saving', tr('saved')),
      ])
        if (sum(k) != 0) '${_rm(sum(k))} $label',
    ].join(' · ');
    final rows = [
      for (final x in r.entries.take(kSearchGroupCap))
        SearchRow(
          main: x.label,
          sub: [
            dayTitle(jsString(x.entry['date'] ?? ''), now),
            if (x.sub.isNotEmpty) x.sub,
          ].join(' · '),
          amount:
              '${x.entry['kind'] == 'saving' ? '+' : '−'}'
              '${_rm(_amt(x.entry['amount']))}',
          money: true,
          gain: x.entry['kind'] == 'saving',
          act: SearchOpenEntry(x.id),
        ),
      if (r.entries.length > kSearchGroupCap)
        SearchRow(
          main: tr('Show all {n} in All entries', {'n': r.entries.length}),
          more: true,
          act: SearchShowAll(query),
        ),
    ];
    groups.add(
      SearchGroup(
        '${tr('Entries')} · ${r.entries.length}',
        rows,
        total: totals,
      ),
    );
  }
  if (r.recurring.isNotEmpty) {
    groups.add(
      SearchGroup('Monthly', [
        for (final x in r.recurring.take(kSearchGroupCap))
          SearchRow(
            main: jsString(x.row['name']),
            sub:
                '${x.kind == 'income' ? 'Income' : 'Recurring expense'} · '
                '${_monthShort(x.row['month'])}',
            amount: _rm(_amt(x.row['amount'])),
            money: true,
            gain: x.kind == 'income',
            act: SearchOpenFlow(x.kind, jsString(x.row['id'])),
          ),
      ]),
    );
  }
  if (r.debts.isNotEmpty) {
    groups.add(
      SearchGroup('Debts', [
        for (final d in r.debts.take(kSearchGroupCap))
          SearchRow(
            main: jsString(d['name']),
            sub: _amt(d['balance']) > 0 ? tr('left to pay') : tr('paid off'),
            amount: _rm(_amt(d['balance'])),
            money: true,
            act: SearchOpenDebt(jsString(d['id'])),
          ),
      ]),
    );
  }
  if (r.goals.isNotEmpty) {
    final month = monthIso(now);
    groups.add(
      SearchGroup(tr('Goals & pools'), [
        for (final x in r.goals.take(kSearchGroupCap))
          SearchRow(
            main: jsString(x.item['name']),
            sub: switch (x.type) {
              'saving' => tr('Savings goal'),
              'pool' => tr('Budget pool'),
              _ => 'Investment',
            },
            amount: switch (x.type) {
              'saving' => _rm(_amt(x.item['current'])),
              'pool' => _rm(poolLimit(st, x.item, month)),
              _ => '',
            },
            money: x.type != 'investment',
            act: SearchOpenGoal(x.type, jsString(x.item['id'])),
          ),
      ]),
    );
  }
  if (app.isNotEmpty) {
    groups.add(
      SearchGroup(tr('In the app'), [
        for (final f in app.take(kSearchGroupCap))
          SearchRow(main: f.title, sub: f.where, act: SearchGo(f.target!)),
      ]),
    );
  }
  final total =
      r.entries.length +
      r.recurring.length +
      r.debts.length +
      r.goals.length +
      app.length;
  if (groups.isEmpty) {
    final n = jsNumber(
      query
          .trim()
          .replaceFirst(RegExp(r'^rm\s*', caseSensitive: false), '')
          .replaceAll(',', ''),
    );
    return SearchView(
      groups: [
        if (n.isFinite && n > 0)
          SearchGroup('', [
            SearchRow(
              main: tr('Add {a} as a spend', {'a': _rm(n)}),
              sub: tr('Opens Add entry with the amount filled in'),
              act: SearchAddSpend(n),
            ),
          ]),
      ],
      empty: tr(
        'Nothing for “{q}”. Search looks through your entries, monthly items, debts, goals, pools and app settings.',
        {'q': query.trim()},
      ),
      status: tr('No results'),
      words: words,
    );
  }
  return SearchView(
    groups: groups,
    status: total == 1 ? '1 result' : tr('{n} results', {'n': total}),
    words: words,
  );
}

String _monthShort(Object? iso) {
  if (!isIsoMonth(iso)) return jsString(iso ?? '');
  final p = (iso as String).split('-');
  return shortMonthYear(DateTime(int.parse(p[0]), int.parse(p[1])));
}

/// rememberSearch: the last five searches, newest first, one of each
/// (ignoring case), each at most 60 characters.
void rememberSearch(Json st, String query) {
  final t = query.trim();
  final q = t.length > 60 ? t.substring(0, 60) : t;
  if (q.isEmpty) return;
  final before = st['recentSearches'] is List
      ? st['recentSearches'] as List
      : const [];
  st['recentSearches'] = [
    q,
    for (final x in before)
      if (x is String && x.toLowerCase() != q.toLowerCase()) x,
  ].take(kRecentSearchesMax).toList();
}

/// The Recent group's Clear.
void forgetSearches(Json st) => st['recentSearches'] = <Object?>[];

/// searchMark: [text] cut into (piece, matched) runs for [words]; the whole
/// text unmarked when normalising changed its length.
List<(String, bool)> searchMark(String text, List<String> words) {
  final norm = searchNorm(text);
  if (norm.length != text.length || words.isEmpty) return [(text, false)];
  final hits = <(int, int)>[];
  for (final w in words) {
    if (w.isEmpty) continue;
    var i = norm.indexOf(w);
    while (i != -1) {
      hits.add((i, i + w.length));
      i = norm.indexOf(w, i + w.length);
    }
  }
  if (hits.isEmpty) return [(text, false)];
  hits.sort((a, b) => a.$1 - b.$1);
  final out = <(String, bool)>[];
  var at = 0;
  for (final (a, b) in hits) {
    if (a < at) continue;
    if (a > at) out.add((text.substring(at, a), false));
    out.add((text.substring(a, b), true));
    at = b;
  }
  if (at < text.length) out.add((text.substring(at), false));
  return out;
}
