import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'data/sample.dart';
import 'data/state.dart';
import 'shell/app_shell.dart';
import 'theme/theme.dart';

void main() {
  registerFontLicences();
  runApp(const DuitfulApp());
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
    this.now,
    this.themeMode = ThemeMode.system,
    this.state,
  });

  /// Fixed "now" for tests.
  final DateTime? now;
  final ThemeMode themeMode;

  /// The vault to show; a made-up one until storage is wired in.
  final DuitfulState? state;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Duitful',
      debugShowCheckedModeBanner: false,
      theme: buildDuitfulTheme(Brightness.light),
      darkTheme: buildDuitfulTheme(Brightness.dark),
      themeMode: themeMode,
      home: AppShell(
        state: state ?? sampleState(now ?? DateTime.now()),
        now: now,
      ),
    );
  }
}
