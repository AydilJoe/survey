// The background "I've paid" check: what the phone is told to watch.
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/split/relay_watch.dart';
import 'package:duitful/split/split_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'split_relay_test.dart' show addBill, book, webRelay;

class FakeWatch implements RelayWatchKit {
  final calls = <({List<Json> boxes, List<String> seen, bool on})>[];
  Map<String, String> strings = const {};

  @override
  Future<void> relayWatch({
    required List<Json> boxes,
    required List<String> seen,
    required bool on,
    required Map<String, String> strings,
  }) async {
    calls.add((boxes: boxes, seen: seen, on: on));
    this.strings = strings;
  }
}

/// A bill sent with a mailbox: Siti and Ah Kow owe, one event handled.
DuitfulState withBill() {
  final s = DuitfulState.empty();
  final b = book(s);
  final rec = addBill(b);
  rec['relay'] = {
    ...webRelay,
    'token': 'T' * 22,
    'seen': ['ev1'],
  };
  return s;
}

void main() {
  tearDown(() => relayWatchKit = const ChannelRelayWatchKit());

  test('open bills only, with their open people', () {
    final s = withBill();
    var boxes = relayWatchList(s);
    expect(boxes, [
      {
        'id': webRelay['id'],
        'key': webRelay['key'],
        'ti': 'Dinner',
        'p': {'p0': 'Siti', 'p1': 'Ah Kow'},
      },
    ]);
    expect(relayWatchSeen(s), ['ev1']);

    // Siti settles: only Ah Kow is watched; both settle: nothing.
    final people = SplitBook.peopleOf(SplitBook(s).outList.first);
    people[0]['status'] = 'paid';
    boxes = relayWatchList(s);
    expect((boxes.single['p'] as Map).keys, ['p1']);
    people[1]['status'] = 'paid';
    expect(relayWatchList(s), isEmpty);
  });

  test('a bill without a mailbox, or the switches off, is not watched', () {
    final s = withBill();
    SplitBook(s).split['relayNotifyOff'] = true;
    expect(relayWatchList(s), isEmpty);
    SplitBook(s).split['relayNotifyOff'] = false;
    SplitBook(s).split['relayOff'] = true;
    expect(relayWatchList(s), isEmpty);

    final s2 = DuitfulState.empty();
    addBill(book(s2));
    expect(relayWatchList(s2), isEmpty);
  });

  test(
    'told once per change; asks for notifications on the first bill',
    () async {
      final fake = FakeWatch();
      relayWatchKit = fake;
      var asks = 0;
      final sync = RelayWatchSync(ask: () async => asks++);

      final empty = DuitfulState.empty();
      expect(await sync.sync(empty), isTrue);
      expect(fake.calls.single.on, isFalse);
      expect(asks, 0);
      expect(await sync.sync(empty), isFalse);

      final s = withBill();
      expect(await sync.sync(s), isTrue);
      expect(fake.calls.last.on, isTrue);
      expect(fake.calls.last.seen, ['ev1']);
      expect(asks, 1);
      expect(fake.strings['paid'], '{who} says they paid {a}');
      expect(await sync.sync(s), isFalse);

      // Settled: the check is switched off, and the question isn't asked again.
      for (final p in SplitBook.peopleOf(SplitBook(s).outList.first)) {
        p['status'] = 'paid';
      }
      expect(await sync.sync(s), isTrue);
      expect(fake.calls.last.on, isFalse);
      expect(asks, 1);
    },
  );

  testWidgets('Settings: the switch turns the notifications off', (
    tester,
  ) async {
    final fake = FakeWatch();
    relayWatchKit = fake;
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(390 * 3, 2600 * 3);
    addTearDown(tester.view.reset);
    final st = sampleState(DateTime(2026, 12, 10, 9));
    await tester.pumpWidget(
      DuitfulApp(
        vault: VaultController.unlocked(st),
        now: DateTime(2026, 12, 10, 9),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-settings')));
    await tester.pumpAndSettle();
    final sw = find.byKey(const Key('pref-split-notify'));
    await tester.ensureVisible(sw);
    expect(tester.widget<SwitchListTile>(sw).value, isTrue);
    await tester.tap(sw);
    await tester.pumpAndSettle();
    expect((st.raw['split'] as Map)['relayNotifyOff'], isTrue);
    expect(find.text('No payment notifications'), findsOneWidget);
  });
}
