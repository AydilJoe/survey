// Talk with Kira (1.132.0): the phone's half of a live call. The mic and
// the speaker run at once with the phone's echo canceller (DuitfulLive.kt,
// DuitfulLive in AppDelegate.swift), so the person can talk over Kira; the
// phone's own voice (flutter_tts) reads Kira's replies when there is no
// live voice. Audio is only passed through, never kept.
import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// One event from the live audio: a mic chunk (16 kHz 16-bit mono, ~100 ms)
/// with its level, Kira's voice starting / stopping, or its level.
class LiveAudioEvent {
  const LiveAudioEvent({this.mic, this.level, this.speaking, this.out});
  final Uint8List? mic;
  final double? level;
  final bool? speaking;
  final double? out;
}

abstract class LiveAudio {
  /// Asks for the microphone the first time; false when refused.
  Future<bool> permission();

  /// Starts the mic and the speaker. Throws [PlatformException] (DENIED,
  /// FAILED) when it can't.
  Future<void> start();

  /// Kira's voice: 24 kHz 16-bit mono, played in order.
  void play(Uint8List pcm);

  /// Kira was interrupted: what hasn't been heard yet goes.
  void flush();

  Future<void> stop();

  Stream<LiveAudioEvent> get events;
}

/// The audio the app uses; tests put a fake here.
LiveAudio liveAudio = ChannelLiveAudio();

class ChannelLiveAudio implements LiveAudio {
  static const _ch = MethodChannel('duitful/live');
  static const _kit = MethodChannel('duitful/kit');
  static const _ev = EventChannel('duitful/live/events');
  Stream<LiveAudioEvent>? _events;

  @override
  Future<bool> permission() async {
    try {
      return await _kit.invokeMethod<bool>('micPermission') == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> start() => _ch.invokeMethod<Object?>('start');

  @override
  void play(Uint8List pcm) {
    _ch.invokeMethod<void>('play', {'pcm': pcm}).catchError((_) {});
  }

  @override
  void flush() {
    _ch.invokeMethod<void>('flush').catchError((_) {});
  }

  @override
  Future<void> stop() async {
    try {
      await _ch.invokeMethod<void>('stop');
    } catch (_) {}
  }

  @override
  Stream<LiveAudioEvent> get events =>
      _events ??= _ev.receiveBroadcastStream().where((e) => e is Map).map((e) {
        final m = e as Map;
        final mic = m['mic'];
        return LiveAudioEvent(
          mic: mic is Uint8List ? mic : null,
          level: m['level'] is num ? (m['level'] as num).toDouble() : null,
          speaking: m['speaking'] is bool ? m['speaking'] as bool : null,
          out: m['out'] is num ? (m['out'] as num).toDouble() : null,
        );
      }).asBroadcastStream();
}

/// The phone's own voice for Kira's replies (Free, and once the month's
/// live minutes are used).
abstract class PhoneVoice {
  /// Says [text] in [lang] (en / ms / zh); completes when done or stopped.
  Future<void> say(String text, String lang);
  Future<void> stop();
}

/// The voice the app uses; tests put a fake here.
PhoneVoice phoneVoice = TtsPhoneVoice();

class TtsPhoneVoice implements PhoneVoice {
  FlutterTts? _tts;
  String _lang = '';

  static String _locale(String lang) => switch (lang) {
    'ms' => 'ms-MY',
    'zh' => 'zh-CN',
    _ => 'en-US',
  };

  Future<FlutterTts> _ready(String lang) async {
    final tts = _tts ??= FlutterTts();
    if (_lang != lang) {
      _lang = lang;
      try {
        await tts.awaitSpeakCompletion(true);
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          await tts.setSharedInstance(true);
          await tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playback, [
            IosTextToSpeechAudioCategoryOptions.duckOthers,
          ], IosTextToSpeechAudioMode.voicePrompt);
        }
        await tts.setSpeechRate(0.5);
        final locale = _locale(lang);
        final ok = await tts.isLanguageAvailable(locale);
        await tts.setLanguage(ok == true ? locale : 'en-US');
        await _bestVoice(tts, ok == true ? locale : 'en-US');
      } catch (_) {}
    }
    return tts;
  }

  /// iPhone: an Enhanced / Premium voice when one is downloaded.
  Future<void> _bestVoice(FlutterTts tts, String locale) async {
    try {
      final voices = await tts.getVoices;
      if (voices is! List) return;
      Map? pick;
      for (final v in voices) {
        if (v is! Map) continue;
        if ('${v['locale']}'.toLowerCase() != locale.toLowerCase()) continue;
        final q = '${v['quality'] ?? ''}'.toLowerCase();
        if (q.contains('premium')) {
          pick = v;
          break;
        }
        if (q.contains('enhanced')) pick ??= v;
      }
      if (pick != null) {
        await tts.setVoice({
          'name': '${pick['name']}',
          'locale': '${pick['locale']}',
        });
      }
    } catch (_) {}
  }

  @override
  Future<void> say(String text, String lang) async {
    if (text.trim().isEmpty) return;
    try {
      final tts = await _ready(lang);
      await tts.speak(text);
    } catch (_) {}
  }

  @override
  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}
