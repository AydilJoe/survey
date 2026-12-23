import 'dart:async';

import 'package:duitful/ai/device_ai.dart';
import 'package:duitful/data/kira_pet.dart' show kiraClosetNews;
import 'package:duitful/debts/water_scene.dart';
import 'package:duitful/milestones/milestone_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Load the real Instrument Sans, so layout checks (nothing overflows at
/// 320px) measure the app's own type instead of the square test font.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  // No phone AI unless a test brings its own (device_ai_test.dart).
  deviceAi = const NoDeviceAi();
  // No milestone sheets popping up mid-test unless a test asks for them.
  milestoneSheets = false;
  // And no word of Kira's closet, except in kira_closet_test.dart.
  kiraClosetNews = false;
  // Kira's sea stays still, except in debt_water_test.dart.
  waterMotion = false;
  await _load('Inter', ['Inter-Regular', 'Inter-Medium', 'Inter-SemiBold']);
  await _load('Fraunces', ['Fraunces-Medium', 'Fraunces-SemiBold']);
  await _load('Instrument Sans', [
    'InstrumentSans-Regular',
    'InstrumentSans-Medium',
    'InstrumentSans-SemiBold',
  ]);
  await testMain();
}

Future<void> _load(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(rootBundle.load('assets/fonts/$f.ttf'));
  }
  await loader.load();
}
