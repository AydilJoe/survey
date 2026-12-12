// Savings goals: the Goals card on the Savings tab (renderSavings and
// renderSavingCard, the #form-saving submit, the goal half of the edit
// dialog, save-delete with Undo, checkGoalsReached and the "savings" free
// count and paywall line in app/script.js and app/pro.js). Checked against
// the web's own results in test/goals_test.dart.
//
// Where the web goes quiet or says something odd, the app says it plainly
// (docs/flutter-progress.md, "Better than the web app"): a target of 0 or a
// name of spaces gets a message instead of a submit that does nothing, add
// and edit share the same limits, a goal just short of its target never
// reads 100 %, a goal with no target doesn't call itself reached, and two
// goals reached at once are both named.
import '../money.dart';
import 'glance.dart' show toSen;
import 'js.dart';
import 'money_out.dart' show jsonNum, kMaxAmount;
import 'monthly.dart' show jsToFixed;
import 'state.dart';
import '../i18n.dart';

const kFreeSavingLimit = 5;

/// The empty state: title, body, button.
({String title, String body, String action}) get kGoalsEmpty => (
  title: tr('No savings goals yet'),
  body: tr('Even RM 50 a month adds up.'),
  action: tr('Add a goal'),
);

List<Json> _goals(Json st) => [
  for (final g in (st['savings'] as List? ?? const []))
    if (g is Map) g.cast<String, Object?>(),
];

String _rm(double x) => formatRm(toSen(x));

/// One goal's card (renderSavingCard).
class GoalCardView {
  const GoalCardView({
    required this.id,
    required this.name,
    required this.pct,
    required this.fill,
    required this.saved,
    required this.left,
    required this.reached,
  });

  final String id;
  final String name;

  /// "25%"; null when the goal has no target to measure against.
  final String? pct;

  /// The bar, 0–1.
  final double fill;

  /// "RM 2,500.00 of RM 10,000.00", or "RM 300.00 saved" with no target.
  final String saved;

  /// "RM 7,500.00 to go", "reached", or "No target yet".
  final String left;
  final bool reached;

  String get addLabel => tr('Add money to {name}', {'name': name});
  String get moreLabel => tr('More actions for {name}', {'name': name});
}

GoalCardView goalCard(Json g) {
  final target = finiteOr0(g['target']);
  final current = finiteOr0(g['current']) > 0 ? finiteOr0(g['current']) : 0.0;
  final name = jsString(g['name']);
  if (target <= 0) {
    // The web said "0%", "RM 300.00 of RM 0.00" and "reached" for a goal
    // with no target (an old CSV), while never counting it as reached.
    return GoalCardView(
      id: jsString(g['id']),
      name: name,
      pct: null,
      fill: 0,
      saved: tr('{a} saved', {'a': _rm(current)}),
      left: tr('No target yet'),
      reached: false,
    );
  }
  final pct = current / target * 100 > 100 ? 100.0 : current / target * 100;
  final remaining = target - current > 0 ? target - current : 0.0;
  // pct.toFixed(0): 2,990 of 3,000 read "100%" beside "RM 10.00 to go".
  var shown = double.parse(jsToFixed(pct, 0));
  if (remaining > 0 && shown >= 100) shown = 99;
  return GoalCardView(
    id: jsString(g['id']),
    name: name,
    pct: '${jsNumStr(shown)}%',
    fill: pct / 100,
    saved: tr('{a} of {b}', {'a': _rm(current), 'b': _rm(target)}),
    left: remaining > 0 ? tr('{a} to go', {'a': _rm(remaining)}) : 'reached',
    reached: remaining <= 0,
  );
}

List<GoalCardView> goalCards(Json st) => [
  for (final g in _goals(st)) goalCard(g),
];

/// savingsTotals(): what's saved and the targets, summed.
({double current, double target}) savingsTotals(Json st) {
  var current = 0.0, target = 0.0;
  for (final g in _goals(st)) {
    current += finiteOr0(g['current']);
    target += finiteOr0(g['target']);
  }
  return (current: current, target: target);
}

// ------------------------------------------------------------ free limit

/// freeCountText("savings"): shown above the cards, before the limit bites.
String? goalsFreeCount(Json st, {required bool pro}) {
  if (pro) return null;
  final used = _goals(st).length;
  if (used > kFreeSavingLimit) {
    return tr('{u} goals · Free adds up to {l}. Yours stay.', {
      'u': used,
      'l': kFreeSavingLimit,
    });
  }
  return tr('{u} of {l} free goals used', {'u': used, 'l': kFreeSavingLimit});
}

/// The paywall's reason when Free can't add another goal, else null.
String? goalGate(Json st, {required bool pro}) =>
    pro || _goals(st).length < kFreeSavingLimit
    ? null
    : tr('You\'ve hit the free limit of {n} goals. Pro tracks unlimited.', {
        'n': kFreeSavingLimit,
      });

// ------------------------------------------------------------ add / edit

/// The goal form as typed.
class GoalDraft {
  GoalDraft({this.name = '', this.target = '', this.current = ''});

  /// The edit dialog's prefill. A saved figure below zero (an old CSV)
  /// opens as 0, what the card shows: the web opened it as "-50" and its
  /// own check then refused every save, even a rename.
  factory GoalDraft.of(Json g) {
    final cur = finiteOr0(g['current']);
    return GoalDraft(
      name: jsString(g['name']),
      target: g['target'] == null ? '' : jsNumStr(finiteOr0(g['target'])),
      current: jsNumStr(cur > 0 ? cur : 0),
    );
  }

  String name;
  String target;
  String current;
}

String get _tooLarge => tr('That’s too large. Up to 100,000,000.');

/// Field → what's wrong with it; empty when the draft can be saved. Add and
/// edit take the same limits (the web's edit had no cap).
Map<String, String> goalDraftErrors(GoalDraft f) {
  final e = <String, String>{};
  if (f.name.trim().isEmpty) e['name'] = tr('Enter a name.');
  final target = jsNumber(f.target.trim());
  if (f.target.trim().isEmpty || !target.isFinite || target <= 0) {
    e['target'] = tr('Enter a target above 0.');
  } else if (target > kMaxAmount) {
    e['target'] = _tooLarge;
  }
  final current = jsNumber(f.current.trim());
  if (!current.isFinite || current < 0) {
    e['current'] = tr('Enter an amount, or 0.');
  } else if (current > kMaxAmount) {
    e['current'] = _tooLarge;
  }
  return e;
}

sealed class GoalSave {
  const GoalSave();
}

class GoalSaved extends GoalSave {
  const GoalSaved(this.id, this.toast);
  final String id;

  /// "Savings goal added: {name}" (an edit says nothing, like the web).
  final String? toast;
}

class GoalRefused extends GoalSave {
  const GoalRefused(this.errors);
  final Map<String, String> errors;
}

class GoalGated extends GoalSave {
  const GoalGated(this.reason);
  final String reason;
}

/// The #form-saving submit. [createdAt] is Date.now() (tests pin it).
GoalSave addGoal(
  Json st,
  GoalDraft f,
  String Function() uid, {
  required bool pro,
  int? createdAt,
}) {
  final errors = goalDraftErrors(f);
  if (errors.isNotEmpty) return GoalRefused(errors);
  final gate = goalGate(st, pro: pro);
  if (gate != null) return GoalGated(gate);
  final name = f.name.trim();
  final current = jsNumber(f.current.trim());
  final id = uid();
  final list = (st['savings'] ??= <Object?>[]) as List;
  list.add(<String, Object?>{
    'id': id,
    'createdAt': createdAt ?? DateTime.now().millisecondsSinceEpoch,
    'name': name,
    'target': jsonNum(jsNumber(f.target.trim())),
    'current': jsonNum(current > 0 ? current : 0),
  });
  return GoalSaved(id, tr('Savings goal added: {name}', {'name': name}));
}

/// The edit dialog's submit: name, target and what's saved. A cleared
/// "saved so far" is 0, as on the web.
GoalSave editGoal(Json st, String id, GoalDraft f) {
  final g = _goals(st).where((x) => x['id'] == id).firstOrNull;
  if (g == null) return const GoalRefused({});
  final errors = goalDraftErrors(f);
  if (errors.isNotEmpty) return GoalRefused(errors);
  final current = jsNumber(f.current.trim());
  g['name'] = f.name.trim();
  g['target'] = jsonNum(jsNumber(f.target.trim()));
  g['current'] = jsonNum(current > 0 ? current : 0);
  return GoalSaved(id, null);
}

class GoalDeleted {
  GoalDeleted(this.toast, this._index, this._goal);
  final String toast;
  final int _index;
  final Json _goal;

  void undo(Json st) {
    final list = st['savings'] as List;
    list.insert(_index > list.length ? list.length : _index, _goal);
  }
}

GoalDeleted? deleteGoal(Json st, String id) {
  final list = st['savings'] as List? ?? const [];
  final i = list.indexWhere((g) => g is Map && g['id'] == id);
  if (i < 0) return null;
  final g = (list.removeAt(i) as Map).cast<String, Object?>();
  return GoalDeleted(tr('Deleted {name}', {'name': jsString(g['name'])}), i, g);
}

// ------------------------------------------------------------ reached

/// Each goal: reached or not (checkGoalsReached's snapshot). A goal with no
/// target is never reached.
Map<String, bool> goalsReachedMap(Json st) => {
  for (final g in _goals(st))
    jsString(g['id']):
        finiteOr0(g['target']) > 0 &&
        finiteOr0(g['current']) >= finiteOr0(g['target']),
};

/// The goals that reached their target since [seen]; a goal that's new, or
/// was already there, doesn't count.
List<String> goalsReachedSince(Map<String, bool> seen, Json st) {
  final now = goalsReachedMap(st);
  return [
    for (final g in _goals(st))
      if (now[jsString(g['id'])] == true && seen[jsString(g['id'])] == false)
        jsString(g['name']).isEmpty ? tr('Your goal') : jsString(g['name']),
  ];
}

/// "{name} reached. Well done." The web named only the last of several.
String? goalsReachedToast(List<String> names) => switch (names.length) {
  0 => null,
  1 => tr('{name} reached. Well done.', {'name': names[0]}),
  2 => tr('{a} and {b} reached. Well done.', {'a': names[0], 'b': names[1]}),
  _ => tr('{n} goals reached. Well done.', {'n': names.length}),
};
