// The phone's ears for Talk to Kira: DuitfulKit's speech methods on the
// `duitful/kit` channel (DuitfulSpeech.kt, DuitfulSpeech in
// AppDelegate.swift). iPhone hears on the device only; Android prefers it.
import 'package:flutter/services.dart';

import '../data/state.dart' show Json;
import '../i18n.dart' show appLang;
import 'voice_learn.dart' show scanAllCategories;

/// The mic or speech permission was refused.
class SpeechDenied implements Exception {
  const SpeechDenied();
}

/// Anything else that stopped a listen (busy, no recogniser).
class SpeechFailed implements Exception {
  const SpeechFailed(this.code);
  final String code;
}

abstract class SpeechKit {
  /// speechAvailable: can this phone hear [lang] at all.
  Future<bool> available(String lang);

  /// speechStart: resolves with the words once the listen ends (silence,
  /// [stop], 30 s). [continuous] (hold to talk): a pause doesn't end it,
  /// only [stop] does. Throws [SpeechDenied] / [SpeechFailed].
  Future<String> listen(
    String lang,
    List<String> hints, {
    bool continuous = false,
    void Function(String text)? onPartial,
    void Function(double level)? onLevel,
  });

  /// speechStop: finish with what was heard.
  Future<void> stop();
}

/// The kit the app uses; tests put a fake here.
SpeechKit speechKit = ChannelSpeechKit();

class ChannelSpeechKit implements SpeechKit {
  static const _ch = MethodChannel('duitful/kit');
  void Function(String)? _partial;
  void Function(double)? _level;
  bool _wired = false;

  void _wire() {
    if (_wired) return;
    _wired = true;
    _ch.setMethodCallHandler((call) async {
      final a = call.arguments;
      if (a is! Map) return null;
      if (call.method == 'speechPartial') _partial?.call('${a['text'] ?? ''}');
      if (call.method == 'speechLevel' && a['level'] is num) {
        _level?.call((a['level'] as num).toDouble());
      }
      return null;
    });
  }

  @override
  Future<bool> available(String lang) async {
    try {
      final r = await _ch.invokeMapMethod<String, Object?>('speechAvailable', {
        'lang': lang,
      });
      return r?['available'] == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<String> listen(
    String lang,
    List<String> hints, {
    bool continuous = false,
    void Function(String text)? onPartial,
    void Function(double level)? onLevel,
  }) async {
    _wire();
    _partial = onPartial;
    _level = onLevel;
    try {
      final r = await _ch.invokeMapMethod<String, Object?>('speechStart', {
        'lang': lang,
        'hints': hints,
        'continuous': continuous,
      });
      return '${r?['text'] ?? ''}'.trim();
    } on PlatformException catch (e) {
      if (e.code == 'DENIED') throw const SpeechDenied();
      throw SpeechFailed(e.code);
    } on MissingPluginException {
      throw const SpeechFailed('UNAVAILABLE');
    } finally {
      _partial = null;
      _level = null;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _ch.invokeMethod<void>('speechStop');
    } on PlatformException {
      // Nothing was listening.
    } on MissingPluginException {
      // No kit (tests, desktop).
    }
  }
}

/// voiceLangTag: the recogniser's language, the app's as a BCP-47 tag.
String voiceLangTag([String? lang]) => switch (lang ?? appLang) {
  'ms' => 'ms-MY',
  'zh' => 'zh-CN',
  _ => 'en-MY',
};

/// VOICE_HINT_WORDS: Malaysian words recognisers often miss.
const kVoiceHintWords = [
  'nasi lemak', 'nasi', 'roti canai', 'teh tarik', 'kopi', 'mamak', 'makan', //
  'Grab', "Touch 'n Go", 'TNG', 'MAE', 'DuitNow', 'Shopee', 'Lazada', 'Mydin',
  'Petronas', 'Shell', 'Tealive', 'Zus', 'KFC', 'McD', 'ringgit', 'sen', //
  'split', 'bahagi', 'minyak', 'parking', 'tol',
];

/// voiceSpeechHints: the words above, the person's categories, active
/// wallets and the first names on unpaid split requests; ≤ 100, ≤ 40 chars.
List<String> voiceSpeechHints(Json st) {
  final out = <String>[];
  final seen = <String>{};
  void add(Object? w) {
    final t = '${w ?? ''}'.trim();
    if (t.isEmpty || t.length > 40 || !seen.add(t.toLowerCase())) return;
    out.add(t);
  }

  kVoiceHintWords.forEach(add);
  scanAllCategories(st).forEach(add);
  for (final w in (st['wallets'] is List ? st['wallets'] as List : const [])) {
    if (w is Map && w['archived'] != true) add(w['name']);
  }
  final split = st['split'];
  final recs = split is Map && split['out'] is List ? split['out'] as List : [];
  for (final r in recs) {
    final people = r is Map && r['people'] is List ? r['people'] as List : [];
    for (final p in people) {
      if (p is! Map || p['status'] == 'paid') continue;
      final name = '${p['name'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      add(name.split(RegExp(r'\s+')).first);
    }
  }
  return out.length > 100 ? out.sublist(0, 100) : out;
}
