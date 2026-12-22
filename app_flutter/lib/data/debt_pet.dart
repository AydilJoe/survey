// Kira as the debt pet (Debts tab): grows a level as more of the debt is
// cleared, and reacts to today: a payment logged, a due date close, every
// payment in for the month, or a quiet line that changes daily. Computed
// from the vault each time, so nothing new is stored (CSV and backups stay
// as they are). Never worried for not opening the app; never an amount on
// anything shared.
import '../i18n.dart';
import 'debts_view.dart' show paidThisMonth;
import 'js.dart';
import 'state.dart';

/// The six levels, by whole percent of the debt cleared.
const kPetLevels = [0, 10, 25, 50, 75, 100];

String petStage(int level) => switch (level) {
  0 => tr('Just starting'),
  1 => tr('Finding its feet'),
  2 => tr('Getting stronger'),
  3 => tr('Halfway hero'),
  4 => tr('Almost free'),
  _ => tr('Debt-free legend'),
};

class DebtPetView {
  const DebtPetView({
    required this.pct,
    required this.level,
    required this.mood,
    required this.line,
    required this.debtFree,
    this.news = true,
  });

  /// Whole percent of all debt ever tracked that has been paid.
  final int pct;

  /// 0..5 (see [kPetLevels]).
  final int level;
  final String mood;
  final String line;
  final bool debtFree;

  /// [line] is about today (a payment, a due date, the month done), not one
  /// of the quiet lines.
  final bool news;

  String get stage => petStage(level);
}

List<Json> _list(Json st, String k) => [
  for (final x in (st[k] is List ? st[k] as List : const []))
    if (x is Map) Map<String, Object?>.from(x),
];

double _n(Object? v) {
  final x = jsNumber(v);
  return x.isFinite ? x : 0;
}

int _dayOfYear(String iso) {
  final d = DateTime.utc(
    int.parse(iso.substring(0, 4)),
    int.parse(iso.substring(5, 7)),
    int.parse(iso.substring(8, 10)),
  );
  return d.difference(DateTime.utc(d.year)).inDays;
}

/// The pet for [st] on [today]; null with no debts at all.
DebtPetView? debtPetView(Json st, String today) {
  final debts = _list(st, 'debts');
  if (debts.isEmpty) return null;
  final balNow = debts.fold(
    0.0,
    (s, d) => s + (_n(d['balance']) > 0 ? _n(d['balance']) : 0),
  );
  final payments = [
    for (final e in _list(st, 'dailyExpenses'))
      if (e['kind'] == 'debt' && _n(e['amount']) > 0) e,
  ];
  final paid = payments.fold(0.0, (s, e) => s + _n(e['amount']));
  final debtFree = balNow <= 0 && paid > 0;
  final whole = balNow + paid;
  final pct = debtFree
      ? 100
      : whole <= 0
      ? 0
      : (paid / whole * 100).floor().clamp(0, 99);
  var level = 0;
  for (var i = 0; i < kPetLevels.length; i++) {
    if (pct >= kPetLevels[i]) level = i;
  }

  String mood;
  String line;
  var news = true;
  final month = today.substring(0, 7);
  final day = int.parse(today.substring(8, 10));
  final open = [
    for (final d in debts)
      if (_n(d['balance']) > 0) d,
  ];
  Json? soon;
  var soonIn = 99;
  for (final d in open) {
    final due = _n(d['dueDay']).toInt();
    if (due < 1 || due > 31 || due < day) continue;
    if (paidThisMonth(st, jsString(d['id']), month) > 0) continue;
    if (due - day < soonIn) {
      soon = d;
      soonIn = due - day;
    }
  }
  final withDue = [
    for (final d in open)
      if (_n(d['dueDay']) >= 1) d,
  ];

  if (debtFree) {
    mood = 'party';
    line = tr("No debts left. Kira's still dancing.");
  } else if (payments.any((e) => e['date'] == today)) {
    mood = 'proud';
    line = tr('A payment today. Kira grew a little.');
  } else if (soon != null && soonIn <= 3) {
    mood = 'happy';
    final name = jsTruthy(soon['name']) ? jsString(soon['name']) : tr('A debt');
    line = soonIn == 0
        ? tr("{name} is due today. Kira's keeping an eye on it.", {
            'name': name,
          })
        : trn(
            soonIn,
            "{name} is due tomorrow. Kira's keeping an eye on it.",
            "{name} is due in {n} days. Kira's keeping an eye on it.",
            {'name': name},
          );
  } else if (withDue.isNotEmpty &&
      withDue.every((d) => paidThisMonth(st, jsString(d['id']), month) > 0)) {
    mood = 'proud';
    line = tr("Every payment this month is in. Kira's proud.");
  } else {
    final quiet = [
      ('happy', tr('Every payment makes Kira a little stronger.')),
      ('sleepy', tr('Kira is resting. Your next payment will wake it up.')),
      ('happy', tr('Slow and steady clears debt.')),
      ('proud', tr("Kira remembers every payment you've logged.")),
    ];
    final q = quiet[_dayOfYear(today) % quiet.length];
    mood = q.$1;
    line = q.$2;
    news = false;
  }
  return DebtPetView(
    pct: pct,
    level: level,
    mood: mood,
    line: line,
    debtFree: debtFree,
    news: news,
  );
}
