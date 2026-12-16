import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/entries.dart';
import 'package:duitful/data/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the web app's All entries page, its edit sheet and Delete (with the
/// toast's Undo) did (tool/web_entries_golden.mjs).
final golden = jsonDecode(
  File('test/golden/entries/reports.json').readAsStringSync(),
) as Json;
final vaults = (golden['vaults'] as Json).cast<String, Json>();
List<Json> section(String k) => (golden[k] as List).cast<Json>();

final now = DateTime.fromMillisecondsSinceEpoch(1796864400000);

Json vault(String name) => jsonDecode(jsonEncode(vaults[name])) as Json;
Object? plain(Object? x) => jsonDecode(jsonEncode(x));
String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Every string in [x] squashed, so a no-break space reads as a space.
Object? sq(Object? x) => switch (x) {
  String s => squash(s),
  List l => [for (final y in l) sq(y)],
  Map m => {for (final MapEntry(:key, :value) in m.entries) key: sq(value)},
  _ => x,
};

const _pillCls = {
  PillKind.category: 'cat-pill',
  PillKind.debt: 'cat-pill cat-pill-debt',
  PillKind.saving: 'cat-pill cat-pill-saving',
  PillKind.card: 'cat-pill cat-pill-card',
  PillKind.wallet: 'cat-pill cat-pill-wallet',
};

/// The page in the shape the web's rows were read in.
List<Object?> webRows(AllEntriesView v) => [
  for (final d in v.days) ...[
    {'day': d.label, 'total': d.total},
    for (final r in d.rows)
      {
        'id': r.id,
        'pills': [
          for (final p in r.pills) {'text': p.text, 'cls': _pillCls[p.kind]},
        ],
        'note': r.note.isEmpty ? null : r.note,
        'amount': r.amount + (r.fx ?? ''),
        'fx': r.fx,
        'saving': r.saving,
        'split': r.canSplit,
      },
  ],
  if (v.more.isNotEmpty) {'more': v.more},
];

List<Object?> filterOf(AllEntriesView v) => v.walletFilter.isEmpty
    ? []
    : [
        for (final (a, b) in v.walletFilter) [a, b],
      ];

List<String> ids(AllEntriesView v) => [
  for (final d in v.days)
    for (final r in d.rows) r.id,
];

/// [[id, amount]] with the amounts to the sen, so 1710.1 and
/// 1710.1000000000001 agree.
List<Object?> cents(Object? rows) => [
  for (final r in (rows as List).cast<List>())
    [r.first, ((r.last as num) * 100).round()],
];

List<List<Object?>> balances(Json st, String key, String field) => [
  for (final x in (st[key] as List).cast<Json>()) [x['id'], x[field]],
];

void main() {
  group('All entries (renderDaily)', () {
    for (final c in section('daily')) {
      final query = (c['q'] ?? '') as String;
      final wallet = (c['wallet'] ?? '') as String;
      final more = (c['more'] ?? 0) as int;
      final web = c['view'] as Json;
      test('${c['vault']} q="$query" wallet="$wallet" more=$more', () {
        final st = vault(c['vault'] as String);
        final v = allEntriesView(
          st,
          now,
          query: query,
          wallet: wallet,
          limit: kEntriesPage * (more + 1),
        );
        expect(squash(v.monthTotal), web['monthTotal']);
        expect('${v.monthCount}', web['monthCount']);
        expect(filterOf(v), web['walletFilter'] ?? []);
        final rows = (web['rows'] as List).cast<Json>();
        final webEmpty = rows.length == 1 && rows.first.containsKey('empty');
        if (c['vault'] == 'empty') {
          expect(v.empty, isTrue);
          expect(v.days, isEmpty);
          return;
        }
        if (!webEmpty) {
          expect(sq(webRows(v)), sq(rows));
          return;
        }
        // The web's filter was weaker than search: "Show all 8 in All
        // entries" could open on nothing. The app's filter is search's own
        // matcher, so a pool, an amount or a month finds its entries too.
        switch (query) {
          case 'food budget':
            expect(ids(v), ['e6']);
          case '12.5':
            expect(ids(v), ['e1']);
          case 'oct':
            expect(ids(v), ['o1', 'o2']);
          default:
            expect(v.days, isEmpty);
            expect(v.noMatch, 'No matches for “$query”.');
        }
      });
    }

    test('a wallet with nothing in it says so', () {
      final st = vault('busy');
      (st['dailyExpenses'] as List).removeWhere(
        (e) => (e as Map)['walletId'] == 'w-cash',
      );
      final v = allEntriesView(st, now, wallet: 'w-cash');
      expect(v.days, isEmpty);
      expect(v.noMatch, 'No entries from this wallet yet.');
    });

    test('an unknown wallet filter shows every wallet', () {
      final v = allEntriesView(vault('busy'), now, wallet: 'w-gone');
      expect(v.wallet, '');
      expect(ids(v).length, 25);
    });

    test('search and the wallet filter find the same entries', () {
      // Every entry search lists, All entries lists too.
      final st = vault('busy');
      for (final q in ['food', 'dec', 'visa', 'debt', 'umrah', '24/10']) {
        final page = ids(allEntriesView(st, now, query: q));
        expect(page, isNotEmpty, reason: q);
      }
    });
  });

  group('Edit entry (openEditDaily / saveEditDaily)', () {
    for (final c in section('edits')) {
      final id = c['id'] as String;
      final given = (c['f'] as Json).cast<String, String>();
      test('$id $given', () {
        final st = vault('busy');
        final e = entryById(st, id)!;
        final opened = c['opened'] as Json;
        final f = EntryEditForm.of(st, e, now);
        expect(entryKindLabel(e), opened['hint']);
        expect(f.amount, opened['amount']);
        expect(f.date, opened['date']);
        expect(f.category, opened['category']);
        expect(entryHasCategory(e), opened['categoryShown']);
        expect(f.note, opened['note']);
        expect(f.wallet, opened['wallet']);
        expect(entryShowsWallet(st), isTrue);
        expect([
          for (final (a, b) in entryWalletChoices(st, f.wallet)) [a, b],
        ], opened['walletOptions']);

        final edited = f.copyWith(
          amount: given['amount'],
          date: given['date'],
          category: given['category'],
          note: given['note'],
          wallet: given['wallet'],
        );
        final refused = saveEntryEdit(st, id, edited);
        if (given['amount'] == '100000001') {
          // The web saved any size; the app keeps Money out's limit.
          expect(refused?.field, 'amount');
          expect(refused?.message, 'That’s too large. Up to 100,000,000.');
          expect(entryById(st, id)!['amount'], 45);
          return;
        }
        expect(refused?.message, c['toast']);
        expect(refused != null, c['stillOpen']);
        expect(plain(entryById(st, id)), c['entry']);
        expect(balances(st, 'savings', 'current'), c['goals']);
        if (id == 'e5') {
          // The web left the card's balance alone, so deleting the spend
          // later took off the new amount, not the one charged. The app
          // moves the card by the difference.
          final card = balances(st, 'debts', 'balance').first;
          expect(card.first, 'debt-card');
          expect(card.last as num, closeTo(1810.1, 1e-9));
          return;
        }
        expect(balances(st, 'debts', 'balance'), c['debts']);
      });
    }

    test('a card spend edited down and deleted leaves the card as before', () {
      final st = vault('busy');
      final f = EntryEditForm.of(st, entryById(st, 'e5')!, now);
      expect(saveEntryEdit(st, 'e5', f.copyWith(amount: '50')), isNull);
      expect(
        balances(st, 'debts', 'balance').first.last as num,
        closeTo(1760.1, 1e-9),
      );
      deleteEntry(st, 'e5');
      // 1800 was charged with the RM 89.90 spend already in it.
      expect(
        balances(st, 'debts', 'balance').first.last as num,
        closeTo(1710.1, 1e-9),
      );
    });

    test('an archived wallet stays a choice for its own entry', () {
      final st = vault('busy');
      ((st['wallets'] as List).first as Map)['archived'] = true;
      expect(
        [for (final (a, _) in entryWalletChoices(st, 'w-cash')) a],
        ['', 'w-may', 'w-cash'],
      );
      expect(
        [for (final (a, _) in entryWalletChoices(st, '')) a],
        ['', 'w-may'],
      );
    });

    test('the fx hint names the original', () {
      final st = vault('busy');
      expect(
        entryFxHint(entryById(st, 'e11')!),
        startsWith('Originally USD 10.00 @ rate 4.3200 on 2026-12-07.'),
      );
      expect(entryFxHint(entryById(st, 'e1')!), isNull);
    });
  });

  group('Delete entry (removeDailyEntry) and Undo', () {
    for (final c in section('deletes')) {
      final id = c['id'] as String;
      test(id, () {
        final st = vault('busy');
        final before = plain(st);
        final done = deleteEntry(st, id)!;
        expect(squash(done.toast), squash(c['toast'] as String));
        expect([
          for (final e in (st['dailyExpenses'] as List).cast<Json>()) e['id'],
        ], c['ids']);
        expect(cents(balances(st, 'debts', 'balance')), cents(c['debts']));
        expect(balances(st, 'savings', 'current'), c['goals']);
        expect(c['undone'], isTrue);
        done.undo(st);
        expect(plain(st), before);
      });
    }

    test('a tax claim and a kept receipt for the entry go with it', () {
      final st = vault('busy');
      st['tax'] = {
        'scans': [
          {'e': 'e1', 'id': 's1'},
          {'e': 'e2', 'id': 's2'},
        ],
        'claims': [
          {'id': 'c1', 'entryId': 'e1'},
          {'id': 'c2', 'entryId': 'e9'},
        ],
      };
      final done = deleteEntry(st, 'e1')!;
      expect(plain(st['tax']), {
        'scans': [
          {'e': 'e2', 'id': 's2'},
        ],
        'claims': [
          {'id': 'c2', 'entryId': 'e9'},
        ],
      });
      done.undo(st);
      expect((st['tax'] as Map)['claims'], hasLength(2));
    });

    test('Undo keeps what changed while its toast showed', () {
      // The web put the whole vault back, so a spend logged meanwhile was
      // lost.
      final st = vault('busy');
      final done = deleteEntry(st, 'e3')!;
      final ptptn = (st['debts'] as List).cast<Json>().last;
      expect(ptptn['balance'], 9200);
      ptptn['balance'] = 9100; // paid RM 100 meanwhile
      (st['dailyExpenses'] as List).add({'id': 'later', 'amount': 5});
      done.undo(st);
      expect(ptptn['balance'], 8900);
      final ids = [
        for (final e in (st['dailyExpenses'] as List).cast<Json>()) e['id'],
      ];
      expect(ids.indexOf('e3'), 2);
      expect(ids, contains('later'));
      // Twice is once.
      done.undo(st);
      expect(ptptn['balance'], 8900);
      expect(
        (st['dailyExpenses'] as List).where((e) => (e as Map)['id'] == 'e3'),
        hasLength(1),
      );
    });

    test('an unknown id deletes nothing', () {
      final st = vault('busy');
      expect(deleteEntry(st, 'nope'), isNull);
      expect(st['dailyExpenses'], hasLength(25));
    });
  });
}
