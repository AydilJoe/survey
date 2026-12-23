import 'dart:math';

import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/vault_crypto.dart';
import 'package:duitful/main.dart';
import 'package:duitful/widgets/motion.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<VaultKey> fastDerive(String p, String s) =>
    VaultKey.derive(p, s, rounds: 1000);

final day = DateTime(2026, 12, 10, 9);

void main() {
  late MemoryLocalStore store;
  late DateTime now;

  setUp(() {
    store = MemoryLocalStore();
    now = day;
  });

  Future<VaultController> pumpApp(
    WidgetTester tester, {
    double width = 360,
    bool moved = false,
  }) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = Size(width * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final v = VaultController(
      store: store,
      derive: fastDerive,
      clock: () => now,
      random: Random(3),
    );
    await tester.runAsync(v.boot);
    v.movedFromOldApp = moved;
    await tester.pumpWidget(
      DuitfulApp(vault: v, now: day, themeMode: ThemeMode.light),
    );
    await tester.pumpAndSettle();
    return v;
  }

  /// Taps, lets the key derivation run, and settles.
  Future<void> tapAndWait(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> seedVault(String passcode) async {
    final key = await fastDerive(passcode, VaultKey.newSalt(Random(5)));
    store.data[kEncKey] = (await key.encrypt(sampleState(day).raw)).encode();
  }

  testWidgets('first open: Get started goes straight in, no passcode', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.text('Your money, private to this phone.'), findsOneWidget);
    for (final chip in ['Encrypted', 'No account', 'Offline']) {
      expect(find.text(chip), findsOneWidget);
    }
    expect(find.byKey(const Key('lock-input')), findsNothing);

    await tapAndWait(tester, find.byKey(const Key('start-open')));
    expect(find.byKey(const Key('lock')), findsNothing);
    // A brand-new vault goes to the first-run setup; the lock screen was
    // step 1.
    expect(find.byKey(const Key('setup')), findsOneWidget);
    expect(find.textContaining('Step 2 of'), findsOneWidget);
    expect(store.data[kOpenFlag], '1');
    expect(store.data[kEncKey], isNotNull);
  });

  testWidgets('a wrong passcode shakes the field, with one medium tap', (
    tester,
  ) async {
    final taps = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          taps.add('${call.arguments}');
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await seedVault('2468');
    await pumpApp(tester);
    int shakes() => tester.widget<Shake>(find.byType(Shake)).count;
    expect(shakes(), 0);
    await tester.enterText(find.byKey(const Key('lock-input')), '1111');
    await tapAndWait(tester, find.byKey(const Key('lock-submit')));
    expect(find.byKey(const Key('lock-error')), findsOneWidget);
    expect(shakes(), 1);
    expect(taps, ['HapticFeedbackType.mediumImpact']);
    await tester.enterText(find.byKey(const Key('lock-input')), '2468');
    await tapAndWait(tester, find.byKey(const Key('lock-submit')));
    expect(find.byKey(const Key('home-hero')), findsOneWidget);
    expect(taps, hasLength(1));
  });

  testWidgets('an ordinary unlock has no moved line', (tester) async {
    await seedVault('2468');
    await pumpApp(tester);
    expect(find.byKey(const Key('lock-moved')), findsNothing);
  });

  testWidgets('the moved line shows above the passcode field', (tester) async {
    await seedVault('2468');
    await pumpApp(tester, moved: true);
    final line = find.byKey(const Key('lock-moved'));
    expect(line, findsOneWidget);
    expect(
      find.text(
        'Your Duitful data from the previous version is here. '
        'Unlock it with the same passcode.',
      ),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(line).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('lock-input'))).dy),
    );
    await tester.enterText(find.byKey(const Key('lock-input')), '2468');
    await tapAndWait(tester, find.byKey(const Key('lock-submit')));
    expect(find.byKey(const Key('home-hero')), findsOneWidget);
  });

  testWidgets('Set a passcode: two fields, checked, then in', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('start-passcode')));
    await tester.pumpAndSettle();
    expect(find.text('Pick a passcode.'), findsOneWidget);
    expect(find.text('Skip, no passcode'), findsOneWidget);
    expect(find.byKey(const Key('lock-welcome')), findsNothing);

    await tester.enterText(find.byKey(const Key('lock-input')), '1234');
    await tester.enterText(find.byKey(const Key('lock-confirm')), '1243');
    await tapAndWait(tester, find.byKey(const Key('lock-submit')));
    expect(find.text("Passcodes don't match"), findsOneWidget);

    await tester.enterText(find.byKey(const Key('lock-input')), '0000');
    await tester.enterText(find.byKey(const Key('lock-confirm')), '0000');
    await tapAndWait(tester, find.byKey(const Key('lock-submit')));
    expect(find.text(kOpenRefused), findsOneWidget);

    await tester.enterText(find.byKey(const Key('lock-input')), '1234');
    await tester.enterText(find.byKey(const Key('lock-confirm')), '1234');
    await tapAndWait(tester, find.byKey(const Key('lock-submit')));
    expect(find.byKey(const Key('setup')), findsOneWidget);
    expect(store.data[kOpenFlag], isNull);
  });

  testWidgets('only digits go into the passcode field', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('start-passcode')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lock-input')), '12ab34');
    final field = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('lock-input')),
        matching: find.byType(TextField),
      ),
    );
    expect(field.controller!.text, '1234');
  });

  testWidgets('unlock: a wrong passcode says so, the right one opens', (
    tester,
  ) async {
    await tester.runAsync(() => seedVault('2580'));
    await pumpApp(tester);
    expect(find.text('Enter your passcode'), findsOneWidget);
    expect(find.text('Get started'), findsNothing);

    await tester.enterText(find.byKey(const Key('lock-input')), '1111');
    await tapAndWait(tester, find.byKey(const Key('lock-submit')));
    expect(find.text('Incorrect passcode'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('lock-input')), '2580');
    await tapAndWait(tester, find.byKey(const Key('lock-submit')));
    expect(find.byKey(const Key('home-hero')), findsOneWidget);
    // The month card opens Home, so the bills start below a phone's fold.
    tester.view.physicalSize = const Size(360 * 3, 2400 * 3);
    await tester.pumpAndSettle();
    expect(find.text('Unifi'), findsWidgets); // the sample's bill, decrypted
  });

  testWidgets('Forgot passcode asks twice, then wipes', (tester) async {
    await tester.runAsync(() => seedVault('2580'));
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('lock-forgot')));
    await tester.pumpAndSettle();
    expect(
      find.text('Reset will permanently delete all encrypted data. Continue?'),
      findsOneWidget,
    );
    // Cancel keeps everything.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.data[kEncKey], isNotNull);

    await tester.tap(find.byKey(const Key('lock-forgot')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(find.text('Really sure? This cannot be undone.'), findsOneWidget);
    await tapAndWait(tester, find.text('Delete everything'));
    expect(store.data[kEncKey], isNull);
    expect(find.text('Your money, private to this phone.'), findsOneWidget);
  });

  testWidgets('away for more than 10 seconds locks again', (tester) async {
    await tester.runAsync(() => seedVault('2580'));
    await pumpApp(tester);
    await tester.enterText(find.byKey(const Key('lock-input')), '2580');
    await tapAndWait(tester, find.byKey(const Key('lock-submit')));
    expect(find.byKey(const Key('home-hero')), findsOneWidget);

    final binding = tester.binding;
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      binding.handleAppLifecycleStateChanged(s);
    }
    now = now.add(const Duration(seconds: 11));
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
    expect(find.text('Enter your passcode'), findsOneWidget);
    expect(find.byKey(const Key('home-hero')), findsNothing);
  });

  testWidgets('a page left open closes when the app locks', (tester) async {
    await tester.runAsync(() => seedVault('2580'));
    await pumpApp(tester);
    await tester.enterText(find.byKey(const Key('lock-input')), '2580');
    await tapAndWait(tester, find.byKey(const Key('lock-submit')));
    expect(find.byKey(const Key('home-hero')), findsOneWidget);

    // A page over the app, as All entries or Reports open, and a sheet
    // over that.
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(key: Key('all-entries')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('all-entries')), findsOneWidget);
    showDialog<void>(
      context: nav.context,
      builder: (_) => const AlertDialog(key: Key('left-open')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('left-open')), findsOneWidget);

    final binding = tester.binding;
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      binding.handleAppLifecycleStateChanged(s);
    }
    now = now.add(const Duration(seconds: 11));
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
    expect(find.text('Enter your passcode'), findsOneWidget);
    expect(find.byKey(const Key('all-entries')), findsNothing);
    expect(find.byKey(const Key('left-open')), findsNothing);
    expect(tester.takeException(), isNull);

    // And the app opens again as usual.
    await tester.enterText(find.byKey(const Key('lock-input')), '2580');
    await tapAndWait(tester, find.byKey(const Key('lock-submit')));
    expect(find.byKey(const Key('home-hero')), findsOneWidget);
  });

  for (final width in [320.0, 412.0]) {
    testWidgets('the lock screen fits at ${width.toInt()}px', (tester) async {
      await pumpApp(tester, width: width);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('start-passcode')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
