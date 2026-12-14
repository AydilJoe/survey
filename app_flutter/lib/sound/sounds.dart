/// Bubble and save sounds that honour Settings → Bubble & save sounds (the
/// web's `kiraSoundEnabled`, silenced by `duitful.soundOff`). The phone
/// plays the tones from memory (DuitfulKit `playSound`, quiet beside other
/// audio and under the silent switch on iPhone); a phone that can't play
/// simply stays quiet.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'tones.dart';

/// Kept in step by the vault; on by default.
bool soundOn = true;

abstract final class Sounds {
  static const _channel = MethodChannel('duitful/kit');
  static final _rnd = math.Random();
  static Uint8List? _bloop;

  /// Where a tone goes; tests swap it to listen.
  static Future<void> Function(String name, Uint8List wav) player = _playNative;

  static Future<void> _playNative(String name, Uint8List wav) async {
    try {
      await _channel.invokeMethod<void>('playSound', {'wav': wav});
    } on Object {
      // No player on this phone (or in tests): stay quiet.
    }
  }

  static void _play(String name, Uint8List Function() make) {
    if (!soundOn) return;
    player(name, make());
  }

  /// The tap's bloop (and the save sound).
  static void bloop() => _play('bloop', () => _bloop ??= bloopWav());

  /// One bubbling blip while the bubble is held.
  static void blip(int step) => _play('blip', () => blipWav(step, _rnd));

  /// The pop when a hold opens Talk to Kira.
  static void pop() => _play('pop', () => popWav(_rnd));
}
