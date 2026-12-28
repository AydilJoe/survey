// The split composer's data side (split.js: splitOpenCompose,
// splitComputeItems, splitComposeSave, splitComposeSaveItems,
// splitLogPaidBill). Three kinds: a split bill (by person or by item), a
// single request, and money lent.
import 'dart:math';

import 'package:duitful/i18n.dart';

import '../data/coerce.dart';
import '../data/js.dart';
import '../data/state.dart';
import '../money.dart';
import '../scan/receipt_items.dart'
    show splitApportion, splitApportionOrganiser, splitParseReceiptItems;
import 'split_core.dart';
import 'split_mine.dart' show mineAllowed;

const String kSplitYouKey = 'you';
const int kSplitItemNameMax = 40;

enum SplitMode { split, request, loan }

enum SplitMethod { equal, item }

class DraftPerson {
  DraftPerson(this.key, {this.name = '', this.amount = 0});
  final String key;
  String name;
  double amount;
}

class DraftItem {
  DraftItem(this.key, {this.name = '', this.price = 0, List<String>? who})
    : who = who ?? [];
  final String key;
  String name;
  double price;
  List<String> who;
}

/// splitShareGlyph: ½ ⅓ ¼ ⅕ ⅙, then 1/n.
String splitShareGlyph(int n) {
  if (n <= 1) return '';
  return const {2: '½', 3: '⅓', 4: '¼', 5: '⅕', 6: '⅙'}[n] ?? '1/$n';
}

class ItemShare {
  const ItemShare({
    required this.key,
    required this.name,
    required this.you,
    required this.items,
    required this.charges,
    required this.amount,
    required this.note,
    this.sst,
    this.service,
  });
  final String key;
  final String name;
  final bool you;
  final double items;
  final double charges;
  final double amount;
  final String note;
  final double? sst;
  final double? service;

  /// splitIncludesText.
  String get includes {
    final a = sst ?? 0, b = service ?? 0;
    String m(double v) => formatRm(jsRound(v * 100).toInt());
    if (a > 0 && b > 0) {
      return tr('includes SST {a} · service {b}', {'a': m(a), 'b': m(b)});
    }
    if (a > 0) return tr('includes SST {a}', {'a': m(a)});
    if (b > 0) return tr('includes service {a}', {'a': m(b)});
    return '';
  }
}

class ItemCalc {
  const ItemCalc(this.people, this.itemsTotal, this.charges, this.total);
  final List<ItemShare> people;
  final double itemsTotal;
  final double charges;
  final double total;
}

String _f2(int cents) => (cents / 100).toStringAsFixed(2);

/// splitComputeItems: every sen in integers; Σ amount == items + charges.
ItemCalc splitComputeItems({
  required List<({String key, String name})> people,
  required List<DraftItem> items,
  double charges = 0,
  bool proportional = false,
  double sst = 0,
  double service = 0,
}) {
  final index = <String, int>{};
  for (var i = 0; i < people.length; i++) {
    index.putIfAbsent(people[i].key, () => i);
  }
  final itemCents = List<int>.filled(people.length, 0);
  final noteLines = [for (final _ in people) <String>[]];
  var itemsCents = 0;
  for (final it in items) {
    final cents = jsRound(round2(it.price) * 100).toInt();
    if (cents == 0) continue;
    var who = it.who.where(index.containsKey).toList();
    if (who.isEmpty && people.isNotEmpty) who = [people[0].key];
    if (who.isEmpty) continue;
    final seats = [
      for (var i = 0; i < people.length; i++)
        if (who.contains(people[i].key)) i,
    ];
    if (seats.isEmpty) continue;
    final shares = splitApportion(cents, List.filled(seats.length, 1));
    final glyph = splitShareGlyph(seats.length);
    final n = oneLine(it.name, kSplitItemNameMax);
    final label = n.isEmpty ? 'Item' : n;
    for (var j = 0; j < seats.length; j++) {
      final i = seats[j];
      itemCents[i] += shares[j];
      noteLines[i].add(
        '${glyph.isNotEmpty ? '$glyph ' : ''}$label ${_f2(shares[j])}',
      );
    }
    itemsCents += cents;
  }
  final chargeCents = jsRound(round2(charges) * 100).toInt();
  final weights = proportional
      ? [for (final c in itemCents) c]
      : List<num>.filled(people.length, 1);
  var chargeShares = splitApportion(chargeCents, weights);
  final sstCents = jsRound(round2(sst) * 100).toInt();
  final svcCents = jsRound(round2(service) * 100).toInt();
  List<int>? sstShares, svcShares;
  if (chargeCents > 0 &&
      (sstCents > 0 || svcCents > 0) &&
      sstCents >= 0 &&
      svcCents >= 0 &&
      sstCents + svcCents <= chargeCents &&
      people.isNotEmpty) {
    sstShares = splitApportionOrganiser(sstCents, weights);
    svcShares = splitApportionOrganiser(svcCents, weights);
    final rest = splitApportionOrganiser(
      chargeCents - sstCents - svcCents,
      weights,
    );
    chargeShares = [
      for (var i = 0; i < people.length; i++)
        sstShares[i] + svcShares[i] + rest[i],
    ];
  }
  final rows = <ItemShare>[];
  for (var i = 0; i < people.length; i++) {
    final parts = [...noteLines[i]];
    if (sstShares != null) {
      if (sstShares[i] != 0) parts.add('SST ${_f2(sstShares[i])}');
      if (svcShares![i] != 0) parts.add('service ${_f2(svcShares[i])}');
      final other = chargeShares[i] - sstShares[i] - svcShares[i];
      if (other != 0) parts.add('charges ${_f2(other)}');
    } else if (chargeShares[i] != 0) {
      parts.add('charges ${_f2(chargeShares[i])}');
    }
    rows.add(
      ItemShare(
        key: people[i].key,
        name: people[i].name,
        you: i == 0,
        items: round2(itemCents[i] / 100),
        charges: round2(chargeShares[i] / 100),
        amount: round2((itemCents[i] + chargeShares[i]) / 100),
        note: oneLine(parts.join(' · '), kSplitNoteMax),
        sst: sstShares == null ? null : round2(sstShares[i] / 100),
        service: svcShares == null ? null : round2(svcShares[i] / 100),
      ),
    );
  }
  return ItemCalc(
    rows,
    round2(itemsCents / 100),
    round2(chargeCents / 100),
    round2((itemsCents + chargeCents) / 100),
  );
}

/// splitShortId: 8 characters a person can read aloud.
String splitShortId([Random? random]) {
  const abc = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = random ?? Random.secure();
  return String.fromCharCodes([
    for (var i = 0; i < 8; i++) abc.codeUnitAt(r.nextInt(256) % abc.length),
  ]);
}

/// The composer's half-typed form. Never stored.
class SplitDraft {
  SplitDraft({
    this.mode = SplitMode.split,
    this.method = SplitMethod.equal,
    this.expenseId = '',
    this.walletId = '',
    this.title = '',
    required this.date,
    this.total = 0,
    this.category = '',
  }) {
    people.add(newPerson());
  }

  SplitMode mode;
  SplitMethod method;
  String expenseId;
  String walletId;
  String title;
  String date;
  double total;
  String note = '';
  String dueDate = '';
  final List<DraftPerson> people = [];
  List<DraftItem> items = [];
  double charges = 0;
  bool proportional = false;
  bool logPaid = true;
  bool logExpense = true;

  /// "Count only my share" (split_mine.dart).
  bool onlyMine = false;
  String category;
  bool autoEqual = true;
  String me = '';
  String duitnow = '';
  int step = 1;

  /// The scan's printed charges, while the box still holds them.
  double chargeScan = 0, chargeSst = 0, chargeService = 0;

  ({List<DraftPerson> people, double total, List<DraftItem> items})? _keep;

  int _seq = 0;
  String newKey(String prefix) => '$prefix${++_seq}';
  DraftPerson newPerson() => DraftPerson(newKey('p'));

  /// splitSetMode: the split's crowd is parked, not dropped.
  void setMode(SplitMode m) {
    if (m == mode) return;
    if (mode == SplitMode.split) {
      _keep = (
        people: [
          for (final p in people)
            DraftPerson(p.key, name: p.name, amount: p.amount),
        ],
        total: total,
        items: items,
      );
    }
    mode = m;
    if (m == SplitMode.split && _keep != null) {
      people
        ..clear()
        ..addAll(_keep!.people);
      total = _keep!.total;
      items = _keep!.items;
      _keep = null;
    } else if (m != SplitMode.split && people.length > 1) {
      people.removeRange(1, people.length);
    }
  }

  /// splitAutoEqualApply: an equal split keeps re-dividing until a share is
  /// typed by hand.
  void applyAutoEqual() {
    if (mode != SplitMode.split || method == SplitMethod.item || !autoEqual) {
      return;
    }
    final n = people.length;
    final each = total > 0 && n > 0 ? round2(total / (n + 1)) : 0.0;
    for (final p in people) {
      p.amount = each;
    }
  }

  void splitEqually() {
    autoEqual = true;
    applyAutoEqual();
  }

  List<String> get keys => [kSplitYouKey, ...people.map((p) => p.key)];

  /// The receipt's text, kept with the draft only (never in a payload).
  String scanRaw = '';

  /// splitApplyScan: the total, the shop as the title, the date and a
  /// category from the scan sheet. By item the same text fills the item rows
  /// (everyone ticked) and the printed charges; returns how many items were
  /// read then, else null.
  int? applyScan({
    required double amount,
    required String vendor,
    required String date,
    required String category,
    required String raw,
  }) {
    if (amount > 0) total = (amount * 100).round() / 100;
    final v = vendor.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (v.isNotEmpty) {
      title = v.length > kSplitTitleMax ? v.substring(0, kSplitTitleMax) : v;
    }
    final cat = category.trim();
    if (cat.isNotEmpty && this.category.isEmpty) {
      this.category = cat.length > 40 ? cat.substring(0, 40) : cat;
    }
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) this.date = date;
    if (mode != SplitMode.split) setMode(SplitMode.split);
    scanRaw = raw.length > 8000 ? raw.substring(0, 8000) : raw;
    if (method != SplitMethod.item) return null;
    final read = splitParseReceiptItems(raw);
    if (read.items.isNotEmpty) {
      items = [
        for (final it in read.items)
          DraftItem(
            newKey('i'),
            name: it.name,
            price: it.price,
            who: [...keys],
          ),
      ];
      charges = read.charges;
      chargeScan = read.charges;
      chargeSst = read.sst;
      chargeService = read.service;
      if (chargeSst > 0 || chargeService > 0) proportional = true;
    }
    return read.items.length;
  }

  ItemCalc calc() {
    final scanned = chargeScan > 0 && (charges - chargeScan).abs() < 0.005;
    return splitComputeItems(
      people: [
        (key: kSplitYouKey, name: 'You'),
        for (final p in people) (key: p.key, name: p.name),
      ],
      items: items,
      charges: charges,
      proportional: proportional,
      sst: scanned ? chargeSst : 0,
      service: scanned ? chargeService : 0,
    );
  }

  ({double others, double yours}) share() {
    final others = round2(people.fold<double>(0, (a, p) => a + p.amount));
    return (others: others, yours: round2(total - others));
  }

  String ctaLabel() {
    if (mode == SplitMode.loan) return tr('Record loan');
    if (mode == SplitMode.request) return tr('Create request');
    if (method == SplitMethod.item) {
      final owing = calc().people.skip(1).where((p) => p.amount > 0).length;
      return owing > 0
          ? trn(owing, 'Create {n} request', 'Create {n} requests')
          : tr('Create requests');
    }
    var n = people.where((p) => p.name.isNotEmpty || p.amount > 0).length;
    if (n == 0) n = people.length;
    return trn(n, 'Create {n} request', 'Create {n} requests');
  }

  String _m(double v) => formatRm(jsRound(v * 100).toInt());

  String _paidHint(double t, double owed, double yours) {
    if (onlyMine && (expenseId.isNotEmpty || logPaid)) {
      return tr(
        'You paid <strong>{t}</strong>; your spending shows <strong>{b}</strong>, your own share. {a} becomes requests, and goes back to your wallet when they pay, not into your income.',
        {'t': _m(t), 'b': _m(yours), 'a': _m(owed)},
      );
    }
    final paid = expenseId.isNotEmpty || logPaid
        ? tr(
            expenseId.isNotEmpty
                ? 'You paid <strong>{a}</strong> — your logged spending stays at that.'
                : 'You paid <strong>{a}</strong> — all of it goes into your spending.',
            {'a': _m(t)},
          )
        : tr('Nothing is added to your spending.');
    return '$paid ${tr('{a} becomes requests; when they pay, it comes back as income. Your own share: {b}.', {'a': _m(owed), 'b': _m(yours)})}';
  }

  /// splitComposeHintHtml, with its <strong> marks left in.
  String hint() {
    if (mode == SplitMode.loan) {
      return tr(
        'This records the loan and reminds <strong>you</strong> near the due date. Sending them a request link is optional — the record works either way.',
      );
    }
    if (mode == SplitMode.request) {
      return tr(
        'Creates a request you can send as a link or QR. Nothing is charged and no money moves — Duitful just records the IOU.',
      );
    }
    if (method == SplitMethod.item) {
      final c = calc();
      if (!(c.total > 0)) {
        return tr(
          'Add the items and their prices, then tick who shared each one. Anything nobody ticks stays on you.',
        );
      }
      final yours = c.people.isNotEmpty ? c.people[0].amount : 0.0;
      return '${_paidHint(c.total, round2(c.total - yours), yours)} ${tr(proportional ? 'Charges are split in proportion to what each person ate.' : 'Charges are split equally.')}';
    }
    final sh = share();
    if (!(total > 0)) {
      return tr(
        'Enter the bill total, then add who owes you. Your own share is whatever is left over.',
      );
    }
    if (sh.yours < -0.005) {
      return tr(
        'The shares add up to <strong>{a}</strong> — that is {b} more than the bill total.',
        {'a': _m(sh.others), 'b': _m(-sh.yours)},
      );
    }
    return _paidHint(total, sh.others, sh.yours);
  }
}

/// What Save did.
sealed class SplitSaveResult {
  const SplitSaveResult();
}

class SplitSaveRefused extends SplitSaveResult {
  const SplitSaveRefused(this.message);
  final String message;
}

class SplitSaved extends SplitSaveResult {
  const SplitSaved(this.record, {this.paid, this.lent, required this.toast});
  final Json record;

  /// The whole bill, booked as your spending.
  final Json? paid;

  /// Money lent, booked as a spend.
  final Json? lent;
  final String toast;
}

/// splitSaveMeOnce: a DuitNow number typed there is the opt-in.
void splitSaveMeOnce(SplitBook b, SplitDraft d) {
  final me = oneLine(d.me, kSplitNameMax);
  if (me.isEmpty || b.me.isNotEmpty) return;
  b.split['me'] = me;
  final duit = oneLine(d.duitnow, 40);
  final c = Coercer(now: b.now);
  final rows = c.coerceSplitPayRows(b.split['payTo']);
  if (duit.isNotEmpty && !rows.any((r) => r['value'] == duit)) {
    b.split['payTo'] = c.coerceSplitPayRows([
      {'label': 'DuitNow', 'value': duit},
      ...rows,
    ]);
    b.split['payToEnabled'] = true;
  }
}

Json? splitLogPaidBill(
  SplitBook b,
  SplitDraft d,
  Json record, {
  Random? random,
}) {
  final total = finiteOr0(record['total']);
  if (d.expenseId.isNotEmpty || !d.logPaid || !(total > 0)) return null;
  final cat = oneLine(d.category, 40);
  final expense = <String, dynamic>{
    'id': uid(random),
    'createdAt': b.now.millisecondsSinceEpoch,
    'kind': 'expense',
    'date': record['date'],
    'amount': total,
    'category': cat.isEmpty ? 'Food' : cat,
    'note': record['title'],
    if (d.walletId.isNotEmpty && b.s.wallets.any((w) => w['id'] == d.walletId))
      'walletId': d.walletId,
  };
  b.s.dailyExpenses.add(expense);
  record['expenseId'] = expense['id'];
  return expense;
}

String _savedToast(SplitBook b, Json record, SplitDraft d) {
  final people = SplitBook.peopleOf(record);
  final n = trn(people.length, '{n} request created', '{n} requests created');
  final linked = '${record['expenseId'] ?? ''}'.isNotEmpty;
  final mine = record['onlyMine'];
  return record['kind'] == 'split' && linked && d.expenseId.isEmpty
      ? tr('{a} added to your spending · {n}', {
          'a': formatRm(
            jsRound(
              finiteOr0(mine is Map ? mine['share'] : record['total']) * 100,
            ).toInt(),
          ),
          'n': n,
        })
      : n;
}

/// The switch, for a bill that has its spending entry. The choice is kept
/// for the next one.
void splitKeepOnlyMine(SplitBook b, SplitDraft d, Json record) {
  if (!mineAllowed(b.s.raw, record)) return;
  b.s.raw['splitMineOn'] = d.onlyMine;
  if (d.onlyMine) b.countOnlyMine(record, true);
}

/// splitComposeSave / splitComposeSaveItems.
SplitSaveResult splitSaveDraft(SplitBook b, SplitDraft d, {Random? random}) {
  splitSaveMeOnce(b, d);
  final c = Coercer(now: b.now, random: random);
  if (d.mode == SplitMode.split && d.method == SplitMethod.item) {
    final calc = d.calc();
    final owing = calc.people.skip(1).where((p) => p.amount > 0).toList();
    if (owing.isEmpty) {
      return SplitSaveRefused(
        tr('Nobody owes anything yet — add items and tick who shared them.'),
      );
    }
    if (owing.any((p) => oneLine(p.name, kSplitNameMax).isEmpty)) {
      return SplitSaveRefused(
        tr("Add a name for everyone you're requesting from."),
      );
    }
    final record = c.coerceSplitOut({
      'id': uid(random),
      'kind': 'split',
      'title': d.title.isEmpty ? 'Split bill' : d.title,
      'date': d.date,
      'note': d.note,
      'total': calc.total,
      'dueDate': d.dueDate,
      'expenseId': d.expenseId,
      'people': [
        for (final p in owing)
          {
            'id': uid(random),
            'name': oneLine(p.name, kSplitNameMax),
            'amount': p.amount,
            'status': 'open',
            'repayments': <Json>[],
            'note': p.note,
          },
      ],
    });
    b.outList.add(record);
    final paid = splitLogPaidBill(b, d, record, random: random);
    splitKeepOnlyMine(b, d, record);
    for (final p in SplitBook.peopleOf(record)) {
      b.rememberName(p['name']);
    }
    return SplitSaved(record, paid: paid, toast: _savedToast(b, record, d));
  }
  final people = [
    for (final p in people0(d))
      if (p.amount > 0 || p.name.isNotEmpty) p,
  ];
  if (people.isEmpty || people.any((p) => p.name.isEmpty)) {
    return SplitSaveRefused(
      tr("Add a name for everyone you're requesting from."),
    );
  }
  if (people.any((p) => !(p.amount > 0))) {
    return SplitSaveRefused(tr('Every person needs an amount above zero.'));
  }
  final others = round2(people.fold<double>(0, (a, p) => a + p.amount));
  final loan = d.mode == SplitMode.loan;
  final title = d.title.isNotEmpty
      ? d.title
      : loan
      ? 'Money lent'
      : 'Request';
  final record = c.coerceSplitOut({
    'id': uid(random),
    'kind': loan ? 'loan' : 'split',
    'title': title,
    'date': d.date,
    'note': d.note,
    'total': d.mode == SplitMode.split ? max(d.total, others) : others,
    'dueDate': d.dueDate,
    'expenseId': d.expenseId,
    'people': [
      for (final p in people)
        {
          'id': splitShortId(random),
          'name': p.name,
          'amount': p.amount,
          'status': 'open',
          'repayments': <Json>[],
        },
    ],
  });
  b.outList.add(record);
  final paid = d.mode == SplitMode.split
      ? splitLogPaidBill(b, d, record, random: random)
      : null;
  if (d.mode == SplitMode.split) splitKeepOnlyMine(b, d, record);
  for (final p in SplitBook.peopleOf(record)) {
    b.rememberName(p['name']);
  }
  Json? lent;
  if (loan && d.logExpense) {
    final p = SplitBook.peopleOf(record).first;
    final t = '${record['title']}';
    lent = {
      'id': uid(random),
      'createdAt': b.now.millisecondsSinceEpoch,
      'kind': 'expense',
      'date': record['date'],
      'amount': finiteOr0(p['amount']),
      'category': 'Money lent',
      'note':
          'Lent ${p['name']}${t.isNotEmpty && t != 'Money lent' ? ' · $t' : ''}',
    };
    b.s.dailyExpenses.add(lent);
    record['expenseId'] = lent['id'];
  }
  if (loan) {
    final p = SplitBook.peopleOf(record).first;
    final vars = {
      'name': p['name'],
      'a': formatRm(jsRound(finiteOr0(p['amount']) * 100).toInt()),
    };
    return SplitSaved(
      record,
      lent: lent,
      toast: lent != null
          ? tr('Loan recorded: {name} · {a} — logged as an expense', vars)
          : tr('Loan recorded: {name} · {a}', vars),
    );
  }
  return SplitSaved(record, paid: paid, toast: _savedToast(b, record, d));
}

List<({String name, double amount})> people0(SplitDraft d) => [
  for (final p in d.people)
    (name: oneLine(p.name, kSplitNameMax), amount: round2(p.amount)),
];
