/// Takes money, contact details, long numbers and the person's own names and
/// entry text out of feedback, on the phone, before it is shown for sending.
/// The server repeats the number part (api/_lib/intake/scrub.js); the names
/// can only be known here.
library;

import '../capture/capture_rules.dart' show kTxnProviders;
import '../data/state.dart' show Json;

final _email = RegExp(
  r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}',
  caseSensitive: false,
);
final _link = RegExp(r'\b(?:https?://|www\.)\S+', caseSensitive: false);
final _money = RegExp(
  r'(?:\bRM|\bMYR|S\$|\bSGD|\bUSD|\$|\bRp|\bIDR|฿|\bTHB|₱|\bPHP)\s?\d(?:[\d,.]*\d)?(?:\s?(?:k|m|ribu|juta)\b)?'
  r'|\b\d(?:[\d,.]*\d)?\s?(?:ringgit|sen|myr|rm)\b',
  caseSensitive: false,
);
final _bareMoney = RegExp(
  r'\b\d{1,3}(?:,\d{3})+(?:\.\d+)?\b|\b\d+\.\d{2}\b(?!\.\d)',
);
final _longNumber = RegExp(r'\+?\d(?:[\s-]?\d){4,}');
final _cjk = RegExp(r'[\u3400-\u9fff]');

/// Vault fields that hold what a person typed or a bank wrote.
const _typed = {
  'name', 'note', 'notes', 'title', 'label', 'who', 'me', 'lender', 'text',
  'ref', 'account', 'email', 'proEmail', 'phone', 'merchant', //
};

/// Parts of the vault that hold the app's own settings, not the person's words.
const _settings = {
  'fx', 'homeLayout', 'milestones', 'reminders', 'streak', 'kiraStats', //
};

/// Words of the app itself. "Food is missing" has to stay readable even when
/// an entry is called Food.
const _ours = {
  'food', 'groceries', 'transport', 'bills', 'bill', 'shopping', 'health',
  'entertainment', 'subscriptions', 'subscription', 'travel', 'education',
  'other', 'others', 'rent', 'salary', 'income', 'spend', 'spending', 'cash',
  'card', 'credit card', 'car', 'house', 'loan', 'debt', 'debts', 'saving',
  'savings', 'goal', 'wallet', 'wallets', 'bank', 'home', 'monthly', 'tax',
  'zakat', 'settings', 'reports', 'split', 'kira', 'duitful', 'amount',
  'number', 'email', 'link', 'private', 'the', 'and', 'app', 'you', 'not', //
};

/// Short words inside a Malaysian name that say nothing about who it is.
const _joiners = {'bin', 'binti', 'anak', 'the', 'and', 'mr', 'mrs', 'ms'};

/// Everything in the vault the person would not want repeated: names of
/// people, debts, wallets and goals, and the text of entries. Longest first.
List<String> knownPrivate(Json state) {
  final ours = {
    ..._ours,
    for (final p in kTxnProviders) ...[
      p.name.toLowerCase(),
      if (p.short != null) p.short!.toLowerCase(),
    ],
  };
  final out = <String>{};
  void add(String raw) {
    final t = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final least = _cjk.hasMatch(t) ? 2 : 3;
    if (t.length < least || t.length > 200 || ours.contains(t)) return;
    out.add(t);
  }

  void walk(Object? v, String key, bool person) {
    if (v is Map) {
      for (final e in v.entries) {
        final k = '${e.key}';
        if (_settings.contains(k)) continue;
        walk(e.value, k, person || k == 'people');
      }
    } else if (v is List) {
      for (final x in v) {
        walk(x, key, person);
      }
    } else if (v is String && _typed.contains(key)) {
      add(v);
      // "Siti Aminah binti Ali" is also Siti, Aminah and Ali.
      if (person || key == 'me' || key == 'who') {
        for (final w in v.split(RegExp(r'\s+'))) {
          if (!_joiners.contains(w.toLowerCase())) add(w);
        }
      }
    }
  }

  walk(state, '', false);
  return out.toList()..sort((a, b) => b.length.compareTo(a.length));
}

/// [text] as it may leave the phone. [known] comes from [knownPrivate].
String scrubFeedback(String text, {List<String> known = const []}) {
  var t = text
      .replaceAll(RegExp(r'\r\n?'), '\n')
      .replaceAll(_email, '[email]')
      .replaceAll(_link, '[link]');
  // Names first, so "TNG 4455" goes whole and not as "TNG [number]".
  String flat(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  var low = flat(t);
  for (final k in known) {
    if (!low.contains(k)) continue;
    final body = RegExp.escape(k).replaceAll(' ', r'\s+');
    t = t.replaceAll(
      _cjk.hasMatch(k)
          ? RegExp(body, caseSensitive: false, unicode: true)
          : RegExp(
              '(?<![\\p{L}\\p{N}\\[])$body(?![\\p{L}\\p{N}\\]])',
              caseSensitive: false,
              unicode: true,
            ),
      '[private]',
    );
    low = flat(t);
  }
  return t
      .replaceAll(RegExp(r'\[private\](?:\s+\[private\])+'), '[private]')
      .replaceAll(_money, '[amount]')
      .replaceAll(_bareMoney, '[amount]')
      .replaceAll(_longNumber, '[number]')
      .replaceAll(RegExp(r' {2,}'), ' ')
      .trim();
}
