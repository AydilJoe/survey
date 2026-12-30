// CSV export and import, the same file as the web app's (app/csv.js).
//
// A file exported here imports in the web app and the Capacitor app, and
// their files import here, with every amount, link and setting intact.
// test/csv_test.dart holds both directions to the web's own output
// (test/golden/csv, made by tool/web_csv_golden.mjs).
import 'dart:convert';
import 'dart:math';

import '../split/split_mine.dart' show coerceOnlyMine;
import 'coerce.dart';
import 'js.dart';
import 'kira_pet.dart' show KiraPet;
import 'state.dart';

const csvHeader = [
  'type', 'name', 'amount', 'balance', 'apr', 'minPayment', 'date', //
  'category', 'note', 'debtName', 'target', 'current', 'month', 'day',
  'dueDay', 'kind', 'monthsLeft',
  'fx_code', 'fx_amount', 'fx_rate', 'fx_base', 'fx_fetched_at',
  'pool_color', 'pool_active', 'pool_rollover', 'pool_monthly_limits',
  'pool_system',
  'budget_pool_id', 'budget_pool_name',
  'repeat_next',
  'contract', 'principal', 'total_profit', 'tenure_months',
  'inv_kind', 'inv_account', 'inv_units', 'inv_unit_price', 'inv_cost_basis',
  'inv_zakatable', 'inv_expected_return', 'inv_reinvested',
  'split_id', 'split_kind', 'split_title', 'split_status', 'split_due_date',
  'split_settled_date', 'split_role',
  'term_months', 'brand', 'brand_color',
  'wallet_id', 'wallet', 'wallet_to',
  'entry_id', 'card_debt_id', 'card_debt', 'debt_id', 'saving_id', 'source',
  'extra_effect', 'lock_in_pct', 'paid_date', 'planned_amount',
];

const poolColors = [
  '#E07A5F',
  '#81B29A',
  '#5A7BA8',
  '#9B7EBD',
  '#E08585',
  '#E6B85C',
];
const systemDebtPoolId = 'system-debt';
const systemDebtPoolColor = '#3F4747';

String csvEscape(Object? v) {
  final s = jsString(v);
  if (RegExp(r'[",\n\r]').hasMatch(s)) return '"${s.replaceAll('"', '""')}"';
  return s;
}

Object _or(Object? v) => jsTruthy(v) ? v! : '';
Object _orNull(Object? v) => v ?? '';
List _list(Object? v) => v is List ? v : const [];
Map _map(Object? v) => v is Map ? v : const {};
Map? _find(List list, Object? id) {
  for (final x in list) {
    if (x is Map && x['id'] == id) return x;
  }
  return null;
}

/// toCSV(): the whole vault as one file.
String toCsv(Json state, {Coercer? coercer}) {
  final c = coercer ?? Coercer(now: DateTime.now());
  final w = csvHeader.length;
  final rows = <List<Object?>>[csvHeader];
  List<Object?> blank(List<Object?> arr) => [
    ...arr,
    ...List.filled(w - arr.length, ''),
  ];
  List<Object?> fxCols(Object? fx) => jsTruthy(fx) && fx is Map
      ? [
          _or(fx['code']),
          _orNull(fx['amount']),
          _orNull(fx['rate']),
          _or(fx['base']),
          _or(fx['fetched_at']),
        ]
      : ['', '', '', '', ''];
  List<Object?> poolTag(Map e) => [
    _or(e['budgetPoolId']),
    _or(e['budgetPoolName']),
  ];
  int col(String n) => csvHeader.indexOf(n);
  final iw = col('wallet_id'), iwn = col('wallet'), iwt = col('wallet_to');
  final ie = col('entry_id'), icd = col('card_debt_id'), icn = col('card_debt');
  final idi = col('debt_id'), isi = col('saving_id'), isrc = col('source');
  final isp = col('split_id');
  final wallets = _list(state['wallets']);
  final debts = _list(state['debts']);

  List<Object?> withLinks(List<Object?> row, Map? e) {
    if (e == null) return row;
    if (jsTruthy(e['id'])) row[ie] = e['id'];
    if (e['kind'] == 'expense' && jsTruthy(e['cardDebtId'])) {
      final card = _find(debts, e['cardDebtId']);
      row[icd] = e['cardDebtId'];
      row[icn] = card != null && jsTruthy(card['name'])
          ? card['name']
          : _or(e['cardDebtName']);
    }
    if (e['kind'] == 'debt' && jsTruthy(e['debtId'])) row[idi] = e['debtId'];
    if (e['kind'] == 'saving' && jsTruthy(e['savingId'])) {
      row[isi] = e['savingId'];
    }
    if (jsTruthy(e['source'])) row[isrc] = e['source'];
    return row;
  }

  List<Object?> withWallet(List<Object?> row, Map? e) {
    if (e != null && jsTruthy(e['walletId'])) {
      row[iw] = e['walletId'];
      final wl = _find(wallets, e['walletId']);
      row[iwn] = wl != null ? wl['name'] : '';
    }
    return withLinks(row, e);
  }

  String yn(bool b) => b ? 'Y' : 'N';
  String repeat(Map e) => e['repeatNext'] == false ? 'N' : 'Y';

  for (final i in _list(state['income']).whereType<Map>()) {
    final row = withWallet(
      blank([
        'income',
        i['name'],
        i['amount'],
        '',
        '',
        '',
        '',
        _or(i['category']),
        _or(i['note']),
        '',
        '',
        '',
        _or(i['month']),
        _orNull(i['day']),
        '',
        '',
        '',
        ...fxCols(i['fx']),
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        repeat(i),
      ]),
      i,
    );
    if (jsTruthy(i['splitPersonId'])) row[isp] = i['splitPersonId'];
    rows.add(row);
  }
  for (final ex in _list(state['expenses']).whereType<Map>()) {
    final row = withWallet(
      blank([
        'expense',
        ex['name'],
        ex['amount'],
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        _or(ex['month']),
        _orNull(ex['day']),
        '',
        '',
        '',
        ...fxCols(ex['fx']),
        '',
        '',
        '',
        '',
        '',
        ...poolTag(ex),
        repeat(ex),
      ]),
      ex,
    );
    if (jsTruthy(ex['splitRecurringId'])) row[isp] = ex['splitRecurringId'];
    if (jsTruthy(ex['paidDate'])) row[col('paid_date')] = ex['paidDate'];
    // Number(undefined) is NaN but Number(null) is 0: a null amount writes
    // "null", as the web does.
    if (ex.containsKey('plannedAmount') &&
        (ex['plannedAmount'] == null ||
            jsNumber(ex['plannedAmount']).isFinite)) {
      row[col('planned_amount')] = ex['plannedAmount'] == null
          ? 'null'
          : jsString(ex['plannedAmount']);
    }
    rows.add(row);
  }
  for (final d in debts.whereType<Map>()) {
    final isInst = d['kind'] == 'installment';
    final isIslamic = d['kind'] == 'islamic';
    final Object remMonths;
    if (isInst && jsTruthy(d['installment'])) {
      final bal = jsNumber(d['balance']);
      final q = ((bal.isNaN ? 0 : bal) / jsNumber(d['installment']))
          .ceilToDouble();
      remMonths = q.isNaN ? q : max(0.0, q);
    } else if (isIslamic) {
      remMonths = islamicMonthsLeft(d);
    } else {
      remMonths = '';
    }
    final islamicCols = isIslamic
        ? [
            _or(d['contract']) == '' ? 'murabahah' : d['contract'],
            _orNull(d['principal']),
            _orNull(d['totalProfit']),
            _orNull(d['tenureMonths']),
          ]
        : ['', '', '', ''];
    final row = blank([
      'debt', d['name'], '', d['balance'], d['apr'], d['minPayment'], '', '',
      '', '', '', '', '', '', _orNull(d['dueDay']),
      jsTruthy(d['kind']) ? d['kind'] : 'standard', remMonths, //
      '', '', '', '', '', '', '', '', '', '', '', '', '', ...islamicCols,
    ]);
    row[col('term_months')] = isInst ? _orNull(d['termMonths']) : '';
    row[col('brand')] = _or(d['brand']);
    row[col('brand_color')] = _or(d['color']);
    row[col('extra_effect')] = _or(d['extraEffect']);
    row[col('lock_in_pct')] = jsTruthy(d['lockInPenaltyPct'])
        ? jsString(d['lockInPenaltyPct'])
        : '';
    row[ie] = _or(d['id']);
    rows.add(row);
  }
  for (final e in _list(state['dailyExpenses']).whereType<Map>()) {
    final tail = [...fxCols(e['fx']), '', '', '', '', '', ...poolTag(e)];
    final List<Object?> base;
    if (e['kind'] == 'debt') {
      base = [
        'daily-debt',
        '',
        e['amount'],
        '',
        '',
        '',
        _or(e['date']),
        '',
        _or(e['note']),
        _or(e['debtName']),
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        ...tail,
      ];
    } else if (e['kind'] == 'saving') {
      base = [
        'daily-saving',
        _or(e['savingName']),
        e['amount'],
        '',
        '',
        '',
        _or(e['date']),
        '',
        _or(e['note']),
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        ...tail,
      ];
    } else {
      base = [
        'daily',
        '',
        e['amount'],
        '',
        '',
        '',
        _or(e['date']),
        _or(e['category']),
        _or(e['note']),
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        ...tail,
      ];
    }
    rows.add(withWallet(blank(base), e));
  }
  for (final g in _list(state['savings']).whereType<Map>()) {
    final row = blank([
      'saving',
      g['name'],
      '',
      '',
      '',
      '',
      '',
      '',
      '',
      '',
      g['target'],
      g['current'],
    ]);
    row[ie] = _or(g['id']);
    rows.add(row);
  }
  {
    final inv0 = col('inv_kind');
    List<Object?> invRow(
      String type,
      Object? name, {
      Object? amount = '',
      Object? balance = '',
      Object? date = '',
      List<Object?> inv = const [],
    }) {
      final row = List<Object?>.filled(w, '');
      row[0] = type;
      row[1] = name;
      row[2] = amount;
      row[3] = balance;
      row[6] = date;
      for (var k = 0; k < inv.length; k++) {
        row[inv0 + k] = inv[k];
      }
      return row;
    }

    for (final h in _list(state['investments']).whereType<Map>()) {
      rows.add(
        withLinks(
          invRow(
            'investment',
            h['name'],
            balance: _orNull(h['balance']),
            inv: [
              h['kind'], h['account'], _orNull(h['units']), //
              _orNull(h['unitPrice']), _orNull(h['costBasis']),
              yn(jsTruthy(h['zakatable'])), _orNull(h['expectedReturn']), '',
            ],
          ),
          {'id': h['id']},
        ),
      );
      for (final v in _list(h['valuations']).whereType<Map>()) {
        rows.add(
          invRow(
            'valuation',
            h['name'],
            amount: _orNull(v['value']),
            date: _orNull(v['date']),
          ),
        );
      }
      for (final f in _list(h['flows']).whereType<Map>()) {
        rows.add(
          invRow(
            'inv-flow',
            h['name'],
            amount: _orNull(f['amount']),
            date: _orNull(f['date']),
          ),
        );
      }
      for (final d in _list(h['dividends']).whereType<Map>()) {
        rows.add(
          invRow(
            'inv-dividend',
            h['name'],
            amount: _orNull(d['amount']),
            date: _orNull(d['date']),
            inv: ['', '', '', '', '', '', '', yn(jsTruthy(d['reinvested']))],
          ),
        );
      }
    }
  }
  {
    final sp0 = col('split_id');
    void splitRow(
      String type,
      Map<String, Object?> cols,
      List<Object?> sp,
      Map? walletEntry,
    ) {
      final row = List<Object?>.filled(w, '');
      row[0] = type;
      row[1] = _orNull(cols['name']);
      row[2] = _orNull(cols['amount']);
      row[6] = _orNull(cols['date']);
      row[7] = _orNull(cols['category']);
      row[8] = _orNull(cols['note']);
      for (var k = 0; k < sp.length; k++) {
        row[sp0 + k] = sp[k];
      }
      if (walletEntry != null) withWallet(row, walletEntry);
      rows.add(row);
    }

    final sp = _map(state['split']);
    final out = _list(sp['out']).whereType<Map>();
    final inn = _list(sp['in']).whereType<Map>();
    for (final rec in out) {
      for (final p in _list(rec['people']).whereType<Map>()) {
        splitRow(
          'split-out',
          {
            'name': p['name'],
            'amount': p['amount'],
            'date': rec['date'],
            'category': _or(rec['note']),
            'note': rec['title'],
          },
          [
            '${jsString(rec['id'])}|${jsString(p['id'])}', rec['kind'], //
            rec['title'], p['status'], _or(rec['dueDate']),
            _or(p['settledDate']), 'out',
          ],
          null,
        );
        for (final r in _list(p['repayments']).whereType<Map>()) {
          splitRow(
            'split-repay',
            {'amount': r['amount'], 'date': r['date']},
            [p['id'], '', '', '', '', '', 'out'],
            jsTruthy(r['walletId']) ? r : null,
          );
        }
      }
    }
    for (final rec in inn) {
      splitRow(
        'split-in',
        {
          'name': rec['from'],
          'amount': rec['amount'],
          'date': rec['date'],
          'category': _or(rec['note']),
          'note': rec['title'],
        },
        [
          rec['id'], '', rec['title'], rec['status'], _or(rec['dueDate']), //
          _or(rec['settledDate']), 'in',
        ],
        null,
      );
    }
    final payRows = c.coerceSplitPayRows(sp['payTo']);
    for (var i = 0; i < payRows.length; i++) {
      rows.add(
        withWallet(
          blank([
            'setting',
            'splitPayTo${i + 1}',
            '${payRows[i]['label']}|${payRows[i]['value']}',
          ]),
          payRows[i],
        ),
      );
    }
    rows.add(
      blank(['setting', 'splitPayToEnabled', yn(jsTruthy(sp['payToEnabled']))]),
    );
    if (jsTruthy(sp['me'])) rows.add(blank(['setting', 'splitMe', sp['me']]));
    if (jsTruthy(sp['relayOff'])) {
      rows.add(blank(['setting', 'splitRelayOff', 'Y']));
    }
    if (jsTruthy(sp['relayNotifyOff'])) {
      rows.add(blank(['setting', 'splitRelayNotifyOff', 'Y']));
    }
    for (final rs in _list(sp['recurring'])) {
      rows.add(blank(['setting', 'splitRecurring', jsStringify(rs)]));
    }
    for (final rec in out) {
      final notes = <String, dynamic>{};
      for (final p in _list(rec['people']).whereType<Map>()) {
        if (jsTruthy(p['note'])) notes[jsString(p['id'])] = p['note'];
      }
      if (jsTruthy(rec['total']) ||
          jsTruthy(rec['expenseId']) ||
          notes.isNotEmpty) {
        rows.add(
          blank([
            'setting',
            'splitMeta',
            jsStringify({
              'id': rec['id'],
              if (rec.containsKey('total')) 'total': rec['total'],
              'expenseId': _or(rec['expenseId']),
              'notes': notes,
              'onlyMine': ?coerceOnlyMine(rec['onlyMine']),
            }),
          ]),
        );
      }
    }
    for (final rec in inn) {
      if (jsTruthy(rec['expenseId'])) {
        rows.add(
          blank([
            'setting',
            'splitMeta',
            jsStringify({
              'in': true,
              'id': rec['id'],
              'expenseId': rec['expenseId'],
            }),
          ]),
        );
      }
    }
  }
  for (final wl in wallets.whereType<Map>()) {
    final apps = _list(wl['apps']);
    final row = blank([
      'wallet', wl['name'], wl['opening'], '', '', '', wl['openingDate'], //
      jsTruthy(wl['archived']) ? 'archived' : '',
      apps.isNotEmpty ? _or(apps.first) : '', '', '', '', '', '', '',
      wl['type'],
    ]);
    row[iw] = wl['id'];
    rows.add(row);
  }
  for (final wl in wallets.whereType<Map>()) {
    final apps = _list(wl['apps']);
    if (jsTruthy(wl['provider']) ||
        apps.length > 1 ||
        jsTruthy(wl['alertDefault'])) {
      rows.add(
        blank([
          'setting',
          'walletLink',
          jsStringify({
            'id': wl['id'],
            'provider': _or(wl['provider']),
            'apps': wl['apps'] is List ? wl['apps'] : [],
            'alertDefault': jsTruthy(wl['alertDefault']),
          }),
        ]),
      );
    }
  }
  for (final m in _list(state['walletMoves']).whereType<Map>()) {
    final adjust = m['kind'] == 'adjust';
    final row = blank([
      adjust ? 'wallet-adjust' : 'wallet-move', '', m['amount'], '', '', '', //
      m['date'], '', _or(m['note']),
    ]);
    if (adjust) {
      row[iw] = m['to'];
    } else {
      row[iw] = _or(m['from']);
      row[iwt] = _or(m['to']);
    }
    rows.add(row);
  }
  if (jsTruthy(state['walletLast'])) {
    rows.add(blank(['setting', 'walletLast', state['walletLast']]));
  }
  rows.add(
    blank([
      'setting',
      'extraMonthly',
      jsTruthy(state['extraMonthly']) ? state['extraMonthly'] : 0,
    ]),
  );
  final strategy = state['payoffStrategy'];
  if (jsTruthy(strategy) && strategy != 'avalanche') {
    rows.add(blank(['setting', 'payoffStrategy', strategy]));
  }
  final ks = state['kiraStats'];
  if (ks is Map &&
      (jsTruthy(ks['voiceLogged']) ||
          jsTruthy(ks['receiptsRead']) ||
          jsTruthy(ks['splitsMatched']) ||
          jsTruthy(ks['day12Dismissed']))) {
    double n0(Object? v) {
      final n = jsNumber(v);
      return n.isNaN ? 0 : n;
    }

    rows.add(
      blank([
        'setting',
        'kiraStats',
        jsStringify({
          'voiceLogged': n0(ks['voiceLogged']),
          'receiptsRead': n0(ks['receiptsRead']),
          'splitsMatched': n0(ks['splitsMatched']),
          'day12Dismissed': jsTruthy(ks['day12Dismissed']),
        }),
      ]),
    );
  }
  void setting(String key, Object? value) =>
      rows.add(blank(['setting', key, value]));
  {
    final sh = jsTruthy(state['shariah'])
        ? _map(state['shariah'])
        : Coercer.emptyShariah();
    setting('shariahEnabled', yn(jsTruthy(sh['enabled'])));
    setting('zakatEnabled', yn(jsTruthy(sh['zakatEnabled'])));
    setting('zakatNisabBasis', sh['nisabBasis']);
    for (final k in const [
      ['zakatGoldPrice', 'goldPrice'],
      ['zakatSilverPrice', 'silverPrice'],
      ['zakatCustomNisab', 'customNisab'],
      ['zakatOtherAssets', 'otherAssets'],
      ['zakatDeductibles', 'deductibles'],
    ]) {
      setting(k[0], jsTruthy(sh[k[1]]) ? sh[k[1]] : 0);
    }
    setting('zakatIncludeSavings', yn(jsTruthy(sh['includeSavings'])));
    setting('zakatHaulStart', _or(sh['haulStart']));
    for (final h in _list(sh['history']).whereType<Map>()) {
      rows.add(
        blank(['zakat-payment', '', h['amount'], '', '', '', h['date']]),
      );
    }
  }
  {
    final tx = c.coerceTax(state['tax']);
    setting('taxEnabled', yn(tx['enabled'] as bool));
    setting('taxSpouse', yn(tx['spouse'] as bool));
    setting('taxChildren', tx['children']);
    setting('taxChildrenPre', tx['childrenPre']);
    setting('taxChildrenTertiary', tx['childrenTertiary']);
    setting('taxDisabledChildren', tx['disabledChildren']);
    setting('taxDisabledSelf', yn(tx['disabledSelf'] as bool));
    setting('taxDisabledSpouse', yn(tx['disabledSpouse'] as bool));
    final figures = tx['figures'] as Map;
    for (final y in jsKeys(figures)) {
      final f = figures[y] as Map;
      if (jsTruthy(f['pcb'])) setting('taxPcb$y', f['pcb']);
      if (jsTruthy(f['epf'])) setting('taxEpf$y', f['epf']);
      if (jsTruthy(f['income'])) setting('taxIncome$y', f['income']);
    }
    for (final cl in (tx['claims'] as List).cast<Map>()) {
      rows.add(
        blank([
          'tax-claim',
          jsTruthy(cl['sub']) ? '${cl['relief']}:${cl['sub']}' : cl['relief'],
          cl['amount'], '', '', '', cl['date'], cl['entryId'], cl['note'], //
        ]),
      );
    }
    if (jsTruthy(tx['year'])) setting('taxYear', tx['year']);
    if (jsTruthy(tx['pack'])) setting('taxPack', tx['pack']);
    if (tx['rules'] != null) setting('taxRules', jsStringify(tx['rules']));
    if ((tx['skipped'] as List).isNotEmpty) {
      setting('taxSkipped', jsStringify(tx['skipped']));
    }
    if ((tx['aiMatch'] as Map).isNotEmpty) {
      setting('taxAiMatch', jsStringify(tx['aiMatch']));
    }
  }
  {
    final pl = c.coerceInvestPlan(state['investPlan']);
    setting('investPlanEnabled', yn(pl['enabled'] as bool));
    setting('investPlanCurrentAge', pl['currentAge']);
    setting('investPlanRetireAge', pl['retireAge']);
    setting('investPlanRealReturn', pl['realReturn']);
    setting('investPlanTargetMonthly', pl['targetMonthly']);
    setting('investPlanTargetPot', pl['targetPot']);
    setting('investPlanMonthlyContribution', pl['monthlyContribution']);
    setting('investPlanIncludeSavings', yn(pl['includeSavings'] as bool));
  }
  for (final n in _list(state['ownAccounts'])) {
    setting('ownAccount', n);
  }
  setting('aiEnabled', state['aiEnabled'] == false ? 'N' : 'Y');
  final vl = state['voiceLearn'];
  if (vl is Map && vl.isNotEmpty) setting('voiceLearn', jsStringify(vl));
  final hl = state['homeLayout'];
  if (hl is Map && hl['cards'] is List) setting('homeLayout', jsStringify(hl));
  final cur = state['currency'];
  if (jsTruthy(cur) && cur != 'MYR') setting('currency', cur);
  final ms = state['milestones'];
  if (ms is Map && ms.isNotEmpty) setting('milestones', jsStringify(ms));
  final kp = state['kiraPet'];
  if (kp is Map && kp.isNotEmpty) setting('kiraPet', jsStringify(kp));
  setting('streak', jsStringify(coerceStreak(state['streak'])));
  for (final p in _list(state['budgetPools']).whereType<Map>()) {
    final limits = jsStringify(
      jsTruthy(p['monthlyLimits']) ? p['monthlyLimits'] : {},
    );
    rows.add(
      withLinks(
        blank([
          'budget-pool', p['name'], p['limit'], '', '', '', '', '', '', '', //
          '', '', '', '', '', '', '', '', '', '', '', '',
          _or(p['color']), yn(jsTruthy(p['active'])),
          yn(jsTruthy(p['rollover'])), limits == '{}' ? '' : limits,
          _or(p['system']),
        ]),
        {'id': p['id']},
      ),
    );
  }
  final mins = _map(state['monthlyMinSums']);
  for (final month in jsKeys(mins)) {
    if (!isIsoMonth(month)) continue;
    final v = jsNumber(mins[month]);
    if (!v.isFinite || v < 0) continue;
    rows.add(blank(['monthly-minsum', month, v]));
  }
  return '${rows.map((r) => r.map(csvEscape).join(',')).join('\n')}\n';
}

/// islamicMonthsLeft (script.js).
num islamicMonthsLeft(Map d) {
  double n0(Object? v) {
    final n = jsNumber(v);
    return n.isNaN ? 0 : n;
  }

  final per = n0(d['principal']) / n0(d['tenureMonths']);
  if (!per.isFinite || per <= 0) return 0;
  return max(0.0, (n0(d['balance']) / per).ceilToDouble());
}

/// parseCSV: quoted fields, "" escapes, \r dropped, blank lines skipped.
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i += 2;
          continue;
        }
        inQuotes = false;
        i++;
        continue;
      }
      field.write(ch);
      i++;
      continue;
    }
    if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      row.add(field.toString());
      field.clear();
    } else if (ch == '\n') {
      row.add(field.toString());
      field.clear();
      rows.add(row);
      row = <String>[];
    } else if (ch != '\r') {
      field.write(ch);
    }
    i++;
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows
      .where((r) => r.isNotEmpty && !(r.length == 1 && r[0] == ''))
      .toList();
}

class CsvImport {
  CsvImport(this.state, {required this.legacyCards});

  /// The new vault. Import replaces everything; the caller keeps this
  /// device's own fields (Pro, ids, usage counters) as importCsvFile does.
  final Json state;

  /// The file predates the card columns but has spends and a card-type
  /// debt: its card spends count as cash, and the person is told so.
  final bool legacyCards;
}

class CsvFormatError implements Exception {
  CsvFormatError(this.message);
  final String message;
  @override
  String toString() => message;
}

const _zakatKeys = {
  'shariahenabled', 'zakatenabled', 'zakatnisabbasis', 'zakatgoldprice', //
  'zakatsilverprice', 'zakatcustomnisab', 'zakatotherassets',
  'zakatdeductibles', 'zakatincludesavings', 'zakathaulstart',
};
const _investPlanKeys = {
  'investplanenabled', 'investplancurrentage', 'investplanretireage', //
  'investplanrealreturn', 'investplantargetmonthly', 'investplantargetpot',
  'investplanmonthlycontribution', 'investplanincludesavings',
};
const _splitKeys = {
  'splitpayto1', 'splitpayto2', 'splitpayto3', 'splitpayto4', //
  'splitpaytoenabled', 'splitme', 'splitrelayoff', 'splitrelaynotifyoff',
  'splitrecurring',
};

/// parseDay (script.js): 1–31 or null.
int? parseDay(Object? raw) {
  final n = jsNumber(raw);
  if (!n.isFinite) return null;
  final d = jsRound(n);
  if (d < 1 || d > 31) return null;
  return d.toInt();
}

Object? _jsonOrNull(String raw) {
  try {
    return jsonDecode(raw);
  } catch (_) {
    return null;
  }
}

/// fromCSV(): a whole vault from a file this app, the web app or an older
/// version wrote. Throws [CsvFormatError] when it isn't a Duitful CSV.
CsvImport fromCsv(String text, {Coercer? coercer}) {
  final c = coercer ?? Coercer(now: DateTime.now());
  // A file saved again from Excel ("CSV UTF-8") starts with a byte order
  // mark, which the web read as part of the first header and so refused
  // with "missing 'type' column".
  final rows = parseCsv(text.startsWith('\uFEFF') ? text.substring(1) : text);
  if (rows.isEmpty) throw CsvFormatError('Empty CSV');
  final header = rows[0].map((h) => h.trim().toLowerCase()).toList();
  int idx(String n) => header.indexOf(n);
  final iType = idx('type'), iName = idx('name'), iAmount = idx('amount');
  final iBal = idx('balance'), iApr = idx('apr'), iMin = idx('minpayment');
  final iDate = idx('date'), iCat = idx('category'), iNote = idx('note');
  final iDebtName = idx('debtname'), iTarget = idx('target');
  final iCurrent = idx('current'), iMonth = idx('month'), iDay = idx('day');
  final iDueDay = idx('dueday'), iKind = idx('kind');
  final iMonthsLeft = idx('monthsleft'), iContract = idx('contract');
  final iPrincipal = idx('principal'), iTotalProfit = idx('total_profit');
  final iTenureMonths = idx('tenure_months'), iTermMonths = idx('term_months');
  final iBrand = idx('brand'), iBrandColor = idx('brand_color');
  final iFxCode = idx('fx_code'), iFxAmount = idx('fx_amount');
  final iFxRate = idx('fx_rate'), iFxBase = idx('fx_base');
  final iFxFetchedAt = idx('fx_fetched_at');
  final iPoolColor = idx('pool_color'), iPoolActive = idx('pool_active');
  final iPoolRollover = idx('pool_rollover');
  final iPoolMonthlyLimits = idx('pool_monthly_limits');
  final iPoolSystem = idx('pool_system');
  final iBudgetPoolId = idx('budget_pool_id');
  final iBudgetPoolName = idx('budget_pool_name');
  final iRepeatNext = idx('repeat_next');
  final iInvKind = idx('inv_kind'), iInvAccount = idx('inv_account');
  final iInvUnits = idx('inv_units'), iInvUnitPrice = idx('inv_unit_price');
  final iInvCostBasis = idx('inv_cost_basis');
  final iInvZakatable = idx('inv_zakatable');
  final iInvExpectedReturn = idx('inv_expected_return');
  final iInvReinvested = idx('inv_reinvested');
  final iSplitId = idx('split_id'), iSplitKind = idx('split_kind');
  final iSplitTitle = idx('split_title'), iSplitStatus = idx('split_status');
  final iSplitDue = idx('split_due_date');
  final iSplitSettled = idx('split_settled_date');
  final iWalletId = idx('wallet_id'), iWalletTo = idx('wallet_to');
  final iEntryId = idx('entry_id'), iCardDebtId = idx('card_debt_id');
  final iCardDebt = idx('card_debt'), iDebtId = idx('debt_id');
  final iSavingId = idx('saving_id'), iSource = idx('source');
  final iExtraEffect = idx('extra_effect'), iLockInPct = idx('lock_in_pct');
  final iPaidDate = idx('paid_date'), iPlannedAmount = idx('planned_amount');
  if (iType == -1) throw CsvFormatError("CSV missing 'type' column");

  // row[i]: undefined past the end or for a missing column.
  String? at(List<String> row, int i) =>
      i >= 0 && i < row.length ? row[i] : null;
  String trimmed(List<String> row, int i) => (at(row, i) ?? '').trim();
  double numAt(List<String> row, int i) =>
      i >= 0 ? jsNumber(at(row, i)) : double.nan;

  final idsTaken = <String, Set<String>>{
    for (final k in const [
      'income', 'expenses', 'debts', 'daily', 'savings', 'pools', //
      'investments',
    ])
      k: <String>{},
  };
  final idPattern = RegExp(r'^[A-Za-z0-9_.:-]+$');
  String rowId(List<String> row, String list) {
    final raw = trimmed(row, iEntryId);
    if (raw.isNotEmpty &&
        raw.length <= 80 &&
        idPattern.hasMatch(raw) &&
        !idsTaken[list]!.contains(raw)) {
      idsTaken[list]!.add(raw);
      return raw;
    }
    final fresh = c.newId();
    idsTaken[list]!.add(fresh);
    return fresh;
  }

  Json withSource(Json e, List<String> row) {
    if (trimmed(row, iSource) == 'statement') e['source'] = 'statement';
    return e;
  }

  Json withWallet(Json e, List<String> row) {
    final id = trimmed(row, iWalletId);
    if (id.isNotEmpty) e['walletId'] = id;
    return e;
  }

  Map<String, String>? readPoolTag(List<String> row) {
    if (iBudgetPoolId < 0 || iBudgetPoolName < 0) return null;
    final id = trimmed(row, iBudgetPoolId);
    final name = trimmed(row, iBudgetPoolName);
    if (id.isEmpty || name.isEmpty) return null;
    return {'id': id, 'name': name};
  }

  void tagPool(Json e, List<String> row) {
    final tag = readPoolTag(row);
    if (tag != null) {
      e['budgetPoolId'] = tag['id'];
      e['budgetPoolName'] = tag['name'];
    }
  }

  Json? readFx(List<String> row) {
    if (iFxCode < 0 || iFxAmount < 0 || iFxRate < 0 || iFxBase < 0) {
      return null;
    }
    final code = trimmed(row, iFxCode).toUpperCase();
    final amount = jsNumber(at(row, iFxAmount));
    final rate = jsNumber(at(row, iFxRate));
    final base = trimmed(row, iFxBase).toUpperCase();
    final fetched = trimmed(row, iFxFetchedAt);
    if (code.isEmpty || base.isEmpty || !amount.isFinite || !rate.isFinite) {
      return null;
    }
    return {
      'code': code,
      'amount': amount,
      'rate': rate,
      'base': base,
      'fetched_at': fetched.isEmpty ? null : fetched,
    };
  }

  void withFx(Json e, List<String> row) {
    final fx = readFx(row);
    if (fx != null) e['fx'] = fx;
  }

  Json readDebtBrand(List<String> row, String name) {
    final out = <String, dynamic>{};
    final raw = trimmed(row, iBrand).toLowerCase();
    final id = brandById(raw) != null ? raw : brandGuess(name);
    if (id.isNotEmpty) out['brand'] = id;
    final color = trimmed(row, iBrandColor);
    if (RegExp(r'^#[0-9a-f]{6}$', caseSensitive: false).hasMatch(color)) {
      out['color'] = color;
    }
    return out;
  }

  String dateOrToday(List<String> row) {
    final raw = trimmed(row, iDate);
    return isIsoDay(raw) ? raw : c.today;
  }

  final next = emptyStateJson();
  List<Json> listOf(String k) => (next[k] as List).cast<Json>();
  final shariah = next['shariah'] as Json;
  final tax = next['tax'] as Json;
  final investPlan = next['investPlan'] as Json;
  final split = next['split'] as Json;

  final dailyLinks = <Map<String, dynamic>>[];
  final splitMetaRows = <Map>[];
  final walletRows = <Json>[];
  final walletMoveRows = <Json>[];
  var walletLastRow = '';
  final walletLinkRows = <String, Map>{};
  final splitOutById = <String, Json>{};
  final splitRepayById = <String, List<Json>>{};
  final splitPayLines = <Json>[];
  var splitPayEnabled = false;
  var splitMe = '';
  var splitRelayOff = false;
  var splitRelayNotifyOff = false;
  final splitRecurringRows = <Object?>[];

  for (var r = 1; r < rows.length; r++) {
    final row = rows[r];
    final type = trimmed(row, iType).toLowerCase();
    final name = trimmed(row, iName);
    if (type.isEmpty) continue;
    final lname = name.toLowerCase();

    final amount = numAt(row, iAmount);
    final balance = numAt(row, iBal);
    final apr = numAt(row, iApr);
    final minPayment = numAt(row, iMin);
    final rowMonth = trimmed(row, iMonth);
    final monthOrNow = isIsoMonth(rowMonth) ? rowMonth : c.thisMonth;
    final rowDay = iDay >= 0 ? parseDay(at(row, iDay)) : null;
    bool repeatNext() =>
        iRepeatNext < 0 || trimmed(row, iRepeatNext).toUpperCase() != 'N';

    if (type == 'income' && name.isNotEmpty && amount.isFinite) {
      final e = <String, dynamic>{
        'id': rowId(row, 'income'),
        'name': name,
        'amount': amount,
        'month': monthOrNow,
        'day': rowDay,
        'repeatNext': repeatNext(),
      };
      withFx(e, row);
      tagPool(e, row);
      final cat = trimmed(row, iCat), note = trimmed(row, iNote);
      final sp = trimmed(row, iSplitId);
      if (cat.isNotEmpty) e['category'] = cat;
      if (note.isNotEmpty) e['note'] = note;
      if (sp.isNotEmpty) e['splitPersonId'] = sp;
      listOf('income').add(withSource(withWallet(e, row), row));
    } else if (type == 'expense' && name.isNotEmpty && amount.isFinite) {
      final e = <String, dynamic>{
        'id': rowId(row, 'expenses'),
        'name': name,
        'amount': amount,
        'month': monthOrNow,
        'day': rowDay,
        'repeatNext': repeatNext(),
      };
      withFx(e, row);
      tagPool(e, row);
      final rsId = trimmed(row, iSplitId);
      if (rsId.isNotEmpty) e['splitRecurringId'] = rsId;
      final pDate = trimmed(row, iPaidDate);
      if (isIsoDay(pDate)) e['paidDate'] = pDate;
      final pRaw = at(row, iPlannedAmount);
      final pAmt = iPlannedAmount >= 0 && pRaw != ''
          ? jsNumber(pRaw)
          : double.nan;
      if (pAmt.isFinite && pAmt >= 0) e['plannedAmount'] = pAmt;
      listOf('expenses').add(withSource(withWallet(e, row), row));
    } else if (type == 'debt' && name.isNotEmpty) {
      final rowDueDay = iDueDay >= 0 ? parseDay(at(row, iDueDay)) : null;
      final dueDay = rowDueDay ?? rowDay;
      final rowKind = trimmed(row, iKind).toLowerCase();
      final rowMonthsLeft = numAt(row, iMonthsLeft);
      final rowExtraEff = trimmed(row, iExtraEffect).toLowerCase();
      final rowLockPen = numAt(row, iLockInPct);
      final extra = <String, dynamic>{
        if (debtExtraEffects.contains(rowExtraEff)) 'extraEffect': rowExtraEff,
        if (rowLockPen.isFinite && rowLockPen > 0)
          'lockInPenaltyPct': min(
            20.0,
            double.parse(rowLockPen.toStringAsFixed(2)),
          ),
      };
      double or0(double v) => v.isFinite ? v : 0;
      if (rowKind == 'islamic') {
        final tenure = jsRound(numAt(row, iTenureMonths));
        listOf('debts').add(
          coerceDebt({
            'id': rowId(row, 'debts'),
            'name': name,
            'balance': or0(balance),
            'apr': 0,
            'minPayment': or0(minPayment),
            'dueDay': dueDay,
            'kind': 'islamic',
            'contract': iContract >= 0
                ? trimmed(row, iContract).toLowerCase()
                : 'murabahah',
            'principal': or0(numAt(row, iPrincipal)),
            'totalProfit': or0(numAt(row, iTotalProfit)),
            'tenureMonths': tenure.isFinite ? tenure : 0,
            ...extra,
          }),
        );
      } else if (rowKind == 'installment') {
        final inst = or0(minPayment);
        final months = rowMonthsLeft.isFinite && rowMonthsLeft > 0
            ? jsRound(rowMonthsLeft)
            : (inst > 0 && balance.isFinite
                  ? max(1.0, (balance / inst).ceilToDouble())
                  : 1.0);
        final rowTerm = jsRound(numAt(row, iTermMonths));
        listOf('debts').add(
          coerceDebt({
            'id': rowId(row, 'debts'),
            'name': name,
            'balance': balance.isFinite
                ? balance
                : double.parse((inst * months).toStringAsFixed(2)),
            'apr': 0,
            'minPayment': inst,
            'dueDay': dueDay,
            'kind': 'installment',
            'installment': inst,
            'monthsLeft': months,
            if (rowTerm.isFinite && rowTerm >= months) 'termMonths': rowTerm,
            ...readDebtBrand(row, name),
            ...extra,
          }),
        );
      } else {
        listOf('debts').add(
          coerceDebt({
            'id': rowId(row, 'debts'),
            'name': name,
            'balance': or0(balance),
            'apr': or0(apr),
            'minPayment': or0(minPayment),
            'dueDay': dueDay,
            'kind': 'standard',
            ...extra,
          }),
        );
      }
    } else if (type == 'daily') {
      if (!amount.isFinite) continue;
      c.newId(); // the web makes an id here and replaces it below
      final cat = trimmed(row, iCat);
      final e = <String, dynamic>{
        'id': rowId(row, 'daily'),
        'createdAt': c.nowMs,
        'kind': 'expense',
        'date': dateOrToday(row),
        'amount': amount,
        'category': cat.isEmpty ? 'Others' : cat,
        'note': trimmed(row, iNote),
      };
      withFx(e, row);
      tagPool(e, row);
      final cardId = trimmed(row, iCardDebtId);
      final cardName = trimmed(row, iCardDebt);
      if (cardId.isNotEmpty || cardName.isNotEmpty) {
        dailyLinks.add({
          'entry': e,
          'card': true,
          'id': cardId,
          'name': cardName,
        });
      }
      listOf('dailyExpenses').add(withSource(withWallet(e, row), row));
    } else if (type == 'daily-debt') {
      if (!amount.isFinite) continue;
      final debtName = trimmed(row, iDebtName);
      final e = <String, dynamic>{
        'id': rowId(row, 'daily'),
        'createdAt': c.nowMs,
        'kind': 'debt',
        'date': dateOrToday(row),
        'amount': amount,
        'debtId': null,
        'debtName': debtName,
        'note': trimmed(row, iNote),
      };
      dailyLinks.add({
        'entry': e,
        'debt': true,
        'id': trimmed(row, iDebtId),
        'name': debtName,
      });
      withFx(e, row);
      tagPool(e, row);
      listOf('dailyExpenses').add(withSource(withWallet(e, row), row));
    } else if (type == 'daily-saving') {
      if (!amount.isFinite) continue;
      final e = <String, dynamic>{
        'id': rowId(row, 'daily'),
        'createdAt': c.nowMs,
        'kind': 'saving',
        'date': dateOrToday(row),
        'amount': amount,
        'savingId': null,
        'savingName': name,
        'note': trimmed(row, iNote),
      };
      dailyLinks.add({
        'entry': e,
        'saving': true,
        'id': trimmed(row, iSavingId),
        'name': name,
      });
      withFx(e, row);
      tagPool(e, row);
      listOf('dailyExpenses').add(withSource(withWallet(e, row), row));
    } else if (type == 'saving') {
      final target = numAt(row, iTarget);
      final current = numAt(row, iCurrent);
      if (name.isEmpty) continue;
      if (!target.isFinite || target <= 0) continue;
      listOf('savings').add({
        'id': rowId(row, 'savings'),
        'createdAt': c.nowMs,
        'name': name,
        'target': target,
        'current': current.isFinite ? max(0.0, current) : 0,
      });
    } else if (type == 'investment' && name.isNotEmpty) {
      double n0(int i) {
        final n = jsNumber(trimmed(row, i));
        return n.isNaN ? 0 : n;
      }

      final zak = trimmed(row, iInvZakatable).toUpperCase();
      final kind = trimmed(row, iInvKind);
      final account = trimmed(row, iInvAccount);
      listOf('investments').add(
        c.coerceInvestment({
          'id': rowId(row, 'investments'),
          'name': name,
          'kind': kind.isEmpty ? 'balance' : kind,
          'account': account.isEmpty ? 'Other' : account,
          'balance': balance.isFinite ? balance : 0,
          'units': n0(iInvUnits),
          'unitPrice': n0(iInvUnitPrice),
          'costBasis': n0(iInvCostBasis),
          'zakatable': zak == 'Y' ? true : (zak == 'N' ? false : null),
          'expectedReturn': n0(iInvExpectedReturn),
        }),
      );
    } else if (type == 'valuation' ||
        type == 'inv-flow' ||
        type == 'inv-dividend') {
      Json? h;
      if (lname.isNotEmpty) {
        for (final x in listOf('investments')) {
          if (jsString(_or(x['name'])).toLowerCase() == lname) {
            h = x;
            break;
          }
        }
      }
      final date = trimmed(row, iDate);
      if (h == null || !amount.isFinite || !isIsoDay(date)) continue;
      if (type == 'valuation') {
        final vals = h['valuations'] as List;
        final existing = vals.cast<Map>().where((v) => v['date'] == date);
        if (existing.isNotEmpty) {
          existing.first['value'] = amount;
        } else {
          vals.add({'date': date, 'value': amount});
        }
      } else if (type == 'inv-flow') {
        (h['flows'] as List).add({'date': date, 'amount': amount});
      } else {
        final reinvested =
            iInvReinvested >= 0 &&
            trimmed(row, iInvReinvested).toUpperCase() == 'Y';
        (h['dividends'] as List).add({
          'date': date,
          'amount': amount,
          'reinvested': reinvested,
        });
      }
    } else if (type == 'wallet' && name.isNotEmpty) {
      final id = trimmed(row, iWalletId);
      walletRows.add({
        'id': id.isEmpty ? c.newId() : id,
        'name': name,
        'type': iKind >= 0 ? trimmed(row, iKind).toLowerCase() : 'cash',
        'app': trimmed(row, iNote),
        'opening': amount.isFinite ? amount : 0,
        'openingDate': trimmed(row, iDate),
        'archived': iCat >= 0 && trimmed(row, iCat).toLowerCase() == 'archived',
      });
    } else if (type == 'wallet-move' || type == 'wallet-adjust') {
      final adj = type == 'wallet-adjust';
      walletMoveRows.add({
        'kind': adj ? 'adjust' : 'move',
        'amount': amount,
        'date': trimmed(row, iDate),
        'note': trimmed(row, iNote),
        'from': adj ? '' : trimmed(row, iWalletId),
        'to': adj ? trimmed(row, iWalletId) : trimmed(row, iWalletTo),
      });
    } else if (type == 'setting' && lname == 'walletlink') {
      final j = _jsonOrNull(at(row, iAmount) ?? '');
      if (j is Map && j['id'] is String) walletLinkRows[j['id'] as String] = j;
    } else if (type == 'setting' && lname == 'walletlast') {
      walletLastRow = trimmed(row, iAmount);
    } else if (type == 'setting' && lname == 'aienabled') {
      next['aiEnabled'] = trimmed(row, iAmount).toUpperCase() != 'N';
    } else if (type == 'setting' && lname == 'voicelearn') {
      final j = _jsonOrNull(at(row, iAmount) ?? '');
      if (j != null || (at(row, iAmount) ?? '').trim() == 'null') {
        next['voiceLearn'] = coerceVoiceLearn(j);
      }
    } else if (type == 'setting' && lname == 'homelayout') {
      next['homeLayout'] = coerceHomeLayout(
        _jsonOrNull(at(row, iAmount) ?? ''),
      );
    } else if (type == 'setting' && lname == 'ownaccount') {
      next['ownAccounts'] = coerceOwnAccounts([
        ...(next['ownAccounts'] as List),
        at(row, iAmount) ?? '',
      ]);
    } else if (type == 'setting' &&
        const {
          'currency', 'milestones', 'streak', 'splitmeta', 'taxyear', //
          'taxpack', 'taxrules', 'taxskipped', 'taxaimatch', 'kirapet',
        }.contains(lname)) {
      final raw = trimmed(row, iAmount);
      Object? json() => _jsonOrNull(raw);
      switch (lname) {
        case 'currency':
          if (RegExp(r'^[A-Za-z]{3}$').hasMatch(raw)) {
            next['currency'] = raw.toUpperCase();
          }
        case 'milestones':
          final j = json();
          if (j is Map) {
            next['milestones'] = <String, dynamic>{
              for (final k in jsKeys(j))
                if (j[k] is String) k: j[k],
            };
          }
        case 'kirapet':
          final j = json();
          if (j is Map) next['kiraPet'] = KiraPet.fromJson(j).toJson();
        case 'streak':
          final j = json();
          if (j is Map) next['streak'] = coerceStreak(j);
        case 'splitmeta':
          final j = json();
          if (j is Map && j['id'] is String) splitMetaRows.add(j);
        case 'taxyear':
          final n = jsNumber(raw);
          tax['year'] = n.isNaN ? 0 : n;
        case 'taxpack':
          tax['pack'] = raw.trim().toUpperCase();
        case 'taxrules':
          final j = json();
          if (j is Map || j is List) tax['rules'] = j;
        case 'taxskipped':
          final j = json();
          if (j is List) tax['skipped'] = j;
        default:
          final j = json();
          if (j is Map || j is List) tax['aiMatch'] = j;
      }
    } else if (type == 'setting' &&
        RegExp(
          r'^tax(enabled|spouse|children|childrenpre|childrentertiary|disabledchildren|disabledself|disabledspouse|(pcb|epf|income)\d{4})$',
        ).hasMatch(lname)) {
      final raw = trimmed(row, iAmount);
      double n0() {
        final n = jsNumber(raw);
        return n.isNaN ? 0 : n;
      }

      final yes = raw.toUpperCase() == 'Y';
      switch (lname) {
        case 'taxenabled':
          tax['enabled'] = yes;
        case 'taxspouse':
          tax['spouse'] = yes;
        case 'taxchildren':
          tax['children'] = n0();
        case 'taxchildrenpre':
          tax['childrenPre'] = n0();
        case 'taxchildrentertiary':
          tax['childrenTertiary'] = n0();
        case 'taxdisabledchildren':
          tax['disabledChildren'] = n0();
        case 'taxdisabledself':
          tax['disabledSelf'] = yes;
        case 'taxdisabledspouse':
          tax['disabledSpouse'] = yes;
        default:
          final m = RegExp(r'^tax(pcb|epf|income)(\d{4})$').firstMatch(lname)!;
          final figures = tax['figures'] as Map<String, dynamic>;
          figures[m[2]!] = {...?(figures[m[2]!] as Map?), m[1]!: n0()};
      }
    } else if (type == 'tax-claim') {
      final parts = name.split(':');
      (tax['claims'] as List).add({
        'id': c.newId(),
        'relief': parts[0],
        'sub': parts.length > 1 ? parts[1] : '',
        'amount': amount,
        'date': trimmed(row, iDate),
        'entryId': trimmed(row, iCat),
        'note': trimmed(row, iNote),
        'receiptId': '',
      });
    } else if (type == 'setting' && lname == 'extramonthly') {
      if (amount.isFinite) next['extraMonthly'] = amount;
    } else if (type == 'setting' && lname == 'payoffstrategy') {
      next['payoffStrategy'] = normalizePayoffStrategy(
        trimmed(row, iAmount).toLowerCase(),
      );
    } else if (type == 'setting' && lname == 'kirastats') {
      final ks = _jsonOrNull(trimmed(row, iAmount));
      if (ks is Map) {
        int count(Object? v) {
          final n = jsNumber(v);
          return max(0, jsRound(n.isNaN ? 0 : n).toInt());
        }

        next['kiraStats'] = {
          'voiceLogged': count(ks['voiceLogged']),
          'receiptsRead': count(ks['receiptsRead']),
          'splitsMatched': count(ks['splitsMatched']),
          'day12Dismissed': jsTruthy(ks['day12Dismissed']),
        };
      }
    } else if (type == 'setting' && _zakatKeys.contains(lname)) {
      final raw = trimmed(row, iAmount);
      final yes = raw.toUpperCase() == 'Y';
      double n0() {
        final n = jsNumber(raw);
        return n.isNaN ? 0 : n;
      }

      switch (lname) {
        case 'shariahenabled':
          shariah['enabled'] = yes;
        case 'zakatenabled':
          shariah['zakatEnabled'] = yes;
        case 'zakatnisabbasis':
          shariah['nisabBasis'] = raw;
        case 'zakatgoldprice':
          shariah['goldPrice'] = n0();
        case 'zakatsilverprice':
          shariah['silverPrice'] = n0();
        case 'zakatcustomnisab':
          shariah['customNisab'] = n0();
        case 'zakatotherassets':
          shariah['otherAssets'] = n0();
        case 'zakatdeductibles':
          shariah['deductibles'] = n0();
        case 'zakatincludesavings':
          shariah['includeSavings'] = yes;
        case 'zakathaulstart':
          shariah['haulStart'] = raw;
      }
    } else if (type == 'setting' && _investPlanKeys.contains(lname)) {
      final raw = trimmed(row, iAmount);
      const keys = {
        'investplancurrentage': 'currentAge',
        'investplanretireage': 'retireAge',
        'investplanrealreturn': 'realReturn',
        'investplantargetmonthly': 'targetMonthly',
        'investplantargetpot': 'targetPot',
        'investplanmonthlycontribution': 'monthlyContribution',
      };
      if (lname == 'investplanenabled') {
        investPlan['enabled'] = raw.toUpperCase() == 'Y';
      } else if (lname == 'investplanincludesavings') {
        investPlan['includeSavings'] = raw.toUpperCase() == 'Y';
      } else {
        investPlan[keys[lname]!] = raw;
      }
    } else if (type == 'setting' && _splitKeys.contains(lname)) {
      final raw = trimmed(row, iAmount);
      if (lname == 'splitpaytoenabled') {
        splitPayEnabled = raw.toUpperCase() == 'Y';
      } else if (lname == 'splitme') {
        splitMe = raw;
      } else if (lname == 'splitrelayoff') {
        splitRelayOff = raw.toUpperCase() == 'Y';
      } else if (lname == 'splitrelaynotifyoff') {
        splitRelayNotifyOff = raw.toUpperCase() == 'Y';
      } else if (lname == 'splitrecurring') {
        final j = _jsonOrNull(raw);
        if (j != null || raw == 'null') splitRecurringRows.add(j);
      } else {
        // "label|value", split on the first pipe only.
        final pipe = raw.indexOf('|');
        final slot = jsNumber(lname.replaceFirst('splitpayto', ''));
        final wid = trimmed(row, iWalletId);
        splitPayLines.add({
          'slot': slot.isNaN || slot == 0 ? splitPayLines.length + 1 : slot,
          'label': pipe >= 0 ? raw.substring(0, pipe) : '',
          'value': pipe >= 0 ? raw.substring(pipe + 1) : raw,
          if (wid.isNotEmpty) 'walletId': wid,
        });
      }
    } else if (type == 'split-out' ||
        type == 'split-in' ||
        type == 'split-repay') {
      final rowDate = trimmed(row, iDate);
      final splitId = trimmed(row, iSplitId);
      if (type == 'split-repay') {
        if (splitId.isEmpty || !amount.isFinite || !isIsoDay(rowDate)) {
          continue;
        }
        final rep = <String, dynamic>{'date': rowDate, 'amount': amount};
        final wid = trimmed(row, iWalletId);
        if (wid.isNotEmpty) rep['walletId'] = wid;
        splitRepayById.putIfAbsent(splitId, () => []).add(rep);
        continue;
      }
      if (type == 'split-in') {
        if (!amount.isFinite) continue;
        final title = trimmed(row, iSplitTitle);
        final status = trimmed(row, iSplitStatus);
        (split['in'] as List).add({
          'id': splitId.isEmpty ? c.newId() : splitId,
          'from': name,
          'title': title.isEmpty ? trimmed(row, iNote) : title,
          'date': isIsoDay(rowDate) ? rowDate : c.today,
          'amount': amount,
          'note': trimmed(row, iCat),
          'dueDate': trimmed(row, iSplitDue),
          'status': status.isEmpty ? 'open' : status,
          'settledDate': trimmed(row, iSplitSettled),
        });
        continue;
      }
      if (!amount.isFinite) continue;
      final parts = splitId.split('|');
      final recordId = parts.length > 1
          ? parts[0]
          : (splitId.isEmpty ? c.newId() : splitId);
      final personId = parts.length > 1
          ? parts[1]
          : (splitId.isEmpty ? c.newId() : splitId);
      final title = trimmed(row, iSplitTitle);
      splitOutById.putIfAbsent(
        recordId,
        () => {
          'id': recordId,
          'kind': trimmed(row, iSplitKind) == 'loan' ? 'loan' : 'split',
          'title': title.isEmpty ? trimmed(row, iNote) : title,
          'date': isIsoDay(rowDate) ? rowDate : c.today,
          'note': trimmed(row, iCat),
          'dueDate': trimmed(row, iSplitDue),
          'total': 0,
          'people': <Json>[],
        },
      );
      final status = trimmed(row, iSplitStatus);
      (splitOutById[recordId]!['people'] as List).add({
        'id': personId,
        'name': name,
        'amount': amount,
        'status': status.isEmpty ? 'open' : status,
        'settledDate': trimmed(row, iSplitSettled),
        'repayments': <Json>[],
      });
    } else if (type == 'zakat-payment') {
      final date = trimmed(row, iDate);
      if (amount.isFinite && isIsoDay(date)) {
        (shariah['history'] as List).add({
          'id': c.newId(),
          'date': date,
          'amount': amount,
        });
      }
    } else if (type == 'budget-pool' && name.isNotEmpty) {
      final color = iPoolColor >= 0 ? trimmed(row, iPoolColor) : poolColors[0];
      final active =
          iPoolActive >= 0 && trimmed(row, iPoolActive).toUpperCase() == 'Y';
      final rollover =
          iPoolRollover >= 0 &&
          trimmed(row, iPoolRollover).toUpperCase() == 'Y';
      Object monthlyLimits = <String, dynamic>{};
      final rawLimits = trimmed(row, iPoolMonthlyLimits);
      if (rawLimits.isNotEmpty) {
        final parsed = _jsonOrNull(rawLimits);
        if (parsed is Map || parsed is List) monthlyLimits = parsed!;
      }
      final isSystem = trimmed(row, iPoolSystem).toLowerCase() == 'debt';
      listOf('budgetPools').add({
        'id': isSystem ? systemDebtPoolId : rowId(row, 'pools'),
        'name': isSystem ? 'Debt' : name,
        'limit': amount.isFinite ? amount : 0,
        'color': isSystem
            ? systemDebtPoolColor
            : (poolColors.contains(color) ? color : poolColors[0]),
        'active': active,
        'rollover': isSystem ? false : rollover,
        'monthlyLimits': isSystem ? <String, dynamic>{} : monthlyLimits,
        if (isSystem) 'system': 'debt',
        'createdAt': c.nowMs,
      });
    } else if (type == 'monthly-minsum' &&
        isIsoMonth(name) &&
        amount.isFinite &&
        amount >= 0) {
      (next['monthlyMinSums'] as Map)[name] = amount;
    }
  }

  // Payments and card charges find their debt / goal: id first, then name.
  final debts = listOf('debts');
  Json? byIdOrName(List<Json> list, String id, String name) {
    if (id.isNotEmpty) {
      for (final x in list) {
        if (x['id'] == id) return x;
      }
    }
    if (name.isNotEmpty) {
      final lower = name.toLowerCase();
      for (final x in list) {
        if (jsString(_or(x['name'])).toLowerCase() == lower) return x;
      }
    }
    return null;
  }

  for (final l in dailyLinks) {
    final e = l['entry'] as Json;
    final id = l['id'] as String, name = l['name'] as String;
    if (l['card'] == true) {
      final card = byIdOrName(debts, id, name);
      e['cardDebtId'] = card != null
          ? card['id']
          : (id.isNotEmpty ? id : 'card-${c.newId()}');
      e['cardDebtName'] = card != null ? card['name'] : name;
    } else if (l['debt'] == true) {
      e['debtId'] = byIdOrName(debts, id, name)?['id'];
    } else {
      e['savingId'] = byIdOrName(listOf('savings'), id, name)?['id'];
    }
  }
  final legacyCards =
      iCardDebtId < 0 &&
      debts.any(
        (d) => (jsTruthy(d['kind']) ? d['kind'] : 'standard') == 'standard',
      ) &&
      listOf('dailyExpenses').any((e) => e['kind'] == 'expense');

  // One system Debt pool.
  var pools = listOf('budgetPools');
  final debtPools = pools.where((p) => p['system'] == 'debt').toList();
  if (debtPools.length > 1) {
    final canonical = debtPools.first;
    canonical['id'] = systemDebtPoolId;
    for (final e in listOf('dailyExpenses')) {
      if (e['budgetPoolId'] == systemDebtPoolId) e['budgetPoolName'] = 'Debt';
    }
    pools = pools
        .where((p) => identical(p, canonical) || p['system'] != 'debt')
        .toList();
    next['budgetPools'] = pools;
  }
  var firstActive = false;
  for (final p in pools) {
    if (p['active'] == true && !firstActive) {
      firstActive = true;
    } else if (p['active'] == true) {
      p['active'] = false;
    }
  }
  final poolByName = <String, Json>{
    for (final p in pools)
      (p['name'] is String ? (p['name'] as String).toLowerCase() : ''): p,
  };
  void relink(Json e) {
    final n = e['budgetPoolName'];
    if (!jsTruthy(n)) return;
    final pool = poolByName[jsString(n).toLowerCase()];
    if (pool != null) e['budgetPoolId'] = pool['id'];
  }

  listOf('dailyExpenses').forEach(relink);
  listOf('expenses').forEach(relink);

  next['shariah'] = c.coerceShariah(shariah);
  next['investments'] = [
    for (final h in listOf('investments')) c.coerceInvestment(h),
  ];
  next['investPlan'] = c.coerceInvestPlan(investPlan);

  final coercedTax = c.coerceTax(tax);
  coercedTax['deltaSince'] = c.nowMs + 1;
  {
    final taken = <Object?>{};
    final daily = listOf('dailyExpenses');
    bool isSpend(Json e) =>
        (jsTruthy(e['kind']) ? e['kind'] : 'expense') == 'expense';
    for (final cl in (coercedTax['claims'] as List).cast<Json>()) {
      Json? hit;
      if (jsTruthy(cl['entryId'])) {
        for (final e in daily) {
          if (e['id'] == cl['entryId'] &&
              isSpend(e) &&
              !taken.contains(e['id'])) {
            hit = e;
            break;
          }
        }
      }
      if (hit == null) {
        for (final e in daily) {
          if (isSpend(e) &&
              !taken.contains(e['id']) &&
              e['date'] == cl['date'] &&
              (jsNumber(e['amount']) - (cl['amount'] as num)).abs() < 0.005) {
            hit = e;
            break;
          }
        }
      }
      cl['entryId'] = hit != null ? hit['id'] : '';
      if (hit != null) taken.add(hit['id']);
    }
  }
  next['tax'] = coercedTax;

  for (final rec in splitOutById.values) {
    for (final p in (rec['people'] as List).cast<Json>()) {
      final repays = splitRepayById[p['id']];
      if (repays != null) p['repayments'] = repays;
    }
    (split['out'] as List).add(rec);
  }
  for (final m in splitMetaRows) {
    final list = (jsTruthy(m['in']) ? split['in'] : split['out']) as List;
    final rec = list.cast<Json>().where((r) => r['id'] == m['id']).firstOrNull;
    if (rec == null) continue;
    if (m['expenseId'] is String) rec['expenseId'] = m['expenseId'];
    if (!jsTruthy(m['in']) && jsNumber(m['total']) > 0) {
      rec['total'] = jsNumber(m['total']);
    }
    if (!jsTruthy(m['in'])) {
      if (coerceOnlyMine(m['onlyMine']) case final on?) rec['onlyMine'] = on;
    }
    final notes = m['notes'];
    if (!jsTruthy(m['in']) && notes is Map) {
      for (final p in (rec['people'] as List).cast<Json>()) {
        if (notes[p['id']] is String) p['note'] = notes[p['id']];
      }
    }
  }
  split['payTo'] = [
    for (final r in stableSorted<Json>(
      splitPayLines,
      (a, b) => ((a['slot'] as num) - (b['slot'] as num)).sign.toInt(),
    ))
      r.containsKey('walletId')
          ? {
              'label': r['label'],
              'value': r['value'],
              'walletId': r['walletId'],
            }
          : [r['label'], r['value']],
  ];
  split['payToEnabled'] = splitPayEnabled;
  split['me'] = splitMe;
  split['relayOff'] = splitRelayOff;
  split['relayNotifyOff'] = splitRelayNotifyOff;
  split['recurring'] = splitRecurringRows;
  next['split'] = c.coerceSplit(split);
  Coercer.rsRelinkExpenses(next);

  // Wallets last: an entry naming a wallet the file doesn't have stays
  // unassigned.
  next['wallets'] = c.coerceWallets([
    for (final wr in walletRows)
      if (walletLinkRows[wr['id']] case final l?)
        {
          ...wr,
          'provider': l['provider'],
          'apps': l['apps'] is List ? l['apps'] : null,
          'alertDefault': jsTruthy(l['alertDefault']),
        }
      else
        wr,
  ]);
  final ids = {for (final wl in listOf('wallets')) wl['id']};
  for (final k in const ['income', 'expenses', 'dailyExpenses']) {
    for (final e in listOf(k)) {
      if (jsTruthy(e['walletId']) && !ids.contains(e['walletId'])) {
        e.remove('walletId');
      }
    }
  }
  final sp = next['split'] as Json;
  for (final p in (sp['payTo'] as List).cast<Json>()) {
    if (jsTruthy(p['walletId']) && !ids.contains(p['walletId'])) {
      p.remove('walletId');
    }
  }
  for (final rec in (sp['out'] as List).cast<Json>()) {
    for (final person in (rec['people'] as List).cast<Json>()) {
      for (final r in (person['repayments'] as List).cast<Json>()) {
        if (jsTruthy(r['walletId']) && !ids.contains(r['walletId'])) {
          r.remove('walletId');
        }
      }
    }
  }
  next['walletMoves'] = c.coerceWalletMoves([
    for (final m in walletMoveRows)
      {
        ...m,
        'from': ids.contains(m['from']) ? m['from'] : '',
        'to': ids.contains(m['to']) ? m['to'] : '',
      },
  ]);
  next['walletLast'] = ids.contains(walletLastRow) ? walletLastRow : '';
  return CsvImport(next, legacyCards: legacyCards);
}

/// importCsvFile's merge: what belongs to this device, not to the file,
/// is kept from the vault being replaced.
Json keepDeviceFields(Json imported, Json current) {
  const keep = [
    'pro', 'license', 'aiSub', 'purchaseId', 'deviceId', 'ocrUsage', //
    'statementUsage', 'statementLast', 'stmtSubsOff', 'recapAi', 'catPick',
    'proTrialStartedAt', 'firstRunAt', 'proNudgeUntil', 'onboard',
    'setupCardOff', 'copiedWalletsAsked',
  ];
  return {
    ...imported,
    for (final k in keep)
      if (current.containsKey(k)) k: current[k],
  };
}
