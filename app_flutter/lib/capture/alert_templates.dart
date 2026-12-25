/// Reads an alert with the wording library in alert-templates/ (the
/// repository's top folder), before the general rules in capture_rules.dart.
/// The same reader as alert-templates/lib.mjs; test/alert_templates_test.dart
/// holds the two together. Pure: text in, a reading out.
library;

part 'alert_templates.g.dart';

class AlertBook {
  const AlertBook({
    required this.id,
    required this.name,
    required this.country,
    required this.currency,
    required this.echo,
    required this.packages,
    required this.templates,
  });

  final String id;
  final String name;
  final String country;
  final String currency;

  /// A phone wallet that repeats what the bank's own alert says.
  final bool echo;
  final List<String> packages;
  final List<AlertTemplate> templates;
}

class AlertTemplate {
  const AlertTemplate({
    required this.id,
    required this.dir,
    required this.kind,
    this.title,
    this.party = '',
    this.twin = false,
    required this.text,
  });

  final String id;

  /// 'out', 'in', 'move' (between the reader's own accounts) or 'none'.
  final String dir;
  final String kind;
  final List<String>? title;
  final String party;

  /// The second alert some banks send for one payment (a card alert, then a
  /// balance alert): dropped when the first is already waiting.
  final bool twin;
  final String text;
}

/// What a template made of an alert. [dir] 'none' is an alert that is known
/// not to be money moving: nothing else may read it either.
typedef AlertReading = ({
  AlertBook book,
  String dir,
  String kind,
  String id,
  bool twin,
  double amount,
  String currency,
  String party,
  String label,
});

AlertBook? alertBookFor(String pkg) {
  for (final b in kAlertBooks) {
    if (b.packages.contains(pkg)) return b;
  }
  return null;
}

final _spaces = RegExp('[\u00a0\u2000-\u200a\u202f\u205f\u3000]');
final _unseen = RegExp('[\u200b-\u200f\u2060\ufeff\u00ad]');
final _joinRe = RegExp('[A-Za-z\u00c0-\u024f\u1e00-\u1eff][\u0300-\u0323]');

/// Spaces, quotes and accents in one form (tidy in lib.mjs).
String tidyAlert(String? s) {
  var t = (s ?? '')
      .replaceAll(_spaces, ' ')
      .replaceAll(_unseen, '')
      .replaceAll(RegExp('[’‘`´]'), "'")
      .replaceAll(RegExp('[“”]'), '"')
      .replaceAll(RegExp(r'\r\n?'), '\n');
  for (var i = 0; i < 3; i++) {
    t = t.replaceAllMapped(_joinRe, (m) => kJoin[m[0]!] ?? m[0]!);
  }
  return t
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r' ?\n ?'), '\n')
      .trim();
}

({double amount, String currency})? alertMoney(String raw, String home) {
  final m = kMoneyRe.firstMatch(tidyAlert(raw));
  if (m == null) return null;
  final tok = (m[1] ?? m[3] ?? '').toUpperCase();
  var currency = tok.isEmpty ? home : kMoneyWords[tok] ?? home;
  if (currency == r'$') currency = kDollars.contains(home) ? home : 'USD';
  var n = m[2]!.replaceAll(' ', '');
  final dot = n.lastIndexOf('.'), comma = n.lastIndexOf(',');
  final last = dot > comma ? dot : comma;
  final tail = last < 0 ? 0 : n.length - last - 1;
  final marks = RegExp('[.,]');
  n = last >= 0 && (tail == 1 || tail == 2)
      ? '${n.substring(0, last).replaceAll(marks, '')}.${n.substring(last + 1)}'
      : n.replaceAll(marks, '');
  final v = double.tryParse(n.startsWith('.') ? '0$n' : n);
  if (v == null) return null;
  final amount = (v * 100).round() / 100;
  return amount > 0 && amount < 1e10
      ? (amount: amount, currency: currency)
      : null;
}

String alertParty(String raw) {
  final s = tidyAlert(raw)
      .split('\n')
      .first
      .replaceFirst(RegExp(r'^[\s:,\-]+'), '')
      .replaceFirst(RegExp(r'[\s.,;:!?…。，\-]+$'), '')
      .trim();
  if (s.isEmpty ||
      (RegExp(r'^[\d\s*•·●.xX#\-/:]+$').hasMatch(s) &&
          !RegExp(r'^\d{1,4}$').hasMatch(s))) {
    return '';
  }
  return s.length > 60 ? s.substring(0, 60).trim() : s;
}

typedef _Ready = ({AlertTemplate t, List<RegExp>? title, RegExp text});
final _ready = <String, List<_Ready>>{};

RegExp _re(String src) => RegExp(
  src.replaceAll('~M~', kMoneySrc).replaceAll('~N~', kNumSrc),
  caseSensitive: false,
);

/// The first template that covers the whole alert, or null: then the general
/// rules read it.
/// [home] is the app's currency: a plain "$" from a wallet used in many
/// countries (Google Wallet, Wise) means that one when it is a dollar.
AlertReading? readAlertTemplate(
  String pkg,
  String title,
  String text, {
  String home = '',
}) {
  final book = alertBookFor(pkg);
  if (book == null) return null;
  String cut(String s, int n) => s.length > n ? s.substring(0, n) : s;
  final ti = cut(tidyAlert(title), 300), tx = cut(tidyAlert(text), 1200);
  final ready = _ready[book.id] ??= [
    for (final t in book.templates)
      (t: t, title: t.title?.map(_re).toList(), text: _re(t.text)),
  ];
  AlertReading none(AlertTemplate t, String kind) => (
    book: book,
    dir: 'none',
    kind: kind,
    id: t.id,
    twin: false,
    amount: 0,
    currency: '',
    party: '',
    label: '',
  );
  for (final r in ready) {
    final m = r.text.firstMatch(tx);
    if (m == null) continue;
    RegExpMatch? mt;
    if (r.title != null) {
      for (final x in r.title!) {
        if ((mt = x.firstMatch(ti)) != null) break;
      }
      if (mt == null) continue;
    }
    final t = r.t;
    if (t.dir == 'none') return none(t, t.kind);
    final g = <String, String>{};
    final open = <String>[];
    for (final x in [?mt, m]) {
      for (final k in x.groupNames) {
        final v = x.namedGroup(k);
        if (v == null) continue;
        k.startsWith('open') ? open.add(v) : g[k] = v;
      }
    }
    final who = g['party'] ?? '';
    if (kStop.hasMatch(open.join('\n').replaceAll(kIfClause, ' ')) ||
        kStopName.hasMatch(who) ||
        kStopSmall.hasMatch(who) ||
        (r.title == null &&
            t.kind != 'refund' &&
            t.kind != 'reversal' &&
            kStopTitle.hasMatch(ti))) {
      return none(t, 'other');
    }
    final got = alertMoney(
      g['amount'] ?? '',
      book.country == 'XX' && kDollars.contains(home) ? home : book.currency,
    );
    if (got == null) continue;
    return (
      book: book,
      dir: t.dir,
      kind: t.kind,
      id: t.id,
      twin: t.twin,
      amount: got.amount,
      currency: got.currency,
      party: alertParty(g['party'] ?? t.party),
      label: kCreditLabels[t.kind] ?? '',
    );
  }
  return null;
}
