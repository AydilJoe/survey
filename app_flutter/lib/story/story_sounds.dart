/// The sounds of the 3D scenes in Kira's story: coins clinking into the jar,
/// cubes cracking off the block, hops on the stair. story_scenes.dart says
/// what sounds when ([SceneCue], worked out from the same numbers that move
/// the scene); here a slide's cues become one track, so everything keeps
/// time with each other and one stop ends it all. A track can start at any
/// moment, so letting go of a held slide picks up where the scene is.
///
/// Every sound is made from scratch (sines and noise, no recordings), in
/// assets/sound/story.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The files, by the names the cues use.
const kSceneSounds = [
  'clack1', 'clack2', 'clack3', 'coin1', 'coin2', 'coin3', 'coin4', //
  'coin5', 'flame', 'fwip', 'glass', 'knock', 'pat', 'pop', 'ring', //
  'shimmer', 'thud', 'tok', 'whoosh',
];

const kSceneRate = 44100;
const _rate = kSceneRate;

/// One small sound in a scene.
@immutable
class SceneCue {
  const SceneCue(
    this.at,
    this.sound, {
    this.gain = 1,
    this.pitch = 1,
    this.pan = 0,
  });

  /// Seconds into the slide.
  final double at;

  /// One of [kSceneSounds].
  final String sound;
  final double gain;

  /// How much faster it plays: 2 is an octave up.
  final double pitch;

  /// -1 is left, 1 is right.
  final double pan;
}

/// A slide's sounds, mixed: 16-bit stereo from the slide's first moment.
class SceneTrack {
  SceneTrack(this._pcm, this.last);
  final Int16List _pcm;

  /// When the last sound starts.
  final double last;

  double get seconds => _pcm.length / 2 / _rate;

  /// The rest of the track from [t] seconds on, as a WAV, or null when
  /// nothing more is to come.
  Uint8List? from(double t) {
    if (t > last) return null;
    final at = math.max(0, (t * _rate).round()) * 2;
    final n = _pcm.length - at;
    if (n <= 0) return null;
    final out = Uint8List(44 + n * 2);
    final d = ByteData.sublistView(out);
    void tag(int o, String s) {
      for (var k = 0; k < 4; k++) {
        out[o + k] = s.codeUnitAt(k);
      }
    }

    tag(0, 'RIFF');
    d.setUint32(4, 36 + n * 2, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    d
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 2, Endian.little)
      ..setUint32(24, _rate, Endian.little)
      ..setUint32(28, _rate * 4, Endian.little)
      ..setUint16(32, 4, Endian.little)
      ..setUint16(34, 16, Endian.little);
    tag(36, 'data');
    d.setUint32(40, n * 2, Endian.little);
    // The phones this runs on are all little-endian, like a WAV.
    out.setRange(44, out.length, Uint8List.sublistView(_pcm, at));
    // Starting in the middle of a sound: in over 5 ms, so it never clicks.
    if (at > 0) {
      const ramp = _rate ~/ 200;
      for (var k = 0; k < ramp * 2 && k < n; k++) {
        final o = 44 + k * 2;
        final v = d.getInt16(o, Endian.little);
        d.setInt16(o, (v * (k ~/ 2) / ramp).round(), Endian.little);
      }
    }
    return out;
  }
}

abstract final class StorySounds {
  static Map<String, Int16List>? _files;
  static Future<Map<String, Int16List>>? _loading;

  static Future<Map<String, Int16List>> _load() async {
    final out = <String, Int16List>{};
    for (final name in kSceneSounds) {
      final pcm = await _read(name);
      if (pcm != null) out[name] = pcm;
    }
    return _files = out;
  }

  static Future<Int16List?> _read(String name) async {
    try {
      final f = await rootBundle.load('assets/sound/story/$name.wav');
      // Past the 44-byte header: 16-bit mono at [_rate].
      final n = (f.lengthInBytes - 44) ~/ 2;
      final pcm = Int16List(n);
      for (var k = 0; k < n; k++) {
        pcm[k] = f.getInt16(44 + k * 2, Endian.little);
      }
      return pcm;
    } on Object {
      return null; // A missing file: that one sound is left out.
    }
  }

  /// Kira's sound for a video, which is mixed here rather than played by the
  /// phone: the same sound as assets/sound/kira_surface.mp3.
  static Future<Int16List?> surface() => _read('surface');

  /// Reads the files ahead of time.
  static Future<Map<String, Int16List>> warm() async =>
      _files ?? await (_loading ??= _load());

  /// Mixes away from the UI, so no frame waits for it; tests swap it.
  static Future<Int16List> Function(MixJob job) mixer = _mixAway;
  static Future<Int16List> _mixAway(MixJob job) => compute(mixCues, job);

  /// The track for [cues], or null when there is nothing to hear.
  static Future<SceneTrack?> track(
    List<SceneCue> cues, {
    double volume = 1,
  }) async {
    if (cues.isEmpty) return null;
    try {
      final files = await warm();
      final used = {for (final c in cues) c.sound: ?files[c.sound]};
      if (used.isEmpty) return null;
      final pcm = await mixer((cues: cues, sounds: used, volume: volume));
      return SceneTrack(pcm, cues.map((c) => c.at).reduce(math.max));
    } on Object {
      return null; // The story plays without them.
    }
  }
}

typedef MixJob = ({
  List<SceneCue> cues,
  Map<String, Int16List> sounds,
  double volume,
});

/// Every cue laid down at its time, then rounded off gently where many fall
/// together, so a pour of coins never crackles.
Int16List mixCues(MixJob job) {
  var end = 0;
  for (final c in job.cues) {
    final s = job.sounds[c.sound];
    if (s == null) continue;
    end = math.max(end, (c.at * _rate).round() + (s.length / c.pitch).ceil());
  }
  end += _rate ~/ 50;
  final mix = Float32List(end * 2);
  for (final c in job.cues) {
    final s = job.sounds[c.sound];
    if (s == null) continue;
    final start = math.max(0, (c.at * _rate).round());
    // Even loudness from left to right.
    final a = (c.pan.clamp(-1.0, 1.0) + 1) * math.pi / 4;
    final g = c.gain * job.volume * math.sqrt2 / 32768;
    final left = math.cos(a) * g, right = math.sin(a) * g;
    final n = ((s.length - 1) / c.pitch).floor();
    for (var k = 0; k < n; k++) {
      final p = k * c.pitch, i = p.toInt(), f = p - i;
      final v = s[i] + (s[i + 1] - s[i]) * f;
      final o = (start + k) * 2;
      mix[o] += v * left;
      mix[o + 1] += v * right;
    }
  }
  final out = Int16List(mix.length);
  for (var k = 0; k < mix.length; k++) {
    final x = mix[k].clamp(-3.0, 3.0), q = x * x;
    out[k] = (x * (27 + q) / (27 + 9 * q) * 32000).round();
  }
  return out;
}

/// The sound of a shared video, [seconds] long: a scene's [track] from
/// [trackAt] in, and Kira's [surface] from [surfaceAt], fading out at the
/// end. 16-bit stereo, or null when there is nothing to hear.
Uint8List? videoSound({
  required double seconds,
  SceneTrack? track,
  double trackAt = 0,
  Int16List? surface,
  double surfaceAt = 0,
  double surfaceVolume = 1,
}) {
  if (track == null && surface == null) return null;
  final frames = (seconds * _rate).round();
  final out = Int16List(frames * 2);
  final shift = (trackAt * _rate).round(), from = (surfaceAt * _rate).round();
  final pcm = track?._pcm;
  const fade = _rate * 3 ~/ 10;
  for (var k = 0; k < frames; k++) {
    var l = 0.0, r = 0.0;
    final a = (k - shift) * 2;
    if (pcm != null && a >= 0 && a + 1 < pcm.length) {
      l = pcm[a] / 32768;
      r = pcm[a + 1] / 32768;
    }
    final b = k - from;
    if (surface != null && b >= 0 && b < surface.length) {
      final v = surface[b] / 32768 * surfaceVolume;
      l += v;
      r += v;
    }
    final end = math.min(1.0, (frames - k) / fade) * 32767;
    out[k * 2] = (l.clamp(-1.0, 1.0) * end).round();
    out[k * 2 + 1] = (r.clamp(-1.0, 1.0) * end).round();
  }
  return out.buffer.asUint8List();
}
