/// Haptic taps that honour Settings → Haptics (the web's `kiraHaptic`,
/// silenced by `duitful.hapticsOff`).
library;

import 'package:flutter/services.dart';

/// Kept in step by the vault; on by default.
bool hapticsOn = true;

abstract final class Haptics {
  static void selection() {
    if (hapticsOn) HapticFeedback.selectionClick();
  }

  static void light() {
    if (hapticsOn) HapticFeedback.lightImpact();
  }

  static void medium() {
    if (hapticsOn) HapticFeedback.mediumImpact();
  }

  static void heavy() {
    if (hapticsOn) HapticFeedback.heavyImpact();
  }
}
