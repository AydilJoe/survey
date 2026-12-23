import 'split/split_links.dart';

import 'ai/device_ai_ui.dart' show AiThinkingLayer;
import 'kira/kira.dart' show KiraScope;

import 'weather/city_sheet.dart' show kiraWeatherNote;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'backup/cloud_backup.dart';
import 'backup/drive_transport.dart';
import 'backup/google_drive_auth.dart';
import 'backup/icloud_transport.dart';
import 'data/biometric.dart';
import 'pro/ai_plus.dart' show AiPlusApi, AiPlusController;
import 'pro/ai_plus_sheet.dart' show aiHub;
import 'pro/paywall_sheet.dart' show proHub;
import 'pro/pro_store.dart';
import 'data/legacy.dart';
import 'data/local_store.dart';
import 'data/vault.dart';
import 'i18n.dart';
import 'intake/intake.dart';
import 'lock/vault_gate.dart';
import 'reminders/reminder_sync.dart';
import 'reminders/reminder_taps.dart';
import 'theme/theme.dart';
import 'theme/tokens.dart';
import 'usage/usage.dart' show Usage, usage;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicences();
  LocalStore store;
  try {
    store = await FileLocalStore.open();
  } catch (_) {
    store = MemoryLocalStore(); // nothing kept, but the app still opens
  }
  // The previous version's data, on the first start after the update.
  final mover = LegacyMover(
    store: store,
    web: ChannelLegacyWebView(),
    origins: legacyOrigins(defaultTargetPlatform),
    loadScript: () => rootBundle.loadString('assets/legacy_move.js'),
  );
  final vault = VaultController(
    store: store,
    biometric: DeviceBiometricGate(),
    legacy: mover,
  );
  try {
    final base = await getApplicationSupportDirectory();
    vault.receiptsDir = Directory(
      '${base.path}${Platform.pathSeparator}receipts',
    );
  } catch (_) {
    // No folder: claims are kept without photos.
  }
  if (defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS) {
    final phone = LocalReminderScheduler(onTap: ReminderTaps.instance.add);
    vault.reminders = ReminderSync(phone);
    unawaited(phone.listen());
    final cloud = CloudBackup(
      vault: vault,
      transports: [
        ICloudTransport(
          bridge: ChannelICloudBridge(),
          store: store,
          supported: defaultTargetPlatform == TargetPlatform.iOS,
        ),
        DriveTransport(auth: GoogleDriveAuth(), store: store),
      ],
    );
    vault.cloud = cloud;
    unawaited(cloud.start());
    final iap = InAppProStore();
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    final pro = proHub = ProController(vault: vault, store: iap, ios: ios);
    aiHub = AiPlusController(
      vault: vault,
      store: iap,
      api: AiPlusApi(),
      ios: ios,
      account: pro.account,
    );
    // Usage counts: queued here, sent only after "Keep on" (usage/usage.dart).
    final counts = usage = Usage(
      store: store,
      platform: ios ? 'ios' : 'android',
      version: '',
    );
    // Crash reports: kept here, sent only when the person says so
    // (intake/intake.dart).
    final reports = intake = Intake(
      store: store,
      platform: ios ? 'ios' : 'android',
      os: ios ? iosVersion(Platform.operatingSystemVersion) : '',
    );
    watchCrashes(reports);
    unawaited(_appVersion(counts, reports));
    unawaited(counts.start());
    unawaited(reports.start());
  }
  SplitLinks.instance.start();
  unawaited(vault.boot().then((_) => moveReceipts(mover)));
  runApp(DuitfulApp(vault: vault));
}

/// The app version for the usage counts and crash reports, and what installed
/// the app for the usage counts, once the platform answers.
Future<void> _appVersion(Usage counts, Intake reports) async {
  try {
    final info = await PackageInfo.fromPlatform();
    counts.version = info.version;
    counts.installer = info.installerStore ?? '';
    reports.version = info.version;
  } catch (_) {
    // Sent as "unknown".
  }
}

/// The receipt photos come after the vault, while the lock screen shows.
Future<void> moveReceipts(LegacyMover mover) async {
  try {
    final base = await getApplicationSupportDirectory();
    await mover.moveReceipts(
      Directory('${base.path}${Platform.pathSeparator}receipts'),
    );
  } catch (_) {
    // Tried again on the next start.
  }
}

/// Instrument Sans, Inter and Fraunces (Classic) ship under the SIL Open
/// Font License 1.1; list them on
/// the licences page next to the packages.
void registerFontLicences() {
  LicenseRegistry.addLicense(() async* {
    for (final (family, file) in const [
      ('Instrument Sans', 'assets/fonts/OFL-InstrumentSans.txt'),
      ('Inter', 'assets/fonts/OFL-Inter.txt'),
      ('Fraunces', 'assets/fonts/OFL-Fraunces.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([
        family,
      ], await rootBundle.loadString(file));
    }
  });
}

class DuitfulApp extends StatelessWidget {
  const DuitfulApp({
    super.key,
    required this.vault,
    this.now,
    this.themeMode = ThemeMode.system,
  });

  final VaultController vault;

  /// Fixed "now" for tests.
  final DateTime? now;
  final ThemeMode themeMode;

  @override
  Widget build(BuildContext context) {
    // The page below is the same widget each time, so a save rebuilds
    // only the app's frame.
    return ListenableBuilder(
      listenable: vault,
      builder: (context, home) => KiraScope(
        festive: vault.festiveKira,
        today: now ?? DateTime.now(),
        look: vault.kiraLook,
        weather: vault.sky.now,
        weatherNote: kiraWeatherNote(vault.sky),
        child: MaterialApp(
          title: tr('Duitful'),
          debugShowCheckedModeBanner: false,
          theme: buildDuitfulTheme(
            Brightness.light,
            colors: switch (vault.theme) {
              ThemeChoice.aisKacang => DuitfulColors.aisKacang,
              ThemeChoice.riso => DuitfulColors.riso,
              ThemeChoice.tehAis => DuitfulColors.classicLight,
              _ => null,
            },
          ),
          darkTheme: buildDuitfulTheme(
            Brightness.dark,
            colors: vault.theme == ThemeChoice.kopiAis
                ? DuitfulColors.classicDark
                : null,
          ),
          themeMode: switch (vault.theme) {
            ThemeChoice.light ||
            ThemeChoice.aisKacang ||
            ThemeChoice.riso ||
            ThemeChoice.tehAis => ThemeMode.light,
            ThemeChoice.dark || ThemeChoice.kopiAis => ThemeMode.dark,
            ThemeChoice.system => themeMode,
          },
          // The phone's AI thinking sheet floats over every screen.
          builder: (context, child) => AiThinkingLayer(child: child!),
          // A new language rebuilds every screen below.
          home: KeyedSubtree(key: ValueKey(appLang), child: home!),
        ),
      ),
      child: VaultGate(vault: vault, now: now),
    );
  }
}
