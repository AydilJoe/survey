import 'dart:typed_data';

import 'package:duitful/capture/capture_channel.dart';
import 'package:duitful/capture/capture_queue.dart' show CaptureData;
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/settings/settings_page.dart' show versionReader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 11, 12);
int at(int minutes) => now.millisecondsSinceEpoch - minutes * 60000;

/// Made-up alerts and names only.
class FakeCaptureKit implements CaptureKit {
  List<CaptureData> waiting = [];
  List<QuickAddItem> quick = [];
  bool access = true;
  bool quickOn = false;
  final counts = <int>[];

  @override
  bool get available => true;
  @override
  Future<bool> isEnabled() async => access;
  @override
  Future<void> openSettings() async {}
  @override
  Future<List<CaptureData>> drainCaptured() async {
    final out = waiting;
    waiting = [];
    return out;
  }

  @override
  Future<List<QuickAddItem>> drainQuickAdd() async {
    final out = quick;
    quick = [];
    return out;
  }

  @override
  Future<CaptureStatus?> status() async => CaptureStatus(
    accessGranted: access,
    batteryUnrestricted: true,
    connectedAt: at(5),
    disconnectedAt: 0,
    stored: 0,
    log: [(pkg: 'com.mbb.malaysia.android', at: at(3), result: 'stored')],
    manufacturer: 'Test',
    model: 'Phone',
    sdk: 35,
  );
  @override
  Future<void> setPendingCount(int count) async => counts.add(count);
  @override
  Future<void> setStrings(Map<String, String> strings) async {}
  @override
  Future<void> setKira(Uint8List? png) async {}
  @override
  Future<bool> quickAddOn() async => quickOn;
  @override
  Future<bool> setQuickAdd(bool on) async {
    quickOn = on;
    return true;
  }

  @override
  Stream<({CaptureData data, bool queued})> get nudges => const Stream.empty();
}

/// iPhone: no bank alerts, only the Siri / Shortcuts queue.
class FakeSiriKit extends NoCaptureKit {
  List<QuickAddItem> quick = [];
  @override
  Future<List<QuickAddItem>> drainQuickAdd() async {
    final out = quick;
    quick = [];
    return out;
  }
}

Json spend(String id, {bool transfer = false, int mins = 10}) => {
  'id': id,
  'createdAt': at(mins),
  'raw': 'RM12.50 charged to card ending 1234 at KEDAI CONTOH',
  'pkg': 'com.mbb.malaysia.android',
  'amount': 12.5,
  'merchant': transfer ? 'SITI AMINAH' : 'KEDAI CONTOH',
  'providerId': 'maybank',
  'providerName': 'Maybank',
  'country': 'MY',
  'currency': 'MYR',
  if (transfer) 'transfer': true,
};

Json sample(List<Json> pending) => {
  'dailyExpenses': <Json>[],
  'pendingTxns': pending,
  'guideSeen': true,
};

late FakeCaptureKit kit;

Future<DuitfulState> boot(WidgetTester tester, Json raw) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 2400 * 3);
  addTearDown(tester.view.reset);
  final st = DuitfulState.coerce(raw, now: now);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  return st;
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

List<Json> pendingOf(DuitfulState st) =>
    (st.raw['pendingTxns'] as List).cast<Json>();

void main() {
  late CaptureKit before;
  setUp(() {
    before = captureKit;
    kit = FakeCaptureKit();
    captureKit = kit;
    versionReader = () async => 'Duitful 1.112.0 (1)';
  });
  tearDown(() => captureKit = before);

  testWidgets('Add books the spend today and the card goes', (tester) async {
    final st = await boot(tester, sample([spend('p1')]));
    expect(find.byKey(const Key('pending-card')), findsOneWidget);
    expect(find.text('KEDAI CONTOH'), findsOneWidget);
    expect(find.text('1 to review'), findsOneWidget);
    await tapKey(tester, 'pending-accept-p1');
    final e = (st.raw['dailyExpenses'] as List).single as Map;
    expect(e['amount'], 12.5);
    expect(e['date'], '2026-12-11');
    expect(e['note'], 'KEDAI CONTOH');
    expect(e['category'], 'Maybank');
    expect(pendingOf(st), isEmpty);
    expect(find.byKey(const Key('pending-card')), findsNothing);
    expect(find.textContaining('Spending added'), findsOneWidget);
    expect(kit.counts.last, 0);
  });

  testWidgets('Dismiss can be undone', (tester) async {
    final st = await boot(tester, sample([spend('p1')]));
    await tapKey(tester, 'pending-dismiss-p1');
    expect(pendingOf(st), isEmpty);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(pendingOf(st).single['id'], 'p1');
    expect(find.byKey(const Key('pending-card')), findsOneWidget);
  });

  testWidgets('Edit keeps the card until the spend is saved', (tester) async {
    final st = await boot(tester, sample([spend('p1')]));
    await tapKey(tester, 'pending-edit-p1');
    expect(find.byKey(const Key('money-out-sheet')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('money-out-sheet')),
        matching: find.text('12.50'),
      ),
      findsOneWidget,
    );
    await tapKey(tester, 'money-out-close');
    expect(pendingOf(st), hasLength(1));
    await tapKey(tester, 'pending-edit-p1');
    await tapKey(tester, 'money-out-save');
    expect(pendingOf(st), isEmpty);
    final e = (st.raw['dailyExpenses'] as List).single as Map;
    expect(e['note'], 'KEDAI CONTOH');
  });

  testWidgets('This is my account turns the transfer into a move', (
    tester,
  ) async {
    final st = await boot(tester, sample([spend('t1', transfer: true)]));
    await tapKey(tester, 'pending-own-t1');
    expect(st.raw['ownAccounts'], ['SITI AMINAH']);
    final p = pendingOf(st).single;
    expect(p['kind'], 'move');
    expect(find.text('Moved'), findsOneWidget);
    await tapKey(tester, 'pending-move-accept-${p['id']}');
    expect(pendingOf(st), isEmpty);
    expect(st.raw['dailyExpenses'], isEmpty);
    // Settings lists the name, and it can go.
    await tapKey(tester, 'btn-menu');
    await tapKey(tester, 'menu-settings');
    expect(find.byKey(const Key('own-account-SITI AMINAH')), findsOneWidget);
    await tapKey(tester, 'own-remove-SITI AMINAH');
    expect(st.raw['ownAccounts'], isEmpty);
  });

  testWidgets('Money in becomes a one-off income row', (tester) async {
    final st = await boot(
      tester,
      sample([
        {
          ...spend('i1'),
          'kind': 'income',
          'sender': 'ALI BIN ABU',
          'merchant': null,
        },
      ]),
    );
    expect(find.textContaining('+'), findsWidgets);
    await tapKey(tester, 'pending-income-accept-i1');
    final row = (st.raw['income'] as List).last as Map;
    expect(row['amount'], 12.5);
    expect(row['repeatNext'], false);
    expect(row['name'], 'From ALI BIN ABU');
  });

  testWidgets('Alerts waiting in the store become cards on open', (
    tester,
  ) async {
    kit.waiting = [
      (
        pkg: 'com.mbb.malaysia.android',
        title: '',
        text:
            'RM50.00 charged to card ending 1234 at KEDAI CONTOH on 19-Apr-26',
        postedAt: at(2),
      ),
      (
        pkg: 'com.mbb.malaysia.android',
        title: '',
        text: 'Your OTP is 123456. Do not share.',
        postedAt: at(1),
      ),
    ];
    kit.quick = [
      {'a': 8.0, 'c': 'Kopi', 't': at(1)},
    ];
    final st = await boot(tester, sample([]));
    expect(pendingOf(st), hasLength(2));
    expect(find.text('2 to review'), findsOneWidget);
    final diag = st.raw['captureDiag'] as Map;
    expect((diag['items'] as List).map((x) => x['became']), [
      'spend',
      'dropped: OTP / security',
    ]);
    expect(diag['lastDrainAt'], greaterThan(0));
    expect(kit.counts.last, 2);
  });

  testWidgets('iPhone: a Siri "Log a spend" becomes a card to confirm', (
    tester,
  ) async {
    final siri = FakeSiriKit()
      ..quick = [
        {
          'a': 12.5,
          'c': 'Kedai Contoh',
          'cat': 'Food',
          't': at(1),
          's': 'shortcut',
        },
      ];
    captureKit = siri;
    final st = await boot(tester, sample([]));
    final p = pendingOf(st);
    expect(p, hasLength(1));
    expect(p.first['amount'], 12.5);
    expect(p.first['category'], 'Food');
    expect(p.first['providerName'], 'Shortcut · Kedai Contoh');
    // No bank-alert access card on iPhone.
    expect(find.byKey(const Key('capture-intro')), findsNothing);
  });

  testWidgets('Home asks for access once a spend was logged', (tester) async {
    kit.access = false;
    await boot(tester, {
      ...sample([]),
      'dailyExpenses': [
        {
          'id': 'e1',
          'date': '2026-12-10',
          'amount': 5,
          'kind': 'expense',
          'category': 'Food',
        },
      ],
    });
    expect(find.byKey(const Key('capture-intro')), findsOneWidget);
    await tapKey(tester, 'capture-intro-later');
    expect(find.byKey(const Key('capture-intro')), findsNothing);
  });

  testWidgets('Check auto-capture shows facts without text', (tester) async {
    await boot(tester, sample([]));
    await tapKey(tester, 'btn-menu');
    await tapKey(tester, 'menu-settings');
    expect(find.byKey(const Key('settings-bank-alerts')), findsOneWidget);
    await tapKey(tester, 'capture-check-open');
    final report = tester
        .widget<SelectableText>(find.byKey(const Key('capture-check-list')))
        .data!;
    expect(report, contains('Notification access: granted'));
    expect(report, contains('Maybank'));
    expect(report, isNot(contains('RM')));
  });
}
