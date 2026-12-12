import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/zakat.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

/// The web golden's vaults (tool/web_zakat_golden.mjs).
final vaults =
    (jsonDecode(File('test/golden/entries/zakat.json').readAsStringSync())
            as Json)['vaults']
        as Json;

/// The sample vault with one of the golden's zakat set-ups.
void Function(Json raw) like(String name) => (raw) {
  final v = jsonDecode(jsonEncode(vaults[name])) as Json;
  raw
    ..['shariah'] = v['shariah']
    ..['savings'] = v['savings'] ?? <Object?>[]
    ..['investments'] = v['investments'] ?? <Object?>[];
};

/// A tall view so the whole tab is built (the page is a lazy ListView).
Future<DuitfulState> pumpSavings(
  WidgetTester tester, {
  void Function(Json raw)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 3600 * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(now);
  edit?.call(st.raw);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('tab-savings')));
  await tester.pumpAndSettle();
  return st;
}

String squash(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

String textOf(WidgetTester tester, String key) => [
  for (final t in tester.widgetList<Text>(
    find.descendant(
      of: find.byKey(Key(key)),
      matching: find.byType(Text),
      matchRoot: true,
    ),
  ))
    squash(t.data ?? t.textSpan?.toPlainText() ?? ''),
].join(' | ');

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)).first);
  await tester.tap(find.byKey(Key(key)).first);
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

Json shariah(DuitfulState st) => st.raw['shariah'] as Json;

void main() {
  testWidgets('off: the opt-in row; Set it up opens the settings', (
    tester,
  ) async {
    final st = await pumpSavings(tester, edit: like('off'));
    expect(find.byKey(const Key('zakat-card')), findsNothing);
    expect(
      textOf(tester, 'zakat-optin'),
      'Zakat on wealth | Nisab, haul and the 2.5%, worked out on this phone. '
      '| Set it up',
    );
    await tapKey(tester, 'zakat-enable');
    expect(zakatOn(st.raw), isTrue);
    // No nisab yet: the sheet opens on its own.
    expect(find.byKey(const Key('zakat-sheet')), findsOneWidget);
    await type(tester, 'zakat-goldPrice', '400');
    await tapKey(tester, 'zakat-done');
    expect(find.byKey(const Key('zakat-sheet')), findsNothing);
    expect(shariah(st)['goldPrice'], 400);
    expect(textOf(tester, 'zakat-pill'), 'Below nisab');
    expect(
      textOf(tester, 'zakat-nisab-line'),
      contains('Nisab RM 34,000.00 (85 g gold)'),
    );
  });

  testWidgets('a nisab already set: Set it up shows the card at once', (
    tester,
  ) async {
    final st = await pumpSavings(
      tester,
      edit: (raw) {
        like('above')(raw);
        (raw['shariah'] as Json)['zakatEnabled'] = false;
      },
    );
    await tapKey(tester, 'zakat-enable');
    expect(find.byKey(const Key('zakat-sheet')), findsNothing);
    expect(find.byKey(const Key('zakat-card')), findsOneWidget);
    expect(zakatOn(st.raw), isTrue);
  });

  testWidgets('the card reads like the web', (tester) async {
    final st = await pumpSavings(tester, edit: like('above'));
    final card = zakatCard(st.raw, now)!;
    expect(textOf(tester, 'zakat-pill'), 'Above nisab');
    expect(textOf(tester, 'zakat-due'), squash(card.due));
    expect(squash(card.due), 'RM 1,125.00');
    expect(textOf(tester, 'zakat-note'), '2.5% of your zakatable wealth.');
    expect(
      textOf(tester, 'zakat-nisab-line'),
      'Nisab RM 34,000.00 (85 g gold) · your zakatable wealth RM 45,000.00.',
    );
    expect(
      textOf(tester, 'zakat-row-Immediate debts'),
      'Immediate debts | − RM 2,000.00',
    );
    expect(
      textOf(tester, 'zakat-row-Zakatable wealth'),
      'Zakatable wealth | RM 45,000.00',
    );
    expect(find.byKey(const Key('zakat-paid')), findsOneWidget);
  });

  testWidgets('the bar has words for a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSavings(tester, edit: like('below'));
    final node = tester.getSemantics(find.byKey(const Key('zakat-bar')));
    expect(node.label, 'Towards nisab');
    expect(node.value, '65%');
    handle.dispose();
  });

  testWidgets('no pay button with nothing due or no nisab', (tester) async {
    await pumpSavings(tester, edit: like('below'));
    expect(find.byKey(const Key('zakat-card')), findsOneWidget);
    expect(find.byKey(const Key('zakat-paid')), findsNothing);
  });

  testWidgets('no nisab yet: no pay button either', (tester) async {
    await pumpSavings(tester, edit: like('noNisab'));
    expect(textOf(tester, 'zakat-pill'), 'Set nisab');
    expect(find.byKey(const Key('zakat-paid')), findsNothing);
  });

  testWidgets('Mark zakat paid books it once, with Undo', (tester) async {
    final st = await pumpSavings(tester, edit: like('above'));
    final before = (st.raw['dailyExpenses'] as List).length;
    await tapKey(tester, 'zakat-paid');
    expect(find.textContaining('Zakat recorded'), findsOneWidget);
    expect((st.raw['dailyExpenses'] as List).length, before + 1);
    final entry = (st.raw['dailyExpenses'] as List).last as Json;
    expect(entry['category'], 'Zakat');
    expect(entry['amount'], 1125);
    expect(shariah(st)['haulStart'], '2026-12-10');
    // Paid for this haul: said so, and no second payment.
    expect(find.byKey(const Key('zakat-paid')), findsNothing);
    expect(
      textOf(tester, 'zakat-note'),
      'Paid RM 1,125.00 on 10 December 2026. The next is due when this haul '
      'completes in 354 days.',
    );
    expect(
      textOf(tester, 'zakat-history-0'),
      'Paid 10 December 2026 | RM 1,125.00',
    );

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((st.raw['dailyExpenses'] as List).length, before);
    expect(shariah(st)['haulStart'], isNull);
    expect(shariah(st)['history'], isNull);
    expect(find.byKey(const Key('zakat-paid')), findsOneWidget);
  });

  testWidgets('history reads in words, newest first', (tester) async {
    await pumpSavings(tester, edit: like('history'));
    expect(textOf(tester, 'zakat-history-0'), 'Paid 1 May 2025 | RM 1,000.00');
    expect(textOf(tester, 'zakat-history-4'), 'Paid 1 May 2021 | RM 850.00');
    expect(find.byKey(const Key('zakat-history-5')), findsNothing);
  });

  testWidgets('the sheet opens with the stored figures and switches basis', (
    tester,
  ) async {
    final st = await pumpSavings(tester, edit: like('above'));
    await tapKey(tester, 'zakat-edit');
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('zakat-goldPrice')))
          .controller!
          .text,
      '400',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('zakat-otherAssets')))
          .controller!
          .text,
      '5000',
    );
    expect(find.byKey(const Key('zakat-silverPrice')), findsNothing);

    await tester.tap(find.byKey(const Key('zakat-basis')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Silver — 595 g').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('zakat-goldPrice')), findsNothing);
    await type(tester, 'zakat-silverPrice', '4.10');
    await tapKey(tester, 'zakat-done');
    expect(shariah(st)['nisabBasis'], 'silver');
    expect(shariah(st)['silverPrice'], 4.1);
    // The gold price is kept for later.
    expect(shariah(st)['goldPrice'], 400);
    expect(textOf(tester, 'zakat-nisab-line'), contains('(595 g silver)'));
  });

  testWidgets('closing the sheet saves nothing', (tester) async {
    final st = await pumpSavings(tester, edit: like('above'));
    await tapKey(tester, 'zakat-edit');
    await type(tester, 'zakat-otherAssets', '99999');
    await tapKey(tester, 'zakat-close');
    expect(shariah(st)['otherAssets'], 5000);
  });

  testWidgets('a haul date set in the sheet, and cleared', (tester) async {
    final st = await pumpSavings(tester, edit: like('haulRunning'));
    expect(
      textOf(tester, 'zakat-haul-line'),
      'Haul completes 21 May 2027 — 162 days to go (354-day lunar year).',
    );
    await tapKey(tester, 'zakat-edit');
    expect(textOf(tester, 'zakat-haul'), '1 June 2026');
    await tapKey(tester, 'zakat-haul-clear');
    await tapKey(tester, 'zakat-done');
    expect(shariah(st)['haulStart'], '');
    expect(
      textOf(tester, 'zakat-haul-line'),
      'Tap Edit and set when your haul started to track the lunar year.',
    );
  });

  testWidgets('the picker offers no day after today', (tester) async {
    await pumpSavings(tester, edit: like('above'));
    await tapKey(tester, 'zakat-edit');
    await tapKey(tester, 'zakat-haul');
    final picker = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    expect(picker.lastDate, DateTime(2026, 12, 10));
  });

  testWidgets('Stop tracking keeps the figures', (tester) async {
    final st = await pumpSavings(tester, edit: like('above'));
    await tapKey(tester, 'zakat-disable');
    expect(find.byKey(const Key('zakat-optin')), findsOneWidget);
    expect(shariah(st)['goldPrice'], 400);
    expect(shariah(st)['otherAssets'], 5000);
  });
}
