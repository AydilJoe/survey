import 'dart:io';
import 'dart:math';

import 'package:duitful/data/biometric.dart';
import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/vault_crypto.dart';
import 'package:duitful/haptics.dart';
import 'package:duitful/lock/restore.dart';
import 'package:duitful/main.dart';
import 'package:duitful/money.dart';
import 'package:duitful/reminders/reminder_sync.dart';
import 'package:duitful/settings/settings_page.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:duitful/usage/usage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

Future<VaultKey> fastDerive(String p, String s) =>
    VaultKey.derive(p, s, rounds: 1000);

final day = DateTime(2026, 12, 10, 9);
String golden(String name) => File('test/golden/csv/$name').readAsStringSync();

class FakeBiometric implements BiometricGate {
  String? kept;
  @override
  Future<bool> available() async => true;
  @override
  Future<bool> enable(String passcode) async {
    kept = passcode;
    return true;
  }

  @override
  Future<String?> unlock() async => kept;
  @override
  Future<void> disable() async => kept = null;
}

void main() {
  late MemoryLocalStore store;
  VaultController make({BiometricGate? bio}) => VaultController(
    store: store,
    derive: fastDerive,
    clock: () => day,
    random: Random(5),
    biometric: bio ?? const NoBiometricGate(),
  );

  setUp(() {
    store = MemoryLocalStore();
    versionReader = () async => 'Duitful 1.110.0 (1)';
    biometricCheck = (v) => v.biometric.available();
  });
  tearDown(() {
    csvPicker = pickCsvWithSelector;
    csvSharer = shareCsvFile;
  });

  group('the vault', () {
    test(
      'Currency changes the display and is saved; Haptics is per device',
      () async {
        final v = make();
        await v.boot();
        await v.setup('1234', '1234');
        expect(formatRm(123450), 'RM\u00a01,234.50');
        await v.setCurrency('USD');
        expect(v.state.raw['currency'], 'USD');
        expect(formatRm(123450), '\$1,234.50');
        await v.setCurrency('nope');
        expect(v.state.raw['currency'], 'USD');
        await v.setCurrency('MYR');
        expect(formatRm(123450), 'RM\u00a01,234.50');

        expect(v.haptics, isTrue);
        await v.setHaptics(false);
        expect(hapticsOn, isFalse);
        expect(await store.get(kHapticsOffKey), '1');
        final again = make();
        await again.loadTheme();
        expect(again.haptics, isFalse);
        await again.setHaptics(true);
        expect(hapticsOn, isTrue);
      },
    );

    test('Import CSV replaces the data and keeps Pro', () async {
      final v = make();
      await v.boot();
      await v.setup('1234', '1234');
      final before = v.state;
      v.state.raw['pro'] = true;
      v.state.raw['deviceId'] = 'device-1';
      expect(await v.importCsv(golden('rich.csv')), isNull);
      expect(identical(v.state, before), isTrue);
      expect(v.state.raw['pro'], true);
      expect(v.state.raw['deviceId'], 'device-1');
      expect(v.state.income, isNotEmpty);
      expect(await v.importCsv('hello,world\n'), startsWith(kNotCsv));
    });

    test('Clear all data empties it, Pro stays', () async {
      final v = make();
      await v.boot();
      await v.setup('1234', '1234');
      await v.importCsv(golden('rich.csv'));
      v.state.raw['pro'] = true;
      await v.clearAll();
      expect(v.state.income, isEmpty);
      expect(v.state.dailyExpenses, isEmpty);
      expect(v.state.raw['pro'], true);
      expect(await v.passcodeMatches('1234'), isTrue);
    });

    test('the theme is kept on the device', () async {
      final v = make();
      await v.boot();
      expect(v.theme, ThemeChoice.system);
      await v.setTheme(ThemeChoice.dark);
      final again = make();
      await again.boot();
      expect(again.theme, ThemeChoice.dark);
    });
  });

  group('the page', () {
    Future<VaultController> openSettings(
      WidgetTester tester, {
      String? passcode = '1234',
      BiometricGate? bio,
      ReminderScheduler? reminders,
    }) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(360 * 3, 3000 * 3);
      addTearDown(tester.view.reset);
      final v = make(bio: bio);
      if (reminders != null) v.reminders = ReminderSync(reminders);
      await tester.runAsync(() async {
        await v.boot();
        if (passcode == null) {
          await v.setup(kOpenPasscode, kOpenPasscode, open: true);
        } else {
          await v.setup(passcode, passcode);
        }
        v.state.raw['guideSeen'] = true;
        v.state.raw['onboard'] = null;
        v.offerBiometricFor = null;
      });
      await tester.pumpWidget(
        DuitfulApp(vault: v, now: day, themeMode: ThemeMode.light),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('menu-settings')));
      await tester.pumpAndSettle();
      return v;
    }

    Future<void> tapAndWait(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
    }

    Future<void> answer(WidgetTester tester, String a, [String? b]) async {
      await tester.enterText(find.byKey(const Key('passcode-a')), a);
      if (b != null) {
        await tester.enterText(find.byKey(const Key('passcode-b')), b);
      }
      await tapAndWait(tester, find.byKey(const Key('passcode-ok')));
    }

    testWidgets('the cards and the version', (tester) async {
      await openSettings(tester);
      for (final k in [
        'settings-security',
        'settings-csv',
        'settings-appearance',
        'settings-about',
        'settings-danger',
      ]) {
        expect(find.byKey(Key(k)), findsOneWidget);
      }
      expect(find.text('Duitful 1.110.0 (1)'), findsOneWidget);
      expect(find.text('Change passcode'), findsOneWidget);
    });

    testWidgets('Reminders: days ahead and Allow notifications', (
      tester,
    ) async {
      final phone = MemoryReminderScheduler();
      final v = await openSettings(tester, reminders: phone);
      expect(find.text('Notifications: off.'), findsOneWidget);
      final days = find.byKey(const Key('pref-reminders-days'));
      await tester.ensureVisible(days);
      await tester.enterText(days, '7');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(v.state.raw['reminders']['daysAhead'], 7);
      await tapAndWait(
        tester,
        find.byKey(const Key('btn-enable-notifications')),
      );
      expect(phone.allowed, isTrue);
      expect(
        find.text(
          'Notifications: on. Reminders arrive at 9am on each due date.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('btn-enable-notifications')), findsNothing);
    });

    testWidgets('split toggles: track payments and chase quiet requests', (
      tester,
    ) async {
      final v = await openSettings(tester);
      await tapAndWait(tester, find.byKey(const Key('pref-split-relay')));
      expect(v.state.raw['split']['relayOff'], isTrue);
      await tapAndWait(tester, find.byKey(const Key('pref-split-relay')));
      expect(v.state.raw['split']['relayOff'], isFalse);
      await tapAndWait(tester, find.byKey(const Key('pref-split-overdue')));
      expect(v.state.raw['reminders']['splitOverdue'], isFalse);
    });

    testWidgets('change the passcode', (tester) async {
      final v = await openSettings(tester);
      await tapAndWait(tester, find.byKey(const Key('btn-change-passcode')));
      await answer(tester, '9999');
      expect(find.text('Wrong passcode.'), findsOneWidget);
      await answer(tester, '1234');
      await answer(tester, '1234', '1234');
      expect(find.text('Pick a different passcode.'), findsOneWidget);
      await answer(tester, '2580', '2580');
      expect(find.text('Passcode changed.'), findsOneWidget);
      expect(await tester.runAsync(() => v.passcodeMatches('2580')), isTrue);
    });

    testWidgets('turn the passcode off, then set one', (tester) async {
      final v = await openSettings(tester);
      await tapAndWait(tester, find.byKey(const Key('btn-remove-passcode')));
      await answer(tester, '1234');
      expect(v.isOpenVault, isTrue);
      expect(find.text('No passcode set.'), findsOneWidget);
      expect(find.byKey(const Key('btn-remove-passcode')), findsNothing);
      await tapAndWait(tester, find.byKey(const Key('btn-change-passcode')));
      await answer(tester, '0000', '0000');
      expect(find.text(kOpenRefused), findsOneWidget);
      await answer(tester, '4321', '4321');
      expect(v.isOpenVault, isFalse);
      expect(find.text('Passcode set.'), findsOneWidget);
    });

    testWidgets('fingerprint asks for the passcode first', (tester) async {
      final bio = FakeBiometric();
      final v = await openSettings(tester, bio: bio);
      final toggle = find.byKey(const Key('toggle-biometric'));
      expect(toggle, findsOneWidget);
      await tapAndWait(tester, toggle);
      await answer(tester, '1234');
      expect(v.biometricOn, isTrue);
      expect(bio.kept, '1234');
      await tapAndWait(tester, toggle);
      expect(v.biometricOn, isFalse);
    });

    testWidgets('Export CSV shares a dated file', (tester) async {
      String? name, body;
      csvSharer = (n, csv, _) async {
        name = n;
        body = csv;
      };
      await openSettings(tester);
      await tapAndWait(tester, find.text('Export CSV'));
      expect(name, 'duitful-2026-12-10.csv');
      expect(body, startsWith('type,name,amount'));
    });

    testWidgets('Import CSV asks, then replaces', (tester) async {
      csvPicker = () async => golden('rich.csv');
      final v = await openSettings(tester);
      await tapAndWait(tester, find.byKey(const Key('btn-import')));
      expect(
        find.text('Replace all current data with the CSV contents?'),
        findsOneWidget,
      );
      await tapAndWait(tester, find.text('Replace'));
      expect(find.byKey(const Key('import-status')), findsOneWidget);
      expect(v.state.income, isNotEmpty);
    });

    testWidgets('a file that isn\'t an export says so', (tester) async {
      csvPicker = () async => 'hello,world\n';
      final v = await openSettings(tester);
      await tapAndWait(tester, find.byKey(const Key('btn-import')));
      await tapAndWait(tester, find.text('Replace'));
      final status = tester.widget<Text>(
        find.byKey(const Key('import-status')),
      );
      expect(status.data, startsWith('Import failed: $kNotCsv'));
      expect(v.state.income, isEmpty);
    });

    testWidgets('Dark changes the look', (tester) async {
      final v = await openSettings(tester);
      await tapAndWait(tester, find.byKey(const Key('theme-dark')));
      expect(v.theme, ThemeChoice.dark);
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, ThemeMode.dark);
      expect(await store.get(kThemeKey), 'dark');
    });

    testWidgets('Ais kacang and Riso are light; Classic follows the phone', (
      tester,
    ) async {
      final v = await openSettings(tester);
      await tapAndWait(tester, find.byKey(const Key('theme-aisKacang')));
      var app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, ThemeMode.light);
      expect(
        app.theme!.extension<DuitfulColors>()!.primary,
        DuitfulColors.aisKacang.primary,
      );
      await tapAndWait(tester, find.byKey(const Key('theme-riso')));
      app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(
        app.theme!.extension<DuitfulColors>()!.primary,
        DuitfulColors.riso.primary,
      );
      expect(v.theme, ThemeChoice.riso);
      await tapAndWait(tester, find.byKey(const Key('theme-tehAis')));
      app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(find.text('Teh ais'), findsOneWidget);
      expect(app.themeMode, ThemeMode.light);
      expect(app.theme!.extension<DuitfulColors>(), DuitfulColors.classicLight);
      expect(await store.get(kThemeKey), 'tehAis');
      await tapAndWait(tester, find.byKey(const Key('theme-kopiAis')));
      app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(find.text('Kopi ais'), findsOneWidget);
      expect(app.themeMode, ThemeMode.dark);
      expect(
        app.darkTheme!.extension<DuitfulColors>(),
        DuitfulColors.classicDark,
      );
      expect(await store.get(kThemeKey), 'kopiAis');
    });

    test('the web\'s Pastel and Ocean become Ais kacang and Riso', () {
      expect(ThemeChoice.parse('pastel'), ThemeChoice.aisKacang);
      expect(ThemeChoice.parse('ocean'), ThemeChoice.riso);
      expect(ThemeChoice.parse('classic'), ThemeChoice.tehAis);
      expect(ThemeChoice.parse('nope'), ThemeChoice.system);
    });

    testWidgets('Clear all data takes the passcode', (tester) async {
      final v = await openSettings(tester);
      await tester.runAsync(() => v.importCsv(golden('rich.csv')));
      await tapAndWait(tester, find.byKey(const Key('btn-clear')));
      await answer(tester, '9999');
      expect(find.text('Wrong passcode.'), findsOneWidget);
      await answer(tester, '1234');
      expect(find.text('All data cleared.'), findsOneWidget);
      expect(v.state.income, isEmpty);
    });

    testWidgets('without a passcode, Clear all data takes DELETE', (
      tester,
    ) async {
      final v = await openSettings(tester, passcode: null);
      v.state.dailyExpenses.add({
        'id': 'x',
        'date': '2026-12-01',
        'amount': 5,
        'kind': 'expense',
      });
      await tapAndWait(tester, find.byKey(const Key('btn-clear')));
      await answer(tester, 'nope');
      expect(find.text('Type DELETE to confirm.'), findsOneWidget);
      await answer(tester, 'delete');
      expect(v.state.dailyExpenses, isEmpty);
    });

    group('the test phone switch', () {
      final version = find.byKey(const Key('about-version'));
      final toggle = find.byKey(const Key('pref-tester'));

      Future<Usage> openWith(WidgetTester tester, String platform) async {
        final u = usage = Usage(
          store: store,
          platform: platform,
          version: '2.1.0',
          client: MockClient((_) async => http.Response('{}', 200)),
        );
        addTearDown(() => usage = null);
        await tester.runAsync(u.start);
        await openSettings(tester);
        await tester.ensureVisible(version);
        await tester.pumpAndSettle();
        return u;
      }

      Future<void> tapVersion(WidgetTester tester, int times) async {
        for (var i = 0; i < times; i++) {
          await tester.tap(version);
        }
        await tester.pumpAndSettle();
      }

      // Opening Settings is counted too; let its delayed save run out.
      Future<void> settle(WidgetTester tester) =>
          tester.pump(const Duration(seconds: 3));

      testWidgets('shows on Android after seven taps on the version', (
        tester,
      ) async {
        final u = await openWith(tester, 'android');
        expect(toggle, findsNothing);
        await tapVersion(tester, 6);
        expect(toggle, findsNothing);
        await tapVersion(tester, 1);
        expect(toggle, findsOneWidget);
        await tapAndWait(tester, toggle);
        expect(u.tester, isTrue);
        expect(u.source, 'test');
        await settle(tester);
      });

      testWidgets('stays in view on a phone already marked', (tester) async {
        await store.set(kUsageTesterKey, '1');
        await openWith(tester, 'android');
        expect(toggle, findsOneWidget);
        await settle(tester);
      });

      testWidgets('never shows on iPhone', (tester) async {
        await openWith(tester, 'ios');
        await tapVersion(tester, 10);
        expect(toggle, findsNothing);
        await settle(tester);
      });
    });
  });
}
