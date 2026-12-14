// Booking what Kira heard: voiceBook, voiceSaveItems, voiceUndoBooked and
// voiceSetKind from app/voice.js. Pure on the vault; the sheet saves.
import 'dart:math';

import '../data/coerce.dart' show Coercer;
import '../data/js.dart' show jsNumber, jsRound;
import '../money.dart' show formatRm;
import '../data/state.dart' show DuitfulState, Json, uid;
import '../i18n.dart';
import '../split/split_compose.dart' show splitShortId;
import '../split/split_core.dart' show SplitBook;
import 'voice_learn.dart' show VoiceLearner, voiceRemember;
import 'voice_parse.dart' show voiceInferCategory, voiceRound2;

/// Where a booked row went (destTab in the web: dashboard, flow, debts).
enum VoiceDest { today, monthly, debts }

class VoiceBooked {
  VoiceBooked({
    required this.id,
    required this.entry,
    required this.dest,
    this.splitRec,
    this.debtBefore,
  });
  final String id;
  final Json entry;
  final VoiceDest dest;
  final Json? splitRec;
  final ({String id, Object? balance})? debtBefore;
  bool get isSpend => dest != VoiceDest.monthly && entry['kind'] == 'expense';
}

double _n(Object? v) {
  final n = jsNumber(v);
  return n.isNaN ? 0 : n;
}

String _str(Object? v) => v is String ? v : '';

/// voiceSetKind: the In / Out chip. A split row never becomes income.
void voiceSetKind(Json it, String kind, {VoiceLearner? learner}) {
  if (kind == it['entryKind']) return;
  if (kind == 'income') {
    final sp = it['split'];
    if (sp is Map &&
        sp['people'] is List &&
        (sp['people'] as List).isNotEmpty) {
      return;
    }
    final cat = _str(it['category']);
    it['spendCat'] = cat.isNotEmpty && cat != 'Income'
        ? cat
        : _str(it['spendCat']);
    it['entryKind'] = 'income';
    it['category'] = 'Income';
  } else {
    it['entryKind'] = 'expense';
    final spend = _str(it['spendCat']);
    final learned = learner?.learnedFor(it['note'])?.category ?? '';
    it['category'] = spend.isNotEmpty
        ? spend
        : learned.isNotEmpty
        ? learned
        : voiceInferCategory(_str(it['note']));
  }
  it['userKind'] = true;
  it['touched'] = true;
  it['ai'] = false;
}

/// The category chip on a spend row.
void voiceSetCategory(Json it, String category) {
  if (it['entryKind'] != 'expense' || category.isEmpty) return;
  it['category'] = category;
  it['spendCat'] = category;
  it['userCat'] = true;
  it['touched'] = true;
  it['ai'] = false;
}

/// voiceBook: one parsed row into the vault (spend, spend + split request,
/// income or a debt payment). The caller saves once.
VoiceBooked voiceBook(
  DuitfulState s,
  Json p,
  String date, {
  required int nowMs,
  Random? random,
}) {
  final st = s.raw;
  final id = uid(random);
  Json? entry;
  Json? splitRec;
  var dest = VoiceDest.today;
  ({String id, Object? balance})? debtBefore;
  final amount = _n(p['amount']);
  final note = _str(p['note']);
  final walletId = _str(p['walletId']);

  if (p['entryKind'] == 'income') {
    entry = {
      'id': id,
      'name': note.isNotEmpty ? note : tr('Income'),
      'amount': amount,
      'month': date.substring(0, 7),
      'day': int.tryParse(date.substring(8, 10)) ?? 1,
      'repeatNext': false,
      if (walletId.isNotEmpty) 'walletId': walletId,
    };
    s.income.add(entry);
    dest = VoiceDest.monthly;
  } else if (p['entryKind'] == 'debt' && _str(p['debtId']).isNotEmpty) {
    final debt = s.debts.where((d) => d['id'] == p['debtId']).firstOrNull;
    if (debt != null) {
      debtBefore = (id: debt['id'] as String, balance: debt['balance']);
      final bal = _n(debt['balance']);
      final applied = min(amount, bal);
      debt['balance'] = max(0, voiceRound2(bal - applied));
      entry = {
        'id': id,
        'date': date,
        'amount': amount,
        'kind': 'debt',
        'debtId': debt['id'],
        'debtName': debt['name'],
        'note': note.isNotEmpty ? note : debt['name'],
        'createdAt': nowMs,
        if (walletId.isNotEmpty) 'walletId': walletId,
      };
      s.dailyExpenses.add(entry);
      dest = VoiceDest.debts;
    }
  }

  if (entry == null) {
    final cat = _str(p['category']);
    entry = {
      'id': id,
      'date': date,
      'amount': amount,
      'category': cat.isNotEmpty ? cat : 'Others',
      'note': note.isNotEmpty ? note : cat,
      'kind': 'expense',
      'createdAt': nowMs,
      if (walletId.isNotEmpty) 'walletId': walletId,
    };
    s.dailyExpenses.add(entry);
    final sp = p['split'];
    final people = sp is Map && sp['people'] is List
        ? [
            for (final x in sp['people'] as List)
              if (x is Map) x,
          ]
        : const <Map>[];
    if (people.isNotEmpty) {
      final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
      final b = SplitBook(s, now: now, random: random);
      splitRec = Coercer(now: now, random: random).coerceSplitOut({
        'id': uid(random),
        'kind': 'split',
        'title': note.isNotEmpty
            ? note
            : cat.isNotEmpty
            ? cat
            : 'Split',
        'date': date,
        'total': amount,
        'expenseId': id,
        'people': [
          for (final x in people)
            {
              'id': splitShortId(random),
              'name': x['name'],
              'amount': x['amount'],
              'status': 'open',
              'repayments': <Json>[],
            },
        ],
      });
      b.outList.add(splitRec);
      for (final x in splitRec['people'] as List) {
        b.rememberName((x as Map)['name']);
      }
    }
  }

  final k = st['kiraStats'];
  final stats = k is Map<String, dynamic> ? k : <String, dynamic>{};
  stats['voiceLogged'] = _n(stats['voiceLogged']) + 1;
  st['kiraStats'] = stats;
  return VoiceBooked(
    id: id,
    entry: entry,
    dest: dest,
    splitRec: splitRec,
    debtBefore: debtBefore,
  );
}

/// voiceSaveItems / voiceSaveConfirmed: remember each row, book the ones
/// with an amount.
List<VoiceBooked> voiceSaveAll(
  DuitfulState s,
  List<Json> items,
  String date, {
  required int nowMs,
  Random? random,
}) {
  for (final it in items) {
    voiceRemember(it, s.raw, nowMs: nowMs);
  }
  return [
    for (final it in items)
      if (_n(it['amount']) > 0)
        voiceBook(s, it, date, nowMs: nowMs, random: random),
  ];
}

/// The toast after a save.
String voiceSavedText(List<VoiceBooked> booked) {
  if (booked.length == 1) {
    return tr('Saved {a}', {'a': _money(_n(booked.first.entry['amount']))});
  }
  final n = booked.length;
  if (booked.every((x) => x.isSpend)) {
    final spent = voiceRound2(
      booked.fold<double>(0, (a, x) => a + _n(x.entry['amount'])),
    );
    return trn(n, 'Saved {n} spend · {a}', 'Saved {n} spends · {a}', {
      'a': _money(spent),
    });
  }
  return trn(n, 'Saved {n} entry', 'Saved {n} entries');
}

/// voiceUndoBooked: takes out exactly what was booked, by id.
void voiceUndoBooked(DuitfulState s, List<VoiceBooked> booked) {
  for (final x in booked) {
    if (x.dest == VoiceDest.monthly) {
      s.income.removeWhere((i) => i['id'] == x.id);
    } else {
      s.dailyExpenses.removeWhere((e) => e['id'] == x.id);
    }
    final before = x.debtBefore;
    if (before != null) {
      final d = s.debts.where((y) => y['id'] == before.id).firstOrNull;
      if (d != null) d['balance'] = before.balance;
    }
    final rec = x.splitRec;
    if (rec != null) {
      SplitBook(s).outList.removeWhere((r) => r['id'] == rec['id']);
    }
    final k = s.raw['kiraStats'];
    if (k is Map<String, dynamic> && _n(k['voiceLogged']) > 0) {
      k['voiceLogged'] = _n(k['voiceLogged']) - 1;
    }
  }
}

String _money(double n) => formatRm(jsRound(n * 100.0).toInt());
