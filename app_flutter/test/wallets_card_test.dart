import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/wallets.dart';
import 'package:duitful/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);
const today = '2026-12-10';

/// The web golden's vaults (tool/web_wallets_golden.mjs).
final vaults =
    (jsonDecode(File('test/golden/entries/wallets.json').readAsStringSync())
            as Json)['vaults']
        as Json;

/// The sample vault with one of the golden's wallet set-ups.
void Function(Json raw) like(String name) => (raw) {
  final v = jsonDecode(jsonEncode(vaults[name])) as Json;
  raw['wallets'] = v['wallets'] ?? <Object?>[];
  raw['walletMoves'] = v['walletMoves'] ?? <Object?>[];
  for (final k in ['dailyExpenses', 'income', 'expenses']) {
    (raw[k] as List).addAll(((v[k] as List?) ?? const []).cast<Json>());
  }
};

Future<DuitfulState> pumpSavings(
  WidgetTester tester, {
  void Function(Json raw)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 2600 * 3);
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

Future<void> choose(WidgetTester tester, String key, String option) async {
  await tapKey(tester, key);
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

double bal(DuitfulState st, String id) =>
    walletBalance(st.raw, walletById(st.raw, id)!, today);

void main() {
  testWidgets('no wallets: the empty line, no "0 of 3"', (tester) async {
    await pumpSavings(tester);
    expect(textOf(tester, 'wallets-empty'), kWalletsEmpty);
    expect(find.byKey(const Key('wallet-free-count')), findsNothing);
    expect(find.byKey(const Key('wallet-move')), findsNothing);
  });

  testWidgets('add one: the pick fills the name and type', (tester) async {
    final st = await pumpSavings(tester);
    await tapKey(tester, 'add-wallet');
    expect(find.text('Add a wallet'), findsOneWidget);
    await choose(tester, 'wallet-provider', 'Maybank');
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('wallet-name')))
          .controller!
          .text,
      'Maybank',
    );
    await type(tester, 'wallet-opening', '1520.75');
    await tapKey(tester, 'wallet-save');
    expect(find.text('Maybank added'), findsOneWidget);
    final w = walletsList(st.raw).single;
    expect(w['type'], 'bank');
    expect(w['provider'], 'maybank');
    expect(w['opening'], 1520.75);
    expect(textOf(tester, 'wallet-bal-${w['id']}'), 'RM 1,520.75');
    expect(textOf(tester, 'wallet-free-count'), '1 of 3 free wallets used');
  });

  testWidgets('a blank name is asked for', (tester) async {
    final st = await pumpSavings(tester);
    await tapKey(tester, 'add-wallet');
    await choose(tester, 'wallet-provider', 'Other (not listed)');
    await tapKey(tester, 'wallet-save');
    expect(find.text('Give the wallet a name.'), findsOneWidget);
    expect(walletsList(st.raw), isEmpty);
  });

  testWidgets('Ask us to add your bank copies the request', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await pumpSavings(tester);
    await tapKey(tester, 'add-wallet');
    await choose(tester, 'wallet-provider', 'Other (not listed)');
    await type(tester, 'wallet-name', 'Bank Rakyat 1234 me@x.com');
    await tapKey(tester, 'wallet-ask-bank');
    expect(copied, contains('Please add my bank: Bank Rakyat'));
    expect(copied, isNot(contains('1234')));
    expect(copied, isNot(contains('@')));
    expect(find.textContaining('hello@duitful.app'), findsOneWidget);
  });

  testWidgets('the card shows the web figures', (tester) async {
    await pumpSavings(tester, edit: like('busy'));
    expect(textOf(tester, 'wallet-bal-w-cash'), 'RM 444.10');
    expect(textOf(tester, 'wallet-bal-w-card'), '-RM 1,500.00');
    expect(textOf(tester, 'wallets-total'), 'Total RM 6,302.70');
    expect(find.byKey(const Key('wallet-w-old')), findsNothing);
    await tapKey(tester, 'wallets-archived-toggle');
    expect(textOf(tester, 'wallet-sub-w-old'), 'Bank · Archived');
    expect(find.text('Hide archived'), findsOneWidget);
  });

  testWidgets('the detail sheet, and the ✕ on a move has Undo', (tester) async {
    final st = await pumpSavings(tester, edit: like('busy'));
    await tapKey(tester, 'wallet-w-cash');
    expect(textOf(tester, 'wallet-detail-bal'), 'RM 444.10');
    expect(
      textOf(tester, 'wallet-flow-0'),
      'Adjusted to actual | 9 Dec | −RM 3.40',
    );
    await tapKey(tester, 'wallet-flow-delete-a1');
    expect(bal(st, 'w-cash'), 447.5);
    expect(textOf(tester, 'wallet-detail-bal'), 'RM 447.50');
    expect(textOf(tester, 'wallet-deleted'), 'Adjustment deleted | Undo');
    await tapKey(tester, 'wallet-undo');
    expect(bal(st, 'w-cash'), 444.1);
    expect(textOf(tester, 'wallet-detail-bal'), 'RM 444.10');
    expect(find.byKey(const Key('wallet-deleted')), findsNothing);
  });

  testWidgets('Move money from the detail sheet, then back to it', (
    tester,
  ) async {
    final st = await pumpSavings(tester, edit: like('busy'));
    await tapKey(tester, 'wallet-w-cash');
    await tapKey(tester, 'wallet-detail-move');
    expect(find.byKey(const Key('wallet-move-sheet')), findsOneWidget);
    await choose(tester, 'wallet-move-to', 'TNG eWallet');
    await type(tester, 'wallet-move-amount', '25');
    await tapKey(tester, 'wallet-move-save');
    expect(
      find.text(
        'Moved RM 25.00 · not counted as spending or income '
        '(Cash → TNG eWallet)',
      ),
      findsOneWidget,
    );
    expect(bal(st, 'w-cash'), 419.1);
    expect(bal(st, 'w-tng'), 83.1);
    // Back on the wallet it came from.
    expect(textOf(tester, 'wallet-detail-bal'), 'RM 419.10');
  });

  testWidgets('a move needs two wallets and an amount', (tester) async {
    final st = await pumpSavings(tester, edit: like('busy'));
    await tapKey(tester, 'wallet-move');
    await choose(tester, 'wallet-move-to', 'Cash');
    await tapKey(tester, 'wallet-move-save');
    expect(textOf(tester, 'wallet-move-error'), 'Pick two different wallets.');
    expect(find.text('Enter an amount.'), findsOneWidget);
    expect((st.raw['walletMoves'] as List).length, 6);
  });

  testWidgets('the move date stops at today', (tester) async {
    await pumpSavings(tester, edit: like('busy'));
    await tapKey(tester, 'wallet-move');
    await tapKey(tester, 'wallet-move-more');
    await tapKey(tester, 'wallet-move-date');
    final picker = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    expect(picker.lastDate, DateTime(2026, 12, 10));
  });

  testWidgets('Adjust to actual: asks for a figure, previews, books it', (
    tester,
  ) async {
    final st = await pumpSavings(tester, edit: like('busy'));
    await tapKey(tester, 'wallet-w-cash');
    await tapKey(tester, 'wallet-detail-adjust');
    expect(find.text("What's in Cash now?"), findsOneWidget);
    expect(textOf(tester, 'wallet-adjust-now'), 'Duitful has RM 444.10.');
    await tapKey(tester, 'wallet-adjust-save');
    expect(find.text("Enter what's in it now."), findsOneWidget);
    await type(tester, 'wallet-adjust-amount', '400');
    expect(
      textOf(tester, 'wallet-adjust-preview'),
      'Books an adjustment of −RM 44.10. Your entries stay as they are.',
    );
    await tapKey(tester, 'wallet-adjust-save');
    expect(find.text('Adjusted · −RM 44.10'), findsOneWidget);
    expect(bal(st, 'w-cash'), 400);
  });

  testWidgets('Archive from Edit, with Undo', (tester) async {
    final st = await pumpSavings(tester, edit: like('busy'));
    await tapKey(tester, 'wallet-w-tng');
    await tapKey(tester, 'wallet-detail-edit');
    expect(find.text('Edit wallet'), findsOneWidget);
    await tapKey(tester, 'wallet-archive');
    expect(
      find.text('TNG eWallet archived. Its entries stay.'),
      findsOneWidget,
    );
    expect(walletById(st.raw, 'w-tng')!['archived'], isTrue);
    // Back on the card, where the Undo can be reached.
    expect(find.byKey(const Key('wallet-detail')), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(walletById(st.raw, 'w-tng')!['archived'], isFalse);
  });

  testWidgets('Free at three: the sheet says so and adds nothing', (
    tester,
  ) async {
    final st = await pumpSavings(tester, edit: like('three'));
    await tapKey(tester, 'add-wallet');
    expect(textOf(tester, 'wallet-gate'), kWalletGate);
    await choose(tester, 'wallet-provider', 'Cash');
    await tapKey(tester, 'wallet-save');
    expect(walletsList(st.raw).length, 3);
  });
}
