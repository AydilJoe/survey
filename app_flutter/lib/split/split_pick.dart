// Tick what you had: the payer's side (splitPick* in app/split.js). A by-item
// bill goes out as one link; each friend ticks their dishes on the friend
// page, their ticks come back through the bill's mailbox, and Done turns them
// into one ordinary request per person.
import '../data/coerce.dart';
import '../data/js.dart';
import '../data/state.dart';
import '../i18n.dart';
import '../money.dart';
import 'split_compose.dart';
import 'split_core.dart';
import 'split_mine.dart' show syncMine;

final _pickKey = RegExp(r'^[A-Za-z0-9_-]{6,24}$');

/// The bill's pick block, writable (a loaded vault may hold fixed shapes).
Json? pickOf(Json rec) {
  final p = rec['pick'];
  if (p is! Map) return null;
  final w = SplitBook.writable(p);
  if (!identical(w, p)) rec['pick'] = w;
  final picks = w['picks'];
  w['picks'] = picks is Map ? SplitBook.writable(picks) : <String, dynamic>{};
  return w;
}

List<Json> pickItems(Json pick) => [
  for (final it in (pick['items'] as List? ?? const []))
    if (it is Map) Map<String, dynamic>.from(it),
];

List<int> _ints(Object? list) => [
  if (list is List)
    for (final x in list)
      if (x is num) x.toInt(),
];

/// splitPickApply: one friend's ticks. Their latest wins; an empty list takes
/// them back out (they opened the wrong bill).
bool splitPickApply(Json rec, Json o, {required int nowMs}) {
  final pick = pickOf(rec);
  if (pick == null || pick['done'] == true) return false;
  final k = o['k'] is String && _pickKey.hasMatch(o['k'] as String)
      ? o['k'] as String
      : '';
  if (k.isEmpty) return false;
  final at0 = jsNumber(o['at']);
  final at = at0.isFinite && at0 > 0 ? at0 : nowMs.toDouble();
  final picks = pick['picks'] as Json;
  final prev = picks[k];
  if (prev is Map && finiteOr0(prev['at']) > at) return false;
  final n = pickItems(pick).length;
  final it = <int>{
    if (o['it'] is List)
      for (final x in o['it'] as List)
        if (x is num && x == x.truncateToDouble() && x >= 0 && x < n) x.toInt(),
  }.toList();
  if (it.isEmpty) {
    picks.remove(k);
    return true;
  }
  final name = oneLine(o['fr'], kSplitNameMax);
  picks[k] = {'n': name.isEmpty ? 'Someone' : name, 'it': it, 'at': at};
  return true;
}

class PickCalc {
  const PickCalc(this.calc, this.unclaimed, this.ticked);
  final ItemCalc calc;
  final List<int> unclaimed;
  final int ticked;
}

/// splitPickCompute: everyone who has ticked, plus you. Unclaimed items fall
/// to you, or with [shareUnclaimed] are shared by everyone at the table.
PickCalc splitPickCompute(Json rec, {bool shareUnclaimed = false}) {
  final pick = pickOf(rec);
  final entries = pick == null
      ? const <MapEntry<String, dynamic>>[]
      : (pick['picks'] as Json).entries.toList();
  final people = <({String key, String name})>[
    (key: kSplitYouKey, name: 'You'),
    for (final e in entries) (key: e.key, name: '${(e.value as Map)['n']}'),
  ];
  final all = [for (final p in people) p.key];
  final mine = pick == null ? const <int>[] : _ints(pick['mine']);
  final unclaimed = <int>[];
  final its = pick == null ? const <Json>[] : pickItems(pick);
  final items = <DraftItem>[];
  for (var i = 0; i < its.length; i++) {
    var who = [
      for (final e in entries)
        if (_ints((e.value as Map)['it']).contains(i)) e.key,
    ];
    if (mine.contains(i)) who.insert(0, kSplitYouKey);
    if (who.isEmpty) {
      unclaimed.add(i);
      if (shareUnclaimed) who = [...all];
    }
    items.add(
      DraftItem(
        'i$i',
        name: '${its[i]['n']}',
        price: finiteOr0(its[i]['p']),
        who: who,
      ),
    );
  }
  final calc = splitComputeItems(
    people: people,
    items: items,
    charges: pick == null ? 0 : finiteOr0(pick['charges']),
    proportional: pick != null && pick['cm'] == 'proportional',
  );
  return PickCalc(calc, unclaimed, entries.length);
}

bool splitPickAvailable(SplitBook b) => b.split['relayOff'] != true;

/// splitPickStart: from the by-item composer, the items become the bill.
/// Null with the reason when it can't start.
({Json? record, String? refused}) splitPickStart(SplitBook b, SplitDraft d) {
  splitSaveMeOnce(b, d);
  final items = [
    for (final it in d.items)
      if (it.price > 0)
        {
          'n': oneLine(it.name, 40).isEmpty ? 'Item' : oneLine(it.name, 40),
          'p': round2(it.price),
        },
  ];
  if (items.isEmpty) {
    return (
      record: null,
      refused: tr(
        'Add the items first (or scan the receipt), then send it for ticking.',
      ),
    );
  }
  if (!splitPickAvailable(b)) {
    return (
      record: null,
      refused: tr('Ticking needs split tracking on (Settings → Preferences).'),
    );
  }
  // What you ticked only for yourself stays yours; the rest is up for grabs.
  final mine = <int>[];
  var j = 0;
  for (final it in d.items) {
    if (!(it.price > 0)) continue;
    if (it.who.length == 1 && it.who.first == kSplitYouKey) mine.add(j);
    j++;
  }
  final total = round2(
    items.fold<double>(0, (s, it) => s + (it['p'] as double)) + d.charges,
  );
  final record = Coercer(now: b.now).coerceSplitOut({
    'id': uid(),
    'kind': 'split',
    'title': d.title.isEmpty ? 'Bill' : d.title,
    'date': d.date,
    'note': d.note,
    'total': total,
    'expenseId': d.expenseId,
    'people': <Json>[],
    'pick': {
      'items': items,
      'charges': d.charges,
      'cm': d.proportional ? 'proportional' : 'equal',
      'mine': mine,
      'picks': <String, dynamic>{},
      'done': false,
    },
  });
  b.outList.add(record);
  splitLogPaidBill(b, d, record);
  splitKeepOnlyMine(b, d, record);
  b.ensureRelay(record);
  return (record: record, refused: null);
}

/// splitPickCode: the "pick" payload, with the mailbox on the end.
String splitPickCode(SplitBook b, Json rec) {
  final payload = <String, dynamic>{
    'v': 1,
    't': 'pick',
    'id': rec['id'],
    'ti': rec['title'],
    'd': rec['date'],
    'a': rec['total'],
  };
  if (b.me.isNotEmpty) payload['fr'] = b.me;
  if (b.payToEnabled) {
    final rows = b.payTo;
    if (rows.isNotEmpty) {
      payload['pay'] = [
        for (final r in rows) [r['label'], r['value']],
      ];
    }
  }
  final code = splitEncodePayload(payload);
  final relay = b.ensureRelay(rec);
  return relay != null
      ? '$code$kSplitRelaySep${relay['id']}${relay['key']}'
      : code;
}

/// splitPickShare's message for the group chat.
String splitPickText(SplitBook b, Json rec) {
  final link = splitShareLink(splitPickCode(b, rec));
  final a = formatRm(jsRound(finiteOr0(rec['total']) * 100).toInt());
  final head = b.me.isNotEmpty
      ? tr('{who} paid for {what} ({a}).', {
          'who': b.me,
          'what': rec['title'],
          'a': a,
        })
      : '${rec['title']} ($a).';
  return '$head ${tr('Tick what you had and your share works itself out:')}'
      '\n$link';
}

/// splitPickFinish: every ticker becomes an ordinary request for exactly
/// their share. Null when nobody has ticked anything.
({Json rec, int n, double yours})? splitPickFinish(
  SplitBook b,
  Json rec, {
  bool shareUnclaimed = false,
}) {
  final pick = pickOf(rec);
  if (pick == null || pick['done'] == true) return null;
  final calc = splitPickCompute(rec, shareUnclaimed: shareUnclaimed).calc;
  final owing = calc.people.skip(1).where((p) => p.amount > 0).toList();
  if (owing.isEmpty) return null;
  final c = Coercer(now: b.now);
  rec['people'] = [
    for (final p in owing)
      c.coerceSplitPerson({
        'id': splitShortId(),
        'name': p.name,
        'amount': p.amount,
        'note': p.note,
        'status': 'open',
        'repayments': <Json>[],
        'pk': p.key,
      }),
  ];
  pick['done'] = true;
  syncMine(b.s.raw, rec, b.now.millisecondsSinceEpoch);
  for (final p in SplitBook.peopleOf(rec)) {
    b.rememberName(p['name']);
  }
  return (rec: rec, n: owing.length, yours: calc.people.first.amount);
}

/// The bills still waiting for ticks.
List<Json> splitPicking(SplitBook b) => [
  for (final r in b.outList)
    if (r['pick'] is Map && (r['pick'] as Map)['done'] != true) r,
];
