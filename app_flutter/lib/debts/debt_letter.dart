// Read a loan letter with Kira AI+ (debtLetterRead / debtLetterApply in
// app/script.js, task loan-read). The letter is read on the phone; only the
// redacted text goes to the cloud. What comes back fills EMPTY boxes of the
// Add debt form for the person to check: every figure must be printed in the
// text, a box the person typed is never overwritten, the kind changes only on
// an untouched form and never into a gated one, and nothing is added until
// they press Add debt.
library;

import '../data/coerce.dart' show islamicContracts;
import '../data/debt_form.dart' show DebtKind;
import '../data/state.dart';
import '../pro/ai_cloud.dart' show aiAmountInText, aiInList;

const kLoanKinds = ['standard', 'installment', 'islamic'];

/// aiWordsInText: every word of [name] (2+ letters or digits) is in [text].
String? aiWordsInText(Object? name, String text) {
  if (name is! String) return null;
  final clean = name.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.isEmpty) return null;
  String flat(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final hay = flat(text);
  final words = [
    for (final w in clean.toLowerCase().split(' '))
      if (flat(w).length >= 2) flat(w),
  ];
  if (hay.isEmpty || words.isEmpty) return null;
  return words.every(hay.contains) ? clean : null;
}

double? _amt(Object? v) {
  final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  return n != null && n.isFinite && n > 0 && n <= 1e9 ? n : null;
}

/// The server's loan-read check, again on the phone.
Json? loanReadCheck(Object? output, Json input) {
  if (output is! Map) return null;
  final text = '${input['text'] ?? ''}';
  final out = <String, dynamic>{};
  final lender = aiWordsInText(output['lender'], text);
  if (lender != null) {
    out['lender'] = lender.length > 80 ? lender.substring(0, 80) : lender;
  }
  final kind = aiInList(output['kind'], input['kinds']);
  if (kind != null) out['kind'] = kind;
  if (output['islamic'] is bool) out['islamic'] = output['islamic'];
  final contract = aiInList(output['contract'], input['contracts']);
  if (contract != null) out['contract'] = contract;
  for (final k in const ['balance', 'monthly', 'rate']) {
    final n = _amt(output[k]);
    if (n == null || !aiAmountInText(n, text)) continue;
    if (k == 'rate' && n > 100) continue;
    out[k] = n;
  }
  final end = output['endDate'];
  if (end is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(end.trim())) {
    out['endDate'] = end.trim();
  }
  return out.isEmpty ? null : out;
}

/// Whole months from [now] to a printed end date (1 to 120), else 0.
int debtLetterMonthsTo(Object? iso, DateTime now) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch('${iso ?? ''}');
  if (m == null) return 0;
  final n =
      (int.parse(m[1]!) - now.year) * 12 +
      (int.parse(m[2]!) - 1 - (now.month - 1)) +
      (int.parse(m[3]!) >= now.day ? 1 : 0);
  return n >= 1 && n <= 120 ? n : 0;
}

const _months = [
  ['jan'],
  ['feb'],
  ['mar', 'mac'],
  ['apr'],
  ['may', 'mei'],
  ['jun'],
  ['jul', 'julai'],
  ['aug', 'ogo', 'ogos'],
  ['sep', 'sept'],
  ['oct', 'okt'],
  ['nov'],
  ['dec', 'dis'],
];

/// Is this ISO date printed as a whole date (15/03/2027, 2027-03-15,
/// 15 Mac 2027 …)? A year alone never counts.
bool debtLetterDatePrinted(Object? iso, String text) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch('${iso ?? ''}');
  if (m == null) return false;
  final y = m[1]!;
  final mo = int.parse(m[2]!), d = int.parse(m[3]!);
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return false;
  final dd = '0?$d', mm = '0?$mo';
  if (RegExp('(?<!\\d)(?:$dd[/.\\-]$mm[/.\\-]$y|$y[/.\\-]$mm[/.\\-]$dd)(?!\\d)')
      .hasMatch(text)) {
    return true;
  }
  final names = _months[mo - 1].join('|');
  return RegExp(
    '(?<!\\d)$dd(?:st|nd|rd|th)?\\s+(?:$names)[a-z]*\\.?,?\\s+$y(?!\\d)',
    caseSensitive: false,
  ).hasMatch(text);
}

/// What the letter fills: maybe a new kind or contract, and box values.
typedef LetterFill = ({
  DebtKind? kind,
  String? contract,
  Map<String, String> fields,
});

String _fig(double n) =>
    n == n.roundToDouble() ? '${n.toInt()}' : n.toStringAsFixed(2);

/// debtLetterApply: [values] are the boxes as they stand; [typed] is true
/// once the person has typed anything; [blocked] says a kind is gated.
LetterFill debtLetterApply(
  Json ai,
  String text, {
  required DebtKind kind,
  required String contract,
  required Map<String, String> values,
  required bool typed,
  required bool Function(DebtKind) blocked,
  required DateTime now,
}) {
  var k = kind;
  DebtKind? newKind;
  if (!typed) {
    final want = ai['islamic'] == true || ai['kind'] == 'islamic'
        ? DebtKind.islamic
        : switch (ai['kind']) {
            'standard' => DebtKind.standard,
            'installment' => DebtKind.installment,
            _ => null,
          };
    if (want != null && want != k && !blocked(want)) {
      k = want;
      newKind = want;
    }
  }
  final fields = <String, String>{};
  void put(String name, String v) {
    if ((values[name] ?? '').trim().isNotEmpty) return;
    fields[name] = v;
  }

  bool printed(Object? n) {
    final a = _amt(n);
    return a != null && aiAmountInText(a, text);
  }

  final lender = ai['lender'];
  if (lender is String &&
      lender.trim().isNotEmpty &&
      aiWordsInText(lender, text) != null) {
    final l = lender.trim();
    put('name', l.length > 80 ? l.substring(0, 80) : l);
  }
  String? newContract;
  switch (k) {
    case DebtKind.standard:
      if (printed(ai['balance'])) put('balance', _fig(_amt(ai['balance'])!));
      if (printed(ai['rate']) && _amt(ai['rate'])! <= 100) {
        put('apr', _fig(_amt(ai['rate'])!));
      }
      if (printed(ai['monthly'])) put('minPayment', _fig(_amt(ai['monthly'])!));
    case DebtKind.installment:
      if (printed(ai['monthly'])) {
        put('installment', _fig(_amt(ai['monthly'])!));
      }
      // Months left only from an end date printed in full.
      final left = debtLetterMonthsTo(ai['endDate'], now);
      if (left > 0 && debtLetterDatePrinted(ai['endDate'], text)) {
        put('monthsLeft', '$left');
      }
    case DebtKind.islamic:
      final c = ai['contract'];
      if (!typed &&
          c is String &&
          islamicContracts.contains(c) &&
          c != contract) {
        newContract = c;
      }
      if (printed(ai['balance'])) put('principal', _fig(_amt(ai['balance'])!));
  }
  return (kind: newKind, contract: newContract, fields: fields);
}
