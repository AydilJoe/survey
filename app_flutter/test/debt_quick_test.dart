// Quick picks for "Add a debt", the friend you owe, and the "I lent" half
// of the Debts tab with its reminder wordings.
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/i18n.dart';
import 'package:duitful/main.dart';
import 'package:duitful/split/split_core.dart';
import 'package:duitful/split/split_remind.dart';
import 'package:duitful/split/split_share_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

Future<DuitfulState> pumpDebts(
  WidgetTester tester, {
  double width = 360,
  DuitfulState? state,
  void Function(Json raw)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = Size(width * 3, 3000 * 3);
  addTearDown(tester.view.reset);
  final st = state ?? sampleState(now);
  edit?.call(st.raw);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('tab-debts')));
  await tester.pumpAndSettle();
  return st;
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

List<Json> debts(DuitfulState st) => (st.raw['debts'] as List).cast<Json>();

/// One friend, late by nine days.
void lateLoan(Json raw) => raw['split'] = <String, dynamic>{
  'me': 'Aina',
  'out': [
    {
      'id': 'loan1',
      'kind': 'loan',
      'title': 'Money lent',
      'date': '2026-11-01',
      'dueDate': '2026-12-01',
      'total': 50,
      'people': [
        {'id': 'p-ali', 'name': 'Ali', 'amount': 50, 'status': 'open'},
      ],
    },
  ],
};

void main() {
  tearDown(() => debugSetLanguage('en', const {}));

  testWidgets('Atome in two numbers', (tester) async {
    final st = await pumpDebts(tester);
    await tapKey(tester, 'add-debt');
    await tapKey(tester, 'debt-pick-atome');
    await type(tester, 'quick-installment', '100');
    await type(tester, 'quick-monthsLeft', '3');
    expect(
      (tester.widget(find.byKey(const Key('debt-quick-note'))) as Text).data!
          .replaceAll('\u00a0', ' '),
      'RM 300.00 left to pay',
    );
    await tapKey(tester, 'debt-quick-save');
    final d = debts(st).last;
    expect(d['name'], 'Atome');
    expect(d['kind'], 'installment');
    expect(d['brand'], 'atome');
    expect(d['balance'], 300);
    expect(d['minPayment'], 100);
    expect(d['monthsLeft'], 3);
    expect(find.text('Debt added: Atome'), findsOneWidget);
  });

  testWidgets('a card gets the usual rate; commas are fine', (tester) async {
    final st = await pumpDebts(tester);
    await tapKey(tester, 'add-debt');
    await tapKey(tester, 'debt-pick-card');
    await tapKey(tester, 'debt-quick-save');
    expect(find.text('Enter the balance.'), findsOneWidget);
    await type(tester, 'quick-balance', '1,200');
    await type(tester, 'quick-minPayment', '60');
    await tapKey(tester, 'debt-quick-save');
    final d = debts(st).last;
    expect(d['balance'], 1200);
    expect(d['apr'], 18);
    expect(d['minPayment'], 60);
  });

  testWidgets('a comma for the decimal point is refused, not read as 4550', (
    tester,
  ) async {
    final st = await pumpDebts(tester);
    final had = debts(st).length;
    await tapKey(tester, 'add-debt');
    await tapKey(tester, 'debt-pick-card');
    await type(tester, 'quick-balance', '45,50');
    await type(tester, 'quick-minPayment', '10');
    await tapKey(tester, 'debt-quick-save');
    expect(debts(st).length, had);
    expect(find.text('Enter the balance.'), findsOneWidget);
    await type(tester, 'quick-balance', '1,234,567.50');
    await tapKey(tester, 'debt-quick-save');
    expect(debts(st).last['balance'], 1234567.5);
  });

  testWidgets('what was typed goes along to the full form', (tester) async {
    await pumpDebts(tester);
    await tapKey(tester, 'add-debt');
    await tapKey(tester, 'debt-pick-personal');
    await type(tester, 'quick-balance', '5000');
    await tapKey(tester, 'debt-quick-full');
    expect(find.byKey(const Key('debt-sheet')), findsOneWidget);
    String text(String k) =>
        tester.widget<TextField>(find.byKey(Key(k))).controller!.text;
    expect(text('debt-name'), 'Personal loan');
    expect(text('debt-balance'), '5000');
    expect(text('debt-apr'), '10');
  });

  testWidgets('at the free limit the list stays and says why', (tester) async {
    final st = await pumpDebts(
      tester,
      edit: (raw) => (raw['debts'] as List).add({
        'id': 'plan',
        'name': 'Atome',
        'kind': 'installment',
        'balance': 300,
        'installment': 100,
        'minPayment': 100,
        'monthsLeft': 3,
        'apr': 0,
      }),
    );
    final n = debts(st).length;
    await tapKey(tester, 'add-debt');
    await tapKey(tester, 'debt-pick-spaylater');
    expect(find.byKey(const Key('debt-gate')), findsOneWidget);
    expect(find.byKey(const Key('debt-quick')), findsOneWidget);
    expect(debts(st).length, n);
  });

  testWidgets('a friend you owe: added, shown, settled', (tester) async {
    final st = await pumpDebts(tester, state: DuitfulState.empty());
    await tapKey(tester, 'add-debt');
    await tapKey(tester, 'debt-pick-friend');
    await tapKey(tester, 'debt-quick-save');
    expect(find.text('Enter a name.'), findsOneWidget);
    await type(tester, 'quick-who', 'Farah');
    await type(tester, 'quick-amount', '45.50');
    await type(tester, 'quick-what', 'Petrol');
    await tapKey(tester, 'debt-quick-save');
    expect(debts(st), isEmpty, reason: 'not one of the free debts');
    final rec = SplitBook(st, now: now).inList.single;
    expect(rec['from'], 'Farah');
    expect(rec['amount'], 45.5);
    expect(rec['title'], 'Petrol');
    final id = rec['id'];
    expect(find.byKey(const Key('split-owe-card')), findsOneWidget);
    expect(find.text('No cards or loans'), findsOneWidget);
    // Nobody sent a request, so there is nobody to send a receipt to.
    expect(find.byKey(Key('split-paid-share-$id')), findsNothing);
    await tapKey(tester, 'split-settle-$id');
    expect(find.byKey(Key('split-settle-receipt-$id')), findsNothing);
    await tapKey(tester, 'split-settle-plain-$id');
    expect(rec['status'], 'settled');
    expect(find.byKey(const Key('split-owe-card')), findsNothing);
  });

  testWidgets('"I lent someone money" opens the loan form', (tester) async {
    final st = await pumpDebts(tester);
    await tapKey(tester, 'add-debt');
    await tapKey(tester, 'debt-pick-lent');
    await type(tester, 'split-who', 'Ah Kow');
    await type(tester, 'split-amount', '200');
    await tapKey(tester, 'split-save');
    expect(SplitBook(st, now: now).outList.single['kind'], 'loan');
    expect(find.text('Ah Kow · Loan'), findsOneWidget);
  });

  testWidgets('I lent: nobody owes you yet', (tester) async {
    await pumpDebts(tester);
    await tapKey(tester, 'debts-side-lent');
    expect(find.byKey(const Key('split-owed-none')), findsOneWidget);
    expect(find.byKey(const Key('debt-list-card')), findsNothing);
  });

  testWidgets('I lent: who is late, and three wordings', (tester) async {
    final shared = <String>[];
    textSharer = (text, subject) async {
      shared.add(text);
      return true;
    };
    await pumpDebts(tester, edit: lateLoan);
    await tapKey(tester, 'debts-side-lent');
    expect(find.textContaining('Ali is 9 days late'), findsOneWidget);
    await tapKey(tester, 'split-late-remind');
    String preview() =>
        (tester.widget(find.byKey(const Key('remind-preview'))) as Text).data!
            .replaceAll('\u00a0', ' ');
    expect(preview(), startsWith("Hi Ali, hope you're doing well."));
    expect(preview(), contains('the RM 50.00 I lent you'));
    await tapKey(tester, 'remind-short');
    expect(preview(), startsWith('Friendly reminder: RM 50.00'));
    await tapKey(tester, 'remind-other');
    expect(preview(), startsWith('Hi Ali, nak ingatkan sikit'));
    await tapKey(tester, 'split-share-link');
    expect(shared.single, contains('nak ingatkan sikit'));
    expect(shared.single, contains('https://duitful.app/split#'));
  });

  test('in Malay the third wording is English', () {
    debugSetLanguage('ms', const {});
    final st = DuitfulState.empty();
    lateLoan(st.raw);
    final b = SplitBook(st, now: now);
    final rec = b.outList.single;
    final head = remindHead(
      b,
      rec,
      SplitBook.peopleOf(rec).single,
      RemindTone.other,
    )!;
    expect(remindToneLabel(RemindTone.other), 'English');
    expect(head, startsWith("Hi Ali, hope you're doing well."));
  });

  for (final width in [320.0, 412.0]) {
    testWidgets('the picks and forms fit at ${width.toInt()}px', (
      tester,
    ) async {
      await pumpDebts(tester, width: width, edit: lateLoan);
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'add-debt');
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'debt-pick-ptptn');
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'debt-quick-back');
      await tapKey(tester, 'debt-pick-friend');
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'debt-quick-close');
      await tapKey(tester, 'debts-side-lent');
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'split-late-remind');
      expect(tester.takeException(), isNull);
    });
  }
}
