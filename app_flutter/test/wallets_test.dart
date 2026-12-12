import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/state.dart';
import 'package:duitful/data/wallets.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the web app's Wallets card, detail sheet, add / edit sheet, Move
/// money, Adjust to actual, Archive and the ✕ on a move did
/// (tool/web_wallets_golden.mjs).
final golden = jsonDecode(
  File('test/golden/entries/wallets.json').readAsStringSync(),
) as Json;
final vaults = (golden['vaults'] as Json).cast<String, Json>();
final views = (golden['views'] as Json).cast<String, Json>();
List<Json> section(String k) => (golden[k] as List).cast<Json>();

final now = DateTime.fromMillisecondsSinceEpoch(1796864400000);
const today = '2026-12-10';

Json vault(String name) => jsonDecode(jsonEncode(vaults[name])) as Json;
Object? plain(Object? x) => jsonDecode(jsonEncode(x));
String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

String Function() counter() {
  var n = 0;
  return () => 'new-${n++}';
}

Json withoutId(Object? x) => {...plain(x) as Json}..remove('id');

/// The web's card in the shape the tests compare.
List<Json> webRows(Json card) => [
  for (final r in (card['rows'] as List).cast<Json>())
    if (!r.containsKey('empty'))
      {
        'name': r['name'],
        'sub': r['sub'],
        'bal': squash(r['bal'] as String),
        'neg': r['neg'],
      },
];

List<Json> appRows(Iterable<WalletRowView> rows) => [
  for (final r in rows)
    {'name': r.name, 'sub': r.sub, 'bal': squash(r.bal), 'neg': r.neg},
];

void main() {
  group('the card matches the web', () {
    for (final name in views.keys) {
      test(name, () {
        final web = views[name]!;
        final st = vault(name);
        final card = walletsCard(st, now, pro: false);
        final wc = web['card'] as Json;
        expect(appRows(card.rows), webRows(wc));
        if (card.rows.isEmpty) {
          expect(
            squash((wc['rows'] as List).cast<Json>().single['empty'] as String),
            kWalletsEmpty,
          );
        }
        expect(card.total?.let(squash), (wc['total'] as String?)?.let(squash));
        expect(card.canMove, wc['tools']);
        // No "0 of 3" before there's a wallet.
        expect(card.freeCount, card.rows.isEmpty ? isNull : wc['freeCount']);
        final arch = web['archived'] as Json?;
        if (arch == null) {
          expect(card.archivedRows, isEmpty);
          expect(wc['archivedToggle'], isNull);
        } else {
          expect(
            wc['archivedToggle'],
            'Show ${card.archivedRows.length} archived',
          );
          expect(appRows([...card.rows, ...card.archivedRows]), webRows(arch));
        }

        final wallets = (web['wallets'] as Json).cast<String, Json>();
        for (final MapEntry(key: id, value: ww) in wallets.entries) {
          final w = walletById(st, id)!;
          expect(
            walletBalance(st, w, today),
            closeTo(ww['balance'] as num, 1e-9),
          );
          final flows = [
            for (final f in walletFlows(st, w, today)) plain(f.toJson()),
          ];
          final webFlows = [
            for (final f in (ww['flows'] as List).cast<Json>())
              {
                for (final k in ['date', 'amount', 'label', 'kind', 'ref'])
                  k: f[k],
              },
          ];
          expect(flows, webFlows, reason: id);

          final d = walletDetail(st, id, now)!;
          final wd = ww['detail'] as Json;
          expect(d.title, wd['title']);
          expect(d.sub, wd['sub']);
          expect(squash(d.bal), squash(wd['bal'] as String));
          expect(d.actions, wd['actions']);
          expect(d.more, 0);
          expect(
            [
              for (final r in d.rows)
                {
                  'label': r.label,
                  'date': r.date,
                  'amount': squash(r.amount),
                  'in': r.isIn,
                  'del': r.deleteRef,
                },
            ],
            [
              for (final r in (wd['list'] as List).cast<Json>())
                {...r, 'amount': squash(r['amount'] as String)},
            ],
            reason: id,
          );
        }
      });
    }
  });

  group('the add / edit sheet', () {
    /// What the web saved that the app names instead.
    const refused = {
      6: {'opening': 'Enter an amount, or leave it empty.'},
      9: {'date': 'Pick a day up to today.'},
    };
    for (final (i, c) in section('saves').indexed) {
      test(
        'save $i: ${c['f']}${c['edit'] == null ? '' : ' on ${c['edit']}'}',
        () {
          final st = vault(c['base'] as String);
          final edit = c['edit'] as String?;
          final pro = c['pro'] == true;
          final before = plain(st['wallets']);
          if (c['paywall'] != null) {
            expect(edit, isNull);
            final r = saveWallet(st, WalletDraft(), now, pro: pro);
            expect((r as WalletGated).reason, c['paywall']);
            expect(plain(st['wallets']), before);
            return;
          }
          final d = WalletDraft.of(st, edit, now);
          final form = c['form'] as Json;
          expect(d.provider, form['provider']);
          expect(d.name, form['name']);
          expect(d.opening, form['opening']);
          expect(d.date, form['date']);
          expect(d.type, form['type']);
          expect(walletMoreOpen(st, edit, now), form['moreOpen']);
          final f = (c['f'] as Json).cast<String, String>();
          if (f.containsKey('provider')) {
            d.pick(f['provider']!);
            final picked = c['picked'] as Json;
            expect(d.name, picked['name']);
            expect(d.type, picked['type']);
            expect(f['provider'] == 'other', picked['ask']);
          }
          if (f.containsKey('name')) d.name = f['name']!;
          if (f.containsKey('opening')) d.opening = f['opening']!;
          if (f.containsKey('date')) d.date = f['date']!;
          if (f.containsKey('type')) d.type = f['type']!;

          final r = saveWallet(
            st,
            d,
            now,
            id: edit,
            pro: pro,
            newId: counter(),
          );
          final webWallets = (c['wallets'] as List).cast<Json>();
          if (c['error'] != null || refused.containsKey(i)) {
            final errors = (r as WalletRefused).errors;
            expect(errors, refused[i] ?? {'name': c['error']});
            expect(plain(st['wallets']), before);
            return;
          }
          final saved = r as WalletSaved;
          expect(saved.toast, c['toast']);
          final web = edit == null
              ? webWallets.last
              : webWallets.firstWhere((w) => w['id'] == edit);
          expect(withoutId(saved.wallet), withoutId(web));
          expect(
            [for (final w in walletsList(st)) withoutId(w)],
            [for (final w in webWallets) withoutId(w)],
          );
        },
      );
    }
  });

  group('Archive and Bring back', () {
    for (final (i, c) in section('archives').indexed) {
      test('archive $i: ${c['id']} on ${c['base']}', () {
        final st = vault(c['base'] as String);
        final before = plain(st);
        final w = walletById(st, c['id'])!;
        final r = setWalletArchived(
          st,
          c['id'] as String,
          w['archived'] != true,
          pro: false,
        );
        if (c['paywall'] != null) {
          expect((r as WalletArchiveGated).reason, c['paywall']);
          expect(plain(st), before);
          return;
        }
        final done = r as WalletArchived;
        expect(done.toast, c['toast']);
        expect(plain(st['wallets']), c['wallets']);
        expect(
          appRows(walletsCard(st, now, pro: false).rows),
          webRows(c['card'] as Json),
        );
        if (c['then'] != null) {
          (st['wallets'] as List).add({
            ...(st['wallets'] as List).first as Json,
            'id': 'w-new',
            'name': 'New',
            'archived': false,
          });
          final again = setWalletArchived(
            st,
            c['id'] as String,
            false,
            pro: false,
          );
          expect(
            (again as WalletArchiveGated).reason,
            (c['then'] as Json)['paywall'],
          );
          (st['wallets'] as List).removeLast();
        }
        // Undo puts it back.
        done.undo(st);
        expect(plain(st), before);
      });
    }
  });

  group('Move money', () {
    const refused = {
      8: {'date': 'Pick a day up to today.'},
    };
    for (final (i, c) in section('moves').indexed) {
      test('move $i: ${c['from']} → ${c['to']} ${c['amount']}', () {
        final st = vault(c['base'] as String);
        final opened = c['opened'] as Json;
        final start = walletMoveStart(st, c['from'] as String);
        if ((c['from'] as String).isNotEmpty) {
          expect(start.from, opened['from']);
          expect(start.to, opened['to']);
        }
        final before = plain(st['walletMoves']);
        final r = walletMove(
          st,
          now,
          from: c['from'] as String,
          to: c['to'] as String,
          amount: c['amount'] as String,
          date: (c['date'] as String?) ?? today,
          note: (c['note'] as String?) ?? '',
          newId: counter(),
        );
        if (c['error'] != null || refused.containsKey(i)) {
          final errors = (r as WalletMoveRefused).errors;
          expect(
            errors.values,
            contains(refused[i]?.values.single ?? c['error']),
          );
          expect(plain(st['walletMoves']), before);
          return;
        }
        final moved = r as WalletMoved;
        expect(squash(moved.toast), squash(c['toast'] as String));
        expect(withoutId(moved.move), withoutId((c['moves'] as List).last));
        for (final MapEntry(key: id, value: b)
            in (c['balances'] as Json).entries) {
          expect(
            walletBalance(st, walletById(st, id)!, today),
            closeTo(b as num, 1e-9),
          );
        }
      });
    }
  });

  group('Adjust to actual', () {
    for (final (i, c) in section('adjusts').indexed) {
      test('adjust $i: ${c['id']} to ${c['value']}', () {
        final st = vault(c['base'] as String);
        final w = walletById(st, c['id'])!;
        final head = c['head'] as Json;
        expect(walletAdjustTitle(w), head['title']);
        expect(
          squash(walletAdjustNow(st, w, now)),
          squash(head['now'] as String),
        );
        final typed = c['value'] as String;
        expect(
          walletAdjustPreview(st, w, typed, now)?.let(squash),
          (c['preview'] as String?)?.let(squash),
        );
        final before = plain(st['walletMoves']);
        final r = walletAdjust(
          st,
          c['id'] as String,
          typed,
          now,
          newId: counter(),
        );
        if (c['stillOpen'] == true) {
          // The web did nothing and said nothing; the app asks.
          expect((r as WalletAdjustRefused).error, "Enter what's in it now.");
          expect(plain(st['walletMoves']), before);
          return;
        }
        if (c['toast'] == null) {
          expect(r, isA<WalletAdjustSame>());
          expect(plain(st['walletMoves']), before);
          return;
        }
        final done = r as WalletAdjusted;
        expect(squash(done.toast), squash(c['toast'] as String));
        expect(withoutId(done.move), withoutId((c['moves'] as List).last));
        expect(walletBalance(st, w, today), closeTo(c['balance'] as num, 1e-9));
      });
    }
  });

  group('the ✕ on a move', () {
    for (final c in section('deletes')) {
      test('delete ${c['move']}', () {
        final st = vault(c['base'] as String);
        final before = plain(st['walletMoves']);
        final r = deleteWalletMove(st, c['move'] as String)!;
        expect(plain(st['walletMoves']), c['moves']);
        expect(
          squash(walletDetail(st, c['wallet'] as String, now)!.bal),
          squash((c['detail'] as Json)['bal'] as String),
        );
        for (final MapEntry(key: id, value: b)
            in (c['balances'] as Json).entries) {
          expect(
            walletBalance(st, walletById(st, id)!, today),
            closeTo(b as num, 1e-9),
          );
        }
        // Undo puts it back where it was.
        r.undo(st);
        expect(plain(st['walletMoves']), before);
      });
    }
  });

  test('a day from another year carries it', () {
    expect(walletDay('2026-01-01', now), '1 Jan');
    expect(walletDay('2025-12-31', now), '31 Dec 2025');
  });

  test('the detail sheet says how many older moves it leaves out', () {
    final st = vault('one');
    (st['dailyExpenses'] as List).addAll([
      for (var i = 0; i < 45; i++)
        {
          'id': 'x$i',
          'kind': 'expense',
          'date': '2026-12-0${1 + i % 9}',
          'amount': 1,
          'walletId': 'w-cash',
        },
    ]);
    final d = walletDetail(st, 'w-cash', now)!;
    expect(d.rows.length, kWalletHistoryMax + 1);
    expect(d.more, 6);
  });
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
