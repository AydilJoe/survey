/// Slide to Save (app/voice.js "Slide to Save", 1.97.0): a hold on the
/// bubble opens Talk to Kira with the finger still down. Cancel sits up-left
/// and Save up-right of the bubble (135° / 45°, or beside it on the side
/// rail); letting go on Save saves, on Cancel closes, anywhere else stops
/// listening and leaves the rows to check. Save is armed only with an amount
/// and no split row (a split request is always sent from review).
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../data/state.dart' show Json;

/// VOICE_SLIDE_HIT: a target counts within this many px of its centre.
const double kVoiceSlideHit = 44;

/// VOICE_SLIDE_FINAL_MS: how long Save waits for the last words.
const Duration kVoiceSlideFinal = Duration(milliseconds: 600);

/// VOICE_SLIDE_HINT_KEY: the first hold's hint has shown (device-only).
const kHoldSlideHintKey = 'duitful.holdSlideHint';

/// HOLD_TALK_DONE_KEY: a hold has opened Talk to Kira once; the "Hold to
/// talk" pill and the voice nudge stop (device-only).
const kHoldTalkDoneKey = 'duitful.holdTalkDone';

/// VOICE_NUDGE_KEY: the once-only nudge after a manual save has shown.
const kVoiceNudgeKey = 'duitful.voiceNudgeShown';

/// Where Cancel and Save sit for a bubble at [bubble] on a [screen]
/// (voiceHoldLayout), kept 40px inside the edges.
({Offset cancel, Offset save}) voiceHoldLayout(
  Rect bubble,
  Size screen, {
  bool side = false,
}) {
  final c = bubble.center;
  const half = 32.0;
  double cx(double x) =>
      x.clamp(half + 8, math.max(half + 8, screen.width - half - 8));
  double cy(double y) =>
      y.clamp(half + 8, math.max(half + 8, screen.height - half - 8));
  Offset keep(Offset p) =>
      Offset(cx(p.dx).roundToDouble(), cy(p.dy).roundToDouble());
  if (side) {
    return (
      cancel: keep(c + const Offset(104, -52)),
      save: keep(c + const Offset(104, 52)),
    );
  }
  final size = math.max(48.0, bubble.width);
  final r = math.max(100.0, size / 2 + 66);
  final k = math.sqrt1_2;
  return (
    cancel: keep(c + Offset(-r * k, -r * k)),
    save: keep(c + Offset(r * k, -r * k)),
  );
}

/// voiceHoldHit: 'cancel', 'save' or '' for a finger at [p]; an unarmed
/// Save is dimmed and does nothing.
String voiceHoldHit(
  Offset p,
  ({Offset cancel, Offset save}) pts, {
  required bool armed,
}) {
  var best = '';
  var bestD = double.infinity;
  for (final (key, at) in [('cancel', pts.cancel), ('save', pts.save)]) {
    final d = (p - at).distance;
    if (d <= kVoiceSlideHit && d < bestD) {
      best = key;
      bestD = d;
    }
  }
  if (best == 'save' && !armed) return '';
  return best;
}

bool _hasSplit(Json it) {
  final sp = it['split'];
  return sp is Map && sp['people'] is List && (sp['people'] as List).isNotEmpty;
}

/// voiceHoldArmed: something to save, and nothing that would send a request.
bool voiceHoldArmed(List<Json> items) {
  if (!items.any((it) {
    final a = it['amount'];
    return a is num && a > 0;
  })) {
    return false;
  }
  return !items.any(_hasSplit);
}

/// The finger that popped the bubble, followed while it stays down. The
/// bubble keeps receiving that pointer after the stage opens over it and
/// passes every move and the release here.
class VoiceHold extends ChangeNotifier {
  VoiceHold(this.bubble);

  /// The bubble's rect on screen when it popped.
  final Rect bubble;

  /// Where the finger is (global), while it is down.
  Offset? finger;

  /// 'up' (with [releasedAt]), 'review' (cancelled), or null while down.
  String? released;
  Offset? releasedAt;

  void move(Offset p) {
    if (released != null) return;
    finger = p;
    notifyListeners();
  }

  void up(Offset p) {
    if (released != null) return;
    released = 'up';
    releasedAt = p;
    notifyListeners();
  }

  /// The pointer was cancelled, or the app left the screen: stop and check.
  void cancel() {
    if (released != null) return;
    released = 'review';
    notifyListeners();
  }
}
