// Quick actions (app/script.js "Quick actions"): the home-screen widget, the
// long-press launcher shortcuts, the Quick Settings tile and the quick-add
// notification's Review all open duitful://action/<name>. The link waits in
// SplitLinks until the vault is open and setup is done, then runs once.
library;

enum QuickAction {
  spend('spend'),
  scan('scan'),
  split('split'),
  debt('debt'),
  saving('saving'),
  review('review'),
  noSpend('no-spend'),
  voice('voice'),

  /// Kira's boat, the widget: opens Debts, where the same water is.
  boat('boat');

  const QuickAction(this.slug);
  final String slug;
}

/// quickActionFromUrl: the action in `duitful://action/<name>` or `?action=`,
/// or null for anything else, so a stray link can never drive the app.
QuickAction? quickActionFromUrl(Object? url) {
  final raw = '${url ?? ''}'.trim();
  if (raw.isEmpty) return null;
  var name = '';
  final custom = RegExp(
    r'^duitful://action/([a-z-]+)',
    caseSensitive: false,
  ).firstMatch(raw);
  if (custom != null) {
    name = custom.group(1)!;
  } else if (raw.startsWith('duitful:')) {
    final q = Uri.tryParse(raw)?.queryParameters['action'];
    name = q ?? '';
  } else {
    return null;
  }
  name = name.toLowerCase();
  for (final a in QuickAction.values) {
    if (a.slug == name) return a;
  }
  return null;
}

/// quickActionTextFromUrl: ?text= for "voice" (Siri / Assistant), ≤ 300.
String quickActionTextFromUrl(Object? url) {
  final raw = '${url ?? ''}';
  final i = raw.indexOf('?');
  if (i < 0) return '';
  try {
    final t = Uri.splitQueryString(raw.substring(i + 1))['text'] ?? '';
    final s = t.trim();
    return s.length > 300 ? s.substring(0, 300) : s;
  } on Object {
    return '';
  }
}

/// One launch can deliver the same link twice (cold start and the stream):
/// the same action inside two seconds is the same tap.
class QuickActionDedupe {
  QuickAction? _last;
  DateTime? _at;

  bool fresh(QuickAction a, DateTime now) {
    final at = _at;
    if (_last == a && at != null && now.difference(at).inMilliseconds < 2000) {
      return false;
    }
    _last = a;
    _at = now;
    return true;
  }
}
