// The home-screen widget's summary and the duitful://action/ quick actions
// (buildWidgetSummary and quickActionFromUrl in app/script.js).
import 'dart:convert';

import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/shell/quick_actions.dart';
import 'package:duitful/split/split_links.dart';
import 'package:duitful/widget/home_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeWidgetKit implements WidgetKit {
  final sent = <Map<String, Object>>[];
  @override
  Future<void> syncWidget(Map<String, Object> summary) async =>
      sent.add(summary);
}

final _now = DateTime(2026, 12, 10, 9);

void main() {
  tearDown(() => widgetKit = const ChannelWidgetKit());

  test('locked: the month ring only, no status, bills or count', () {
    final w = buildWidgetSummary(null, _now, theme: ThemeChoice.aisKacang);
    expect(w['locked'], isTrue);
    expect(w['theme'], 'pastel');
    expect(w['month'], 'December');
    expect(w['daysLeft'], 22);
    expect(w['dayPct'], 32);
    expect(w['daysLeftShort'], '22d');
    expect(w['daysLeftLines'], 'days\nleft');
    expect(w['reviewCount'], 0);
    expect(w['status'], '');
    expect(w['due1Name'], '');
    expect(w['streakDays'], 0);
  });

  test('open: a status word, bill names, never an amount', () {
    final s = sampleState(_now);
    s.raw['pendingTxns'] = [
      {'id': 'p1'},
      {'id': 'p2'},
    ];
    final w = buildWidgetSummary(s, _now, theme: ThemeChoice.kopiAis);
    expect(w['locked'], isFalse);
    expect(w['theme'], 'dark');
    expect(w['reviewCount'], 2);
    expect(w['reviewLine'], '2 to review');
    expect(['On track', 'Careful', 'Over'], contains(w['status']));
    expect(['ok', 'warn', 'over'], contains(w['tone']));
    // No figure from the vault: no RM, no decimal amount anywhere.
    final text = jsonEncode(w);
    expect(text.contains('RM'), isFalse);
    expect(RegExp(r'\d+\.\d\d').hasMatch(text), isFalse);
  });

  test('status: over and careful from the month so far', () {
    final s = DuitfulState.empty();
    s.raw['income'] = [
      {'id': 'i1', 'name': 'Pay', 'amount': 1000, 'month': '2026-12'},
    ];
    s.raw['expenses'] = [
      {'id': 'e1', 'name': 'Rent', 'amount': 900, 'month': '2026-12'},
    ];
    expect(buildWidgetSummary(s, _now)['status'], 'Careful');
    (s.raw['expenses'] as List).first['amount'] = 1200;
    final over = buildWidgetSummary(s, _now);
    expect(over['status'], 'Over');
    expect(over['tone'], 'over');
    (s.raw['expenses'] as List).first['amount'] = 100;
    expect(buildWidgetSummary(s, _now)['status'], 'On track');
  });

  test('when labels: late, today, tomorrow, weekday, in n days', () {
    expect(widgetWhenLabel(-1, _now), 'Late');
    expect(widgetWhenLabel(0, _now), 'Today');
    expect(widgetWhenLabel(1, _now), 'Tomorrow');
    // 10 Dec 2026 is a Thursday: +3 is Sunday.
    expect(widgetWhenLabel(3, _now), 'Sunday');
    expect(widgetWhenLabel(9, _now), 'in 9 days');
  });

  test('themes the widget knows', () {
    expect(widgetTheme(ThemeChoice.system), 'system');
    expect(widgetTheme(ThemeChoice.light), 'light');
    expect(widgetTheme(ThemeChoice.tehAis), 'light');
    expect(widgetTheme(ThemeChoice.riso), 'light');
    expect(widgetTheme(ThemeChoice.dark), 'dark');
    expect(widgetTheme(ThemeChoice.aisKacang), 'pastel');
  });

  test('sync sends only on a change', () async {
    final fake = FakeWidgetKit();
    widgetKit = fake;
    final sync = WidgetSync();
    final s = sampleState(_now);
    expect(await sync.sync(s, _now), isTrue);
    expect(await sync.sync(s, _now), isFalse);
    expect(await sync.sync(null, _now), isTrue);
    expect(fake.sent.last['locked'], isTrue);
    expect(fake.sent, hasLength(2));
  });

  test('quick action links: only known names', () {
    expect(quickActionFromUrl('duitful://action/spend'), QuickAction.spend);
    expect(quickActionFromUrl('DUITFUL://action/Scan'), QuickAction.scan);
    expect(
      quickActionFromUrl('duitful://action/no-spend'),
      QuickAction.noSpend,
    );
    expect(
      quickActionFromUrl('duitful://action/voice?text=nasi%20lemak%2012'),
      QuickAction.voice,
    );
    expect(
      quickActionTextFromUrl('duitful://action/voice?text=nasi%20lemak%2012'),
      'nasi lemak 12',
    );
    expect(quickActionFromUrl('duitful://action/delete-all'), isNull);
    expect(quickActionFromUrl('https://duitful.app/split#x'), isNull);
    expect(quickActionFromUrl('content://x/y.pdf'), isNull);
    expect(quickActionFromUrl(''), isNull);
    final d = QuickActionDedupe();
    expect(d.fresh(QuickAction.scan, _now), isTrue);
    expect(
      d.fresh(QuickAction.scan, _now.add(const Duration(seconds: 1))),
      isFalse,
    );
    expect(
      d.fresh(QuickAction.scan, _now.add(const Duration(seconds: 3))),
      isTrue,
    );
  });

  testWidgets('a widget tap on Spend opens Money out; Split opens a split', (
    tester,
  ) async {
    widgetKit = FakeWidgetKit();
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(sampleState(_now)), now: _now),
    );
    await tester.pumpAndSettle();
    SplitLinks.instance.add(Uri.parse('duitful://action/spend'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('money-out-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const Key('money-out-close')));
    await tester.pumpAndSettle();

    SplitLinks.instance.add(Uri.parse('duitful://action/split'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('split-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const Key('split-close')));
    await tester.pumpAndSettle();

    // An unknown action does nothing.
    SplitLinks.instance.add(Uri.parse('duitful://action/wipe'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('money-out-sheet')), findsNothing);
  });
}
