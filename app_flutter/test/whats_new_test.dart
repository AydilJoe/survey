// The What's new card: once after an update, never for a new install, never
// over the lock, and never in the way of what the app was opened for.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/i18n.dart';
import 'package:duitful/main.dart';
import 'package:duitful/onboarding/setup_core.dart';
import 'package:duitful/onboarding/welcome2_sheet.dart';
import 'package:duitful/onboarding/whats_new_sheet.dart';
import 'package:duitful/reminders/reminder_taps.dart';
import 'package:duitful/settings/settings_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'upgrade_from_live_test.dart' show fastDerive;

final _now = DateTime(2026, 12, 28, 21);
final _card = find.byKey(const Key('whats-new'));

DuitfulState _used() {
  final st = DuitfulState.empty();
  (st.raw['debts'] as List).add({
    'id': 'd1',
    'name': 'Card',
    'kind': 'standard',
    'balance': 1000,
    'apr': 18,
    'minPayment': 100,
    'dueDay': 5,
  });
  return st;
}

Future<void> _open(WidgetTester tester, VaultController v) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 780 * 3);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(DuitfulApp(key: UniqueKey(), vault: v, now: _now));
  await tester.pumpAndSettle();
  await _wait(tester);
}

Future<void> _wait(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows once after an update, and never again once closed', (
    tester,
  ) async {
    final v = VaultController.unlocked(_used())..whatsNew = '';
    await _open(tester, v);
    expect(_card, findsOneWidget);
    expect(find.textContaining('Thanks to Dins for the idea.'), findsOneWidget);
    expect(v.whatsNew, '', reason: 'not seen until it is closed');
    await tester.tap(find.byKey(const Key('whats-new-done')));
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
    expect(v.whatsNew, kWhatsNewId);
    await _open(tester, v);
    expect(_card, findsNothing);
  });

  testWidgets('skipping versions still brings one card', (tester) async {
    final v = VaultController.unlocked(_used())..whatsNew = '1.0.0';
    await _open(tester, v);
    expect(_card, findsOneWidget);
    // Back, a drag or a tap outside closes it as well.
    await tester.tapAt(const Offset(180, 20));
    await _wait(tester);
    expect(_card, findsNothing);
    expect(v.whatsNew, kWhatsNewId);
  });

  testWidgets('the link opens the changelog and counts as seen', (
    tester,
  ) async {
    final opened = <Uri>[];
    final was = linkOpener;
    linkOpener = (u) async {
      opened.add(u);
      return true;
    };
    addTearDown(() => linkOpener = was);
    final v = VaultController.unlocked(_used())..whatsNew = '';
    await _open(tester, v);
    await tester.tap(find.byKey(const Key('whats-new-full')));
    await tester.pumpAndSettle();
    expect('${opened.single}', 'https://duitful.app/changelog/');
    expect(v.whatsNew, kWhatsNewId);
  });

  testWidgets('not in setup, not in an empty vault, not after the 2.0 '
      'welcome', (tester) async {
    final setup = VaultController.unlocked(
      _used()..raw['onboard'] = emptyOnboard(),
    )..whatsNew = '';
    await _open(tester, setup);
    expect(_card, findsNothing);

    final empty = VaultController.unlocked(DuitfulState.empty())..whatsNew = '';
    await _open(tester, empty);
    expect(_card, findsNothing);

    final moved = VaultController.unlocked(_used())
      ..welcome2 = ''
      ..whatsNew = '';
    await _open(tester, moved);
    expect(find.byKey(const Key('welcome2')), findsOneWidget);
    await tester.tap(find.byKey(const Key('welcome2-skip')));
    await _wait(tester);
    expect(_card, findsNothing);
    expect(moved.whatsNew, kWhatsNewId);
  });

  testWidgets('a tapped reminder goes first; the card waits for next time', (
    tester,
  ) async {
    final v = VaultController.unlocked(_used())..whatsNew = '';
    ReminderTaps.instance.add('debt:d1');
    await _open(tester, v);
    expect(_card, findsNothing);
    expect(v.whatsNew, '');
    // One that comes in while the card is up closes it, unseen.
    await _open(tester, v);
    expect(_card, findsOneWidget);
    ReminderTaps.instance.add('debt:d1');
    await _wait(tester);
    expect(_card, findsNothing);
    expect(v.whatsNew, '');
  });

  testWidgets('a new install never sees it; a lock never has it on top', (
    tester,
  ) async {
    VaultController made(MemoryLocalStore store, DateTime Function() clock) =>
        VaultController(
          store: store,
          derive: fastDerive,
          clock: clock,
          random: Random(3),
        );
    var time = _now;
    final store = MemoryLocalStore();
    final v = made(store, () => time);
    await tester.runAsync(v.boot);
    await tester.runAsync(() => v.setup('2580', '2580'));
    expect(v.unlocked, isTrue);
    expect(store.data[kWhatsNewKey], kWhatsNewId);
    expect(store.data[kWelcome2Key], 'x');

    // The same phone as an older build left it: no word of the card.
    v.state.raw['onboard'] = null;
    (v.state.raw['debts'] as List).addAll(_used().raw['debts'] as List);
    await tester.runAsync(() async {
      await v.save();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    store.data.remove(kWhatsNewKey);
    final u = made(store, () => time);
    await tester.runAsync(u.boot);
    await _open(tester, u);
    expect(find.byKey(const Key('lock-input')), findsOneWidget);
    expect(_card, findsNothing, reason: 'locked');

    Future<void> unlock() async {
      await tester.enterText(find.byKey(const Key('lock-input')), '2580');
      await tester.tap(find.byKey(const Key('lock-submit')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      await _wait(tester);
    }

    await unlock();
    expect(_card, findsOneWidget);
    // Away long enough to lock: the card goes with the vault, unseen.
    u.appHidden();
    time = time.add(const Duration(hours: 2));
    u.appShown();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lock-input')), findsOneWidget);
    expect(_card, findsNothing);
    expect(store.data[kWhatsNewKey], isNull);
    await unlock();
    expect(_card, findsOneWidget);
    await tester.tap(find.byKey(const Key('whats-new-close')));
    await _wait(tester);
    expect(store.data[kWhatsNewKey], kWhatsNewId);
  });

  for (final lang in ['en', 'ms', 'zh']) {
    testWidgets('fits a small phone with big text ($lang)', (tester) async {
      if (lang != 'en') {
        debugSetLanguage(
          lang,
          (jsonDecode(File('assets/i18n/$lang.json').readAsStringSync()) as Map)
              .cast<String, String>(),
        );
      }
      addTearDown(() => debugSetLanguage('en', const {}));
      if (lang != 'en') {
        for (final (a, b) in whatsNewNotes()) {
          expect(a, isNot(contains('wallet')));
          expect(b, isNot(contains('wallet')), reason: 'translated');
        }
      }
      // At normal size over Home, then the card by itself at twice the size.
      final v = VaultController.unlocked(_used())..whatsNew = '';
      await _open(tester, v);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('whats-new-done')));
      await tester.pumpAndSettle();
      final theme = Theme.of(
        tester.element(find.byKey(const Key('tab-home')).first),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const Scaffold(body: WhatsNewSheet()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byKey(const Key('whats-new-full')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
