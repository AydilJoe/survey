// Which season greetings this device has shown (the web's duitful.kiraGreet).
import 'dart:convert';

import 'kira_seasons.dart';

/// The device's record of greetings: season key → the day first shown, or
/// "x" once dismissed (the web's `duitful.kiraGreet`).
class KiraGreetLog {
  KiraGreetLog([Map<String, String>? seen]) : seen = seen ?? {};

  factory KiraGreetLog.parse(String? raw) {
    try {
      final v = jsonDecode(raw ?? '{}');
      if (v is Map) {
        return KiraGreetLog({
          for (final e in v.entries) '${e.key}': '${e.value}',
        });
      }
    } catch (_) {}
    return KiraGreetLog();
  }

  final Map<String, String> seen;

  String encode() {
    // Keep the last few seasons only.
    final keys = seen.keys.toList();
    if (keys.length > 12) {
      for (final k in keys.take(keys.length - 12)) {
        seen.remove(k);
      }
    }
    return jsonEncode(seen);
  }

  /// Whether to show [s]'s greeting today; records the first day. Returns
  /// (show, changed).
  (bool, bool) visit(KiraSeason s, String today) {
    final was = seen[s.key];
    final show = was == null || was == today;
    if (show && was == null) {
      seen[s.key] = today;
      return (true, true);
    }
    return (show, false);
  }
}
