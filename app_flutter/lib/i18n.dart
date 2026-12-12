/// Languages, as the web app has them (app/i18n.js): English is the key,
/// `tr("Spent {a} of {b}", {'a': …, 'b': …})`, `trn(n, "{n} day left",
/// "{n} days left")`; a missing row shows English. The tables come from the
/// web's rows plus the Flutter app's own (scripts/build-flutter-i18n.mjs).
/// Stored data (categories, notes, names) is never translated.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The languages offered, in the web's order: code, name in that language.
const List<(String, String)> kLanguages = [
  ('en', 'English'),
  ('ms', 'Bahasa Melayu'),
  ('zh', '中文（简体）'),
];

/// The language on screen ('en', 'ms' or 'zh').
String get appLang => _lang;
String _lang = 'en';
Map<String, String> _table = const {};

/// The phone's language → ours: Malay and Indonesian phones get Malay,
/// Chinese phones Chinese, everyone else English (phonePrefixes in
/// scripts/i18n/langs.mjs).
String langForDevice(String languageCode) => switch (languageCode) {
  'ms' || 'id' => 'ms',
  'zh' => 'zh',
  _ => 'en',
};

/// Settings → Language: 'auto' (the phone's language) or a code.
String resolveLang(String pref, String deviceLanguage) =>
    kLanguages.any((l) => l.$1 == pref) ? pref : langForDevice(deviceLanguage);

/// Loads [code]'s table and makes it the language on screen.
Future<void> setAppLanguage(String code, {AssetBundle? bundle}) async {
  if (code == 'en' || !kLanguages.any((l) => l.$1 == code)) {
    _lang = 'en';
    _table = const {};
    return;
  }
  try {
    final text = await (bundle ?? rootBundle).loadString(
      'assets/i18n/$code.json',
    );
    _table = Map<String, String>.from(jsonDecode(text) as Map);
    _lang = code;
  } catch (e) {
    debugPrint('Language $code not loaded: $e');
    _lang = 'en';
    _table = const {};
  }
}

/// For tests: a table without loading assets.
@visibleForTesting
void debugSetLanguage(String code, Map<String, String> table) {
  _lang = code;
  _table = code == 'en' ? const {} : table;
}

String _fill(String s, Map<String, Object?>? vars) {
  if (vars == null || vars.isEmpty) return s;
  return s.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
    final k = m.group(1)!;
    return vars.containsKey(k) ? '${vars[k]}' : m.group(0)!;
  });
}

/// The English line in the language on screen, with {placeholders} filled.
String tr(String en, [Map<String, Object?>? vars]) {
  final hit = _table[en];
  return _fill(hit == null || hit.isEmpty ? en : hit, vars);
}

/// One / other by count, with {n} filled (Malay and Chinese have one form,
/// so their rows read the same either way).
String trn(num n, String one, String other, [Map<String, Object?>? vars]) =>
    tr(n == 1 ? one : other, {'n': n, ...?vars});

/// A translated line with `<strong>…</strong>` parts, as the web writes
/// them, split into (text, bold) pieces so a widget can style the bold ones.
List<(String, bool)> trParts(String en, [Map<String, Object?>? vars]) {
  final out = <(String, bool)>[];
  final s = tr(en, vars);
  final re = RegExp(r'<strong>(.*?)</strong>');
  var at = 0;
  for (final m in re.allMatches(s)) {
    if (m.start > at) out.add((s.substring(at, m.start), false));
    out.add((m.group(1)!, true));
    at = m.end;
  }
  if (at < s.length) out.add((s.substring(at), false));
  return out;
}
