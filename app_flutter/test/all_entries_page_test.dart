import 'package:duitful/data/entries.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'entries_test.dart' show now, vault;

Future<DuitfulState> pumpEntries(
  WidgetTester tester, {
  String name = 'busy',
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 2400 * 3);
  addTearDown(tester.view.reset);
  final st = DuitfulState.coerce(vault(name), now: now);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('today-all-entries')));
  await tester.pumpAndSettle();
  return st;
}

Finder entry(String id) => find.byKey(Key('entry-$id'));

/// Money is written with a no-break space.
Finder says(String text) => find.byWidgetPredicate(
  (w) => w is Text && w.data?.replaceAll(' ', ' ') == text,
);

Future<void> menu(WidgetTester tester, String id, String item) async {
  await tester.tap(find.byKey(Key('entry-menu-$id')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('entry-$item')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Home\'s Today card opens All entries, by day', (tester) async {
    final st = await pumpEntries(tester);
    final v = allEntriesView(st.raw, now);
    expect(find.byKey(const Key('all-entries')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('entries-month-total'))).data,
      v.monthTotal,
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('entries-month-count'))).data,
      '${v.monthCount}',
    );
    for (final d in v.days) {
      expect(find.byKey(Key('entries-day-${d.date}')), findsOneWidget);
      for (final r in d.rows) {
        expect(entry(r.id), findsOneWidget);
      }
    }
    // Newest first.
    expect(
      tester.getTopLeft(entry('e8')).dy,
      lessThan(tester.getTopLeft(entry('e1')).dy),
    );
    // A debt payment can't be split.
    await tester.tap(find.byKey(const Key('entry-menu-e3')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('entry-split')), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sub-page-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('all-entries')), findsNothing);
    expect(find.byKey(const Key('home-hero')), findsOneWidget);
  });

  testWidgets('the filter finds what search finds', (tester) async {
    await pumpEntries(tester);
    await tester.enterText(
      find.byKey(const Key('entries-filter')),
      'food budget',
    );
    await tester.pumpAndSettle();
    expect(entry('e6'), findsOneWidget);
    expect(entry('e1'), findsNothing);

    await tester.enterText(find.byKey(const Key('entries-filter')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No matches for “zzz”.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('entries-no-match-clear')));
    await tester.pumpAndSettle();
    expect(entry('e1'), findsOneWidget);
  });

  testWidgets('the wallet filter', (tester) async {
    await pumpEntries(tester);
    await tester.tap(find.byKey(const Key('entries-wallet')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maybank').last);
    await tester.pumpAndSettle();
    expect(entry('e2'), findsOneWidget);
    expect(entry('e1'), findsNothing);
  });

  testWidgets('Delete says so, and Undo brings it back', (tester) async {
    final st = await pumpEntries(tester);
    await menu(tester, 'e1', 'delete');
    expect(entry('e1'), findsNothing);
    expect(entryById(st.raw, 'e1'), isNull);
    expect(says('Deleted RM 12.50'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(entry('e1'), findsOneWidget);
    expect(entryById(st.raw, 'e1'), isNotNull);
  });

  testWidgets('Edit changes the row in place', (tester) async {
    final st = await pumpEntries(tester);
    await menu(tester, 'e1', 'edit');
    expect(find.byKey(const Key('entry-edit-sheet')), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('entry-edit-amount')),
        matching: find.byType(EditableText),
      ),
      '13.75',
    );
    await tester.tap(find.byKey(const Key('entry-edit-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('entry-edit-sheet')), findsNothing);
    expect(entryById(st.raw, 'e1')!['amount'], 13.75);
    expect(
      find.descendant(of: entry('e1'), matching: says('RM 13.75')),
      findsOneWidget,
    );
  });

  testWidgets('Delete from the edit sheet has Undo too', (tester) async {
    final st = await pumpEntries(tester);
    await menu(tester, 'e2', 'edit');
    await tester.ensureVisible(find.text('Delete entry'));
    await tester.tap(find.text('Delete entry'));
    await tester.pumpAndSettle();
    expect(entryById(st.raw, 'e2'), isNull);
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('nothing logged: add the first entry', (tester) async {
    await pumpEntries(tester, name: 'empty');
    expect(find.byKey(const Key('entries-empty')), findsOneWidget);
    expect(find.byKey(const Key('entries-filter')), findsNothing);
    await tester.tap(find.byKey(const Key('entries-empty-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('all-entries')), findsNothing);
    expect(find.byKey(const Key('money-out-sheet')), findsOneWidget);
  });
}
