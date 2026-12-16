// EPF / ASB / Tabung Haji statement read with Kira AI+ (fund-read in
// app/doc-read.js). The document is read on the phone, only its redacted text
// is sent, and every figure that comes back must be printed in it. Save sets
// a balance holding to the printed balance (the dividend is a reinvested row,
// never added on top, never twice) or a savings goal's balance.
library;

import '../data/investments.dart';
import '../data/js.dart';
import '../data/money_out.dart' show jsonNum;
import '../data/state.dart';
import '../debts/debt_letter.dart' show aiIntInText, debtLetterDatePrinted;
import '../i18n.dart';
import '../money.dart' show formatRm;
import '../pro/ai_cloud.dart' show aiAmountInText;

/// FUND_WORDS: what the text has to say for each fund.
final kFundWords = {
  'EPF': RegExp(
    r'\b(epf|kwsp|kumpulan wang simpanan pekerja|employees provident fund)\b',
    caseSensitive: false,
  ),
  'ASB': RegExp(
    r'\b(asb|asnb|amanah saham|permodalan nasional)\b',
    caseSensitive: false,
  ),
  'TH': RegExp(
    r'\b(tabung haji|lembaga tabung haji|lth)\b',
    caseSensitive: false,
  ),
};

/// FUND_LABEL / FUND_ACCOUNT.
const kFundLabel = {
  'EPF': 'EPF',
  'ASB': 'ASB',
  'TH': 'Tabung Haji',
  'other': '',
};
const kFundAccount = {
  'EPF': 'EPF',
  'ASB': 'ASB',
  'TH': 'Tabung Haji',
  'other': 'Other',
};

double? _amt(Object? v) {
  final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  return n != null && n.isFinite && n > 0 && n <= 1e9
      ? (n * 100).round() / 100
      : null;
}

/// The server's fund-read check, again on the phone.
Json? fundReadCheck(Object? output, Json input) {
  if (output is! Map) return null;
  final text = '${input['text'] ?? ''}';
  if (text.trim().isEmpty) return null;
  final out = <String, dynamic>{};
  final fund = output['fund'] is String
      ? (output['fund'] as String).trim().toUpperCase()
      : '';
  out['fund'] = kFundWords[fund]?.hasMatch(text) == true ? fund : 'other';
  for (final k in const ['balance', 'dividend', 'contributions']) {
    final n = _amt(output[k]);
    if (n != null && aiAmountInText(n, text)) out[k] = n;
  }
  final rate = output['rate'] is num
      ? (output['rate'] as num).toDouble()
      : null;
  if (rate != null && rate > 0 && rate <= 20 && aiAmountInText(rate, text)) {
    out['rate'] = (rate * 100).round() / 100;
  }
  final y = output['year'];
  final year = y is num && y == y.roundToDouble() ? y.toInt() : null;
  if (year != null && year >= 2000 && year <= 2100 && aiIntInText(year, text)) {
    out['year'] = year;
  }
  final asOf = output['asOf'];
  if (asOf is String && debtLetterDatePrinted(asOf.trim(), text)) {
    out['asOf'] = asOf.trim();
  }
  if (out['balance'] == null && out['dividend'] == null) return null;
  return out;
}

/// The holdings a balance can go to (not units).
List<Json> fundHoldings(Json st) => [
  for (final h in holdingsOf(st))
    if (h['kind'] != 'units') h,
];

/// The holding of the same fund, else '' (a new one).
String fundHoldingFor(Json st, String fund) {
  final account = kFundAccount[fund] ?? 'Other';
  if (account == 'Other') return '';
  for (final h in fundHoldings(st)) {
    if (h['account'] == account) return jsString(h['id']);
  }
  return '';
}

/// "Dividend rate 5.5% · for 2025 · Contributions RM 1,200.00".
String fundExtraLine(Json res) => [
  if (res['rate'] != null) tr('Dividend rate {r}%', {'r': '${res['rate']}'}),
  if (res['year'] != null) tr('for {y}', {'y': '${res['year']}'}),
  if (res['contributions'] is num)
    tr('Contributions {a}', {
      'a': formatRm(((res['contributions'] as num) * 100).round()),
    }),
].join(' · ');

/// What Save did.
sealed class FundSave {
  const FundSave();
}

class FundSaved extends FundSave {
  const FundSaved(this.toast);
  final String toast;
}

class FundGated extends FundSave {
  const FundGated(this.reason);
  final String reason;
}

class FundRefused extends FundSave {
  const FundRefused(this.reason);
  final String reason;
}

/// fundSave. [holdingId] '' = a new holding; [goalId] set = a savings goal.
FundSave fundSave(
  Json st, {
  required String fund,
  required String balanceText,
  required String date,
  required String dividendText,
  required String holdingId,
  String? goalId,
  required bool pro,
  required DateTime now,
}) {
  final balance = double.tryParse(balanceText.replaceAll(',', '').trim());
  if (balanceText.trim().isEmpty || balance == null || balance < 0) {
    return FundRefused(tr('Type the balance from the statement.'));
  }
  final bal = (balance * 100).round() / 100;
  final today = dayIso(now);
  final d =
      RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) &&
          date.compareTo(today) <= 0
      ? date
      : today;
  String money(double x) => formatRm((x * 100).round());
  if (goalId != null) {
    final goals = st['savings'] is List ? st['savings'] as List : const [];
    final g = goals
        .whereType<Map>()
        .where((x) => x['id'] == goalId)
        .firstOrNull;
    if (g == null) return FundRefused(tr('Pick a goal.'));
    g['current'] = jsonNum(bal);
    return FundSaved(
      tr('{name} set to {a}', {'name': jsString(g['name']), 'a': money(bal)}),
    );
  }
  var h = fundHoldings(st).where((x) => x['id'] == holdingId).firstOrNull;
  if (h == null) {
    final gate = investGate(st, pro: pro);
    if (gate != null) return FundGated(gate);
    final account = kFundAccount[fund] ?? 'Other';
    final label = kFundLabel[fund] ?? '';
    h = <String, dynamic>{
      'id': uid(),
      'name': label.isEmpty ? 'Fund' : label,
      'kind': 'balance',
      'account': account,
      'balance': jsonNum(bal),
      'units': 0,
      'unitPrice': 0,
      'costBasis': 0,
      'zakatable': account != 'EPF',
      'expectedReturn': 0,
      'createdAt': now.millisecondsSinceEpoch,
      // The first balance is the opening position.
      'flows': <Object?>[
        <String, Object?>{'date': d, 'amount': jsonNum(bal)},
      ],
      'valuations': <Object?>[],
      'dividends': <Object?>[],
    };
    ((st['investments'] ??= <Object?>[]) as List).add(h);
  }
  // The printed balance already includes the dividend: a reinvested row,
  // not added again.
  final dividend = double.tryParse(dividendText.replaceAll(',', '').trim());
  if (dividend != null && dividend > 0) {
    final div = (dividend * 100).round() / 100;
    final rows =
        (h['dividends'] is List ? h['dividends'] as List : null) ??
        (h['dividends'] = <Object?>[]) as List;
    final dup = rows.whereType<Map>().any(
      (r) => r['date'] == d && (jsNumber(r['amount']) - div).abs() < 0.005,
    );
    if (!dup) {
      rows.add(<String, Object?>{
        'date': d,
        'amount': jsonNum(div),
        'reinvested': true,
      });
      rows.sort(
        (a, b) =>
            jsString((a as Map)['date'])
                .compareTo(jsString((b as Map)['date'])),
      );
    }
  }
  h['balance'] = jsonNum(bal);
  snapshotValuation(h, d);
  return FundSaved(
    tr('{name} updated: {a}', {'name': jsString(h['name']), 'a': money(bal)}),
  );
}
