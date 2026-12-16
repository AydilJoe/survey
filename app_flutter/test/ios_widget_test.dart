// The iPhone Home Screen widget (ios/DuitfulWidget): the extension must keep
// the Capacitor app's bundle ID and widget kind, so widgets already placed
// survive the update, and must be embedded before Flutter's Thin Binary
// script, or Xcode reports a build cycle.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final pbx = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
  final swift = File('ios/DuitfulWidget/DuitfulWidget.swift')
      .readAsStringSync();
  final plist = File('ios/DuitfulWidget/Info.plist').readAsStringSync();

  test('same bundle ID and widget kind as the live app', () {
    expect(
      pbx,
      contains(
        'PRODUCT_BUNDLE_IDENTIFIER = com.aydiljoe.duitful.DuitfulWidget;',
      ),
    );
    expect(swift, contains('let kind = "DuitfulActionsWidget"'));
    expect(
      pbx,
      contains('productType = "com.apple.product-type.app-extension";'),
    );
  });

  test('embedded before Thin Binary', () {
    final embed = pbx.indexOf('/* Embed Foundation Extensions */,');
    final thin = pbx.indexOf('/* Thin Binary */,');
    expect(embed, greaterThan(0));
    expect(embed, lessThan(thin));
  });

  test('versions follow the app (pubspec)', () {
    expect(plist, contains(r'<string>$(FLUTTER_BUILD_NAME)</string>'));
    expect(plist, contains(r'<string>$(FLUTTER_BUILD_NUMBER)</string>'));
    expect(plist, contains('com.apple.widgetkit-extension'));
  });

  test('actions only: opens the app links Flutter understands', () {
    for (final a in ['spend', 'scan', 'split', 'debt', 'no-spend']) {
      expect(swift, contains('id: "$a"'));
    }
    expect(swift, isNot(contains('suiteName')));
  });
}
