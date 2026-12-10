import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'data/biometric.dart';
import 'data/local_store.dart';
import 'data/vault.dart';
import 'lock/vault_gate.dart';
import 'theme/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicences();
  LocalStore store;
  try {
    store = await FileLocalStore.open();
  } catch (_) {
    store = MemoryLocalStore(); // nothing kept, but the app still opens
  }
  final vault = VaultController(store: store, biometric: DeviceBiometricGate());
  unawaited(vault.boot());
  runApp(DuitfulApp(vault: vault));
}

/// Inter and Fraunces ship under the SIL Open Font License 1.1; list them on
/// the licences page next to the packages.
void registerFontLicences() {
  LicenseRegistry.addLicense(() async* {
    for (final (family, file) in const [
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
    return MaterialApp(
      title: 'Duitful',
      debugShowCheckedModeBanner: false,
      theme: buildDuitfulTheme(Brightness.light),
      darkTheme: buildDuitfulTheme(Brightness.dark),
      themeMode: themeMode,
      home: VaultGate(vault: vault, now: now),
    );
  }
}
