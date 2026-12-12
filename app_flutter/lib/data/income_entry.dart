// The Income sheet's data side (#form-income-quick in app/index.html):
// handleIncomeSubmit in app/script.js. Checked against the web app by
// test/income_test.dart (tool/web_money_out_golden.mjs).
import 'package:duitful/i18n.dart';

import 'coerce.dart' show coerceStreak;
import 'csv.dart' show parseDay;
import 'js.dart';
import 'money_out.dart' show jsonNum, kMaxAmount, walletTagEntry;
import 'state.dart';

/// The form as filled in. Text fields hold what was typed.
class IncomeForm {
  const IncomeForm({
    required this.amount,
    required this.source,
    required this.month,
    this.day = '',
    this.repeatNext = false,
    this.wallet = '',
  });

  final String amount;

  /// "Source": Salary, Freelance, …
  final String source;

  /// "2026-12".
  final String month;

  /// "Pay day": empty, or 1–31.
  final String day;
  final bool repeatNext;
  final String wallet;
}

sealed class IncomeResult {
  const IncomeResult();
}

/// Nothing saved. [field] is the box that needs fixing: amount, source, day.
class IncomeRefused extends IncomeResult {
  const IncomeRefused(this.field, this.message);
  final String field;
  final String message;
}

class IncomeSaved extends IncomeResult {
  const IncomeSaved(this.entry);
  final Json entry;

  /// "Income added: Salary".
  String get toast => tr('Income added: {name}', {'name': entry['name']});
}

final _dayRe = RegExp(r'^\d{1,2}$');
final _monthRe = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');

/// Save: one `income` row like the web app; the day counts as logged in the
/// streak (streakTouchToday). The browser's own checks come first: an amount
/// and a source are required, the amount is 0 to 100,000,000, the pay day a
/// whole 1–31.
IncomeResult addIncome(
  Json st,
  IncomeForm f, {
  required String id,
  required String today,
  required String selectedMonth,
}) {
  final rawAmount = f.amount.trim();
  final amount = jsNumber(rawAmount);
  if (rawAmount.isEmpty ||
      !amount.isFinite ||
      amount < 0 ||
      amount > kMaxAmount) {
    return IncomeRefused('amount', tr('Enter an amount.'));
  }
  final name = f.source.trim();
  if (name.isEmpty) {
    return IncomeRefused('source', tr('Say where it came from.'));
  }
  final dayText = f.day.trim();
  if (dayText.isNotEmpty &&
      (!_dayRe.hasMatch(dayText) || parseDay(dayText) == null)) {
    return IncomeRefused('day', tr('A day from 1 to 31.'));
  }
  final month = _monthRe.hasMatch(f.month) ? f.month : selectedMonth;

  final entry = <String, dynamic>{
    'id': id,
    'name': name,
    'amount': jsonNum(amount),
    'month': month,
    'day': parseDay(dayText),
    'repeatNext': f.repeatNext,
  };
  walletTagEntry(st, entry, f.wallet);
  final list = st['income'];
  if (list is List) {
    list.add(entry);
  } else {
    st['income'] = [entry];
  }
  streakTouchToday(st, today);
  return IncomeSaved(entry);
}

/// streakTouchToday (streak.js): today counts as a logged day.
void streakTouchToday(Json st, String today) {
  final s = coerceStreak(st['streak']);
  final dates = s['activityDates'] as List;
  if (!dates.contains(today)) {
    dates.add(today);
    dates.sort((a, b) => '$a'.compareTo('$b'));
  }
  st['streak'] = s;
}
