// Talk with Kira (1.132.0): one live voice call with Kira AI+ over the
// Gemini Live WebSocket. The server (?op=live) hands out a single-use token
// with Kira's rules and the phone's redacted summary locked in; the phone
// streams the mic (16 kHz) and plays Kira's voice (24 kHz) through
// [liveAudio]. Charged by the minute: [tick] asks the server for each
// further minute, and the call ends when the month's minutes are used.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../pro/ai_plus.dart' show LiveStart;
import 'live_audio.dart';

/// The Live WebSocket; tests put a fake behind [liveConnect].
abstract class LiveSocket {
  Stream<Object?> get stream;
  void send(String message);
  Future<void> close();
}

class _IoSocket implements LiveSocket {
  _IoSocket(this._ws);
  final WebSocket _ws;
  @override
  Stream<Object?> get stream => _ws;
  @override
  void send(String message) => _ws.add(message);
  @override
  Future<void> close() => _ws.close();
}

typedef LiveConnect = Future<LiveSocket> Function(Uri url);

/// How the app opens the Live WebSocket.
LiveConnect liveConnect = (url) async => _IoSocket(
  await WebSocket.connect(url.toString()).timeout(const Duration(seconds: 12)),
);

/// Why a call ended.
enum LiveEnd {
  /// The person hung up (or closed the sheet).
  hangup,

  /// This month's live voice minutes are used.
  minutes,

  /// The call reached its length (the token's minutes).
  time,

  /// The microphone isn't allowed.
  denied,

  /// It couldn't connect, or the line dropped.
  error,
}

/// One live call. Callbacks run on the main isolate in order.
class KiraLiveCall {
  KiraLiveCall({
    required this.start,
    required this.tick,
    this.onConnected,
    this.onUserPartial,
    this.onUser,
    this.onKiraPartial,
    this.onKira,
    this.onSpeaking,
    this.onLevel,
    this.onEnd,
    LiveAudio? audio,
  }) : audio = audio ?? liveAudio;

  final LiveStart start;

  /// One more minute from the server; false when there are none left.
  final Future<bool> Function() tick;
  final LiveAudio audio;
  final VoidCallback? onConnected;
  final ValueChanged<String>? onUserPartial;

  /// What the person said this turn (the transcript of their words).
  final ValueChanged<String>? onUser;
  final ValueChanged<String>? onKiraPartial;

  /// What Kira said this turn; [interrupted] when the person cut in.
  final void Function(String text, bool interrupted)? onKira;
  final ValueChanged<bool>? onSpeaking;

  /// The mic's level while the person talks, Kira's while she does.
  final ValueChanged<double>? onLevel;
  final ValueChanged<LiveEnd>? onEnd;

  LiveSocket? _socket;
  StreamSubscription<Object?>? _socketSub;
  StreamSubscription<LiveAudioEvent>? _audioSub;
  Timer? _tickTimer;
  Timer? _endTimer;
  bool _connected = false;
  bool _ended = false;
  bool _speaking = false;
  bool _muted = false;
  String _user = '';
  String _kira = '';

  bool get connected => _connected && !_ended;
  bool get ended => _ended;
  bool get muted => _muted;

  /// Connects; [onConnected] once Kira is listening, else [onEnd].
  Future<void> begin() async {
    if (!await audio.permission()) {
      _end(LiveEnd.denied);
      return;
    }
    if (_ended) return;
    try {
      final url = Uri.parse(start.url)
          .replace(queryParameters: {'access_token': start.token});
      final s = await liveConnect(url);
      if (_ended) {
        await s.close();
        return;
      }
      _socket = s;
      _socketSub = s.stream.listen(
        _message,
        onDone: () => _end(_ended ? LiveEnd.hangup : LiveEnd.error),
        onError: (_) => _end(LiveEnd.error),
      );
      s.send(jsonEncode({'setup': start.setup}));
    } catch (_) {
      _end(LiveEnd.error);
    }
  }

  /// Mute: the mic stops going to Kira (she hears silence).
  void setMuted(bool on) {
    if (_muted == on) return;
    _muted = on;
    if (on && _connected) {
      _socket?.send(
        jsonEncode({
          'realtimeInput': {'audioStreamEnd': true},
        }),
      );
    }
  }

  Future<void> hangUp() async => _end(LiveEnd.hangup);

  void _message(Object? raw) {
    if (_ended) return;
    Map? m;
    try {
      final text = raw is String
          ? raw
          : raw is List<int>
          ? utf8.decode(raw)
          : '';
      final d = jsonDecode(text);
      if (d is Map) m = d;
    } catch (_) {}
    if (m == null) return;
    if (m.containsKey('setupComplete')) {
      _ready();
      return;
    }
    if (m['goAway'] != null) {
      _end(LiveEnd.time);
      return;
    }
    final sc = m['serverContent'];
    if (sc is! Map) return;
    final heard = sc['inputTranscription'];
    if (heard is Map && heard['text'] is String) {
      _user += heard['text'] as String;
      onUserPartial?.call(_user.trim());
    }
    final said = sc['outputTranscription'];
    if (said is Map && said['text'] is String) {
      _flushUser();
      _kira += said['text'] as String;
      onKiraPartial?.call(_kira.trim());
    }
    final turn = sc['modelTurn'];
    if (turn is Map && turn['parts'] is List) {
      for (final p in turn['parts'] as List) {
        final inline = p is Map ? p['inlineData'] : null;
        if (inline is Map && inline['data'] is String) {
          _flushUser();
          try {
            audio.play(base64Decode(inline['data'] as String));
          } catch (_) {}
        }
      }
    }
    if (sc['interrupted'] == true) {
      audio.flush();
      _flushKira(interrupted: true);
    }
    if (sc['turnComplete'] == true) {
      _flushUser();
      _flushKira(interrupted: false);
    }
  }

  void _flushUser() {
    final t = _user.trim();
    _user = '';
    if (t.isNotEmpty) onUser?.call(t);
  }

  void _flushKira({required bool interrupted}) {
    final t = _kira.trim();
    _kira = '';
    if (t.isNotEmpty) onKira?.call(t, interrupted);
  }

  Future<void> _ready() async {
    if (_connected || _ended) return;
    try {
      await audio.start();
    } catch (_) {
      _end(LiveEnd.error);
      return;
    }
    if (_ended) {
      await audio.stop();
      return;
    }
    _connected = true;
    _audioSub = audio.events.listen(_audio);
    _tickTimer = Timer.periodic(const Duration(seconds: 60), (_) async {
      if (_ended) return;
      if (!await tick()) _end(LiveEnd.minutes);
    });
    final secs = start.maxSeconds > 0 ? start.maxSeconds : 60;
    _endTimer = Timer(Duration(seconds: secs), () => _end(LiveEnd.time));
    onConnected?.call();
  }

  void _audio(LiveAudioEvent e) {
    if (_ended) return;
    final mic = e.mic;
    if (mic != null && !_muted) {
      _socket?.send(
        jsonEncode({
          'realtimeInput': {
            'audio': {
              'data': base64Encode(mic),
              'mimeType': 'audio/pcm;rate=16000',
            },
          },
        }),
      );
    }
    if (e.speaking != null && e.speaking != _speaking) {
      _speaking = e.speaking!;
      onSpeaking?.call(_speaking);
    }
    if (_speaking && e.out != null) onLevel?.call(e.out!);
    if (!_speaking && e.level != null) onLevel?.call(_muted ? 0 : e.level!);
  }

  void _end(LiveEnd why) {
    if (_ended) return;
    _ended = true;
    _tickTimer?.cancel();
    _endTimer?.cancel();
    _audioSub?.cancel();
    _socketSub?.cancel();
    unawaited(audio.stop());
    final s = _socket;
    _socket = null;
    if (s != null) unawaited(s.close().catchError((_) {}));
    _flushUser();
    _flushKira(interrupted: false);
    if (_speaking) {
      _speaking = false;
      onSpeaking?.call(false);
    }
    onEnd?.call(why);
  }
}

/// Every figure Kira said is in what she was given (the summary) or what
/// the person said (the server's numbersAllowed, after the fact: a live
/// voice can't be checked before it is heard).
bool liveFiguresOk(String said, List<String> sources) {
  final re = RegExp(r'\d[\d,]*(?:\.\d+)?');
  List<double> nums(String s) => [
    for (final m in re.allMatches(s))
      ?double.tryParse(m[0]!.replaceAll(',', '')),
  ];
  final want = nums(said);
  if (want.isEmpty) return true;
  final have = nums(sources.join(' '));
  return want.every((n) => have.any((h) => (h - n).abs() < 0.005));
}
