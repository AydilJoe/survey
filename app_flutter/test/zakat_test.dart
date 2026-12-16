import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/state.dart';
import 'package:duitful/data/zakat.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the web app's Zakat card, its settings dialog, "Mark zakat paid"
/// and "Stop tracking" did (tool/web_zakat_golden.mjs).
final golden = jsonDecode(
  File('test/golden/entries/zakat.json').readAsStringSync(),
) as Json;
final vaults = (golden['vaults'] as Json).cast<String, Json>();
final views = (golden['views'] as Json).cast<String, Json>();
List<Json> section(String k) => (golden[k] as List).cast<Json>();

final now = DateTime.fromMillisecondsSinceEpoch(1796864400000);

Json vault(String name) => jsonDecode(jsonEncode(vaults[name])) as Json;
Object? plain(Object? x) => jsonDecode(jsonEncode(x));
String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// "Paid 2025-05-01" reads "Paid 1 May 2025".
String webHistory(String s) => s.replaceAllMapped(
  RegExp(r'^Paid (\d{4}-\d{2}-\d{2})$'),
  (m) => 'Paid ${zakatIsoDay(m[1]!)}',
);

/// The card as the web drew it, in the shape the tests compare.
Json webCard(Json c) => {
  'pill': c['pill'],
  'tone': c['pillClass'],
  'due': squash(c['due'] as String),
  'note': squash(c['note'] as String),
  'nisabLine': squash(c['nisabLine'] as String),
  'breakdown': [
    for (final r in (c['breakdown'] as List).cast<List>())
      [r[0], squash(r[1] as String)],
  ],
  'haulLine': squash(c['haulLine'] as String),
  'history': [
    for (final r in (c['history'] as List).cast<List>())
      [webHistory(r[0] as String), squash(r[1] as String)],
  ],
};

Json appCard(ZakatCardView v) => {
  'pill': v.pill,
  'tone': v.pillTone,
  'due': squash(v.due),
  'note': squash(v.note),
  'nisabLine': squash(v.nisabLine),
  'breakdown': [
    for (final (a, b) in v.breakdown) [a, squash(b)],
    ['Zakatable wealth', squash(v.total)],
  ],
  'haulLine': squash(v.haulLine),
  'history': [
    for (final (a, b) in v.history) [a, squash(b)],
  ],
};

/// "64.7%" → 0.647.
double webBar(String s) => double.parse(s.replaceAll('%', '')) / 100;

String optinText() =>
    '${kZakatOptin.title} ${kZakatOptin.body} ${kZakatOptin.action}';

const fieldKeys = {
  'zakat-gold-price': 'goldPrice',
  'zakat-silver-price': 'silverPrice',
  'zakat-custom-nisab': 'customNisab',
  'zakat-haul-start': 'haulStart',
  'zakat-other-assets': 'otherAssets',
  'zakat-deductibles': 'deductibles',
};

Json draftValues(ZakatDraft d) => {
  'zakat-gold-price': d.goldPrice,
  'zakat-silver-price': d.silverPrice,
  'zakat-custom-nisab': d.customNisab,
  'zakat-haul-start': d.haulStart,
  'zakat-other-assets': d.otherAssets,
  'zakat-deductibles': d.deductibles,
};

void typeInto(ZakatDraft d, String field, Object? value) {
  switch (field) {
    case 'zakat-nisab-basis':
      d.basis = value as String;
    case 'zakat-include-savings':
      d.includeSavings = value as bool;
    case 'zakat-gold-price':
      d.goldPrice = value as String;
    case 'zakat-silver-price':
      d.silverPrice = value as String;
    case 'zakat-custom-nisab':
      d.customNisab = value as String;
    case 'zakat-haul-start':
      d.haulStart = value as String;
    case 'zakat-other-assets':
      d.otherAssets = value as String;
    case 'zakat-deductibles':
      d.deductibles = value as String;
    default:
      throw ArgumentError(field);
  }
}

/// What the web saved as 0 (or as typed) that the app names instead:
/// (edit, step) → the field's message.
const refused = {
  (1, 0): {'goldPrice': 'Enter a price, or leave it empty for now.'},
  (1, 2): {'goldPrice': 'Enter a price, or leave it empty for now.'},
  (3, 2): {'deductibles': 'Enter an amount, or leave it empty.'},
  (4, 0): {'haulStart': 'Pick a day up to today.'},
};

/// History ids are the web's own counter; the rest must match.
Json withoutIds(Json shariah) => {
  ...shariah,
  'history': [
    for (final h in (shariah['history'] as List).cast<Json>())
      {...h}..remove('id'),
  ],
};

List<Json> entriesWithoutIds(Object? list) => [
  for (final e in ((list as List?) ?? const []).cast<Json>())
    {...e}..remove('id'),
];

void main() {
  group('the card matches the web', () {
    for (final name in views.keys) {
      test(name, () {
        final web = views[name]!;
        final st = vault(name);
        final card = zakatCard(st, now);
        if (web['card'] == null) {
          expect(card, isNull);
          expect(squash(web['optin'] as String), optinText());
          return;
        }
        expect(web['optin'], isNull);
        expect(appCard(card!), webCard(web['card'] as Json));
        expect(
          card.fill,
          closeTo(webBar((web['card'] as Json)['bar'] as String), 0.0006),
        );

        final z = zakatSummary(st, now);
        final ws = web['summary'] as Json;
        final mine = plain(z.toJson()) as Json;
        for (final k in ws.keys) {
          final w = ws[k];
          if (w is num) {
            expect(mine[k], closeTo(w, 1e-9), reason: k);
          } else {
            expect(mine[k], w, reason: k);
          }
        }
        final wh = web['haul'] as Json?;
        if (wh == null) {
          expect(z.haul, isNull);
        } else {
          expect(z.haul!.daysLeft, wh['daysLeft']);
          expect(z.haul!.complete, wh['complete']);
        }
        // Something due and not paid yet: the pay button shows.
        expect(card.canPay, z.due > 0);
      });
    }
  });

  group('Set it up', () {
    for (final (i, e) in section('enables').indexed) {
      test('enable $i from ${e['base']}', () {
        final st = vault(e['base'] as String);
        if (e['keep'] != null) {
          st['shariah'] = {...st['shariah'] as Json, ...e['keep'] as Json};
        }
        setZakatEnabled(st, true);
        final dialog = e['dialog'] as Json;
        expect(zakatNeedsSettings(st), dialog['open']);
        expect(plain(st['shariah']), plain(e['shariah']));
        expect(appCard(zakatCard(st, now)!), webCard(e['card'] as Json));
        final d = ZakatDraft.of(st);
        expect(d.basis, dialog['basis']);
        expect(d.includeSavings, dialog['includeSavings']);
        expect(draftValues(d), dialog['values']);
      });
    }
  });

  group('the settings sheet', () {
    for (final (i, e) in section('edits').indexed) {
      final steps = (e['steps'] as List).cast<Json>();
      final sets = (e['set'] as List).cast<List>();
      test('edit $i on ${e['base']}: opens with the stored figures', () {
        final first = e['first'] as Json;
        final d = ZakatDraft.of(vault(e['base'] as String));
        expect(d.basis, first['basis']);
        expect(d.includeSavings, first['includeSavings']);
        expect(draftValues(d), first['values']);
      });
      for (var s = 0; s < steps.length; s++) {
        test('edit $i step $s: ${sets[s]}', () {
          final st = vault(e['base'] as String);
          final d = ZakatDraft.of(st);
          for (var k = 0; k <= s; k++) {
            typeInto(d, sets[k][0] as String, sets[k][1]);
          }
          final before = plain(st['shariah']);
          final errors = saveZakatSettings(st, d, now);
          final no = refused[(i, s)];
          if (no != null) {
            expect(errors, no);
            expect(plain(st['shariah']), before, reason: 'nothing saved');
            return;
          }
          expect(errors, isEmpty);
          expect(plain(st['shariah']), plain(steps[s]['shariah']));
          if (s == steps.length - 1) {
            expect(appCard(zakatCard(st, now)!), webCard(e['card'] as Json));
          }
        });
      }
    }

    test('a hidden nisab field that does not read keeps its figure', () {
      final st = vault('below');
      final d = ZakatDraft.of(st)
        ..basis = 'silver'
        ..silverPrice = '4.10'
        ..goldPrice = 'abc';
      expect(saveZakatSettings(st, d, now), isEmpty);
      expect((st['shariah'] as Json)['goldPrice'], 400);
      expect((st['shariah'] as Json)['silverPrice'], 4.1);
    });

    test('too large, a bad day, today is fine', () {
      final d = ZakatDraft()
        ..goldPrice = '100000001'
        ..otherAssets = '-1'
        ..haulStart = '2026-13';
      expect(zakatDraftErrors(d, now), {
        'goldPrice': 'That’s too large. Up to 100,000,000.',
        'otherAssets': 'Enter an amount, or leave it empty.',
        'haulStart': 'Pick a day.',
      });
      d
        ..goldPrice = '412.50'
        ..otherAssets = ''
        ..haulStart = '2026-12-10';
      expect(zakatDraftErrors(d, now), isEmpty);
    });
  });

  group('Mark zakat paid', () {
    for (final (i, p) in section('paid').indexed) {
      test('paid $i on ${p['base']}', () {
        var n = 0;
        final st = vault(p['base'] as String);
        final before = plain(st);
        final paid = markZakatPaid(st, now, () => 'id-${n++}');
        final webEntries = entriesWithoutIds(p['entries']);
        if (webEntries.isEmpty) {
          // The web said "you're below nisab" (even with no nisab set);
          // the app has no button to press.
          expect(p['toast'], 'No zakat due yet — you\'re below nisab.');
          expect(paid, isNull);
          expect(zakatCard(st, now)!.canPay, isFalse);
          expect(plain(st), before);
          expect(appCard(zakatCard(st, now)!), webCard(p['card'] as Json));
          return;
        }
        expect(squash(paid!.toast), squash(p['toast'] as String));
        expect(
          withoutIds(plain(st['shariah']) as Json),
          withoutIds(p['shariah'] as Json),
        );
        expect(entriesWithoutIds(st['dailyExpenses']), webEntries);

        // Paid for this haul: the card says so and offers no second payment
        // (the web kept the button and the same figure).
        final card = zakatCard(st, now)!;
        expect(card.canPay, isFalse);
        final web = webCard(p['card'] as Json);
        final due = web['due'] as String;
        expect(
          squash(card.note),
          'Paid $due on 10 December 2026. The next is due when this haul '
          'completes in 354 days.',
        );
        expect({...appCard(card), 'note': ''}, {...web, 'note': ''});
        expect(markZakatPaid(st, now, () => 'again'), isNull);

        paid.undo(st);
        expect(plain(st['shariah']), (before as Json)['shariah']);
        expect(entriesWithoutIds(st['dailyExpenses']), isEmpty);
      });
    }

    test('once the haul completes, the next payment is due', () {
      final st = vault('haulDone');
      expect(zakatCard(st, now)!.canPay, isTrue);
      final paid = markZakatPaid(st, now, () => 'x')!;
      expect(paid.toast, contains('Zakat recorded'));
      final next = now.add(const Duration(days: 354));
      expect(zakatCard(st, next)!.canPay, isTrue);
      expect(
        zakatCard(st, now.add(const Duration(days: 353)))!.canPay,
        isFalse,
      );
    });
  });

  test('Stop tracking keeps every figure', () {
    final web = golden['disable'] as Json;
    final st = vault('above');
    setZakatEnabled(st, false);
    expect(zakatCard(st, now), isNull);
    expect(squash(web['optin'] as String), optinText());
    expect(plain(st['shariah']), plain(web['shariah']));
  });
}
