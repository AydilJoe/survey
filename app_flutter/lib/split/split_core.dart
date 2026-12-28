// Split bills and payment requests: the data side of app/split.js.
//
// Two rules the whole feature is built on, as on the web:
//   1. Duitful never moves money. A request is an IOU record; the payer pays
//      in their own banking app and Duitful records the settlement.
//   2. Splitting never rewrites what you paid. What the others owe is a
//      receivable, and each repayment is its own income row on the day it
//      landed. The person can switch one bill to "Count only my share"
//      (split_mine.dart); it is never the default for a bill they have.
//
// The link format (DFS2 packed fields, DFS1 deflate JSON, DFS1u plain JSON)
// is byte-compatible with split.js and the public /split page.
import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:math';

import 'package:duitful/i18n.dart';

import '../data/coerce.dart';
import '../data/js.dart';
import '../data/state.dart';
import '../money.dart';
import 'split_mine.dart';

const String kSplitLinkBase = 'https://duitful.app/split';
const int kSplitNameMax = 40;
const int kSplitTitleMax = 60;
const int kSplitNoteMax = 140;
const int kSplitNamesCap = 20;
const double kSplitMatchTolerance = 1;
const double kSplitMatchEps = 0.005;
const int kSplitMatchMaxChoices = 4;
const int kSplitStaleDays = 14;
const String kSplitRelaySep = '~';
final RegExp kSplitRelayTail = RegExp(
  r'^([A-Za-z0-9_-]{16})([A-Za-z0-9_-]{22})$',
);

/* ---------- payload errors ---------- */

class SplitError implements Exception {
  const SplitError(this.code);
  final String code;

  /// splitErrorMessage.
  String get message => switch (code) {
    'not-duitful' => tr(
      "That doesn't look like a Duitful request code. Ask the sender to re-share it.",
    ),
    'version' => tr(
      'This request was made with a newer Duitful. Update the app and try again.',
    ),
    'currency' => tr(
      'Only Malaysian Ringgit requests are supported in this version.',
    ),
    'paid-unknown' => tr(
      "That receipt is for a request this device doesn't have. If you cancelled it, there's nothing left to settle.",
    ),
    'paid-mine' => tr(
      "That's a receipt for a request you received, not one you sent.",
    ),
    'own' => tr("That's your own request — you can't add it as one you owe."),
    'pick' => tr(
      'That link is a bill to tick what you had. Open it in your browser, tick your items, and your share comes back as a request.',
    ),
    _ => tr(
      'That request code looks damaged — messaging apps sometimes trim long links. Ask for it again.',
    ),
  };

  @override
  String toString() => 'SplitError($code)';
}

/* ---------- encode / decode ---------- */

String splitBytesToB64Url(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

/// Lenient like the web's atob: stray bits in the last character are
/// ignored. Throws FormatException on any other character.
List<int> splitB64UrlToBytes(String s) {
  const abc =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  final out = <int>[];
  var acc = 0;
  var bits = 0;
  for (final ch in s.replaceAll('=', '').split('')) {
    final v = abc.indexOf(ch == '+' ? '-' : (ch == '/' ? '_' : ch));
    if (v < 0) throw FormatException('Invalid base64url', s);
    acc = (acc << 6) | v;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out.add((acc >> bits) & 0xff);
      acc &= (1 << bits) - 1;
    }
  }
  if (bits == 6) throw FormatException('Invalid base64url length', s);
  return out;
}

final int _day0 = DateTime.utc(2020).millisecondsSinceEpoch;

/// Days since 2020-01-01 in base 36.
String splitDayPack(Object? iso) {
  if (!isIsoDay(iso)) return '';
  final p = (iso as String).split('-').map(int.parse).toList();
  final ms = DateTime.utc(p[0], p[1], p[2]).millisecondsSinceEpoch;
  return ((ms - _day0) / 864e5).round().toRadixString(36);
}

String splitDayUnpack(String v) {
  if (v.isEmpty) return '';
  final n = int.tryParse(v, radix: 36);
  if (n == null) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(
    _day0 + n * 86400000,
    isUtc: true,
  );
  return dayIso(d);
}

/// Two base-36 characters of FNV-1a over the packed fields.
String splitCheck(String text) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(text)) {
    h ^= b;
    h = (h * 16777619) & 0xffffffff;
  }
  return (h % 1296).toRadixString(36).padLeft(2, '0');
}

String _clean(Object? v) =>
    (v == null ? '' : jsString(v)).replaceAll(RegExp('[\u001e\u001f]'), ' ');

/// splitPack: the DFS2 positional form.
String splitPack(Json obj) {
  final t = obj['t'];
  final f = <String>[
    t == 'paid'
        ? 'p'
        : t == 'pick'
        ? 'k'
        : 'r',
    _clean(obj['id']),
    _clean(obj['ti']),
    splitDayPack(obj['d']),
    jsRound(finiteOr0(obj['a']) * 100).toInt().toRadixString(36),
    _clean(obj['fr']),
    splitDayPack(obj['dd']),
    _clean(obj['n']),
    obj['c'] != null && obj['c'] != 'MYR' ? _clean(obj['c']) : '',
  ];
  final pay = obj['pay'];
  if (pay is List) {
    for (final row in pay) {
      if (row is List && row.length >= 2) {
        f.add('${_clean(row[0])}\u001e${_clean(row[1])}');
      }
    }
  }
  while (f.length > 6 && f.last.isEmpty) {
    f.removeLast();
  }
  final body = f.join('\u001f');
  return '$body\u001f${splitCheck(body)}';
}

Json? splitUnpack(String all) {
  final cut = all.lastIndexOf('\u001f');
  if (cut < 0 || splitCheck(all.substring(0, cut)) != all.substring(cut + 1)) {
    return null;
  }
  final f = all.substring(0, cut).split('\u001f');
  if (f.length < 6 || !const ['r', 'p', 'k'].contains(f[0])) return null;
  final a = int.tryParse(f[4], radix: 36);
  final obj = <String, dynamic>{
    'v': 2,
    't': f[0] == 'p'
        ? 'paid'
        : f[0] == 'k'
        ? 'pick'
        : 'req',
    'id': f[1],
    'ti': f[2],
    'd': splitDayUnpack(f[3]),
    'a': a == null ? double.nan : a / 100,
  };
  if (f[5].isNotEmpty) obj['fr'] = f[5];
  if (f.length > 6 && f[6].isNotEmpty) obj['dd'] = splitDayUnpack(f[6]);
  if (f.length > 7 && f[7].isNotEmpty) obj['n'] = f[7];
  if (f.length > 8 && f[8].isNotEmpty) obj['c'] = f[8];
  final pay = [
    for (final r in f.skip(9))
      if (r.split('\u001e').length > 1 && r.split('\u001e')[1].isNotEmpty)
        [r.split('\u001e')[0], r.split('\u001e')[1]],
  ];
  if (pay.isNotEmpty) obj['pay'] = pay;
  return obj;
}

String splitEncodePayload(Json obj) =>
    'DFS2.${splitBytesToB64Url(utf8.encode(splitPack(obj)))}';

/// The code and the bill's mailbox from `code~<id><key>`.
({String code, Json? relay}) splitRelayParse(String text) {
  final i = text.lastIndexOf(kSplitRelaySep);
  if (i < 0) return (code: text, relay: null);
  final m = kSplitRelayTail.firstMatch(text.substring(i + 1));
  return (
    code: text.substring(0, i),
    relay: m == null ? null : {'id': m.group(1), 'key': m.group(2)},
  );
}

Json splitDecodeBare(String text) {
  final m = RegExp(r'^DFS(\d+)(u?)\.(.+)$', dotAll: true).firstMatch(text);
  if (m == null) throw const SplitError('not-duitful');
  final major = int.parse(m.group(1)!);
  if (major != 1 && major != 2) throw const SplitError('version');
  List<int> bytes;
  try {
    bytes = splitB64UrlToBytes(m.group(3)!);
    if (major == 1 && m.group(2)!.isEmpty) {
      bytes = ZLibDecoder(raw: true).convert(bytes);
    }
  } catch (_) {
    throw const SplitError('damaged');
  }
  Object? obj;
  try {
    final text = utf8.decode(bytes);
    obj = major == 2 ? splitUnpack(text) : jsonDecode(text);
  } catch (_) {
    throw const SplitError('damaged');
  }
  if (obj is! Map) throw const SplitError('damaged');
  final o = Map<String, dynamic>.from(obj);
  if (!const ['req', 'paid', 'pick'].contains(o['t'])) {
    throw const SplitError('damaged');
  }
  if (!jsNumber(o['a']).isFinite) throw const SplitError('damaged');
  if ((o['c'] ?? 'MYR') != 'MYR') throw const SplitError('currency');
  return o;
}

Json splitDecodePayload(String raw) {
  final parts = splitRelayParse(raw.trim());
  final obj = splitDecodeBare(parts.code);
  if (parts.relay != null && (obj['t'] == 'req' || obj['t'] == 'pick')) {
    obj['relay'] = parts.relay;
  }
  return obj;
}

String splitShareLink(String code) => '$kSplitLinkBase#$code';

/// splitCodeFromScanned: the code inside a link, a QR or pasted text.
String splitCodeFromScanned(String text) {
  final s = text.trim();
  final hash = s.indexOf('#');
  if (hash >= 0) return s.substring(hash + 1).trim();
  final m = RegExp(r'DFS\d+u?\.[A-Za-z0-9_-]+(~[A-Za-z0-9_-]+)?').firstMatch(s);
  return m?.group(0) ?? s;
}

/* ---------- the book ---------- */

/// A receipt ("I've paid") waiting for the person owed to confirm it.
class SplitPaidClaim {
  const SplitPaidClaim({
    required this.personId,
    required this.amount,
    required this.date,
    required this.from,
    required this.claimed,
  });
  final String personId;
  final double amount;
  final String date;
  final String from;
  final double claimed;
}

sealed class SplitIngest {
  const SplitIngest();
}

class SplitIngestedRequest extends SplitIngest {
  const SplitIngestedRequest(this.record, {required this.duplicate});
  final Json record;
  final bool duplicate;
}

class SplitIngestedPaid extends SplitIngest {
  const SplitIngestedPaid({
    required this.record,
    required this.person,
    this.claim,
  });
  final Json record;
  final Json person;

  /// null: already settled or already booked.
  final SplitPaidClaim? claim;
  bool get duplicate => claim == null;
}

/// What a repayment booked.
class SplitRepaid {
  const SplitRepaid({
    required this.record,
    required this.person,
    required this.amount,
    required this.income,
    required this.walletId,
    required this.recurring,
    required this.settled,
    this.onlyMine = false,
    this.remaining = 0,
    this.writtenOff = 0,
  });
  final Json record;
  final Json person;
  final double amount;
  final Json? income;
  final String walletId;
  final bool recurring;
  final bool settled;

  /// "Count only my share": it went back to the wallet, not into income.
  final bool onlyMine;
  final double remaining;
  final double writtenOff;
}

class SplitTotals {
  const SplitTotals(this.owedToYou, this.youOwe, this.openOut, this.openIn);
  final double owedToYou;
  final double youOwe;
  final int openOut;
  final int openIn;
}

class SplitUpcoming {
  const SplitUpcoming({
    required this.personId,
    required this.name,
    required this.title,
    required this.amount,
    required this.delta,
    required this.day,
    this.overdue = false,
    this.stale = false,
  });
  final String personId;
  final String name;
  final String title;
  final double amount;
  final int delta;
  final int day;
  final bool overdue;
  final bool stale;
  int get overdueDays => overdue ? -delta : 0;
}

class SplitMatch {
  const SplitMatch(this.status, this.amount, this.matches, {this.via = ''});
  final String status; // exact, near, ambiguous, none
  final double amount;
  final List<Json> matches;
  final String via;
}

class SplitBook {
  SplitBook(this.s, {DateTime? now, this.random}) : now = now ?? DateTime.now();

  final DuitfulState s;
  final DateTime now;
  final Random? random;

  String get today => dayIso(now);
  String _uid() => uid(random);
  Coercer get _c => Coercer(now: now, random: random);

  Json get split {
    final sp = s.raw['split'];
    final Json m = sp is Map<String, dynamic> && _writable(sp)
        ? sp
        : sp is Map
        ? Map<String, dynamic>.from(sp)
        : Coercer.emptySplit();
    s.raw['split'] = m;
    for (final k in const ['out', 'in', 'payTo', 'recurring']) {
      final v = m[k];
      if (v is List<Json> && v.every((x) => _writable(x))) continue;
      m[k] = v is List
          ? [
              for (final x in v)
                if (x is Map) Map<String, dynamic>.from(x),
            ]
          : <Json>[];
    }
    if (m['names'] is! List<String>) {
      m['names'] = [
        if (m['names'] is List)
          for (final n in m['names'] as List)
            if (n is String) n,
      ];
    }
    if (m['me'] is! String) m['me'] = '';
    return m;
  }

  /// A map literal like {'me': 'Aydil'} is a `Map<String, String>` and
  /// refuses a list; such a map is copied once.
  /// A map that takes any value: [m] itself when it can, else a copy.
  /// (Generics are covariant, so a `Map<String, String>` passes
  /// `is Map<String, dynamic>` and only fails on write.)
  static Json writable(Map m) => m is Map<String, dynamic> && _writable(m)
      ? m
      : Map<String, dynamic>.from(m);

  static bool _writable(Map<String, dynamic> m) {
    try {
      m['__w'] = const <Object>[];
      m.remove('__w');
      return true;
    } catch (_) {
      return false;
    }
  }

  List<Json> get outList => split['out'] as List<Json>;
  List<Json> get inList => split['in'] as List<Json>;
  List<String> get names => split['names'] as List<String>;
  String get me => oneLine(split['me'], kSplitNameMax);
  bool get payToEnabled => split['payToEnabled'] == true;
  List<Json> get payTo => _c.coerceSplitPayRows(split['payTo']);

  static List<Json> peopleOf(Json rec) {
    final p = rec['people'];
    if (p is List<Json>) return p;
    final fixed = <Json>[
      if (p is List)
        for (final x in p)
          if (x is Map) Map<String, dynamic>.from(x),
    ];
    rec['people'] = fixed;
    return fixed;
  }

  static List<Json> repaymentsOf(Json p) {
    final r = p['repayments'];
    if (r is List<Json>) return r;
    final fixed = <Json>[
      if (r is List)
        for (final x in r)
          if (x is Map) Map<String, dynamic>.from(x),
    ];
    p['repayments'] = fixed;
    return fixed;
  }

  static double personPaid(Json p) =>
      repaymentsOf(p).fold<double>(0.0, (a, r) => a + finiteOr0(r['amount']));

  static double personRemaining(Json p) =>
      max(0.0, round2(finiteOr0(p['amount']) - personPaid(p)));

  List<({Json rec, Json person})> openPeople() => [
    for (final rec in outList)
      for (final p in peopleOf(rec))
        if (p['status'] == 'open') (rec: rec, person: p),
  ];

  List<Json> openIncoming() =>
      inList.where((r) => r['status'] == 'open').toList();

  SplitTotals totals() {
    final people = openPeople();
    final incoming = openIncoming();
    return SplitTotals(
      round2(people.fold<double>(0.0, (a, x) => a + personRemaining(x.person))),
      round2(incoming.fold<double>(0.0, (a, r) => a + finiteOr0(r['amount']))),
      people.length,
      incoming.length,
    );
  }

  ({Json rec, Json person})? findPerson(String personId) {
    for (final rec in outList) {
      for (final p in peopleOf(rec)) {
        if (p['id'] == personId) return (rec: rec, person: p);
      }
    }
    return null;
  }

  void rememberName(Object? name) {
    final clean = oneLine(name, kSplitNameMax);
    if (clean.isEmpty) return;
    final rest = names
        .where((n) => n.toLowerCase() != clean.toLowerCase())
        .toList();
    split['names'] = <String>[clean, ...rest].take(kSplitNamesCap).toList();
  }

  int? daysUntil(Object? iso) {
    if (!isIsoDay(iso)) return null;
    final p = (iso as String).split('-').map(int.parse).toList();
    final target = DateTime(p[0], p[1], p[2]);
    final t0 = DateTime(now.year, now.month, now.day);
    return (target.difference(t0).inHours / 24).round();
  }

  String dueLabel(Object? iso, String Function(String) dayLabel) {
    final delta = daysUntil(iso);
    if (delta == null) return '';
    if (delta == 0) return tr('due today');
    if (delta == 1) return tr('due tomorrow');
    if (delta < 0) return trn(-delta, '{n} day overdue', '{n} days overdue');
    return tr('due {date}', {'date': dayLabel(iso as String)});
  }

  String ageLabel(Object? iso) {
    final delta = daysUntil(iso);
    if (delta == null) return '';
    final days = -delta;
    if (days <= 0) return tr('today');
    if (days == 1) return tr('1 day ago');
    if (days < 30) return tr('{n} days ago', {'n': days});
    final months = (days / 30).round();
    return trn(months, '{n} month ago', '{n} months ago');
  }

  /* ---------- payloads ---------- */

  String get currency {
    final c = s.raw['currency'];
    return c is String && c.isNotEmpty ? c : 'MYR';
  }

  /// splitRequestPayload: `a` is what is still left, never the first share.
  Json requestPayload(Json rec, Json person) {
    final payload = <String, dynamic>{
      'v': 1,
      't': 'req',
      'id': person['id'],
      'ti': rec['title'],
      'd': rec['date'],
      'a': personRemaining(person),
    };
    if (currency != 'MYR') payload['c'] = currency;
    if (me.isNotEmpty) payload['fr'] = me;
    final pn = oneLine(person['note'], kSplitNoteMax);
    final note = pn.isNotEmpty ? pn : '${rec['note'] ?? ''}';
    if (note.isNotEmpty) payload['n'] = note;
    if (isIsoDay(rec['dueDate'])) payload['dd'] = rec['dueDate'];
    if (payToEnabled) {
      final rows = payTo;
      if (rows.isNotEmpty) {
        payload['pay'] = [
          for (final r in rows) [r['label'], r['value']],
        ];
      }
    }
    return payload;
  }

  Json paidPayload(Json rec, {String? date}) {
    final payload = <String, dynamic>{
      'v': 1,
      't': 'paid',
      'id': rec['id'],
      'ti': rec['title'],
      'd': isIsoDay(date)
          ? date
          : isIsoDay(rec['settledDate'])
          ? rec['settledDate']
          : today,
      'a': round2(finiteOr0(rec['amount'])),
    };
    if (currency != 'MYR') payload['c'] = currency;
    if (me.isNotEmpty) payload['fr'] = me;
    return payload;
  }

  String _money(double v) => formatRm(jsRound(v * 100).toInt());

  String whenPhrase(Object? iso, String Function(String) dayLabel) {
    if (!isIsoDay(iso) || iso == today) return tr('today');
    return tr('on {date}', {'date': dayLabel(iso as String)});
  }

  static String forPhrase(Json rec) {
    final title = '${rec['title'] ?? ''}';
    if (rec['kind'] == 'loan' && (title.isEmpty || title == 'Money lent')) {
      return tr('the money I lent you');
    }
    return title;
  }

  String payLine() {
    if (!payToEnabled) return '';
    final rows = payTo;
    if (rows.isEmpty) return '';
    return tr('Pay to {rows}', {
      'rows': rows
          .map(
            (r) => '${r['label']}'.isNotEmpty
                ? '${r['label']} ${r['value']}'
                : '${r['value']}',
          )
          .join(' · '),
    });
  }

  String paidShareText(
    Json rec,
    String code,
    String date,
    String Function(String) dayLabel,
  ) {
    final who = me.isEmpty ? 'I' : me;
    final a = _money(finiteOr0(rec['amount']));
    final line = who == 'I'
        ? tr("I've paid {a} for {what} {when}.", {
            'a': a,
            'what': rec['title'],
            'when': whenPhrase(date, dayLabel),
          })
        : tr('{who} paid {a} for {what} {when}.', {
            'who': who,
            'a': a,
            'what': rec['title'],
            'when': whenPhrase(date, dayLabel),
          });
    return '$line\n${tr('Receipt:')} ${splitShareLink(code)}';
  }

  /// [head] replaces the opening line (a reminder in the person's own tone).
  String shareText(
    Json rec,
    Json person,
    String code,
    String Function(String) dayLabel, {
    bool remind = false,
    String? head,
  }) {
    final a = _money(personRemaining(person));
    final what = forPhrase(rec);
    final due = isIsoDay(rec['dueDate'])
        ? tr(', due {date}', {'date': dayLabel(rec['dueDate'] as String)})
        : '';
    final first =
        head ??
        (remind
            ? tr('Friendly reminder: {a} still to go for {what}{due}.', {
                'a': a,
                'what': what,
                'due': due,
              })
            : '${me.isNotEmpty ? '$me: ' : ''}${tr('{a} for {what}{due}.', {'a': a, 'what': what, 'due': due})}');
    final pay = payLine();
    return '$first${pay.isNotEmpty ? '\n$pay' : ''}\n${tr('Details:')} ${splitShareLink(code)}';
  }

  /// splitRelayEnsure: the bill's mailbox, made the first time a link is
  /// built. Settings → "Link only" (relayOff) means none. The caller saves.
  Json? ensureRelay(Json rec) {
    final r = rec['relay'];
    if (r is Map<String, dynamic>) return r;
    if (r is Map) return rec['relay'] = Map<String, dynamic>.from(r);
    if (split['relayOff'] == true) return null;
    String rnd(int n) {
      final g = random ?? Random.secure();
      return splitBytesToB64Url([for (var i = 0; i < n; i++) g.nextInt(256)]);
    }

    final relay = Coercer(now: now).coerceSplitRelay({
      'id': rnd(12),
      'key': rnd(16),
      'token': rnd(16),
    }, own: true);
    if (relay != null) rec['relay'] = relay;
    return relay;
  }

  /// splitRequestCode: the link's code, with the bill's mailbox on the end
  /// when it has one.
  String requestCode(Json rec, Json person) {
    final code = splitEncodePayload(requestPayload(rec, person));
    final relay = ensureRelay(rec);
    if (relay != null && relay['id'] is String && relay['key'] is String) {
      return '$code$kSplitRelaySep${relay['id']}${relay['key']}';
    }
    return code;
  }

  /// People a bill is counted over: everyone but the cancelled.
  static List<Json> billPeople(Json rec) =>
      peopleOf(rec).where((p) => p['status'] != 'cancelled').toList();

  /// splitGroupShareText: everyone's line, then their own links.
  String groupShareText(Json rec) {
    final who = me.isEmpty ? 'I' : me;
    final people = billPeople(rec)
        .where((p) => personRemaining(p) > 0)
        .toList();
    final pay = payLine();
    final lines = [
      for (final p in people)
        (
          name: '${p['name']}',
          amount: _money(personRemaining(p)),
          link: splitShareLink(requestCode(rec, p)),
        ),
    ];
    return '$who split ${rec['title']}:\n'
        '${lines.map((l) => '• ${l.name} — ${l.amount}').join('\n')}'
        '${pay.isNotEmpty ? '\n$pay' : ''}'
        '\n\nYour own link:\n'
        '${lines.map((l) => '${l.name}: ${l.link}').join('\n')}';
  }

  /* ---------- ingest ---------- */

  /// splitIngestCode: one door for every code that arrives.
  SplitIngest ingestCode(String raw) {
    final obj = splitDecodePayload(raw);
    if (obj['t'] == 'paid') return ingestPaid(obj);
    if (obj['t'] == 'pick') throw const SplitError('pick');
    return ingestRequest(obj);
  }

  SplitIngestedRequest ingestRequest(Json obj) {
    final id = obj['id'] is String ? obj['id'] as String : '';
    if (id.isNotEmpty && findPerson(id) != null) {
      throw const SplitError('own');
    }
    if (id.isNotEmpty) {
      for (final r in inList) {
        if (r['id'] == id) return SplitIngestedRequest(r, duplicate: true);
      }
    }
    final record = _c.coerceSplitIn({
      'id': id.isNotEmpty ? id : _uid(),
      'from': obj['fr'],
      'title': obj['ti'],
      'date': obj['d'],
      'amount': obj['a'],
      'note': obj['n'],
      'dueDate': obj['dd'],
      'pay': obj['pay'],
      'status': 'open',
      'relay': obj['relay'],
    });
    inList.add(record);
    rememberName(record['from']);
    return SplitIngestedRequest(record, duplicate: false);
  }

  /// Money owed to someone, typed in by hand: an incoming request nobody
  /// sent, so settling it, the web app and the CSV treat it like any other.
  Json addOwed({
    required String from,
    required double amount,
    String title = '',
    String dueDate = '',
  }) {
    final record = _c.coerceSplitIn({
      'id': '$_kByHand${_uid()}',
      'from': from,
      'title': title.trim().isEmpty ? tr('Money borrowed') : title,
      'date': today,
      'amount': round2(amount),
      'dueDate': dueDate,
      'status': 'open',
    });
    inList.add(record);
    rememberName(record['from']);
    return record;
  }

  static const _kByHand = 'hand-';

  /// Typed in here, so there is nobody to send "I've paid" to.
  static bool isByHand(Json rec) => '${rec['id']}'.startsWith(_kByHand);

  /// A receipt never settles anything by itself: it becomes a claim the
  /// person owed confirms with a tap.
  SplitIngestedPaid ingestPaid(Json obj) {
    final id = obj['id'] is String ? obj['id'] as String : '';
    if (id.isEmpty) throw const SplitError('damaged');
    if (inList.any((r) => r['id'] == id)) throw const SplitError('paid-mine');
    final found = findPerson(id);
    if (found == null) throw const SplitError('paid-unknown');
    final person = found.person;
    final date = isIsoDay(obj['d']) ? obj['d'] as String : today;
    final claimed = round2(max(0.0, finiteOr0(obj['a'])));
    final remaining = personRemaining(person);
    final amount = round2(min(claimed > 0 ? claimed : remaining, remaining));
    final fr = oneLine(obj['fr'], kSplitNameMax);
    final from = fr.isNotEmpty ? fr : '${person['name']}';
    final done = person['status'] != 'open' || remaining <= 0;
    final booked = repaymentsOf(person).any(
      (r) =>
          r['date'] == date &&
          (finiteOr0(r['amount']) - amount).abs() < kSplitMatchEps,
    );
    if (done || booked) {
      return SplitIngestedPaid(record: found.rec, person: person);
    }
    return SplitIngestedPaid(
      record: found.rec,
      person: person,
      claim: SplitPaidClaim(
        personId: '${person['id']}',
        amount: amount,
        date: date,
        from: from,
        claimed: claimed,
      ),
    );
  }

  /* ---------- reminders ---------- */

  bool get overdueEnabled {
    final r = s.raw['reminders'];
    return !(r is Map && r['splitOverdue'] == false);
  }

  /// splitUpcomingItems.
  List<SplitUpcoming> upcoming(int daysAhead) {
    final cap = daysAhead.clamp(0, 31);
    final chasing = overdueEnabled;
    final items = <SplitUpcoming>[];
    for (final rec in outList) {
      for (final p in peopleOf(rec)) {
        if (p['status'] != 'open') continue;
        final remaining = personRemaining(p);
        if (remaining <= 0) continue;
        SplitUpcoming make(
          int delta,
          int day, {
          bool overdue = false,
          bool stale = false,
        }) => SplitUpcoming(
          personId: '${p['id']}',
          name: '${p['name']}',
          title: '${rec['title']}',
          amount: remaining,
          delta: delta,
          day: day,
          overdue: overdue,
          stale: stale,
        );
        final due = rec['dueDate'];
        if (isIsoDay(due)) {
          final delta = daysUntil(due)!;
          final day = int.parse((due as String).substring(8, 10));
          if (delta >= 0) {
            if (delta <= cap) items.add(make(delta, day));
          } else if (chasing) {
            items.add(make(delta, day, overdue: true));
          }
          continue;
        }
        if (!chasing) continue;
        final d = daysUntil(rec['date']);
        if (d == null) continue;
        final age = -d;
        if (age < kSplitStaleDays) continue;
        items.add(
          make(
            -age,
            int.parse((rec['date'] as String).substring(8, 10)),
            overdue: true,
            stale: true,
          ),
        );
      }
    }
    return items;
  }

  /* ---------- auto-match ---------- */

  List<Json> matchCandidates({String Function(String recId)? monthOf}) => [
    for (final x in openPeople())
      {
        'personId': x.person['id'],
        'name': x.person['name'],
        'title': x.rec['title'],
        'kind': x.rec['kind'],
        'remaining': personRemaining(x.person),
        'month': monthOf == null ? '' : monthOf('${x.rec['id']}'),
      },
  ];

  static List<Json> matchByName(List<Json> list, String text) {
    final hay = text.toLowerCase();
    if (hay.trim().isEmpty) return [];
    return list.where((c) {
      final name = '${c['name'] ?? ''}'.toLowerCase().trim();
      if (name.length < 3) return false;
      if (hay.contains(name)) return true;
      final first = name.split(RegExp(r'\s+')).first;
      return first.length >= 3 && hay.contains(first);
    }).toList();
  }

  /// splitMatchIncoming: only ever a suggestion; every status ends in a tap.
  static SplitMatch matchIncoming(
    double amount0,
    List<Json> candidates, {
    String currency = '',
    String sender = '',
    String raw = '',
  }) {
    final amount = round2(amount0);
    final empty = SplitMatch('none', amount, const []);
    if (!(amount > 0)) return empty;
    if (currency.isNotEmpty && currency.toUpperCase() != 'MYR') return empty;
    final list = candidates
        .where((c) => finiteOr0(c['remaining']) > 0)
        .toList();
    if (list.isEmpty) return empty;
    var status = 'exact';
    var matches = list
        .where(
          (c) => (finiteOr0(c['remaining']) - amount).abs() < kSplitMatchEps,
        )
        .toList();
    if (matches.isEmpty) {
      status = 'near';
      matches = list
          .where(
            (c) =>
                (finiteOr0(c['remaining']) - amount).abs() <=
                kSplitMatchTolerance + kSplitMatchEps,
          )
          .toList();
    }
    if (matches.isEmpty) return empty;
    if (matches.length == 1) {
      return SplitMatch(status, amount, matches, via: 'amount');
    }
    final named = matchByName(matches, '$sender $raw');
    if (named.length == 1) {
      return SplitMatch(status, amount, named, via: 'name');
    }
    final first = '${named.isEmpty ? '' : named[0]['name']}'.toLowerCase();
    if (named.length > 1 &&
        named.every(
          (c) =>
              '${c['month'] ?? ''}'.isNotEmpty &&
              '${c['name']}'.toLowerCase() == first,
        )) {
      final oldest = stableSorted<Json>(
        named,
        (a, b) => '${a['month']}'.compareTo('${b['month']}'),
      ).first;
      return SplitMatch(status, amount, [oldest], via: 'name');
    }
    return SplitMatch(
      'ambiguous',
      amount,
      matches.take(kSplitMatchMaxChoices).toList(),
      via: 'amount',
    );
  }

  /* ---------- wallets ---------- */

  Json? _wallet(String id) {
    for (final w in s.wallets) {
      if (w['id'] == id) return w;
    }
    return null;
  }

  /// splitDefaultRepayWallet: the wallet the linked spend or bill used.
  String defaultRepayWallet(Json rec) {
    final eid = rec['expenseId'];
    if (eid is! String || eid.isEmpty) return '';
    for (final list in [s.dailyExpenses, s.expenses]) {
      for (final e in list) {
        if (e['id'] != eid) continue;
        final w = e['walletId'];
        if (w is String && w.isNotEmpty && _wallet(w) != null) return w;
      }
    }
    return '';
  }

  /* ---------- mutations ---------- */

  /// rsMonthOfRecord: the recurring split and month a request belongs to.
  ({Json rs, String month})? recurringMonthOf(String recId) {
    if (recId.isEmpty) return null;
    for (final rs in split['recurring'] as List<Json>) {
      final months = rs['months'];
      if (months is! Map) continue;
      for (final e in months.entries) {
        final m = e.value;
        if (m is Map && m['s'] == 'sent' && m['recId'] == recId) {
          return (rs: rs, month: '${e.key}');
        }
      }
    }
    return null;
  }

  /// splitRecordRepayment: money that landed books its own income row
  /// (none for a recurring split's month, which booked only your share).
  SplitRepaid? recordRepayment(
    String personId,
    double amount,
    String? dateIso, {
    String? walletId,
    bool? recurring,
  }) {
    final found = findPerson(personId);
    if (found == null) return null;
    final rec = found.rec, person = found.person;
    final isRecurring = recurring ?? recurringMonthOf('${rec['id']}') != null;
    final remaining = personRemaining(person);
    final date = isIsoDay(dateIso) ? dateIso! : today;
    final paid = round2(min(max(0.0, amount), remaining));
    if (paid <= 0) return null;
    final rawWid = isRecurring ? '' : (walletId ?? defaultRepayWallet(rec));
    final wid = rawWid.isNotEmpty && _wallet(rawWid) != null ? rawWid : '';
    final reps = repaymentsOf(
      person,
    )..add({'date': date, 'amount': paid, if (wid.isNotEmpty) 'walletId': wid});
    final sorted = stableSorted<Json>(
      reps,
      (a, b) => byDateText(a['date'], b['date']),
    );
    reps
      ..clear()
      ..addAll(sorted);
    Json? entry;
    if (!isRecurring && !isMine(rec)) {
      entry = repaymentIncome(rec, person, {
        'date': date,
        'amount': paid,
        'walletId': wid,
      }, id: _uid());
      s.income.add(entry);
    }
    if (personRemaining(person) <= 0) {
      person['status'] = 'settled';
      person['settledDate'] = date;
    }
    _syncMine(rec);
    _bumpMatched();
    return SplitRepaid(
      record: rec,
      person: person,
      amount: paid,
      income: entry,
      walletId: wid,
      recurring: isRecurring,
      settled: person['status'] == 'settled',
      onlyMine: isMine(rec),
      remaining: personRemaining(person),
    );
  }

  void _syncMine(Json rec) => syncMine(s.raw, rec, now.millisecondsSinceEpoch);

  /// "Count only my share", for one bill (split_mine.dart).
  void countOnlyMine(Json rec, bool on) =>
      setOnlyMine(s.raw, rec, on, now: now, newId: _uid);

  void _bumpMatched() {
    final k = s.raw['kiraStats'];
    final stats = k is Map<String, dynamic> ? k : <String, dynamic>{};
    stats['splitsMatched'] = finiteOr0(stats['splitsMatched']) + 1;
    s.raw['kiraStats'] = stats;
  }

  /// splitSettleFromPayment: closes a sub-RM 1 remainder without booking it.
  SplitRepaid? settleFromPayment(
    String personId,
    double amount,
    String? dateIso, {
    String? walletId,
    bool? recurring,
  }) {
    final found = findPerson(personId);
    if (found == null) return null;
    final when = isIsoDay(dateIso) ? dateIso! : today;
    final res = recordRepayment(
      personId,
      amount,
      when,
      walletId: walletId,
      recurring: recurring,
    );
    if (res == null) return null;
    final person = found.person;
    final left = personRemaining(person);
    var writtenOff = 0.0;
    if (person['status'] == 'open' &&
        left > 0 &&
        left <= kSplitMatchTolerance) {
      writtenOff = left;
      person['status'] = 'settled';
      person['settledDate'] = when;
      _syncMine(found.rec);
    }
    return SplitRepaid(
      record: res.record,
      person: person,
      amount: res.amount,
      income: res.income,
      walletId: res.walletId,
      recurring: res.recurring,
      settled: person['status'] == 'settled',
      onlyMine: res.onlyMine,
      remaining: left,
      writtenOff: writtenOff,
    );
  }

  bool cancelPerson(String personId) {
    final found = findPerson(personId);
    if (found == null) return false;
    found.person['status'] = 'cancelled';
    _syncMine(found.rec);
    return true;
  }

  /// splitSettleIncoming: the money left your pocket, so it may be logged
  /// as a real dated spend.
  ({Json record, Json? expense})? settleIncoming(
    String recordId, {
    bool logExpense = false,
    String category = '',
    String? date,
  }) {
    Json? rec;
    for (final r in inList) {
      if (r['id'] == recordId) rec = r;
    }
    if (rec == null || rec['status'] != 'open') return null;
    final when = isIsoDay(date) ? date! : today;
    rec['status'] = 'settled';
    rec['settledDate'] = when;
    Json? expense;
    if (logExpense) {
      final cat = oneLine(category, 40);
      expense = {
        'id': _uid(),
        'createdAt': now.millisecondsSinceEpoch,
        'kind': 'expense',
        'date': when,
        'amount': finiteOr0(rec['amount']),
        'category': cat.isNotEmpty ? cat : 'Split',
        'note': 'Paid ${rec['from']} · ${rec['title']}',
      };
      s.dailyExpenses.add(expense);
      rec['expenseId'] = expense['id'];
    }
    return (record: rec, expense: expense);
  }

  bool declineIncoming(String recordId) {
    for (final r in inList) {
      if (r['id'] == recordId) {
        r['status'] = 'declined';
        return true;
      }
    }
    return false;
  }
}

/// splitNativeReminders: 9am on a request's due date, per person still owing.
List<({String title, String body, DateTime at})> splitNativeReminders(
  SplitBook b,
) {
  final out = <({String title, String body, DateTime at})>[];
  for (final rec in b.outList) {
    final due = '${rec['dueDate'] ?? ''}';
    if (due.isEmpty) continue;
    final delta = b.daysUntil(due);
    if (delta == null || delta < 0) continue;
    final d = DateTime.parse(due);
    for (final p in SplitBook.peopleOf(rec)) {
      if (p['status'] != 'open') continue;
      final left = SplitBook.personRemaining(p);
      if (left <= 0) continue;
      out.add((
        title: tr('{name} — due today', {'name': p['name']}),
        body: tr('{a} owed to you · {what}', {
          'a': formatRm(jsRound(left * 100).toInt()),
          'what': rec['title'],
        }),
        at: DateTime(d.year, d.month, d.day, 9),
      ));
    }
  }
  return out;
}
