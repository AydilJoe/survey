/// Haptic taps that honour Settings → Haptics (the web's `kiraHaptic`,
/// silenced by `duitful.hapticsOff`).
library;

import 'package:flutter/foundation.dart' show ValueChanged;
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

  /// A switch's [onChanged] with a tick first; null stays null, so a
  /// disabled switch stays disabled.
  static ValueChanged<bool>? ticked(ValueChanged<bool>? onChanged) =>
      onChanged == null
      ? null
      : (on) {
          selection();
          onChanged(on);
        };
}
