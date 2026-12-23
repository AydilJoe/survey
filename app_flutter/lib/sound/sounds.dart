/// Bubble and save sounds that honour Settings → Bubble & save sounds (the
/// web's `kiraSoundEnabled`, silenced by `duitful.soundOff`). The phone
/// plays the tones from memory (DuitfulKit `playSound`, quiet beside other
/// audio and under the silent switch on iPhone); a phone that can't play
/// simply stays quiet.
///
/// Kira's sound ([Sounds.surface], the boat breaking the surface) is the one
/// longer sound: a made-from-scratch MP3 in assets/sound, no recordings in
/// it. It follows the same setting, the phone's silent switch or ringer
/// mode, and plays over music without stopping it.
///
/// The story's scenes ([Sounds.scene], story_sounds.dart) play the same way,
/// beside Kira's sound rather than in its place.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'tones.dart';

/// Kept in step by the vault; on by default.
bool soundOn = true;

/// Turns sounds on or off from outside Settings (the story's mute button).
/// The vault points this at its own setting, so there is only the one.
Future<void> Function(bool on) setSoundOn = setSoundOnHere;

/// Without a vault: this session only.
Future<void> setSoundOnHere(bool on) async {
  soundOn = on;
  if (!on) await Sounds.stopSurface();
}

abstract final class Sounds {
  static const _channel = MethodChannel('duitful/kit');
  static final _rnd = math.Random();
  static Uint8List? _bloop;

  /// Kira's sound: under the water, a hush, then the hit.
  static const surfaceAsset = 'assets/sound/kira_surface.mp3';

  /// From the start of Kira's sound to its hit: start it this long before
  /// the moment it belongs to.
  static const surfaceHit = Duration(milliseconds: 1155);

  /// How long the whole sound lasts.
  static const surfaceLength = Duration(milliseconds: 4400);

  /// The file is mastered loud; this keeps it from jumping out of a phone.
  static const surfaceVolume = 0.8;

  static Uint8List? _surface;

  /// Goes up at every play and stop, so a play still loading when the
  /// person mutes or leaves never starts.
  static int _turn = 0;

  /// Where a tone goes; tests swap it to listen.
  static Future<void> Function(String name, Uint8List wav) player = _playNative;

  static Future<void> _playNative(String name, Uint8List wav) async {
    try {
      await _channel.invokeMethod<void>('playSound', {'wav': wav});
    } on Object {
      // No player on this phone (or in tests): stay quiet.
    }
  }

  /// Where Kira's sound goes, and how it ends; tests swap both.
  static Future<void> Function(Uint8List mp3, double volume) tunePlayer =
      nativeTunePlayer;
  static Future<void> Function() tuneStopper = nativeTuneStopper;

  static Future<void> nativeTunePlayer(Uint8List mp3, double volume) async {
    try {
      await _channel.invokeMethod<void>('playTune', {
        'mp3': mp3,
        'volume': volume,
      });
    } on Object {
      // No player on this phone (or in tests): stay quiet.
    }
  }

  static Future<void> nativeTuneStopper() async {
    try {
      await _channel.invokeMethod<void>('stopTune');
    } on Object {
      // Nothing was playing.
    }
  }

  /// Reads Kira's sound ahead of time, so its hit lands on the moment.
  static Future<void> warmSurface() async {
    if (_surface != null) return;
    try {
      final data = await rootBundle.load(surfaceAsset);
      _surface = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
    } on Object {
      // Missing file: the story plays without it.
    }
  }

  /// Kira's sound, from the start. Nothing when sounds are off.
  static Future<void> surface() async {
    if (!soundOn) return;
    final turn = ++_turn;
    await warmSurface();
    final mp3 = _surface;
    if (mp3 == null || turn != _turn || !soundOn) return;
    await tunePlayer(mp3, surfaceVolume);
  }

  /// Fades Kira's sound out: muted, or the page it plays on closed.
  static Future<void> stopSurface() {
    _turn++;
    return tuneStopper();
  }

  /// Where a scene's track goes, and how it ends; tests swap both.
  static Future<void> Function(Uint8List wav) scenePlayer = nativeScenePlayer;
  static Future<void> Function() sceneStopper = nativeSceneStopper;

  static Future<void> nativeScenePlayer(Uint8List wav) async {
    try {
      await _channel.invokeMethod<void>('playTune', {
        'mp3': wav,
        'volume': 1.0,
        'slot': 'scene',
      });
    } on Object {
      // No player on this phone (or in tests): stay quiet.
    }
  }

  static Future<void> nativeSceneStopper() async {
    try {
      await _channel.invokeMethod<void>('stopTune', {'slot': 'scene'});
    } on Object {
      // Nothing was playing.
    }
  }

  /// A scene's sounds. Nothing when sounds are off.
  static Future<void> scene(Uint8List wav) async {
    if (soundOn) await scenePlayer(wav);
  }

  static Future<void> stopScene() => sceneStopper();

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
