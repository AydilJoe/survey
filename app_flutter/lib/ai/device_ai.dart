// The phone's own AI (web script.js "On-device AI"): Gemini Nano through
// ML Kit GenAI on Android, Apple's on-device model on iPhone (iOS 26), both
// on channel `duitful/kit` (DuitfulKit.kt / AppDelegate.swift). Nothing leaves
// the phone. It only ever labels: the model never sets an amount, and a name
// or category it offers counts only if the text says it / the app has it.
// state.aiEnabled off means rules only, everywhere.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/state.dart' show Json;

/// state.aiEnabled !== false.
bool aiAllowed(Json? st) => st == null || st['aiEnabled'] != false;

/// Android has the alert / statement / tax reader; iPhone does not.
bool get aiHasAlertReader => defaultTargetPlatform == TargetPlatform.android;

/// '' (not asked yet), 'on', 'getting-ready' or 'none'.
final AiStatusNotifier aiStatus = AiStatusNotifier();

class AiStatusNotifier extends ValueNotifier<String> {
  AiStatusNotifier() : super('');

  /// The switch or the intro changed: redraw what reads the status.
  void poke() => notifyListeners();
}

/// The kit the app uses; tests put a fake here.
DeviceAiKit deviceAi = const ChannelDeviceAi();

/// A phone without the AI (and tests): every answer is "no", at once.
class NoDeviceAi implements DeviceAiKit {
  const NoDeviceAi();
  @override
  Future<Json?> status() async => const {'available': false, 'reason': ''};
  @override
  Future<Json?> readReceipt(String text) async => null;
  @override
  Future<Json?> readAlert(String text, List<String> categories) async => null;
  @override
  Future<Json?> readVoice(String text, List<String> categories) async => null;
  @override
  Future<String> writeRecap(String facts) async => '';
  @override
  Future<Json?> extractEntities(String text) async => null;
}

abstract class DeviceAiKit {
  /// {available: bool, reason: String}
  Future<Json?> status();
  Future<Json?> readReceipt(String text);
  Future<Json?> readAlert(String text, List<String> categories);
  Future<Json?> readVoice(String text, List<String> categories);
  Future<String> writeRecap(String facts);
  Future<Json?> extractEntities(String text);
}

class ChannelDeviceAi implements DeviceAiKit {
  const ChannelDeviceAi();
  static const _ch = MethodChannel('duitful/kit');

  Future<Json?> _map(String method, Map<String, Object?> args) async {
    try {
      final r = await _ch.invokeMapMethod<String, Object?>(method, args);
      return r == null ? null : Map<String, dynamic>.from(r);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<Json?> status() => _map('aiStatus', const {});

  @override
  Future<Json?> readReceipt(String text) =>
      _map('aiReadReceipt', {'text': text});

  @override
  Future<Json?> readAlert(String text, List<String> categories) {
    if (!aiHasAlertReader) return Future.value(null);
    return _map('aiReadAlert', {'text': text, 'categories': categories});
  }

  @override
  Future<Json?> readVoice(String text, List<String> categories) =>
      _map('aiReadVoice', {'text': text, 'categories': categories});

  @override
  Future<String> writeRecap(String facts) async {
    final r = await _map('aiWriteRecap', {'facts': facts, 'lang': 'en'});
    return '${r?['text'] ?? r?['json'] ?? ''}';
  }

  @override
  Future<Json?> extractEntities(String text) =>
      _map('extractEntities', {'text': text});
}

/// Waits at most [ms]; null on timeout or error.
Future<T?> aiWithin<T>(Future<T?> f, int ms) async {
  try {
    return await f.timeout(Duration(milliseconds: ms));
  } catch (_) {
    return null;
  }
}

/// refreshAiStatus: asks the phone once (2.5 s at most).
Future<String> refreshAiStatus() async {
  final r = await aiWithin(deviceAi.status(), 2500);
  final st = r?['available'] == true
      ? 'on'
      : r?['reason'] == 'downloading'
      ? 'getting-ready'
      : 'none';
  aiStatus.value = st;
  return st;
}

/// The kit, only when the AI is switched on and ready now.
Future<DeviceAiKit?> aiReadyKit(Json? st) async {
  if (!aiAllowed(st)) return null;
  final s = aiStatus.value == 'on' ? 'on' : await refreshAiStatus();
  return s == 'on' ? deviceAi : null;
}

/// The model's reply in either shape (iOS: the fields; Android: JSON text,
/// sometimes in a code fence) → the fields, or null.
Json? aiReplyFields(Json? reply) {
  if (reply == null) return null;
  final j = reply['json'];
  if (j is! String) return reply;
  final m = RegExp(
    r'\{[\s\S]*\}',
  ).firstMatch(j.replaceAll(RegExp(r'```(?:json)?', caseSensitive: false), ''));
  if (m == null) return null;
  try {
    final v = jsonDecode(m.group(0)!);
    return v is Map ? Map<String, dynamic>.from(v) : null;
  } catch (_) {
    return null;
  }
}

String _str(Object? v, int max) {
  if (v is! String) return '';
  final t = v.trim();
  return t.length > max ? t.substring(0, max) : t;
}

class AiReceipt {
  const AiReceipt({
    this.total,
    this.merchant = '',
    this.date = '',
    this.currency = '',
  });
  final double? total;
  final String merchant;
  final String date;
  final String currency;
}

/// parseAiReceiptReply.
AiReceipt? parseAiReceiptReply(Json? reply) {
  final f = aiReplyFields(reply);
  if (f == null) return null;
  final t = f['total'];
  final total = t is num ? t.toDouble() : double.tryParse('${t ?? ''}');
  final d = _str(f['date'], 20);
  final c = _str(f['currency'], 10);
  return AiReceipt(
    total: total != null && total.isFinite && total > 0
        ? (total * 100).roundToDouble() / 100
        : null,
    merchant: _str(f['merchant'], 80),
    date: RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(d) ? d : '',
    currency: RegExp(r'^[A-Za-z]{3}$').hasMatch(c) ? c.toUpperCase() : '',
  );
}

class AiAlert {
  const AiAlert(this.direction, this.counterparty, this.category, this.promo);
  final String direction; // spend | income | move | ignore | ''
  final String counterparty;
  final String category;
  final bool promo;
}

/// parseAiAlertReply.
AiAlert? parseAiAlertReply(Json? reply) {
  final f = aiReplyFields(reply);
  if (f == null) return null;
  final dir = '${f['direction'] ?? ''}'.toLowerCase().trim();
  final p = f['is_promo_or_security'];
  return AiAlert(
    const ['spend', 'income', 'move', 'ignore'].contains(dir) ? dir : '',
    _str(f['counterparty'], 60),
    _str(f['category'], 40),
    p == true || p == 'true',
  );
}

class AiVoice {
  const AiVoice(this.direction, this.category, this.note);
  final String direction; // spend | income | ''
  final String category;
  final String note;
}

/// parseAiVoiceReply.
AiVoice? parseAiVoiceReply(Json? reply) {
  final f = aiReplyFields(reply);
  if (f == null) return null;
  final dir = '${f['direction'] ?? ''}'.toLowerCase().trim();
  return AiVoice(
    dir == 'spend' || dir == 'income' ? dir : '',
    _str(f['category'], 40),
    _str(f['note'], 60),
  );
}

/// A name the model offers counts only if the text says it.
String aiNameInText(String? name, String? text) {
  final n = (name ?? '').trim();
  return n.length >= 2 && (text ?? '').toLowerCase().contains(n.toLowerCase())
      ? n
      : '';
}

/// A category counts only if the app already has it (its own spelling).
String aiCategoryIn(String? cat, Iterable<String> cats) {
  final c = (cat ?? '').trim().toLowerCase();
  if (c.isEmpty) return '';
  for (final x in cats) {
    if (x.toLowerCase() == c) return x;
  }
  return '';
}

// ---------- The phone's AI at work ----------

class AiBatch {
  AiBatch(this.label, this.say, this.total);
  final String label;
  final String say;
  final int total;
  int done = 0;
}

/// withAiThinking: the badge counts while any call runs; a call you wait on
/// (overlay) opens the thinking sheet with its label. Long batches report
/// "{done} of {total}". Hide puts the sheet away; the call carries on.
class AiThinking extends ChangeNotifier {
  int _calls = 0;
  final List<String> _overlays = [];
  AiBatch? batch;
  bool hidden = false;

  bool get busy => _calls > 0 || batch != null;

  /// The sheet shows while an overlay call or a batch runs, until Hide.
  bool get sheetOpen => !hidden && (_overlays.isNotEmpty || batch != null);

  String get label => batch?.label ?? (_overlays.isEmpty ? '' : _overlays.last);

  Future<T?> run<T>(
    Future<T?> Function() fn, {
    bool overlay = false,
    String label = '',
    int timeoutMs = 8000,
  }) async {
    _calls++;
    if (overlay) {
      _overlays.add(label);
      hidden = false;
    }
    notifyListeners();
    try {
      return await fn().timeout(Duration(milliseconds: timeoutMs));
    } catch (_) {
      return null;
    } finally {
      _calls--;
      if (overlay) _overlays.remove(label);
      notifyListeners();
    }
  }

  AiBatch batchStart(String label, String say, int total) {
    final b = AiBatch(label, say, total < 1 ? 1 : total);
    batch = b;
    hidden = false;
    notifyListeners();
    return b;
  }

  void batchStep(AiBatch b, int done) {
    if (batch != b) return;
    b.done = done.clamp(0, b.total);
    notifyListeners();
  }

  void batchEnd(AiBatch b) {
    if (batch != b) return;
    batch = null;
    notifyListeners();
  }

  void hide() {
    hidden = true;
    notifyListeners();
  }

  void show() {
    hidden = false;
    notifyListeners();
  }
}

final AiThinking aiThinking = AiThinking();
