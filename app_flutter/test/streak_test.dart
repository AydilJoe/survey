import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/streak.dart';
import 'package:duitful/data/reminders.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

String _p(int n) => n.toString().padLeft(2, '0');
String _at(DateTime d) =>
    '${d.year}-${_p(d.month)}-${_p(d.day)} ${_p(d.hour)}:${_p(d.minute)}';

void main() {
  widgetTests();
  final g = jsonDecode(
    File('test/fixtures/streak_golden.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final vaults = g['vaults'] as Map<String, dynamic>;
  Map<String, Object?> v(String k) =>
      jsonDecode(jsonEncode(vaults[k])) as Map<String, Object?>;

  test('computeStreak matches streak.js', () {
    for (final c in g['compute'] as List) {
      final got = computeStreak(v(c['vault']), c['today']).toJson();
      expect(
        jsonDecode(jsonEncode(got)),
        c['info'],
        reason: '${c['vault']} ${c['today']}',
      );
    }
  });

  test('streakLapseIndex matches streak.js', () {
    for (final c in g['lapse'] as List) {
      expect(
        streakLapseIndex(v(c['vault']), c['day']),
        c['index'],
        reason: '${c['vault']} ${c['day']}',
      );
    }
  });

  test('reminder lines match streak.js', () {
    for (final c in g['lines'] as List) {
      final d = DateTime.parse(c['day']);
      final m = streakReminderFor(d, c['n'], c['lapse']);
      expect(
        [m.tier, m.title, m.body],
        [c['tier'], c['title'], c['body']],
        reason: '${c['n']} ${c['day']} ${c['lapse']}',
      );
    }
  });

  test('evening reminders match streak.js', () {
    for (final c in g['evenings'] as List) {
      final now = DateTime.parse(c['now']);
      final all = streakNativeReminders(v(c['vault']), now);
      // Tonight and tomorrow are the web's; the later nights are ours.
      final web = DateTime(now.year, now.month, now.day + 2);
      final out = all.where((o) => o.at.isBefore(web));
      expect(all.length - out.length, out.isEmpty ? 0 : 3);
      expect(
        [
          for (final o in out)
            {'title': o.title, 'body': o.body, 'at': _at(o.at)},
        ],
        c['out'],
        reason: '${c['vault']} ${c['now']}',
      );
    }
  });

  test('evenings 1, 2, 4, 7 and 14, then quiet', () {
    final st = <String, Object?>{
      'dailyExpenses': [
        {'id': 'e', 'date': '2026-12-13', 'kind': 'expense', 'amount': 5},
      ],
    };
    streakSet(st, enabled: true, reminder: true);
    final out = streakNativeReminders(st, DateTime(2026, 12, 14, 9));
    expect(
      [for (final o in out) _at(o.at)],
      [
        '2026-12-14 20:30',
        '2026-12-15 20:30',
        '2026-12-17 20:30',
        '2026-12-20 20:30',
        '2026-12-27 20:30',
      ],
    );
    // By the later nights the streak is over: the gentle lines from the
    // first, one each, though the nights between them are skipped.
    expect(out[2].title, contains('Have you given up'));
    expect({for (final o in out.skip(2)) o.title}.length, 3);
    for (final o in out) {
      expect('${o.title}${o.body}', isNot(contains('RM')));
    }
    // Opened again a week into the lapse: no line comes twice.
    final late = streakNativeReminders(st, DateTime(2026, 12, 20, 9));
    expect({for (final o in late) o.title}.length, 5);
    // Checked in tonight: the other four stay.
    streakNoSpendToday(st, '2026-12-14');
    expect(
      streakNativeReminders(st, DateTime(2026, 12, 14, 9)).first.at.day,
      15,
    );
  });

  test('no-spend check-in and settings', () {
    final st = <String, Object?>{};
    streakSet(st, enabled: true, reminder: true);
    streakNoSpendToday(st, '2026-12-14');
    final info = computeStreak(st, '2026-12-14');
    expect(info.checkedInToday, isTrue);
    expect(info.todayKind, 'no-spend');
    expect(info.current, 1);
    streakSet(st, reminder: false);
    expect(streakNativeReminders(st, DateTime(2026, 12, 14, 9)), isEmpty);
  });
}

Future<VaultController> _pumpEmpty(WidgetTester tester) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 780 * 3);
  addTearDown(tester.view.reset);
  final v = VaultController.unlocked(DuitfulState.empty());
  await tester.pumpWidget(DuitfulApp(vault: v, now: _wNow));
  await tester.pumpAndSettle();
  return v;
}

final _wNow = DateTime(2026, 12, 10, 9);

void widgetTests() {
  testWidgets('No spend today checks in from the Today card', (tester) async {
    final v = await _pumpEmpty(tester);
    expect(find.byKey(const Key('streak-pill')), findsOneWidget);
    expect(find.text('0d'), findsOneWidget);
    // Better than the web: a 44px tap area around the 28px chip.
    expect(
      tester.getSize(find.byKey(const Key('streak-pill'))).height,
      greaterThanOrEqualTo(44),
    );
    expect(find.text('Nothing logged today.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn-no-spend-today')));
    await tester.pumpAndSettle();
    expect(find.text('Checked in — no spend today.'), findsOneWidget);
    expect(find.text('No spend day logged.'), findsOneWidget);
    expect(find.byKey(const Key('btn-no-spend-today')), findsNothing);
    expect(find.text('1d'), findsOneWidget);
    final s = v.state.raw['streak'] as Map;
    expect(s['noSpendDates'], ['2026-12-10']);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the streak sheet shows the week and checks in', (tester) async {
    final v = await _pumpEmpty(tester);
    await tester.tap(find.byKey(const Key('streak-pill')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('streak-sheet')), findsOneWidget);
    expect(find.text('0 days'), findsWidgets);
    expect(
      find.text('Log an entry or tap No spend today to start.'),
      findsOneWidget,
    );
    expect(find.text('1 of 1 left'), findsOneWidget);
    expect(find.text('Free freeze this week'), findsOneWidget);
    expect(find.byKey(const Key('streak-day-2026-12-07')), findsOneWidget);
    expect(find.byKey(const Key('streak-day-2026-12-13')), findsOneWidget);
    await tester.tap(find.byKey(const Key('streak-sheet-nospend')));
    await tester.pumpAndSettle();
    expect(find.text('Checked in today (no spend).'), findsOneWidget);
    expect(find.byKey(const Key('streak-sheet-nospend')), findsNothing);
    expect(find.text('1 day'), findsWidgets);
    await tester.tap(find.byKey(const Key('streak-sheet-reminder')));
    await tester.pumpAndSettle();
    expect((v.state.raw['streak'] as Map)['reminder'], false);
    await tester.tap(find.byKey(const Key('streak-close')));
    await tester.pumpAndSettle();
    expect(find.text('No spend day logged.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('streak off hides the chip and the button', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final st = DuitfulState.empty();
    streakSet(st.raw, enabled: false);
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(st), now: _wNow),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('streak-pill')), findsNothing);
    expect(find.byKey(const Key('btn-no-spend-today')), findsNothing);
  });

  test('buildReminders adds the evening check-in', () {
    final st = DuitfulState.empty();
    final list = buildReminders(st, now: DateTime(2026, 12, 10, 9));
    final at = [
      for (final r in list)
        if (r.at != null) r.at!,
    ];
    expect(at, contains(DateTime(2026, 12, 10, 20, 30)));
    expect(at, contains(DateTime(2026, 12, 11, 20, 30)));
    streakSet(st.raw, reminder: false);
    final off = buildReminders(st, now: DateTime(2026, 12, 10, 9));
    expect(off.where((r) => r.at?.hour == 20), isEmpty);
  });
}
