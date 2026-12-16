// Customisable Home cards (app/home-cards.js): which dashboard cards Home
// shows and in what order. state.homeLayout: null = the default glance,
// else { v: 1, cards: [{ id, opts? }] } (coerceHomeLayout). Pure: the
// screens draw, this decides.
import '../data/coerce.dart' show coerceHomeLayout, homeCardIds;
import '../data/state.dart' show Json;
import '../i18n.dart';

const kHomeDefaultIds = ['hero', 'today', 'upcoming', 'cats'];

/// The order of the "Add a card" list.
List<String> get kHomeCardIds => homeCardIds;

String homeCardLabel(String id) => switch (id) {
  'hero' => tr('Balance left this month'),
  'today' => tr('Today'),
  'upcoming' => tr('Upcoming'),
  'cats' => tr('Top spending'),
  'tax' => tr('Tax relief'),
  'debts' => tr('Debts'),
  'goal' => tr('Savings goal'),
  'report' => tr("This month's report"),
  'wallets' => tr('Wallets'),
  'pools' => tr('Budget pools'),
  'streak' => tr('Daily check-in streak'),
  'owed' => tr('Who owes you'),
  'networth' => tr('Net worth'),
  _ => id,
};

String? _goalIdOf(Map c) {
  final o = c['opts'];
  return o is Map && o['goalId'] is String ? o['goalId'] as String : null;
}

String homeCardKey(Map c) =>
    c['id'] == 'goal' ? 'goal:${_goalIdOf(c) ?? ''}' : '${c['id']}';

List<Json> homeDefaultCards() => [
  for (final id in kHomeDefaultIds) {'id': id},
];

/// The cards on Home now (the default when nobody edited it).
List<Json> homeLayoutCards(Json st) {
  final l = st['homeLayout'];
  if (l is Map && l['cards'] is List) {
    return [
      for (final c in l['cards'] as List)
        if (c is Map) Map<String, dynamic>.from(c),
    ];
  }
  return homeDefaultCards();
}

List<Json> _goals(Json st) => [
  for (final g in (st['savings'] is List ? st['savings'] as List : const []))
    if (g is Map) g.cast<String, dynamic>(),
];

/// The goal a card shows: its own, else the first goal.
Json? homeGoalFor(Json st, Map c) {
  final list = _goals(st);
  final id = _goalIdOf(c);
  if (id != null && id.isNotEmpty) {
    for (final g in list) {
      if (g['id'] == id) return g;
    }
  }
  return list.isEmpty ? null : list.first;
}

String homeRowName(Json st, Map c) {
  if (c['id'] != 'goal') return homeCardLabel('${c['id']}');
  final g = homeGoalFor(st, c);
  return g != null
      ? '${homeCardLabel('goal')}: ${g['name'] ?? ''}'
      : homeCardLabel('goal');
}

/// Cards that can still be added: one of each, a goal card per goal not on
/// Home (or one empty goal card while there are no goals).
List<Json> homeAddable(Json st) {
  final cards = homeLayoutCards(st);
  final keys = {for (final c in cards) homeCardKey(c)};
  final out = <Json>[];
  for (final id in kHomeCardIds) {
    if (id == 'goal') {
      final goals = _goals(st);
      final shown = {
        for (final c in cards)
          if (c['id'] == 'goal') homeGoalFor(st, c)?['id'],
      };
      Json? next;
      for (final g in goals) {
        if (!shown.contains(g['id'])) {
          next = g;
          break;
        }
      }
      if (next != null) {
        out.add({
          'id': 'goal',
          'opts': {'goalId': next['id']},
        });
      } else if (goals.isEmpty && !cards.any((c) => c['id'] == 'goal')) {
        out.add({'id': 'goal'});
      }
      continue;
    }
    if (!keys.contains(id)) out.add({'id': id});
  }
  return out;
}

void homeSetCards(Json st, List<Json> cards) {
  st['homeLayout'] = coerceHomeLayout({'v': 1, 'cards': cards});
}

/// Up, down or remove one card. Returns what to announce, or null when
/// nothing moved.
String? homeEditAct(Json st, String act, String key) {
  final cards = homeLayoutCards(st);
  final i = cards.indexWhere((c) => homeCardKey(c) == key);
  if (i < 0) return null;
  final name = homeRowName(st, cards[i]);
  String say;
  if (act == 'up' && i > 0) {
    final t = cards[i - 1];
    cards[i - 1] = cards[i];
    cards[i] = t;
    say = tr('{name} moved up', {'name': name});
  } else if (act == 'down' && i < cards.length - 1) {
    final t = cards[i + 1];
    cards[i + 1] = cards[i];
    cards[i] = t;
    say = tr('{name} moved down', {'name': name});
  } else if (act == 'remove' && cards[i]['id'] != 'hero') {
    cards.removeAt(i);
    say = tr('{name} removed', {'name': name});
  } else {
    return null;
  }
  homeSetCards(st, cards);
  return say;
}

/// A dragged row lands at [to] (homeDragEnd); null when nothing moved.
String? homeEditMove(Json st, int from, int to) {
  final cards = homeLayoutCards(st);
  if (from < 0 || from >= cards.length || to < 0 || to >= cards.length) {
    return null;
  }
  if (from == to) return null;
  final c = cards.removeAt(from);
  cards.insert(to, c);
  homeSetCards(st, cards);
  return tr('{name} moved', {'name': homeRowName(st, c)});
}

/// Puts a card at the end of Home.
String homeEditAdd(Json st, String id, [String? goalId]) {
  final cards = homeLayoutCards(st);
  final c = <String, dynamic>{'id': id};
  if (id == 'goal' && goalId != null && goalId.isNotEmpty) {
    c['opts'] = {'goalId': goalId};
  }
  cards.add(c);
  homeSetCards(st, cards);
  return tr('{name} added', {'name': homeRowName(st, c)});
}

/// A goal card shows another goal.
void homeEditGoal(Json st, String key, String goalId) {
  final cards = homeLayoutCards(st);
  final i = cards.indexWhere((c) => homeCardKey(c) == key);
  if (i < 0) return;
  cards[i] = {
    'id': 'goal',
    'opts': {'goalId': goalId},
  };
  homeSetCards(st, cards);
}

/// Back to the default glance.
String homeEditReset(Json st) {
  st['homeLayout'] = null;
  return tr('Home is back to the default.');
}
