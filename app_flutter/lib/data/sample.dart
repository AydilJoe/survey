/// A small made-up vault, for tests and for showing Home before any data is
/// entered in a debug build. Same shape the web app stores.
library;

import 'state.dart';

DuitfulState sampleState(DateTime now) {
  final month = monthIso(now);
  final today = dayIso(now);
  final d = now.day;
  final dim = DateTime(now.year, now.month + 1, 0).day;
  // Days that stay inside this month whatever today is.
  int inMonth(int offset) => (d + offset).clamp(1, dim);
  return DuitfulState.coerce({
    'income': [
      {
        'id': 'inc-salary',
        'name': 'Salary',
        'amount': 5200,
        'month': month,
        'day': inMonth(1),
        'repeatNext': true,
      },
    ],
    'expenses': [
      {
        'id': 'bill-unifi',
        'name': 'Unifi',
        'amount': 129,
        'month': month,
        'day': d,
        'repeatNext': true,
      },
      {
        'id': 'bill-rent',
        'name': 'Rent',
        'amount': 1200,
        'month': month,
        'day': 1,
        'paidDate': '$month-01',
        'repeatNext': true,
      },
    ],
    'debts': [
      {
        'id': 'debt-ptptn',
        'name': 'PTPTN',
        'kind': 'standard',
        'balance': 9800,
        'apr': 1,
        'minPayment': 200,
        'dueDay': inMonth(3),
      },
      {
        'id': 'debt-card',
        'name': 'Maybank card',
        'kind': 'standard',
        'balance': 4620,
        'apr': 18,
        'minPayment': 231,
        'dueDay': 25,
      },
      {
        'id': 'debt-car',
        'name': 'Car (AITAB)',
        'kind': 'islamic',
        'contract': 'aitab',
        'balance': 3800,
        'principal': 36000,
        'totalProfit': 4320,
        'tenureMonths': 84,
        'minPayment': 480,
        'dueDay': 7,
      },
    ],
    'dailyExpenses': [
      {
        'id': 'e1',
        'date': today,
        'kind': 'expense',
        'amount': 8.5,
        'note': 'Nasi lemak',
        'category': 'Food',
        'createdAt': 3,
      },
      {
        'id': 'e2',
        'date': today,
        'kind': 'expense',
        'amount': 14,
        'note': 'Grab to office',
        'category': 'Transport',
        'createdAt': 2,
      },
      {
        'id': 'e3',
        'date': today,
        'kind': 'expense',
        'amount': 2.8,
        'note': 'Teh tarik',
        'category': 'Food',
        'createdAt': 1,
      },
      {
        'id': 'e4',
        'date': '$month-01',
        'kind': 'expense',
        'amount': 218.15,
        'note': 'Groceries',
        'category': 'Groceries',
        'createdAt': 0,
      },
    ],
    'split': {'me': 'Aina'},
  }, now: now);
}
