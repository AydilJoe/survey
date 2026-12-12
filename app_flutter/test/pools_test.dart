import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/js.dart';
import 'package:duitful/data/money_out.dart' show moneyOutSuggestPool;
import 'package:duitful/data/pools.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/upkeep.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the web app's Budget Pools card, pool form, delete, Active switch,
/// "Copy overrides from last month" and Money out's pool line did
/// (tool/web_pools_golden.mjs).
final golden = jsonDecode(
  File('test/golden/entries/pools.json').readAsStringSync(),
) as Json;
final vaults = (golden['vaults'] as Json).cast<String, Json>();
List<Json> section(String k) => (golden[k] as List).cast<Json>();

final now = DateTime.fromMillisecondsSinceEpoch(1796864400000);
const month = '2026-12';

/// The vault as the web had it on screen: the Debt pool made at load.
Json vault(String name) {
  final st = jsonDecode(jsonEncode(vaults[name])) as Json;
  ensureDebtPool(DuitfulState(st), now);
  return st;
}

String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
String rgb(String hex) {
  final v = int.parse(hex.substring(1), radix: 16);
  return 'rgb(${v >> 16 & 255}, ${v >> 8 & 255}, ${v & 255})';
}

Object? plain(Object? x) => jsonDecode(jsonEncode(x));

/// Rows the app writes differently (docs/flutter-progress.md, "Better than
/// the web app"): a pool made later is left out of the months before it
/// (when nothing there is tagged to it), and no limit says so instead of
/// "of RM 0.00".
const rowDeltas = {
  'mixed 2026-10 p-subs': null,
  'mixed 2026-09 p-subs': null,
  'mixed 2026-09 p-groc': 'RM 100.00 spent · no limit set',
  'zeroLimit 2026-12 p-zero': 'RM 40.00 spent · no limit set',
};

/// Saves the web refused (its own checks), toasted, or quietly ignored, and
/// what the form says instead, beside the field.
const refused = {
  'new-blank-name': {'name': 'Enter a name.'},
  'new-spaces': {'name': 'Enter a name.'},
  'new-limit-zero': {'limit': 'Enter a limit above 0.'},
  'new-limit-blank': {'limit': 'Enter a limit above 0.'},
  'new-dup': {'name': 'A pool named "Shopping" already exists.'},
  'new-dup-debt': {'name': 'A pool named "Debt" already exists.'},
  'edit-dup': {'name': 'A pool named "Groceries" already exists.'},
  // The web closed the form and kept RM 150.00 without a word.
  'edit-override-zero': {
    'override': 'Enter a limit above 0, or leave it empty.',
  },
};

void main() {
  group('the card', () {
    for (final v in section('views')) {
      final name = v['vault'] as String;
      final m = v['month'] as String;
      test('$name $m', () {
        final st = vault(name);
        final card = poolsCard(st, m, now);
        expect(card.note, v['note']);
        expect(card.templates, v['templates'] != null);
        if (v['templates'] != null) {
          expect(v['templates'], [for (final t in kPoolTemplates) '+ $t']);
        }
        expect(card.over, v['kira']);
        final rows = {for (final r in card.rows) r.id: r};
        final ids = <String>[];
        for (final w in (v['rows'] as List).cast<Json>()) {
          final key = '$name $m ${w['id']}';
          final want = rowDeltas.containsKey(key)
              ? rowDeltas[key]
              : squash(w['meta'] as String);
          if (want == null) {
            expect(rows.containsKey(w['id']), isFalse, reason: key);
            continue;
          }
          ids.add(w['id'] as String);
          final r = rows[w['id']]!;
          expect(r.name, w['name']);
          expect(r.tags, w['tags']);
          expect(r.system, w['system']);
          expect(squash(r.meta), want);
          expect(r.over, w['over']);
          expect(rgb(r.color), w['color']);
          expect(r.active, w['active']);
          if (!r.system) expect(r.moreLabel, w['more']);
          final width = double.parse(
            (w['width'] as String).replaceAll('%', ''),
          );
          expect((r.fill * 100).toStringAsFixed(1), width.toStringAsFixed(1));
        }
        expect([for (final r in card.rows) r.id], ids);
        // Better: "Copy overrides" shows only when there's one to copy
        // (the web showed it with nothing to copy and said so after).
        expect(overridesToCopy(st, month).isNotEmpty, name == 'mixed');
      });
    }
  });

  group('the form', () {
    for (final s in section('saves')) {
      final id = s['id'] as String;
      test(id, () {
        final st = vault(s['base'] as String);
        final pro = s['pro'] == true;
        if (s['gatedOnOpen'] != null) {
          expect(poolAddGate(st, pro: false), s['gatedOnOpen']);
          expect(poolAddGate(st, pro: true), isNull);
          return;
        }
        final editId = s['edit'] as String?;
        final f = editId == null
            ? PoolDraft(name: (s['template'] as String?) ?? '')
            : PoolDraft.of(
                poolsOf(st).firstWhere((p) => p['id'] == editId),
                month,
              );
        final shown = s['shown'] as Json;
        expect(f.name, shown['name']);
        expect(f.limit, shown['limit']);
        expect(f.rollover, shown['rollover']);
        expect(f.override, shown['override']);
        expect(f.moreOpen, shown['moreOpen']);
        expect(f.color, shown['color']);
        expect([
          for (final (i, c) in kPoolColors.indexed) [c, 'Colour ${i + 1}'],
        ], shown['colors']);
        if (editId == null) expect(poolAddGate(st, pro: pro), isNull);

        final typed = s['f'] as Json;
        for (final MapEntry(:key, :value) in typed.entries) {
          switch (key) {
            case 'name':
              f.name = value as String;
            case 'limit':
              f.limit = value as String;
            case 'color':
              f.color = value as String;
            case 'rollover':
              f.rollover = value as bool;
            case 'thisMonthOverride':
              f.override = value as String;
            default:
              fail('unknown field $key');
          }
        }
        final before = plain(st);
        var n = 0;
        final r = savePool(
          st,
          f,
          () => 'new-${++n}',
          editId: editId,
          pro: pro,
          month: month,
          createdAt: now.millisecondsSinceEpoch,
        );
        if (refused.containsKey(id)) {
          expect(r, isA<PoolRefused>());
          expect((r as PoolRefused).errors, refused[id]);
          expect(plain(st), before);
          return;
        }
        if (s['paywall'] != null) {
          expect(r, isA<PoolGated>());
          expect((r as PoolGated).reason, s['paywall']);
          expect(plain(st), before);
          return;
        }
        expect(s['toast'], isNull);
        expect(s['open'], isFalse);
        expect(r, isA<PoolSaved>());
        final changed = s['changed'] as Json;
        final web = jsonEncode(changed['budgetPools']).replaceAll(
          RegExp(r'00000000-0000-4000-8000-0000000000\d\d'),
          'new-1',
        );
        expect(plain(st['budgetPools']), jsonDecode(web));
        expect(plain(st['dailyExpenses']), changed['dailyExpenses']);
        expect(plain(st['expenses']), changed['expenses']);
      });
    }

    test('more opens on its own only when it holds something', () {
      expect(PoolDraft().moreOpen, isFalse);
      expect(PoolDraft(override: ' 5 ').moreOpen, isTrue);
      expect(PoolDraft(rollover: true).moreOpen, isTrue);
    });

    test('too large', () {
      final st = vault('none');
      expect(
        poolDraftErrors(
          st,
          PoolDraft(name: 'Big', limit: '100000001', override: '1e9'),
        ),
        {
          'limit': 'That’s too large. Up to 100,000,000.',
          'override': 'That’s too large. Up to 100,000,000.',
        },
      );
    });

    test('a rename keeps its own name free', () {
      final st = vault('mixed');
      final f = PoolDraft.of(
        poolsOf(st).firstWhere((p) => p['id'] == 'p-shop'),
        month,
      )..name = 'SHOPPING';
      expect(poolDraftErrors(st, f, editId: 'p-shop'), isEmpty);
    });

    test('the Debt pool is not edited by the form', () {
      final st = vault('mixed');
      final r = savePool(
        st,
        PoolDraft(name: 'Debt', limit: '5'),
        () => 'x',
        editId: 'system-debt',
        pro: true,
        month: month,
      );
      expect(r, isA<PoolRefused>());
    });
  });

  group('delete', () {
    for (final d in section('deletes')) {
      test('${d['base']} ${d['pool']}', () {
        final st = vault(d['base'] as String);
        final before = plain(st['budgetPools']);
        final r = deletePool(st, d['pool'] as String)!;
        expect(r.toast, d['toast']);
        expect(d['actions'], ['Undo']);
        expect(plain(st['budgetPools']), d['budgetPools']);
        r.undo(st);
        expect(plain(st['budgetPools']), before);
      });
    }

    test('never the Debt pool', () {
      final st = vault('mixed');
      expect(deletePool(st, 'system-debt'), isNull);
      expect(deletePool(st, 'nope'), isNull);
    });
  });

  group('the Active switch', () {
    for (final a in section('actives')) {
      test('${a['pool']} ${a['on']}', () {
        final st = vault(a['base'] as String);
        setPoolActive(st, a['pool'] as String, a['on'] as bool);
        expect([
          for (final p in poolsOf(st)) [p['id'], p['active']],
        ], a['active']);
      });
    }
  });

  group('copy overrides', () {
    for (final c in section('copies')) {
      test('${c['base']} pro ${c['pro']}', () {
        final st = vault(c['base'] as String);
        final before = plain(st['budgetPools']);
        final r = copyPoolOverrides(st, month, pro: c['pro'] as bool);
        expect([
          for (final p in poolsOf(st)) [p['id'], p['monthlyLimits']],
        ], c['monthlyLimits']);
        if (c['paywall'] != null) {
          expect((r! as PoolCopyGated).reason, c['paywall']);
        } else if (c['toast'] == 'No overrides found in last month.') {
          // Better: the button isn't there, so nothing to say.
          expect(r, isNull);
        } else {
          final copied = r! as PoolCopied;
          expect(copied.toast, c['toast']);
          copied.undo(st);
          expect(plain(st['budgetPools']), before);
        }
      });
    }

    test("this month's own limit is kept", () {
      final st = vault('mixed');
      final groc = poolsOf(st).firstWhere((p) => p['id'] == 'p-groc');
      (groc['monthlyLimits'] as Map)[month] = 999;
      expect(overridesToCopy(st, month), isEmpty);
      expect(copyPoolOverrides(st, month, pro: true), isNull);
      expect((groc['monthlyLimits'] as Map)[month], 999);
    });

    test('two say so', () {
      final st = vault('mixed');
      final shop = poolsOf(st).firstWhere((p) => p['id'] == 'p-shop');
      (shop['monthlyLimits'] as Map)['2026-11'] = 450;
      final r = copyPoolOverrides(st, month, pro: true)! as PoolCopied;
      expect(r.toast, 'Copied 2 overrides from last month.');
    });
  });

  group("Money out's pool line", () {
    for (final (i, p) in section('previews').indexed) {
      test('$i ${p['base']} ${p['picked']} ${p['amount']}', () {
        final st = vault(p['base'] as String);
        final picked = p.containsKey('pool')
            ? p['pool'] as String
            : moneyOutSuggestPool(st, (p['category'] as String?) ?? '');
        expect(picked, p['picked']);
        final r = poolPreview(st, picked, jsNumber(p['amount']), month);
        if (p['text'] == null) {
          expect(r, isNull);
          return;
        }
        expect(squash(r!.text), squash(p['text'] as String));
        expect(r.tone, p['tone']);
      });
    }

    test("counts the entry's own month", () {
      final st = vault('mixed');
      final r = poolPreview(st, 'p-shop', 10, '2026-11')!;
      expect(
        squash(r.text),
        'Shopping: RM 210.00 of RM 500.00 — RM 290.00 left.',
      );
    });
  });

  group('limits', () {
    test('nothing before the pool was made', () {
      final st = vault('mixed');
      final groc = poolsOf(st).firstWhere((p) => p['id'] == 'p-groc');
      expect(poolBirthMonth(groc), '2026-10');
      expect(poolLimit(st, groc, '2026-09'), 0);
      expect(poolLimit(st, groc, '2026-10'), 800);
    });

    test('a pool with no date stops rolling back', () {
      final st = <String, Object?>{'dailyExpenses': [], 'expenses': []};
      final p = <String, Object?>{'id': 'x', 'limit': 10, 'rollover': true};
      expect(poolBirthMonth(p), isNull);
      expect(poolLimit(st, p, month), greaterThan(10));
    });
  });
}
