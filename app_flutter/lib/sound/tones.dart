/// The bubble's sounds, made the way the web makes them with Web Audio
/// (app/kira-bubble.js playBloop / playBubbleBlip / playPop): a rising sine
/// bloop, short bubbling blips that climb with each step, and a pop of a
/// triangle chirp with a puff of noise. Each comes out as a small 16-bit
/// mono WAV the phone plays straight from memory; nothing is recorded.
library;

import 'dart:math' as math;
import 'dart:typed_data';

const int kToneRate = 22050;

/// An exponential ramp from [a] to [b] over [t] in 0..1 (Web Audio's
/// exponentialRampToValueAtTime).
double _exp(double a, double b, double t) =>
    a * math.pow(b / a, t.clamp(0.0, 1.0)).toDouble();

/// Gain: a linear rise from 0.001 to [peak] over [rise] s, then an
/// exponential fall to 0.001 by [end] s.
double _env(double s, double peak, double rise, double end) {
  if (s < rise) return 0.001 + (peak - 0.001) * (s / rise);
  return _exp(peak, 0.001, (s - rise) / (end - rise));
}

/// Floats in -1..1 as a WAV file.
Uint8List toneWav(List<double> samples) {
  final data = ByteData(44 + samples.length * 2);
  void ascii(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little); // PCM
  data.setUint16(22, 1, Endian.little); // mono
  data.setUint32(24, kToneRate, Endian.little);
  data.setUint32(28, kToneRate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    data.setInt16(44 + i * 2, v, Endian.little);
  }
  return data.buffer.asUint8List();
}

/// A tone whose frequency follows [freq] (Hz at time s) and loudness [gain].
List<double> _sweep(
  double seconds,
  double Function(double s) freq,
  double Function(double s) gain, {
  bool triangle = false,
}) {
  final n = (seconds * kToneRate).round();
  final out = List<double>.filled(n, 0);
  var phase = 0.0;
  for (var i = 0; i < n; i++) {
    final s = i / kToneRate;
    phase += freq(s) / kToneRate;
    final p = phase - phase.floorToDouble();
    final wave = triangle ? 1 - 4 * (p - 0.5).abs() : math.sin(2 * math.pi * p);
    out[i] = wave * gain(s);
  }
  return out;
}

/// The tap's bloop: 260 → 540 Hz in 110 ms, 150 ms long.
Uint8List bloopWav() => toneWav(
  _sweep(
    0.15,
    (s) => _exp(260, 540, s / 0.11),
    (s) => _env(s, 0.18, 0.02, 0.14),
  ),
);

/// One bubbling blip while the bubble is held; [step] counts up, so the
/// blips climb and grow a little louder.
Uint8List blipWav(int step, math.Random rnd) {
  final base = 240 + step * 55 + (rnd.nextDouble() * 65 - 25);
  final peak = base * (1.75 + rnd.nextDouble() * 0.35);
  final dur = 0.055 + rnd.nextDouble() * 0.025;
  final loud = 0.14 + math.min(step * 0.018, 0.09);
  return toneWav(
    _sweep(
      dur + 0.01,
      (s) => _exp(base, peak, s / dur),
      (s) => _env(s, loud, 0.012, dur),
    ),
  );
}

/// The pop: a triangle chirp 320 → 980 → 180 Hz and a 40 ms puff of noise.
Uint8List popWav(math.Random rnd) {
  final chirp = _sweep(
    0.11,
    (s) => s < 0.045
        ? _exp(320, 980, s / 0.045)
        : _exp(980, 180, (s - 0.045) / 0.05),
    (s) => _env(s, 0.28, 0.01, 0.1),
    triangle: true,
  );
  final noiseLen = (0.04 * kToneRate).round();
  // A plain one-pole band of the noise, near the web's 1400 Hz band-pass.
  var lp = 0.0;
  var prev = 0.0;
  for (var i = 0; i < noiseLen && i < chirp.length; i++) {
    final white = (rnd.nextDouble() * 2 - 1) * math.exp(-i / (noiseLen * 0.25));
    lp += 0.33 * (white - lp);
    final band = lp - prev;
    prev = lp;
    chirp[i] += band * 2.2 * _exp(0.22, 0.001, i / noiseLen);
  }
  return toneWav(chirp);
}
