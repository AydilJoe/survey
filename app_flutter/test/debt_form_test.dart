import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/debt_form.dart';
import 'package:duitful/data/state.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the web app's Add debt form, edit dialog, Delete and paid-off sheet
/// did (tool/web_debts_golden.mjs).
final golden = jsonDecode(
  File('test/golden/entries/debts.json').readAsStringSync(),
) as Json;
final views = (golden['views'] as Json).cast<String, Json>();

Json vault(String name) =>
    jsonDecode(jsonEncode(views[name]!['state'])) as Json;
List<Json> debtsOf(Json st) => (st['debts'] as List).cast<Json>();
String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

DebtKind kindOf(String k) => DebtKind.values.firstWhere((x) => x.name == k);

void setField(DebtDraft f, String key, String v) => switch (key) {
  'name' => f.name = v,
  'balance' => f.balance = v,
  'apr' => f.apr = v,
  'minPayment' => f.minPayment = v,
  'installment' => f.installment = v,
  'monthsLeft' => f.monthsLeft = v,
  'termMonths' => f.termMonths = v,
  'contract' => f.contract = v,
  'principal' => f.principal = v,
  'totalProfit' => f.totalProfit = v,
  'tenureMonths' => f.tenureMonths = v,
  'monthsPaid' => f.monthsPaid = v,
  'dueDay' => f.dueDay = v,
  'extraEffect' => f.extraEffect = v,
  'lockInPenaltyPct' => f.lockInPenaltyPct = v,
  _ => throw ArgumentError(key),
};

/// The edit dialog's fields for that kind, as the web lists them.
Map<String, String> fieldsOf(DebtDraft f) => switch (f.kind) {
  DebtKind.standard => {
    'name': f.name,
    'balance': f.balance,
    'apr': f.apr,
    'minPayment': f.minPayment,
    'dueDay': f.dueDay,
    'extraEffect': f.extraEffect,
    'lockInPenaltyPct': f.lockInPenaltyPct,
  },
  DebtKind.installment => {
    'name': f.name,
    'installment': f.installment,
    'monthsLeft': f.monthsLeft,
    'termMonths': f.termMonths,
    'dueDay': f.dueDay,
    'extraEffect': f.extraEffect,
    'lockInPenaltyPct': f.lockInPenaltyPct,
  },
  DebtKind.islamic => {
    'name': f.name,
    'contract': f.contract,
    'principal': f.principal,
    'totalProfit': f.totalProfit,
    'tenureMonths': f.tenureMonths,
    'monthsPaid': f.monthsPaid,
    'dueDay': f.dueDay,
    'extraEffect': f.extraEffect,
    'lockInPenaltyPct': f.lockInPenaltyPct,
  },
};

/// Adds the web refused or did nothing with, and the field the app names.
const refusedAdds = {
  'card-penalty-over': {'lockInPenaltyPct': 'Up to 20%.'},
  'card-spaces': {'name': 'Enter a name.'},
  'card-day0': {'dueDay': 'Pick a day from 1 to 31.'},
  'card-huge': {'balance': 'That’s too large. Up to 100,000,000.'},
  'plan-no-months': {'monthsLeft': 'Enter the months left.'},
  'islamic-no-principal': {'principal': 'Enter the financed amount.'},
};

void main() {
  test('the APR picker, the contracts and the extra payment rules', () {
    final form = golden['form'] as Json;
    expect(kAprPrompt, form['aprPrompt']);
    expect([
      for (final (group, options) in kAprPresets)
        {
          'group': group,
          'options': [
            for (final o in options)
              {'value': o.value, 'label': o.label, 'effect': o.effect},
          ],
        },
    ], form['aprPresets']);
    expect([
      for (final (id, label, note) in kContracts)
        {'id': id, 'label': label, 'note': note},
    ], form['contracts']);
    expect([
      for (final (v, label) in kExtraEffects) [v, label],
    ], form['extraEffects']);
  });

  test('the free count above the list', () {
    for (final MapEntry(key: name, value: v) in views.entries) {
      expect(
        debtsFreeCount(vault(name), pro: false),
        (v['summary'] as Json)['freeCount'],
        reason: name,
      );
      expect(debtsFreeCount(vault(name), pro: true), isNull);
    }
  });

  group('Add debt', () {
    for (final c in (golden['adds'] as List).cast<Json>()) {
      test(c['id'], () {
        final st = vault(c['base'] as String);
        final before = debtsOf(st).map((d) => d['id']).toSet();
        final kind = kindOf(c['kind'] as String);
        if (c['gatedOnPill'] != null) {
          // Picking Pay later at the limit says why, before any typing.
          expect(debtGate(st, kind, pro: false), c['gatedOnPill']);
          expect(debtGate(st, kind, pro: true), isNull);
          return;
        }
        final f = DebtDraft(kind: kind);
        for (final MapEntry(:key, :value) in (c['f'] as Json).entries) {
          setField(f, key, value as String);
        }
        if (c['brand'] != null) f.brand = c['brand'] as String;
        if (c['preset'] != null) {
          applyAprPreset(
            f,
            kAprPresets
                .expand((g) => g.$2)
                .firstWhere((p) => p.value == c['preset']),
          );
        }
        final shown = c['shown'] as Json;
        expect(f.apr, shown['apr']);
        expect(f.extraEffect, shown['extraEffect']);
        if (kind == DebtKind.islamic) {
          expect(
            islamicPreview(f) == null ? null : squash(islamicPreview(f)!),
            shown['preview'],
          );
          expect(contractNote(f.contract), shown['contractNote']);
        }

        final changed = c['changed'] as Json;
        final added = (changed['debts'] as List?)
            ?.cast<Json>()
            .where((d) => !before.contains(d['id']))
            .toList();
        final r = addDebt(
          st,
          f,
          () => added?.single['id'] as String? ?? 'new-id',
          pro: false,
        );

        if (c['id'] == 'card-blank') {
          // Fixed: the web added "Store card" owing RM 0.00.
          expect(added!.single['balance'], 0);
          expect(r, isA<DebtRefused>());
          expect((r as DebtRefused).errors, {'balance': 'Enter the balance.'});
          return;
        }
        if (c['paywall'] != null) {
          expect(r, isA<DebtGated>());
          expect((r as DebtGated).reason, c['paywall']);
          expect(debtsOf(st).map((d) => d['id']).toSet(), before);
          return;
        }
        if (added == null) {
          // The web refused (the browser's checks) or silently did nothing.
          expect(c['toast'], isNull);
          expect(changed, isEmpty);
          expect(r, isA<DebtRefused>());
          expect((r as DebtRefused).errors, refusedAdds[c['id']]);
          for (final k in (c['invalid'] as List)) {
            expect((r).errors.keys, contains(k));
          }
          return;
        }
        expect(r, isA<DebtSaved>());
        expect((r as DebtSaved).toast, c['toast']);
        expect(debtsOf(st), changed['debts']);
        if (changed.containsKey('shariah')) {
          expect(st['shariah'], changed['shariah']);
        }
      });
    }

    test('Islamic financing is added past the free limit', () {
      final st = vault('lockin');
      expect(debtGate(st, DebtKind.standard, pro: false), isNotNull);
      expect(debtGate(st, DebtKind.islamic, pro: false), isNull);
    });
  });

  group('Edit debt', () {
    for (final c in (golden['edits'] as List).cast<Json>()) {
      test(c['id'], () {
        final st = vault(c['base'] as String);
        final d = debtsOf(st).firstWhere((x) => x['id'] == c['debt']);
        final shown = c['shown'] as Json;
        final f = DebtDraft.of(d);
        expect(fieldsOf(f), shown['fields']);
        expect([if (debtEditHint(d) != null) debtEditHint(d)], shown['hints']);
        for (final MapEntry(:key, :value) in (c['f'] as Json).entries) {
          setField(f, key, value as String);
        }
        final r = editDebt(st, c['debt'] as String, f);
        final changed = c['changed'] as Json;
        switch (c['id']) {
          case 'card-rule-set':
            // Fixed: the web's step rule refused a 1.25% penalty.
            expect(c['open'], isTrue);
            expect(r, isA<DebtSaved>());
            expect(d['extraEffect'], 'no_savings');
            expect(d['lockInPenaltyPct'], 1.25);
            return;
          case 'card-huge':
            // Fixed: the web's edit had no cap on a balance.
            expect(changed, isNotEmpty);
            expect(r, isA<DebtRefused>());
            expect((r as DebtRefused).errors, {
              'balance': 'That’s too large. Up to 100,000,000.',
            });
            return;
        }
        if (c['open'] == true) {
          expect(changed, isEmpty);
          expect(r, isA<DebtRefused>());
          expect(
            (r as DebtRefused).errors.keys,
            containsAll(c['invalid'] as List),
          );
          return;
        }
        expect(r, isA<DebtSaved>());
        expect((r as DebtSaved).toast, c['toast']);
        expect(debtsOf(st), changed['debts']);
      });
    }
  });

  group('Delete', () {
    for (final c in (golden['deletes'] as List).cast<Json>()) {
      test(c['debt'], () {
        final st = vault(c['base'] as String);
        final was = jsonEncode(st['debts']);
        final d = deleteDebt(st, c['debt'] as String)!;
        expect(d.toast, c['toast']);
        expect(c['actions'], ['Undo']);
        expect(debtsOf(st), (c['changed'] as Json)['debts']);
        d.undo(st);
        expect(jsonEncode(st['debts']), was);
      });
    }
  });

  group('paid off', () {
    for (final c in (golden['paidOff'] as List).cast<Json>()) {
      test((c['cleared'] as List).join(' '), () {
        final st = vault(c['base'] as String);
        final before = debtBalances(st);
        final ids = (c['cleared'] as List).cast<String>();
        if (c['paid'] != null) {
          (st['dailyExpenses'] as List).add({
            'id': 'pay-1',
            'kind': 'debt',
            'debtId': ids.first,
            'amount': c['paid'],
            'date': '2026-12-09',
            'note': '',
          });
        }
        for (final d in debtsOf(st)) {
          if (ids.contains(d['id'])) d['balance'] = 0;
        }
        final cleared = debtsClearedSince(before, st);
        expect(cleared.map((d) => d['id']), ids);
        final v = paidOffView(st, cleared);
        expect(v.title, c['title']);
        // Fixed: debt-free said "You're debt-free." under "Debt-free."
        expect(
          squash(v.sub),
          (c['sub'] as String).replaceFirst(" You're debt-free.", ''),
        );
        expect(v.stats.map(squash), c['stats']);
        expect(v.done, c['done']);
        expect(v.debtFree, c['done'] == 'Celebrate');
      });
    }

    test('data that arrives already paid off does not cheer', () {
      final st = vault('single');
      debtsOf(st).single['balance'] = 0;
      final before = debtBalances(st);
      expect(debtsClearedSince(before, st), isEmpty);
    });
  });
}
