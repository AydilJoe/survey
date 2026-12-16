// Kira asks when a row is unclear (app/voice.js, 1.99.0): one short question
// with quick replies, from AI+'s own `clarify` or the local checks — money
// in or out, a split name near a known one, or a wallet two wallets share.
// A reply changes that row only, never its amount. Pure; the sheet draws it.
import '../data/js.dart' show jsNumber, jsRound;
import '../data/state.dart' show Json;
import '../i18n.dart';
import '../money.dart' show formatRm;
import 'voice_book.dart' show voiceSetKind;
import 'voice_learn.dart' show VoiceLearner;

class VoiceClarify {
  VoiceClarify({
    required this.row,
    required this.field,
    required this.from,
    required this.question,
    required this.options,
    this.person = '',
  });

  /// Index of the row in the sheet's list.
  final int row;
  final String field; // kind | category | wallet | person
  final String from; // local | cloud
  final String question;
  final List<({String label, String value})> options;
  final String person;
}

String _s(Object? v) => v == null ? '' : '$v';
double _n(Object? v) {
  final n = jsNumber(v);
  return n.isNaN ? 0 : n;
}

bool _truthy(Object? v) => v != null && v != false && v != '' && v != 0;

/// voiceRowTouched: the person (or the phone's AI) already changed it.
bool voiceRowTouched(Json it) =>
    _truthy(it['touched']) ||
    _truthy(it['userKind']) ||
    _truthy(it['userCat']) ||
    _truthy(it['ai']);

String voiceClarifyKey(Json it, String field) =>
    '$field|${_s(it['raw']).trim().toLowerCase()}|${_amountKey(it['amount'])}';

String _amountKey(Object? v) {
  final n = _n(v);
  return n == n.truncateToDouble() ? '${n.toInt()}' : '$n';
}

List<Json> _people(Json it) {
  final sp = it['split'];
  if (sp is! Map) return const [];
  final p = sp['people'];
  return p is List
      ? [
          for (final x in p)
            if (x is Map) x.cast<String, dynamic>(),
        ]
      : const [];
}

/// voiceNameNear: edit distance ≤ 2 (or one starts the other), same first
/// letter: "Aly" ~ "Ali".
bool voiceNameNear(String a, String b) {
  final x = a.toLowerCase();
  final y = b.toLowerCase();
  if (x.isEmpty || y.isEmpty || x == y || x[0] != y[0]) return false;
  if (x.length >= 3 && y.length >= 3 && (x.startsWith(y) || y.startsWith(x))) {
    return true;
  }
  if ((x.length - y.length).abs() > 2) return false;
  final d = List.generate(
    x.length + 1,
    (i) =>
        List<int>.generate(y.length + 1, (j) => i == 0 ? j : (j == 0 ? i : 0)),
  );
  for (var i = 1; i <= x.length; i++) {
    for (var j = 1; j <= y.length; j++) {
      final sub = d[i - 1][j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1);
      var m = d[i - 1][j] + 1;
      if (d[i][j - 1] + 1 < m) m = d[i][j - 1] + 1;
      if (sub < m) m = sub;
      d[i][j] = m;
    }
  }
  return d[x.length][y.length] <= 2;
}

/// voiceActiveWallets: named, not archived.
List<Json> voiceActiveWallets(Json st) {
  final w = st['wallets'];
  if (w is! List) return const [];
  return [
    for (final x in w)
      if (x is Map && !_truthy(x['archived']) && _truthy(x['name']))
        x.cast<String, dynamic>(),
  ];
}

Json? voiceWalletByName(Json st, String name) {
  final n = name.trim().toLowerCase();
  if (n.isEmpty) return null;
  for (final w in voiceActiveWallets(st)) {
    if (_s(w['name']).trim().toLowerCase() == n) return w;
  }
  return null;
}

final _wordSplit = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// voiceWalletChoices: wallets sharing a word the row says ("Maybank" →
/// "Maybank savings", "Maybank card").
List<Json> voiceWalletChoices(Json it, List<Json> wallets) {
  if (_truthy(it['walletId']) || wallets.length < 2) return const [];
  final words = {
    for (final w in _s(it['raw']).toLowerCase().split(_wordSplit))
      if (w.length >= 3) w,
  };
  final hits = [
    for (final w in wallets)
      if (_s(w['name'])
          .toLowerCase()
          .split(_wordSplit)
          .any((t) => t.length >= 3 && words.contains(t)))
        w,
  ];
  return hits.length >= 2 ? hits.take(4).toList() : const [];
}

String voiceRowWhat(Json it) {
  final note = it['entryKind'] == 'debt'
      ? (_truthy(it['debtName']) ? _s(it['debtName']) : _s(it['note']))
      : _s(it['note']);
  final money = formatRm(jsRound(_n(it['amount']) * 100).toInt());
  return [money, note].where((s) => s.isNotEmpty).join(' ');
}

List<({String label, String value})> _inOut() => [
  (label: tr('In'), value: 'in'),
  (label: tr('Out'), value: 'out'),
];

/// voiceLocalClarify over the sheet's rows.
VoiceClarify? voiceLocalClarify(
  List<Json> rows, {
  required List<String> contacts,
  required List<Json> wallets,
  required Set<String> done,
}) {
  final live = <int>[
    for (var i = 0; i < rows.length; i++)
      if (_n(rows[i]['amount']) > 0 &&
          !voiceRowTouched(rows[i]) &&
          rows[i]['entryKind'] != 'debt')
        i,
  ];
  // 1. Money in or out?
  for (final i in live) {
    final it = rows[i];
    final hasSplit = _people(it).isNotEmpty;
    final from = _s(it['kindFrom']);
    final unclear =
        !hasSplit &&
        !_truthy(it['learned']) &&
        from != 'cloud' &&
        (from == 'weak' ||
            (from == 'none' &&
                it['entryKind'] == 'expense' &&
                it['category'] == 'Others'));
    if (!unclear || done.contains(voiceClarifyKey(it, 'kind'))) continue;
    return VoiceClarify(
      row: i,
      field: 'kind',
      from: 'local',
      question: tr('{what}: money in or out?', {'what': voiceRowWhat(it)}),
      options: _inOut(),
    );
  }
  // 2. A split name that sounds like someone already in the list.
  if (contacts.isNotEmpty) {
    for (final i in live) {
      final it = rows[i];
      final people = _people(it);
      if (people.isEmpty || done.contains(voiceClarifyKey(it, 'person'))) {
        continue;
      }
      for (final person in people) {
        final name = _s(person['name']);
        if (contacts.any((k) => k.toLowerCase() == name.toLowerCase())) {
          continue;
        }
        final near = contacts
            .where((k) => voiceNameNear(k, name))
            .take(3)
            .toList();
        if (near.isEmpty) continue;
        return VoiceClarify(
          row: i,
          field: 'person',
          from: 'local',
          person: name,
          question: tr('Split with {name}, or did you mean {other}?', {
            'name': name,
            'other': near.first,
          }),
          options: [
            for (final n in [...near, name]) (label: n, value: n),
          ],
        );
      }
    }
  }
  // 3. Which wallet?
  for (final i in live) {
    final it = rows[i];
    if (done.contains(voiceClarifyKey(it, 'wallet'))) continue;
    final choices = voiceWalletChoices(it, wallets);
    if (choices.isEmpty) continue;
    return VoiceClarify(
      row: i,
      field: 'wallet',
      from: 'local',
      question: tr('Which wallet for {what}?', {'what': voiceRowWhat(it)}),
      options: [
        for (final w in choices) (label: _s(w['name']), value: _s(w['name'])),
      ],
    );
  }
  return null;
}

/// voiceCloudClarify: AI+'s own question (voice-entry v2 `clarify`, already
/// checked), only while its row still needs it.
VoiceClarify? voiceCloudClarify(
  List<Json> rows,
  Json? cl, {
  required Json st,
  required List<String> categories,
  required Set<String> done,
}) {
  if (cl == null) return null;
  final r = jsNumber(cl['row']);
  if (r.isNaN || r < 0 || r >= rows.length || r != r.truncateToDouble()) {
    return null;
  }
  final i = r.toInt();
  final it = rows[i];
  if (!(_n(it['amount']) > 0) ||
      voiceRowTouched(it) ||
      it['entryKind'] == 'debt') {
    return null;
  }
  final field = _s(cl['field']);
  if (done.contains(voiceClarifyKey(it, field))) return null;
  final opts = cl['options'] is List ? (cl['options'] as List) : const [];
  var options = <({String label, String value})>[];
  var person = '';
  final people = _people(it);
  if (field == 'kind') {
    if (people.isNotEmpty) return null;
    options = _inOut();
  } else if (field == 'category') {
    if (it['entryKind'] != 'expense') return null;
    for (final c in opts) {
      final hit = _catIn(_s(c), categories);
      if (hit != null && hit != 'Income') {
        options.add((label: tr(hit), value: hit));
      }
    }
  } else if (field == 'wallet') {
    for (final n in opts) {
      final w = voiceWalletByName(st, _s(n));
      if (w != null) options.add((label: _s(w['name']), value: _s(w['name'])));
    }
  } else if (field == 'person') {
    if (people.isEmpty) return null;
    final off = people.where(
      (x) =>
          !opts.any((o) => _s(o).toLowerCase() == _s(x['name']).toLowerCase()),
    );
    person = off.isNotEmpty ? _s(off.first['name']) : _s(people.first['name']);
    options = [
      for (final n
          in opts.map((o) => _s(o).trim()).where((s) => s.isNotEmpty).take(4))
        (label: n, value: n),
    ];
  } else {
    return null;
  }
  if (options.length < 2) return null;
  final q = _s(cl['question']);
  return VoiceClarify(
    row: i,
    field: field,
    from: 'cloud',
    person: person,
    question: q.length > 140 ? q.substring(0, 140) : q,
    options: options,
  );
}

/// voiceCatIn: a category the person has, matched case-insensitively.
String? _catIn(String c, List<String> categories) {
  final k = c.trim().toLowerCase();
  if (k.isEmpty) return null;
  for (final x in categories) {
    if (x.toLowerCase() == k) return x;
  }
  return null;
}

/// voiceClarifyAnswer: that row only, never its amount. Marks the key done.
void voiceClarifyApply(
  Json it,
  VoiceClarify q,
  String value, {
  required Json st,
  required List<String> categories,
  required Set<String> done,
  VoiceLearner? learner,
}) {
  final amount = it['amount'];
  done.add(voiceClarifyKey(it, q.field));
  switch (q.field) {
    case 'kind':
      voiceSetKind(it, value == 'in' ? 'income' : 'expense', learner: learner);
    case 'category':
      final cat = _catIn(value, categories);
      if (cat != null) {
        it['category'] = cat;
        it['userCat'] = true;
        it['catFrom'] = 'user';
      }
    case 'wallet':
      final w = voiceWalletByName(st, value);
      if (w != null) {
        it['walletId'] = _s(w['id']);
        it['walletName'] = _s(w['name']);
      }
    case 'person':
      final name = value.trim();
      final people = _people(it);
      Json? row;
      for (final x in people) {
        if (x['name'] == q.person) {
          row = x;
          break;
        }
      }
      if (row != null &&
          name.isNotEmpty &&
          !people.any(
            (x) =>
                !identical(x, row) &&
                _s(x['name']).toLowerCase() == name.toLowerCase(),
          )) {
        row['name'] = name;
      }
  }
  it['touched'] = true;
  it['ai'] = false;
  it['amount'] = amount;
}
