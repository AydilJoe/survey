// Kira's story (lib/story): the facts are percentages and days only, the
// slides count up and move, tap goes on, reduced motion shows the end state,
// and Share sends a story-sized picture. Made-up entries only.
import 'dart:io';

import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/story/story_facts.dart';
import 'package:duitful/story/story_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 11, 12);
const today = '2026-12-11';

Json sample() => {
  'guideSeen': true,
  'debts': [
    {'id': 'd1', 'name': 'Card', 'balance': 900, 'apr': 18, 'minPayment': 50},
  ],
  'income': [
    {'id': 'i1', 'name': 'Salary', 'amount': 3000, 'month': '2026-11'},
  ],
  'expenses': [
    {'id': 'b1', 'name': 'Rent', 'amount': 1000, 'month': '2026-11', 'day': 1},
  ],
  'dailyExpenses': [
    {
      'id': 'e1',
      'date': '2026-11-01',
      'amount': 300,
      'kind': 'expense',
      'category': 'Food',
    },
    {
      'id': 'e2',
      'date': '2026-11-03',
      'amount': 100,
      'kind': 'expense',
      'category': 'Transport',
    },
    {
      'id': 'e3',
      'date': '2026-11-04',
      'amount': 100,
      'kind': 'expense',
      'category': 'Food',
    },
    {
      'id': 'p1',
      'date': '2026-11-10',
      'amount': 100,
      'kind': 'debt',
      'debtId': 'd1',
    },
    {
      'id': 'e4',
      'date': '2026-12-02',
      'amount': 20,
      'kind': 'expense',
      'category': 'Food',
    },
  ],
};

void main() {
  group('the facts', () {
    test('a month: days, debt cleared, top category, kept, persona', () {
      final f = storyForMonth(sample(), '2026-11', today);
      expect(f.label, 'November 2026');
      expect(f.daysInRange, 30);
      expect(f.daysLogged, 4);
      // 900 owed now + 100 paid since 1 Nov = 1000 at the start; 100 paid.
      expect(f.debtPct, 10);
      expect(f.debtFree, isFalse);
      expect(f.topCategory, 'Food');
      expect(f.topPct, 80);
      // 3000 in, 500 spent, 1000 bills: half kept.
      expect(f.keptPct, 50);
      expect(f.persona.id, 'debt');
      expect(f.slides, [
        StorySlideKind.intro,
        StorySlideKind.logged,
        StorySlideKind.debt,
        StorySlideKind.top,
        StorySlideKind.kept,
        StorySlideKind.persona,
        StorySlideKind.outro,
      ]);
    });

    test('no slide ever carries an amount', () {
      for (final f in [
        storyForMonth(sample(), '2026-11', today),
        storyForYear(sample(), 2026, today),
      ]) {
        for (final line in storyTexts(f)) {
          expect(line, isNot(contains('RM')), reason: line);
          for (final n in [
            '300',
            '900',
            '1000',
            '1,000',
            '3000',
            '3,000',
            '500',
          ]) {
            expect(line, isNot(contains(n)), reason: line);
          }
        }
      }
    });

    test('debt-free when every debt is at zero and something was paid', () {
      final st = sample();
      (st['debts'] as List).first['balance'] = 0;
      final f = storyForMonth(st, '2026-11', today);
      expect(f.debtFree, isTrue);
      expect(f.slides, contains(StorySlideKind.debtFree));
      expect(f.slides, isNot(contains(StorySlideKind.debt)));
      expect(f.persona.id, 'debt');
    });

    test(
      'a year stops at today; the year is on offer in December and January',
      () {
        final f = storyForYear(sample(), 2026, today);
        expect(f.year, isTrue);
        expect(f.end, today);
        expect(f.label, '2026');
        expect(storyYearOnOffer('2026-12-11'), 2026);
        expect(storyYearOnOffer('2027-01-05'), 2026);
        expect(storyYearOnOffer('2026-06-05'), isNull);
        expect(storyLastMonth('2027-01-05'), '2026-12');
        expect(storyLastMonth('2026-12-11'), '2026-11');
      },
    );

    test('an empty month has nothing to tell', () {
      final f = storyForMonth(sample(), '2026-05', today);
      expect(storyHasData(f), isFalse);
      expect(f.persona.id, 'fresh');
    });
  });

  group('the slides', () {
    Future<void> openFromReports(
      WidgetTester tester, {
      bool still = false,
    }) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      addTearDown(tester.view.reset);
      final st = DuitfulState.coerce(sample(), now: now);
      Widget app = DuitfulApp(vault: VaultController.unlocked(st), now: now);
      if (still) {
        app = MediaQuery(
          data: const MediaQueryData(
            disableAnimations: true,
            size: Size(360, 780),
          ),
          child: app,
        );
      }
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('menu-reports')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('story-card')), findsOneWidget);
      expect(find.byKey(const Key('story-open-year')), findsOneWidget);
      await tester.tap(find.byKey(const Key('story-open-month')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    String text(WidgetTester tester, String key) =>
        (tester.widget(find.byKey(Key(key))) as Text).data!;

    testWidgets('open, count up, tap on, close', (tester) async {
      await openFromReports(tester);
      expect(find.byKey(const Key('story-page')), findsOneWidget);
      expect(text(tester, 'story-figure'), 'November 2026');
      expect(find.byKey(const Key('story-tag')), findsOneWidget);

      // Tap the right side: the days slide, counting up to 4.
      await tester.tapAt(const Offset(300, 400));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 1500));
      expect(text(tester, 'story-kicker'), 'You checked in on');
      expect(text(tester, 'story-figure'), '4');

      // The next slide comes by itself.
      await tester.pump(kStorySlideTime);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(text(tester, 'story-figure'), '10%');

      // The left side goes back.
      await tester.tapAt(const Offset(30, 400));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 1500));
      expect(text(tester, 'story-figure'), '4');

      await tester.tap(find.byKey(const Key('story-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const Key('story-page')), findsNothing);
    });

    testWidgets('reduced motion shows each end state at once', (tester) async {
      await openFromReports(tester, still: true);
      await tester.tapAt(const Offset(300, 400));
      await tester.pump();
      expect(text(tester, 'story-figure'), '4');
      // No auto-advance.
      await tester.pump(kStorySlideTime * 2);
      expect(text(tester, 'story-figure'), '4');
      await tester.tap(find.byKey(const Key('story-close')));
      await tester.pumpAndSettle();
    });

    testWidgets('Share sends a story-sized picture', (tester) async {
      final dir = Directory.systemTemp.createTempSync('story');
      addTearDown(() => dir.deleteSync(recursive: true));
      storyTempDir = () async => dir;
      String? sent, said;
      storySharer = (path, text) async {
        sent = path;
        said = text;
      };
      await openFromReports(tester);
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('story-share')));
        for (var i = 0; i < 50 && sent == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      expect(sent, endsWith('.png'));
      expect(File(sent!).lengthSync(), greaterThan(1000));
      expect(said, 'My November 2026 with Kira on Duitful');
      expect(said, isNot(contains('RM')));
      await tester.tap(find.byKey(const Key('story-close')));
      await tester.pump(const Duration(milliseconds: 600));
    });
  });
}
