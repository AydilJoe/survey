import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/goals.dart';
import 'package:duitful/data/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the web app's Goals card, Add goal form, edit dialog, Delete and
/// "reached" toast did (tool/web_savings_golden.mjs).
final golden = jsonDecode(
  File('test/golden/entries/savings.json').readAsStringSync(),
) as Json;
final views = (golden['views'] as Json).cast<String, Json>();

Json vault(String name) => {
  'savings': jsonDecode(jsonEncode(views[name]!['state'])) as List,
};
List<Json> goalsOf(Json st) => (st['savings'] as List).cast<Json>();
String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

void setField(GoalDraft f, String key, String v) => switch (key) {
  'name' => f.name = v,
  'target' => f.target = v,
  'current' => f.current = v,
  _ => throw ArgumentError(key),
};

/// Adds the web refused (its own checks) or quietly ignored, and what the
/// app says instead.
const refusedAdds = {
  'target-zero': {'target': 'Enter a target above 0.'},
  'target-blank': {'target': 'Enter a target above 0.'},
  'name-spaces': {'name': 'Enter a name.'},
  'huge': {'target': 'That’s too large. Up to 100,000,000.'},
  'negative': {'current': 'Enter an amount, or 0.'},
};

void main() {
  group('the cards', () {
    for (final MapEntry(key: name, value: v) in views.entries) {
      test(name, () {
        final st = vault(name);
        final cards = goalCards(st);
        final web = (v['cards'] as List).cast<Json>();
        expect(cards.length, web.length);
        for (final (i, w) in web.indexed) {
          final card = cards[i];
          final meta = (w['meta'] as List).cast<String>().map(squash).toList();
          expect(card.id, w['id']);
          expect(card.name, w['name']);
          expect(card.addLabel, 'Add money to ${w['name']}');
          expect(card.moreLabel, w['more']);
          if (card.pct == null) {
            // Better: a goal with no target says so, instead of "0%",
            // "RM 300.00 of RM 0.00" and "reached".
            expect(w['pct'], '0%');
            expect(meta[1], 'reached');
            expect(squash(card.saved), '${meta[0].split(' of ').first} saved');
            expect(card.left, 'No target yet');
            expect(card.reached, isFalse);
            continue;
          }
          if (w['pct'] == '100%' && meta[1] != 'reached') {
            // Better: just short of the target never reads 100%.
            expect(card.pct, '99%');
          } else {
            expect(card.pct, w['pct']);
          }
          final width = double.parse(
            (w['width'] as String).replaceAll('%', ''),
          );
          expect(
            (card.fill * 100).toStringAsFixed(1),
            width.toStringAsFixed(1),
          );
          expect(squash(card.saved), meta[0]);
          expect(squash(card.left), meta[1]);
          expect(card.reached, meta[1] == 'reached');
        }
        final totals = savingsTotals(st);
        expect(
          totals.current,
          closeTo((v['totals'] as Json)['current'] as num, 1e-9),
        );
        expect(
          totals.target,
          closeTo((v['totals'] as Json)['target'] as num, 1e-9),
        );
      });
    }

    test('empty state', () {
      expect(
        squash(views['empty']!['emptyText'] as String),
        '${kGoalsEmpty.title} ${kGoalsEmpty.body} ${kGoalsEmpty.action}',
      );
      expect(goalCards(vault('empty')), isEmpty);
    });

    test('free count', () {
      for (final MapEntry(key: name, value: v) in views.entries) {
        expect(
          goalsFreeCount(vault(name), pro: false),
          v['freeCount'],
          reason: name,
        );
        expect(goalsFreeCount(vault(name), pro: true), isNull);
      }
    });
  });

  group('Add goal', () {
    for (final c in (golden['adds'] as List).cast<Json>()) {
      test(c['id'], () {
        final st = vault(c['base'] as String);
        final before = jsonEncode(st['savings']);
        final f = GoalDraft();
        for (final MapEntry(:key, :value) in (c['f'] as Json).entries) {
          setField(f, key, value as String);
        }
        final saved = (c['savings'] as List?)?.cast<Json>();
        final r = addGoal(
          st,
          f,
          () => saved?.last['id'] as String? ?? 'new-id',
          pro: false,
          createdAt: 1796864400000,
        );
        if (c['paywall'] != null) {
          expect(r, isA<GoalGated>());
          expect((r as GoalGated).reason, c['paywall']);
          expect(jsonEncode(st['savings']), before);
          expect(goalGate(st, pro: true), isNull);
          return;
        }
        if (saved == null) {
          // The web refused (the browser's checks) or silently did nothing.
          expect(c['toast'], isNull);
          expect(r, isA<GoalRefused>());
          expect((r as GoalRefused).errors, refusedAdds[c['id']]);
          for (final k in (c['invalid'] as List)) {
            expect(r.errors.keys, contains(k));
          }
          expect(jsonEncode(st['savings']), before);
          return;
        }
        expect(r, isA<GoalSaved>());
        expect((r as GoalSaved).toast, c['toast']);
        expect(goalsOf(st), saved);
      });
    }

    test('the form says what the web form says', () {
      final form = golden['form'] as Json;
      expect(form['submit'], 'Add goal');
      expect(form['labels'], [
        'What are you saving for?',
        'Target (MYR)',
        'Current (MYR)',
      ]);
    });
  });

  group('Edit goal', () {
    for (final c in (golden['edits'] as List).cast<Json>()) {
      test(c['id'], () {
        final st = vault(c['base'] as String);
        final g = goalsOf(st).firstWhere((x) => x['id'] == c['goal']);
        final shown = c['shown'] as Json;
        final f = GoalDraft.of(g);
        final fields = {
          'name': f.name,
          'target': f.target,
          'current': f.current,
        };
        if (c['id'] == 'odd') {
          // Better: a saved figure below zero opens as 0 (what the card
          // shows), so a rename goes through; the web refused it.
          expect((shown['fields'] as Json)['current'], '-50');
          expect(fields['current'], '0');
          expect(c['open'], isTrue);
          final r = editGoal(st, c['goal'] as String, f);
          expect(r, isA<GoalSaved>());
          expect(g['current'], 0);
          return;
        }
        expect(fields, shown['fields']);
        for (final MapEntry(:key, :value) in (c['f'] as Json).entries) {
          setField(f, key, value as String);
        }
        final r = editGoal(st, c['goal'] as String, f);
        final saved = (c['savings'] as List?)?.cast<Json>();
        switch (c['id']) {
          case 'huge':
            // Better: the edit takes the add form's cap.
            expect(saved, isNotNull);
            expect(r, isA<GoalRefused>());
            expect((r as GoalRefused).errors, {
              'target': 'That’s too large. Up to 100,000,000.',
            });
            return;
          case 'target-blank':
            // Better: the web's dialog stayed open with nothing said.
            expect(c['valid'], isTrue);
            expect(c['open'], isTrue);
            expect((r as GoalRefused).errors, {
              'target': 'Enter a target above 0.',
            });
            return;
        }
        if (c['open'] == true) {
          expect(saved, isNull);
          expect(r, isA<GoalRefused>());
          expect(
            (r as GoalRefused).errors.keys,
            containsAll(c['invalid'] as List),
          );
          return;
        }
        expect(r, isA<GoalSaved>());
        expect((r as GoalSaved).toast, c['toast']);
        expect(goalsOf(st), saved);
      });
    }
  });

  group('Delete', () {
    for (final c in (golden['deletes'] as List).cast<Json>()) {
      test(c['goal'], () {
        final st = vault(c['base'] as String);
        final was = jsonEncode(st['savings']);
        final d = deleteGoal(st, c['goal'] as String)!;
        expect(d.toast, c['toast']);
        expect(c['actions'], ['Undo']);
        expect(goalsOf(st), c['savings']);
        d.undo(st);
        expect(jsonEncode(st['savings']), was);
      });
    }
  });

  group('reached', () {
    for (final c in (golden['reached'] as List).cast<Json>()) {
      test(jsonEncode(c['set']), () {
        final st = vault(c['base'] as String);
        final seen = goalsReachedMap(st);
        for (final MapEntry(:key, :value) in (c['set'] as Json).entries) {
          goalsOf(st).firstWhere((g) => g['id'] == key)['current'] = value;
        }
        final names = goalsReachedSince(seen, st);
        final toast = goalsReachedToast(names);
        if (names.length > 1) {
          // Better: both goals are named; the web named only the last.
          expect(c['toast'], '${names.last} reached. Well done.');
          expect(toast, '${names.join(' and ')} reached. Well done.');
          return;
        }
        expect(toast, c['toast']);
      });
    }

    test('three at once are counted', () {
      expect(goalsReachedToast(['a', 'b', 'c']), '3 goals reached. Well done.');
    });

    test('a new goal that starts reached says nothing', () {
      final st = vault('empty');
      final seen = goalsReachedMap(st);
      addGoal(
        st,
        GoalDraft(name: 'Done', target: '10', current: '20'),
        () => 'x',
        pro: false,
      );
      expect(goalsReachedSince(seen, st), isEmpty);
    });
  });
}
