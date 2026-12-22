// The phone's side of the "Kira's boat" home-screen widget (boat_widget.dart
// decides what it shows). Android: KiraBoatWidget.kt. iPhone: AppDelegate's
// kit and ios/Shared/KiraBoatShare.swift.
library;

import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum BoatHome {
  /// No boat widget on the home screen.
  none,

  /// One that has no picture yet.
  empty,

  /// One showing the last picture sent.
  shown,
}

/// Tests put a fake here.
abstract class BoatKit {
  Future<BoatHome> home();

  /// Android shows drawn layers; the iPhone's widget draws from the numbers.
  bool get wantsLayers;

  Future<void> show(Map<String, Object> picture, Map<String, Uint8List> layers);

  /// Back to the misty picture, with nothing kept outside the vault.
  Future<void> clear();
}

class ChannelBoatKit implements BoatKit {
  const ChannelBoatKit();
  static const _ch = MethodChannel('duitful/kit');

  @override
  bool get wantsLayers => defaultTargetPlatform == TargetPlatform.android;

  Future<Object?> _call(String method, [Object? args]) async {
    try {
      return await _ch.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      return null; // tests and desktop
    } on PlatformException {
      return null; // the next change tries again
    }
  }

  @override
  Future<BoatHome> home() async => switch (await _call('boatHome')) {
    'empty' => BoatHome.empty,
    'shown' => BoatHome.shown,
    _ => BoatHome.none,
  };

  @override
  Future<void> show(
    Map<String, Object> picture,
    Map<String, Uint8List> layers,
  ) => _call('boatShow', {'picture': picture, 'layers': layers});

  @override
  Future<void> clear() => _call('boatClear');
}

BoatKit boatKit = const ChannelBoatKit();
